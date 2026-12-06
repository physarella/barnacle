const e = @import("erl_nif");
const loader = @import("loader.zig");

pub const InitConfig = struct {
    name: [:0]const u8,
    funcs: []const e.ErlNifFunc,
    load: ?*const fn (?*e.ErlNifEnv, [*c]?*anyopaque, e.ErlNifTerm) callconv(.c) c_int = null,
    upgrade: ?*const fn (?*e.ErlNifEnv, [*c]?*anyopaque, [*c]?*anyopaque, e.ErlNifTerm) callconv(.c) c_int = null,
    unload: ?*const fn (?*e.ErlNifEnv, ?*anyopaque) callconv(.c) void = null,
};

pub fn makeEntry(comptime cfg: InitConfig) e.ErlNifEntry {
    return .{
        .major = e.ERL_NIF_MAJOR_VERSION,
        .minor = e.ERL_NIF_MINOR_VERSION,
        .name = cfg.name,
        .num_of_funcs = @intCast(cfg.funcs.len),
        .funcs = @constCast(cfg.funcs.ptr),
        .load = cfg.load orelse loader.blank_load,
        .reload = null,
        .upgrade = cfg.upgrade orelse loader.blank_upgrade,
        .unload = cfg.unload orelse loader.blank_unload,
        .vm_variant = "beam.vanilla",
        .options = 1,
        .sizeof_ErlNifResourceTypeInit = @sizeOf(e.ErlNifResourceTypeInit),
        .min_erts = e.ERL_NIF_MIN_ERTS_VERSION,
    };
}

/// Exports `nif_init` for a NIF module.
/// Invoke inside a `comptime` block: `comptime { cement.entry.exportNifs(.{ ... }); }`.
pub fn exportNifs(comptime cfg: InitConfig) void {
    const S = struct {
        var nif_entry = makeEntry(cfg);

        export fn nif_init() *const e.ErlNifEntry {
            return &nif_entry;
        }
    };
    // Reference S so Zig emits its exported `nif_init` symbol.
    _ = &S.nif_entry;
}
