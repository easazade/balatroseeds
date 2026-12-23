//! Erratic stream for the Immolate reference in tests/fixtures/README.md.
//! Matching these traces does not establish compatibility with the iOS build.
const std = @import("std");

const Seed = @import("Seed.zig");

const ErraticRng = @This();

seed_hash: f64,
stream: f64,

pub fn init(seed: Seed) ErraticRng {
    const prefix = "erratic";
    var key: [prefix.len + Seed.max_len]u8 = undefined;
    @memcpy(key[0..prefix.len], prefix);
    @memcpy(key[prefix.len..][0..seed.len], seed.text());
    return .{
        .seed_hash = pseudohash(seed.text()),
        .stream = pseudohash(key[0 .. prefix.len + seed.len]),
    };
}

fn fract(x: f64) f64 {
    return x - @floor(x);
}

fn pseudohash(text: []const u8) f64 {
    @setFloatMode(.strict);
    var hash: f64 = 1;
    var i = text.len;
    while (i > 0) : (i -= 1) {
        const term = 1.1239285023 / hash * @as(f64, @floatFromInt(text[i - 1])) * std.math.pi;
        const position = std.math.pi * @as(f64, @floatFromInt(i));
        // Immolate's OpenCL shift (1 << 32) scaled by 1 in the capture.
        // Keep the split terms: fract(term + position) can round differently.
        const integral = @floor(term + position);
        const fractional = fract(fract(term) + fract(position));
        hash = fract(integral + fractional);
    }
    return hash;
}

/// One-based index into the reference card table, sampled with replacement.
pub fn nextIndex(self: *ErraticRng) u8 {
    return self.draw().index;
}

const Draw = struct { random_seed: f64, unit: f64, index: u8 };

fn draw(self: *ErraticRng) Draw {
    @setFloatMode(.strict);
    const updated = fract(self.stream * 1.72431234 + 2.134453429141);
    self.stream = @round(updated * 1e13) / 1e13;
    const random_seed = (self.stream + self.seed_hash) / 2;
    const unit = firstUnit(random_seed);
    return .{
        .random_seed = random_seed,
        .unit = unit,
        .index = 1 + @as(u8, @intFromFloat(unit * 52)),
    };
}

// Only the named stream persists. Re-seed and warm up the four Lua RNG
// components on every draw, keeping multiplication and addition separate.
fn firstUnit(random_seed: f64) f64 {
    @setFloatMode(.strict);
    var state: [4]u64 = undefined;
    var d = random_seed;
    for (&state, [_]u6{ 1, 6, 9, 17 }) |*word, bits| {
        d = d * std.math.pi + std.math.e;
        word.* = @bitCast(d);
        const minimum = @as(u64, 1) << bits;
        if (word.* < minimum) word.* += minimum;
    }
    for (0..10) |_| _ = step(&state);

    // Use the low 52 bits as the significand of a number in [1, 2).
    const bits = (step(&state) & 0x000f_ffff_ffff_ffff) | 0x3ff0_0000_0000_0000;
    return @as(f64, @bitCast(bits)) - 1;
}

fn step(state: *[4]u64) u64 {
    state[0] = component(state[0], 31, 45, 1, 18);
    state[1] = component(state[1], 19, 30, 6, 28);
    state[2] = component(state[2], 24, 48, 9, 7);
    state[3] = component(state[3], 21, 39, 17, 8);
    return state[0] ^ state[1] ^ state[2] ^ state[3];
}

fn component(word: u64, left: u6, right: u6, clear: u6, shift: u6) u64 {
    const mask = ~@as(u64, 0) << clear;
    return (((word << left) ^ word) >> right) ^ ((word & mask) << shift);
}

test "initialization and every successive draw match the Immolate traces" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("erratic.csv"), '\n');
    _ = lines.next(); // header
    for ([_][]const u8{ "A", "FIRPCJF6", "SNZYYE" }) |name| {
        var rng = init(try Seed.parse(name, .manual));
        for (1..53) |number| {
            errdefer std.debug.print("{s} draw {d}\n", .{ name, number });
            var fields = std.mem.splitScalar(u8, lines.next() orelse return error.MissingDraw, ',');
            try std.testing.expectEqualStrings(name, fields.next().?);
            try std.testing.expectEqual(number, try std.fmt.parseInt(usize, fields.next().?, 10));
            try std.testing.expectEqual(try std.fmt.parseFloat(f64, fields.next().?), rng.seed_hash);
            try std.testing.expectEqual(try std.fmt.parseFloat(f64, fields.next().?), rng.stream);

            const result = rng.draw();
            try std.testing.expectEqual(try std.fmt.parseFloat(f64, fields.next().?), rng.stream);
            try std.testing.expectEqual(try std.fmt.parseFloat(f64, fields.next().?), result.random_seed);
            try std.testing.expectEqual(try std.fmt.parseFloat(f64, fields.next().?), result.unit);
            try std.testing.expectEqual(try std.fmt.parseInt(u8, fields.next().?, 10), result.index);
            try std.testing.expect(result.index >= 1 and result.index <= 52);
        }
    }
    try std.testing.expect(lines.next() == null);
}

test "interleaved streams independently reach both one-based endpoints" {
    var a = init(try Seed.parse("A", .manual));
    var b = init(try Seed.parse("FIRPCJF6", .manual));
    for (0..26) |_| {
        _ = a.nextIndex();
        _ = b.nextIndex();
    }
    try std.testing.expectEqual(52, b.nextIndex()); // FIRPCJF6 draw 27
    for (0..3) |_| _ = a.nextIndex();
    try std.testing.expectEqual(1, a.nextIndex()); // A draw 30
}
