//! One writer. Checkpoints commit a contiguous prefix and its results together.
const std = @import("std");
const Search = @import("Search.zig");
const Scan = @import("Scan.zig");
const Order = @import("SearchOrder.zig");
const Seed = @import("Seed.zig");
const Deck = @import("Deck.zig");
const Store = @This();
const target = "Erratic/iOS/1.0.1o-Full/unverified";
const finder = "balatroseeds/1";
pub const default_path = "balatro.sqlite3";

const Db = opaque {};
const Stmt = opaque {};
extern fn sqlite3_open([*:0]const u8, *?*Db) c_int;
extern fn sqlite3_close(*Db) c_int;
extern fn sqlite3_exec(*Db, [*:0]const u8, ?*anyopaque, ?*anyopaque, ?*anyopaque) c_int;
extern fn sqlite3_prepare_v2(*Db, [*:0]const u8, c_int, *?*Stmt, ?*anyopaque) c_int;
extern fn sqlite3_finalize(*Stmt) c_int;
extern fn sqlite3_bind_text(*Stmt, c_int, [*]const u8, c_int, ?*const fn (?*anyopaque) callconv(.c) void) c_int;
extern fn sqlite3_bind_int64(*Stmt, c_int, i64) c_int;
extern fn sqlite3_step(*Stmt) c_int;
extern fn sqlite3_column_int64(*Stmt, c_int) i64;
extern fn sqlite3_column_text(*Stmt, c_int) ?[*:0]const u8;
extern fn sqlite3_column_bytes(*Stmt, c_int) c_int;
extern fn sqlite3_last_insert_rowid(*Db) i64;

handle: *Db,
run_id: i64 = 0,

pub fn open(path: [:0]const u8) !Store {
    var handle: ?*Db = null;
    const rc = sqlite3_open(path.ptr, &handle);
    const db: Store = .{ .handle = handle orelse return error.Database };
    errdefer db.close();
    if (rc != 0) return error.Database;
    try db.exec(@embedFile("schema.sql"));
    return db;
}

pub fn close(db: Store) void {
    _ = sqlite3_close(db.handle);
}

pub fn exec(db: Store, sql: [:0]const u8) !void {
    if (sqlite3_exec(db.handle, sql.ptr, null, null, null) != 0) return error.Database;
}

pub const Value = union(enum) {
    text: []const u8,
    int: i64,
    null,

    pub fn optional(s: ?[]const u8) Value {
        return if (s) |v| .{ .text = v } else .null;
    }
};

pub const Rows = struct {
    stmt: *Stmt,

    pub fn close(self: Rows) void {
        _ = sqlite3_finalize(self.stmt);
    }

    pub fn next(self: Rows) !bool {
        return switch (sqlite3_step(self.stmt)) {
            100 => true, // SQLITE_ROW
            101 => false, // SQLITE_DONE
            else => error.Database,
        };
    }

    pub fn int(self: Rows, column: c_int) i64 {
        return sqlite3_column_int64(self.stmt, column);
    }

    // Borrow until next() or close(). Display SQL NULL as an empty string.
    pub fn text(self: Rows, column: c_int) []const u8 {
        const ptr = sqlite3_column_text(self.stmt, column) orelse return "";
        return ptr[0..@intCast(sqlite3_column_bytes(self.stmt, column))];
    }
};

// Bound strings must live until close(). Unbound parameters default to SQL NULL.
pub fn queryRows(db: Store, sql: [:0]const u8, values: []const Value) !Rows {
    var prepared: ?*Stmt = null;
    if (sqlite3_prepare_v2(db.handle, sql.ptr, -1, &prepared, null) != 0) return error.Database;
    const stmt = prepared.?;
    errdefer _ = sqlite3_finalize(stmt);
    for (values, 1..) |v, i| {
        const rc = switch (v) {
            .text => |s| sqlite3_bind_text(stmt, @intCast(i), s.ptr, @intCast(s.len), null),
            .int => |n| sqlite3_bind_int64(stmt, @intCast(i), n),
            .null => continue,
        };
        if (rc != 0) return error.Database;
    }
    return .{ .stmt = stmt };
}

pub fn statement(db: Store, sql: [:0]const u8, values: []const Value) !?i64 {
    const rows = try db.queryRows(sql, values);
    defer rows.close();
    return if (try rows.next()) rows.int(0) else null;
}

const metrics = blk: {
    var fields: [13 + 4 + 52 + 2]Search.Metric = undefined;
    var n: usize = 0;
    for (std.enums.values(Deck.Rank)) |r| {
        fields[n] = .{ .rank = r };
        n += 1;
    }
    for (std.enums.values(Deck.Suit)) |s| {
        fields[n] = .{ .suit = s };
        n += 1;
        for (std.enums.values(Deck.Rank)) |r| {
            fields[n] = .{ .card = .{ .rank = r, .suit = s } };
            n += 1;
        }
    }
    fields[n] = .faces;
    fields[n + 1] = .identical;
    break :blk fields;
};

// Ordering and redundant minima do not change which decks qualify.
fn criteria(filters: []const Search.Filter, out: *std.Io.Writer) !void {
    for (metrics) |field| {
        var minimum: u8 = 0;
        for (filters) |filter| {
            if (std.meta.eql(filter.metric, field)) minimum = @max(filter.minimum, minimum);
        }
        if (minimum > 0) try out.print("{f}>={d};", .{ field, minimum });
    }
}

const RunBuffers = struct { filters: [1024]u8, limit: [20]u8, metric: [16]u8 };

fn runValues(query: Search, buf: *RunBuffers) ![7]Value {
    var filters = std.Io.Writer.fixed(&buf.filters);
    try criteria(query.filters, &filters);
    return .{
        .{ .text = target },
        .{ .text = finder },
        .{ .int = @intCast(query.start) },
        .{ .int = @intCast(query.count) },
        if (query.limit) |v| .{ .text = try std.fmt.bufPrint(&buf.limit, "{d}", .{v}) } else .null,
        .{ .text = filters.buffered() },
        if (query.maximize) |m| .{ .text = try std.fmt.bufPrint(&buf.metric, "{f}", .{m}) } else .null,
    };
}

pub fn begin(db: *Store, query: Search) !void {
    var buf: RunBuffers = undefined;
    const values = try runValues(query, &buf);
    try db.exec("BEGIN IMMEDIATE");
    _ = try db.statement("INSERT INTO runs(target,finder,start,requested,match_limit,filters,maximize) VALUES(?,?,?,?,?,?,?)", &values);
    db.run_id = sqlite3_last_insert_rowid(db.handle);
}

/// A completed run (including one stopped at its limit) cannot be resumed.
pub fn start(db: *Store, scan: *Scan, resume_id: ?i64) !void {
    const id = resume_id orelse {
        try db.begin(scan.query);
        try db.exec("COMMIT");
        return;
    };
    var buf: RunBuffers = undefined;
    const values = try runValues(scan.query, &buf);
    const rows = try db.queryRows(
        \\SELECT checked,matches FROM runs WHERE target=? AND finder=? AND start=? AND requested=?
        \\AND match_limit IS ? AND filters=? AND maximize IS ? AND id=? AND checked<requested
        \\AND (match_limit IS NULL OR matches<CAST(match_limit AS INTEGER))
    , &(values ++ [_]Value{.{ .int = id }}));
    defer rows.close();
    if (!try rows.next()) return error.CannotResume;
    db.run_id = id;
    scan.summary.checked = @intCast(rows.int(0));
    scan.summary.matches = @intCast(rows.int(1));
    if (scan.query.maximize == null) return;
    const winners = try db.queryRows("SELECT seed_index,score FROM pending_winners WHERE run_id=? ORDER BY seed_index", &.{.{ .int = id }});
    defer winners.close();
    while (try winners.next()) {
        const index: u64 = @intCast(winners.int(0));
        const key = try Order.keyAt(index);
        const seed = Order.replay(key);
        try scan.hits.append(scan.allocator, .{ .index = index, .key = key, .seed = seed, .counts = Deck.erratic(seed).counts() });
        scan.summary.best = @intCast(winners.int(1));
        scan.summary.ties += 1;
    }
}

pub fn checkpoint(db: Store, scan: *const Scan, previous: Search.Summary) !void {
    try db.exec("BEGIN IMMEDIATE");
    errdefer db.exec("ROLLBACK") catch {};
    const id: Value = .{ .int = db.run_id };
    // Another process may have resumed the same prefix while we were computing.
    const checked = try db.statement("SELECT checked FROM runs WHERE id=?", &.{id});
    if (checked != @as(i64, @intCast(previous.checked))) return error.CannotResume;
    var summary = scan.summary;
    const hits = scan.hits.items;
    if (scan.query.maximize != null) {
        const improved = previous.best != summary.best;
        if (improved or scan.done()) {
            _ = try db.statement("DELETE FROM pending_winners WHERE run_id=?", &.{id});
        }
        if (!scan.done()) {
            const first = if (improved) 0 else previous.ties;
            for (hits[first..]) |hit| {
                _ = try db.statement("INSERT INTO pending_winners(run_id,seed_index,score) VALUES(?,?,?)", &.{
                    id, .{ .int = @intCast(hit.index) }, .{ .int = summary.best.? },
                });
            }
            // Do not displace completed runs in saved_bests with provisional scores.
            summary.best = null;
            summary.ties = 0;
            return db.finish(summary);
        }
    }
    for (hits) |*hit| try db.emit(hit);
    try db.finish(summary);
}

fn find(db: Store, seed: Seed) !i64 {
    const identity = [_]Value{ .{ .text = target }, .{ .text = finder }, .{ .text = seed.text() } };
    if (try db.statement("SELECT id FROM finds WHERE target=? AND finder=? AND seed=?", &identity)) |id| return id;
    const deck = Deck.erratic(seed);
    const counts = deck.counts();
    var cards: [104]u8 = undefined;
    for (deck.cards, 0..) |card, i| {
        cards[i * 2] = card.rank.symbol();
        cards[i * 2 + 1] = card.suit.symbol();
    }
    var buf: [1024]u8 = undefined;
    var json = std.Io.Writer.fixed(&buf);
    try json.writeByte('{');
    for (metrics, 0..) |field, i| {
        if (i != 0) try json.writeByte(',');
        try json.print("\"{f}\":{d}", .{ field, field.value(&counts) });
    }
    try json.writeByte('}');
    _ = try db.statement("INSERT INTO finds(target,finder,seed,deck,counts) VALUES(?,?,?,?,?)", &(identity ++ [_]Value{ .{ .text = &cards }, .{ .text = json.buffered() } }));
    return sqlite3_last_insert_rowid(db.handle);
}

pub fn emit(db: Store, hit: *const Search.Hit) !void {
    _ = try db.statement("INSERT INTO run_finds(run_id,find_id,seed_index,key) VALUES(?,?,?,?)", &.{
        .{ .int = db.run_id }, .{ .int = try db.find(hit.seed) }, .{ .int = @intCast(hit.index) }, .{ .text = &hit.key },
    });
}

pub fn finish(db: Store, summary: Search.Summary) !void {
    _ = try db.statement("UPDATE runs SET checked=?,matches=?,best=?,ties=? WHERE id=?", &.{
        .{ .int = @intCast(summary.checked) },                  .{ .int = @intCast(summary.matches) },
        if (summary.best) |score| .{ .int = score } else .null, .{ .int = @intCast(summary.ties) },
        .{ .int = db.run_id },
    });
    try db.exec("COMMIT");
}

/// Caller owns the transaction so tags and evidence commit with the bookmark.
pub fn saveBookmark(db: Store, seed: Seed, input: []const u8, note: ?[]const u8) !i64 {
    const id = try db.find(seed);
    _ = try db.statement(
        \\INSERT INTO bookmarks(find_id,input_seed,note) VALUES(?1,?2,coalesce(?3,''))
        \\ON CONFLICT(find_id) DO UPDATE SET note=coalesce(?3,bookmarks.note)
    , &.{ .{ .int = id }, .{ .text = input }, Value.optional(note) });
    return id;
}

fn saveTestRun(db: *Store, query: Search) !void {
    try db.begin(query);
    try db.finish(try query.run(std.testing.allocator, db));
}

fn expectScalar(db: Store, expected: i64, sql: [:0]const u8) !void {
    try std.testing.expectEqual(@as(?i64, expected), try db.statement(sql, &.{}));
}

test "reopen partial run, reuse find across overlaps and manual bookmarks" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [256]u8 = undefined;
    const path = try std.fmt.bufPrintSentinel(&buf, ".zig-cache/tmp/{s}/test.db", .{tmp.sub_path}, 0);
    {
        var db = try open(path);
        defer db.close();
        try db.saveTestRun(.{ .start = 0, .count = 10, .limit = 2 });
        _ = try db.saveBookmark(try Seed.parse("00000001", .manual), "00000001", "Queen's deck");
    }
    var db = try open(path);
    defer db.close();
    try db.expectScalar(2, "SELECT checked FROM runs WHERE requested=10 AND match_limit='2' AND matches=2");
    try db.saveTestRun(.{ .start = 1, .count = 2 });
    _ = try db.saveBookmark(try Seed.parse("ooooooo1", .manual), "ooooooo1", null);
    try db.expectScalar(3, "SELECT count(*) FROM finds");
    try db.expectScalar(2, "SELECT count(*) FROM run_finds l JOIN finds f ON f.id=l.find_id JOIN bookmarks b USING(find_id) WHERE key='00000001' AND seed='OOOOOOO1' AND note='Queen''s deck'");
    try db.expectScalar(1, "SELECT count(*) FROM finds WHERE seed='OOOOOOOO' AND length(deck)=104 AND json_extract(counts,'$.faces')=12 AND json_extract(counts,'$.card:QH')=2");
    _ = try db.saveBookmark(try Seed.parse("abc", .manual), "abc", "short");
    _ = try db.saveBookmark(try Seed.parse("ABC", .manual), "ABC", "edited");
    try db.expectScalar(1, "SELECT count(*) FROM bookmarks WHERE input_seed='abc' AND note='edited'");
}

test "saved bests combine equivalent queries, exclude lower scores and deduplicate ties" {
    var db = try open(":memory:");
    defer db.close();
    const q: Search.Filter = .{ .metric = .{ .rank = .queen }, .minimum = 3 };
    const j: Search.Filter = .{ .metric = .{ .rank = .jack }, .minimum = 5 };
    try db.saveTestRun(.{ .start = 0, .count = 6, .filters = &.{ q, j }, .maximize = .faces });
    try db.saveTestRun(.{ .start = 6, .count = 1, .filters = &.{ j, q }, .maximize = .faces });
    try db.saveTestRun(.{ .start = 6, .count = 5, .filters = &.{ q, j, j }, .maximize = .faces });
    try db.expectScalar(2, "SELECT count(*) FROM saved_bests");
    try db.expectScalar(2, "SELECT count(*) FROM saved_bests WHERE best=14 AND key IN ('00000006','00000009')");
    try db.saveTestRun(.{ .start = 0, .count = 1, .filters = &.{q}, .maximize = .faces });
    try db.saveTestRun(.{ .start = 0, .count = 1, .filters = &.{q}, .maximize = .identical });
    try db.saveTestRun(.{ .start = 0, .count = 1, .filters = &.{.{ .metric = .faces, .minimum = 52 }}, .maximize = .faces });
    try db.expectScalar(4, "SELECT count(*) FROM saved_bests");
    try db.expectScalar(1, "SELECT count(*) FROM runs WHERE checked=1 AND best IS NULL AND matches=0");
}

test "resume after every batch restores the running best and ties without publishing provisional records" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [256]u8 = undefined;
    const path = try std.fmt.bufPrintSentinel(&buf, ".zig-cache/tmp/{s}/resume.db", .{tmp.sub_path}, 0);
    const q: Search.Filter = .{ .metric = .{ .rank = .queen }, .minimum = 3 };
    const j: Search.Filter = .{ .metric = .{ .rank = .jack }, .minimum = 5 };
    var query: Search = .{ .start = 0, .count = 11, .filters = &.{ q, j }, .maximize = .faces };
    var previous: Search.Summary = .{};
    while (previous.checked < query.count) {
        var db = try open(path);
        defer db.close();
        var scan = try Scan.init(query, std.testing.allocator, 1);
        defer scan.deinit();
        scan.chunk_size = 2;
        try db.start(&scan, if (previous.checked == 0) null else 1);
        try std.testing.expectEqual(previous, scan.summary);
        try scan.next(std.testing.io);
        try db.checkpoint(&scan, previous);
        if (!scan.done()) {
            try db.expectScalar(0, "SELECT count(*) FROM finds");
            try db.expectScalar(0, "SELECT count(*) FROM saved_bests");
            try db.expectScalar(@intCast(scan.summary.ties), "SELECT count(*) FROM pending_winners");
        }
        query.filters = &.{ j, q, j };
        previous = scan.summary;
    }
    var db = try open(path);
    defer db.close();
    try db.expectScalar(0, "SELECT count(*) FROM pending_winners");
    try db.expectScalar(1, "SELECT count(*) FROM runs WHERE checked=11 AND matches=4 AND best=14 AND ties=2");
    try db.expectScalar(2, "SELECT count(*) FROM saved_bests WHERE key IN ('00000006','00000009')");
    try db.saveTestRun(query);
    try db.expectScalar(2, "SELECT count(*) FROM run_finds a JOIN run_finds b USING(find_id,seed_index,key) WHERE a.run_id=1 AND b.run_id=2");
}

test "checkpoint failure rolls back only the current batch; incompatible, stale and completed resumes fail" {
    var db = try open(":memory:");
    defer db.close();
    const query: Search = .{ .start = 22, .count = 20, .limit = 5 };
    var scan = try Scan.init(query, std.testing.allocator, 1);
    defer scan.deinit();
    scan.chunk_size = 2;
    try db.start(&scan, null);
    try scan.next(std.testing.io);
    try db.checkpoint(&scan, .{});
    const previous = scan.summary;
    try scan.next(std.testing.io);
    try db.exec("CREATE TRIGGER fail BEFORE INSERT ON run_finds WHEN NEW.seed_index=25 BEGIN SELECT RAISE(ABORT,'failed write'); END");
    try std.testing.expectError(error.Database, db.checkpoint(&scan, previous));
    try db.expectScalar(2, "SELECT checked FROM runs");
    try db.expectScalar(2, "SELECT count(*) FROM finds");
    try db.expectScalar(2, "SELECT count(*) FROM run_finds");
    try db.exec("DROP TRIGGER fail");
    var resumed = try Scan.init(query, std.testing.allocator, 3);
    defer resumed.deinit();
    resumed.query.limit = 6;
    try std.testing.expectError(error.CannotResume, db.start(&resumed, 1));
    resumed.query = query;
    try db.start(&resumed, 1);
    try std.testing.expectEqual(previous, resumed.summary);
    try resumed.next(std.testing.io);
    try db.checkpoint(&resumed, previous);
    try std.testing.expectError(error.CannotResume, db.checkpoint(&scan, previous));
    try std.testing.expectError(error.CannotResume, db.start(&scan, 1));
    try db.expectScalar(5, "SELECT checked FROM runs WHERE matches=5");
    try db.expectScalar(5, "SELECT count(*) FROM run_finds WHERE seed_index BETWEEN 22 AND 26");
}

test "failed link write rolls back run, links and new finds on close" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [256]u8 = undefined;
    const path = try std.fmt.bufPrintSentinel(&buf, ".zig-cache/tmp/{s}/test.db", .{tmp.sub_path}, 0);
    {
        var db = try open(path);
        defer db.close();
        try db.saveTestRun(.{ .start = 0, .count = 1 });
        try db.exec("CREATE TRIGGER fail BEFORE INSERT ON run_finds WHEN NEW.seed_index=2 BEGIN SELECT RAISE(ABORT,'failed write'); END");
        try std.testing.expectError(error.Database, db.saveTestRun(.{ .start = 1, .count = 2 }));
    }
    const db = try open(path);
    defer db.close();
    try db.expectScalar(1, "SELECT count(*) FROM runs");
    try db.expectScalar(1, "SELECT count(*) FROM finds");
    try db.expectScalar(1, "SELECT count(*) FROM run_finds");
}
