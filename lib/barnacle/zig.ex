defmodule Barnacle.Zig do
  @moduledoc """
  Locates a `zig` executable or optionally downloads a standalone Zig toolchain
  into the project-local `.barnacle/` directory (never into `$HOME`).
  """

  @default_version "0.17.1"
  @index_url "https://ziglang.org/download/index.json"
  @local_dir ".barnacle"

  @doc false
  def default_version, do: @default_version

  @doc """
  Resolves the `zig` executable path in order:

  1. Explicit `opts[:zig]`
  2. `ZIG_EXECUTABLE_PATH` environment variable
  3. System `zig` on `PATH`
  4. Project-local `.barnacle/zig-*/zig(.exe)`
  5. Prompts to download standalone Zig into `.barnacle/`
  """
  @spec resolve!(keyword()) :: String.t()
  def resolve!(opts \\ []) do
    version = Keyword.get(opts, :zig_version, @default_version)

    cond do
      explicit = opts[:zig] ->
        explicit

      (env_path = System.get_env("ZIG_EXECUTABLE_PATH", "")) != "" ->
        env_path

      path_zig = System.find_executable("zig") ->
        path_zig

      local_zig = find_local_zig(version) ->
        local_zig

      true ->
        prompt_or_raise!(version)
    end
  end

  @doc """
  Downloads and extracts a standalone Zig toolchain into `.barnacle/` in the current project.
  """
  @spec install_local!(String.t()) :: String.t()
  def install_local!(version \\ @default_version) do
    {target_key, ext} = host_platform!()
    {:ok, _} = Application.ensure_all_started(:inets)
    {:ok, _} = Application.ensure_all_started(:ssl)

    Mix.shell().info("Fetching Zig release metadata for #{version} (#{target_key})...")
    index_body = http_get!(@index_url)
    {tarball_url, expected_sha} = parse_release_entry!(index_body, version, target_key)

    File.mkdir_p!(@local_dir)
    archive_path = Path.join(@local_dir, "zig-#{target_key}-#{version}.#{ext}")

    Mix.shell().info("Downloading #{tarball_url} -> #{archive_path}")
    archive_bytes = http_get!(tarball_url)

    verify_sha256!(archive_bytes, expected_sha, tarball_url)

    File.write!(archive_path, archive_bytes)

    try do
      extract_archive!(archive_path, @local_dir, ext)
    after
      File.rm(archive_path)
    end

    case find_local_zig(version) do
      nil ->
        Mix.raise("Extracted Zig into #{@local_dir}/ but could not locate the zig binary")

      zig_bin ->
        Mix.shell().info("""
        Installed project-local Zig at #{zig_bin}
        Tip: add `#{@local_dir}/` to your project's .gitignore.
        """)

        zig_bin
    end
  end

  @doc false
  def find_local_zig(version \\ @default_version) do
    exe = if windows?(), do: "zig.exe", else: "zig"

    Path.wildcard(Path.join([@local_dir, "zig-*#{version}*", exe]))
    |> Enum.find(&File.regular?/1)
  end

  defp prompt_or_raise!(version) do
    prompt =
      "Zig was not found on PATH. Download standalone Zig #{version} into project-local `#{@local_dir}/`?"

    if Mix.shell().yes?(prompt) do
      install_local!(version)
    else
      Mix.raise("""
      Zig executable not found.
      Install Zig on PATH, set ZIG_EXECUTABLE_PATH, use the Nix flake.nix template,
      or re-run and accept the project-local `.barnacle/` standalone Zig download.
      """)
    end
  end

  @doc false
  def host_platform! do
    os =
      case :os.type() do
        {:unix, :linux} -> "linux"
        {:unix, :darwin} -> "macos"
        {:unix, :freebsd} -> "freebsd"
        {:win32, :nt} -> "windows"
        other -> Mix.raise("Unsupported OS for automatic Zig download: #{inspect(other)}")
      end

    arch_str = :erlang.system_info(:system_architecture) |> to_string()

    arch =
      cond do
        String.contains?(arch_str, "aarch64") or String.contains?(arch_str, "arm64") ->
          "aarch64"

        # 64-bit Windows OTP still reports "win32" for :system_architecture
        String.contains?(arch_str, "x86_64") or String.contains?(arch_str, "amd64") or
            String.contains?(arch_str, "win32") ->
          "x86_64"

        String.contains?(arch_str, "riscv64") ->
          "riscv64"

        true ->
          Mix.raise("Unsupported CPU architecture for automatic Zig download: #{arch_str}")
      end

    ext = if os == "windows", do: "zip", else: "tar.xz"
    {"#{arch}-#{os}", ext}
  end

  defp http_get!(url) do
    ssl_opts = [
      verify: :verify_peer,
      cacerts: :public_key.cacerts_get(),
      depth: 3,
      customize_hostname_check: [
        match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
      ]
    ]

    case :httpc.request(:get, {String.to_charlist(url), []}, [ssl: ssl_opts], body_format: :binary) do
      {:ok, {{_, 200, _}, _headers, body}} ->
        body

      {:ok, {{_, status, _}, _headers, _body}} ->
        Mix.raise("HTTP GET #{url} failed with status #{status}")

      {:error, reason} ->
        Mix.raise("HTTP GET #{url} failed: #{inspect(reason)}")
    end
  end

  defp parse_release_entry!(index_json, version, target_key) do
    data = JSON.decode!(index_json)

    release =
      Map.get(data, version) ||
        Mix.raise("Zig version #{version} not found in #{@index_url}")

    entry =
      Map.get(release, target_key) ||
        Mix.raise("No Zig #{version} build for platform #{target_key}")

    {Map.fetch!(entry, "tarball"), Map.get(entry, "shasum")}
  end

  defp extract_archive!(archive_path, dest_dir, "zip") do
    case :zip.unzip(String.to_charlist(archive_path), [{:cwd, String.to_charlist(dest_dir)}]) do
      {:ok, _} -> :ok
      {:error, reason} -> Mix.raise("Failed to unzip #{archive_path}: #{inspect(reason)}")
    end
  end

  defp extract_archive!(archive_path, dest_dir, "tar.xz") do
    {output, status} =
      System.cmd("tar", ["-xJf", archive_path, "-C", dest_dir], stderr_to_stdout: true)

    if status != 0 do
      Mix.raise("Failed to extract #{archive_path} (exit #{status}):\n#{output}")
    end
  end

  defp verify_sha256!(_bytes, nil, _url), do: :ok

  defp verify_sha256!(bytes, expected_sha, url) do
    actual_sha = :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

    if actual_sha != expected_sha do
      Mix.raise("SHA-256 mismatch for #{url}: expected #{expected_sha}, got #{actual_sha}")
    end
  end

  defp windows?, do: match?({:win32, :nt}, :os.type())
end
