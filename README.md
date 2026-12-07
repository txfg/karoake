# Karaoke for Vorssaint

Sing along to whatever your Mac is playing. The lyrics float under the
Dynamic Island, points and combos count up as you sing, and when the song ends
its points come out of the notch with a burst of neon as big as the take was good.
The music page then has the score and a few plain remarks about how it went.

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
3. Play a song, open the island's music page, press the microphone to the
   left of the playback buttons, **Start singing**. Or turn on *Score every
   song* and just sing (see [Every song](#every-song)).

### Which note to sing

While you sing, the page draws the last six seconds, newest at the right edge:

- **Bars** are the notes the song is sounding, at most three at a time. The
  **bright, thick bar** is the one the song sounds loudest, and a small
  **arrow at the right edge** points at it now. That is the note to aim for.
  The thin, faint bars are the other notes sounding with it (chords, bass).
- **Your voice** is the line: white and thick while it is on one of the song's
  notes, orange and thin while it is off. Get the white dot onto the arrow.
- Where you held a note on a bar, that stretch of the bar is **left lit in
  gold**, so the picture shows what you hit.

Everything is drawn in one octave, so your line sits beside the bar of the same
note whichever octave you sing in. The small gauge beside Finish shows how far
the note you are holding is from the nearest one, flat to the left and sharp to
the right.

The loudest note is the tune more often than not, but not always: the song is
heard whole, and telling the singer from the band would mean separating the
vocals, which this deliberately does not do. A loud bass line or guitar can
take the bright bar for a moment. It is also a picture of what was just sung,
not of what comes next: the song is only known as it plays. With Reduce Motion
on, the picture is left out and the gauge and the count stay.

### Points

Each half second or so of a held note is called as it is sung, and so is what
is left of a note when it ends, from a quarter of a second up:

| Call | When | Worth |
|---|---|---|
| Perfect | on the song's note nearly all of it, within 15 cents | 100 |
| Great | on it three quarters of the time | 70 |
| Good | on it half of the time | 40 |
| Miss | less | 0, and the combo starts over |

Calls in a row that are not a miss are the **combo**, and a combo multiplies
what the next call is worth: ×2 from 5, ×3 from 15, ×4 from 30. The call, the
combo and the points show over the picture and under the closed island, and a
long combo throws sparks off your voice in the picture.

When the song ends, the careful score (below) decides what the points were
worth: they are multiplied by 1 + score/100, so a take the score calls luck
keeps its count and one it calls right is doubled. Stars follow the score:
five from 90, four from 75, three from 60, two from 40.

The points then **come out of the notch** on a side picked for that take (left,
right or below) with the stars, the score and a short show in neon. Each take
draws its act from six:

| Act | What it is |
|---|---|
| Fireworks | bursts of sparks, with rings and falling glitter for the best takes |
| Stars | as many stars as the take earned, hung up as neon signs, with glints about them and shooting stars behind for the best |
| Lights | lamps beside the island in mirrored pairs, crossing soft beams over the desktop |
| Rays | a sunburst of tubes round the points, lit in a chase, by turns long and short, with a lamp blinking between each two |
| Floor | a dance floor under the island running away from the eye, its tiles two colours lit by turns, with waves crossing it |
| Confetti | paper shot out from both ends of the island: slips, rounds and curls, tumbling as they fall |

One or two stars play one act, three or four play two at once, and five stars
play three. Each show is lit in one of six pairs of colours that neon signs
are made in, and the take decides the pair, the acts and which way round
everything hangs, so shows differ while each one looks of a piece. Light is
drawn as light is seen: each tube with its own glow, wide and close, and a
white heart, adding up where beams cross. A tube under the island burns for as
long as the show lasts, the points card is edged and lit in the same pair, and
the desktop behind is dimmed a little so the light shows on a bright window
too. It stays five seconds and fades, steps
aside if the island has something of its own to say or the next take's words
come out, and with Reduce Motion on the points simply appear.

### Every song

*Score every song* (island music settings, under karaoke's switch, off unless
you turn it on) starts a take by itself whenever a song between one and twelve
minutes long plays, so there is no button to press. The player has to say the
song's name and where in it it is, and the microphone must not be muted.

- **The microphone is on whenever music plays**, and macOS shows its orange
  indicator for as long. The player's output is read for as long too.
- Until you actually sing, nothing shows, no lyrics are looked up and the Mac
  is not kept awake. About a second on the song's own notes brings out the
  words and the count, and from there on it is a take like any other. Lines
  that went by before you joined are not held against it.
- A song nobody sang along with ends without a score or a show, and the
  last take's result stays on the page.
- It never asks for the microphone by itself: allow it once with Start. macOS
  may still ask to allow system audio recording when the first song plays, if
  it has not been allowed yet.
- A wireless headset is not woken for it. If its microphone is the only one,
  that song goes unscored; Start still uses it.
- Pressing Start during a song takes over the take that is already listening.
  A song you finished early is not started again until the next one, and a
  song on repeat is taken each time it comes round.

### Best take

The take with the most points is kept: its points, score, the song's title and
artist, the date, and a small copy of the cover. It shows under the Start
button and beside a result that did not beat it, and a take that beats it says
**New best** on its points. It lives in
`~/Library/Application Support/<the app's bundle id>/Karaoke/` (`best.json`
and `cover.jpg`), readable only by your account. To start over, quit Vorssaint
and delete that folder. No audio is ever kept.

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
  quits as the song ends, only the points that come out of the island are seen.
- **The melody among the bars, for certain.** The picture marks the note the
  song sounds loudest, which is usually the tune. Where the band is louder than
  the singer it marks the band.
- **Points for the right moment.** Points are counted from the picture, so a
  note the song happens to be sounding counts when it is sung. The score is
  stricter, and is what the points are multiplied by in the end.
- **Speakers.** With the song playing out loud the microphone hears it too.
  What the song drowns is left out, and the report says to use headphones.
- **Calibration.** The numbers come from synthetic singers and songs. They have
  not been tuned against recordings of real people yet.

### Cost

Measured in a Linux x86 container with the engine's own plain-Swift transforms:
listening takes about 0.55% of one core while you sing, a take grows by about
215 KB a minute, and scoring a ten-minute take takes about 80 ms, once. Nothing
runs between takes, and a take keeps the Mac and its display awake. With
*Score every song* on, that listening runs whenever music plays; the Mac is
kept awake only once somebody sings. The show at the end is drawn for one to
four seconds, longer the better the take, and its clock then stops; its glow
is two blurred layers of the stage's window a frame, which has not been
measured on an older Mac.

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
microphone is open only from Start to the end of the take, unless you turned
on *Score every song*, when it is open whenever a song plays. The only thing
kept between launches is the best take: its numbers, the song's title and
artist, and its cover, in a file only your account can read. If the Mac would
pick a Bluetooth headset's microphone, its own or a USB one is used instead
where there is one, because a headset drops to call quality while its
microphone is on. Lyrics are looked up online during a take only once you have
agreed to online lookup, on the lyrics page or on karaoke's own, and for a
take that started by itself only once you are heard singing. With karaoke
on, a music video the lookup found nothing for is asked for again by its
song's plain title and artist, at the same catalog and nowhere else, whether
or not a take is running.

## Layout

| Path | What |
|---|---|
| `overlay/` | New files, laid out as in Vorssaint: engine, points, service, island page, floating stage, strings in 15 languages, tests |
| `patches/vorssaint.patch` | Edits to existing Vorssaint files: catalog entry, settings switches, the button beside the playback buttons, audio reader seam, borrowed words in the lyrics page, permission texts, privacy and permission docs |
| `UPSTREAM` | The Vorssaint commit the patch is made against |
| `Tools/apply.sh` | Clones that commit and applies both |
| `Tools/preview/` | Draws moments of the end-of-song show into pictures, and films it, with the code the app draws it with. Needs a Mac, not Vorssaint |
| `Package.swift`, `Engine/` | Scaffolding that builds and tests the engine on its own, off a Mac. Not part of what goes into Vorssaint |

## What is verified

| | |
|---|---|
| Engine, points, the end-of-song show and take logic, 58 tests on synthetic singers and songs (`swift test`) | passing on Linux, Swift 6.0.3 |
| Patch applies cleanly to the pinned commit | checked |
| Vorssaint's test source generator still runs with the new tests | checked |
| Every changed or new Swift file parses | checked |
| Independent review of each stage (compile, scoring, lifecycle, performance, fit), twice over for the points and for scoring every song | findings fixed or listed above |
| The app compiles, signs, installs and runs with karaoke in it (`./build.sh --dev --install`) | done once, on an Apple Silicon Mac with the macOS 26 SDK |
| The app builds, its self-test passes and Vorssaint's own test suite passes with karaoke in it | on every push, by `.github/workflows/ci.yml` on macOS 15 with Xcode 16.2 |
| The live pitch picture, and words borrowed for a video | logic tested, and compiled on a Mac by the same workflow; their drawing and the tap to line up **not yet** seen running |
| The neon show's drawing | drawn on a Mac by the app's own code over a made-up desktop, and looked at, on every change (`.github/workflows/preview.yml`); **not yet** seen in the running app |
| Points, scoring every song, the best take and the moved button | logic tested, and compiled on a Mac by the same workflow; **not yet** seen running |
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

To look at the end-of-song show without building Vorssaint, on a Mac:

```bash
Tools/preview/render.sh build/preview film
```

It writes a sheet of moments for each act and for a few takes, and two short
films. The Preview workflow does the same on every change to the show and
keeps the result with the run.

## License

GPL-3.0-or-later, as Vorssaint. Vorssaint's name and icon are its maintainer's
(see its `TRADEMARKS.md`): build the Developer variant for yourself, and rename
anything you redistribute.
