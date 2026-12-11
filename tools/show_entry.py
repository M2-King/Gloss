#!/usr/bin/env python3
"""Print dictionary entries the way the word page lays them out.

Usage: python tools/show_entry.py build/gloss.sqlite ephemeral run serendipity
       python tools/show_entry.py build/gloss.sqlite --search ephem
"""

from __future__ import annotations

import json
import sqlite3
import sys
import time

BANDS = ["Common", "Less common", "Rare"]
KINDS = ["Similar", "Opposite", "Related", "Often used with"]


def show(db: sqlite3.Connection, word: str) -> None:
    row = db.execute(
        "SELECT id, word, zipf, band, pos, ipa_uk, ipa_us, syllables, stress, register "
        "FROM entry WHERE word = ? COLLATE NOCASE ORDER BY id LIMIT 1", (word,)).fetchone()
    if row is None:
        lemma = db.execute(
            "SELECT e.word FROM form f JOIN entry e ON e.id = f.entry_id WHERE f.form = ? ORDER BY e.id LIMIT 1",
            (word.lower(),)).fetchone()
        print(f"{word}: not a headword" + (f" (form of {lemma[0]})" if lemma else ""))
        return
    eid, w, z, b, pos, uk, us, syl, stress, reg = row
    print("=" * 72)
    print(f"{w}   [{pos} · {BANDS[b].lower()} · zipf {z}" + (f" · {reg}" if reg else "") + "]")
    if syl:
        parts = syl.split("|")
        dots = " ".join(p.upper() if i == stress else p for i, p in enumerate(parts))
        print(f"  stress: {dots}   (Say “{parts[stress]}” louder)" if len(parts) > 1 else f"  stress: {dots}")
    print(f"  UK {uk or '-'}   US {us or '-'}")
    last_pos = None
    for ord_, spos, d, ex1, ex2, dom, sreg in db.execute(
            "SELECT ord, pos, def, ex1, ex2, domain, register FROM sense WHERE entry_id = ? ORDER BY ord", (eid,)):
        if spos != last_pos:
            print(f"  — {spos} —")  # the word page shows a small heading when the part of speech changes
            last_pos = spos
        tag = " ".join(x for x in (dom, sreg and sreg.upper()) if x)
        print(f"  {ord_ + 1}. {('[' + tag + '] ') if tag else ''}{d}")
        for ex in (ex1, ex2):
            if ex:
                print(f"       e.g. {ex}")
    for kind in range(4):
        items = [r[0] for r in db.execute(
            "SELECT word FROM relation WHERE entry_id = ? AND kind = ? ORDER BY ord", (eid, kind))]
        if items:
            print(f"  {KINDS[kind]}: {', '.join(items)}")
    ety = db.execute("SELECT steps FROM etymology WHERE entry_id = ?", (eid,)).fetchone()
    if ety:
        print("  Origin: " + "  →  ".join(f"{lang}: {text}" for lang, text in json.loads(ety[0])))
    forms = [r[0] for r in db.execute("SELECT form FROM form WHERE entry_id = ? ORDER BY form", (eid,))]
    if forms:
        print(f"  Forms: {', '.join(forms[:12])}")


def search(db: sqlite3.Connection, q: str) -> None:
    toks = "".join(c if c.isalnum() else " " for c in q.lower()).split()
    if not toks:
        return
    fts = '^"' + " ".join(toks) + '"*'
    t0 = time.perf_counter()
    rows = db.execute(
        "SELECT t.term, t.kind, e.word, e.short_def FROM term_fts f JOIN term t ON t.id = f.rowid "
        "JOIN entry e ON e.id = t.entry_id WHERE term_fts MATCH ? LIMIT 21", (fts,)).fetchall()
    ms = (time.perf_counter() - t0) * 1000
    print(f"search {q!r}: {len(rows)} rows in {ms:.1f} ms")
    for term, kind, w, d in rows:
        print(f"  {w:<24} {'(form ' + term + ') ' if kind else ''}{d[:60]}")


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    db = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
    args = sys.argv[2:]
    if args and args[0] == "--search":
        for q in args[1:]:
            search(db, q)
        return
    for w in args:
        show(db, w)


if __name__ == "__main__":
    main()
