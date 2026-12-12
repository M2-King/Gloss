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

## Known points to raise with the user

- Grounding sends `shower`'s first sense ("a place with water spraying down"), not the rain
  sense, because the spec says "first Simple English sense". The rain sense is sense 2, and
  it is the one whose example contains "occasional showers"; picking the sense whose
  example contains the phrase would fix this (ask first).
- 5–6 word phrases get the card and, per the earlier rule (5+ words = sentence), "Hard
  words in this sentence" below it.

## Next steps

1. Wait for the user's iPad answers (their test list, via "Copy last answers") and decide
   on wording, sampling (greedy now; temperature 0.2 is the fallback) and the grounding sense.
2. Tag `v0.1.0` only when the user says so; remove `GLOSS_TEST_TOOLS` first.
