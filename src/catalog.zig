//! Bookmark edits, independent observations and deterministic catalog views.
const std = @import("std");
const Store = @import("Store.zig");
const Seed = @import("Seed.zig");
const Value = Store.Value;
const Writer = std.Io.Writer;

pub const Claim = struct {
    kind: []const u8,
    deck: []const u8,
    description: []const u8,
    source: []const u8,
    status: []const u8 = "reported",
    version: []const u8 = "unknown",

    pub fn save(c: Claim, db: Store, id: i64) !void {
        _ = try db.statement(
            \\INSERT INTO claims(find_id,kind,deck,description,source,status,version)
            \\VALUES(?,?,?,?,?,?,?) ON CONFLICT DO NOTHING
        , &.{ .{ .int = id }, .{ .text = c.kind }, .{ .text = c.deck }, .{ .text = c.description }, .{ .text = c.source }, .{ .text = c.status }, .{ .text = c.version } });
    }
};

pub const Tag = struct {
    name: []const u8,
    remove: bool = false,

    pub fn save(tag: Tag, db: Store, id: i64) !void {
        _ = try db.statement(if (tag.remove)
            "DELETE FROM bookmark_tags WHERE find_id=? AND tag=?"
        else
            "INSERT INTO bookmark_tags(find_id,tag) VALUES(?,?) ON CONFLICT DO NOTHING", &.{ .{ .int = id }, .{ .text = tag.name } });
    }
};

pub const Edit = struct {
    note: ?[]const u8 = null,
    title: ?[]const u8 = null,
    favorite: ?bool = null,
    tags: []const Tag = &.{},
    claim: ?Claim = null,
};

pub fn bookmark(db: Store, seed: Seed, input: []const u8, edit: Edit) !void {
    try db.exec("BEGIN IMMEDIATE");
    errdefer db.exec("ROLLBACK") catch {};
    const id = try db.saveBookmark(seed, input, edit.note);
    if (edit.title != null or edit.favorite != null) {
        _ = try db.statement(
            \\INSERT INTO bookmark_info(find_id,title,favorite) VALUES(?1,?2,coalesce(?3,0))
            \\ON CONFLICT(find_id) DO UPDATE SET title=coalesce(?2,title),favorite=coalesce(?3,favorite)
        , &.{ .{ .int = id }, Value.optional(edit.title), if (edit.favorite) |f| .{ .int = @intFromBool(f) } else .null });
    }
    for (edit.tags) |tag| try tag.save(db, id);
    if (edit.claim) |claim| try claim.save(db, id);
    try db.exec("COMMIT");
}

pub const Filter = struct {
    seed: ?Seed = null,
    bookmarks: bool = false,
    favorite: bool = false,
    tag: ?[]const u8 = null,
    deck: ?[]const u8 = null,
    kind: ?[]const u8 = null,
    status: ?[]const u8 = null,
};

pub const View = enum { list, show, @"export" };

// Use a single EXISTS so a locally reproduced start cannot qualify a reported route.
const selection =
    \\SELECT f.id,f.seed,b.find_id,b.input_seed,b.note,i.title,i.favorite,
    \\ (SELECT group_concat(tag,', ') FROM
    \\   (SELECT tag FROM bookmark_tags WHERE find_id=f.id ORDER BY tag)),
    \\ f.target,f.finder,f.deck,json_extract(f.counts,'$.faces'),
    \\ (SELECT group_concat(summary,', ') FROM
    \\   (SELECT DISTINCT deck||' '||kind||':'||status AS summary FROM claims WHERE find_id=f.id ORDER BY summary))
    \\FROM finds f LEFT JOIN bookmarks b ON b.find_id=f.id LEFT JOIN bookmark_info i ON i.find_id=f.id
    \\WHERE (?1 IS NULL OR f.seed=?1) AND (NOT ?2 OR b.find_id IS NOT NULL) AND (NOT ?3 OR i.favorite=1)
    \\ AND (?4 IS NULL OR EXISTS (SELECT 1 FROM bookmark_tags WHERE find_id=f.id AND tag=?4))
    \\ AND ((?5 IS NULL AND ?6 IS NULL AND ?7 IS NULL) OR EXISTS (
    \\   SELECT 1 FROM claims WHERE find_id=f.id AND (?5 IS NULL OR deck=?5)
    \\     AND (?6 IS NULL OR kind=?6) AND (?7 IS NULL OR status=?7)))
    \\ORDER BY f.seed,f.target,f.finder
;

pub fn browse(db: Store, view: View, filter: Filter, out: *Writer) !usize {
    const rows = try db.queryRows(selection, &.{
        Value.optional(if (filter.seed) |*s| s.text() else null),
        .{ .int = @intFromBool(filter.bookmarks or view == .@"export") },
        .{ .int = @intFromBool(filter.favorite) },
        Value.optional(filter.tag),
        Value.optional(filter.deck),
        Value.optional(filter.kind),
        Value.optional(filter.status),
    });
    defer rows.close();
    if (view == .@"export") try out.writeAll("# Seed journal draft\n");
    var n: usize = 0;
    while (try rows.next()) : (n += 1) {
        const seed = if (rows.text(1).len == 0) "(empty)" else rows.text(1);
        const saved = rows.int(2) != 0;
        const favorite = rows.int(6) != 0;
        const title = rows.text(5);
        const tags = rows.text(7);
        if (view == .list) {
            try out.print("seed={s} erratic-faces={d}", .{ seed, rows.int(11) });
            if (saved) try out.writeAll(if (favorite) " favorite" else " bookmarked");
            if (title.len != 0) try out.print(" | {s}", .{title});
            if (tags.len != 0) try out.print(" | tags: {s}", .{tags});
            if (rows.text(12).len != 0) try out.print(" | {s}", .{rows.text(12)});
            try out.writeByte('\n');
            continue;
        }
        try out.print("\n## `{s}`", .{seed});
        if (title.len != 0) try out.print(" — {s}", .{title});
        try out.writeAll("\n\n");
        if (saved) {
            try out.print("- Bookmark input: `{s}`{s}\n", .{ rows.text(3), if (favorite) " · Favorite" else "" });
            if (tags.len != 0) try out.print("- Tags: {s}\n", .{tags});
            if (rows.text(4).len != 0) try out.print("- Note: {s}\n", .{rows.text(4)});
        }
        try out.print("- Computed Erratic deck only: {d} natural faces · `{s}` · `{s}`\n", .{ rows.int(11), rows.text(8), rows.text(9) });
        if (view == .show) {
            const cards = rows.text(10);
            if (cards.len != 104) return error.Database;
            try out.writeAll("- Stored cards (generation order):\n");
            for (0..52) |i| {
                if (i % 13 == 0) try out.writeAll("  `");
                try out.writeAll(cards[i * 2 ..][0..2]);
                try out.writeAll(if (i % 13 == 12) "`\n" else " ");
            }
            try showCounts(db, rows.int(0), out);
        }
        try showRuns(db, rows.int(0), out);
        try showClaims(db, rows.int(0), out);
    }
    return n;
}

fn showCounts(db: Store, id: i64, out: *Writer) !void {
    const rows = try db.queryRows(
        \\SELECT key,value FROM finds f,json_each(f.counts) WHERE f.id=? AND (key LIKE 'rank:%' OR key LIKE 'suit:%')
    , &.{.{ .int = id }});
    defer rows.close();
    try out.writeAll("- Computed totals:");
    while (try rows.next()) try out.print(" {s}={d}", .{ rows.text(0), rows.int(1) });
    try out.writeByte('\n');
}

fn showRuns(db: Store, id: i64, out: *Writer) !void {
    const rows = try db.queryRows(
        \\SELECT DISTINCT l.key,l.seed_index,r.filters,r.maximize,r.start,r.start+r.checked
        \\FROM run_finds l JOIN runs r ON r.id=l.run_id WHERE l.find_id=? ORDER BY 1,2,3,4,5,6
    , &.{.{ .int = id }});
    defer rows.close();
    while (try rows.next()) {
        try out.print("- Search: key=`{s}` index={d} checked=[{d}, {d})", .{ rows.text(0), rows.int(1), rows.int(4), rows.int(5) });
        if (rows.text(2).len != 0) try out.print(" filters=`{s}`", .{rows.text(2)});
        if (rows.text(3).len != 0) try out.print(" maximize=`{s}`", .{rows.text(3)});
        try out.writeByte('\n');
    }
}

fn showClaims(db: Store, id: i64, out: *Writer) !void {
    const rows = try db.queryRows(
        \\SELECT kind,deck,description,source,status,version FROM claims WHERE find_id=?
        \\ORDER BY kind DESC,deck,description,source,status,version
    , &.{.{ .int = id }});
    defer rows.close();
    while (try rows.next()) {
        const kind = if (std.mem.eql(u8, rows.text(0), "starting")) "Starting cards" else "Route";
        const status = rows.text(4);
        const label = if (std.mem.eql(u8, status, "reported")) "Reported" else if (std.mem.eql(u8, status, "local")) "Reproduced locally" else "Confirmed in-game";
        try out.print("\n### {s} · {s} · {s}\n\nSource: {s} · Game version: {s}\n\n{s}\n", .{ kind, rows.text(1), label, rows.text(3), rows.text(5), rows.text(2) });
    }
}

test "browse finds, edit normalized bookmark, export only bookmarks with actual search coverage" {
    var db = try Store.open(":memory:");
    defer db.close();
    const search: @import("Search.zig") = .{ .start = 0, .count = 10, .limit = 2 };
    try db.begin(search);
    try db.finish(try search.run(std.testing.allocator, db));
    const seed = try Seed.parse("00000001", .manual);
    try bookmark(db, seed, "00000001", .{
        .title = "My deck",
        .note = "Queen's hand",
        .tags = &.{ .{ .name = "trial" }, .{ .name = "Trial" }, .{ .name = "best" } },
    });
    try bookmark(db, seed, "OOOOOOO1", .{ .favorite = true });
    var buf: [4096]u8 = undefined;
    var out = Writer.fixed(&buf);
    try std.testing.expectEqual(2, try browse(db, .list, .{}, &out));
    try std.testing.expectEqual(1, try browse(db, .list, .{ .bookmarks = true }, &out));
    try std.testing.expectEqual(1, try browse(db, .list, .{ .favorite = true, .tag = "TRIAL" }, &out));
    out = Writer.fixed(&buf);
    try std.testing.expectEqual(1, try browse(db, .@"export", .{}, &out));
    for ([_][]const u8{ "## `OOOOOOO1` — My deck", "Bookmark input: `00000001` · Favorite", "Tags: best, trial\n", "Queen's hand", "key=`00000001` index=1 checked=[0, 2)" }) |part|
        try std.testing.expect(std.mem.indexOf(u8, out.buffered(), part) != null);
    try bookmark(db, seed, "OOOOOOO1", .{ .favorite = false, .tags = &.{.{ .name = "Trial", .remove = true }} });
    try std.testing.expectEqual(0, try browse(db, .list, .{ .favorite = true }, &out));
    try std.testing.expectEqual(0, try browse(db, .list, .{ .tag = "trial" }, &out));
    try std.testing.expectEqual(1, try browse(db, .list, .{ .tag = "best" }, &out));
}

test "claims coexist across versions and decks and never change stored Erratic counts" {
    const db = try Store.open(":memory:");
    defer db.close();
    const seed = try Seed.parse("ab", .manual);
    try bookmark(db, seed, "ab", .{});
    const original = try db.statement("SELECT id FROM finds", &.{});
    try db.exec("CREATE TRIGGER immutable BEFORE UPDATE ON finds BEGIN SELECT RAISE(ABORT,'changed deck'); END");
    var claim = Claim{ .kind = "route", .deck = "Yellow", .description = "Try first shop", .source = "friend" };
    try bookmark(db, seed, "ab", .{ .claim = claim });
    try bookmark(db, seed, "AB", .{ .claim = claim });
    claim.status = "in-game";
    claim.source = "capture";
    claim.version = "test build";
    try bookmark(db, seed, "AB", .{ .claim = claim });
    claim.deck = "Ghost";
    claim.kind = "starting";
    try bookmark(db, seed, "AB", .{ .claim = claim });
    try std.testing.expectEqual(original, try db.statement("SELECT DISTINCT find_id FROM claims", &.{}));
    try std.testing.expectEqual(@as(?i64, 3), try db.statement("SELECT count(*) FROM claims", &.{}));
    var buf: [4096]u8 = undefined;
    var out = Writer.fixed(&buf);
    try std.testing.expectEqual(0, try browse(db, .list, .{ .deck = "ghost", .kind = "route" }, &out));
    try std.testing.expectEqual(1, try browse(db, .show, .{ .seed = seed }, &out));
    for ([_][]const u8{ "Computed Erratic deck only", "Starting cards · Ghost · Confirmed in-game", "Route · Yellow · Reported", "Source: capture · Game version: test build" }) |part|
        try std.testing.expect(std.mem.indexOf(u8, out.buffered(), part) != null);
}
