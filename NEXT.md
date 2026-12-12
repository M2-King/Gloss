# Where things stand (2026-12-12)

All work is on `main` and pushed. The build workflow runs on every push to `main`
(about 3 min for the IPA, 30 min for the screenshots), so push in batches.

## Done

- **Data:** the relaxed synonym rule is live in release `data-v1` (41.7 MB).
  - Synonyms on 20,740 headwords (was 9,967); opposites on 7,922 (was 1,939).
  - Sample entries: `tools/show_entry.py build/gloss.sqlite ephemeral meticulous abandon run serendipity`.
  - meticulous has no "careless" (OEWN 2025 links it to *precise* and *fastidious*).
  - run → "ladder" is noise the "any synset with the same POS" rule allows.
- **Step 4 (Saved, Review):** done and checked in screenshots.
- **Step 5 (iPad layouts, tab bar, shortcuts):** done.
  - The landscape iPad word card is split as in `design/iPad.html`, with 3 equal cards
    below; portrait stacks (run 48926887605).
  - The tab bar drag test passes on iPhone (system bar) and iPad (Gloss's bar).
  - The shortcuts (⌘F, Return, ⌘S) are in the code but not tested on a keyboard.
- **CI:** job timeouts are 30 and 45 minutes, with time limits on UI test runs.
  - The ready marker gates every capture.
  - The iPad is captured in landscape, with the portrait word page as well.
  - Result bundles of failed UI test runs are uploaded as `ui-test-results`.

## Verified in run 48930239309 (commit e5e62b0)

- The iPad lens shows the magnified tab halves (accent) with a rim; frozen
  (`-dragDemo`) and live drag both work. All 34 captures waited for the ready marker.
- `Gloss-unsigned.ipa` (21.8 MB) is an artifact of that run.

## Next steps

1. (Done for run 48930239309.) After later runs:
   - download the screenshots with
     `gh run download <id> -n screenshots -D build/shots`;
   - make contact sheets with
     `.venv/Scripts/python.exe -I scripts/contact_sheets.py build/shots build/shots/sheets`;
   - check that the lens shows the magnified Today and Saved halves.
2. Report step 5 to the user, then wait for their OK:
   - coverage, the 5 entries, the screenshots, and the run link with `Gloss-unsigned.ipa`;
   - the deviations:
     - the iPhone "drag demo" is a live drag capture, because the system lens can't be
       frozen;
     - the search circle is system glass on iPhone;
     - meticulous has no "careless".
3. After the OK:
   - step 6: dark mode, largest Dynamic Type and VoiceOver on every control.
     Small things already seen:
     - the iPad word card's stress dots crowd at the largest size;
     - the iPhone search magnifier looks faint at the largest size.
   - step 7: tag `v0.1.0`.
4. While CI runs, do other work (or let a background watcher notify you) instead of
   polling in the foreground.
