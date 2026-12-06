const std = @import("std");
const beam = @import("beam.zig");
const e = @import("erl_nif");

/// Typed wrapper around an `ErlNifResourceType` with optional BEAM GC destructor.
/// Call `open(env, dtor)` once from your NIF `load` callback before `create`/`get`.
pub fn ResourceType(comptime T: type) type {
    // enif_alloc_resource only guarantees pointer-size alignment; pad over-aligned types
    // (such as SIMD crypto states) so alignForward always fits within the resource buffer.
    const needs_padding = @alignOf(T) > @alignOf(usize);
    const alloc_size = if (needs_padding) @sizeOf(T) + @alignOf(T) else @sizeOf(T);

    return struct {
        const Self = @This();

        name: [:0]const u8,
        rt: ?*e.ErlNifResourceType = null,

        pub fn init(comptime name: [:0]const u8) Self {
            return .{ .name = name };
        }

        fn toTypedPtr(raw: *anyopaque) *T {
            if (needs_padding) {
                const addr = std.mem.alignForward(usize, @intFromPtr(raw), @alignOf(T));
                return @ptrFromInt(addr);
            }
            return @ptrCast(@alignCast(raw));
        }

        pub fn open(self: *Self, env: beam.env, comptime dtor: ?fn (*T) void) bool {
            const c_dtor: e.ErlNifResourceDtor = if (dtor) |user_dtor|
                struct {
                    fn call(_: ?*e.ErlNifEnv, obj: ?*anyopaque) callconv(.c) void {
                        user_dtor(toTypedPtr(obj.?));
                    }
                }.call
            else
                null;

            self.rt = e.enif_open_resource_type(
                env,
                null,
                self.name,
                c_dtor,
                e.ERL_NIF_RT_CREATE | e.ERL_NIF_RT_TAKEOVER,
                null,
            );
            return self.rt != null;
        }

        /// Allocates a BEAM-owned resource initialized with `value` and returns its term.
        /// Ownership transfers immediately to the BEAM GC.
        pub fn create(self: *const Self, env: beam.env, value: T) ?e.ErlNifTerm {
            const rt = self.rt orelse return null;
            const raw = e.enif_alloc_resource(rt, alloc_size) orelse return null;
            toTypedPtr(raw).* = value;
            const term = e.enif_make_resource(env, raw);
            // Release our C-side ref so BEAM GC frees the resource when the term is collected.
            e.enif_release_resource(raw);
            return term;
        }

        /// Extracts a mutable pointer to the underlying `T`, or `null` if `term` is not this resource.
        pub fn get(self: *const Self, env: beam.env, term: e.ErlNifTerm) ?*T {
            const rt = self.rt orelse return null;
            var raw: ?*anyopaque = null;
            if (e.enif_get_resource(env, term, rt, &raw) == 0) return null;
            return toTypedPtr(raw.?);
        }
    };
}
