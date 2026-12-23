//! Canonical seed text under the provisional rules in docs/compatibility.md.
const std = @import("std");
const Seed = @This();

pub const max_len = 8;
pub const Origin = enum { manual, generated };

bytes: [max_len]u8 = @splat(0),
len: u8,

/// Use .manual for replay, even for eight-character seeds. It uppercases ASCII
/// letters and maps '0' to 'O'. Use .generated to validate unmodified game output.
pub fn parse(input: []const u8, origin: Origin) error{ InvalidLength, InvalidCharacter }!Seed {
    if (input.len > max_len or (origin == .generated and input.len != max_len))
        return error.InvalidLength;

    var seed: Seed = .{ .len = @intCast(input.len) };
    for (input, 0..) |byte, i| {
        seed.bytes[i] = switch (byte) {
            'A'...'N', 'P'...'Z', '1'...'9' => byte,
            '0', 'O' => if (origin == .manual) 'O' else return error.InvalidCharacter,
            'a'...'z' => if (origin == .manual) std.ascii.toUpper(byte) else return error.InvalidCharacter,
            else => return error.InvalidCharacter,
        };
    }
    return seed;
}

pub fn text(self: *const Seed) []const u8 {
    return self.bytes[0..self.len];
}

pub fn format(self: Seed, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    try writer.writeAll(self.text());
}

test "manual seeds display at their original length, including empty and numeric text" {
    for ([_][]const u8{ "", "1", "1234567", "SNZYYE", "FIRPCJF6" }) |input| {
        const seed = try parse(input, .manual);
        try std.testing.expectFmt(input, "{f}", .{seed});
    }
    try std.testing.expectError(error.InvalidLength, parse("123456789", .manual));
}

test "manual normalization preserves positions and round trips" {
    const seed = try parse("00a0oZ19", .manual);
    try std.testing.expectEqualStrings("OOAOOZ19", seed.text());
    try std.testing.expectEqual(seed, try parse(seed.text(), .manual));
}

test "eight-character manual seeds can have spellings the generator never emits" {
    for ([_][]const u8{ "01234567", "O1234567", "o1234567" }) |input| {
        const seed = try parse(input, .manual);
        try std.testing.expectFmt("O1234567", "{f}", .{seed});
        try std.testing.expectError(error.InvalidCharacter, parse(input, .generated));
    }
}

test "manual input rejects invalid bytes rather than trimming or skipping them" {
    for ([_][]const u8{ " A", "A ", "A B", "A-B", "A\n", "A\x00B", "é" }) |input| {
        try std.testing.expectError(error.InvalidCharacter, parse(input, .manual));
    }
}

test "generated seeds require exactly eight characters without normalization" {
    const seed = try parse("ANPZ1299", .generated);
    try std.testing.expectFmt("ANPZ1299", "{f}", .{seed});
    try std.testing.expectEqual(seed, try parse(seed.text(), .manual));
    for ([_][]const u8{ "", "1234567", "123456789" }) |input| {
        try std.testing.expectError(error.InvalidLength, parse(input, .generated));
    }
    for ([_][]const u8{ "12345670", "a1234567", "1234 678" }) |input| {
        try std.testing.expectError(error.InvalidCharacter, parse(input, .generated));
    }
}
