const std = @import("std");
const Deck = @import("Deck.zig");
const Seed = @import("Seed.zig");
const search = @import("search_cli.zig");
const catalog = @import("catalog_cli.zig");

test {
    _ = Seed;
    _ = Deck;
    _ = @import("ErraticRng.zig");
    _ = @import("SearchOrder.zig");
    _ = @import("Search.zig");
    _ = search;
    _ = catalog;
}

const help =
    \\Balatro seed finder
    \\
    \\Usage: balatro [--help]
    \\       balatro inspect SEED
    \\       balatro search --start I --count N [options]
    \\       balatro bookmark|claim|import-journal|list|show|export [options]
    \\
    \\  inspect SEED  Show the Erratic starting deck and counts (unverified on iOS).
    \\  --help        Show this help and exit.
    \\
    \\
++ search.help ++ "\n" ++ catalog.help;

pub fn main(init: std.process.Init) !u8 {
    return execute(init) catch |err| switch (err) {
        error.Interrupted => return 130,
        error.CannotResume => return usageError(init.io, "Cannot resume: check run ID, database and search settings. The run may already be complete or have advanced.\n"),
        error.InvalidCatalog => usageError(init.io, "Invalid catalog arguments. Try 'balatro --help'.\n"),
        error.Database, error.InvalidJournal, error.NotSaved, error.DraftFile => {
            try std.Io.File.stderr().writeStreamingAll(init.io, switch (err) {
                error.Database => "SQLite operation failed. Check the database path, permissions and locks.\n",
                error.InvalidJournal => "Unexpected bundled journal format. Import rolled back.\n",
                error.NotSaved => "Seed not saved. Use 'inspect' for an unsaved seed.\n",
                error.DraftFile => "Cannot create draft. Choose a new, writable file; existing files are never overwritten.\n",
                else => unreachable,
            });
            return 1;
        },
        else => return err,
    };
}

fn execute(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len <= 1 or (args.len == 2 and std.mem.eql(u8, args[1], "--help"))) {
        try std.Io.File.stdout().writeStreamingAll(init.io, help);
        return 0;
    }
    var buffer: [1024]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    if (std.mem.eql(u8, args[1], "inspect")) {
        if (args.len != 3) return usageError(init.io, "Usage: balatro inspect SEED\n");
        const seed = Seed.parse(args[2], .manual) catch |err| switch (err) {
            error.InvalidLength => return usageError(init.io, "Invalid seed: expected at most 8 characters.\n"),
            error.InvalidCharacter => return usageError(init.io, "Invalid seed: use only ASCII letters and digits.\n"),
        };
        try inspect(&stdout.interface, seed);
    } else if (std.meta.stringToEnum(catalog.Command, args[1])) |cmd| {
        try catalog.run(init, cmd, args[2..], &stdout.interface);
    } else if (std.mem.eql(u8, args[1], "search")) {
        const query = search.parse(init.arena.allocator(), args[2..]) catch |err| switch (err) {
            error.OutOfMemory => return err,
            error.MissingRange => return usageError(init.io, "Search requires --start and --count.\n"),
            error.InvalidRange => return usageError(init.io, "Invalid range: use a positive count and stay within [0, 2251875390625).\n"),
            error.InvalidResume => return usageError(init.io, "--resume needs a positive run ID and cannot be used with --no-save.\n"),
            error.InvalidWorkers => return usageError(init.io, "--workers must be 1-64.\n"),
            error.InvalidLimit => return usageError(init.io, "--limit must be positive.\n"),
            error.LimitedMaximum => return usageError(init.io, "Cannot combine --limit with --maximize: all ties require the full range.\n"),
            error.InvalidNumber => return usageError(init.io, "Expected an unsigned decimal integer within u64 range.\n"),
            error.InvalidMinimum => return usageError(init.io, "Filter minimum must be 0-52.\n"),
            error.MissingValue => return usageError(init.io, "Missing search option value.\n"),
            error.DuplicateOption => return usageError(init.io, "Only filters may be repeated.\n"),
            error.InvalidMetric, error.InvalidOption => return usageError(init.io, "Invalid search option or metric. Try 'balatro --help'.\n"),
        };
        try search.run(query, init.io, init.gpa, &stdout.interface);
    } else return usageError(init.io, "Invalid arguments. Try 'balatro --help'.\n");
    try stdout.interface.flush();
    return 0;
}

fn usageError(io: std.Io, message: []const u8) !u8 {
    try std.Io.File.stderr().writeStreamingAll(io, message);
    return 2;
}

fn inspect(out: *std.Io.Writer, seed: Seed) !void {
    const deck = Deck.erratic(seed);
    const totals = deck.counts();
    try out.print("Seed: {s}\n", .{if (seed.len == 0) "(empty)" else seed.text()});
    try out.writeAll(
        \\Target: Balatro 1.0.1o-Full on iOS (unverified)
        \\Erratic Deck (52 cards, generation order):
        \\
    );
    for (deck.cards, 1..) |card, i| {
        try out.print("{c}{c}", .{ card.rank.symbol(), card.suit.symbol() });
        try out.writeByte(if (i % 13 == 0) '\n' else ' ');
    }
    try out.writeAll("T = 10; C = clubs, D = diamonds, H = hearts, S = spades\n\nRanks:");
    for (std.enums.values(Deck.Rank)) |rank|
        try out.print(" {c}:{d}", .{ rank.symbol(), totals.by_rank.get(rank) });
    try out.writeAll("\nSuits:");
    for (std.enums.values(Deck.Suit)) |suit|
        try out.print(" {c}:{d}", .{ suit.symbol(), totals.by_suit.get(suit) });
    try out.print("\nNatural faces (J/Q/K): {d}\n", .{totals.natural_faces});
}
