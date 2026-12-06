defmodule Showcase do
  @moduledoc """
  Example Elixir module backed by `examples/showcase_nif.zig`.

  Demonstrates zero-copy binaries, result tuples vs raised Zig errors,
  BEAM-backed allocation, GC-managed NIF resources, and struct-to-map conversion.
  """

  use Barnacle.Nif, otp_app: :zig_barnacle, nif: :showcase

  def hash_password(_password, _salt, _rounds), do: :erlang.nif_error(:nif_not_loaded)
  def hash_password!(_password, _salt, _rounds), do: :erlang.nif_error(:nif_not_loaded)
  def verify_password(_password, _salt, _rounds, _expected), do: :erlang.nif_error(:nif_not_loaded)

  def sha256_new, do: :erlang.nif_error(:nif_not_loaded)
  def sha256_update(_handle, _chunk), do: :erlang.nif_error(:nif_not_loaded)
  def sha256_final(_handle), do: :erlang.nif_error(:nif_not_loaded)

  def uppercase_alloc(_input), do: :erlang.nif_error(:nif_not_loaded)
  def text_stats(_input), do: :erlang.nif_error(:nif_not_loaded)
end
