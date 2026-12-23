//! Single-worker reference search. Only the current best ties need buffering.
const std = @import("std");
const Deck = @import("Deck.zig");
const Seed = @import("Seed.zig");
const Order = @import("SearchOrder.zig");
const Search = @This();

start: u64,
count: u64,
limit: ?u64 = null,
filters: []const Filter = &.{},
maximize: ?Metric = null,

pub const Metric = union(enum) {
    rank: Deck.Rank,
    suit: Deck.Suit,
    card: Deck.Card,
    faces,
    identical,

    pub fn value(self: Metric, counts: *const Deck.Counts) u8 {
        return switch (self) {
            .rank => |rank| counts.by_rank.get(rank),
            .suit => |suit| counts.by_suit.get(suit),
            .card => |card| counts.exact(card),
            .faces => counts.natural_faces,
            .identical => counts.maxIdentical(),
        };
    }

    pub fn format(self: Metric, out: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (self) {
            .rank => |rank| try out.print("rank:{c}", .{rank.symbol()}),
            .suit => |suit| try out.print("suit:{c}", .{suit.symbol()}),
            .card => |card| try out.print("card:{c}{c}", .{ card.rank.symbol(), card.suit.symbol() }),
            .faces, .identical => try out.writeAll(@tagName(self)),
        }
    }
};

pub const Filter = struct { metric: Metric, minimum: u8 };

pub const Hit = struct {
    index: u64,
    key: Order.Key,
    seed: Seed,
    counts: Deck.Counts,
};

pub const Summary = struct {
    checked: u64 = 0,
    matches: u64 = 0,
    best: ?u8 = null,
    ties: u64 = 0,
};

pub fn validate(self: Search) !void {
    if (self.count == 0 or self.start >= Order.size or self.count > Order.size - self.start)
        return error.InvalidRange;
    if (self.limit == 0) return error.InvalidLimit;
    if (self.limit != null and self.maximize != null) return error.LimitedMaximum;
}

pub fn matches(self: Search, counts: *const Deck.Counts) bool {
    for (self.filters) |filter| {
        if (filter.metric.value(counts) < filter.minimum) return false;
    }
    return true;
}

/// Emit matches in index order. For a maximum, never emit a provisional winner.
pub fn run(self: Search, allocator: std.mem.Allocator, sink: anytype) !Summary {
    try self.validate();
    var winners: std.ArrayList(Hit) = .empty;
    defer winners.deinit(allocator);
    var summary: Summary = .{};
    while (summary.checked < self.count) {
        const index = self.start + summary.checked;
        const key = try Order.keyAt(index);
        const seed = try Seed.parse(&key, .manual);
        const deck = Deck.erratic(seed);
        const hit: Hit = .{ .index = index, .key = key, .seed = seed, .counts = deck.counts() };
        summary.checked += 1;
        if (!self.matches(&hit.counts)) continue;
        summary.matches += 1;

        if (self.maximize) |metric| {
            const score = metric.value(&hit.counts);
            if (summary.best) |best| {
                if (score < best) continue;
                if (score > best) winners.clearRetainingCapacity();
            }
            summary.best = score;
            try winners.append(allocator, hit);
        } else {
            try sink.emit(&hit);
            if (self.limit == summary.matches) break;
        }
    }
    summary.ties = winners.items.len;
    for (winners.items) |*hit| try sink.emit(hit);
    return summary;
}

test "52 sevens need not be 52 identical cards" {
    var deck: Deck = .{ .cards = @splat(.{ .rank = .seven, .suit = .clubs }) };
    deck.cards[0].suit = .hearts;
    const sevens: Search = .{ .start = 0, .count = 1, .filters = &.{.{ .metric = .{ .rank = .seven }, .minimum = 52 }} };
    const identical: Search = .{ .start = 0, .count = 1, .filters = &.{.{ .metric = .identical, .minimum = 52 }} };
    try std.testing.expect(sevens.matches(&deck.counts()));
    try std.testing.expect(!identical.matches(&deck.counts()));
    deck.cards[0].suit = .clubs;
    try std.testing.expect(identical.matches(&deck.counts()));
}

test "a range can end at the last key but cannot wrap" {
    try (Search{ .start = Order.size - 1, .count = 1 }).validate();
    for ([_]Search{
        .{ .start = Order.size - 1, .count = 2 },
        .{ .start = Order.size, .count = 1 },
        .{ .start = 1, .count = std.math.maxInt(u64) },
        .{ .start = std.math.maxInt(u64), .count = 2 },
        .{ .start = 0, .count = 0 },
    }) |query| try std.testing.expectError(error.InvalidRange, query.validate());
}
