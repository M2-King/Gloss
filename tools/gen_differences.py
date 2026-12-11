#!/usr/bin/env python3
"""OPTIONAL: write "Similar, but different" notes with Claude. Not run in v1.

Open data has synonyms but not how they differ, so v1 shows synonyms without
notes. This script asks Claude for a one-line difference for each synonym of
the 10,000 most frequent headwords and stores them in the `difference` table
of gloss.sqlite (entry_id, synonym, note). The app shows a note when it finds
one and falls back to the synonym's own meaning otherwise.

It uses the Message Batches API (half price, results within 24 hours) and runs
in two steps so nothing is lost if you close the terminal:

  pip install anthropic
  python tools/gen_differences.py submit  --db build/gloss.sqlite   # prints a batch id
  python tools/gen_differences.py collect --db build/gloss.sqlite --batch msgbatch_...

`plan` shows how many requests would be sent and a sample prompt, without
calling the API. Credentials come from ANTHROPIC_API_KEY or `ant auth login`.

Notes written by a model are not part of Wiktionary; keep them in their own
table so the CC BY-SA data and the generated text stay apart.
"""

from __future__ import annotations

import argparse
import json
import re
import sqlite3
import sys

MODEL = "claude-opus-5-5"
TOP_N = 10_000
MAX_SYNONYMS = 4

SYSTEM = """You write notes for an English-English learner's dictionary.
Readers are learning English (for example, Chinese speakers at B1-B2 level).
For each synonym, write ONE short line (at most 14 words) that says how it
differs from the headword: nuance, strength, formality, or what it is usually
used with. Use simple, everyday English. Don't repeat the headword's
definition and don't start with the synonym itself.

Examples for the headword "ephemeral":
- fleeting: "So quick you hardly notice it. Often used for moments and looks."
- transient: "Here for a while, then gone. Often used for people and jobs."
- short-lived: "The plain, everyday word. Safe in almost any sentence."
"""

SCHEMA = {
    "type": "object",
    "properties": {
        "notes": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "synonym": {"type": "string"},
                    "note": {"type": "string"},
                },
                "required": ["synonym", "note"],
                "additionalProperties": False,
            },
        }
    },
    "required": ["notes"],
    "additionalProperties": False,
}

CJK = re.compile(r"[⺀-鿿豈-﫿　-〿＀-￯]")


def work_items(db: sqlite3.Connection, top_n: int) -> list[dict]:
    items = []
    rows = db.execute(
        "SELECT id, word, pos, short_def FROM entry WHERE word NOT LIKE '% %' ORDER BY id LIMIT ?",
        (top_n,)).fetchall()
    for eid, word, pos, short_def in rows:
        syns = db.execute(
            "SELECT r.word, e.short_def FROM relation r LEFT JOIN entry e ON e.id = r.target_id "
            "WHERE r.entry_id = ? AND r.kind = 0 ORDER BY r.ord LIMIT ?", (eid, MAX_SYNONYMS)).fetchall()
        done = {r[0] for r in db.execute("SELECT synonym FROM difference WHERE entry_id = ?", (eid,))}
        syns = [s for s in syns if s[0] not in done]
        if syns:
            items.append({"id": eid, "word": word, "pos": pos, "def": short_def, "synonyms": syns})
    return items


def prompt_for(item: dict) -> str:
    lines = [f'Headword: "{item["word"]}" ({item["pos"]}): {item["def"]}', "", "Synonyms:"]
    for syn, d in item["synonyms"]:
        lines.append(f'- "{syn}"' + (f": {d}" if d else ""))
    lines.append("")
    lines.append("Return one note for each synonym, in the same order.")
    return "\n".join(lines)


def params_for(item: dict) -> dict:
    return {
        "model": MODEL,
        "max_tokens": 16000,
        "system": [{"type": "text", "text": SYSTEM, "cache_control": {"type": "ephemeral"}}],
        "output_config": {"effort": "medium", "format": {"type": "json_schema", "schema": SCHEMA}},
        "messages": [{"role": "user", "content": prompt_for(item)}],
    }


def cmd_plan(db: sqlite3.Connection, args) -> None:
    items = work_items(db, args.top)
    n_syn = sum(len(i["synonyms"]) for i in items)
    print(f"{len(items):,} requests covering {n_syn:,} synonyms (model {MODEL}, Batches API).")
    if items:
        print("\nSample prompt:\n" + prompt_for(items[0]))


def cmd_submit(db: sqlite3.Connection, args) -> None:
    import anthropic
    from anthropic.types.message_create_params import MessageCreateParamsNonStreaming
    from anthropic.types.messages.batch_create_params import Request

    items = work_items(db, args.top)
    if not items:
        print("Nothing to do: every synonym already has a note.")
        return
    client = anthropic.Anthropic()
    requests = [
        Request(custom_id=f"e{item['id']}", params=MessageCreateParamsNonStreaming(**params_for(item)))
        for item in items
    ]
    batch = client.messages.batches.create(requests=requests)
    print(f"Submitted {len(requests):,} requests.")
    print(f"Batch id: {batch.id}")
    print(f"Collect later with: python tools/gen_differences.py collect --db {args.db} --batch {batch.id}")


def cmd_collect(db: sqlite3.Connection, args) -> None:
    import anthropic

    client = anthropic.Anthropic()
    batch = client.messages.batches.retrieve(args.batch)
    if batch.processing_status != "ended":
        c = batch.request_counts
        print(f"Still {batch.processing_status}: {c.processing:,} processing, {c.succeeded:,} done. Try again later.")
        return
    wanted = {f"e{i['id']}": i for i in work_items(db, args.top)}
    saved = skipped = 0
    for result in client.messages.batches.results(args.batch):
        item = wanted.get(result.custom_id)
        if item is None or result.result.type != "succeeded":
            skipped += 1
            continue
        msg = result.result.message
        if msg.stop_reason != "end_turn":  # refusal, max_tokens …
            skipped += 1
            continue
        text = next((b.text for b in msg.content if b.type == "text"), "")
        try:
            notes = json.loads(text)["notes"]
        except (ValueError, KeyError):
            skipped += 1
            continue
        allowed = {s for s, _ in item["synonyms"]}
        for n in notes:
            syn, note = n["synonym"].strip(), " ".join(n["note"].split())
            if syn not in allowed or not note or len(note) > 120 or CJK.search(note):
                continue
            db.execute("INSERT OR REPLACE INTO difference VALUES (?,?,?)", (item["id"], syn, note))
            saved += 1
    db.commit()
    print(f"Saved {saved:,} notes; skipped {skipped:,} results.")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["plan", "submit", "collect"])
    ap.add_argument("--db", required=True, help="gloss.sqlite to read from and write notes into")
    ap.add_argument("--top", type=int, default=TOP_N, help="how many of the most frequent headwords")
    ap.add_argument("--batch", help="batch id from `submit` (for `collect`)")
    args = ap.parse_args()
    db = sqlite3.connect(args.db)
    if args.command == "collect" and not args.batch:
        sys.exit("collect needs --batch")
    {"plan": cmd_plan, "submit": cmd_submit, "collect": cmd_collect}[args.command](db, args)


if __name__ == "__main__":
    main()
