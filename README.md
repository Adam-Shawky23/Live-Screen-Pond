# Live Screen Pond

**A live koi pond for your Mac desktop, where the fish dance when the right song comes on.**

![The koi dancing in a circle while one sings on a lily pad](media/party.gif)

The pond sits behind your desktop icons as a moving wallpaper. Most of the time, thirteen koi just swim around. They run away from your mouse, and if you catch one it plays dead. When one of two chosen songs starts playing, they stop what they are doing and put on a show in time with the music.

Everything on screen is drawn live by code. There are no video files or images in the app, and it uses no third-party libraries: only Swift, Metal and what comes with macOS.

**Contents:** [What it does](#what-it-does) · [Videos](#videos) · [Install](#install) · [How it works](#how-it-works) · [Use your own songs](#use-your-own-songs) · [Privacy](#privacy) · [Known limits](#known-limits)

## What it does

### 1. A calm pond

![Koi swimming freely among lily pads](media/swimming.jpg)

Each koi wanders on its own, steers away from the edges and keeps its distance from the others. Your icons stay visible and clickable on top.

### 2. Fish that are afraid of your mouse

| Move near them and they flee | Catch one and it plays dead |
|:---:|:---:|
| ![The mouse scattering the fish](media/mouse.gif) | ![Two koi floating belly up with X eyes](media/playing-dead-close.jpg) |

Hold the mouse on a fish for a moment, or click it, and it rolls belly up with X eyes for five seconds. Then it wakes up and darts off. The fish only notice the mouse on the bare desktop, not while you are working in a window. The white dot in the clip stands for the mouse.

### 3. The street party

**Song:** "انا 5 استار على كوكبى" by Hamo ElMorshdy

| The singer | The flower |
|:---:|:---:|
| ![An orange koi in a jacket singing into a microphone](media/singer-close.jpg) | ![Twelve koi forming a flower](media/party-flower.jpg) |

The koi gather in a circle. One orange fish swims to the side, stands up on its tail fins on a lily pad, puts on a jacket and a gold chain, and sings into a microphone. Its mouth follows the sound.

The others dance nine figures inspired by Egyptian street parties. Each figure lasts 16 beats, followed by 8 beats of circling together:

| Figure | What happens |
|---|---|
| 3akabawy | Four dancers bend low, then jump with a half twist |
| Wave | A jump runs around the circle |
| Rows | Two rows step up to each other, stamp, and leap through |
| Tanoura | Three fish whirl like skirt dancers |
| Windmill | Four arms turn around the middle |
| Battle | A new soloist every four beats |
| Zaffa | A winding wedding procession |
| Duels | Pairs face off, like tahtib stick dancing |
| Flower | Everyone opens and closes like petals |

### 4. The slow show

**Song:** "Love Me Not" by Ravyn Lenae

![The pond in the dark with spotlights following the koi](media/love-me-not.gif)

The pond goes dark and up to three spotlights follow the stars. It opens quietly with one fish alone. The moves start small and grow over about 50 seconds. There are eight scenes, and different fish take the lead as they change.

| Alone | Love me | Love me not |
|:---:|:---:|:---:|
| ![One koi in a spotlight](media/slow-solo.jpg) | ![Two koi meeting, each in a spotlight](media/slow-pair.jpg) | ![A flower of koi losing its petals](media/slow-flower.jpg) |

| Wings | Galaxy |
|:---:|:---:|
| ![Koi in a wide V](media/slow-wings.jpg) | ![Koi turning in two spiral arms](media/slow-galaxy.jpg) |

The other three are a spotlight that travels from fish to fish, three fish that answer each other, and two rows that slide through each other like a zip.

## Videos

The moving pictures above are short loops. These are the longer videos, in better quality. Clicking one downloads it, because GitHub does not play video files on the page. They have no sound, because the songs are not part of this project.

- [The mouse: flee, catch, play dead](https://github.com/Adam-Shawky23/Live-Screen-Pond/raw/main/media/mouse.mp4) (13 seconds)
- [The street party](https://github.com/Adam-Shawky23/Live-Screen-Pond/raw/main/media/party.mp4) (1 minute)
- [The slow show](https://github.com/Adam-Shawky23/Live-Screen-Pond/raw/main/media/love-me-not.mp4) (1.5 minutes)

## Install

You need a Mac with **macOS 15 or newer**, and Xcode or its command line tools (`xcode-select --install`).

```bash
git clone https://github.com/Adam-Shawky23/Live-Screen-Pond.git
cd Live-Screen-Pond
./build.sh
open KoiPond.app
```

The first time a show starts, macOS asks whether Koi Pond may listen to your Mac's sound. Allow it and the fish follow the real beat. If you say no, they still dance, at a fixed speed.

A fish icon appears in the menu bar:

| Menu item | What it does |
|---|---|
| Show pond | Hides or shows the pond |
| Dance now | Starts the street party without the song |
| Slow dance now | Starts the slow show without the song |
| Start at login | Opens the pond when you log in |
| Quit Koi Pond | Closes it. Your normal wallpaper was never changed, so it is simply there again |

## How it works

```mermaid
flowchart LR
    A[Music app] --> B[macOS Now Playing]
    A --> C[Mac sound output]
    B -->|title and artist| D[Song matcher]
    C -->|sound| E[Beat detector]
    D -->|which show| F[Pond]
    E -->|bass hits| G[Beat clock]
    G -->|beat count| F
    H[Mouse] --> F
    F -->|fish, lights, ripples| I[Metal renderer]
    I --> J[Window behind the desktop icons]
```

**Knowing which song is playing.** Music apps tell macOS what they are playing, so the media keys and Control Center can show it. A small helper reads the title and artist from there about once a second. The matcher ignores case, accents and different spellings of the same Arabic letter, so "على" and "علي" count as the same word.

**Finding the beat.** While the fish dance, the app listens to the Mac's sound output with a Core Audio tap.

1. A low-pass filter keeps only the bass, below roughly 130 Hz.
2. A sudden rise well above the recent average counts as a drum hit.
3. The beat clock tries many tempos and keeps the one where the last 12 seconds of hits line up best. Drums that fall between the beats cancel each other out.
4. The clock then eases towards that beat. It never jumps or runs backwards, so the fish never do either.

For "Love Me Not" the tempo is already known (about 114 beats per minute), so the clock only has to find where the beats fall.

**Moving the fish.** When swimming freely, every fish adds up a few simple urges: wander, avoid the edges, avoid neighbours, flee the mouse. In a dance, each figure is a formula that says where dancer number *k* should be, *t* beats in. Fish are pulled towards their places by springs, so they glide from one figure to the next. In the slow show, fish also swap places with each other when that makes the trips shorter, so nobody has to rush across the pond.

**Drawing the pond.** Metal shaders draw everything on the graphics chip: the web of light in the water, ripples, scales, fins, shadows and spotlights. The singer's clothes, the microphone and the lily pad are drawn in code when the app starts.

**Saving power.** The pond draws 60 frames a second on mains power and 30 on battery. It stops drawing when windows cover it completely. It only listens to sound during a show.

### Where things are

| File | Job |
|---|---|
| `Sources/KoiCore/Pond.swift` | Swimming, the mouse, the street party |
| `Sources/KoiCore/Cinema.swift` | The slow show and its spotlights |
| `Sources/KoiCore/Beat.swift` | Drum hits, the beat clock, the singer's mouth |
| `Sources/KoiCore/ArtistMatcher.swift` | Which song gets which show |
| `Sources/KoiPond/App.swift` | The wallpaper window, the menu, power saving |
| `Sources/KoiPond/NowPlaying.swift` | Reads the current song |
| `Sources/KoiPond/AudioTap.swift` | Listens to the Mac's sound |
| `Sources/KoiPond/Renderer.swift`, `Shaders.swift` | Draw the pond |
| `Sources/KoiPond/Drawing.swift`, `Outfits.swift` | The singer's clothes, microphone and leaf |
| `Sources/KoiPond/Snapshot.swift`, `media.sh` | Make the pictures and videos on this page |

`KoiCore` has no screen or sound code, so the fish, the dances and the beat can be tested on their own:

```bash
swift test
```

The tests check things like: fish stay on screen and never jump, dance moves land on the beat, the right song starts the right show, and the clock finds a known tempo within four seconds.

## Use your own songs

Open `Sources/KoiCore/ArtistMatcher.swift` and change the titles and artists in `isDanceSong` and `isSlowSong`. If you change the slow song, also change its tempo, `114`, in `Sources/KoiPond/App.swift`. Then run `./build.sh` again.

## Privacy

Sound is checked in memory to find the beat and then thrown away. It is never recorded. The app makes no network connections.

## Known limits

- Built and tested on one Mac (macOS 27) with the Anghami app. Other players should work if their songs show up in Control Center, but they have not been tested.
- The song title is read through a private part of macOS, so a future update could break it. "Dance now" and "Slow dance now" would keep working.
- The pond hears everything the Mac plays, so other sounds can confuse the beat.
- It shows on one screen: the built-in one if there is one.

## Credits

The idea came from [a reel by karimeltalawii](https://www.instagram.com/reel/DgOFBPwSvqh/). The songs belong to their artists and are not included. This is a fan project and is not connected to the artists or to Anghami.
