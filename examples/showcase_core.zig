const std = @import("std");
const pbkdf2 = std.crypto.pwhash.pbkdf2;
const HmacSha256 = std.crypto.auth.hmac.sha2.HmacSha256;
const Sha256 = std.crypto.hash.sha2.Sha256;

pub const HashError = error{
    OutputBufferTooSmall,
    InvalidRounds,
};

pub fn hashPassword(password: []const u8, salt: []const u8, rounds: u32, out: []u8) HashError![]const u8 {
    if (rounds == 0) return error.InvalidRounds;
    if (out.len < 32) return error.OutputBufferTooSmall;

    pbkdf2(out[0..32], password, salt, rounds, HmacSha256) catch {
        return error.InvalidRounds;
    };
    return out[0..32];
}

pub fn verifyPassword(password: []const u8, salt: []const u8, rounds: u32, expected: []const u8) bool {
    if (expected.len != 32) return false;
    var computed: [32]u8 = undefined;
    const digest = hashPassword(password, salt, rounds, &computed) catch return false;
    return std.crypto.timing_safe.eql([32]u8, digest[0..32].*, expected[0..32].*);
}

pub const StreamingSha256 = struct {
    hasher: Sha256,

    pub fn init() StreamingSha256 {
        return .{ .hasher = Sha256.init(.{}) };
    }

    pub fn update(self: *StreamingSha256, chunk: []const u8) void {
        self.hasher.update(chunk);
    }

    pub fn final(self: *StreamingSha256) [32]u8 {
        // Copy state so calling final() does not corrupt the resource if reused.
        var copy = self.hasher;
        var out: [32]u8 = undefined;
        copy.final(&out);
        return out;
    }

    pub fn deinit(self: *StreamingSha256) void {
        std.crypto.secureZero(u8, std.mem.asBytes(&self.hasher));
    }
};

pub fn uppercaseOwned(allocator: std.mem.Allocator, input: []const u8) ![]u8 {
    const buf = try allocator.alloc(u8, input.len);
    for (input, 0..) |c, i| {
        buf[i] = std.ascii.toUpper(c);
    }
    return buf;
}

pub const TextStats = struct {
    bytes: usize,
    words: usize,
};

pub fn countStats(input: []const u8) TextStats {
    var words: usize = 0;
    var in_word = false;
    for (input) |c| {
        const is_space = std.ascii.isWhitespace(c);
        if (!is_space and !in_word) words += 1;
        in_word = !is_space;
    }
    return .{ .bytes = input.len, .words = words };
}

test "hash and verify password" {
    var out: [32]u8 = undefined;
    const digest = try hashPassword("password", "salt", 1, &out);
    try std.testing.expect(verifyPassword("password", "salt", 1, digest));
    try std.testing.expect(!verifyPassword("wrong", "salt", 1, digest));
    try std.testing.expectError(error.InvalidRounds, hashPassword("password", "salt", 0, &out));
}

test "streaming sha256" {
    var s = StreamingSha256.init();
    defer s.deinit();
    s.update("hello ");
    s.update("barnacle");
    const digest = s.final();
    var expected: [32]u8 = undefined;
    Sha256.hash("hello barnacle", &expected, .{});
    try std.testing.expectEqualSlices(u8, &expected, &digest);
}

test "uppercaseOwned and countStats" {
    const up = try uppercaseOwned(std.testing.allocator, "zig + beam");
    defer std.testing.allocator.free(up);
    try std.testing.expectEqualStrings("ZIG + BEAM", up);

    const stats = countStats("hello  zig\nbeam");
    try std.testing.expectEqual(@as(usize, 15), stats.bytes);
    try std.testing.expectEqual(@as(usize, 3), stats.words);
}
