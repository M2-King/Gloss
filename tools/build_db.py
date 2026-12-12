#!/usr/bin/env python3
"""Build gloss.sqlite, the read-only dictionary that ships inside Gloss.

Sources (both Wiktionaries are CC BY-SA, so the output database is too):
  * Simple English Wiktionary, extracted by Wiktextract (kaikki.org).
    Its definitions are written for learners, so they win when they exist.
  * English Wiktionary, extracted by Wiktextract (kaikki.org), English entries.
  * wordfreq Zipf scores for headword selection and frequency bands.
  * Open English WordNet (CC BY 4.0) to confirm synonyms and antonyms.
  * Optional: Tatoeba sentences (CC BY 2.0 FR) for headwords without an example.
  * Optional: the CMU Pronouncing Dictionary (BSD licence) for a US IPA when
    Wiktionary has no pronunciation for a word.

Downloads (see tools/README.md):
  https://kaikki.org/dictionary/downloads/simple/simple-extract.jsonl.gz
  https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl
  https://raw.githubusercontent.com/cmusphinx/cmudict/master/cmudict.dict
  https://github.com/globalwordnet/english-wordnet/releases/download/2025-edition/english-wordnet-2025.xml.gz
  https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2

Usage:
  python tools/build_db.py \
      --simple raw/simple-extract.jsonl.gz \
      --en raw/kaikki.org-dictionary-English.jsonl \
      --cmudict raw/cmudict.dict \
      --wordnet raw/english-wordnet-2025.xml.gz \
      --tatoeba raw/eng_sentences.tsv.bz2 \
      --out build/gloss.sqlite
"""

from __future__ import annotations

import argparse
import datetime as dt
import gzip
import json
import math
import os
import random
import re
import sqlite3
import sys
import time
from collections import Counter, defaultdict
from dataclasses import dataclass, field

import orjson
import wordfreq

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from syllables import arpabet_to_ipa, syllabify  # noqa: E402
from tatoeba import pick_examples  # noqa: E402
from wordnet import WordNet  # noqa: E402

# ---------------------------------------------------------------------------
# Settings

MIN_ZIPF = 2.0            # keep headwords at or above this (plus all of Simple)
MIN_PHRASE_ZIPF = 3.0     # multi-word headwords from en.wiktionary need more
# ...except idioms (a sense tagged "idiomatic"): wordfreq can only estimate a
# phrase from its words, which says nothing about "kick the bucket". They need
# only the translations (--min-trans-phrase).
MAX_SENSES = 8
MAX_SENSES_PER_POS = 4
MAX_RELATIONS = 6
MAX_WORDNET_SYNONYMS = 4  # fallback synonyms taken from a WordNet synset
MAX_COLLOCATIONS = 6
BAND_COMMON = 4.0         # Common >= 4.0, Less common 2.5-4.0, Rare < 2.5
BAND_LESS = 2.5

POS_NAMES = {
    "noun": "noun", "verb": "verb", "adj": "adjective", "adv": "adverb",
    "pron": "pronoun", "prep": "preposition", "conj": "conjunction",
    "intj": "interjection", "det": "determiner", "article": "article",
    "num": "number", "particle": "particle", "phrase": "phrase",
    "prep_phrase": "phrase", "contraction": "contraction", "abbrev": "abbreviation",
    "proverb": "saying", "prefix": "prefix", "suffix": "suffix", "name": "name",
    "symbol": "symbol",
}
EN_POS = {
    "noun", "verb", "adj", "adv", "pron", "prep", "conj", "intj", "det",
    "article", "num", "particle", "phrase", "prep_phrase", "contraction", "abbrev",
}

SKIP_SENSE_TAGS = {
    "obsolete", "archaic", "misspelling", "eye-dialect", "pronunciation-spelling",
    "nonstandard", "no-gloss", "obsolete-form", "historical-spelling",
}
WEAK_SENSE_TAGS = {"rare", "dated", "dialectal", "regional", "uncommon", "poetic"}
REGISTER_TAGS = {
    "formal": "formal", "informal": "informal", "colloquial": "informal",
    "slang": "slang", "literary": "literary", "poetic": "literary",
    "dated": "dated", "humorous": "humorous", "offensive": "offensive",
    "vulgar": "offensive", "derogatory": "offensive", "pejorative": "offensive",
    "technical": "technical", "childish": "childish",
}
TOPIC_LABELS = {
    "natural-sciences": "SCIENCE", "sciences": "SCIENCE", "physical-sciences": "SCIENCE",
    "science": "SCIENCE", "hydrology": "SCIENCE", "oceanography": "SCIENCE",
    "biology": "BIOLOGY", "microbiology": "BIOLOGY", "cytology": "BIOLOGY",
    "physiology": "BIOLOGY", "mycology": "BIOLOGY", "genetics": "BIOLOGY",
    "ecology": "ECOLOGY", "botany": "BOTANY", "zoology": "ZOOLOGY",
    "entomology": "ZOOLOGY", "ornithology": "ZOOLOGY", "ichthyology": "ZOOLOGY",
    "chemistry": "CHEMISTRY", "biochemistry": "CHEMISTRY", "physics": "PHYSICS",
    "astronomy": "ASTRONOMY", "geology": "GEOLOGY", "mineralogy": "GEOLOGY",
    "geography": "GEOGRAPHY", "meteorology": "WEATHER", "climatology": "WEATHER",
    "medicine": "MEDICINE", "pathology": "MEDICINE", "pharmacology": "MEDICINE",
    "surgery": "MEDICINE", "neurology": "MEDICINE", "psychiatry": "MEDICINE",
    "immunology": "MEDICINE", "dentistry": "DENTISTRY", "anatomy": "ANATOMY",
    "psychology": "PSYCHOLOGY", "philosophy": "PHILOSOPHY", "logic": "LOGIC",
    "mathematics": "MATHS", "geometry": "MATHS", "algebra": "MATHS",
    "statistics": "STATISTICS", "computing": "COMPUTING", "programming": "COMPUTING",
    "software": "COMPUTING", "internet": "INTERNET", "technology": "TECHNOLOGY",
    "electronics": "ELECTRONICS", "engineering": "ENGINEERING",
    "telecommunications": "TECHNOLOGY", "law": "LAW", "business": "BUSINESS",
    "finance": "FINANCE", "banking": "FINANCE", "trading": "FINANCE",
    "economics": "ECONOMICS", "accounting": "ACCOUNTING", "marketing": "MARKETING",
    "government": "POLITICS", "politics": "POLITICS", "military": "MILITARY",
    "religion": "RELIGION", "christianity": "RELIGION", "theology": "RELIGION",
    "grammar": "GRAMMAR", "linguistics": "LANGUAGE", "phonetics": "LANGUAGE",
    "music": "MUSIC", "arts": "ART", "art": "ART", "architecture": "ARCHITECTURE",
    "literature": "LITERATURE", "film": "FILM", "theater": "THEATRE",
    "photography": "PHOTOGRAPHY", "fashion": "FASHION", "cooking": "COOKING",
    "food": "FOOD", "agriculture": "FARMING", "sports": "SPORT", "football": "FOOTBALL",
    "soccer": "FOOTBALL", "cricket": "CRICKET", "baseball": "BASEBALL", "golf": "GOLF",
    "tennis": "TENNIS", "chess": "CHESS", "card-games": "CARDS", "gambling": "GAMBLING",
    "nautical": "SAILING", "aviation": "AVIATION", "history": "HISTORY",
    "archaeology": "ARCHAEOLOGY", "anthropology": "ANTHROPOLOGY", "sociology": "SOCIETY",
    "mythology": "MYTHOLOGY", "education": "EDUCATION",
}
FORM_TAGS = {
    "plural", "past", "participle", "present", "third-person", "singular",
    "comparative", "superlative", "gerund",
}
BAD_FORM_TAGS = {
    "archaic", "obsolete", "nonstandard", "dialectal", "rare", "table-tags",
    "inflection-template", "romanization", "misspelling", "class", "first-person",
    "second-person", "subjunctive", "imperative", "infinitive", "positive",
}
ETY_TEMPLATES = {
    "inh", "inh+", "der", "der+", "bor", "bor+", "lbor", "obor", "slbor",
    "uder", "ubor", "inh-lite", "der-lite", "cal", "calque",
}
SIMPLE_FORM_OF = re.compile(
    r"^(?:The |A )?(?:plural form|plural|present participle|third-person singular form|"
    r"third-person singular|past tense and past participle|past tense|past participle|"
    r"comparative form|superlative form|comparative|superlative|simple past|"
    r"-ing form|negative form)(?: form)? of (.+?)\.?$",
    re.IGNORECASE,
)
EN_FORM_OF = re.compile(
    r"^(?:(?:simple )?past tense|past participle|present participle|plural|"
    r"third-person singular simple present indicative|comparative|superlative|"
    r"alternative (?:form|spelling)|obsolete (?:form|spelling)|archaic (?:form|spelling)|"
    r"misspelling|nonstandard spelling)(?: and [a-z ]+)? (?:form )?of ",
    re.IGNORECASE,
)
# Senses that don't teach the meaning of a word.
JUNK_DEF = re.compile(
    r"^Used other than figuratively or idiomatically|\bis an? (?:male |female |unisex )?given name\b|"
    r"^An? (?:male |female |unisex )?given name\b|\bis an? (?:English )?surname\b|^An? surname\b|"
    r"^(?:A )?(?:habitational )?surname\b",
    re.IGNORECASE,
)
EMPTY_OPENER = re.compile(r"^(?:(?:It|This) (?:means|refers to)|The word \S+ means)(?: that)?\s+")
CJK = re.compile(r"[⺀-鿿豈-﫿　-〿＀-￯가-힯]")
LATIN_OK = re.compile(r"^[\sA-Za-zÀ-ɏḀ-ỿ̀-ͯ'’\-.,()]+$")
HEADWORD_OK = re.compile(r"^[A-Za-zÀ-ɏ][A-Za-zÀ-ɏ'’\- .]*$")

# ---------------------------------------------------------------------------
# Small helpers

_zipf_cache: dict[str, float] = {}
_freq_dict: dict[str, float] = {}


def zipf(word: str) -> float:
    w = word.lower().replace("’", "'")
    z = _zipf_cache.get(w)
    if z is not None:
        return z
    f = _freq_dict.get(w)
    if f is not None:
        z = round(math.log10(f) + 9, 2)
    elif re.search(r"[\s\-']", w):
        # wordfreq builds a phrase's frequency from its words, which overrates
        # phrases ("service area" vs "serious"), so take half a point per extra word.
        n_tokens = len([t for t in re.split(r"[\s\-]+", w) if t])
        z = max(0.0, round(wordfreq.zipf_frequency(w, "en") - 0.5 * (n_tokens - 1), 2))
    else:
        z = 0.0
    _zipf_cache[w] = z
    return z


def headword_kind(word: str) -> str:
    if " " in word:
        return "phrase"
    if "-" in word:
        return "compound"
    if word != word.lower():
        return "capital"
    return "word"


def band(z: float) -> int:
    return 0 if z >= BAND_COMMON else (1 if z >= BAND_LESS else 2)


def read_jsonl(path: str):
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rb") as f:
        for line in f:
            if line.strip():
                yield orjson.loads(line)


def clean_text(s: str) -> str:
    s = s.replace(" ", " ").replace("’", "’")
    s = re.sub(r"\[\s*…\s*\]|\[\.\.\.\]", "…", s)
    s = re.sub(r"\s+", " ", s).strip()
    return s


def clean_def(s: str) -> str | None:
    s = clean_text(s)
    if not s or s.startswith(":") or "short section" in s or "short entry" in s:
        return None
    if JUNK_DEF.search(s):
        return None
    if CJK.search(s):
        return None
    # Empty openers: "It means the occurrence of ..." -> "The occurrence of ...".
    s = EMPTY_OPENER.sub("", s, count=1)
    # Long Wiktionary definitions often restate themselves after a semicolon.
    if len(s) > 110 and ";" in s:
        s = s.split(";")[0].strip()
    # Trailing editorial notes in brackets.
    s = re.sub(r"\s*\((?:[^()]*\b(?:especially|chiefly|now|often|usually)\b[^()]*)\)\.?$", "", s, flags=re.I)
    s = s.strip().rstrip(":;,")
    if len(s) < 2:
        return None
    s = s[0].upper() + s[1:]
    if s[-1] not in ".!?)”\"":
        s += "."
    return s


def clean_example(s: str) -> str | None:
    s = clean_text(s)
    if len(s) > 2 and s[0] in "“\"" and s[-1] in "”\"" and not re.search(r"[“”\"]", s[1:-1]):
        s = s[1:-1].strip()
    if not s or CJK.search(s) or len(s) < 6:
        return None
    s = s[0].upper() + s[1:] if s[0].islower() and not s.startswith("e.g") else s
    return s


def ipa_ok(ipa: str) -> bool:
    return ipa.startswith("/") and ipa.endswith("/") and len(ipa) > 2


def pick_ipa(sounds: list[dict]) -> tuple[str | None, str | None]:
    uk = us = plain = None
    for snd in sounds or []:
        ipa = snd.get("ipa")
        if not ipa or not ipa_ok(ipa):
            continue
        tags = set(snd.get("tags", [])) | set(snd.get("raw_tags", []))
        if uk is None and tags & {"Received-Pronunciation", "UK", "British", "England"}:
            uk = ipa
        if us is None and tags & {"General-American", "US", "North-America"}:
            us = ipa
        if plain is None and not tags & {"Australia", "New-Zealand", "Scotland", "Ireland",
                                         "India", "South-Africa", "Canada", "Northern-England",
                                         "Wales", "stressed", "unstressed"}:
            plain = ipa
    if uk is None and us is None:
        return plain, plain
    return uk, us


def hyph_parts(d: dict) -> list[str] | None:
    hs = d.get("hyphenations")
    if hs and isinstance(hs, list) and hs[0].get("parts"):
        return [p for p in hs[0]["parts"] if p]
    h = d.get("hyphenation")
    if isinstance(h, str) and h:
        return [p for p in re.split(r"[‧·\-]", h) if p]
    if isinstance(h, list) and h:
        return [p for p in re.split(r"[‧·\-]", h[0]) if p]
    return None


def year_of(ref: str) -> int | None:
    m = re.match(r"\s*(?:c\.\s*)?(\d{4})", ref or "")
    return int(m.group(1)) if m else None


def split_collocations(text: str, headword: str) -> list[str]:
    out = []
    for part in re.split(r"\s*[,;]\s*", text):
        part = part.strip(" .")
        if 2 <= len(part.split()) <= 4 and headword.lower() in part.lower():
            out.append(part)
    return out


def etymology_steps(templates: list[dict]) -> list[list[str]] | None:
    chain: list[list[str]] = []
    seen = set()
    for t in templates or []:
        if t.get("name") not in ETY_TEMPLATES:
            continue
        a = t.get("args", {})
        term = (a.get("3") or "").strip()
        exp = t.get("expansion") or ""
        if not term or term in ("-", "") or term.startswith("*"):
            continue
        idx = exp.find(term)
        lang = exp[:idx].strip() if idx > 0 else ""
        # "Learned borrowing from Latin", "Calque of German" -> the language.
        lang = re.sub(r"^.*\b(?:from|of)\s+", "", lang).strip()
        if not lang or lang.startswith("Proto-") or lang in seen or len(lang) > 30:
            continue
        tr = (a.get("tr") or "").strip()
        if not tr and idx >= 0:
            m = re.match(r"\s*\(([^,“”()]+)", exp[idx + len(term):])
            if m:
                tr = m.group(1).strip()
        text = term if LATIN_OK.match(term) else tr
        if not text or not LATIN_OK.match(text):
            continue
        gloss = (a.get("t") or a.get("gloss") or a.get("4") or a.get("5") or "").strip()
        if gloss and not CJK.search(gloss) and gloss != text:
            text = f"{text}, “{gloss}”"
        seen.add(lang)
        chain.append([lang, text])
    if not chain:
        return None
    if len(chain) == 1:
        return [chain[0]]
    return [chain[-1], chain[0]]


# ---------------------------------------------------------------------------
# Collected data


@dataclass
class Sense:
    pos: str
    definition: str
    examples: list[str] = field(default_factory=list)
    domain: str | None = None
    register: str | None = None
    weak: bool = False


@dataclass
class Word:
    word: str
    senses_simple: dict[str, list[Sense]] = field(default_factory=dict)
    senses_en: dict[str, list[Sense]] = field(default_factory=dict)
    ipa_uk: str | None = None
    ipa_us: str | None = None
    hyph: list[str] | None = None
    forms: set[str] = field(default_factory=set)
    # (priority, word, rank_by_frequency, pos): lower priority numbers are shown
    # first. 0 Simple English, 1 senses we show, 2 senses we don't show,
    # 3 whole-entry lists, 4 Thesaurus pages, 5 WordNet itself. Lists that are
    # just alphabetical get ranked by frequency; editor-ordered lists keep their order.
    syn: list[tuple[int, str, bool, str]] = field(default_factory=list)
    ant: list[tuple[int, str, bool, str]] = field(default_factory=list)
    rel: list[str] = field(default_factory=list)
    colloc: list[tuple[int, str, bool]] = field(default_factory=list)
    trans: int = 0          # translations on en.wiktionary: a sign the word is really used
    etym: list[list[str]] | None = None
    en_uk: bool = False     # en.wiktionary already supplied these
    en_us: bool = False
    en_hyph: bool = False
    en_etym: bool = False
    idiom: bool = False     # a multi-word entry with a sense tagged "idiomatic"


words: dict[str, Word] = {}
form_of: dict[str, set[str]] = defaultdict(set)   # form (lower) -> lemma words
stats = Counter()


def get_word(w: str) -> Word:
    obj = words.get(w)
    if obj is None:
        obj = words[w] = Word(w)
    return obj


def collect_forms(d: dict, target: Word) -> None:
    for f in d.get("forms", []) or []:
        form = (f.get("form") or "").strip()
        tags = set(f.get("tags", []))
        if not form or form in ("-", "–", "—") or " " in form or form == target.word:
            continue
        if not tags & FORM_TAGS or tags & BAD_FORM_TAGS:
            continue
        if not HEADWORD_OK.match(form):
            continue
        target.forms.add(form.lower())


# ---------------------------------------------------------------------------
# Pass 1: Simple English Wiktionary


def load_simple(path: str) -> None:
    for d in read_jsonl(path):
        if d.get("redirect") or d.get("lang_code") != "en":
            continue
        word = clean_text(d.get("word", ""))
        pos = d.get("pos")
        if not word or not HEADWORD_OK.match(word):
            continue
        senses: list[Sense] = []
        for s in d.get("senses", []):
            glosses = s.get("glosses") or []
            if not glosses:
                continue
            g = clean_text(glosses[-1])
            m = SIMPLE_FORM_OF.match(g)
            if m:
                lemma = m.group(1).strip(" .\"“”")
                if lemma and lemma != word:
                    form_of[word.lower()].add(lemma)
                continue
            if set(s.get("tags", [])) & SKIP_SENSE_TAGS:
                continue
            definition = clean_def(g)
            if not definition:
                continue
            exs = []
            for e in s.get("examples", []):
                t = clean_example(e.get("text", ""))
                if t and len(t) <= 160:
                    exs.append(t)
            senses.append(Sense(pos=pos, definition=definition, examples=exs[:2]))
            w = get_word(word)
            w.syn += sense_list(s.get("synonyms"), 0, pos)
            w.ant += sense_list(s.get("antonyms"), 0, pos)
        if not senses:
            continue
        w = get_word(word)
        w.senses_simple.setdefault(pos, []).extend(senses)
        w.syn += entry_list(d.get("synonyms"), pos)
        w.ant += entry_list(d.get("antonyms"), pos)
        uk, us = pick_ipa(d.get("sounds", []))
        if w.ipa_uk is None and uk:
            w.ipa_uk = uk
        if w.ipa_us is None and us:
            w.ipa_us = us
        if w.hyph is None:
            w.hyph = hyph_parts(d)
        if w.etym is None:
            w.etym = etymology_steps(d.get("etymology_templates", []))
        collect_forms(d, w)
        stats["simple_entries"] += 1


# ---------------------------------------------------------------------------
# Pass 2: English Wiktionary


OLD_TAGS = {"archaic", "obsolete", "dated", "rare"}


def sense_list(items: list[dict] | None, prio: int, pos: str) -> list[tuple[int, str, bool, str]]:
    """Synonyms or antonyms listed under one sense: (priority, word, alphabetical, pos)."""
    words_ = [x["word"] for x in items or []
              if x.get("word") and not (set(x.get("tags") or []) | set(x.get("raw_tags") or [])) & OLD_TAGS]
    alphabetical = len(words_) >= 4 and words_ == sorted(words_, key=str.lower)
    return [(prio, wd, alphabetical, pos) for wd in words_]


def entry_list(items: list[dict] | None, pos: str) -> list[tuple[int, str, bool, str]]:
    """Synonyms or antonyms listed for a whole entry or on a Thesaurus page. They
    mix meanings, so build() keeps one only when WordNet confirms the pair."""
    return [(4 if (x.get("source") or "").startswith("Thesaurus:") else 3, x["word"], True, pos)
            for x in items or []
            if x.get("word") and not (set(x.get("tags") or []) | set(x.get("raw_tags") or [])) & OLD_TAGS]


def en_examples(s: dict, word: str) -> tuple[list[str], list[str]]:
    usage, quotes, colloc = [], [], []
    for e in s.get("examples", []) or []:
        if e.get("english") or e.get("translation") or e.get("roman"):
            continue
        text = e.get("text") or ""
        if "collocation" in (e.get("tags") or []):
            colloc.extend(split_collocations(text, word))
            continue
        t = clean_example(text)
        if not t:
            continue
        if e.get("type", "example") == "example":
            if len(t) <= 140:
                usage.append(t)
        else:
            y = year_of(e.get("ref", ""))
            if y and y >= 1950 and len(t) <= 120 and not t.startswith("…"):
                quotes.append(t)
    return (usage or quotes)[:2], colloc


def load_en(path: str, simple_words: set[str]) -> None:
    t0 = time.time()
    for n, d in enumerate(read_jsonl(path), 1):
        if n % 200000 == 0:
            print(f"  en: {n:,} lines, {time.time() - t0:.0f}s", flush=True)
        if d.get("lang_code") != "en":
            continue
        word = d.get("word") or ""
        pos = d.get("pos")
        if not word or not HEADWORD_OK.match(word):
            continue
        idiomatic = " " in word and any("idiomatic" in (s.get("tags") or []) for s in d.get("senses") or [])
        z = zipf(word)
        if z < MIN_ZIPF and word not in simple_words and not idiomatic:
            continue
        stats["en_entries_seen"] += 1
        senses: list[Sense] = []
        colloc: list[str] = []
        syn: list[str] = []
        ant: list[str] = []
        for s in d.get("senses", []) or []:
            targets = [x.get("word") for x in (s.get("form_of") or []) + (s.get("alt_of") or [])]
            glosses = s.get("glosses") or []
            if targets or (glosses and EN_FORM_OF.match(glosses[-1])):
                for t in targets:
                    if t and t != word:
                        form_of[word.lower()].add(t)
                continue
            tags = set(s.get("tags", []) or [])
            if tags & SKIP_SENSE_TAGS or not glosses or pos not in EN_POS:
                continue
            definition = clean_def(glosses[-1])
            if not definition:
                continue
            exs, col = en_examples(s, word)
            colloc.extend(col)
            domain = None
            for tp in s.get("topics", []) or []:
                if tp in TOPIC_LABELS:
                    domain = TOPIC_LABELS[tp]
                    break
            register = None
            for tg in s.get("tags", []) or []:
                if tg in REGISTER_TAGS:
                    register = REGISTER_TAGS[tg]
                    break
            senses.append(Sense(pos=pos, definition=definition, examples=exs, domain=domain,
                                register=register, weak=bool(tags & WEAK_SENSE_TAGS)))
            # Synonyms of senses we show come first; Simple English replaces
            # en.wiktionary senses for the same part of speech.
            shown = 2 if word in words and pos in words[word].senses_simple else 1
            syn += sense_list(s.get("synonyms"), shown, pos)
            ant += sense_list(s.get("antonyms"), shown, pos)
        w = None
        if senses:
            w = get_word(word)
            w.senses_en.setdefault(pos, []).extend(senses)
        elif word in words:
            w = words[word]
        if w is None:
            continue
        w.idiom = w.idiom or idiomatic
        w.syn += syn + entry_list(d.get("synonyms"), pos)
        w.ant += ant + entry_list(d.get("antonyms"), pos)
        w.colloc += [(0, c, False) for c in colloc]
        w.trans = max(w.trans, len(d.get("translations") or [])
                      + sum(len(s.get("translations") or []) for s in d.get("senses") or []))
        for x in (d.get("related", []) or []) + (d.get("derived", []) or []):
            r = x.get("word")
            if not r:
                continue
            toks = r.split()
            if 2 <= len(toks) <= 3 and word.lower() in toks and r == r.lower():
                w.colloc.append((1, r, True))
            elif " " not in r:
                w.rel.append(r)
        uk, us = pick_ipa(d.get("sounds", []))
        # en.wiktionary pronunciations are better tagged, so they win.
        if uk and not w.en_uk:
            w.ipa_uk, w.en_uk = uk, True
        if us and not w.en_us:
            w.ipa_us, w.en_us = us, True
        if not w.en_hyph:
            hp = hyph_parts(d)
            if hp:
                w.hyph, w.en_hyph = hp, True
        if not w.en_etym:
            steps = etymology_steps(d.get("etymology_templates", []))
            if steps:
                w.etym, w.en_etym = steps, True
        collect_forms(d, w)
    print(f"  en: done, {time.time() - t0:.0f}s", flush=True)


# ---------------------------------------------------------------------------
# Assemble


def choose_senses(w: Word) -> list[Sense]:
    """Simple English senses win per part of speech; en.wiktionary fills gaps."""
    out: list[Sense] = []
    for pos, ss in w.senses_simple.items():
        out.extend(ss[:MAX_SENSES_PER_POS])
    for pos, ss in w.senses_en.items():
        if pos in w.senses_simple:
            continue
        strong = [s for s in ss if not s.weak]
        chosen = strong if len(strong) >= 1 else ss
        seen = set()
        uniq = []
        for s in chosen:
            key = s.definition.lower()
            if key in seen:
                continue
            seen.add(key)
            uniq.append(s)
        out.extend(uniq[:MAX_SENSES_PER_POS])
    return out[:MAX_SENSES]


SCHEMA = """
PRAGMA page_size = 4096;
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
CREATE TABLE entry (
  id        INTEGER PRIMARY KEY,   -- ordered by frequency, most common first
  word      TEXT NOT NULL,
  zipf      REAL NOT NULL,
  band      INTEGER NOT NULL,      -- 0 Common, 1 Less common, 2 Rare
  pos       TEXT NOT NULL,         -- part of speech of the first sense
  short_def TEXT NOT NULL,
  ipa_uk    TEXT,
  ipa_us    TEXT,
  syllables TEXT,                  -- written syllables joined by '|'
  stress    INTEGER,               -- index of the stressed syllable
  register  TEXT,
  source    INTEGER NOT NULL       -- 1 Simple English Wiktionary, 2 English Wiktionary
);
CREATE INDEX entry_word ON entry(word COLLATE NOCASE);
CREATE TABLE sense (
  entry_id INTEGER NOT NULL,
  ord      INTEGER NOT NULL,
  pos      TEXT NOT NULL,
  def      TEXT NOT NULL,
  ex1      TEXT,
  ex2      TEXT,
  domain   TEXT,
  register TEXT,
  PRIMARY KEY (entry_id, ord)
) WITHOUT ROWID;
CREATE TABLE relation (
  entry_id  INTEGER NOT NULL,
  kind      INTEGER NOT NULL,      -- 0 synonym, 1 antonym, 2 related, 3 collocation
  ord       INTEGER NOT NULL,
  word      TEXT NOT NULL,
  target_id INTEGER,               -- entry it links to, if any
  PRIMARY KEY (entry_id, kind, ord)
) WITHOUT ROWID;
CREATE TABLE etymology (entry_id INTEGER PRIMARY KEY, steps TEXT NOT NULL);
CREATE TABLE form (form TEXT NOT NULL, entry_id INTEGER NOT NULL, PRIMARY KEY (form, entry_id)) WITHOUT ROWID;
CREATE TABLE term (
  id       INTEGER PRIMARY KEY,    -- headwords first, then forms; each by frequency
  term     TEXT NOT NULL,          -- lowercase
  entry_id INTEGER NOT NULL,
  kind     INTEGER NOT NULL        -- 0 headword, 1 inflected form
);
CREATE INDEX term_term ON term(term);
CREATE VIRTUAL TABLE term_fts USING fts5(
  term, content='term', content_rowid='id',
  tokenize="unicode61 remove_diacritics 2", prefix='1 2 3'
);
-- Example sentences, for phrase search ("occasional showers"). Contentless (only
-- the index is stored); the rowid points back to the sentence:
-- entry_id * 16 + sense ord * 2 + (0 for ex1, 1 for ex2).
CREATE VIRTUAL TABLE example_fts USING fts5(
  text, content='', tokenize="unicode61 remove_diacritics 2"
);
CREATE TABLE wotd (day INTEGER PRIMARY KEY, entry_id INTEGER NOT NULL);
CREATE TABLE difference (
  entry_id INTEGER NOT NULL,
  synonym  TEXT NOT NULL,
  note     TEXT NOT NULL,
  PRIMARY KEY (entry_id, synonym)
) WITHOUT ROWID;
"""

ATTRIBUTION = (
    "Definitions, examples, pronunciations and word origins come from Wiktionary "
    "(English Wiktionary and Simple English Wiktionary), extracted with Wiktextract "
    "by kaikki.org. Wiktionary text is available under the Creative Commons "
    "Attribution-ShareAlike licence (CC BY-SA 4.0); this word list is shared under "
    "the same licence. Synonyms and opposites are checked against Open English "
    "WordNet (CC BY 4.0). Extra example sentences come from Tatoeba (tatoeba.org, "
    "CC BY 2.0 FR). Some US pronunciations come from the CMU Pronouncing Dictionary "
    "(Copyright 1993-2015 Carnegie Mellon University, BSD licence). Word frequencies "
    "come from wordfreq by Robyn Speer (data under CC BY-SA 4.0)."
)


def example_index_rows(sense_rows) -> list[tuple[int, str]]:
    """(rowid, text) for example_fts from sense rows (entry_id, ord, pos, def, ex1, ex2, ...)."""
    return [(row[0] * 16 + row[1] * 2 + n, text)
            for row in sense_rows for n, text in enumerate((row[4], row[5])) if text]


def load_cmudict(path: str) -> dict[str, list[str]]:
    """First pronunciation of each word in cmudict.dict (github.com/cmusphinx/cmudict)."""
    out: dict[str, list[str]] = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            parts = line.split("#")[0].split()
            if len(parts) >= 2 and "(" not in parts[0] and parts[0] not in out:
                out[parts[0]] = parts[1:]
    return out


def build(args) -> None:
    global _freq_dict
    print("Loading wordfreq …", flush=True)
    _freq_dict = wordfreq.get_frequency_dict("en", wordlist="large")

    print("Pass 1: Simple English Wiktionary", flush=True)
    load_simple(args.simple)
    simple_words = {w for w, o in words.items() if o.senses_simple}
    print(f"  {len(simple_words):,} Simple English headwords", flush=True)

    print("Pass 2: English Wiktionary", flush=True)
    load_en(args.en, simple_words)

    print("Assembling …", flush=True)
    # Which words are inflected forms of another word (ran -> run)?
    form_index: dict[str, set[str]] = defaultdict(set)
    for w in words.values():
        for f in w.forms:
            form_index[f].add(w.word)
    for f, lemmas in form_of.items():
        form_index[f] |= lemmas

    chosen: list[tuple[Word, list[Sense], float]] = []
    kinds: Counter = Counter()
    for w in words.values():
        senses = choose_senses(w)
        if not senses:
            continue
        z = zipf(w.word)
        kind = headword_kind(w.word)
        if kind == "phrase" and w.idiom and not w.senses_simple:
            # Idioms: wordfreq's estimate from the words means nothing here (it
            # dropped "kick the bucket"), so only the translations count.
            if w.trans < args.min_trans_phrase:
                continue
            if z < MIN_PHRASE_ZIPF:
                stats["idioms_below_phrase_zipf"] += 1
        elif not w.senses_simple:
            # wordfreq estimates phrases and compounds from their parts, which
            # overrates them, so those also need translations on Wiktionary
            # (a good sign that people really use them).
            if z < MIN_ZIPF:
                continue
            if kind == "phrase" and (w.trans < args.min_trans_phrase or z < MIN_PHRASE_ZIPF):
                continue
            if kind == "compound" and w.trans < args.min_trans_compound:
                continue
            if kind == "capital" and w.trans < args.min_trans_capital:
                continue
            if kind == "word" and form_index.get(w.word.lower(), set()) - {w.word} \
                    and w.trans < args.min_trans_form:
                continue  # "ran" is only reachable as a form of "run"
        kinds[kind] += 1
        chosen.append((w, senses, z))
    print("  kept: " + ", ".join(f"{k} {v:,}" for k, v in kinds.most_common()), flush=True)
    print(f"  idioms kept below the phrase frequency: {stats['idioms_below_phrase_zipf']:,}", flush=True)
    # Most frequent first; "and" before "AND".
    chosen.sort(key=lambda t: (-t[2], t[0].word.lower(), t[0].word != t[0].word.lower(), t[0].word))
    ids = {w.word: i for i, (w, _, _) in enumerate(chosen, 1)}
    lower_ids: dict[str, list[int]] = defaultdict(list)
    for w, _, _ in chosen:
        lower_ids[w.word.lower()].append(ids[w.word])

    def resolve(word: str) -> int | None:
        if word in ids:
            return ids[word]
        lst = lower_ids.get(word.lower())
        return lst[0] if lst else None

    wn = None
    if args.wordnet:
        print("Loading Open English WordNet …", flush=True)
        wn = WordNet(args.wordnet)

    tatoeba_used = 0
    if args.tatoeba:
        # One short Tatoeba sentence for headwords that have no example at all.
        need = [w.word for w, senses, _ in chosen if not any(s.examples for s in senses)]
        banned = {w.word.lower() for w, senses, _ in chosen
                  if any(s.register == "offensive" for s in senses)}
        print(f"Tatoeba: looking for examples for {len(need):,} headwords …", flush=True)
        picked = pick_examples(args.tatoeba, need, zipf, banned)
        for w, senses, _ in chosen:
            ex = picked.get(w.word)
            if ex and not any(s.examples for s in senses):
                senses[0].examples = [ex]
                tatoeba_used += 1

    if os.path.exists(args.out):
        os.remove(args.out)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    db = sqlite3.connect(args.out)
    db.executescript(SCHEMA)

    entry_rows, sense_rows, rel_rows, ety_rows, form_rows = [], [], [], [], set()
    # Headwords WordNet suggestions must not point to: every sense rare, dated,
    # regional or poetic, or any sense offensive.
    weak_ids = {ids[w.word] for w, senses, _ in chosen
                if not w.senses_simple and all(s.weak for s in senses)}
    weak_ids |= {ids[w.word] for w, senses, _ in chosen
                 if any(s.register in ("offensive", "slang") for s in senses)}
    wotd_candidates: list[int] = []
    syl_ok = cmu_used = 0
    cmu = load_cmudict(args.cmudict) if args.cmudict else {}
    for w, senses, z in chosen:
        eid = ids[w.word]
        first = senses[0]
        if not w.ipa_us and " " not in w.word:
            phones = cmu.get(w.word.lower())
            if phones:
                w.ipa_us = arpabet_to_ipa(phones)  # CMU dictionary fallback (US)
                cmu_used += 1
        ipa_for_stress = w.ipa_uk or w.ipa_us
        syl = syllabify(w.word, ipa_for_stress, w.hyph) if ipa_for_stress else None
        if syl:
            syl_ok += 1
        register = first.register
        short = first.definition
        entry_rows.append((
            eid, w.word, z, band(z), POS_NAMES.get(first.pos, first.pos), short,
            w.ipa_uk, w.ipa_us, "|".join(syl[0]) if syl else None, syl[1] if syl else None,
            register, 1 if w.senses_simple else 2,
        ))
        for i, s in enumerate(senses):
            sense_rows.append((eid, i, POS_NAMES.get(s.pos, s.pos), s.definition,
                               s.examples[0] if s.examples else None,
                               s.examples[1] if len(s.examples) > 1 else None,
                               s.domain, s.register))

        added: dict[int, list[str]] = defaultdict(list)

        def add_rel(kind: int, items: list, limit: int, need_target: bool) -> list[int]:
            """Keep the source order for curated lists; rank long lists by frequency.
            Returns the priorities of the rows added."""
            seen = {w.word.lower()} | {x.lower() for x in added[kind]}
            start = len(added[kind])
            resolved = []
            for order, item in enumerate(items):
                if isinstance(item, tuple):
                    prio, it, by_freq = item[:3]
                    sense_pos = item[3] if len(item) > 3 else None
                else:
                    prio, it, by_freq, sense_pos = 2, item, True, None
                it = clean_text(it)
                key = it.lower()
                if not it or key in seen or CJK.search(it) or not HEADWORD_OK.match(it):
                    continue
                if kind in (0, 1) and prio not in (0, 5) and " " in it:
                    continue  # multi-word synonyms only from Simple English or WordNet
                if kind in (0, 1) and prio in (3, 4):
                    # Whole-entry lists: WordNet must confirm the pair, same part of speech.
                    check = wn.is_synonym if kind == 0 else wn.is_antonym
                    if wn is None or not check(w.word, it, sense_pos, strict=True):
                        continue
                elif kind in (0, 1) and prio < 3 and in_wordnet:
                    # Sense lists: Open English WordNet must agree, for the same part of speech.
                    check = wn.is_synonym if kind == 0 else wn.is_antonym
                    if not check(w.word, it, sense_pos):
                        continue
                if prio == 5:
                    # From WordNet: an exact headword that isn't only rare, dated or offensive.
                    tid = ids.get(it)
                    if tid is None or tid in weak_ids:
                        continue
                else:
                    tid = resolve(it)
                if need_target and tid is None:
                    continue
                seen.add(key)
                sort_key = (prio, -zipf(it), order) if by_freq else (prio, 0, order)
                resolved.append((sort_key, it, tid))
            resolved.sort(key=lambda r: r[0])
            kept = resolved[:max(0, limit - start)]
            for o, (_k, it, tid) in enumerate(kept, start):
                rel_rows.append((eid, kind, o, it, tid))
                added[kind].append(it)
            return [k[0] for k, _it, _tid in kept]

        # Fall back to the plain Wiktionary sense lists only for words WordNet doesn't know.
        in_wordnet = wn is not None and wn.has(w.word)
        syn_from = add_rel(0, w.syn, MAX_RELATIONS, True)
        if not syn_from and wn is not None:
            # Still none: other lemmas of the WordNet synset that best matches sense 1.
            lemmas = wn.synset_lemmas(w.word, first.pos, first.definition)
            syn_from = add_rel(0, [(5, x, True, first.pos) for x in lemmas], MAX_WORDNET_SYNONYMS, True)
        wn_ants: list[tuple[int, str, bool, str]] = []
        if wn is not None:
            # WordNet's own opposites, direct and indirect, for each part of speech shown.
            done_pos: set[str] = set()
            for s in senses:
                if s.pos not in done_pos:
                    done_pos.add(s.pos)
                    wn_ants += [(5, x, True, s.pos) for x in wn.antonyms(w.word, s.pos, s.definition)]
        ant_from = add_rel(1, w.ant + wn_ants, MAX_RELATIONS, True)
        for name, got in (("syn", syn_from), ("ant", ant_from)):
            if got:
                stats[f"{name}_words"] += 1
                if any(p in (3, 4) for p in got):
                    stats[f"{name}_words_entry_list"] += 1
                if all(p == 5 for p in got):
                    stats[f"{name}_words_wordnet_only"] += 1
        add_rel(2, w.rel, MAX_RELATIONS, True)
        add_rel(3, w.colloc, MAX_COLLOCATIONS, False)
        if w.etym:
            ety_rows.append((eid, json.dumps(w.etym, ensure_ascii=False)))
        for f in w.forms:
            if f != w.word.lower():
                form_rows.add((f, eid))
        if (
            band(z) == 1 and " " not in w.word and w.word.islower()
            and first.pos in ("noun", "verb", "adj", "adv") and first.examples
            and syl and len(first.definition) <= 90
            and register not in ("offensive", "slang")
        ):
            wotd_candidates.append(eid)

    for form, lemmas in form_of.items():
        for lemma in lemmas:
            tid = resolve(lemma)
            if tid is not None and form != lemma.lower():
                form_rows.add((form, tid))

    db.executemany("INSERT INTO entry VALUES (?,?,?,?,?,?,?,?,?,?,?,?)", entry_rows)
    db.executemany("INSERT INTO sense VALUES (?,?,?,?,?,?,?,?)", sense_rows)
    assert MAX_SENSES <= 8, "example_fts rowids leave room for 8 senses per entry"
    example_rows = example_index_rows(sense_rows)
    db.executemany("INSERT INTO example_fts(rowid, text) VALUES (?,?)", example_rows)
    db.executemany("INSERT INTO relation VALUES (?,?,?,?,?)", rel_rows)
    db.executemany("INSERT INTO etymology VALUES (?,?)", ety_rows)
    db.executemany("INSERT INTO form VALUES (?,?)", sorted(form_rows))

    # Search terms: headwords first, then inflected forms, each by frequency.
    term_rows = []
    tid = 0
    for w, _, _ in chosen:
        tid += 1
        term_rows.append((tid, w.word.lower(), ids[w.word], 0))
    headword_lower = {w.word.lower() for w, _, _ in chosen}
    for form, eid in sorted(form_rows, key=lambda r: (r[1], r[0])):
        if form in headword_lower:
            continue  # the headword row already finds it; lookups use the form table
        tid += 1
        term_rows.append((tid, form, eid, 1))
    db.executemany("INSERT INTO term VALUES (?,?,?,?)", term_rows)
    db.execute("INSERT INTO term_fts(term_fts) VALUES ('rebuild')")

    rng = random.Random(20260101)
    rng.shuffle(wotd_candidates)
    db.executemany("INSERT INTO wotd VALUES (?,?)", list(enumerate(wotd_candidates)))

    meta = {
        "version": args.version,
        "built": dt.date.today().isoformat(),
        "entries": str(len(entry_rows)),
        "senses": str(len(sense_rows)),
        "forms": str(len(form_rows)),
        "wotd_epoch": "2026-01-01",
        "license": "CC BY-SA 4.0",
        "attribution": ATTRIBUTION,
        "source_simple": args.simple_source,
        "source_en": args.en_source,
    }
    db.executemany("INSERT INTO meta VALUES (?,?)", list(meta.items()))
    db.commit()
    db.execute("INSERT INTO term_fts(term_fts) VALUES ('optimize')")
    db.execute("INSERT INTO example_fts(example_fts) VALUES ('optimize')")
    db.commit()
    db.execute("VACUUM")
    db.execute("ANALYZE")
    db.commit()
    db.close()

    size = os.path.getsize(args.out)
    print()
    print(f"Headwords:          {len(entry_rows):,}")
    print(f"  from Simple:      {sum(1 for r in entry_rows if r[11] == 1):,}")
    print(f"Senses:             {len(sense_rows):,}")
    print(f"Inflected forms:    {len(form_rows):,}")
    print(f"Relations:          {len(rel_rows):,}")
    print(f"With synonyms:      {stats['syn_words']:,} headwords "
          f"({stats['syn_words_entry_list']:,} use whole-entry lists, "
          f"{stats['syn_words_wordnet_only']:,} only WordNet's synset)")
    print(f"With opposites:     {stats['ant_words']:,} headwords "
          f"({stats['ant_words_entry_list']:,} use whole-entry lists, "
          f"{stats['ant_words_wordnet_only']:,} only WordNet antonyms)")
    print(f"Etymologies:        {len(ety_rows):,}")
    with_ipa = sum(1 for r in entry_rows if r[6] or r[7])
    print(f"With IPA:           {with_ipa:,} ({with_ipa / max(1, len(entry_rows)):.0%})")
    print(f"  US IPA from CMU:  {cmu_used:,}")
    with_ex = sum(1 for w, senses, _ in chosen if any(s.examples for s in senses))
    print(f"With an example:    {with_ex:,} ({with_ex / max(1, len(entry_rows)):.0%}), "
          f"{tatoeba_used:,} from Tatoeba")
    print(f"With stress dots:   {syl_ok:,} ({syl_ok / max(1, len(entry_rows)):.0%})")
    print(f"Example index:      {len(example_rows):,} sentences")
    print(f"Word of the Day:    {len(wotd_candidates):,} candidates")
    bands = Counter(r[3] for r in entry_rows)
    print(f"Bands:              Common {bands[0]:,} · Less common {bands[1]:,} · Rare {bands[2]:,}")
    print(f"File size:          {size / 1e6:.1f} MB")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--simple", required=True, help="simple-extract.jsonl(.gz) from kaikki.org")
    ap.add_argument("--en", required=True, help="kaikki.org-dictionary-English.jsonl(.gz)")
    ap.add_argument("--out", default="build/gloss.sqlite")
    ap.add_argument("--cmudict", help="optional cmudict.dict for US IPA where Wiktionary has none")
    ap.add_argument("--wordnet", help="Open English WordNet english-wordnet-2025.xml.gz to check synonyms")
    ap.add_argument("--tatoeba", help="optional eng_sentences.tsv.bz2 for examples where none exist")
    ap.add_argument("--version", default="data-v1")
    ap.add_argument("--min-trans-phrase", type=int, default=4,
                    help="translations a multi-word headword needs (en.wiktionary only)")
    ap.add_argument("--min-trans-compound", type=int, default=2, help="same, for hyphenated words")
    ap.add_argument("--min-trans-capital", type=int, default=8, help="same, for capitalised words")
    ap.add_argument("--min-trans-form", type=int, default=5,
                    help="same, for words that are also an inflected form of another word")
    ap.add_argument("--simple-source", default="kaikki.org simplewiktionary extract")
    ap.add_argument("--en-source", default="kaikki.org English dictionary (enwiktionary)")
    build(ap.parse_args())


if __name__ == "__main__":
    main()
