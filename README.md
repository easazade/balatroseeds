# Balatro seed finder

A Zig CLI for inspecting Balatro Erratic Deck seeds and searching bounded ranges for interesting starting decks.

**[User guide: setup through your first saved search](docs/user-guide.md)** · [Search recipes](docs/user-guide.md#search-recipes) · [Stop and resume](docs/user-guide.md#stop-and-resume) · [SQLite dashboard](docs/user-guide.md#sqlite-dashboard)

**[Browse the seed journal →](SEEDS.md)** · 13 finds from the original searches, with starting cards, routes and verification notes.

## Build and run

Tested with **Zig 0.17.1** on Apple Silicon macOS. Requires the system SQLite 3 library (included with macOS). From the project root:

```sh
zig build                         # Build zig-out/bin/balatro
zig build test                    # Run unit and CLI tests
zig build run -- inspect FIRPCJF6  # Run through Zig
./zig-out/bin/balatro inspect 7LB2WVPK
```

`inspect` prints the normalized seed, target version, all 52 cards in generation order, rank and suit totals, and natural faces (Jacks, Queens and Kings). `TS` means ten of spades. Manual seeds accept up to eight ASCII letters or digits; lowercase becomes uppercase and `0` becomes `O`.

**In-game verification pending.** Three journal claims match locally. The same seeds are reported to work on iOS, PC and PS5. A [starting-deck capture](docs/compatibility.md#starting-deck-checks) from any of these platforms can test the generator. Record the platform and game version; the original target remains iOS `1.0.1o-Full`.

## Search a range

```sh
# Stop at the first five decks with at least ten Queens.
./zig-out/bin/balatro search --rank Q:10 --start 0 --count 10000 --limit 5
# Find the most natural faces among decks with at least five Queens, including ties.
./zig-out/bin/balatro search --start 0 --count 1000 --rank Q:5 --maximize faces
# All sevens, regardless of suit.
./zig-out/bin/balatro search --rank 7:52 --start 0 --count 10000
```

`--start` (zero-based decimal index) and `--count` (positive number of seeds) are required. CPU workers scan disjoint chunks; the coordinator reports results in increasing index order. `--workers N` sets a ceiling (1–64, default: CPU count capped at 64). Speculative work beyond `--limit` does not count toward saved coverage. Without filters every deck matches. Combine or repeat filters to require **all** of their minimums (0–52):

| Filter | What counts | `--maximize` metric |
| --- | --- | --- |
| `--rank Q:10` | Queens across all suits | `rank:Q` |
| `--suit S:15` | Spades of any rank | `suit:S` |
| `--faces 20` | Jacks, Queens and Kings together | `faces` |
| `--card TS:3` | Tens of spades only | `card:TS` |
| `--identical 4` | Most copies of any one rank/suit pair | `identical` |

Use ranks `23456789TJQKA` and suits `CDHS`. Unlike `--rank 7:52`, `--identical 52` requires every suit **and** rank to match, but the rank need not be seven. To require 52 sevens of hearts, use `--card 7H:52`.

`--limit N` stops after N matches (N > 0). The Queens example reports `Checked 543/10000 [0, 543); matches=5`: index 542 was checked, 543 was not. `--maximize` instead checks the whole range and prints only the best matches, buffering all current ties in memory. Its summary counts all filter matches separately from ties. No matches means no best, not a score of zero. You cannot combine `--limit` and `--maximize`.

### Search performance

Use `zig build -Doptimize=ReleaseFast` for large searches. On an 8-core Apple Silicon Mac, median elapsed seconds over three warm runs of `search --start 0 --count 500000 --no-save` with stdout redirected to a file were:

| Query | Original single worker | `--workers 1` | `--workers 8` |
| --- | ---: | ---: | ---: |
| `--rank Q:10` | 0.83 | 0.61 | 0.13 |
| `--rank 7:52` | 0.83 | 0.11 | 0.02 |
| `--maximize faces` | 0.83 | 0.46 | 0.10 |

With `--workers 8 --progress --db PATH` and a fresh temporary database per query, single runs took 0.21, 0.03 and 0.13 seconds respectively. These short timings are approximate; saving many matches can dominate the runtime. [Scan](src/Scan.zig) rejects impossible candidates early for selective metrics and replays survivors with the full generator. Tests compare against the [single-worker reference](src/Search.zig).

### Progress, stopping and resuming

```sh
./zig-out/bin/balatro search --start 0 --count 50000000 --maximize faces --db trial.sqlite3 --progress
# After Ctrl-C, repeat the query with the run ID printed on stderr (here, 1).
./zig-out/bin/balatro search --start 0 --count 50000000 --maximize faces --db trial.sqlite3 --progress --resume 1
```

`--progress` writes the saved run ID, checked count, average seeds/second for this invocation and estimated seconds remaining to **stderr**. Updates occur at batch boundaries about once a second and on completion. ETA assumes the full range until a limit is reached. Results stay on stdout.

Ctrl-C or SIGTERM lets the current batch finish, then exits with status 130 if work remains. A hard kill can lose the in-flight batch, not prior committed batches. To look up unfinished IDs after a crash:

```sh
sqlite3 trial.sqlite3 'SELECT id,start,requested,checked,filters,maximize,match_limit FROM runs WHERE checked<requested AND (match_limit IS NULL OR matches<CAST(match_limit AS INTEGER));'
```

`--resume ID` requires the same database, range, effective filters, limit, maximum metric, target and finder version. Worker count and progress settings may change. A completed run, including one that reached its limit, cannot resume. `--no-save` has no checkpoints. Ordinary searches print only **new** hits after resuming. A maximum prints all final ties, including any carried over. The final summary covers the whole run. Use the database, not redirected stdout, as the durable record.

### Index, key and replay seed

[Search order](src/SearchOrder.zig) uses eight digits in base 35, most significant first, with alphabet `0123456789ABCDEFGHIJKLMNPQRSTUVWXYZ` (no letter `O`). Indices run from `0` (`00000000`) to `2251875390624` (`ZZZZZZZZ`); ranges past that are rejected. For example, `0000000Z` is 34 and `00000010` is 35. Keep `key` as text to preserve its leading zeros.

The finder passes the key through the same manual rules as `inspect`: `key=0000008J` gives `seed=OOOOOO8J`. Either spelling works with `./zig-out/bin/balatro inspect 0000008J`. Omitting `O` from the key alphabet avoids searching the same manual seed twice. This covers eight-character manual seeds, not shorter inputs or just automatically generated seeds.

## Save results and bookmarks

`search` prints results and saves to `balatro.sqlite3` in the current directory. Use `--db PATH` to select another SQLite file or `--no-save` for stdout only. `inspect` never writes. Without filters or `--maximize`, every checked deck is saved.

```sh
./zig-out/bin/balatro search --start 0 --count 1000 --maximize faces --db trial.sqlite3
./zig-out/bin/balatro bookmark 0000008J --note 'Ten Queens' --db trial.sqlite3
./zig-out/bin/balatro bookmark SNZYYE --note 'Check on iOS'
./zig-out/bin/balatro search --start 0 --count 20 --no-save
sqlite3 trial.sqlite3 'SELECT filters, maximize, best, key, seed FROM saved_bests;'
```

Bookmark any manual seed, even one not found by a search. Repeating the command with `--note` replaces the note; omit it to keep the note or pass `--note ''` to clear it. The first input spelling is retained.

The [schema](src/schema.sql) stores each run's effective filters, requested range, limit and actual coverage `[start, start + checked)`. `run_finds` links each emitted match (only final ties for `--maximize`) to its run, index and eight-character key. Overlapping runs and bookmarks reuse the same normalized seed, target and finder version in `finds`. Decks use 52 consecutive two-character codes in generation order; JSON counts use metric names such as `rank:Q` and `card:QH`.

`saved_bests` shows one row per tied seed **only within saved maximize runs** with the same target, finder version, effective minimums and metric. These are not global records. One writer commits each ordered batch's matches and coverage in the same transaction. A write failure rolls back only that batch. For an unfinished maximum, `pending_winners` holds provisional indices and scores; they do not appear in the catalog or `saved_bests` until the run finishes. Resuming regenerates the current ties from these indices and starts scanning at `start + checked`.

## Browse and export discoveries

All catalog commands use `balatro.sqlite3` unless you pass `--db PATH`. Existing databases keep their searches, first bookmark spellings and notes.

```sh
./zig-out/bin/balatro import-journal
./zig-out/bin/balatro bookmark FIRPCJF6 --title 'Double Triboulet' --tag replay --favorite
./zig-out/bin/balatro list --bookmarks --tag replay
./zig-out/bin/balatro list --kind starting --status local
./zig-out/bin/balatro list --deck Anaglyph --kind route
./zig-out/bin/balatro show firpcjf6
./zig-out/bin/balatro export --favorite --output replay-draft.md
```

- `bookmark` changes only specified fields. Repeat `--tag NAME` and `--untag NAME` to add and remove tags. Use `--no-favorite` to unstar or `--title ''` to clear the title.
- `list` includes all saved finds; `--bookmarks` narrows it to bookmarks. `show SEED` displays the stored Erratic deck, counts, original bookmark input, search keys and actual checked ranges, then the individual claims. Use `inspect` instead for an unsaved seed.
- `list` and `export` accept `--seed SEED`, `--favorite`, `--tag NAME`, `--deck NAME`, `--kind starting|route` and `--status reported|local|in-game`. Filters combine with AND. Tags and deck names ignore ASCII case. Deck, kind and status must match **one claim**: `--kind route --status local` never selects a reported route just because the starting cards were reproduced.
- `export` selects **bookmarks only** and includes all claims for each selected bookmark, in a stable Markdown draft. Without `--output` it prints to stdout. `--output` creates a new file only and refuses `SEEDS.md`. Review the draft before copying anything into the journal.

### Journal import and evidence

`import-journal` reads the [journal](SEEDS.md) bundled at build time, not a file from your working directory. The [reader](src/journal.zig) targets its current face table and seed sections. It imports **13 bookmarks, 7 starting-card claims and 8 route claims** in one transaction. Repeating it adds no duplicates. It restores category tags (`face-cards`, `identical-cards`, `early-combos`, `joker-collections`) without replacing your notes, titles, favorites or other tags. The shared chats are linked as sources; game versions are unknown. Only the [three documented starting checks](docs/compatibility.md#starting-deck-checks) are marked `local`. All routes remain `reported`.

Record a separate observation with `claim`, which also bookmarks the seed:

```sh
./zig-out/bin/balatro claim 00000000 --kind starting --deck Erratic \
  --text '12 natural faces' --source 'balatro inspect 00000000' --status local
```

Use `--kind route` for play instructions, shops or unlock assumptions. Include `--source` and, when known, `--version 'platform and build'`. Status is your assessment: `reported` (default), `local` (reproduced locally) or `in-game` (confirmed in-game). Different sources, versions, decks and statuses can coexist. Computed counts always describe the finder's **Erratic** deck, even for a seed with a Yellow or Ghost route. Computing a deck does not verify any claim.

## Roadmap

- [x] **1. Reproduce the starting deck.** Implement seed handling, RNG and Erratic Deck generation. Make `inspect` show all 52 cards and rank/suit counts.
- [ ] **2. Validate the results.** Compare with in-game observations for a recorded game version. Investigate `FIRPCJF6`, `SNZYYE` and `7LB2WVPK` first. Check suits as well as ranks.
- [x] **3. Search and record.** Multi-worker searches, saved ties, bookmarks, evidence, browsing and Markdown export.
- [x] **4. Optimize.** Benchmark representative queries, use early rejection and check optimized results against the reference implementation. SIMD is deferred.
- [x] **5. Resume locally.** Checkpoint searched ranges and resume interrupted searches. Multi-Mac distribution is deferred.
- [ ] **6. Search routes.** Add shops, Jokers, tags, vouchers and packs. Record the actions and unlock assumptions needed to reproduce each route.
- [ ] **7. Evaluate Metal.** Compare GPU throughput and accuracy with the CPU implementation before using it for searches.

## Curated discoveries

Keep **search results** separate from the **[curated journal](SEEDS.md)**. A search for 10+ Queens could produce thousands of matches; the journal should only show the ones worth revisiting.

- **Results:** Save the seed as text, deck, game version, search condition, counts, search range and finder version. Keep ties when tracking records. A record is only a best *within the ranges searched*.
- **Journal:** Bookmark a result, give it a short title and tags, and add a reason to play it. Link multiple discoveries to the same seed without overwriting different decks or routes.
- **Evidence:** Track starting cards and route claims separately. Checking a deck does not verify what appears in a shop. Preserve the source and note which claims were reproduced locally or seen in-game.

The journal is maintained by hand. Saving a search or bookmark never modifies it.
