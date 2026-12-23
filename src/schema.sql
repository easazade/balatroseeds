PRAGMA foreign_keys = ON;
BEGIN IMMEDIATE;
CREATE TABLE IF NOT EXISTS runs (
    id INTEGER PRIMARY KEY,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    target TEXT NOT NULL, finder TEXT NOT NULL,
    start INTEGER NOT NULL, requested INTEGER NOT NULL, match_limit TEXT,
    filters TEXT NOT NULL, maximize TEXT,
    checked INTEGER NOT NULL DEFAULT 0, matches INTEGER NOT NULL DEFAULT 0,
    best INTEGER, ties INTEGER NOT NULL DEFAULT 0
);
-- Unfinished maxima are not catalog finds or records. Only the current
-- tied indices are needed; the deck can be regenerated from the index.
CREATE TABLE IF NOT EXISTS pending_winners (
    run_id INTEGER NOT NULL REFERENCES runs ON DELETE CASCADE,
    seed_index INTEGER NOT NULL, score INTEGER NOT NULL,
    PRIMARY KEY (run_id, seed_index)
);
CREATE TABLE IF NOT EXISTS finds (
    id INTEGER PRIMARY KEY,
    target TEXT NOT NULL, finder TEXT NOT NULL, seed TEXT NOT NULL,
    deck TEXT NOT NULL, counts TEXT NOT NULL,
    UNIQUE (target, finder, seed)
);
CREATE TABLE IF NOT EXISTS run_finds (
    run_id INTEGER NOT NULL REFERENCES runs,
    find_id INTEGER NOT NULL REFERENCES finds,
    seed_index INTEGER NOT NULL, key TEXT NOT NULL,
    PRIMARY KEY (run_id, find_id)
);
CREATE TABLE IF NOT EXISTS bookmarks (
    find_id INTEGER PRIMARY KEY REFERENCES finds,
    input_seed TEXT NOT NULL, note TEXT NOT NULL DEFAULT ''
);
-- Additive so databases created before the catalog keep their bookmarks and notes.
CREATE TABLE IF NOT EXISTS bookmark_info (
    find_id INTEGER PRIMARY KEY REFERENCES bookmarks ON DELETE CASCADE,
    title TEXT, favorite INTEGER NOT NULL DEFAULT 0 CHECK (favorite IN (0,1))
);
CREATE TABLE IF NOT EXISTS bookmark_tags (
    find_id INTEGER NOT NULL REFERENCES bookmarks ON DELETE CASCADE,
    tag TEXT NOT NULL COLLATE NOCASE CHECK (length(tag)>0),
    PRIMARY KEY (find_id, tag)
);
-- Observations are not properties of the simulated Erratic deck. Different sources,
-- versions or statuses for the same observation can coexist.
CREATE TABLE IF NOT EXISTS claims (
    find_id INTEGER NOT NULL REFERENCES bookmarks ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK (kind IN ('starting','route')),
    deck TEXT NOT NULL COLLATE NOCASE, description TEXT NOT NULL, source TEXT NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('reported','local','in-game')),
    version TEXT NOT NULL,
    UNIQUE (find_id, kind, deck, description, source, status, version)
);
CREATE INDEX IF NOT EXISTS run_finds_by_find ON run_finds(find_id);
-- Each maximize run links only its final winners. Overlaps contribute one tie per find.
CREATE VIEW IF NOT EXISTS saved_bests AS
WITH scores AS (
    SELECT target, finder, filters, maximize, MAX(best) AS best
    FROM runs WHERE best IS NOT NULL GROUP BY target, finder, filters, maximize
)
SELECT DISTINCT s.*, link.find_id, link.key, f.seed
FROM scores s JOIN runs r USING (target, finder, filters, maximize, best)
JOIN run_finds link ON link.run_id = r.id JOIN finds f ON f.id = link.find_id;
COMMIT;
