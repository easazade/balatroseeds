const std = @import("std");

pub fn build(b: *std.Build) void {
    const exe = b.addExecutable(.{
        .name = "balatro",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = b.standardTargetOptions(.{}),
            .optimize = b.standardOptimizeOption(.{}),
        }),
    });
    exe.root_module.link_libc = true;
    exe.root_module.linkSystemLibrary("sqlite3", .{});
    b.installArtifact(exe);

    const run = b.addRunArtifact(exe);
    if (@hasField(std.Build, "args")) {
        if (b.args) |args| run.addArgs(args);
    } else {
        run.addPassthruArgs();
    }
    b.step("run", "Run balatro").dependOn(&run.step);

    const smoke = b.addRunArtifact(exe);
    smoke.addArg("--help");
    smoke.expectStdOutMatch("Usage: balatro");
    smoke.expectStdErrEqual("");
    smoke.expectExitCode(0);
    exe.root_module.addAnonymousImport("erratic.csv", .{
        .root_source_file = b.path("tests/fixtures/erratic.csv"),
    });
    exe.root_module.addAnonymousImport("SEEDS.md", .{ .root_source_file = b.path("SEEDS.md") });
    const unit_tests = b.addTest(.{ .root_module = exe.root_module });
    const run_tests = b.addRunArtifact(unit_tests);
    const test_step = b.step("test", "Run unit and CLI tests");
    test_step.dependOn(&run_tests.step);
    test_step.dependOn(&smoke.step);

    // Cards and counts from the FIRPCJF6 trace in erratic.csv, not an iOS capture.
    const inspect = b.addRunArtifact(exe);
    inspect.addArgs(&.{ "inspect", "firpcjf6" });
    inspect.expectStdOutEqual(
        \\Seed: FIRPCJF6
        \\Target: Balatro 1.0.1o-Full on iOS (unverified)
        \\Erratic Deck (52 cards, generation order):
        \\KC 9H KC TD 6D KS KS QD 3C JD JD 2S KS
        \\5S KS KH TC KS KC 4H KS QC 3C 8H KC 7C
        \\TS 9S 6S 6D 4D KS TC 9C KC KH AH 2S KH
        \\7D KD 8C 5D KD TC KD 8C KD 6S 5H 4D KH
        \\T = 10; C = clubs, D = diamonds, H = hearts, S = spades
        \\
        \\Ranks: 2:2 3:2 4:3 5:3 6:4 7:2 8:3 9:3 T:5 J:2 Q:2 K:20 A:1
        \\Suits: C:15 D:14 H:9 S:14
        \\Natural faces (J/Q/K): 24
        \\
    );
    inspect.expectStdErrEqual("");
    inspect.expectExitCode(0);
    test_step.dependOn(&inspect.step);

    // Small-range expectations from `inspect 00000000` through `inspect 0000000A`.
    const CliCase = struct { args: []const []const u8, output: []const u8 };
    for ([_]CliCase{
        .{
            .args = &.{ "--start", "0", "--count", "10", "--rank", "Q:5", "--suit", "H:11", "--faces", "12", "--card", "QH:2", "--identical", "3", "--limit", "2" },
            .output =
            \\index=0 key=00000000 seed=OOOOOOOO rank:Q=5 suit:H=11 faces=12 card:QH=2 identical=3
            \\index=4 key=00000004 seed=OOOOOOO4 rank:Q=5 suit:H=18 faces=12 card:QH=2 identical=3
            \\Checked 5/10 [0, 5); matches=2
            \\
            ,
        },
        .{
            .args = &.{ "--rank", "Q:3", "--rank", "J:5", "--start", "0", "--count", "11", "--maximize", "faces" },
            .output =
            \\index=6 key=00000006 seed=OOOOOOO6 rank:Q=3 rank:J=5 faces=14
            \\index=9 key=00000009 seed=OOOOOOO9 rank:Q=5 rank:J=6 faces=14
            \\Checked 11/11 [0, 11); matches=4; best faces=14; ties=2
            \\
            ,
        },
        .{
            .args = &.{ "--start", "1", "--count", "10", "--rank", "7:52", "--maximize", "identical" },
            .output = "Checked 10/10 [1, 11); matches=0; no best\n",
        },
        .{
            .args = &.{ "--start", "2251875390624", "--count", "1", "--maximize", "card:QH" },
            .output =
            \\index=2251875390624 key=ZZZZZZZZ seed=ZZZZZZZZ card:QH=0
            \\Checked 1/1 [2251875390624, 2251875390625); matches=1; best card:QH=0; ties=1
            \\
            ,
        },
    }) |case| {
        const search = b.addRunArtifact(exe);
        search.addArgs(&.{ "search", "--no-save" });
        search.addArgs(case.args);
        search.expectStdOutEqual(b.fmt("Erratic Deck: Balatro 1.0.1o-Full on iOS (unverified)\n{s}", .{case.output}));
        search.expectStdErrEqual("");
        search.expectExitCode(0);
        test_step.dependOn(&search.step);
    }

    for ([_]CliCase{
        .{ .args = &.{"import-journal"}, .output = "Processed 13 journal entries\n" },
        .{ .args = &.{ "bookmark", "00a", "--favorite", "--tag", "a", "--tag", "b" }, .output = "Bookmarked seed=OOA\n" },
        .{ .args = &.{ "claim", "00a", "--deck", "Yellow", "--kind", "route", "--source", "notes", "--text", "First shop" }, .output = "Bookmarked seed=OOA\n" },
        .{ .args = &.{ "export", "--favorite", "--status", "reported" }, .output = "# Seed journal draft\n" },
    }) |case| {
        const catalog = b.addRunArtifact(exe);
        catalog.addArgs(case.args);
        catalog.addArgs(&.{ "--db", ":memory:" });
        catalog.expectStdOutEqual(case.output);
        catalog.expectStdErrEqual("");
        catalog.expectExitCode(0);
        test_step.dependOn(&catalog.step);
    }

    const progress = b.addRunArtifact(exe);
    progress.addArgs(&.{ "search", "--start", "0", "--count", "20", "--workers", "2", "--db", ":memory:", "--progress", "--limit", "1" });
    progress.expectStdOutMatch("Checked 1/20 [0, 1); matches=1");
    progress.expectStdErrMatch("seeds/s; ETA 0s");
    progress.expectExitCode(0);
    test_step.dependOn(&progress.step);

    const InvalidCase = struct { args: []const []const u8, message: []const u8 };
    for ([_]InvalidCase{
        .{ .args = &.{ "bookmark", "ABC", "--tag", "" }, .message = "Invalid catalog" },
        .{ .args = &.{ "claim", "ABC", "--kind", "route" }, .message = "Invalid catalog" },
        .{ .args = &.{ "list", "--status", "verified" }, .message = "Invalid catalog" },
        .{ .args = &.{ "export", "--output", "SEEDS.md" }, .message = "Invalid catalog" },
        .{ .args = &.{"inspect"}, .message = "Usage: balatro inspect SEED" },
        .{ .args = &.{ "inspect", "A", "B" }, .message = "Usage: balatro inspect SEED" },
        .{ .args = &.{ "inspect", "A-B" }, .message = "Invalid seed" },
        .{ .args = &.{ "inspect", "123456789" }, .message = "Invalid seed" },
        .{ .args = &.{ "search", "--start", "0" }, .message = "requires --start and --count" },
        .{ .args = &.{ "search", "--start", "0", "--count", "2", "--resume", "1", "--db", ":memory:" }, .message = "Cannot resume" },
        .{ .args = &.{ "search", "--start", "0", "--count", "2", "--workers", "0" }, .message = "--workers must be" },
        .{ .args = &.{ "search", "--start", "1", "--count", "18446744073709551615" }, .message = "Invalid range" },
        .{ .args = &.{ "search", "--start", "0", "--count", "5", "--limit", "1", "--maximize", "faces" }, .message = "Cannot combine" },
    }) |case| {
        const run_invalid = b.addRunArtifact(exe);
        run_invalid.addArgs(case.args);
        run_invalid.expectStdOutEqual("");
        run_invalid.expectStdErrMatch(case.message);
        run_invalid.expectExitCode(2);
        test_step.dependOn(&run_invalid.step);
    }
}
