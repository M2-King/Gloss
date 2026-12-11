"""Open English WordNet (CC BY 4.0) as a check on Wiktionary synonyms and antonyms.

Wiktionary synonym lists mix close synonyms with loosely related words
("serendipity" -> "casualty, hazard"). A synonym is kept only when WordNet
agrees: both words are in the same synset, or the synsets are linked by
"similar to". An antonym is kept when there is a WordNet antonym link between
the two words' synsets, allowing one "similar to" step on each side (WordNet
links "meticulous" to "careful", whose antonym "careless" is similar to "sloppy").

Download: https://github.com/globalwordnet/english-wordnet/releases
(english-wordnet-2025.xml.gz, WN-LMF format).
"""

from __future__ import annotations

import gzip
import xml.etree.ElementTree as ET
from collections import defaultdict

# Our parts of speech -> WordNet's (a = adjective head, s = adjective satellite).
POS_MAP = {
    "noun": "n", "verb": "v", "adj": "as", "adjective": "as", "adv": "r", "adverb": "r",
}


def _norm(word: str) -> str:
    return word.lower().replace("’", "'").replace("_", " ").strip()


class WordNet:
    def __init__(self, path: str) -> None:
        self.lemma_synsets: dict[str, list[tuple[str, str]]] = defaultdict(list)  # lemma -> [(pos, synset)]
        self.members: dict[str, set[str]] = defaultdict(set)                      # synset -> lemmas
        self.similar: dict[str, set[str]] = defaultdict(set)                      # synset <-> synset
        self.antonym: dict[str, set[str]] = defaultdict(set)                      # synset <-> synset
        sense_synset: dict[str, str] = {}
        sense_ants: list[tuple[str, str]] = []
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
                        sense_synset[sid] = syn
                        self.lemma_synsets[lemma].append((pos, syn))
                        self.members[syn].add(lemma)
                        for rel in sense.findall("SenseRelation"):
                            if rel.get("relType") == "antonym":
                                sense_ants.append((sid, rel.get("target")))
                    el.clear()
                elif tag == "Synset":
                    sid = el.get("id")
                    for rel in el.findall("SynsetRelation"):
                        if rel.get("relType") == "similar":
                            self.similar[sid].add(rel.get("target"))
                            self.similar[rel.get("target")].add(sid)
                    el.clear()
        for a, b in sense_ants:
            sa, sb = sense_synset.get(a), sense_synset.get(b)
            if sa and sb:
                self.antonym[sa].add(sb)
                self.antonym[sb].add(sa)

    def has(self, word: str) -> bool:
        return _norm(word) in self.lemma_synsets

    def _synsets(self, word: str, pos: str | None) -> set[str]:
        wanted = POS_MAP.get(pos or "", "")
        found = self.lemma_synsets.get(_norm(word), [])
        same_pos = {s for p, s in found if p in wanted} if wanted else set()
        return same_pos or {s for _p, s in found}

    def _with_similar(self, synsets: set[str]) -> set[str]:
        out = set(synsets)
        for s in synsets:
            out |= self.similar.get(s, set())
        return out

    def is_synonym(self, word: str, other: str, pos: str | None = None) -> bool:
        o = _norm(other)
        return any(o in self.members[s] for s in self._with_similar(self._synsets(word, pos)))

    def is_antonym(self, word: str, other: str, pos: str | None = None) -> bool:
        o = _norm(other)
        opposite: set[str] = set()
        for s in self._with_similar(self._synsets(word, pos)):
            opposite |= self.antonym.get(s, set())
        return any(o in self.members[s] for s in self._with_similar(opposite))
