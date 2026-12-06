defmodule Mix.Tasks.Compile.Barnacle do
  @moduledoc """
  Mix compiler that invokes `zig build` for each NIF configured under `:barnacle`
  in `mix.exs`.

  ## Example `mix.exs`

      def project do
        [
          app: :my_app,
          compilers: [:barnacle | Mix.compilers()],
          barnacle: [
            hasher: [
              path: "native/hasher",
              optimize: :auto,
              otp: 28,
              flags: []
            ]
          ]
        ]
      end
  """

  use Mix.Task.Compiler

  @impl true
  def run(_args) do
    config = Mix.Project.config()
    nifs = Keyword.get(config, :barnacle, [])

    if nifs == [] do
      {:noop, []}
    else
      default_prefix = Path.join(Mix.Project.app_path(), "priv")
      File.mkdir_p!(default_prefix)

      Enum.each(nifs, fn {name, opts} ->
        build_nif!(name, opts, default_prefix)
      end)

      {:ok, []}
    end
  end

  defp build_nif!(name, opts, default_prefix) do
    zig = Barnacle.Zig.resolve!(opts)
    path = Keyword.get(opts, :path, Path.join("native", to_string(name)))
    step = Keyword.get(opts, :step)
    prefix = Keyword.get(opts, :prefix, default_prefix)
    optimize = resolve_optimize(Keyword.get(opts, :optimize, :auto))
    otp = Keyword.get(opts, :otp, Barnacle.otp_release())
    target = Keyword.get(opts, :target)
    extra_flags = Keyword.get(opts, :flags, [])

    unless File.dir?(path) do
      Mix.raise("Barnacle NIF #{inspect(name)}: directory #{inspect(path)} does not exist")
    end

    File.mkdir_p!(prefix)

    args =
      ["build"] ++
        if(step, do: [to_string(step)], else: []) ++
        ["-Doptimize=#{optimize}", "-Dotp=#{otp}"] ++
        if(target, do: ["-Dtarget=#{target}"], else: []) ++
        extra_flags ++
        ["--prefix", prefix]

    {output, status} = System.cmd(zig, args, cd: path, stderr_to_stdout: true)

    if status != 0 do
      Mix.raise("""
      Barnacle failed to build NIF #{inspect(name)} in #{path} (exit #{status}):
      Command: #{zig} #{Enum.join(args, " ")}

      #{output}
      """)
    end
  end

  defp resolve_optimize(:auto) do
    case Mix.env() do
      :prod -> "ReleaseFast"
      _ -> "Debug"
    end
  end

  defp resolve_optimize(mode) when is_binary(mode), do: mode
  defp resolve_optimize(:debug), do: "Debug"
  defp resolve_optimize(:safe), do: "ReleaseSafe"
  defp resolve_optimize(:fast), do: "ReleaseFast"
  defp resolve_optimize(:small), do: "ReleaseSmall"
end
