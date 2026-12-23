const std = @import("std");
const catalog = @import("catalog.zig");
const journal = @import("journal.zig");
const Store = @import("Store.zig");
const Seed = @import("Seed.zig");

test {
    _ = catalog;
    _ = journal;
}

pub const help =
    \\  Catalog commands accept --db PATH (default balatro.sqlite3):
    \\    bookmark SEED [--note TEXT] [--title TEXT] [--favorite | --no-favorite]
    \\                  [--tag NAME | --untag NAME]...  (only specified fields change)
    \\    claim SEED --kind KIND --deck NAME --text TEXT --source TEXT
    \\               [--status STATUS] [--version TEXT]  (also bookmarks the seed)
    \\    import-journal   Import the bundled SEEDS.md entries, safe to repeat.
    \\    list [--bookmarks] [filters]   Browse saved finds.
    \\    show SEED         Show saved deck, searches and separate claims.
    \\    export [filters] [--output NEW_FILE]   Markdown bookmarks; default stdout.
    \\    Filters: --seed SEED --favorite --tag NAME --deck NAME --kind KIND --status STATUS
    \\    KIND: starting or route. STATUS: reported (default), local or in-game.
    \\
;

pub const Command = enum { bookmark, claim, @"import-journal", list, show, @"export" };
const Options = struct {
    path: ?[:0]const u8 = null,
    input: ?[]const u8 = null,
    edit: catalog.Edit = .{},
    filter: catalog.Filter = .{},
    output: ?[]const u8 = null,
};

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

fn parse(arena: std.mem.Allocator, cmd: Command, args: []const [:0]const u8) !Options {
    var opts: Options = .{};
    const f = &opts.filter;
    const edit = &opts.edit;
    var tags: std.ArrayList(catalog.Tag) = .empty;
    var text: ?[]const u8 = null;
    var source: ?[]const u8 = null;
    var version: ?[]const u8 = null;
    const browsing = cmd == .list or cmd == .@"export";
    var i: usize = 0;
    if (cmd == .bookmark or cmd == .show or cmd == .claim) {
        if (args.len == 0) return error.InvalidCatalog;
        opts.input = args[0];
        f.seed = Seed.parse(args[0], .manual) catch return error.InvalidCatalog;
        i += 1;
    }
    while (i < args.len) {
        const name = args[i];
        i += 1;
        if (eq(name, "--favorite") or eq(name, "--no-favorite")) {
            const favorite = eq(name, "--favorite");
            if (cmd == .bookmark and edit.favorite == null) {
                edit.favorite = favorite;
            } else if (browsing and favorite and !f.favorite) {
                f.favorite = true;
            } else return error.InvalidCatalog;
            continue;
        }
        if (cmd == .list and eq(name, "--bookmarks") and !f.bookmarks) {
            f.bookmarks = true;
            continue;
        }
        if (i == args.len) return error.InvalidCatalog;
        const arg = args[i];
        i += 1;
        if (std.mem.startsWith(u8, arg, "--")) return error.InvalidCatalog;
        if (eq(name, "--db") and opts.path == null and arg.len > 0) {
            opts.path = arg;
        } else if (cmd == .bookmark and eq(name, "--note") and edit.note == null) {
            edit.note = arg;
        } else if (cmd == .bookmark and eq(name, "--title") and edit.title == null) {
            edit.title = arg;
        } else if (browsing and eq(name, "--seed") and f.seed == null) {
            f.seed = Seed.parse(arg, .manual) catch return error.InvalidCatalog;
        } else if (std.mem.trim(u8, arg, " \t\r\n").len == 0) {
            return error.InvalidCatalog;
        } else if (cmd == .bookmark and (eq(name, "--tag") or eq(name, "--untag"))) {
            try tags.append(arena, .{ .name = arg, .remove = eq(name, "--untag") });
        } else if (browsing and eq(name, "--tag") and f.tag == null) {
            f.tag = arg;
        } else if (cmd == .@"export" and eq(name, "--output") and opts.output == null) {
            if (std.ascii.eqlIgnoreCase(std.fs.path.basename(arg), "SEEDS.md")) return error.InvalidCatalog;
            opts.output = arg;
        } else if ((browsing or cmd == .claim) and eq(name, "--deck") and f.deck == null) {
            f.deck = arg;
        } else if ((browsing or cmd == .claim) and eq(name, "--kind") and f.kind == null) {
            if (!eq(arg, "starting") and !eq(arg, "route")) return error.InvalidCatalog;
            f.kind = arg;
        } else if ((browsing or cmd == .claim) and eq(name, "--status") and f.status == null) {
            if (!eq(arg, "reported") and !eq(arg, "local") and !eq(arg, "in-game")) return error.InvalidCatalog;
            f.status = arg;
        } else if (cmd == .claim and eq(name, "--text") and text == null) {
            text = arg;
        } else if (cmd == .claim and eq(name, "--source") and source == null) {
            source = arg;
        } else if (cmd == .claim and eq(name, "--version") and version == null) {
            version = arg;
        } else return error.InvalidCatalog;
    }
    edit.tags = tags.items;
    if (cmd == .claim) edit.claim = .{
        .kind = f.kind orelse return error.InvalidCatalog,
        .deck = f.deck orelse return error.InvalidCatalog,
        .description = text orelse return error.InvalidCatalog,
        .source = source orelse return error.InvalidCatalog,
        .version = version orelse "unknown",
        .status = f.status orelse "reported",
    };
    return opts;
}

pub fn run(init: std.process.Init, cmd: Command, args: []const [:0]const u8, out: *std.Io.Writer) !void {
    const arena = init.arena.allocator();
    const opts = try parse(arena, cmd, args);
    const db = try Store.open(opts.path orelse Store.default_path);
    defer db.close();
    switch (cmd) {
        .bookmark, .claim => {
            try catalog.bookmark(db, opts.filter.seed.?, opts.input.?, opts.edit);
            try out.print("Bookmarked seed={f}\n", .{opts.filter.seed.?});
        },
        .@"import-journal" => try out.print("Processed {d} journal entries\n", .{try journal.import(db, arena)}),
        .list => _ = try catalog.browse(db, .list, opts.filter, out),
        .show => if (try catalog.browse(db, .show, opts.filter, out) == 0) return error.NotSaved,
        .@"export" => if (opts.output) |path| {
            const file = std.Io.Dir.cwd().createFile(init.io, path, .{ .exclusive = true }) catch return error.DraftFile;
            defer file.close(init.io);
            var buf: [4096]u8 = undefined;
            var draft = file.writerStreaming(init.io, &buf);
            const n = try catalog.browse(db, .@"export", opts.filter, &draft.interface);
            try draft.interface.flush();
            try out.print("Exported {d} bookmarks to {s}\n", .{ n, path });
        } else {
            _ = try catalog.browse(db, .@"export", opts.filter, out);
        },
    }
}
