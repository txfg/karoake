# Karaoke for Vorssaint

Sing along to whatever your Mac is playing. The lyrics float under the
Dynamic Island, and when the song ends you get a score and a few plain
remarks about how it went.

This is an add-on for [Vorssaint](https://github.com/vorssaint/vorssaint-utils),
kept as new files plus one patch against a pinned upstream commit. It follows
the song through Vorssaint's own now-playing reader, so it works with Apple
Music, Spotify, YouTube in a browser and anything else the island already shows.

> **Status:** the listening and scoring engine is built and tested on Linux and
> macOS. The app side (microphone, island page, floating lyrics) has not been
> compiled or run on a Mac yet. See [What is verified](#what-is-verified).

## Try it

On a Mac with Xcode's command line tools:

```bash
Tools/apply.sh
```

```bash
cd work/vorssaint-utils && ./build.sh --dev --install
```

That builds Vorssaint's separate Developer variant with karaoke in it. Then:

1. Settings → Features → install **Karaoke** (it is opt-in, like every new feature).
2. For floating lyrics, turn on **Lyrics** and its online lookup in the island's
   music settings, or import an `.lrc` file. Without timed lyrics a take is
   still scored.
3. Play a song, open the island's music page, press the microphone, **Start Singing**.

Headphones give the fairest score: with speakers the microphone also hears the song.

## How it scores

Nothing is separated or altered. The song plays untouched, and both sides are
only listened to:

| | Heard from | Turned into |
|---|---|---|
| Your voice | the microphone | one pitch every 32 ms (McLeod pitch method at 16 kHz) |
| The song | its player's output, read as the island's music bars read it | which notes are sounding, 15 times a second |

A sung note counts when the song is sounding that note at that moment. Two
controls keep that honest: the same note is tried against the *wrong* notes
(chance) and against the *wrong moments* of the song, so humming one safe note
through a whole song scores next to nothing.

| Part | Weight | Measures |
|---|---|---|
| Pitch | 60% | how far sung notes sat from the song's |
| Timing | 15% | how late or early each line was entered |
| Lines | 15% | how many of the lines reached were sung |
| Steadiness | 10% | how much held notes wavered |

Speaker bleed is told from singing by level and by what the microphone hears
while nobody sings. Up to 300 ms of constant delay is forgiven, which is what
wireless headphones add. When the song's audio cannot be read (macOS before
14.4, or system audio recording refused) notes are held against the scale
instead, and the result says so.

Cost on an M-series Mac is well under 1% of one core while singing, and nothing
runs between takes.

## Feedback

`NotchKaraokeFeedback.bullets(for:strings:limit:)` turns a report into at most
four lines. No model writes them: each line is a label and a number from the take.

```
Pitch: 40 cents flat, aim higher
Timing: entries 700 ms late
Lines sung: 5 of 10
Weakest: 0:36 “Hold me closer” (31%)
```

The report itself (`NotchKaraokeReport`) is `Codable`, for anything that wants
the numbers.

## Privacy

A take is a list of pitches. No audio is stored, written or sent, and the
microphone is open only from Start to the end of the song. If the Mac would
pick a Bluetooth headset's microphone, a built-in or wired one is used instead,
because a headset drops to call quality while its microphone is on.

## Layout

| Path | What |
|---|---|
| `overlay/` | New files, laid out as in Vorssaint: engine, service, island page, floating stage, strings in 15 languages, tests |
| `patches/vorssaint.patch` | Edits to existing Vorssaint files: catalog entry, settings switch, music page button, audio reader seam, permission texts |
| `UPSTREAM` | The Vorssaint commit the patch is made against |
| `Tools/apply.sh` | Clones that commit and applies both |
| `Package.swift`, `Engine/` | Builds and tests the engine on its own, on Linux too |

## What is verified

| | |
|---|---|
| Engine and take logic, 27 tests on synthetic singers (`swift test`) | passing on Linux, Swift 6.0.3 |
| Patch applies cleanly to the pinned commit | checked |
| Vorssaint's test generator and mutation targets still resolve | checked statically |
| Every changed or new Swift file parses | checked |
| The app compiles and its own test suite passes | **not yet**: needs a Mac, which the CI workflow here provides |
| Scores against real singers and real songs | **not yet**: calibrated on synthetic audio only |

## Development

```bash
swift test -c release -Xswiftc -enable-testing
```

After changing Vorssaint's own files in `work/vorssaint-utils`, refresh the patch:

```bash
git -C work/vorssaint-utils diff > patches/vorssaint.patch
```

## License

GPL-3.0-or-later, as Vorssaint. Vorssaint's name and icon are its maintainer's
(see its `TRADEMARKS.md`): build the Developer variant for yourself, and rename
anything you redistribute.
