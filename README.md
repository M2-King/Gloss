# Gloss

An English–English dictionary for iPhone and iPad, written for people learning English.
Native SwiftUI, iOS/iPadOS 26+, fully offline: no account, no analytics, no network calls.

- `tools/` — the Python pipeline that builds the dictionary database (see `tools/README.md`).
- `data/gloss-sample.sqlite` — a tiny sample of the dictionary for previews, tests and CI screenshots.
- The full `gloss.sqlite` is published as a GitHub Release, not stored in git. CI uses `data-v2`
  (adds about 1,150 idioms); `data-v1` stays for older builds.

## Building

There is no Mac in the loop: GitHub Actions builds everything (`.github/workflows/build.yml`).
Each push to `main` produces an unsigned `Gloss-unsigned.ipa` artifact plus simulator
screenshots; a `v*` tag also attaches the `.ipa` to a GitHub Release. Sign it with your own
tool before installing.

### Screenshots

`scripts/ci/screenshots.sh` launches the Debug build on an iPhone 17 Pro and a 13-inch iPad Pro
simulator with DEBUG-only launch arguments (Release builds ignore them):

- `-screen today|search|word|saved|review|context` opens that screen with built-in sample data
  (`context` is "In a sentence" for "occasional showers");
- `-query "occasional showers"` sets the search text (default "ephem");
- `-appearance light|dark` and `-largeText` (the largest accessibility text size);
- `-dragDemo` freezes the iPad tab bar's glass lens halfway between Today and Saved;
- `-fmMock` gives fixed Apple Intelligence answers and `-fmUnavailable` acts as if Apple
  Intelligence were off (the simulator has no model).

Before each capture the script waits for the app to write `tmp/gloss-ready` in its data
container, and it empties the output folder first. The iPad is turned to landscape (the
design's orientation) by the `GlossUITests/DeviceOrientation` helper; the word page is also
captured in portrait. The UI test
`GlossUITests/TabBarDragTests` also runs on both devices: it drags across the tab bar, the
script captures the lens mid-drag, and the test checks that letting go on Saved switches tabs.
On the iPhone, `GlossUITests/AccessibilityAuditTests` runs Xcode's accessibility audit on every
screen at the default and the largest text size and saves the findings as
`accessibility-audit.txt` with the screenshots. The unit tests (`GlossTests`, Swift Testing)
also run on the iPhone and their results are saved as `unit-tests.txt`; the job fails if any fails.

### Whole-phrase meanings (Apple Intelligence)

Searching 2–6 words (phrase mode) shows a meaning card on top (`Gloss/Explain`); 7+ words or
a final . ? ! is sentence mode (no card, "Hard words in this sentence"). A phrase that is a
dictionary entry shows its definition and a "Full entry ›" link, and never calls the model.
Otherwise Apple's on-device model (FoundationModels) writes one simple sentence, grounded in
each word's dictionary senses: the sense whose example contains the phrase, else the first three. "In a sentence" explains the phrase in the user's own sentence. Nothing leaves the
device. Answers are checked (`ExplainRules`: length, numbers/days/months not in the input, the
phrase itself) and retried once, then cached in SwiftData by phrase, sentence and model version.
Without Apple Intelligence a grey line replaces the card and everything else works as before.
Design files: `design/phrase/`.

Test builds have a "Copy last answers" button in Settings › About (flag `GLOSS_TEST_TOOLS` in
`project.yml`), to be removed before v0.1.0.

## Data licence

The dictionary data comes from Wiktionary (CC BY-SA 4.0) via kaikki.org/Wiktextract, Open
English WordNet (CC BY 4.0), Tatoeba (CC BY 2.0 FR), the CMU Pronouncing Dictionary (BSD) and
wordfreq (CC BY-SA 4.0). The database is shared under CC BY-SA 4.0.
