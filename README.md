# Gloss

An English–English dictionary for iPhone and iPad, written for people learning English.
Native SwiftUI, iOS/iPadOS 26+, fully offline: no account, no analytics, no network calls.

- `tools/` — the Python pipeline that builds the dictionary database (see `tools/README.md`).
- `data/gloss-sample.sqlite` — a tiny sample of the dictionary for previews, tests and CI screenshots.
- The full `gloss.sqlite` is published as the `data-v1` GitHub Release, not stored in git.

## Building

There is no Mac in the loop: GitHub Actions builds everything (`.github/workflows/build.yml`).
Each push to `main` produces an unsigned `Gloss-unsigned.ipa` artifact plus simulator
screenshots; a `v*` tag also attaches the `.ipa` to a GitHub Release. Sign it with your own
tool before installing.

### Screenshots

`scripts/ci/screenshots.sh` launches the Debug build on an iPhone 17 Pro and a 13-inch iPad Pro
simulator with DEBUG-only launch arguments (Release builds ignore them):

- `-screen today|search|word|saved|review` opens that screen with built-in sample data;
- `-query "occasional showers"` sets the search text (default "ephem");
- `-appearance light|dark` and `-largeText` (the largest accessibility text size);
- `-dragDemo` freezes the iPad tab bar's glass lens halfway between Today and Saved.

Before each capture the script waits for the app to write `tmp/gloss-ready` in its data
container, and it empties the output folder first. The iPad is turned to landscape (the
design's orientation) by the `GlossUITests/DeviceOrientation` helper; the word page is also
captured in portrait. The UI test
`GlossUITests/TabBarDragTests` also runs on both devices: it drags across the tab bar, the
script captures the lens mid-drag, and the test checks that letting go on Saved switches tabs.
On the iPhone, `GlossUITests/AccessibilityAuditTests` runs Xcode's accessibility audit on every
screen at the default and the largest text size and saves the findings as
`accessibility-audit.txt` with the screenshots.

### Explain-in-context spike

`Gloss/Spike` is a hidden test of Apple's on-device model (FoundationModels): long-press
**Version** in Settings › About & licences. It is compiled only with the `EXPLAIN_SPIKE` flag
in `project.yml` (on for now, so it is in the test IPA) and will be removed or replaced once
the real UI is decided. DEBUG builds can open it with `-screen explain`.

## Data licence

The dictionary data comes from Wiktionary (CC BY-SA 4.0) via kaikki.org/Wiktextract, Open
English WordNet (CC BY 4.0), Tatoeba (CC BY 2.0 FR), the CMU Pronouncing Dictionary (BSD) and
wordfreq (CC BY-SA 4.0). The database is shared under CC BY-SA 4.0.
