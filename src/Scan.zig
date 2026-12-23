//! CPU workers own disjoint ranges. Only the coordinator advances coverage.
const std = @import("std");
const Search = @import("Search.zig");
const Deck = @import("Deck.zig");
const Rng = @import("ErraticRng.zig");
const Seed = @import("Seed.zig");
const Order = @import("SearchOrder.zig");
const Scan = @This();

pub const max_workers = 64;

query: Search,
chunk_size: usize = 16384,
allocator: std.mem.Allocator,
jobs: []Job,
summary: Search.Summary = .{},
// Ordered matches for this batch, or all best ties so far for a maximum.
hits: std.ArrayList(Search.Hit) = .empty,

pub fn init(query: Search, allocator: std.mem.Allocator, workers: usize) !Scan {
    try query.validate();
    if (workers == 0 or workers > max_workers) return error.InvalidWorkers;
    const jobs = try allocator.alloc(Job, workers);
    @memset(jobs, .{});
    return .{ .query = query, .allocator = allocator, .jobs = jobs };
}

pub fn deinit(self: *Scan) void {
    for (self.jobs) |*job| job.hits.deinit(self.allocator);
    self.allocator.free(self.jobs);
    self.hits.deinit(self.allocator);
}

pub fn done(self: *const Scan) bool {
    return self.summary.checked == self.query.count or self.query.limit == self.summary.matches;
}

pub fn next(self: *Scan, io: std.Io) !void {
    const q = self.query;
    const start = q.start + self.summary.checked;
    const remaining = q.count - self.summary.checked;
    const size = @min(self.chunk_size, (remaining + self.jobs.len - 1) / self.jobs.len);
    const n = @min(self.jobs.len, (remaining + size - 1) / size);
    const jobs = self.jobs[0..n];
    var futures: [max_workers]std.Io.Future(void) = undefined;
    for (jobs, 0..) |*job, i| {
        var part = q;
        part.start = start + i * size;
        part.count = @min(size, remaining - i * size);
        if (q.limit) |limit| part.limit = limit - self.summary.matches;
        if (i + 1 == n) {
            job.run(self.allocator, part, self.summary.best);
        } else futures[i] = io.async(Job.run, .{ job, self.allocator, part, self.summary.best });
    }
    // Join even speculative workers before propagating an error or reaching a limit.
    for (futures[0 .. n - 1]) |*future| future.await(io);
    if (q.maximize == null) self.hits.clearRetainingCapacity();
    for (jobs) |job| {
        try job.result;
        const hits = job.hits.items;
        if (q.limit) |limit| {
            const needed = limit - self.summary.matches;
            if (hits.len >= needed) {
                try self.hits.appendSlice(self.allocator, hits[0..needed]);
                self.summary.checked = hits[needed - 1].index + 1 - q.start;
                self.summary.matches = limit;
                break;
            }
        }
        self.summary.checked += job.checked;
        self.summary.matches += job.matches;
        if (q.maximize != null) {
            const score = job.best orelse continue;
            if (self.summary.best) |best| {
                if (score < best) continue;
                if (score > best) {
                    self.hits.clearRetainingCapacity();
                    self.summary.ties = 0;
                }
            }
            self.summary.best = score;
            self.summary.ties += hits.len;
        }
        try self.hits.appendSlice(self.allocator, hits);
    }
}

const Job = struct {
    checked: u64 = 0,
    matches: u64 = 0,
    best: ?u8 = null,
    hits: std.ArrayList(Search.Hit) = .empty,
    result: error{OutOfMemory}!void = {},

    fn run(self: *Job, allocator: std.mem.Allocator, q: Search, best: ?u8) void {
        self.* = .{ .best = best, .hits = self.hits };
        self.hits.clearRetainingCapacity();
        self.result = self.search(allocator, q);
    }

    fn search(self: *Job, allocator: std.mem.Allocator, q: Search) !void {
        var gate: ?Search.Filter = null;
        for (q.filters) |filter| {
            // Survivors need a full replay. Skip the prefilter for common cuts.
            const threshold: u8 = switch (filter.metric) {
                .rank => 8,
                .card => 3,
                .suit => 20,
                .faces => 19,
                .identical => continue,
            };
            if (filter.minimum >= threshold and (gate == null or filter.minimum > gate.?.minimum)) gate = filter;
        }
        const gate_metric = if (gate) |g| g.metric else if (q.filters.len == 0) q.maximize else null;
        const table = if (gate_metric) |m| weights(m) else null;
        while (self.checked < q.count) {
            const index = q.start + self.checked;
            self.checked += 1;
            const key = Order.keyAt(index) catch unreachable;
            const seed = Order.replay(key);
            // Without filters every seed counts, even when it cannot tie the best.
            if (q.filters.len == 0 and self.best != null) {
                gate = .{ .metric = q.maximize.?, .minimum = self.best.? };
            }
            if (gate != null and table != null and !qualifies(seed, &table.?, gate.?.minimum)) {
                if (q.filters.len == 0) self.matches += 1;
                continue;
            }
            const counts = Deck.erratic(seed).counts();
            if (!q.matches(&counts)) continue;
            self.matches += 1;
            if (q.maximize) |metric| {
                const score = metric.value(&counts);
                if (self.best) |best| {
                    if (score < best) continue;
                    if (score > best) self.hits.clearRetainingCapacity();
                }
                self.best = score;
            }
            try self.hits.append(allocator, .{ .index = index, .key = key, .seed = seed, .counts = counts });
            if (q.limit == self.matches) break;
        }
    }
};

// A single counter suffices to reject most seeds for selective additive metrics.
fn weights(metric: Search.Metric) ?[53]u8 {
    if (metric == .identical) return null;
    var table: [53]u8 = @splat(0);
    for (1..53) |i| {
        var counts: Deck.Counts = .{};
        counts.add(Deck.fromIndex(@intCast(i)));
        table[i] = metric.value(&counts);
    }
    return table;
}

fn qualifies(seed: Seed, table: *const [53]u8, minimum: u8) bool {
    var rng = Rng.init(seed);
    var misses: u8 = 0;
    for (0..52) |_| {
        misses += 1 - table[rng.nextIndex()];
        if (misses > 52 - minimum) return false;
    }
    return true;
}

test "ordered batches agree with reference including carries, ties, gates and limits" {
    const Reference = struct {
        hits: std.ArrayList(Search.Hit) = .empty,
        pub fn emit(self: *@This(), hit: *const Search.Hit) !void {
            try self.hits.append(std.testing.allocator, hit.*);
        }
    };
    const queen: Search.Filter = .{ .metric = .{ .rank = .queen }, .minimum = 8 };
    for ([_]Search{
        .{ .start = 28, .count = 127, .limit = 42 },
        .{ .start = 0, .count = 750, .filters = &.{queen}, .limit = 9 },
        .{ .start = 0, .count = 203, .maximize = .faces },
        .{ .start = 0, .count = 250, .filters = &.{queen}, .maximize = .identical },
        .{ .start = Order.size - 150, .count = 150, .maximize = .{ .suit = .clubs } },
        .{ .start = 489560764840, .count = 60, .filters = &.{.{ .metric = .{ .card = .{ .rank = .ten, .suit = .spades } }, .minimum = 52 }} },
        .{ .start = 17, .count = 51, .filters = &.{.{ .metric = .faces, .minimum = 52 }}, .maximize = .faces },
    }) |query| {
        var expected: Reference = .{};
        defer expected.hits.deinit(std.testing.allocator);
        const summary = try query.run(std.testing.allocator, &expected);
        for ([_]usize{ 1, 4 }) |workers| {
            var scan = try init(query, std.testing.allocator, workers);
            defer scan.deinit();
            scan.chunk_size = 9;
            var offset: usize = 0;
            while (!scan.done()) {
                try scan.next(std.testing.io);
                if (query.maximize != null and !scan.done()) continue;
                for (scan.hits.items) |hit| {
                    try std.testing.expectEqual(expected.hits.items[offset], hit);
                    offset += 1;
                }
            }
            try std.testing.expectEqual(expected.hits.items.len, offset);
            try std.testing.expectEqual(summary, scan.summary);
        }
    }
}
