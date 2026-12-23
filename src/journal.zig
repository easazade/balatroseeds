//! Narrow reader for the curated journal's face table and per-seed sections.
//! Import the built-in snapshot, never write to the Markdown source.
const std = @import("std");
const mem = std.mem;
const Seed = @import("Seed.zig");
const Store = @import("Store.zig");
const catalog = @import("catalog.zig");
const journal = @embedFile("SEEDS.md");

pub fn import(db: Store, arena: mem.Allocator) !usize {
    try db.exec("BEGIN IMMEDIATE");
    errdefer db.exec("ROLLBACK") catch {};
    // FIRPCJF6 appears in both the face table and Early combos.
    var entries = std.AutoHashMap(i64, void).init(arena);
    defer entries.deinit();
    var sections = mem.splitSequence(u8, journal, "\n## ");
    while (sections.next()) |section| {
        const parts = mem.cutScalar(u8, section, '\n') orelse continue;
        const tag = if (eq(parts[0], "Face cards"))
            "face-cards"
        else if (eq(parts[0], "Identical cards"))
            "identical-cards"
        else if (eq(parts[0], "Early combos"))
            "early-combos"
        else if (eq(parts[0], "Joker collections"))
            "joker-collections"
        else
            continue;
        var headings = mem.splitSequence(u8, parts[1], "\n### ");
        const preamble = headings.first();
        if (eq(tag, "face-cards")) {
            var lines = mem.splitScalar(u8, preamble, '\n');
            while (lines.next()) |line| {
                if (!mem.startsWith(u8, line, "| `")) continue;
                try entries.put(try faceRow(db, arena, line, tag), {});
            }
        }
        while (headings.next()) |entry| {
            try entries.put(try sectionEntry(db, arena, entry, tag), {});
        }
    }
    if (entries.count() != 13) return error.InvalidJournal;
    try db.exec("COMMIT");
    return entries.count();
}

fn eq(a: []const u8, b: []const u8) bool {
    return mem.eql(u8, a, b);
}

fn source(arena: mem.Allocator, ref: []const u8) ![]const u8 {
    const name = if (eq(ref, "[A][a]")) "A" else if (eq(ref, "[B][b]")) "B" else return error.InvalidJournal;
    const footer = mem.cut(u8, journal, if (eq(name, "A")) "\n[a]: " else "\n[b]: ") orelse return error.InvalidJournal;
    const url = mem.sliceTo(footer[1], '\n');
    return std.fmt.allocPrint(arena, "SEEDS.md [{s}]({s})", .{ name, url });
}

fn entryId(db: Store, input: []const u8, title: []const u8, tag: []const u8) !i64 {
    const seed = Seed.parse(input, .manual) catch return error.InvalidJournal;
    const id = try db.saveBookmark(seed, input, null);
    _ = try db.statement(
        \\INSERT INTO bookmark_info(find_id,title) VALUES(?,?)
        \\ON CONFLICT(find_id) DO UPDATE SET title=excluded.title WHERE bookmark_info.title IS NULL
    , &.{ .{ .int = id }, .{ .text = title } });
    try (catalog.Tag{ .name = tag }).save(db, id);
    return id;
}

fn faceRow(db: Store, arena: mem.Allocator, line: []const u8, tag: []const u8) !i64 {
    var fields = mem.splitSequence(u8, mem.trim(u8, line, " |"), " | ");
    var cells: [7][]const u8 = undefined;
    for (&cells) |*cell| cell.* = fields.next() orelse return error.InvalidJournal;
    const seed = mem.trim(u8, cells[0], "`");
    const title = if (mem.cut(u8, cells[5], " · ")) |p| p[0] else cells[5];
    const id = try entryId(db, seed, title, tag);
    try (catalog.Claim{
        .kind = "starting",
        .deck = "Erratic",
        .description = try std.fmt.allocPrint(arena, "{s} Kings, {s} Queens, {s} Jacks = {s} natural faces", .{ cells[1], cells[2], cells[3], mem.trim(u8, cells[4], "*") }),
        .source = try source(arena, cells[6]),
        // Only the documented checks, never infer status from the generated counts.
        .status = if (eq(seed, "SNZYYE") or eq(seed, "FIRPCJF6")) "local" else "reported",
    }).save(db, id);
    return id;
}

fn sectionEntry(db: Store, arena: mem.Allocator, entry: []const u8, tag: []const u8) !i64 {
    const heading = mem.cut(u8, entry, "\n\n") orelse return error.InvalidJournal;
    const body = mem.cut(u8, heading[1], "\n\n") orelse return error.InvalidJournal;
    const deck = mem.cut(u8, mem.trim(u8, body[0], "*"), " · ") orelse return error.InvalidJournal;
    const summary = mem.cutLast(u8, deck[1], " · ") orelse return error.InvalidJournal;
    const id = try entryId(db, heading[0], summary[0], tag);
    const ref = try source(arena, summary[1]);
    var route = summary[0];
    var actions = mem.trim(u8, body[1], "\n");
    if (eq(heading[0], "7LB2WVPK")) {
        // The first-hand claim isn't part of the exact-card check.
        const split = mem.cut(u8, actions, ". ") orelse return error.InvalidJournal;
        try (catalog.Claim{
            .kind = "starting",
            .deck = deck[0],
            .description = try std.fmt.allocPrint(arena, "{s}. {s}", .{ summary[0], split[1] }),
            .source = ref,
            .status = "local",
        }).save(db, id);
        route = split[0];
        actions = "";
    } else if (eq(heading[0], "FIRPCJF6")) {
        route = mem.cutPrefix(u8, route, "20 Kings · ") orelse return error.InvalidJournal;
    }
    try (catalog.Claim{
        .kind = "route",
        .deck = deck[0],
        .description = try std.fmt.allocPrint(arena, "{s} · White Stake assumed; unlocks may matter.{s}{s}", .{ route, if (actions.len == 0) "" else "\n\n", actions }),
        .source = ref,
    }).save(db, id);
    return id;
}

test "two imports preserve edits, source links, reported routes and three local starting checks" {
    const db = try Store.open(":memory:");
    defer db.close();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const seed = try Seed.parse("firpcjf6", .manual);
    try catalog.bookmark(db, seed, "firpcjf6", .{ .note = "keep me", .title = "My Kings", .favorite = true });
    var first: [32768]u8 = undefined;
    var second: [32768]u8 = undefined;
    var draft = std.Io.Writer.fixed(&first);
    try std.testing.expectEqual(13, try import(db, arena.allocator()));
    try std.testing.expectEqual(13, try catalog.browse(db, .@"export", .{}, &draft));
    var again = std.Io.Writer.fixed(&second);
    try std.testing.expectEqual(13, try import(db, arena.allocator()));
    try std.testing.expectEqual(13, try catalog.browse(db, .@"export", .{}, &again));
    try std.testing.expectEqualStrings(draft.buffered(), again.buffered());
    try std.testing.expectEqual(@as(?i64, 15), try db.statement("SELECT count(*) FROM claims WHERE version='unknown' AND source LIKE 'SEEDS.md %https://chatgpt.com/share/%'", &.{}));
    try std.testing.expectEqual(@as(?i64, 14), try db.statement("SELECT count(*) FROM bookmark_tags", &.{}));
    again = std.Io.Writer.fixed(&second);
    try std.testing.expectEqual(3, try catalog.browse(db, .list, .{ .kind = "starting", .status = "local" }, &again));
    try std.testing.expectEqual(0, try catalog.browse(db, .list, .{ .kind = "route", .status = "local" }, &again));
    try std.testing.expectEqual(8, try catalog.browse(db, .list, .{ .kind = "route", .status = "reported" }, &again));
    again = std.Io.Writer.fixed(&second);
    try std.testing.expectEqual(1, try catalog.browse(db, .@"export", .{ .favorite = true, .tag = "early-combos" }, &again));
    for ([_][]const u8{ "My Kings", "`firpcjf6`", "keep me", "Starting cards · Erratic · Reproduced locally", "Route · Erratic · Reported", "Triboulet", "Ankh" }) |part|
        try std.testing.expect(mem.indexOf(u8, again.buffered(), part) != null);
    try std.testing.expect(mem.indexOf(u8, again.buffered(), "ALEEB") == null);
}

test "failed journal entry rolls back earlier entries and leaves database usable" {
    const db = try Store.open(":memory:");
    defer db.close();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try db.exec("CREATE TRIGGER fail BEFORE INSERT ON claims WHEN NEW.deck='Yellow' BEGIN SELECT RAISE(ABORT,'write failed'); END");
    try std.testing.expectError(error.Database, import(db, arena.allocator()));
    try std.testing.expectEqual(@as(?i64, 0), try db.statement("SELECT count(*) FROM finds", &.{}));
    try db.exec("DROP TRIGGER fail");
    try std.testing.expectEqual(13, try import(db, arena.allocator()));
}
