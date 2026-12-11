# Where things stand (paused 2026-12-12)

All code is on `main` (latest `86e3f56`) and pushed. This file and
`scripts/contact_sheets.py` are only on branch `wip/step4`. Nothing is running on CI:
run 48822170455 was cancelled on purpose.

## Done

**Data (the user's decision 1).** The synonym rule is relaxed and `gloss.sqlite` was
re-uploaded to release `data-v1` (41.7 MB, 2026-12-11 14:57 UTC). The sample database
was regenerated and committed.
- Whole-entry Wiktionary synonym and antonym lists are kept when Open English WordNet
  confirms the pair in the same part of speech (`tools/build_db.py`, priorities 3 and 4).
- A word that still has no synonyms gets up to 4 lemmas from the WordNet synset that best
  matches sense 1 (`WordNet.synset_lemmas`, IDF-weighted overlap between the two
  definitions).
- WordNet opposites are added: direct antonyms, plus indirect ones through the
  satellite's "similar to" head (`WordNet.antonyms`).
- The archaic, obsolete, dated and rare filters stay, and so does the limit of 6.
- Coverage: synonyms on **20,740** headwords (was 9,967). Of these, 1,638 use whole-entry
  lists and 9,746 have only WordNet's synset. Opposites on **7,922** (was 1,939). Of these,
  1,250 use whole-entry lists and 4,868 have only WordNet antonyms.
- The 5 sample entries (`tools/show_entry.py build/gloss.sqlite ephemeral meticulous abandon run serendipity`):

  | Word | Similar | Opposite |
  |---|---|---|
  | ephemeral | temporary, transitory, short-lived, passing, transient | permanent, eternal, everlasting, lasting |
  | meticulous | precise, fastidious | imprecise |
  | abandon | desert, yield, vacate, forsake | none |
  | run | function, work, escape, ladder | none |
  | serendipity | none (its WordNet synset has no other lemmas) | none |

  - meticulous: OEWN 2025 links it to *precise* and *fastidious*, not *careful*, so
    "careless" can't be reached.
  - run: "ladder" is noise allowed by the "any synset with the same POS" rule (the
    stocking sense).

  Tell the user about both.

**Step 4: Saved and Review.** Verified in CI run 48813894773 (iPhone light, dark and
largest text all look right).
- Saved (`Gloss/Screens/SavedView.swift`):
  - a count line and a native segmented All/Learning/Known `Picker` (iOS 26 gives it the
    glass drag lens);
  - the "N words to review" card;
  - "This week" and "Earlier" lists with familiarity rings.
- Review (`Gloss/Screens/ReviewView.swift`):
  - full screen, with Close, "1 of 3" and a progress bar;
  - the card: Show meaning, then "Still learning" or "I know it" (Leitner boxes);
  - a done screen. "Review again" is practice and doesn't move boxes.

**User decisions 2–4.**
- The section title is "Similar words", or "Similar, but different" only when there are
  notes (`Entry.similarTitle`).
- The search tab's magnifier is accent-coloured (black in light mode, violet in dark),
  verified on iPhone.
- The ready marker: the app writes `tmp/gloss-ready`, and the script waits for it. That
  worked for 36 of 36 captures. The output folder is wiped at the start of each run.

**iPhone lens (decision 5.1).** The UI test `GlossUITests/TabBarDragTests` passed in light
and dark mode. The system lens is visible in the mid-drag captures
(`iphone-dragdemo-*.png`), and dragging to Saved switches tabs.

**Step 5 (code written; part of it is verified, see below).**
- iPad word page (`Gloss/Screens/PadWordPage.swift`):
  - the wide word card: split in landscape, stacked when the window is narrower than
    1000 pt;
  - 3 equal bottom cards, wrapping to 2 or 1 columns.
- iPad Today, Search (with its own search field), Saved and Review use 2–3 columns.
- Shortcuts: ⌘F (`ShortcutButton` in `RootView`), Return opens the top hit, ⌘S on both
  Save buttons. Not tested: CI has no hardware keyboard test.

## Half-done (needs checking in the next CI run)

1. **iPad custom tab bar** (`Gloss/Components/PadTabBar.swift`). The first version
   (run 48813894773) had two problems:
   - The icons were blurred, because the glass draws over non-glass siblings in a
     `GlassEffectContainer`.
   - The app died during the live drag test on iPad. The test failed with "application is
     not running", and the mid-drag capture shows the home screen.

   Commit `86e3f56` rewrote it:
   - the tabs are now the bar glass's content;
   - the lens is always present (no insert or remove) and carries a magnified accent copy
     of the tabs;
   - the tabs under the lens are cut out with a mask.

   **Unverified.** If it still dies, the script now copies `Gloss*.ips` crash reports into
   the artifact's `logs/`.
2. **iPad landscape screenshots.** The `GlossUITests/DeviceOrientation` test turns the
   simulator, and the script keeps capturing.
   - Unverified that the orientation persists after the test ends.
   - Unverified that `sips -r 270` in `snap()` (`scripts/ci/screenshots.sh`) is the right
     direction.
   - The portrait word page is captured as `ipad-word-portrait-*`.
3. **IPA for the user.** No green IPA exists for `86e3f56`: the IPA job was cancelled twice
   because GitHub had no macOS runner. The last green IPA is from run 48813894773 (`eee956c`,
   the first iPad tab bar).
4. The step 5 report to the user hasn't been sent.

## Next steps, in order

1. **CI timeouts first.** In `.github/workflows/build.yml`, set `timeout-minutes` on every
   job: `ipa` 30 (now 40), `screenshots` 45 (now 75).
   - The screenshot job needs about 8 minutes to build and about 30 to capture, so trim it
     to fit 45. Run the drag test in one appearance per device, or capture the iPad large
     text only for word and saved.
2. **Push in batches**, not one fix per push. Each run costs about 40 macOS minutes.
3. **Don't sit idle waiting on CI.**
   - Start the run with `gh workflow run build.yml --ref main` (after merging this branch,
     or cherry-pick the timeout change onto `main`).
   - Keep working, then check it with
     `gh run view <id> --json status,jobs`.
   - If a job says "not acquired by Runner", rerun it with `gh run rerun <id> --failed`.
4. When the run is green, download the screenshots and make contact sheets:
   `gh run download <id> -n screenshots -D build/shots`, then
   `.venv/Scripts/python.exe -I scripts/contact_sheets.py build/shots build/shots/sheets`.
   Check:
   - The iPad tab bar icons are crisp, and `ipad-dragdemo-*` shows the lens halfway between
     Today and Saved.
   - `summary.txt` says the iPad drag test passed. If not, read the crash `.ips` in `logs/`.
   - The iPad captures are landscape and upright.
   - The iPad Saved screen at the largest text size is one column.
5. Report step 5 to the user, then stop and wait:
   - the coverage numbers and the 5 entries above;
   - iPhone and iPad screenshots, light and dark, including `-dragDemo`;
   - the link to the run with `Gloss-unsigned.ipa`;
   - the deviations:
     - the iPhone "drag demo" is a live drag capture, because the system lens can't be
       frozen from code;
     - the search circle is system glass;
     - meticulous has no "careless".
6. After the user's OK: step 6 (dark mode, largest Dynamic Type and VoiceOver on every
   control), then step 7 (tag `v0.1.0`).
