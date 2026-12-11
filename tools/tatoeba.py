"""Short example sentences from Tatoeba (CC BY 2.0 FR) for headwords without one.

Download: https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2
(tab-separated: id, language, text).

For each wanted headword we pick one sentence that contains the headword itself
as a whole word, has at most 12 words, starts with a capital letter and ends
with . ! or ?, and uses the most common (easiest) other words.
"""

from __future__ import annotations

import bz2
import re
from collections import defaultdict
from typing import Callable

TOKEN = re.compile(r"[A-Za-z][A-Za-z'’-]*")
MAX_WORDS = 12
MIN_WORDS = 3
IDEAL_WORDS = 8


def pick_examples(path: str, wanted: list[str], zipf: Callable[[str], float],
                  banned: set[str]) -> dict[str, str]:
    """Return {headword: sentence} for the headwords Tatoeba can illustrate."""
    singles = {w.lower(): w for w in wanted if " " not in w}
    phrases: dict[str, list[tuple[str, re.Pattern]]] = defaultdict(list)
    for w in wanted:
        if " " in w:
            first = w.split()[0].lower()
            phrases[first].append((w, re.compile(r"\b" + re.escape(w.lower()) + r"\b")))
    best: dict[str, tuple[float, str]] = {}
    opener = bz2.open if path.endswith(".bz2") else open
    with opener(path, "rt", encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t", 2)
            if len(parts) != 3:
                continue
            text = " ".join(parts[2].split())
            if not text or not text[0].isupper() or text[-1] not in ".!?":
                continue
            tokens = [t.lower().replace("’", "'") for t in TOKEN.findall(text)]
            n = len(tokens)
            if n < MIN_WORDS or n > MAX_WORDS or banned.intersection(tokens):
                continue
            found = [singles[t] for t in set(tokens) if t in singles]
            low = text.lower()
            for t in set(tokens):
                for w, pat in phrases.get(t, ()):
                    if pat.search(low):
                        found.append(w)
            if not found:
                continue
            for w in found:
                key = w.lower().split()
                others = [zipf(t) for t in tokens if t not in key] or [0.0]
                score = sum(others) / len(others) - 0.15 * abs(n - IDEAL_WORDS)
                if w not in best or score > best[w][0]:
                    best[w] = (score, text)
    return {w: s for w, (_score, s) in best.items()}
