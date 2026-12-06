const beam = @import("beam.zig");
const e = @import("erl_nif");

pub const NewBinary = struct {
    term: e.ErlNifTerm,
    slice: []u8,
};

/// Borrows the binary's bytes without copying. Valid only for the duration of the NIF call.
pub fn inspectBinary(env: beam.env, term: e.ErlNifTerm) ?[]const u8 {
    var bin: e.ErlNifBinary = undefined;
    if (e.enif_inspect_binary(env, term, &bin) == 0) return null;
    return bin.data[0..bin.size];
}

/// Allocates a new BEAM binary of `len` bytes. The returned `slice` is uninitialized.
pub fn allocBinary(env: beam.env, len: usize) ?NewBinary {
    var term: e.ErlNifTerm = undefined;
    const ptr = e.enif_make_new_binary(env, len, &term) orelse return null;
    return .{ .term = term, .slice = ptr[0..len] };
}

pub fn makeAtom(env: beam.env, name: []const u8) e.ErlNifTerm {
    return e.enif_make_atom_len(env, name.ptr, name.len);
}

/// Raises an Erlang exception whose reason atom is `@errorName(err)`.
pub fn raiseError(env: beam.env, err: anyerror) e.ErlNifTerm {
    const atom = makeAtom(env, @errorName(err));
    return e.enif_raise_exception(env, atom);
}

/// Returns `{:error, :<@errorName(err)>}`.
pub fn errorTuple(env: beam.env, err: anyerror) e.ErlNifTerm {
    return e.enif_make_tuple2(env, makeAtom(env, "error"), makeAtom(env, @errorName(err)));
}

pub fn okTuple(env: beam.env, value: e.ErlNifTerm) e.ErlNifTerm {
    return e.enif_make_tuple2(env, makeAtom(env, "ok"), value);
}

pub fn badarg(env: beam.env) e.ErlNifTerm {
    return e.enif_make_badarg(env);
}
