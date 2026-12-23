# Balatro seed finder: user guide

Use this tool to inspect a seed, search for an **Erratic Deck starting deck**, and keep a collection of seeds worth playing. It runs locally on your Mac. You do not need to launch Balatro to search.

There is **no web server or browser dashboard**. Start and stop searches in Terminal. Use the [SQLite dashboard](#sqlite-dashboard) to see search history, unfinished work, records and favorites, or open the database in a desktop viewer.

- [Set up your Mac](#set-up-your-mac) · [First saved search](#first-saved-search) · [Read a deck](#read-a-deck)
- [Search recipes](#search-recipes) · [Search options](#search-options) · [Choose the next range](#choose-the-next-range)
- [Progress and performance](#progress-and-performance) · [Stop and resume](#stop-and-resume)
- [SQLite dashboard](#sqlite-dashboard) · [Manage your collection](#manage-your-collection) · [Record evidence](#record-evidence)
- [Export and back up](#export-and-back-up) · [Troubleshooting](#troubleshooting)

## Set up your Mac

Open **Terminal**. The examples use the project location on this Mac. Adjust the first path if you moved the folder.

```sh
cd ~/workspace/balatroseeds
zig version
sqlite3 -version
zig build -Doptimize=ReleaseFast
```

The tested compiler is **Zig 0.17.1** on Apple Silicon macOS. If `zig` is missing, install the matching [Zig release](https://ziglang.org/download/) and put its executable on your `PATH`. macOS includes SQLite. `ReleaseFast` builds the optimized `zig-out/bin/balatro` executable. Rebuild after updating the code or changing the bundled journal. `zig build test` runs the automated checks.

### Each time you open Terminal

```sh
cd ~/workspace/balatroseeds
export PROJECT="$PWD"
export PATH="$PROJECT/zig-out/bin:$PATH"
balatro --help
```

This lets you type `balatro` instead of `./zig-out/bin/balatro` and keeps the report available as `"$PROJECT/docs/dashboard.sql"`. You don't need to rebuild every session. If you previously set a relative alias like `alias balatro='./zig-out/bin/balatro'`, run `unalias balatro` before changing folders.

**Choose where your data lives.** By default the CLI uses `balatro.sqlite3` in the **current directory**, not necessarily beside the executable. Run `pwd` to check. Stay in the project folder to use your normal collection. To practice in a new, isolated folder instead:

```sh
practice=$(mktemp -d)
cd "$practice"
pwd
```

Return with `cd "$PROJECT"` when finished. A temporary folder is not permanent storage. Alternatively, add `--db "/absolute/path/to/my-seeds.sqlite3"` to every search and catalog command that should share a database. The parent folder must exist. A new filename starts an empty collection.

## First saved search

Find the first five decks with **at least ten Queens**, starting at index zero:

```sh
balatro search --start 0 --count 10000 --rank Q:10 --limit 5 --progress
```

Look for these lines among the results:

```text
index=299 key=0000008J seed=OOOOOO8J rank:Q=10
...
Checked 543/10000 [0, 543); matches=5
```

- `index=299` is the numeric position in search order. It is **not** a seed or a run ID.
- `key=0000008J` is the eight-character search key. Preserve its leading zeros.
- `seed=OOOOOO8J` is the replay text. Those first six characters are the letter **O**. Use the `seed=` value in Balatro's Seeded Run field and choose **Erratic Deck**.
- `rank:Q=10` is the actual Queen count. The fifth match was at index 542, so the search stopped after 543 decks. It did not check 10,000 decks.

The five results are already saved. Inspect the first one, mark it as a favorite and review its saved details:

```sh
balatro inspect 0000008J
balatro bookmark 0000008J --title 'Ten Queens' --favorite --tag queens --note 'Try this next'
balatro list --favorite
balatro show 0000008J
```

`inspect` computes a deck without saving it. `show` reads an existing saved result, including its search history, notes and claims. `bookmark` works even on a seed you did not find with this tool.

## Read a deck

```sh
balatro inspect FIRPCJF6
balatro inspect SNZYYE
balatro inspect 7LB2WVPK
```

The four rows of 13 cards are in **generation order**, not a prediction of your opening hand. A card is written rank first, suit second.

| Code | Meaning |
| --- | --- |
| `2`–`9`, `T`, `J`, `Q`, `K`, `A` | Rank. Use `T` for ten, not `10`. |
| `C`, `D`, `H`, `S` | Clubs, diamonds, hearts, spades |
| `TS`, `QH`, `AC` | Ten of spades, Queen of hearts, Ace of clubs |
| Natural faces | Jacks + Queens + Kings, not Aces |
| Identical cards | Copies of the **same rank and suit** |

Manual input accepts up to eight ASCII letters or digits. Lowercase becomes uppercase and `0` becomes `O`. Short seeds such as `SNZYYE` work with `inspect` and `bookmark`; do not pad them. The range search only enumerates eight-character seeds.

The local model reproduces 20 Kings for `FIRPCJF6`, 33 faces for `SNZYYE` and 52 copies of `TS` for `7LB2WVPK`. These are local checks, not independent in-game verification. The tool does **not** search shops, Jokers, packs, routes or other decks' starting cards.

## Search recipes

Choose **one** of these modes before picking a range:

| Goal | Use | Saved results |
| --- | --- | --- |
| Find a few playable seeds quickly | Filters and `--limit N` | First N matches in index order, or fewer if the range ends |
| Find the highest score | `--maximize METRIC`, optionally with filters | All decks tied for the final best score |
| Collect every qualifying seed | Filters without `--limit` or `--maximize` | Every match in the range |

**Without filters, a limit or a maximum, every checked deck is printed and saved.** Try small ranges first. `--no-save` skips SQLite but does not suppress printed results.

### Hunt for records

Run whichever line matches your goal. Each line is a separate search.

```sh
balatro search --start 0 --count 1000000 --maximize faces --progress
balatro search --start 0 --count 1000000 --maximize rank:K --progress
balatro search --start 0 --count 1000000 --maximize suit:S --progress
balatro search --start 0 --count 1000000 --maximize card:QH --progress
balatro search --start 0 --count 1000000 --maximize identical --progress
```

`--maximize identical` finds the largest group of repeated exact cards, regardless of which card it is. Use `inspect` on the winning seed to see the cards.

### Combine conditions

Find up to ten decks with at least eight Queens **and** eight Kings:

```sh
balatro search --start 0 --count 100000 --rank Q:8 --rank K:8 --limit 10
```

Find the most faces **among decks with at least five Queens**:

```sh
balatro search --start 0 --count 1000 --rank Q:5 --maximize faces
```

Expected summary:

```text
Checked 1000/1000 [0, 1000); matches=395; best faces=22; ties=1
```

395 decks passed the filter. Only one had the highest score, so only that winner is saved for this run. If nothing passes, the summary says `no best`, not zero. A maximum is a record **within the checked range**, not proof of a global record.

### Search for extreme decks

These examples deliberately use small test ranges. Getting no matches is normal.

```sh
balatro search --start 0 --count 10000 --rank 7:52 --no-save
balatro search --start 0 --count 10000 --card 7H:52 --no-save
balatro search --start 0 --count 10000 --identical 52 --no-save
```

The first allows any suits, the second requires every card to be the seven of hearts, and the third accepts 52 copies of **any one** exact card. To see a known positive result without a large scan:

```sh
balatro search --start 489560764860 --count 1 --card TS:52 --no-save
```

## Search options

```text
balatro search --start I --count N [filters] [--limit N | --maximize METRIC]
               [--workers N] [--progress] [--db PATH | --no-save] [--resume ID]
```

Use separate arguments, not `--option=value`. Supply ordinary decimal integers without commas or underscores. Filters are inclusive minimums from **0 through 52**. All filters must pass; repeating `--rank Q:5 --rank Q:8` effectively means `--rank Q:8`. For “Queens **or** Kings,” run two searches.

| Filter example | Meaning | Corresponding maximum |
| --- | --- | --- |
| `--rank Q:10` | At least 10 Queens | `--maximize rank:Q` |
| `--suit H:15` | At least 15 hearts | `--maximize suit:H` |
| `--faces 20` | At least 20 natural faces | `--maximize faces` |
| `--card TS:3` | At least 3 tens of spades | `--maximize card:TS` |
| `--identical 4` | At least 4 copies of one card | `--maximize identical` |

| Option | Behavior |
| --- | --- |
| `--start I` | Required, zero-based first index. |
| `--count N` | Required, positive number of indices to try, **not** the ending index. |
| `--limit N` | Stop after N matches; N must be positive. Cannot combine with `--maximize`. |
| `--maximize METRIC` | Check the whole range. Retain all current best ties in memory and print only final winners. |
| `--workers N` | Use up to 1–64 CPU workers. Default: detected CPU count, capped at 64. |
| `--progress` | Print progress separately from the results. |
| `--db PATH` | Save to this database instead of `balatro.sqlite3`. |
| `--no-save` | No database, checkpoints or resume. Cannot combine with `--db`. |
| `--resume ID` | Continue a compatible unfinished run in the selected database. |

## Choose the next range

The search space has `2251875390625` keys, from index `0` (`00000000`) to `2251875390624` (`ZZZZZZZZ`). Keys use a base-35 alphabet that omits the letter `O` because the digit `0` already represents it. This is the space of eight-character manual seeds, not just automatically generated seeds.

`[start, end)` includes `start` and **excludes** `end`. Use the right-hand number in the summary for your next fresh search. For example, these two runs check adjacent ranges without a gap:

```sh
balatro search --start 0 --count 100000 --maximize faces
balatro search --start 100000 --count 100000 --maximize faces
```

If you reached a match limit, use the **actual** end instead of `start + count`. To find the next five Queen decks in the original 10,000-seed window after the tutorial:

```sh
balatro search --start 543 --count 9457 --rank Q:10 --limit 5
```

That is a **new** run. For an interrupted run, keep the original arguments and use `--resume` instead. Repeating a command without `--resume` starts over. The database reuses identical versioned finds, but it does not skip overlapping ranges. Adding up overlapping runs' `checked` counts overstates unique coverage.

## Progress and performance

Use the optimized build and test a representative range before committing to a long run. For example, keep CPU use lower while working on the Mac:

```sh
balatro search --start 0 --count 1000000 --maximize faces --workers 4 --progress --no-save
```

Progress goes to **stderr**, about once a second at batch boundaries and at completion. Short searches may show only the final update. `seeds/s` is an average for this invocation. ETA is in seconds and assumes you will reach the end of the requested range; a limit may stop earlier. Saving or printing many matches can be slower than generating decks.

To keep progress visible and save the printed results and summary to a separate text file:

```sh
balatro search --start 0 --count 100000 --maximize faces --progress > faces-run.txt
```

`>` replaces an existing text file. This command still saves to SQLite. The text file is **not** a checkpoint or a database backup.

## Stop and resume

1. Start a saved run with `--progress`. Note the number in `Run 1: starting at index 0`. The number belongs to this database.
2. Press **Ctrl+C** once to stop. Wait for the current batch to finish. If there is work left, the CLI prints the resume ID and exits with status 130.
3. Repeat the original search, adding `--resume ID`. Change `1` below to the ID you actually received.

```sh
balatro search --start 0 --count 50000000 --maximize faces --db trial.sqlite3 --progress
```

After stopping, resume with fewer workers if desired:

```sh
balatro search --start 0 --count 50000000 --maximize faces --db trial.sqlite3 --progress --workers 4 --resume 1
```

**Keep:** database, original start and count, effective filters, limit, maximum metric, target and finder version. **May change:** worker count and progress display. If you lost the ID, use the dashboard below with the same database. Don't resume a run that is still active in another Terminal.

One writer commits each checked prefix and its results together. After a crash, the last uncommitted batch may be repeated. An ordinary resumed search prints only new hits. A resumed maximum restores provisional ties and prints **all** final winners. The summary covers the entire run. Completed searches, including ones stopped by a match limit, cannot resume.

## SQLite dashboard

### One-command report

After saving a search or bookmark, run this from the folder with the database. The setup above defines `$PROJECT`.

```sh
sqlite3 -readonly -header -column balatro.sqlite3 < "$PROJECT/docs/dashboard.sql"
```

For the resume example, replace `balatro.sqlite3` with `trial.sqlite3`. For a database elsewhere, use its quoted path. The [report](dashboard.sql) is a **read-only snapshot**. Rerun it to refresh. It doesn't start or stop workers. Empty sections may not print a heading.

| Section | How to use it |
| --- | --- |
| `run_id` | Last ten searches. Compare `checked` with `requested`; `limit reached` is finished. |
| `unfinished_id` | Running **or** interrupted searches. `next_index` is informational, not a replacement for `--start` when resuming. `filters` like `rank:Q>=10;` mean `--rank Q:10`. |
| `record_seed` | Up to 25 tied record rows from completed maximum searches. Compare only runs with the same target, finder version, filters and metric. |
| `favorite_seed` | Up to 20 starred bookmarks with titles and face counts. |

### Desktop viewer

If you prefer a GUI, install [DB Browser for SQLite](https://sqlitebrowser.org/). Choose **Open Database**, select the same `.sqlite3` file, then use **Browse Data** to select a table or view. Use read-only mode if available. For custom reports, paste one `SELECT` from [dashboard.sql](dashboard.sql) into **Execute SQL** and run it. Refresh after new checkpoints. Avoid editing rows or leaving a write transaction open during a search.

| Table or view | Contents |
| --- | --- |
| `runs` | Run IDs, original search settings, coverage, matches and final scores |
| `run_finds` | Links between runs and saved results, including numeric index and padded key |
| `finds` | Replay seeds, versioned computed decks and JSON counts |
| `saved_bests` | Best completed results per comparable group, including ties |
| `pending_winners` | Temporary indices and scores for unfinished maxima, not final records |
| `bookmarks`, `bookmark_info`, `bookmark_tags`, `claims` | Notes, titles, favorites, tags and evidence |

### Look up results for one run

Replace `1` with the desired run ID. This example displays the first 50 saved hits in index order. Remove `LIMIT 50` only if you want the entire result set.

```sh
sqlite3 -readonly -header -column balatro.sqlite3 '
SELECT l.seed_index, l.key, f.seed
FROM run_finds AS l JOIN finds AS f ON f.id = l.find_id
WHERE l.run_id = 1 ORDER BY l.seed_index LIMIT 50;'
```

For a maximum, the list contains only final winners, not every qualifying deck. To see every tied record without the dashboard's display limit:

```sh
sqlite3 -readonly -header -column balatro.sqlite3 '
SELECT target, finder, filters, maximize, best, seed
FROM saved_bests ORDER BY target, finder, filters, maximize, seed;'
```

## Manage your collection

### Import the existing journal

```sh
balatro import-journal
balatro list --bookmarks
balatro show FIRPCJF6
```

This imports the [journal](../SEEDS.md) embedded at build time: 13 bookmarks, 7 starting-card claims and 8 route claims in the current edition. Repeating the import does not duplicate entries or replace personal notes, titles or favorites. It can restore category tags you removed. It does not import arbitrary Markdown files.

### Edit bookmarks

```sh
balatro bookmark FIRPCJF6 --title '20 Kings' --tag kings --tag replay --favorite
balatro bookmark FIRPCJF6 --note 'Try a Baron build'
balatro bookmark FIRPCJF6 --untag replay --no-favorite
```

Only specified fields change. A new `--note` replaces the previous note; it does not append. Use `--note ''` or `--title ''` to clear that field. The first bookmark spelling is retained. There is no CLI command to delete an entire bookmark or search history.

### Browse and filter

```sh
balatro list
balatro list --bookmarks
balatro list --favorite
balatro list --tag kings
balatro list --seed FIRPCJF6
balatro list --kind starting --status local
balatro list --deck Anaglyph --kind route
balatro list --status in-game
```

`list` alone includes all finds and can be large. Filters combine with AND. Tags and deck names ignore ASCII case. `--deck`, `--kind` and `--status` filter **recorded claims**, not computed decks. All supplied claim filters must match the same claim. A newly discovered Erratic seed with no claim will not appear under `--deck Erratic` until you record one.

## Record evidence

A **claim** is a sourced observation about a starting deck or a route. It automatically bookmarks the seed. The required fields are `--kind starting|route`, `--deck`, `--text` and `--source`. Optional fields are `--status` and `--version` (default `unknown`).

```sh
balatro inspect 0000008J
balatro claim 0000008J --kind starting --deck Erratic \
  --text '10 Queens and 18 natural faces' --source 'balatro inspect 0000008J' --status local
balatro show 0000008J
```

| Status | When to use it |
| --- | --- |
| `reported` | A tip from another person, post or guide. This is the default. |
| `local` | You reproduced it with the finder. |
| `in-game` | You personally confirmed it in Balatro. Include the actual platform and build with `--version`. |

Use `--kind route` for shops, Jokers, unlock requirements or play instructions. Multiple sources, versions and statuses can coexist. Recording a route does not simulate it or change the computed Erratic deck.

Seeds are reported to replay across **iOS, PC and PS5**. To verify a starting deck, record the platform, version and displayed seed, then capture the unmodified deck before playing. Compare all 52 rank/suit pairs, including duplicates, ignoring display order. See the [verification checklist](compatibility.md#starting-deck-checks). A local calculation alone is not in-game evidence.

## Export and back up

**Markdown export** is for sharing curated bookmarks:

```sh
balatro export --favorite
balatro export --tag queens --output queens-draft.md
balatro export --output collection-draft.md
```

`export` accepts the same selection filters as `list` except `--bookmarks`, because it always exports bookmarks only. All claims for each selected bookmark are included. Without `--output`, it prints to Terminal. With `--output`, it requires a new file and refuses `SEEDS.md`. Review the draft before copying anything to the journal.

**SQLite backup** preserves searches, checkpoints, finds and bookmarks. Use a new destination name and keep a separate copy off the Mac if needed:

```sh
backup="balatro-$(date +%Y%m%d-%H%M%S).sqlite3"
sqlite3 -readonly balatro.sqlite3 ".backup '$backup'"
sqlite3 -readonly "$backup" 'PRAGMA quick_check;'
```

Expected output: `ok`. To use the backup without overwriting the original, run `balatro list --bookmarks --db "$backup"` or pass the backup's path to another command. A Markdown draft is not a substitute for this backup.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| `command not found: balatro` | Repeat [the Terminal setup](#each-time-you-open-terminal) or run `./zig-out/bin/balatro --help` from the project folder. |
| Build fails or searches are slow | Check `zig version`, rebuild with `zig build -Doptimize=ReleaseFast`, and try a selective query with `--no-save` to separate CPU cost from database writes. |
| `Invalid range` | Both `--start` and `--count` are required. Count must be positive and `start + count` at most `2251875390625`. |
| No hits or `no best` | The range ended with no qualifying deck. Lower a minimum, try a new range or maximize the metric instead. |
| No results while maximizing | Winners print only when the search finishes. Add `--progress` to monitor it. |
| Empty catalog or `Seed not saved` | Check `pwd` and `--db`. `--no-save` and `inspect` do not create finds. Use `inspect` for an unsaved seed. |
| `Cannot resume` | Check the unfinished IDs in the correct database, use the original range and settings, and confirm the run hasn't finished or advanced elsewhere. |
| SQLite operation failed | Check disk space, path, permissions and locks. Close other writers, inspect the last checkpoint, then resume if unfinished. |
| Draft creation fails | Choose a new writable filename other than `SEEDS.md`. |

For the compact command reference, run `balatro --help`. For benchmarks and implementation details, see the [README](../README.md#search-performance).
