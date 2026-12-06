defmodule Barnacle.Nif do
  @moduledoc """
  Minimal `@on_load` helper for loading a Barnacle-compiled Zig NIF.

  ## Example

      defmodule MyApp.Hasher do
        use Barnacle.Nif, otp_app: :my_app, nif: :hasher

        def hash_password(_password, _salt, _rounds),
          do: :erlang.nif_error(:nif_not_loaded)
      end
  """

  defmacro __using__(opts) do
    otp_app = Keyword.fetch!(opts, :otp_app)
    nif = Keyword.fetch!(opts, :nif)
    lib_name = Keyword.get(opts, :lib_name, nif)
    load_info = Keyword.get(opts, :load_info, 0)

    quote bind_quoted: [otp_app: otp_app, lib_name: lib_name, load_info: load_info] do
      @on_load :__barnacle_load_nif__

      @doc false
      def __barnacle_load_nif__ do
        path = Barnacle.nif_path(unquote(otp_app), unquote(lib_name))
        :erlang.load_nif(path, unquote(Macro.escape(load_info)))
      end
    end
  end
end
