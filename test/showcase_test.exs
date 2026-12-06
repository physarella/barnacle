defmodule ShowcaseTest do
  use ExUnit.Case

  @rfc_pbkdf2 Base.decode16!(
                "120FB6CFFCF8B32C43E7225256C4F837A86548C92CCC35480805987CB70BE17B",
                case: :upper
              )

  test "zero-copy password hashing with {:ok, _} / {:error, _} tuples" do
    assert {:ok, @rfc_pbkdf2} = Showcase.hash_password("password", "salt", 1)
    assert Showcase.verify_password("password", "salt", 1, @rfc_pbkdf2)
    refute Showcase.verify_password("wrong", "salt", 1, @rfc_pbkdf2)

    assert {:error, :InvalidRounds} = Showcase.hash_password("password", "salt", 0)
  end

  test "bang variant raises ErlangError with Zig error tag" do
    assert @rfc_pbkdf2 = Showcase.hash_password!("password", "salt", 1)

    err =
      assert_raise ErlangError, fn ->
        Showcase.hash_password!("password", "salt", 0)
      end

    assert err.original == :InvalidRounds
  end

  test "bad arguments raise ArgumentError" do
    assert_raise ArgumentError, fn ->
      Showcase.hash_password(:not_a_binary, "salt", 1)
    end
  end

  test "GC-managed NIF resource streams SHA-256 across calls" do
    expected = :crypto.hash(:sha256, "hello barnacle")

    # Stress-create many handles to verify over-aligned resource padding under BEAM allocator
    for _ <- 1..200 do
      handle = Showcase.sha256_new()
      assert :ok = Showcase.sha256_update(handle, "hello ")
      assert :ok = Showcase.sha256_update(handle, "barnacle")
      assert Showcase.sha256_final(handle) == expected
    end

    assert_raise ArgumentError, fn ->
      Showcase.sha256_update(:not_a_handle, "data")
    end
  end

  test "cement.allocator allocates via BEAM allocator" do
    assert {:ok, "ZIG + BEAM"} = Showcase.uppercase_alloc("zig + beam")
  end

  test "cement.make converts Zig struct into Elixir map" do
    assert %{bytes: 15, words: 3} = Showcase.text_stats("hello  zig\nbeam")
  end
end
