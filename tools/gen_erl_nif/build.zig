const std = @import("std");
const Translator = @import("translate_c").Translator;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const erts_include = b.option([]const u8, "erts_include", "Path to Erlang ERTS include directory") orelse
        @panic("missing required -Derts_include=/path/to/erts-X/include");
    const header = b.option([]const u8, "header", "Path to erl_nif.h") orelse
        b.fmt("{s}/erl_nif.h", .{erts_include});
    const out_name = b.option([]const u8, "out_name", "Output filename under zig-out/") orelse "erl.zig";

    const translate_c_dep = b.dependency("translate_c", .{
        .target = b.graph.host,
        .optimize = optimize,
    });

    const erl_tc: Translator = .init(translate_c_dep, .{
        .name = "erl",
        .c_source_file = .{ .cwd_relative = header },
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    erl_tc.addSystemIncludePath(.{ .cwd_relative = erts_include });

    const install = b.addInstallFile(erl_tc.output_file, out_name);
    b.getInstallStep().dependOn(&install.step);
}
