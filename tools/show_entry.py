#!/usr/bin/env python3
"""Print dictionary entries the way the word page lays them out.

Usage: python tools/show_entry.py build/gloss.sqlite ephemeral run serendipity
       python tools/show_entry.py build/gloss.sqlite --search ephem
       python tools/show_entry.py build/gloss.sqlite --phrase "occasional showers"

--phrase runs the same queries as the app's phrase search
(DictionaryStore.phraseSearch) and times them.
"""

from __future__ import annotations

import itertools
import json
import re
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


# Keep in step with PhraseSearch.functionWords in the app.
FUNCTION_WORDS = set("""
a an the of to in on at by for from with about as into onto than and or but nor if so because
that this these those is are was were be been being am do does did have has had will would can
could shall should may might must i you he she it we they me him her us them my your his its our
their there here not no some any each every what which who whom whose when where why how
it's i'm you're he's she's we're they're i've you've we've they've i'd you'd he'd she'd we'd
they'd i'll you'll he'll she'll we'll they'll isn't aren't wasn't weren't don't doesn't didn't
can't couldn't won't wouldn't shouldn't haven't hasn't hadn't let's that's there's what's
""".split())
MAX_VARIANTS = 8      # spellings tried per word in example search
MAX_PHRASES = 48      # phrase spellings OR'd together in one example query


def words_of(text: str) -> list[str]:
    """Lowercase words; punctuation stripped, apostrophes and hyphens inside words kept."""
    t = text.lower().replace("\u2019", "'")
    t = "".join(c if c.isalnum() or c in "'-" else " " for c in t)
    return [w for w in (x.strip("'-") for x in t.split()) if w]


def match_tokens(words: list[str]) -> list[str]:
    """Hyphens split words for matching (take-off ~ take off), as FTS5's tokenizer does."""
    return [p for w in words for p in w.split("-") if p]


def phrase(db: sqlite3.Connection, raw: str) -> None:
    t0 = time.perf_counter()
    words = words_of(raw)
    if len(words) < 2:
        print(f"{raw!r}: one word, uses the normal search")
        return
    sentence = len(words) >= 7 or raw.strip()[-1:] in ".?!"

    def headword(tok: str) -> tuple[int, float] | None:
        return db.execute("SELECT e.id, e.zipf FROM term t JOIN entry e ON e.id = t.entry_id "
                          "WHERE t.term = ? AND t.kind = 0 ORDER BY e.id LIMIT 1", (tok,)).fetchone()

    def lemmas(tok: str) -> list[tuple[int, str]]:
        """Base words of an inflected form (showers -> shower), at most two. A word
        that is itself a headword only maps to more frequent ones (the -/-> thee)."""
        head = headword(tok)
        rows = db.execute("SELECT e.id, lower(e.word), e.zipf FROM form f JOIN entry e ON e.id = f.entry_id "
                          "WHERE f.form = ? ORDER BY e.zipf DESC, e.id", (tok,)).fetchall()
        return [(i, w) for i, w, z in rows
                if " " not in w and "-" not in w and (head is None or z > head[1])][:2]

    # Possessives: committee's -> committee (unless the whole thing is a headword).
    words = [w[:-2] if w.endswith("'s") and headword(w) is None and len(w) > 3 else w.rstrip("'") for w in words]
    toks = match_tokens(words)

    alts: list[list[str]] = []      # the word and its base words (showers -> shower)
    variants: list[list[str]] = []  # plus the inflected forms of those base words
    lemma_ids: set[int] = set()
    for tok in toks:
        a = [tok]
        bases: list[tuple[int, str]] = []
        h = headword(tok)
        if h is not None:
            bases.append((h[0], tok))
        for i, w in lemmas(tok):
            bases.append((i, w))
            if w not in a:
                a.append(w)
        alts.append(a)
        if tok not in FUNCTION_WORDS:
            lemma_ids.update(i for i, _w in bases)
        v = list(a)
        for i, base in bases:
            # Forms that start like the base word (took, taken, taking), shortest first;
            # this skips abbreviations and misspellings listed as forms.
            for (f,) in db.execute("SELECT form FROM form WHERE entry_id = ? AND substr(form, 1, 1) = ? "
                                   "ORDER BY length(form), form", (i, base[:1])):
                if f not in v and " " not in f and "-" not in f:
                    v.append(f)
        variants.append(v[:MAX_VARIANTS])

    # a. Phrase headwords with all the words in order (the last word may be unfinished).
    def q(x: str) -> str:
        return '"' + x.replace('"', '""') + '"'
    groups = []
    for n, a in enumerate(alts):
        terms = [q(x) for x in a]
        if n == len(alts) - 1:
            terms.append(q(toks[-1]) + "*")
        groups.append("(" + " OR ".join(terms) + ")")
    fts = " AND ".join(groups)
    rows = db.execute("SELECT t.term, e.id, e.word, e.short_def FROM term_fts f JOIN term t ON t.id = f.rowid "
                      "JOIN entry e ON e.id = t.entry_id WHERE term_fts MATCH ? AND t.kind = 0 "
                      "ORDER BY t.id LIMIT 200", (fts,)).fetchall()

    def in_order(term: str, prefix: bool) -> bool:
        parts = match_tokens(words_of(term))
        if len(parts) < 2:
            return False
        j = 0
        for p in parts:
            if j < len(alts) and (p in alts[j] or (prefix and j == len(alts) - 1 and p.startswith(toks[-1]))):
                j += 1
        return j == len(alts)
    def is_exact(term: str) -> bool:
        # The phrase itself, word for word, in any base form (the app's meaning card).
        parts = match_tokens(words_of(term))
        return len(parts) == len(alts) and all(p in a for p, a in zip(parts, alts))
    full = [r for r in rows if in_order(r[0], False)]
    # The last word may be unfinished ("give u"), but only when no phrase has it in full.
    found = full or [r for r in rows if in_order(r[0], True)]
    found.sort(key=lambda r: (0 if is_exact(r[0]) else 1, r[1]))
    phrases = found[:8]
    exact = next((r for r in found if is_exact(r[0])), None)
    print(f"  meaning card:  {'DICTIONARY: ' + exact[0] if exact else 'Apple Intelligence (no exact entry)'}")

    # b. Example sentences containing the phrase, in any inflection.
    combos = 1
    for v in variants:
        combos *= len(v)
    pick = variants if combos <= MAX_PHRASES else alts
    combos = 1
    for v in pick:
        combos *= len(v)
    if combos > MAX_PHRASES:
        pick = [[t] for t in toks]
    ex_fts = " OR ".join(q(" ".join(c)) for c in itertools.product(*pick))
    preferred = [r[1] for r in phrases] + sorted(lemma_ids)
    rowids: list[int] = []
    for eid in preferred:
        rowids += [r[0] for r in db.execute(
            "SELECT rowid FROM example_fts WHERE example_fts MATCH ? AND rowid BETWEEN ? AND ?",
            (ex_fts, eid * 16, eid * 16 + 15))]
    rowids += [r[0] for r in db.execute(
        "SELECT rowid FROM example_fts WHERE example_fts MATCH ? ORDER BY rowid LIMIT 40", (ex_fts,))]
    examples, per_entry, seen = [], {}, set()
    for rid in rowids:
        eid, o, n = rid >> 4, (rid >> 1) & 7, rid & 1
        if rid in seen or per_entry.get(eid, 0) >= 2:
            continue
        seen.add(rid)
        per_entry[eid] = per_entry.get(eid, 0) + 1
        row = db.execute("SELECT s.ex1, s.ex2, e.word FROM sense s JOIN entry e ON e.id = s.entry_id "
                         "WHERE s.entry_id = ? AND s.ord = ?", (eid, o)).fetchone()
        if row and row[n]:
            examples.append((row[n], row[2]))
        if len(examples) == 8:
            break

    # c. Word by word (a sentence: only the less common and rare words).
    by_word = []
    seen_ids: set[int] = set()
    for w in words:
        if w in FUNCTION_WORDS:
            continue
        best = None
        r = db.execute("SELECT e.id, e.word, e.zipf, e.band, e.short_def FROM term t JOIN entry e ON e.id = t.entry_id "
                       "WHERE t.kind = 0 AND t.term = ? ORDER BY e.id LIMIT 1", (w,)).fetchone()
        if r:
            best = r
        for r in db.execute("SELECT e.id, e.word, e.zipf, e.band, e.short_def FROM form f JOIN entry e ON e.id = f.entry_id "
                            "WHERE f.form = ? ORDER BY e.id", (w,)):
            if best is None or r[2] > best[2]:
                best = r
        if best and best[0] not in seen_ids and (not sentence or best[3] > 0):
            seen_ids.add(best[0])
            by_word.append(best)
    ms = (time.perf_counter() - t0) * 1000

    print(f"phrase {raw!r}: words {words} -> {[a[-1] for a in alts]}  ({ms:.1f} ms)")
    print(f"  term query:    {fts}")
    print(f"  example query: {ex_fts[:160]}{' …' if len(ex_fts) > 160 else ''}")
    print("  a. Phrases" + ("" if phrases else ": none"))
    for term, _i, w, d in phrases:
        print(f"     {w:<24} {d[:70]}")
    print("  b. Found in examples" + ("" if examples else ": none"))
    for text, w in examples:
        print(f"     {text[:90]}   — {w}")
    title = "Hard words in this sentence" if sentence else "Word by word"
    print(f"  c. {title}" + ("" if by_word else ": none"))
    for _i, w, z, b, d in by_word:
        print(f"     {w:<16} {BANDS[b]:<12} {d[:60]}")


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    db = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
    args = sys.argv[2:]
    if args and args[0] == "--search":
        for q in args[1:]:
            search(db, q)
        return
    if args and args[0] == "--phrase":
        for q in args[1:]:
            phrase(db, q)
        return
    for w in args:
        show(db, w)


if __name__ == "__main__":
    main()
