defmodule Mix.Tasks.Barnacle.New do
  @shortdoc "Generates a new standalone Zig NIF project wired to Barnacle/cement"

  @moduledoc """
  Generates a standalone Zig project ready to build a BEAM NIF using `cement`.

  ## Usage

      # From the Elixir project root (creates native/<name>/)
      mix barnacle.new hasher

      # Create inside the current directory (e.g. after `cd native`)
      mix barnacle.new hasher --here

      # Custom options
      mix barnacle.new hasher --dir native --module MyApp.Hasher --barnacle-path ../../barnacle --elixir-stub

  ## Options

    * `--here` - Create `./<name>` in the current working directory instead of `native/<name>`
    * `--dir PATH` - Parent directory to create `<name>` inside
    * `--module NAME` - Elixir module name for `ErlNifEntry.name` (e.g. `MyApp.Hasher`)
    * `--barnacle-path PATH` - Path to the `barnacle` Zig dependency in `build.zig.zon`
    * `--otp N` - Default OTP version in `build.zig` (defaults to current BEAM OTP release)
    * `--elixir-stub` - Also create `lib/<app>/<name>.ex` using `Barnacle.Nif`
  """

  use Mix.Task

  # Zig reserves 0x00000000 and 0xffffffff as invalid package IDs.
  @max_zig_package_id 0xFFFFFFFE

  @switches [
    here: :boolean,
    dir: :string,
    module: :string,
    barnacle_path: :string,
    otp: :integer,
    elixir_stub: :boolean
  ]

  @impl true
  def run(argv) do
    {opts, args, invalid} = OptionParser.parse(argv, strict: @switches)

    if invalid != [] do
      Mix.raise("Invalid options: #{inspect(invalid)}")
    end

    name =
      case args do
        [n] -> validate_name!(n)
        _ -> Mix.raise("Usage: mix barnacle.new <nif_name> [options]")
      end

    in_mix_project? = Mix.Project.get() != nil
    app = if in_mix_project?, do: Mix.Project.config()[:app], else: nil

    parent_dir = resolve_parent_dir(opts)
    target_dir = Path.join(parent_dir, name)

    if File.exists?(target_dir) do
      Mix.raise("Target directory #{inspect(target_dir)} already exists")
    end

    module_name = resolve_module_name(opts[:module], app, name)
    erl_module_name = "Elixir." <> String.trim_leading(module_name, "Elixir.")
    otp = opts[:otp] || Barnacle.otp_release()
    barnacle_path = resolve_barnacle_path(opts[:barnacle_path], target_dir, in_mix_project?)

    File.mkdir_p!(Path.join(target_dir, "src"))

    write_file!(Path.join(target_dir, ".gitignore"), ".zig-cache/\nzig-out/\nzig-pkg/\n")
    write_file!(Path.join(target_dir, "build.zig"), build_zig_template(name, otp))
    write_file!(Path.join(target_dir, "build.zig.zon"), build_zig_zon_template(name, barnacle_path))
    write_file!(Path.join(target_dir, "src/root.zig"), root_zig_template(name))
    write_file!(Path.join(target_dir, "src/nif.zig"), nif_zig_template(name, erl_module_name))

    if opts[:elixir_stub] && app do
      stub_path = Path.join(["lib", to_string(app), "#{name}.ex"])
      File.mkdir_p!(Path.dirname(stub_path))
      write_file!(stub_path, elixir_stub_template(module_name, app, name))
    end

    rel_path = Path.relative_to_cwd(target_dir)

    Mix.shell().info("""

    Created Barnacle Zig NIF project in #{rel_path}/

    Next steps:
      1. Add to mix.exs:

           compilers: [:barnacle | Mix.compilers()],
           barnacle: [
             #{name}: [path: #{inspect(rel_path)}]
           ]

      2. Run Zig unit tests standalone:

           cd #{rel_path} && zig build test

      3. Load in Elixir:

           defmodule #{module_name} do
             use Barnacle.Nif, otp_app: #{inspect(app || :my_app)}, nif: :#{name}
             def add(_a, _b), do: :erlang.nif_error(:nif_not_loaded)
           end
    """)
  end

  defp validate_name!(name) do
    unless Regex.match?(~r/^[a-z][a-z0-9_]*$/, name) do
      Mix.raise("NIF name #{inspect(name)} must match ^[a-z][a-z0-9_]*$")
    end

    name
  end

  defp resolve_parent_dir(opts) do
    cond do
      opts[:dir] -> opts[:dir]
      opts[:here] -> "."
      Path.basename(File.cwd!()) == "native" -> "."
      true -> "native"
    end
  end

  defp resolve_module_name(custom, _app, _name) when is_binary(custom), do: custom

  defp resolve_module_name(nil, nil, name), do: Macro.camelize(name)

  defp resolve_module_name(nil, app, name) do
    "#{Macro.camelize(to_string(app))}.#{Macro.camelize(name)}"
  end

  defp resolve_barnacle_path(custom, _target_dir, _in_mix?) when is_binary(custom), do: custom

  defp resolve_barnacle_path(nil, target_dir, true) do
    deps = Mix.Project.deps_paths()

    dep_path =
      case deps[:zig_barnacle] || deps[:barnacle] do
        nil -> Path.expand("deps/zig_barnacle")
        p -> Path.expand(p)
      end

    if File.dir?(dep_path) do
      relative_path_between(Path.expand(target_dir), dep_path)
    else
      "../../barnacle"
    end
  end

  defp resolve_barnacle_path(nil, _target_dir, false), do: "../barnacle"

  defp relative_path_between(from_dir, to_path) do
    from_parts = Path.split(from_dir)
    to_parts = Path.split(to_path)
    {rem_from, rem_to} = drop_common_prefix(from_parts, to_parts)
    ups = List.duplicate("..", length(rem_from))
    Path.join(ups ++ rem_to)
  end

  defp drop_common_prefix([h | t1], [h | t2]), do: drop_common_prefix(t1, t2)
  defp drop_common_prefix(l1, l2), do: {l1, l2}

  defp write_file!(path, content) do
    File.write!(path, content)
    Mix.shell().info("* creating #{Path.relative_to_cwd(path)}")
  end

  defp build_zig_template(name, otp) do
    """
    const std = @import("std");

    pub fn build(b: *std.Build) void {
        const target = b.standardTargetOptions(.{});
        const optimize = b.standardOptimizeOption(.{});
        const otp = b.option(u32, "otp", "Target Erlang/OTP major version") orelse #{otp};

        const barnacle_dep = b.dependency("barnacle", .{
            .target = target,
            .optimize = optimize,
            .otp = otp,
        });

        const lib_mod = b.addModule("#{name}", .{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
        });

        const nif_mod = b.createModule(.{
            .root_source_file = b.path("src/nif.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "cement", .module = barnacle_dep.module("cement") },
                .{ .name = "erl_nif", .module = barnacle_dep.module("erl_nif") },
                .{ .name = "#{name}", .module = lib_mod },
            },
        });

        const nif_lib = b.addLibrary(.{
            .name = "#{name}_nif",
            .linkage = .dynamic,
            .root_module = nif_mod,
        });
        // BEAM provides enif_* symbols dynamically at load time.
        nif_lib.linker_allow_shlib_undefined = true;

        b.installArtifact(nif_lib);

        const tests = b.addTest(.{
            .root_module = lib_mod,
        });
        const run_tests = b.addRunArtifact(tests);
        const test_step = b.step("test", "Run sans-IO Zig unit tests");
        test_step.dependOn(&run_tests.step);
    }
    """
  end

  defp build_zig_zon_template(name, barnacle_path) do
    pkg_name = "#{name}_nif"
    fingerprint = generate_fingerprint(pkg_name)

    """
    .{
        .name = .#{pkg_name},
        .version = "0.1.0",
        .fingerprint = #{fingerprint},
        .dependencies = .{
            .barnacle = .{
                .path = #{inspect(barnacle_path)},
            },
        },
        .paths = .{
            "build.zig",
            "build.zig.zon",
            "src",
        },
    }
    """
  end

  defp generate_fingerprint(pkg_name) do
    import Bitwise
    crc = :erlang.crc32(pkg_name)
    id = :rand.uniform(@max_zig_package_id)
    fp = (crc <<< 32) ||| id
    "0x" <> String.pad_leading(Integer.to_string(fp, 16) |> String.downcase(), 16, "0")
  end

  defp root_zig_template(_name) do
    """
    const std = @import("std");

    pub fn add(a: i64, b: i64) i64 {
        return a + b;
    }

    test "add works sans-IO" {
        try std.testing.expectEqual(@as(i64, 42), add(40, 2));
    }
    """
  end

  defp nif_zig_template(name, erl_module_name) do
    """
    const cement = @import("cement");
    const e = @import("erl_nif");
    const lib = @import("#{name}");

    fn addNif(env: cement.env, argc: c_int, args: [*c]const e.ErlNifTerm) callconv(.c) e.ErlNifTerm {
        if (argc != 2) return cement.badarg(env);

        var a: i64 = 0;
        var b: i64 = 0;
        if (e.enif_get_int64(env, args[0], &a) == 0) return cement.badarg(env);
        if (e.enif_get_int64(env, args[1], &b) == 0) return cement.badarg(env);

        return e.enif_make_int64(env, lib.add(a, b));
    }

    const exported_nifs = [_]e.ErlNifFunc{
        .{ .name = "add", .arity = 2, .fptr = addNif, .flags = 0 },
    };

    comptime {
        cement.entry.exportNifs(.{
            .name = "#{erl_module_name}",
            .funcs = &exported_nifs,
        });
    }
    """
  end

  defp elixir_stub_template(module_name, app, name) do
    """
    defmodule #{module_name} do
      use Barnacle.Nif, otp_app: #{inspect(app)}, nif: :#{name}

      def add(_a, _b), do: :erlang.nif_error(:nif_not_loaded)
    end
    """
  end
end
