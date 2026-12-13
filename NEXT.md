# Where things stand (2026-12-12)

All work is on `main` and pushed. The build workflow runs on every push to `main`
(about 3 min for the IPA, 35–40 min for the screenshots), so push in batches; put
`[skip ci]` in docs-only commits. Don't tag `v0.1.0` until the user says so: they are
testing on their iPad (pre-releases `test-1`, `test-3` hold test IPAs).

## Done in this round: whole-phrase meanings (Apple Intelligence)

The spike worked on the user's iPad (available, en supported), so the real feature
replaced it (`Gloss/Explain`, design files in `design/phrase/`):

- **Search, 2–6 words** (not ending in . ? !): a meaning card on top.
  - Dictionary first: a phrase that is an entry (`PhraseResults.exact`, e.g. "break the
    ice") shows its definition, label DICTIONARY, no chip, no footnote, no model call.
    "kick the bucket" is NOT in gloss.sqlite, so it goes to the model.
  - Otherwise: cached answer at once, or a shimmer, then the model's one sentence after a
    0.65 s typing pause. The rest of the results never wait.
  - No Apple Intelligence (or any error): the grey line "Whole-phrase meanings need Apple
    Intelligence." and no "Add the sentence".
  - Save: a dictionary phrase becomes a SavedWord (reviewed like any word); a written
    meaning becomes a SavedPhrase.
  - The "Phrases" list still shows matching phrase headwords, including the exact one.
- **In a sentence** (`InSentenceView`): pushed on iPhone, `.presentationSizing(.form)` sheet
  on iPad (Close instead of Back). Not-in-sentence warning uses regular forms plus the
  dictionary's forms (ran/run). Save to Word Book stores the phrase, sentence and both
  meanings; Saved shows a "Phrases" group (All only) with the sentence under each phrase.
- **Model code** (`ExplainService`): availability at launch and on foreground; prewarm on
  the first space; `@Generable` PhraseMeaning / SentenceMeaning; instructions in the
  session; `GenerationOptions(sampling: .greedy)`; checks in `ExplainRules` (over 30 words,
  number/weekday/month not in the input, the phrase itself) with one retry in the same
  session naming the problems; cache `CachedExplanation` keyed by (normalized phrase,
  normalized sentence, OS build + prompt version). Grounding: each content word's first
  sense (Simple English first), at most 6.
- **Test tools:** Settings › About › "Copy last answers" (flag `GLOSS_TEST_TOOLS`, on in
  all builds for now; remove before v0.1.0).
- **CI:** `-fmMock`, `-fmUnavailable`, `-screen context`; captures `*-phrase-ai-*`,
  `*-context-*`, `*-phrase-off-*`, `*-phrase-dict-*` ("break the ice"); unit tests
  (`GlossTests`, Swift Testing) run on the iPhone, results in `screenshots/unit-tests.txt`.

## Verified in run 48958784235 (commit 2b33f61)

- IPA and screenshots green (screenshots 33 min). 52 captures, all after the ready marker;
  drag tests pass; all 16 unit tests pass; the audit no longer lists "Progress".
- Card (mock), "In a sentence" (iPhone page, iPad form sheet), fallback line and the
  dictionary card ("break the ice") look right on both devices in light and dark; Saved
  shows the "Phrases" group with the sentence.
- The IPA of this run is pre-release `test-3`.

## Round 2 (user's answers to test-3 review), pushed after run 48958784235

- Grounding: per word, only the sense whose example contains the phrase (any form), else
  the first 3 senses as short glosses (first sentence, ≤140 chars). Prompt line is now
  "Word meanings from the dictionary (pick the one that fits):". `promptVersion` p2, so
  answers cached under the old prompt are not reused. Unit test: occasional showers →
  shower's rain sense.
- Dictionary card: "Full entry ›" opens the word page; that phrase is left out of the
  Phrases list (other phrases stay).
- Phrase vs sentence: 7+ words or a final . ? ! = sentence mode (no card, "Hard words in
  this sentence"); anything else of 2+ words = phrase mode (card, "Word by word").
  `PhraseQuery.looksLikeSentence` and tools/show_entry.py both use 7 now.
- Idioms: `MIN_PHRASE_ZIPF` (3.0, and the 2.0 floor in load_en) dropped them; wordfreq's
  estimate from the words means nothing for idioms. Phrases with a sense tagged
  "idiomatic" now skip both Zipf limits and need only ≥4 translations. Local build
  `build/gloss-idioms.sqlite`: 61,662 entries (+1,155), 46.2 MB. `build/gloss.sqlite` is
  still data-v1. NOT uploaded: wait for the user's OK, then copy it over
  build/gloss.sqlite, `gh release upload data-v1 build/gloss.sqlite --clobber`, and
  regenerate the sample.

## Round 3: data-v2 and test-4

- `data-v2` release = `build/gloss-v2.sqlite` (built with `--version data-v2`; same tables as
  the checked idiom build). sha256 25b27cc3…9d26, 46.2 MB, 61,662 headwords. `data-v1`
  unchanged for older builds. CI (`build.yml`, both jobs) now downloads data-v2.
- No synonym sense-alignment build exists yet (no branch, file or session), so data-v2 is
  idioms only; synonyms are for a later data-v3.
- Spot-checked kick the bucket, spill the beans, when pigs fly, turn a blind eye, at the
  end of the day: readable definitions, intact examples (show_entry.py), and phrase search
  gives each the DICTIONARY card (show_entry.py --phrase prints "meaning card").
- Fixed: the exact-entry check used one guessed base form per word, so "kicked the
  bucket" did not get the DICTIONARY card. Now any base form of each word counts (Swift
  and the Python mirror).
- `-word "<headword>"` launch option for `-screen word`; CI captures each idiom's word page
  and phrase search on iPhone (`iphone-idioms.png` contact sheet). The sample DB now comes
  from the data-v2 build and includes the five idioms.

## Next steps

1. The user runs their iPad test list on test-4 (skipping test-3) and sends the answers
   ("Copy last answers").
2. Synonym sense alignment → data-v3 (later; report coverage before/after and abandon).
3. Tag `v0.1.0` only when the user says so; remove `GLOSS_TEST_TOOLS` first.
