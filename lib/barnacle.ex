defmodule Barnacle do
  @moduledoc """
  Zig-first BEAM NIF helper.

  Pairs with the `cement` Zig module exported by this repository's `build.zig`.
  """

  @doc """
  Returns the current Erlang/OTP major release number (e.g. `28`).
  """
  @spec otp_release() :: pos_integer()
  def otp_release do
    :otp_release
    |> :erlang.system_info()
    |> List.to_integer()
  end

  @doc """
  Resolves the NIF shared library path (without extension) for `:erlang.load_nif/2`.
  """
  @spec nif_path(atom(), atom() | String.t()) :: charlist()
  def nif_path(otp_app, lib_name) when is_atom(otp_app) do
    windows? = match?({:win32, :nt}, :os.type())

    name =
      case lib_name do
        a when is_atom(a) ->
          if windows?, do: "#{a}_nif", else: "lib#{a}_nif"

        s when is_binary(s) ->
          s
      end

    # On Windows, Zig installs DLLs to `bin/` rather than `lib/` by default
    subdir = if windows?, do: "bin", else: "lib"

    otp_app
    |> :code.priv_dir()
    |> Path.join(subdir)
    |> Path.join(name)
    |> String.to_charlist()
  end
end
