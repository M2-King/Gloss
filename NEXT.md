# Where things stand (2026-12-12)

All work is on `main` and pushed. The build workflow runs on every push to `main`
(about 3 min for the IPA, 35 min for the screenshots), so push in batches; put
`[skip ci]` in docs-only commits. Don't tag `v0.1.0` until the user says so: they are
testing on their iPad (test pre-release `test-1` holds the IPA of run 48930239309).

## Done in this round

- **Synonyms:** WordNet-confirmed and WordNet-only synonyms/opposites use only the
  headword's first 2 WordNet synsets for the part of speech (`TOP_SYNSETS` in
  `tools/wordnet.py`). Synonyms on 20,034 headwords (was 20,740), opposites on 7,667
  (was 7,922). `run` keeps only "escape"; `abandon` now has none (OEWN puts
  desert/forsake in its 5th synset). `data-v1` re-uploaded (45.3 MB).
- **Phrase search:** `example_fts` (contentless FTS5 over example sentences) in the
  database; `Gloss/Data/PhraseSearch.swift`; Search shows Phrases, Found in examples, and
  Word by word (or "Hard words in this sentence"). `tools/show_entry.py --phrase` runs the
  same queries in Python. CI captures `*-phrase-light/dark` ("occasional showers").
- **Step 6 (accessibility):**
  - stress dots and meaning numbers scale with Dynamic Type; the stress hint gets its
    own line at accessibility sizes;
  - the iPhone search magnifier is a template in light mode (it vanished when the glass
    turned dark over the black Word of the Day card); the iPad tab bar's selection has a
    light capsule for the same reason;
  - at accessibility sizes: Saved's filter becomes a menu (the segmented control doesn't
    scale), and iPad Today, Search, Review and the word page's bottom cards use fewer
    columns;
  - CI captures every screen at the largest text size on both devices and runs Xcode's
    accessibility audit on the iPhone (`screenshots/accessibility-audit.txt`).
- **Step 7 spike:** `Gloss/Spike/ExplainSpikeView.swift` (flag `EXPLAIN_SPIKE` in
  `project.yml`, on in all builds for now). Long-press Version in Settings › About &
  licences. It checks `SystemLanguageModel.default.availability` and runs one
  `@Generable` call for "occasional showers" with local definitions as grounding.

## Next steps

1. Check the CI run of the latest push: the phrase captures, the largest-text captures,
   `accessibility-audit.txt` and the spike capture (what availability returns on the
   simulator). Fix what the audit finds that is real.
2. Wait for the user's device feedback (phrase search, spike result on their iPad).
3. Then: the real "Explain in context" UI (after the user decides), remove the spike
   flag, and tag `v0.1.0` only when the user says so.
4. While CI runs, do other work (or let a background watcher notify you) instead of
   polling in the foreground.
