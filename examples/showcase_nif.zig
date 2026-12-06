const std = @import("std");
const cement = @import("cement");
const e = @import("erl_nif");
const showcase = @import("showcase");

var sha256_res = cement.ResourceType(showcase.StreamingSha256).init("StreamingSha256");

fn onLoad(env: cement.env, _: [*c]?*anyopaque, _: e.ErlNifTerm) callconv(.c) c_int {
    return if (sha256_res.open(env, showcase.StreamingSha256.deinit)) 0 else 1;
}

// 1. Zero-copy binaries + idiomatic {:ok, bin} / {:error, :Reason} tuples
fn hashPasswordNif(env: cement.env, argc: c_int, args: [*c]const e.ErlNifTerm) callconv(.c) e.ErlNifTerm {
    if (argc != 3) return cement.badarg(env);

    const password = cement.inspectBinary(env, args[0]) orelse return cement.badarg(env);
    const salt = cement.inspectBinary(env, args[1]) orelse return cement.badarg(env);

    var rounds: c_uint = 0;
    if (e.enif_get_uint(env, args[2], &rounds) == 0) return cement.badarg(env);

    const out = cement.allocBinary(env, 32) orelse return cement.errorTuple(env, error.OutOfMemory);
    _ = showcase.hashPassword(password, salt, @intCast(rounds), out.slice) catch |err| {
        return cement.errorTuple(env, err);
    };
    return cement.okTuple(env, out.term);
}

// 2. Bang variant: raises %ErlangError{original: :InvalidRounds} via cement.raiseError
fn hashPasswordBangNif(env: cement.env, argc: c_int, args: [*c]const e.ErlNifTerm) callconv(.c) e.ErlNifTerm {
    if (argc != 3) return cement.badarg(env);

    const password = cement.inspectBinary(env, args[0]) orelse return cement.badarg(env);
    const salt = cement.inspectBinary(env, args[1]) orelse return cement.badarg(env);

    var rounds: c_uint = 0;
    if (e.enif_get_uint(env, args[2], &rounds) == 0) return cement.badarg(env);

    const out = cement.allocBinary(env, 32) orelse return cement.raiseError(env, error.OutOfMemory);
    _ = showcase.hashPassword(password, salt, @intCast(rounds), out.slice) catch |err| {
        return cement.raiseError(env, err);
    };
    return out.term;
}

fn verifyPasswordNif(env: cement.env, argc: c_int, args: [*c]const e.ErlNifTerm) callconv(.c) e.ErlNifTerm {
    if (argc != 4) return cement.badarg(env);

    const password = cement.inspectBinary(env, args[0]) orelse return cement.badarg(env);
    const salt = cement.inspectBinary(env, args[1]) orelse return cement.badarg(env);

    var rounds: c_uint = 0;
    if (e.enif_get_uint(env, args[2], &rounds) == 0) return cement.badarg(env);

    const expected = cement.inspectBinary(env, args[3]) orelse return cement.badarg(env);
    const ok = showcase.verifyPassword(password, salt, @intCast(rounds), expected);
    return cement.errors.makeAtom(env, if (ok) "true" else "false");
}

// 3. GC-managed BEAM NIF resource (StreamingSha256)
fn sha256NewNif(env: cement.env, argc: c_int, _: [*c]const e.ErlNifTerm) callconv(.c) e.ErlNifTerm {
    if (argc != 0) return cement.badarg(env);
    return sha256_res.create(env, showcase.StreamingSha256.init()) orelse
        cement.raiseError(env, error.OutOfMemory);
}

fn sha256UpdateNif(env: cement.env, argc: c_int, args: [*c]const e.ErlNifTerm) callconv(.c) e.ErlNifTerm {
    if (argc != 2) return cement.badarg(env);
    const handle = sha256_res.get(env, args[0]) orelse return cement.badarg(env);
    const chunk = cement.inspectBinary(env, args[1]) orelse return cement.badarg(env);
    handle.update(chunk);
    return cement.errors.makeAtom(env, "ok");
}

fn sha256FinalNif(env: cement.env, argc: c_int, args: [*c]const e.ErlNifTerm) callconv(.c) e.ErlNifTerm {
    if (argc != 1) return cement.badarg(env);
    const handle = sha256_res.get(env, args[0]) orelse return cement.badarg(env);
    const out = cement.allocBinary(env, 32) orelse return cement.raiseError(env, error.OutOfMemory);
    const digest = handle.final();
    @memcpy(out.slice, &digest);
    return out.term;
}

// 4. BEAM-backed std.mem.Allocator (cement.allocator)
fn uppercaseAllocNif(env: cement.env, argc: c_int, args: [*c]const e.ErlNifTerm) callconv(.c) e.ErlNifTerm {
    if (argc != 1) return cement.badarg(env);
    const input = cement.inspectBinary(env, args[0]) orelse return cement.badarg(env);

    const upper = showcase.uppercaseOwned(cement.allocator, input) catch |err| {
        return cement.errorTuple(env, err);
    };
    defer cement.allocator.free(upper);

    const out = cement.allocBinary(env, upper.len) orelse return cement.errorTuple(env, error.OutOfMemory);
    @memcpy(out.slice, upper);
    return cement.okTuple(env, out.term);
}

// 5. Optional cement.make helper (Zig struct -> Elixir map)
fn textStatsNif(env: cement.env, argc: c_int, args: [*c]const e.ErlNifTerm) callconv(.c) e.ErlNifTerm {
    if (argc != 1) return cement.badarg(env);
    const input = cement.inspectBinary(env, args[0]) orelse return cement.badarg(env);

    const stats = showcase.countStats(input);
    return cement.make(stats, .{ .env = env }).v;
}

const exported_nifs = [_]e.ErlNifFunc{
    .{ .name = "hash_password", .arity = 3, .fptr = hashPasswordNif, .flags = 0 },
    .{ .name = "hash_password!", .arity = 3, .fptr = hashPasswordBangNif, .flags = 0 },
    .{ .name = "verify_password", .arity = 4, .fptr = verifyPasswordNif, .flags = 0 },
    .{ .name = "sha256_new", .arity = 0, .fptr = sha256NewNif, .flags = 0 },
    .{ .name = "sha256_update", .arity = 2, .fptr = sha256UpdateNif, .flags = 0 },
    .{ .name = "sha256_final", .arity = 1, .fptr = sha256FinalNif, .flags = 0 },
    .{ .name = "uppercase_alloc", .arity = 1, .fptr = uppercaseAllocNif, .flags = 0 },
    .{ .name = "text_stats", .arity = 1, .fptr = textStatsNif, .flags = 0 },
};

comptime {
    cement.entry.exportNifs(.{
        .name = "Elixir.Showcase",
        .funcs = &exported_nifs,
        .load = onLoad,
    });
}
