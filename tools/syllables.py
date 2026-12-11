"""Syllables and stress for the stress-dots row.

The stressed syllable comes from the IPA primary stress mark (ˈ). The written
syllables come, in order of preference, from Wiktionary hyphenation, from TeX
hyphenation patterns (pyphen) or from a small rule-based splitter. A split is
only accepted when its syllable count matches the number of vowel sounds in
the IPA, so the big dot lands on the right part of the word.

The rule-based splitter follows the usual dictionary convention: a consonant
after a short stressed vowel closes that syllable (e·phem·er·al, cit·y),
otherwise it starts the next one (ba·na·na, pho·to).
"""

from __future__ import annotations

from dataclasses import dataclass

import pyphen

_PYPHEN = pyphen.Pyphen(lang="en_US", left=1, right=1)

# IPA vowel symbols. Diphthongs are runs of these and count as one nucleus.
_IPA_VOWELS = set("aeiouyæɑɒɐɔəɘɚɛɜɝɞɤɨɪʉʊʌʏøœɶɯɵ")
_SHORT_VOWELS = set("ɪɛeæʌɒʊaɑɔɐ")
_SYLLABIC = ("̩", "̍")  # n̩ l̩ m̩
_LENGTH = set("ːˑ")
_IGNORED = set("ːˑ̯ʰʷʲ̥̬̃̈̆̊͡‿")


@dataclass
class Nucleus:
    stress: int  # 0 none, 1 secondary, 2 primary
    short: bool
    run: str = ""  # the vowel symbols, e.g. "aɪə"


def _clean_ipa(ipa: str) -> str:
    ipa = ipa.strip().strip("/[]")
    return ipa.replace("(", "").replace(")", "")  # /ˈɪn(t)ə.nɛt/ -> optional sounds kept


def ipa_nuclei(ipa: str) -> list[Nucleus] | None:
    """Vowel sounds in order, with stress and length. None for phrases."""
    if not ipa:
        return None
    s = _clean_ipa(ipa)
    if " " in s or not s:
        return None
    out: list[Nucleus] = []
    pending = 0
    run = ""  # vowel symbols of the current nucleus
    long_mark = False

    def close() -> None:
        nonlocal run, long_mark
        if run:
            out[-1].short = len(run) == 1 and run in _SHORT_VOWELS and not long_mark
            out[-1].run = run
        run, long_mark = "", False

    i = 0
    while i < len(s):
        ch = s[i]
        nxt = s[i + 1] if i + 1 < len(s) else ""
        if ch in "ˈˌ":
            close()
            pending = 2 if ch == "ˈ" else 1
        elif ch == ".":
            close()
        elif ch in _IPA_VOWELS:
            if not run:
                out.append(Nucleus(stress=pending, short=False))
                pending = 0
            run += ch
        elif nxt in _SYLLABIC:
            close()
            out.append(Nucleus(stress=pending, short=False))
            pending = 0
            i += 1
        elif ch in _IGNORED:
            if ch in _LENGTH:
                long_mark = True
        else:
            close()  # a consonant ends the vowel run
        i += 1
    close()
    return out or None


_VOWELS = set("aeiouy")
_ONSETS = {
    "bl", "br", "ch", "cl", "cr", "dr", "dw", "fl", "fr", "gl", "gr", "gu", "kn",
    "ph", "pl", "pr", "qu", "sc", "sh", "sk", "sl", "sm", "sn", "sp", "st", "sw",
    "th", "tr", "tw", "wh", "wr", "chr", "phr", "sch", "scr", "shr", "spl", "spr",
    "squ", "str", "thr",
}
_DIGRAPHS = {"ch", "sh", "th", "ph", "wh", "gh", "qu"}
_STAY_LEFT = ("tch", "ck", "ng", "dg")
_HIATUS = ("ia", "io", "iu", "ie", "eo", "ua", "uo", "ue", "ea", "ui", "oe", "eu", "oa", "ae")


def _consonants_left(cluster: str, closed: bool | None) -> int:
    """How many letters of a consonant cluster between two vowels go left.

    `closed` says whether the syllable before it has a short stressed vowel
    (so the next consonant closes it), when the IPA tells us.
    """
    n = len(cluster)
    if n == 0:
        return 0  # hiatus: "cre-ate"
    if n == 1:
        if cluster in "xr":
            return 1  # "tax-i", "ser-en-dip-i-ty", "er-al"
        return 1 if closed else 0  # "phem-er" vs "ba-na-na"
    if cluster in _DIGRAPHS:
        return n if closed else 0  # "piph-a-ny" vs "fa-ther"
    for kt in _STAY_LEFT:  # "pick-et", "Eng-lish", "judg-ment"
        if cluster.startswith(kt):
            rest = cluster[len(kt):]
            if len(rest) <= 1 or rest in _ONSETS:
                return len(kt)
            return n - 1
    for k in range(1, n):  # keep the longest allowed onset on the right
        right = cluster[k:]
        if len(right) == 1 or right in _ONSETS:
            return k
    return n - 1


def _vowel_groups(w: str) -> list[tuple[int, int]]:
    """Spans of vowel letters that sound as one syllable nucleus."""
    spans: list[tuple[int, int]] = []
    i, n = 0, len(w)
    while i < n:
        ch = w[i]
        is_v = ch in _VOWELS
        if ch == "y" and (i == 0 or w[i - 1] in "aeiou"):
            is_v = False  # "yes", "boy"
        if ch == "u" and i > 0 and w[i - 1] == "q":
            is_v = False  # "qu" is a consonant sound
        if is_v:
            j = i + 1
            while j < n and w[j] in "aeiou" and w[j - 1] != "q":
                j += 1
            spans.append((i, j))
            i = j
        else:
            i += 1
    if len(spans) > 1:
        # Silent final e ("make"), but "ta-ble" keeps its "ble".
        s, e = spans[-1]
        if e == n and w[s:e] == "e" and n >= 3 and w[n - 2] not in _VOWELS \
                and not (w[n - 2] == "l" and w[n - 3] not in _VOWELS):
            spans.pop()
    if len(spans) > 1:
        # Final "-es"/"-ed" are usually silent ("makes", "jumped").
        s, e = spans[-1]
        tail = w[s:]
        if tail in ("es", "ed") and e == n - 1 and n >= 4:
            prev = w[s - 1]
            if (tail == "ed" and prev not in "td") or (tail == "es" and prev not in "sxzhgc"):
                spans.pop()
    return spans


def _split_hiatus(w: str, groups: list[tuple[int, int]], target: int) -> list[tuple[int, int]]:
    """Split vowel pairs that are two sounds ("re-sil-i-ent") until we reach target."""
    groups = list(groups)
    for pair in _HIATUS:
        i = 0
        while i < len(groups) and len(groups) < target:
            s, e = groups[i]
            k = w.find(pair, s, e)
            if k != -1:
                groups[i:i + 1] = [(s, k + 1), (k + 1, e)]
                i += 2
            else:
                i += 1
        if len(groups) >= target:
            break
    return groups


def rule_split(word: str, nuclei: list[Nucleus] | None = None) -> list[str]:
    """Split a single word into written syllables with simple rules."""
    lw = word.lower()
    groups = _vowel_groups(lw)
    target = len(nuclei) if nuclei else None
    if target and len(groups) < target:
        groups = _split_hiatus(lw, groups, target)
    if len(groups) <= 1:
        return [word]
    known = nuclei is not None and len(nuclei) == len(groups)
    cuts = []
    for i, ((_s1, e1), (s2, _e2)) in enumerate(zip(groups, groups[1:])):
        closed = (nuclei[i].stress > 0 and nuclei[i].short) if known else None
        cuts.append(e1 + _consonants_left(lw[e1:s2], closed))
    parts, prev = [], 0
    for c in cuts:
        if c > prev:
            parts.append(word[prev:c])
            prev = c
    parts.append(word[prev:])
    return [p for p in parts if p]


def pyphen_split(word: str) -> list[str]:
    return _PYPHEN.inserted(word, hyphen="·").split("·")


def _variants(word: str, nuclei: list[Nucleus]) -> list[list[Nucleus]]:
    """Other ways to count the same sounds against the spelling.

    * "dialogue" /ˈdaɪəlɒɡ/: the run "aɪə" is two syllables (di·a).
    * "prism" /ˈpɹɪzəm/, "-ism": the final /əm/ has no vowel letter of its own.
    """
    out = [nuclei]
    if any(len(n.run) >= 3 and n.run[-1] in "əɚ" for n in nuclei):
        split: list[Nucleus] = []
        for n in nuclei:
            if len(n.run) >= 3 and n.run[-1] in "əɚ":
                split.append(Nucleus(n.stress, False, n.run[:-1]))
                split.append(Nucleus(0, False, n.run[-1]))
            else:
                split.append(n)
        out.append(split)
    if word.lower().endswith("sm") and len(nuclei) >= 2 and nuclei[-1].stress == 0:
        out.append(nuclei[:-1])
    return out


def syllabify(word: str, ipa: str | None, wiki_parts: list[str] | None) -> tuple[list[str], int] | None:
    """Return (written syllables, index of the stressed one) or None if unsure."""
    if not word or " " in word or "-" in word or not ipa:
        return None
    base = ipa_nuclei(ipa)
    if not base:
        return None
    if len(base) == 1:
        return [word], 0
    for nuclei in _variants(word, base):
        count = len(nuclei)
        primary = [i for i, n in enumerate(nuclei) if n.stress == 2]
        if len(primary) != 1:
            return None
        stress = primary[0]
        candidates: list[list[str]] = []
        if wiki_parts and "".join(wiki_parts).lower() == word.lower():
            candidates.append(wiki_parts)
        candidates.append(pyphen_split(word))
        candidates.append(rule_split(word, nuclei))
        for parts in candidates:
            if len(parts) == count and all(any(c in "aeiouyAEIOUY" for c in p) for p in parts):
                return parts, stress
    return None


# ---------------------------------------------------------------------------
# CMU Pronouncing Dictionary (ARPAbet, US English) -> IPA

_ARPA_VOWELS = {
    "AA": "ɑ", "AE": "æ", "AH": "ʌ", "AO": "ɔ", "AW": "aʊ", "AY": "aɪ", "EH": "ɛ",
    "ER": "ɝ", "EY": "eɪ", "IH": "ɪ", "IY": "i", "OW": "oʊ", "OY": "ɔɪ", "UH": "ʊ", "UW": "u",
}
_ARPA_CONS = {
    "B": "b", "CH": "tʃ", "D": "d", "DH": "ð", "F": "f", "G": "ɡ", "HH": "h", "JH": "dʒ",
    "K": "k", "L": "l", "M": "m", "N": "n", "NG": "ŋ", "P": "p", "R": "ɹ", "S": "s",
    "SH": "ʃ", "T": "t", "TH": "θ", "V": "v", "W": "w", "Y": "j", "Z": "z", "ZH": "ʒ",
}
_IPA_ONSETS = {
    "pl", "pɹ", "bl", "bɹ", "tɹ", "dɹ", "kl", "kɹ", "kw", "ɡl", "ɡɹ", "ɡw", "fl", "fɹ",
    "θɹ", "ʃɹ", "sl", "sm", "sn", "sp", "st", "sk", "sw", "tw", "dw", "θw", "pj", "bj",
    "kj", "ɡj", "mj", "fj", "vj", "hj", "spl", "spɹ", "stɹ", "skɹ", "skw", "skj", "spj",
}


def arpabet_to_ipa(phones: list[str]) -> str:
    """Turn a CMU pronunciation into IPA with stress marks before each syllable."""
    segs: list[tuple[str, int | None]] = []  # (ipa, stress digit or None for consonants)
    for ph in phones:
        base, digit = ph.rstrip("012"), ph[len(ph.rstrip("012")):]
        if base in _ARPA_VOWELS:
            d = int(digit or 0)
            ipa = _ARPA_VOWELS[base]
            if base == "AH" and d == 0:
                ipa = "ə"
            elif base == "ER" and d == 0:
                ipa = "ɚ"
            segs.append((ipa, d))
        elif base in _ARPA_CONS:
            segs.append((_ARPA_CONS[base], None))
    vowel_idx = [i for i, (_, d) in enumerate(segs) if d is not None]
    marks: dict[int, str] = {}
    for k, vi in enumerate(vowel_idx):
        if k == 0:
            start = 0
        else:
            prev = vowel_idx[k - 1]
            cons = [s for s, _ in segs[prev + 1:vi]]
            # Maximal onset: the longest run of consonants that can start a syllable.
            j_best = len(cons)
            for j in range(len(cons)):
                onset = "".join(cons[j:])
                if (len(cons) - j == 1 and cons[j] != "ŋ") or onset in _IPA_ONSETS:
                    j_best = j
                    break
            start = prev + 1 + j_best
        d = segs[vi][1]
        mark = "ˈ" if d == 1 else "ˌ" if d == 2 else ("." if k > 0 else "")
        if mark:
            marks[start] = mark
    out = []
    for i, (s, _) in enumerate(segs):
        out.append(marks.get(i, "") + s)
    return "/" + "".join(out) + "/"
