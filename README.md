# Karaoke for Vorssaint

Sing along to whatever your Mac is playing. The lyrics float under the
Dynamic Island, and when the song ends you get a score and a few plain
remarks about how it went.

This is an add-on for [Vorssaint](https://github.com/vorssaint/vorssaint-utils),
kept as new files plus one patch against a pinned upstream commit. It follows
the song through Vorssaint's own now-playing reader, so it works with Apple
Music, Spotify, YouTube in a browser and anything else the island already shows.

> **Status:** the listening and scoring engine is built and tested on Linux.
> The app side (microphone, island page, floating lyrics) has been reviewed,
> and has compiled, installed and scored a first take on one Mac. Vorssaint's
> own test suite has not been run with it yet. See
> [What is verified](#what-is-verified).

## Try it

On a Mac with Xcode's command line tools:

```bash
Tools/apply.sh
```

```bash
cd work/vorssaint-utils && ./build.sh --dev --install
```

That builds Vorssaint's separate Developer variant with karaoke in it. Then:

1. Settings → Features → install **Dynamic Island** if it is not there yet (a
   fresh Developer build starts with only a few essentials, and the island's
   own switch stays greyed out until it is installed), then install **Karaoke**. Installing it turns on its switch
   (*Sing along for a score*, in the island's music settings). Nothing listens
   until you press Start.
2. For floating lyrics, turn on **Lyrics** and its online lookup in the same
   settings, or import an `.lrc` file. Without timed lyrics a take is still
   scored on pitch.
3. Play a song, open the island's music page, press the microphone, **Start singing**.

While you sing, the page draws the last six seconds: the notes the song is
sounding as bars, and your voice as a line over them, white and thick where it
is on one of those notes, orange and thin where it is off. Everything is drawn
in one octave, so your line sits beside the bar of the same note whichever
octave you sing in. The small gauge beside Finish shows how far the note you
are holding is from the nearest one, flat to the left and sharp to the right.

It is a picture of what was just sung, not of what comes next: the song is
only known as it plays. White means "on a note the song is sounding", which is
kinder than the score: the score also checks that it was the right moment and
not luck. With Reduce Motion on, the picture is left out and the gauge stays.

macOS asks for the microphone on the first take, and for system audio recording
so the song's notes can be read. A take ends with the song, when you press
Finish, or after the song has sat paused for a minute. It also ends early when
the Mac locks or sleeps, the microphone goes away or is muted, or after about
twenty minutes of singing.

**Use headphones.** With speakers the microphone hears the song too. Quiet
speakers are told apart from your voice; loud ones drown it, and the take then
says so instead of giving a score.

The floating lyrics hang under the closed island. They step aside while the
island is open, hidden, showing a notice or tucked away for a fullscreen app.

### Music videos

Vorssaint finds timed lyrics by title, artist and length. A video is named
"Artist - Title (Official Video)" and often runs longer than the album track,
so the lookup finds nothing for it. With karaoke on, such a video is looked up
again under the song's plain title and artist (one or two more requests to the
same catalog), and another recording's timed words are borrowed when it is no
more than two minutes shorter than the video.

Borrowed words do not know where the video's intro ends. Open **Lyrics** on the
music page and click a line the moment it starts: the words are lined up from
there, and the ± buttons fine-tune. Until that is done no line is lit, karaoke
shows a hint instead of verses, and a take is scored on pitch and steadiness
only. Once lined up, clicking a line does nothing more; resetting the timing
asks for the line-up again. It lasts while that song is the one playing.

What this cannot do:

- Tell the album cut from another studio recording of the same name. The one
  nearest the video's length is taken. Live, remix and cover versions are left out.
- Follow a video that stops the song for a scene in the middle. One line-up
  serves the whole take, so lining up again after the scene re-times the lines
  before it too.
- Use YouTube's automatic captions: they are not offered to other apps, and
  they mishear sung words.

## How it scores

Nothing is separated or altered, and no vocals are removed: the song plays
untouched, and both sides are only listened to.

| | Heard from | Turned into |
|---|---|---|
| Your voice | the microphone | one pitch every 32 ms (McLeod pitch method at 16 kHz) |
| The song | its player's output, read as the island's music bars read it | which notes are sounding, 15 times a second |

When the song ends, the whole take is judged at once:

1. **What was singing.** Frames well above the room's own noise count as voice.
   If the song also reaches the microphone, its delay and loudness there are
   measured, and anything not clearly above it is set aside.
2. **Pitch.** A sung note counts when the song is sounding that note at that
   moment, any octave. Two controls keep that honest: the same notes are tried
   against the *wrong* notes (chance) and against the *wrong moments* of the
   song, so one safe note hummed through a whole song scores next to nothing.
   One constant delay per take, up to 350 ms, is found and forgiven, which
   covers wireless headphones.
3. **Timing** is how late or early each lyric line was entered, and
   **steadiness** how much held notes wavered. Together they can take up to
   30% off the pitch score. A vibrato still counts as on its note for pitch.
4. **Lines** is how many of the song's lyric lines were sung. Skipping lines
   takes off up to 75%, so half a song cannot score like a whole one.

When the song's audio cannot be read (macOS before 14.4, or system audio
recording refused), notes are held against the musical scale instead, and the
result says so: that can tell flat from sharp, not a wrong note from a right one.

### What it cannot tell

- **Harmony from melody.** The song is heard whole, so singing a chord's other
  notes scores about as well as singing the tune.
- **Songs with no lead vocal.** A backing track holds no tune to compare with,
  and a correct singer scores low on it.
- **Busy mixes.** Loud drums and dense arrangements blur the notes read from
  the song and pull every score down a little.
- **A score after the player has quit.** The full result lives on the music
  page, which Vorssaint shows only while something is playing. If the player
  quits as the song ends, only the short score under the island is seen.
- **The melody among the bars.** The picture shows every note sounding in the
  song, chords and bass included, folded into one octave. It cannot mark which
  of them is the tune.
- **Speakers.** With the song playing out loud the microphone hears it too.
  What the song drowns is left out, and the report says to use headphones.
- **Calibration.** The numbers come from synthetic singers and songs. They have
  not been tuned against recordings of real people yet.

### Cost

Measured in a Linux x86 container with the engine's own plain-Swift transforms:
listening takes about 0.55% of one core while you sing, a take grows by about
215 KB a minute, and scoring a ten-minute take takes about 80 ms, once. Nothing
runs between takes, and a take keeps the Mac and its display awake.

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
microphone is open only from Start to the end of the take. If the Mac would
pick a Bluetooth headset's microphone, its own or a USB one is used instead
where there is one, because a headset drops to call quality while its
microphone is on. Lyrics are looked up online during a take only once you have
agreed to online lookup, on the lyrics page or on karaoke's own. With karaoke
on, a music video the lookup found nothing for is asked for again by its
song's plain title and artist, at the same catalog and nowhere else, whether
or not a take is running.

## Layout

| Path | What |
|---|---|
| `overlay/` | New files, laid out as in Vorssaint: engine, service, island page, floating stage, strings in 15 languages, tests |
| `patches/vorssaint.patch` | Edits to existing Vorssaint files: catalog entry, settings switch, music page button, audio reader seam, the island's room for a third toggle, borrowed words in the lyrics page, permission texts, privacy and permission docs |
| `UPSTREAM` | The Vorssaint commit the patch is made against |
| `Tools/apply.sh` | Clones that commit and applies both |
| `Package.swift`, `Engine/` | Scaffolding that builds and tests the engine on its own, off a Mac. Not part of what goes into Vorssaint |

## What is verified

| | |
|---|---|
| Engine and take logic, 47 tests on synthetic singers and songs (`swift test`) | passing on Linux, Swift 6.0.3 |
| Patch applies cleanly to the pinned commit | checked |
| Vorssaint's test source generator still runs with the new tests | checked |
| Every changed or new Swift file parses | checked |
| Two rounds of independent review (compile, scoring, lifecycle, performance, fit), and a third of the pitch picture and borrowed words | findings fixed or listed above |
| The app compiles, signs, installs and runs with karaoke in it (`./build.sh --dev --install`) | done once, on an Apple Silicon Mac with the macOS 26 SDK |
| Vorssaint's own test suite passes with karaoke in it | **not yet**: `.github/workflows` here runs it on a Mac once pushed |
| The live pitch picture, and words borrowed for a video | logic tested on Linux (the second against Vorssaint's real lyrics matcher); their drawing and the tap to line up **not yet** compiled or seen on a Mac |
| Microphone, system audio and a scored take on a real Mac | one take, a YouTube video through the speakers: it started, listened and scored |
| The floating lyrics beside Mission Control, Spaces and screen sharing | **not yet** |
| Scores against real singers and real songs | **not yet**: synthetic audio only |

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
