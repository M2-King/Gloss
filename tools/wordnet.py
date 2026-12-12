"""Open English WordNet (CC BY 4.0) for synonyms and opposites.

Wiktionary synonym lists mix close synonyms with loosely related words
("serendipity" -> "casualty, hazard"). WordNet is used three ways:

* As a check. A Wiktionary synonym is kept when both words share a synset, or
  their synsets are linked by "similar to". A Wiktionary antonym is kept when
  there is an antonym link between the two words' synsets, allowing one
  "similar to" step on each side.
* As a fallback for synonyms: when a word ends up with none, the other lemmas
  of the WordNet synset that best matches the word's first sense.
* As a source of opposites: the word's own antonym links, plus indirect
  antonyms. A satellite adjective takes the antonym of its "similar to" head
  (meticulous -> careful -> careless).

All three use only the headword's first TOP_SYNSETS synsets for the part of
speech. WordNet lists a word's senses most frequent first, so this keeps rare
senses out (run -> "ladder", from the stocking sense).

Download: https://github.com/globalwordnet/english-wordnet/releases
(english-wordnet-2025.xml.gz, WN-LMF format).
"""

from __future__ import annotations

import gzip
import math
import re
import xml.etree.ElementTree as ET
from collections import defaultdict

# Our parts of speech -> WordNet's (a = adjective head, s = adjective satellite).
POS_MAP = {
    "noun": "n", "verb": "v", "adj": "as", "adjective": "as", "adv": "r", "adverb": "r",
}

STOP = set("""
a about above after again against all also am an and any are as at be because been before being
below between both but by can could did do does doing done down during each either else even ever
every few for from further get gets got had has have having he her here hers him his how i if in
into is it its itself just kind like made make makes many may me might more most much must my
no nor not now of off often on once one only or other our out over own people person per really
said same say says she should so some someone something somebody sometimes such than that the their
them then there these they thing things this those through thus to too under until up upon us use
used using usually very was way we well were what when where whether which while who whom whose why
will with without would you your
""".split())

TOKEN = re.compile(r"[a-z]+")

# How many of the headword's synsets (per part of speech, most frequent first) count.
TOP_SYNSETS = 2


def _norm(word: str) -> str:
    return word.lower().replace("’", "'").replace("_", " ").strip()


def _stem(t: str) -> str:
    for suf in ("fully", "ingly", "edly", "ness", "ment", "ful", "ing", "ies", "ied", "ed", "es", "ly", "s", "y", "e"):
        if len(t) - len(suf) >= 4 and t.endswith(suf):
            return t[: -len(suf)]
    return t


def _bag(text: str, drop: str = "") -> set[str]:
    drop_stem = _stem(drop.lower()) if drop else ""
    out = set()
    for t in TOKEN.findall(text.lower()):
        if t in STOP or len(t) < 3:
            continue
        s = _stem(t)
        if s != drop_stem:
            out.add(s)
    return out


class WordNet:
    def __init__(self, path: str) -> None:
        # lemma -> [(pos, synset, sense id)] in WordNet's order (most frequent first)
        self.lemma_senses: dict[str, list[tuple[str, str, str]]] = defaultdict(list)
        self.members: dict[str, list[str]] = defaultdict(list)   # synset -> lemmas, in order
        self.similar: dict[str, set[str]] = defaultdict(set)     # synset <-> synset
        self.antonym: dict[str, set[str]] = defaultdict(set)     # synset <-> synset
        self.synset_pos: dict[str, str] = {}
        self.gloss: dict[str, str] = {}                          # synset -> definition + examples
        self.sense_lemma: dict[str, str] = {}
        self.sense_synset: dict[str, str] = {}
        self.sense_ants: dict[str, set[str]] = defaultdict(set)  # sense <-> sense
        opener = gzip.open if path.endswith(".gz") else open
        with opener(path, "rb") as f:
            for _event, el in ET.iterparse(f, events=("end",)):
                tag = el.tag
                if tag == "LexicalEntry":
                    lemma_el = el.find("Lemma")
                    if lemma_el is None:
                        el.clear()
                        continue
                    lemma = _norm(lemma_el.get("writtenForm", ""))
                    pos = lemma_el.get("partOfSpeech", "")
                    for sense in el.findall("Sense"):
                        sid, syn = sense.get("id"), sense.get("synset")
                        self.sense_synset[sid] = syn
                        self.sense_lemma[sid] = lemma
                        self.lemma_senses[lemma].append((pos, syn, sid))
                        if lemma not in self.members[syn]:
                            self.members[syn].append(lemma)
                        for rel in sense.findall("SenseRelation"):
                            if rel.get("relType") == "antonym":
                                self.sense_ants[sid].add(rel.get("target"))
                                self.sense_ants[rel.get("target")].add(sid)
                    el.clear()
                elif tag == "Synset":
                    sid = el.get("id")
                    self.synset_pos[sid] = el.get("partOfSpeech", "")
                    parts = [d.text or "" for d in el.findall("Definition")]
                    parts += [e.text or "" for e in el.findall("Example")]
                    self.gloss[sid] = " ".join(parts)
                    for rel in el.findall("SynsetRelation"):
                        if rel.get("relType") == "similar":
                            self.similar[sid].add(rel.get("target"))
                            self.similar[rel.get("target")].add(sid)
                    el.clear()
        # How informative each word stem is when comparing definitions (rarer = stronger).
        df: dict[str, int] = defaultdict(int)
        self.gloss_bag: dict[str, set[str]] = {}
        for syn, text in self.gloss.items():
            bag = _bag(text + " " + " ".join(self.members[syn]))
            self.gloss_bag[syn] = bag
            for t in bag:
                df[t] += 1
        n = max(1, len(self.gloss))
        self.idf = {t: math.log(n / c) for t, c in df.items()}
        self.ant_senses: dict[str, list[str]] = defaultdict(list)  # synset -> its senses with antonyms
        for a, targets in self.sense_ants.items():
            sa = self.sense_synset.get(a)
            if sa:
                self.ant_senses[sa].append(a)
            for b in targets:
                sb = self.sense_synset.get(b)
                if sa and sb:
                    self.antonym[sa].add(sb)
                    self.antonym[sb].add(sa)

    def has(self, word: str) -> bool:
        return _norm(word) in self.lemma_senses

    def has_pos(self, word: str, pos: str | None) -> bool:
        wanted = POS_MAP.get(pos or "", "")
        return bool(wanted) and any(p in wanted for p, _s, _i in self.lemma_senses.get(_norm(word), []))

    def _senses(self, word: str, pos: str | None, strict: bool = False) -> list[tuple[str, str, str]]:
        """The word's senses for this part of speech, most frequent first. Not
        strict: all parts of speech when WordNet doesn't have this one."""
        wanted = POS_MAP.get(pos or "", "")
        found = self.lemma_senses.get(_norm(word), [])
        same_pos = [x for x in found if x[0] in wanted] if wanted else []
        if strict:
            return same_pos
        return same_pos or found

    def _top_senses(self, word: str, pos: str | None, strict: bool = False) -> list[tuple[str, str, str]]:
        """The first TOP_SYNSETS senses for the part of speech (or for each part
        of speech, when falling back to all of them)."""
        out: list[tuple[str, str, str]] = []
        count: dict[str, int] = defaultdict(int)
        for sense in self._senses(word, pos, strict):
            group = "a" if sense[0] in "as" else sense[0]
            if count[group] < TOP_SYNSETS:
                count[group] += 1
                out.append(sense)
        return out

    def _synsets(self, word: str, pos: str | None, strict: bool = False) -> set[str]:
        return {s for _p, s, _i in self._top_senses(word, pos, strict)}

    def _with_similar(self, synsets: set[str]) -> set[str]:
        out = set(synsets)
        for s in synsets:
            out |= self.similar.get(s, set())
        return out

    def is_synonym(self, word: str, other: str, pos: str | None = None, strict: bool = False) -> bool:
        """Same synset, or synsets linked by "similar to". strict: same part of speech only."""
        o = _norm(other)
        return any(o in self.members[s] for s in self._with_similar(self._synsets(word, pos, strict)))

    def is_antonym(self, word: str, other: str, pos: str | None = None, strict: bool = False) -> bool:
        o = _norm(other)
        opposite: set[str] = set()
        for s in self._with_similar(self._synsets(word, pos, strict)):
            opposite |= self.antonym.get(s, set())
        return any(o in self.members[s] for s in self._with_similar(opposite))

    def ranked_senses(self, word: str, pos: str | None, definition: str) -> list[tuple[float, int, str, str]]:
        """The word's WordNet senses for this part of speech, best match for the
        definition first: (score, WordNet rank, sense id, synset). The score
        adds up the weight of the content words both definitions share."""
        senses = self._senses(word, pos, strict=True)
        bag = _bag(definition, word)
        me = _stem(_norm(word))
        out = []
        for rank, (_p, syn, sid) in enumerate(senses):
            shared = (bag & self.gloss_bag.get(syn, set())) - {me}
            score = sum(self.idf.get(t, 0.0) for t in shared)
            out.append((score, rank, sid, syn))
        out.sort(key=lambda x: (-x[0], x[1]))
        return out

    # Below this, a match rests on one everyday word ("good"), so WordNet's own
    # first (most frequent) sense is a safer guess.
    CONFIDENT = 6.0

    def chosen_senses(self, word: str, pos: str | None, definition: str) -> list[tuple[float, int, str, str]]:
        """The senses that match the definition, from the first TOP_SYNSETS only:
        the clear winner and any close runner-up, or WordNet's first sense when
        nothing matches well. None when the definition clearly matches a less
        common sense instead (its synonyms would be for another meaning)."""
        ranked = self.ranked_senses(word, pos, definition)
        top_ranked = [r for r in ranked if r[1] < TOP_SYNSETS]
        if not top_ranked:
            return []
        top = top_ranked[0][0]
        if top < self.CONFIDENT:
            if ranked[0][0] >= self.CONFIDENT:
                return []
            return [min(top_ranked, key=lambda r: r[1])]
        return [r for r in top_ranked if r[0] >= 0.6 * top]

    def best_sense(self, word: str, pos: str | None, definition: str) -> tuple[str, str, float] | None:
        chosen = self.chosen_senses(word, pos, definition)
        if not chosen:
            return None
        score, _rank, sid, syn = chosen[0]
        return sid, syn, score

    def synset_lemmas(self, word: str, pos: str | None, definition: str) -> list[str]:
        """Other lemmas of the synset that best matches the definition."""
        found = self.best_sense(word, pos, definition)
        if not found:
            return []
        me = _norm(word)
        return [m for m in self.members[found[1]] if m != me]

    def antonyms(self, word: str, pos: str | None, definition: str) -> list[str]:
        """Direct antonyms, plus indirect ones: a satellite adjective takes the
        antonym of its "similar to" head. Uses the senses chosen_senses picks."""
        chosen = self.chosen_senses(word, pos, definition)
        me = _norm(word)
        out: list[str] = []

        def add(sense_ids: set[str]) -> None:
            for t in sorted(sense_ids):
                lemma = self.sense_lemma.get(t)
                if lemma and lemma not in out and lemma != me:
                    out.append(lemma)

        for _score, _rank, sid, syn in chosen:
            add(self.sense_ants.get(sid, set()))
            if self.synset_pos.get(syn) == "s":
                for head in sorted(self.similar.get(syn, set())):
                    if self.synset_pos.get(head) == "a":
                        for head_sense in self.ant_senses.get(head, []):
                            add(self.sense_ants[head_sense])
        return out
