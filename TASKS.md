# Balatro seed finder · task queue

**14 of 14 complete**

Build a Zig CLI to find interesting Balatro Erratic Deck seeds and keep the discoveries worth revisiting.

## Current handoff

[Parallel searches](src/Scan.zig) use one [Store](src/Store.zig) writer. See [progress and resume](README.md#progress-stopping-and-resuming) for CLI examples. [Search.run](src/Search.zig) remains the single-worker correctness reference.

All 30 unit tests and 24 CLI checks passed in Debug and ReleaseFast with Zig 0.17.1. Tested SIGINT, SIGTERM and hard-kill recovery with temporary databases. Resumed run summaries, results and records matched uninterrupted searches. **In-game verification is still pending.** Compare an [independent 52-card capture](docs/compatibility.md#starting-deck-checks) from iOS, PC or PS5 when available.

## Working conventions

Work on one task at a time. Include focused tests and relevant documentation in each task. Run `zig build test` and exercise the affected CLI commands using small ranges and temporary databases. Never start a full scan by default.

After verification, check off the task and update the progress line and handoff. If blocked, record the missing input and what can proceed. Treat [SEEDS.md](SEEDS.md) as a curated journal, not a test oracle.

## Completed history

- [x] **T01 — Bootstrap Zig.** Build, CLI help and smoke test.
- [x] **T02 — Establish the compatibility target.** Platform, version, seed rules and reference sources.
- [x] **T03 — Represent seeds.** Parse, normalize and display seed text.
- [x] **T04 — Model cards and counts.** Ranks, suits, exact cards and natural faces.
- [x] **T05 — Establish RNG test vectors.** Independent reference draws and provenance.
- [x] **T06 — Implement seed initialization.** Check intermediate state against reference values.
- [x] **T07 — Implement random draws.** State updates and bounded draws.
- [x] **T08 — Generate the deck.** Repeatable 52-card Erratic Deck generation, independent of prior seeds.
- [x] **T09 — Inspect and validate decks.** Added `inspect`, tested invalid input and checked three journal claims locally. Independent iOS validation pending.
- [x] **T10 — Search a bounded range.** Reversible keys, combined filters, limits, best ties and actual coverage. Checked against `inspect`, including no matches and early stops.
- [x] **T11 — Save results and bookmarks.** SQLite runs, checked ranges, versioned finds, decks, counts, comparable best ties, bookmarks, notes and `--no-save`. Tested reopening, overlap, partial coverage and rollback on write failure.
- [x] **T12 — Browse, categorize and export discoveries.** Added titles, tags, favorites, filters, seed details and sourced, versioned starting-card and route claims. Imported 13 journal seeds twice without duplicates and exported repeatable Markdown drafts without modifying [SEEDS.md](SEEDS.md).
- [x] **T13 — Benchmark and parallelize search.** Added bounded CPU batches, ordered reduction, selective early rejection and one writer. Compared outputs with T10 and added differential tests for ties, limits, filters and actual coverage. See [benchmarks](README.md#search-performance).

- [x] **T14 — Show progress and resume searches.** Added stderr progress, atomic prefix checkpoints, clean stops and compatible `--resume` with preserved limits and best ties. Tested rollback, stale writers, resume across worker counts and interruptions.

## Deferred until requested

Distributed searches across Macs, SIMD and Metal acceleration, route simulation and a web dashboard are outside the current queue.
