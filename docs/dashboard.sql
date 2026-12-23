-- Read-only snapshot. From the project root:
-- sqlite3 -readonly -header -column balatro.sqlite3 < docs/dashboard.sql

-- Last ten runs. A limit can finish a run before 100% of its range.
SELECT id AS run_id, created_at AS started_utc,
       CASE WHEN checked = requested THEN 'complete'
            WHEN matches >= CAST(match_limit AS INTEGER) THEN 'limit reached'
            ELSE 'unfinished' END AS state,
       start, requested, checked, matches, maximize, best, ties
FROM runs ORDER BY id DESC LIMIT 10;

-- Includes running AND stopped searches. The CLI needs the original start
-- and requested count, not next_index, when resuming an existing run.
SELECT id AS unfinished_id, start, requested, start + checked AS next_index,
       requested - checked AS remaining, filters, match_limit, maximize
FROM runs
WHERE checked < requested
  AND (match_limit IS NULL OR matches < CAST(match_limit AS INTEGER))
ORDER BY id DESC;

-- Up to 25 record rows. Compare only within one target/finder/filter/metric group.
SELECT seed AS record_seed, maximize, best, filters, target, finder
FROM saved_bests
ORDER BY target, finder, filters, maximize, seed LIMIT 25;

-- Up to 20 favorites, sorted by replay seed.
SELECT f.seed AS favorite_seed, i.title, json_extract(f.counts, '$.faces') AS faces
FROM bookmark_info AS i JOIN finds AS f ON f.id = i.find_id
WHERE i.favorite = 1 ORDER BY f.seed LIMIT 20;
