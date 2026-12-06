defmodule BarnacleTest do
  use ExUnit.Case

  test "otp_release returns positive integer" do
    assert is_integer(Barnacle.otp_release())
    assert Barnacle.otp_release() >= 25
  end

  test "host_platform! detects current platform and archive extension" do
    {target, ext} = Barnacle.Zig.host_platform!()
    assert is_binary(target)
    assert ext in ["tar.xz", "zip"]
  end

  test "Barnacle.Zig.resolve! respects explicit :zig option" do
    assert Barnacle.Zig.resolve!(zig: "/custom/path/to/zig") == "/custom/path/to/zig"
  end
end
