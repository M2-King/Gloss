#!/usr/bin/env python3
"""Cut a tiny sample database out of the full gloss.sqlite.

The sample is committed to git. SwiftUI previews, unit tests and the CI
screenshot job use it, so it holds the words shown in the design mockups,
their synonyms and opposites, and every headword that appears in their
definitions and examples (so tap-to-look-up works on those pages).

Usage: python tools/make_sample.py build/gloss.sqlite data/gloss-sample.sqlite
"""

from __future__ import annotations

import os
import re
import sqlite3
import sys

SEEDS = [
    # Word page, Today, Saved and Review mockups
    "ephemeral", "serendipity", "meticulous", "ubiquitous", "resilient", "pragmatic",
    "eloquent", "serene", "mundane", "epic", "epiphany", "ephemera", "ephemerality",
    "ephemerally", "fleeting", "transient", "short-lived", "permanent", "lasting",
    "enduring", "stream", "candid", "diligent", "frugal", "run", "happy", "word",
    # More "ephem…" matches for the search screenshot
    "ephemeris",
    # Phrase search and "In a sentence" ("occasional showers", "Expect occasional
    # showers this afternoon."), and the dictionary meaning card ("break the ice")
    "occasional", "shower", "expect", "afternoon", "break the ice", "break", "ice",
    # Idioms brought back in data-v2 (spot-checked in the screenshots)
    "kick the bucket", "spill the beans", "when pigs fly", "turn a blind eye", "at the end of the day",
]


def main() -> None:
    src, out = sys.argv[1], sys.argv[2]
    if os.path.exists(out):
        os.remove(out)
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    full = sqlite3.connect(f"file:{src}?mode=ro", uri=True)

    def ids_for(words: list[str]) -> set[int]:
        found: set[int] = set()
        for w in words:
            row = full.execute("SELECT id FROM entry WHERE word = ? COLLATE NOCASE ORDER BY id LIMIT 1", (w,)).fetchone()
            if row is None:
                row = full.execute("SELECT entry_id FROM form WHERE form = ? ORDER BY entry_id LIMIT 1", (w.lower(),)).fetchone()
            if row:
                found.add(row[0])
        return found

    keep = ids_for(SEEDS)
    seeds = set(keep)
    # Synonyms and opposites of the seeds.
    for (tid,) in full.execute(
            f"SELECT target_id FROM relation WHERE kind IN (0,1) AND target_id IS NOT NULL "
            f"AND entry_id IN ({','.join(map(str, seeds))})"):
        keep.add(tid)
    # Every word in the seeds' definitions and examples.
    tokens: set[str] = set()
    for row in full.execute(
            f"SELECT def, ex1, ex2 FROM sense WHERE entry_id IN ({','.join(map(str, seeds))})"):
        for text in row:
            if text:
                tokens.update(t.lower() for t in re.findall(r"[A-Za-z][A-Za-z'’-]*", text))
    keep |= ids_for(sorted(tokens))
    # Word of the Day candidates that are already in the sample.
    id_list = ",".join(map(str, sorted(keep)))

    full.close()
    db = sqlite3.connect(out)
    db.execute("ATTACH DATABASE ? AS src", (src,))
    schema = db.execute(
        "SELECT name, sql FROM src.sqlite_master WHERE sql IS NOT NULL AND type IN ('table','index') "
        "ORDER BY CASE type WHEN 'table' THEN 0 ELSE 1 END").fetchall()
    for name, sql in schema:
        if name.startswith(("term_fts_", "example_fts_", "sqlite_")):
            continue  # FTS5 shadow tables come with the virtual table; stats come from ANALYZE
        db.execute(sql)
    db.execute(f"INSERT INTO entry SELECT * FROM src.entry WHERE id IN ({id_list})")
    db.execute(f"INSERT INTO sense SELECT * FROM src.sense WHERE entry_id IN ({id_list})")
    db.execute(f"INSERT INTO relation SELECT entry_id, kind, ord, word, "
               f"CASE WHEN target_id IN ({id_list}) THEN target_id END FROM src.relation WHERE entry_id IN ({id_list})")
    db.execute(f"INSERT INTO etymology SELECT * FROM src.etymology WHERE entry_id IN ({id_list})")
    db.execute(f"INSERT INTO form SELECT * FROM src.form WHERE entry_id IN ({id_list})")
    db.execute(f"INSERT INTO term SELECT * FROM src.term WHERE entry_id IN ({id_list})")
    db.execute("INSERT INTO term_fts(term_fts) VALUES ('rebuild')")
    # example_fts is contentless, so it is refilled from the sample's own senses
    # (same rowids as build_db.py: entry_id * 16 + ord * 2 + 0/1).
    db.execute("INSERT INTO example_fts(rowid, text) "
               "SELECT entry_id * 16 + ord * 2, ex1 FROM sense WHERE ex1 IS NOT NULL "
               "UNION ALL SELECT entry_id * 16 + ord * 2 + 1, ex2 FROM sense WHERE ex2 IS NOT NULL")
    db.execute(f"INSERT INTO wotd SELECT ROW_NUMBER() OVER (ORDER BY day) - 1, entry_id FROM src.wotd "
               f"WHERE entry_id IN ({id_list})")
    db.execute(f"INSERT INTO difference SELECT * FROM src.difference WHERE entry_id IN ({id_list})")
    db.execute("INSERT INTO meta SELECT * FROM src.meta")
    db.execute("UPDATE meta SET value = (SELECT COUNT(*) FROM entry) WHERE key = 'entries'")
    db.execute("INSERT OR REPLACE INTO meta VALUES ('sample', '1')")
    db.commit()
    db.execute("DETACH DATABASE src")
    db.execute("VACUUM")
    db.execute("ANALYZE")
    db.commit()
    db.close()
    n = sqlite3.connect(out).execute("SELECT COUNT(*) FROM entry").fetchone()[0]
    print(f"{out}: {n} entries, {os.path.getsize(out) / 1024:.0f} KB")


if __name__ == "__main__":
    main()
