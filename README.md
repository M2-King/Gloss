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

## Data licence

The dictionary data comes from Wiktionary (CC BY-SA 4.0) via kaikki.org/Wiktextract, Open
English WordNet (CC BY 4.0), Tatoeba (CC BY 2.0 FR), the CMU Pronouncing Dictionary (BSD) and
wordfreq (CC BY-SA 4.0). The database is shared under CC BY-SA 4.0.
