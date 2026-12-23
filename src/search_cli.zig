const std = @import("std");
const Deck = @import("Deck.zig");
const Search = @import("Search.zig");
const Scan = @import("Scan.zig");
const Store = @import("Store.zig");

pub const help =
    \\  search --start I --count N [filters] [--limit N | --maximize METRIC]
    \\    Check N eight-character keys from decimal index I (0-based, base 35).
    \\    Save to balatro.sqlite3 by default. Use --db PATH or --no-save.
    \\    --workers N uses up to N CPU workers (1-64; default: CPU count capped at 64).
    \\    --progress shows run ID, coverage, seeds/s and ETA on stderr. Ctrl-C stops safely.
    \\    To continue a saved search, repeat its options with --resume RUN_ID.
    \\    Filters are inclusive minimums (0-52); repeat to require all:
    \\      --rank Q:10  --suit S:15  --faces 20  --card TS:3  --identical 4
    \\    Ranks: 23456789TJQKA. Suits: CDHS. Faces: J/Q/K. Identical: same rank AND suit.
    \\    --limit stops after N matches. --maximize returns every best tie among matches.
    \\    METRIC: rank:Q, suit:S, faces, card:TS or identical.
    \\    Keys use 0123456789ABCDEFGHIJKLMNPQRSTUVWXYZ; inspect maps 0 to O.
    \\    Example: balatro search --rank Q:10 --start 0 --count 10000 --limit 5
    \\
;

fn decimal(text: []const u8) !u64 {
    for (text) |byte| if (!std.ascii.isDigit(byte)) return error.InvalidNumber;
    return std.fmt.parseUnsigned(u64, text, 10) catch return error.InvalidNumber;
}

fn symbol(comptime T: type, byte: u8) !T {
    for (std.enums.values(T)) |item| {
        if (item.symbol() == std.ascii.toUpper(byte)) return item;
    }
    return error.InvalidMetric;
}

fn metric(name: []const u8, operand: ?[]const u8) !Search.Metric {
    if (operand) |text| {
        if (std.mem.eql(u8, name, "rank") and text.len == 1)
            return .{ .rank = try symbol(Deck.Rank, text[0]) };
        if (std.mem.eql(u8, name, "suit") and text.len == 1)
            return .{ .suit = try symbol(Deck.Suit, text[0]) };
        if (std.mem.eql(u8, name, "card") and text.len == 2)
            return .{ .card = .{ .rank = try symbol(Deck.Rank, text[0]), .suit = try symbol(Deck.Suit, text[1]) } };
    } else {
        if (std.mem.eql(u8, name, "faces")) return .faces;
        if (std.mem.eql(u8, name, "identical")) return .identical;
    }
    return error.InvalidMetric;
}

const Options = struct {
    query: Search,
    path: ?[:0]const u8,
    workers: ?usize,
    resume_id: ?i64,
    progress: bool,
};

pub fn parse(arena: std.mem.Allocator, args: []const [:0]const u8) !Options {
    var path: ?[:0]const u8 = Store.default_path;
    var storage_set = false;
    var workers: ?usize = null;
    var resume_id: ?i64 = null;
    var progress = false;
    var start: ?u64 = null;
    var count: ?u64 = null;
    var limit: ?u64 = null;
    var maximize: ?Search.Metric = null;
    var filters: std.ArrayList(Search.Filter) = .empty;
    var i: usize = 0;
    while (i < args.len) {
        const name = std.mem.cutPrefix(u8, args[i], "--") orelse return error.InvalidOption;
        i += 1;
        if (std.mem.eql(u8, name, "progress")) {
            if (progress) return error.DuplicateOption;
            progress = true;
            continue;
        }
        if (std.mem.eql(u8, name, "no-save")) {
            if (storage_set) return error.DuplicateOption;
            storage_set = true;
            path = null;
            continue;
        }
        if (i == args.len) return error.MissingValue;
        const arg = args[i];
        i += 1;
        if (std.mem.eql(u8, name, "db")) {
            if (storage_set) return error.DuplicateOption;
            if (arg.len == 0 or std.mem.startsWith(u8, arg, "--")) return error.MissingValue;
            storage_set = true;
            path = arg;
        } else if (std.mem.eql(u8, name, "resume")) {
            if (resume_id != null) return error.DuplicateOption;
            const id = try decimal(arg);
            if (id == 0 or id > std.math.maxInt(i64)) return error.InvalidResume;
            resume_id = @intCast(id);
        } else if (std.mem.eql(u8, name, "workers")) {
            if (workers != null) return error.DuplicateOption;
            workers = try decimal(arg);
            if (workers.? == 0 or workers.? > Scan.max_workers) return error.InvalidWorkers;
        } else if (std.mem.eql(u8, name, "start")) {
            if (start != null) return error.DuplicateOption;
            start = try decimal(arg);
        } else if (std.mem.eql(u8, name, "count")) {
            if (count != null) return error.DuplicateOption;
            count = try decimal(arg);
        } else if (std.mem.eql(u8, name, "limit")) {
            if (limit != null) return error.DuplicateOption;
            limit = try decimal(arg);
        } else if (std.mem.eql(u8, name, "maximize")) {
            if (maximize != null) return error.DuplicateOption;
            maximize = if (std.mem.cutScalar(u8, arg, ':')) |parts|
                try metric(parts[0], parts[1])
            else
                try metric(arg, null);
        } else {
            const parts = std.mem.cutScalar(u8, arg, ':');
            const field = try metric(name, if (parts) |p| p[0] else null);
            const minimum = try decimal(if (parts) |p| p[1] else arg);
            if (minimum > 52) return error.InvalidMinimum;
            try filters.append(arena, .{ .metric = field, .minimum = @intCast(minimum) });
        }
    }
    const query: Search = .{
        .start = start orelse return error.MissingRange,
        .count = count orelse return error.MissingRange,
        .limit = limit,
        .maximize = maximize,
        .filters = filters.items,
    };
    try query.validate();
    if (resume_id != null and path == null) return error.InvalidResume;
    return .{ .query = query, .path = path, .workers = workers, .progress = progress, .resume_id = resume_id };
}

const Printer = struct {
    query: Search,
    out: *std.Io.Writer,

    fn emit(self: Printer, hit: *const Search.Hit) !void {
        try self.out.print("index={d} key={s} seed={f}", .{ hit.index, hit.key, hit.seed });
        for (self.query.filters) |filter| {
            if (self.query.maximize) |field| {
                if (std.meta.eql(filter.metric, field)) continue;
            }
            try self.out.print(" {f}={d}", .{ filter.metric, filter.metric.value(&hit.counts) });
        }
        if (self.query.maximize) |field| {
            try self.out.print(" {f}={d}", .{ field, field.value(&hit.counts) });
        }
        try self.out.writeByte('\n');
    }
};

var interrupted = std.atomic.Value(bool).init(false);

fn interrupt(_: std.posix.SIG) callconv(.c) void {
    interrupted.store(true, .monotonic);
}

const Progress = struct {
    start: std.Io.Timestamp,
    initial: u64,
    last_ms: u64 = 0,

    fn report(self: *Progress, io: std.Io, scan: *const Scan) void {
        const elapsed: u64 = @intCast(@max(1, self.start.durationTo(std.Io.Clock.awake.now(io)).toMilliseconds()));
        if (!scan.done() and elapsed - self.last_ms < 1000) return;
        self.last_ms = elapsed;
        const checked = scan.summary.checked;
        const rate = (checked - self.initial) * 1000 / elapsed;
        const remaining = if (scan.done()) 0 else scan.query.count - checked;
        const eta = std.math.divCeil(u64, remaining, @max(rate, 1)) catch unreachable;
        std.debug.print("Checked {d}/{d}; {d} seeds/s; ETA {d}s\n", .{ checked, scan.query.count, rate, eta });
    }
};

pub fn run(options: Options, io: std.Io, allocator: std.mem.Allocator, out: *std.Io.Writer) !void {
    const query = options.query;
    const workers = options.workers orelse @min(Scan.max_workers, std.Thread.getCpuCount() catch 1);
    var scan = try Scan.init(query, allocator, workers);
    defer scan.deinit();
    var store = if (options.path) |path| try Store.open(path) else null;
    defer if (store) |db| db.close();
    interrupted.store(false, .monotonic);
    const action: std.posix.Sigaction = .{ .handler = .{ .handler = interrupt }, .mask = std.posix.sigemptyset(), .flags = 0 };
    var old_int: std.posix.Sigaction = undefined;
    var old_term: std.posix.Sigaction = undefined;
    std.posix.sigaction(.INT, &action, &old_int);
    defer std.posix.sigaction(.INT, &old_int, null);
    std.posix.sigaction(.TERM, &action, &old_term);
    defer std.posix.sigaction(.TERM, &old_term, null);

    if (store) |*db| {
        try db.start(&scan, options.resume_id);
        if (options.progress) std.debug.print("Run {d}: starting at index {d}\n", .{ db.run_id, query.start + scan.summary.checked });
    }
    var progress: Progress = .{ .start = std.Io.Clock.awake.now(io), .initial = scan.summary.checked };
    try out.writeAll("Erratic Deck: Balatro 1.0.1o-Full on iOS (unverified)\n");
    const printer: Printer = .{ .query = query, .out = out };
    while (!scan.done()) {
        if (interrupted.load(.monotonic)) {
            try out.flush();
            std.debug.print("Stopped after {d}/{d}. ", .{ scan.summary.checked, query.count });
            if (store) |db| {
                std.debug.print("Repeat the command with --resume {d}.\n", .{db.run_id});
            } else std.debug.print("No checkpoint (--no-save).\n", .{});
            return error.Interrupted;
        }
        const previous = scan.summary;
        if (store != null and query.maximize == null) {
            // Aim for at most ~4K writes per checkpoint even for dense searches.
            const per_hit = @max(1, previous.checked / @max(1, previous.matches));
            scan.chunk_size = @min(16384, 4096 / workers * per_hit);
        }
        try scan.next(io);
        if (store) |db| try db.checkpoint(&scan, previous);
        if (query.maximize == null or scan.done()) {
            for (scan.hits.items) |*hit| try printer.emit(hit);
        }
        if (options.progress) progress.report(io, &scan);
    }
    const summary = scan.summary;
    try out.print("Checked {d}/{d} [{d}, {d}); matches={d}", .{
        summary.checked, query.count, query.start, query.start + summary.checked, summary.matches,
    });
    if (query.maximize) |field| {
        if (summary.best) |best| {
            try out.print("; best {f}={d}; ties={d}", .{ field, best, summary.ties });
        } else try out.writeAll("; no best");
    }
    try out.writeByte('\n');
}

test "search rejects malformed criteria, invalid numbers and ambiguous options" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const range = .{ "--start", "0", "--count", "1" };
    try std.testing.expectError(error.MissingRange, parse(a, &.{ "--count", "1" }));
    try std.testing.expectError(error.DuplicateOption, parse(a, &(range ++ .{ "--start", "1" })));
    try std.testing.expectError(error.MissingValue, parse(a, &(range ++ .{"--limit"})));
    try std.testing.expectError(error.DuplicateOption, parse(a, &(range ++ .{ "--db", "results.db", "--no-save" })));
    try std.testing.expectError(error.MissingValue, parse(a, &(range ++ .{ "--db", "--no-save" })));
    try std.testing.expectError(error.InvalidLimit, parse(a, &(range ++ .{ "--limit", "0" })));
    try std.testing.expectError(error.InvalidResume, parse(a, &(range ++ .{ "--resume", "1", "--no-save" })));
    try std.testing.expectError(error.InvalidResume, parse(a, &(range ++ .{ "--resume", "0" })));
    try std.testing.expectError(error.InvalidWorkers, parse(a, &(range ++ .{ "--workers", "65" })));
    try std.testing.expectError(error.DuplicateOption, parse(a, &(range ++ .{ "--progress", "--progress" })));
    try std.testing.expectError(error.InvalidNumber, parse(a, &(range ++ .{ "--limit", "18446744073709551616" })));
    try std.testing.expectError(error.InvalidNumber, parse(a, &(range ++ .{ "--faces", "-1" })));
    try std.testing.expectError(error.InvalidMinimum, parse(a, &(range ++ .{ "--rank", "Q:53" })));
    try std.testing.expectError(error.InvalidMetric, parse(a, &(range ++ .{ "--card", "QX:2" })));
    try std.testing.expectError(error.InvalidMetric, parse(a, &(range ++ .{ "--suit", "H" })));
    try std.testing.expectError(error.InvalidMetric, parse(a, &(range ++ .{ "--maximize", "rank:Q:1" })));
}
