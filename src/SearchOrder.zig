//! Fixed-width base 35. Keys are not Seed text: '0' occupies the manual 'O' slot.
const std = @import("std");
const Seed = @import("Seed.zig");

pub const alphabet = "0123456789ABCDEFGHIJKLMNPQRSTUVWXYZ";
pub const Key = [Seed.max_len]u8;
pub const size = std.math.pow(u64, alphabet.len, Seed.max_len);

pub fn keyAt(index: u64) error{OutOfRange}!Key {
    if (index >= size) return error.OutOfRange;
    var key: Key = undefined;
    var rest = index;
    for (0..key.len) |i| {
        key[key.len - 1 - i] = alphabet[rest % alphabet.len];
        rest /= alphabet.len;
    }
    return key;
}

/// keyAt already guarantees uppercase base-35 bytes; only zero needs mapping.
pub fn replay(key: Key) Seed {
    var seed: Seed = .{ .bytes = key, .len = key.len };
    for (&seed.bytes) |*c| {
        if (c.* == '0') c.* = 'O';
    }
    return seed;
}

pub fn indexOf(key: []const u8) error{InvalidKey}!u64 {
    if (key.len != Seed.max_len) return error.InvalidKey;
    var index: u64 = 0;
    for (key) |byte| {
        const digit = std.mem.findScalar(u8, alphabet, byte) orelse return error.InvalidKey;
        index = index * alphabet.len + digit;
    }
    return index;
}

test "search order preserves zero padding, carries and endpoints" {
    const cases = .{
        .{ 0, "00000000" },             .{ 10, "0000000A" }, .{ 24, "0000000P" },
        .{ 34, "0000000Z" },            .{ 35, "00000010" }, .{ 489560764860, "7LB2WVPK" },
        .{ 2251875390624, "ZZZZZZZZ" },
    };
    inline for (cases) |case| {
        const key = try keyAt(case[0]);
        try std.testing.expectEqualStrings(case[1], &key);
        try std.testing.expectEqual(case[0], try indexOf(&key));
        try std.testing.expectEqual(try Seed.parse(&key, .manual), replay(key));
    }
    try std.testing.expectError(error.OutOfRange, keyAt(size));
    try std.testing.expectError(error.InvalidKey, indexOf("1"));
    try std.testing.expectError(error.InvalidKey, indexOf("0000000a"));
    const seed = try Seed.parse(&(try keyAt(35)), .manual);
    try std.testing.expectEqualStrings("OOOOOO1O", seed.text());
    try std.testing.expectError(error.InvalidKey, indexOf(seed.text()));
}
