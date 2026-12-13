# Gloss data pipeline

Builds `gloss.sqlite`, the read-only English–English dictionary bundled with the app,
and the small `data/gloss-sample.sqlite` used by previews, tests and CI screenshots.
Runs on Windows, macOS or Linux with Python 3.11+.

## Sources

| Source | Used for | Licence |
|---|---|---|
| [Simple English Wiktionary](https://simple.wiktionary.org), extracted by [Wiktextract](https://github.com/tatuylonen/wiktextract) on [kaikki.org](https://kaikki.org/simplewiktionary/) | Learner-friendly definitions and examples (preferred) | CC BY-SA 4.0 |
| [English Wiktionary](https://en.wiktionary.org), English entries, via [kaikki.org](https://kaikki.org/dictionary/English/) | Everything Simple English lacks: senses, IPA, syllable breaks, synonyms, antonyms, related words, collocations, word origins, inflected forms | CC BY-SA 4.0 |
| [wordfreq](https://github.com/rspeer/wordfreq) | Zipf frequency, headword selection, frequency bands | CC BY-SA 4.0 (data) |
| [Open English WordNet](https://github.com/globalwordnet/english-wordnet) 2025 | Confirms synonyms and opposites | CC BY 4.0 |
| [Tatoeba](https://tatoeba.org) English sentences (optional) | One short example for headwords that have none | CC BY 2.0 FR |
| [CMU Pronouncing Dictionary](https://github.com/cmusphinx/cmudict) (optional) | US IPA and stress for words Wiktionary has no pronunciation for | BSD-style |

The output database is CC BY-SA 4.0. The app shows the attribution in Settings › About.

## Build

```bash
python -m venv .venv
.venv/Scripts/python -m pip install -r tools/requirements.txt    # macOS/Linux: .venv/bin/python

mkdir raw
curl -L -o raw/simple-extract.jsonl.gz https://kaikki.org/dictionary/downloads/simple/simple-extract.jsonl.gz
curl -L -o raw/kaikki.org-dictionary-English.jsonl https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl   # ~3.4 GB
curl -L -o raw/cmudict.dict https://raw.githubusercontent.com/cmusphinx/cmudict/master/cmudict.dict
curl -L -o raw/english-wordnet-2025.xml.gz https://github.com/globalwordnet/english-wordnet/releases/download/2025-edition/english-wordnet-2025.xml.gz
curl -L -o raw/eng_sentences.tsv.bz2 https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2

.venv/Scripts/python tools/build_db.py --simple raw/simple-extract.jsonl.gz \
    --en raw/kaikki.org-dictionary-English.jsonl --cmudict raw/cmudict.dict \
    --wordnet raw/english-wordnet-2025.xml.gz --tatoeba raw/eng_sentences.tsv.bz2 \
    --out build/gloss.sqlite
.venv/Scripts/python tools/make_sample.py build/gloss.sqlite data/gloss-sample.sqlite
```

A full build takes about a minute and a half and prints its stats. Each published
database gets its own release, so older app builds keep working (`data-v1`, `data-v2`, …);
pass the same name as `--version` and point `.github/workflows/build.yml` at it. Publish the
file under the name `gloss.sqlite` (never commit the full database):

```bash
gh release create data-v2 gloss.sqlite --title "Dictionary data v2" --notes "CC BY-SA 4.0"
```

`tools/show_entry.py build/gloss.sqlite ephemeral run` prints entries the way the word
page lays them out; `--search ephem` runs the app's prefix query and times it, and
`--phrase "occasional showers"` runs the app's phrase search (phrases, examples, word by word).

## Headword selection

* Everything from Simple English Wiktionary except given names and surnames.
* en.wiktionary words with Zipf ≥ 2.0. wordfreq estimates phrases and hyphenated words
  from their parts, which overrates them, so those also lose half a point per extra word
  and need some Wiktionary translations (a sign people really use them); phrases also need
  Zipf ≥ 3.0. Idioms (a phrase with a sense tagged "idiomatic", e.g. "kick the bucket")
  skip both Zipf limits, because an estimate from the words says nothing about an idiom;
  they need only the translations (`--min-trans-phrase`, 4). Words that are
  only an inflected form of a more common word (ran → run) become search forms, not
  headwords.
* Obsolete, archaic, misspelt and non-standard senses are dropped; Simple English senses
  replace en.wiktionary senses for the same part of speech. Empty openers ("It means …")
  are removed from definitions; full-sentence Simple English definitions are kept.

## Synonyms and opposites

Only lists attached to a sense count (whole-entry and Thesaurus lists mix meanings), and
items tagged archaic, obsolete, dated or rare are dropped. If the headword is in Open
English WordNet, a synonym is kept only when WordNet puts both words in the same synset or
links the synsets with "similar to"; an opposite only when WordNet has an antonym link
between them (one "similar to" step allowed on each side). Words WordNet doesn't know keep
the plain Wiktionary list. At most 6 of each.

Only the headword's first 2 WordNet synsets for the part of speech count, for checks and
for WordNet's own suggestions. WordNet lists senses most frequent first, so rare senses stay
out (run no longer gets "ladder", from the stocking sense). When a word ends up with no
synonyms, the other lemmas of the best-matching of those 2 synsets are used (up to 4), and
opposites also come from WordNet's antonym links, including a satellite adjective's head
(the indirect antonym).

## Examples

Wiktionary usage examples first (short, modern quotations if there is no usage example).
Headwords with no example at all get one Tatoeba sentence: it contains the headword as a
whole word, has at most 12 words, and uses the most common other words.

## Schema (summary)

| Table | What's in it |
|---|---|
| `entry` | One row per headword, ids ordered by frequency: word, Zipf, band (0 Common ≥ 4.0, 1 Less common 2.5–4.0, 2 Rare < 2.5), part of speech, one-line meaning, UK/US IPA, written syllables (`e\|phem\|er\|al`) and the stressed index |
| `sense` | Numbered senses, grouped by part of speech (stored per sense): definition, up to two examples, domain tag (SCIENCE…), register (formal, informal…) |
| `relation` | kind 0 synonym, 1 antonym, 2 related, 3 collocation ("Often used with"); `target_id` links to an entry |
| `etymology` | Up to two steps of word origin as JSON `[[language, text], …]`, oldest first |
| `form` | Inflected form → lemma (ran → run), for search and tap-to-look-up |
| `term` + `term_fts` | FTS5 prefix index over headwords and forms; rowids follow frequency, so `LIMIT 21` returns the most common matches without sorting |
| `example_fts` | Contentless FTS5 index over the example sentences, for phrase search ("occasional showers"). rowid = `entry_id * 16 + sense ord * 2 + (0 for ex1, 1 for ex2)`; the text itself stays in `sense` |
| `wotd` | Word of the Day order: Less common words with an example, shuffled once; the app picks `day = days since meta.wotd_epoch mod count` |
| `difference` | Empty in v1. Filled by the optional `gen_differences.py` |
| `meta` | Version, build date, sources, licence, attribution text |

## Optional: "Similar, but different" notes

`gen_differences.py` asks Claude (Message Batches API) for one-line differences between
each of the top 10,000 headwords and their synonyms and stores them in `difference`.
It is not run as part of the build; `python tools/gen_differences.py plan --db build/gloss.sqlite`
shows what it would send.
