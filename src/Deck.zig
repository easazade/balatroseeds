//! A starting deck can contain repeated rank/suit pairs.
const std = @import("std");
const ErraticRng = @import("ErraticRng.zig");
const Seed = @import("Seed.zig");
const Deck = @This();

pub const Rank = enum {
    two,
    three,
    four,
    five,
    six,
    seven,
    eight,
    nine,
    ten,
    jack,
    queen,
    king,
    ace,

    pub fn symbol(self: Rank) u8 {
        return "23456789TJQKA"[std.enums.EnumIndexer(Rank).indexOf(self)];
    }

    pub fn isNaturalFace(self: Rank) bool {
        return switch (self) {
            .jack, .queen, .king => true,
            else => false,
        };
    }
};

pub const Suit = enum {
    clubs,
    diamonds,
    hearts,
    spades,

    pub fn symbol(self: Suit) u8 {
        return "CDHS"[std.enums.EnumIndexer(Suit).indexOf(self)];
    }
};

pub const Card = struct { rank: Rank, suit: Suit };

cards: [52]Card,

/// Sample with replacement in Immolate generation order, before sorting or shuffling.
pub fn erratic(seed: Seed) Deck {
    var rng = ErraticRng.init(seed);
    var deck: Deck = undefined;
    for (&deck.cards) |*card| card.* = fromIndex(rng.nextIndex());
    return deck;
}

/// One-based index from the Erratic RNG.
pub fn fromIndex(choice: u8) Card {
    const suits = [_]Suit{ .clubs, .diamonds, .hearts, .spades };
    // The reference orders rank symbols lexicographically, not by poker value.
    const ranks = [_]Rank{
        .two, .three, .four, .five,  .six, .seven, .eight, .nine,
        .ace, .jack,  .king, .queen, .ten,
    };

    const index = choice - 1;
    return .{ .suit = suits[index / ranks.len], .rank = ranks[index % ranks.len] };
}

pub const Counts = struct {
    const RankCounts = std.enums.EnumArray(Rank, u8);

    by_rank: RankCounts = .initFill(0),
    by_suit: std.enums.EnumArray(Suit, u8) = .initFill(0),
    by_card: std.enums.EnumArray(Suit, RankCounts) = .initFill(.initFill(0)),
    natural_faces: u8 = 0,

    pub fn add(self: *Counts, card: Card) void {
        self.by_rank.getPtr(card.rank).* += 1;
        self.by_suit.getPtr(card.suit).* += 1;
        self.by_card.getPtr(card.suit).getPtr(card.rank).* += 1;
        if (card.rank.isNaturalFace()) self.natural_faces += 1;
    }

    pub fn exact(self: *const Counts, card: Card) u8 {
        return self.by_card.get(card.suit).get(card.rank);
    }

    pub fn maxIdentical(self: *const Counts) u8 {
        var most: u8 = 0;
        for (std.enums.values(Suit)) |suit| {
            for (std.enums.values(Rank)) |rank| {
                most = @max(most, self.exact(.{ .suit = suit, .rank = rank }));
            }
        }
        return most;
    }
};

pub fn counts(self: *const Deck) Counts {
    var result: Counts = .{};
    for (self.cards) |card| result.add(card);
    return result;
}

test "erratic decks match all 52 card choices per Immolate trace in draw order" {
    // Spell out the reference table independently of the generator's lookup.
    const choices = "2C3C4C5C6C7C8C9CACJCKCQCTC" ++
        "2D3D4D5D6D7D8D9DADJDKDQDTD" ++
        "2H3H4H5H6H7H8H9HAHJHKHQHTH" ++
        "2S3S4S5S6S7S8S9SASJSKSQSTS";
    var lines = std.mem.tokenizeScalar(u8, @embedFile("erratic.csv"), '\n');
    _ = lines.next(); // header
    for ([_][]const u8{ "A", "FIRPCJF6", "SNZYYE" }) |name| {
        const deck = erratic(try Seed.parse(name, .manual));
        try std.testing.expectEqual(52, deck.cards.len);
        for (deck.cards, 1..) |card, draw| {
            errdefer std.debug.print("{s} draw {d}\n", .{ name, draw });
            var fields = std.mem.splitScalar(u8, lines.next() orelse return error.MissingDraw, ',');
            try std.testing.expectEqualStrings(name, fields.next().?);
            try std.testing.expectEqual(draw, try std.fmt.parseInt(usize, fields.next().?, 10));
            var tail = std.mem.splitBackwardsScalar(u8, fields.rest(), ',');
            const index = try std.fmt.parseInt(usize, tail.next().?, 10);
            const actual = [2]u8{ card.rank.symbol(), card.suit.symbol() };
            try std.testing.expectEqualStrings(choices[(index - 1) * 2 ..][0..2], &actual);
        }
    }
    try std.testing.expect(lines.next() == null);
}

test "SNZYYE face and suit counts agree with the Immolate trace" {
    const deck = erratic(try Seed.parse("SNZYYE", .manual));
    const totals = deck.counts();
    try std.testing.expectEqual(14, totals.by_rank.get(.king));
    try std.testing.expectEqual(10, totals.by_rank.get(.queen));
    try std.testing.expectEqual(9, totals.by_rank.get(.jack));
    try std.testing.expectEqual(33, totals.natural_faces);
    try std.testing.expectEqual(12, totals.by_suit.get(.clubs));
    try std.testing.expectEqual(11, totals.by_suit.get(.diamonds));
    try std.testing.expectEqual(17, totals.by_suit.get(.hearts));
    try std.testing.expectEqual(12, totals.by_suit.get(.spades));
}

test "7LB2WVPK local regression: every ten is a spade" {
    const deck = erratic(try Seed.parse("7LB2WVPK", .manual));
    const totals = deck.counts();
    try std.testing.expectEqual(52, totals.exact(.{ .rank = .ten, .suit = .spades }));
    try std.testing.expectEqual(0, totals.natural_faces);
}

test "erratic generation repeats independently of preceding seeds" {
    const a = try Seed.parse("A", .manual);
    const b = try Seed.parse("FIRPCJF6", .manual);
    const first = erratic(a);
    try std.testing.expectEqual(first, erratic(a));
    const other = erratic(b);
    try std.testing.expect(!std.meta.eql(first, other));
    try std.testing.expectEqual(first, erratic(a));
    try std.testing.expectEqual(other, erratic(b));
}

test "one of each card gives four of each rank, thirteen per suit and twelve faces" {
    var deck: Deck = undefined;
    var i: usize = 0;
    for (std.enums.values(Suit)) |suit| {
        for (std.enums.values(Rank)) |rank| {
            deck.cards[i] = .{ .rank = rank, .suit = suit };
            i += 1;
        }
    }

    const totals = deck.counts();
    for (std.enums.values(Rank)) |rank| try std.testing.expectEqual(4, totals.by_rank.get(rank));
    for (std.enums.values(Suit)) |suit| try std.testing.expectEqual(13, totals.by_suit.get(suit));
    for (deck.cards) |card| try std.testing.expectEqual(1, totals.exact(card));
    try std.testing.expectEqual(12, totals.natural_faces);
}

test "all sevens count together by rank but separately by suit" {
    var deck: Deck = .{ .cards = @splat(.{ .rank = .seven, .suit = .clubs }) };
    deck.cards[0].suit = .hearts;
    deck.cards[1].suit = .diamonds;
    deck.cards[2].suit = .spades;

    const totals = deck.counts();
    try std.testing.expectEqual(52, totals.by_rank.get(.seven));
    try std.testing.expectEqual(49, totals.by_suit.get(.clubs));
    try std.testing.expectEqual(49, totals.exact(.{ .rank = .seven, .suit = .clubs }));
    try std.testing.expectEqual(1, totals.exact(.{ .rank = .seven, .suit = .hearts }));
    try std.testing.expectEqual(0, totals.natural_faces);
}

test "52 identical queens fill one exact card count" {
    const queen: Card = .{ .rank = .queen, .suit = .hearts };
    const deck: Deck = .{ .cards = @splat(queen) };
    const totals = deck.counts();
    try std.testing.expectEqual(52, totals.by_rank.get(.queen));
    try std.testing.expectEqual(52, totals.by_suit.get(.hearts));
    try std.testing.expectEqual(52, totals.exact(queen));
    try std.testing.expectEqual(0, totals.exact(.{ .rank = .queen, .suit = .clubs }));
    try std.testing.expectEqual(0, totals.exact(.{ .rank = .king, .suit = .hearts }));
    try std.testing.expectEqual(52, totals.natural_faces);
}
