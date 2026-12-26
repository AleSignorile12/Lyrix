![Lyrix: Music Visualizer](.github/banner.gif)

# Lyrix: Music Visualizer

**Live lyrics, stage & widgets.** Lyrics that keep time with the song, word by word. Lyrix follows the song playing in Spotify or Apple Music on your Mac and lights up the lyrics word by word, in time with the singer. Full screen, a floating vinyl mini player, a desktop overlay and widgets.

### On the Mac

<p align="center">
  <img src=".github/screenshots/mac-stardust-aurora.png" width="49%" alt="Full Screen Stardust mode over the Aurora Metal shader: particle typography lighting up word by word">
  <img src=".github/screenshots/mac-stardust-space.png" width="49%" alt="Full Screen Stardust mode over the Deep Space Metal shader: nebula bands, streaking stars, and live particle lyrics">
</p>
<p align="center">
  <img src=".github/screenshots/mac-stardust-horizon.png" width="49%" alt="Full Screen Stardust mode over the Horizon Metal shader: retro striped sun, glowing grid, and particle word fill">
  <img src=".github/screenshots/mac-fullscreen-studio.png" width="49%" alt="Full Screen customization studio with Stardust mode, Silk moving light preview, and 15 display typefaces">
</p>
<p align="center">
  <img src=".github/screenshots/mac-mini-and-widgets.png" width="82%" alt="Floating 60 fps Vinyl Mini Player and Desktop Widgets over Aurora moving light">
</p>

### On the iPhone & Widgets

<p align="center">
  <img src=".github/screenshots/ios-now-playing.png" width="30%" alt="iPhone app showing the built-in demo song with Spotify and Apple Music switcher and synced scrolling lyrics">
  <img src=".github/screenshots/ios-widgets.png" width="30%" alt="iPhone Home Screen with the dedicated Vinyl widget, Small Synced Lyrics widget, and Medium Synced Lyrics widget">
</p>

<sub>Screenshots are captured with the built-in Demo song (original lyrics written for this app).</sub>

- **Learning journal:** [What Lyrix taught me](https://alesignorile12.github.io/Lyrix-Music-Visualizer/), an interactive page on the goal, the process, and what was measured along the way.
- **Platforms:** macOS 26.0+ (main app + Desktop Widgets) and iOS 26.0+ on iPhone (companion app + Home Screen Widgets + Live Activities).
- **Language:** Swift 6 (`MainActor` default isolation) with SwiftUI, Core Animation, CoreText, Metal shaders, Core Audio, ScriptingBridge, WidgetKit, and ActivityKit. One third-party dependency on iOS: the official `SpotifyiOS.xcframework` for App Remote playback.
- **Privacy:** everything runs locally on your device. No accounts, no analytics, no backend (see [Privacy](PRIVACY.md)).
- **Status:** 139 unit tests passing across 33 suites; live on [External TestFlight](https://testflight.apple.com/join/AVmcdYcA); current builds: macOS `0.1 (7)`, iOS `0.1 (5)`.

---

## Contents

1. [What it does](#what-it-does)
2. [How it works](#how-it-works)
3. [Display modes](#display-modes)
4. [Word timing & Follow the singer](#word-timing--follow-the-singer)
5. [Privacy](#privacy)
6. [Technologies](#technologies)
7. [Project structure](#project-structure)
8. [Build and test](#build-and-test)
9. [Status: what is verified and what isn't](#status-what-is-verified-and-what-isnt)

---

## What it does

- **Follows Spotify and Apple Music** on macOS via sandboxed ScriptingBridge (`com.apple.security.scripting-targets`) and playback notifications — never launching a closed player on its own.
- **Word-by-word highlighting** on every song, using Core Animation masks so the fill stays smooth with minimal CPU cost.
- **Click any line to seek** the player straight to that moment, press the space bar to play or pause and `←` / `→` to skip 5 seconds, and adjust timing per song (`− / +`, `⌘[` / `⌘]`, remembered on disk).
- **Built-in Demo mode** (`Lyrics → Play Demo`, `⇧⌘D`) with original lyrics written for the app, so you can test every mode offline without a music account.
- **Local `.lrc` import** (`File → Open Lyrics File…`, `⌘O`, or drag-and-drop), plus an alternative-version picker (`Lyrics → Choose Other Lyrics…`) when recordings differ in length.
- **Welcome guide** the first time the app opens, on Mac and iPhone.
- **iPhone companion** with Apple Music and Spotify App Remote playback, Lock Screen / Dynamic Island Live Activities, and two separate Home Screen widgets (**Synced Lyrics** + **Vinyl**).

---

## How it works

On macOS, a single playback clock (`PlaybackClock`) combines distributed notifications for instant track/state changes with lightweight ScriptingBridge polling, local timestamp interpolation, a 30 ms snap threshold, and a 300 ms confirmation read after seeks or play/pause. Views wake only when lines or words need updating instead of redrawing on every frame.

```mermaid
flowchart LR
    Players["Spotify / Music / Demo<br/>PlayerSource"] --> Clock["PlaybackClock<br/>interpolation · 30 ms snap"]
    Clock --> Lyrics["LyricsStore<br/>Cache · LRCLIB · .lrc"]
    Tap["Core Audio Tap<br/>(optional, on-device)"] --> Voice["VoiceFollower &<br/>MusicPulse"]
    Lyrics --> Word["WordTiming<br/>syllable / voice alignment"]
    Voice -.-> Word
    Clock --> UI["Control Center · Full Screen<br/>Mini Player · Desktop Overlay"]
    Word --> UI
    Clock --> Widgets["WidgetSync<br/>Synced Lyrics & Vinyl widgets"]
```

---

## Display modes

On macOS, three modes outside the Control Center (one active at a time):

1. **Full Screen (`⇧⌘F`)** — music-reactive stage with 22 custom Metal moving-light visuals (**Beam**, **Aurora**, **Deep Space**, **Horizon**, **Silk**, and more), custom colours, images, or videos. Layouts include **Stardust** (hand-drawn chalk particle typography that morphs into a spinning vinyl record between lines), **Poster** (edge-to-edge rows), **Word**, and **Lines**, with 15 display typefaces and combinable row animations.
2. **Mini Player (`⇧⌘M`)** — always-on-top floating window available across all Spaces, either as a **Vinyl Card** (60 fps spinning record with real cover art and word-by-word lyrics) or compact stage view. The main window can be reopened from it, from the Dock icon or from the menu bar item.
3. **Desktop Overlay** — borderless, non-activating `NSPanel` floating over other apps, with high-contrast backing, adjustable size (24–96 pt), and drag-to-reposition.

Plus two WidgetKit widgets shared across macOS and iOS:

- **Synced Lyrics** (Small & Medium): shows the active line, upcoming line, progress bar, album art, and interactive playback controls.
- **Vinyl** (Small): a dedicated spinning-record widget on its own timeline so lyric changes never interrupt its rotation.

---

## Word timing & Follow the singer

Enhanced LRC files with per-word or per-syllable tags (`<mm:ss.xx>`) are used directly. For standard line-timed LRC files, Lyrix estimates per-word durations by syllable count (with English/Italian rules).

Optionally, turning on **Settings → Timing → Follow the singer** attaches a local Core Audio tap to Spotify or Music only, runs Apple's on-device voice isolation to detect singing vs. pauses every 20 ms, pauses the word fill when the singer pauses, and caches only the detected timing intervals locally for repeated lines and future listens.

---

## Privacy

Full privacy policy: **[PRIVACY.md](PRIVACY.md)**.

- Everything runs locally on your device. No accounts, no analytics, no advertising, and no backend server.
- To find lyrics, Lyrix sends only the song's title, artist, and duration to [LRCLIB](https://lrclib.net) with a generic `User-Agent` and no cookies.
- For Spotify tracks on macOS, album art is fetched from Spotify's image host (`i.scdn.co`) using the link Spotify provides.
- Setting the `OFFLINE_ONLY` Swift compilation condition disables all network requests (local cache and `.lrc` files only).
- Audio capture (if enabled) never records, stores, or transmits audio.

---

## Technologies

- **UI & Graphics:** SwiftUI, AppKit (`NSPanel` / `NSWindow`), Core Animation (`CALayer` mask fills), CoreText, Metal shaders (`StageVisuals`)
- **Audio & Sync:** ScriptingBridge, `DistributedNotificationCenter`, Core Audio process tap, Apple on-device voice isolation, `MediaPlayer` (`MPMusicPlayerController`), `SpotifyiOS.xcframework`
- **Extensions:** WidgetKit (`AppIntent` / `AudioPlaybackIntent`), ActivityKit (Live Activities & Dynamic Island)
- **Testing:** Swift Testing (`139 tests` across `33 suites`)

---

## Project structure

```text
Lyrix/
├── LyricsVisualizer/             macOS app
│   ├── App/                      App entry, state, menus, preferences
│   ├── Players/                  Spotify, Apple Music, demo song, PlaybackClock
│   ├── Lyrics/                   LRC parser, cache, WordTiming
│   ├── Audio/                    Beat detection, VoiceFollower
│   ├── Look/                     Colours, typefaces, custom backgrounds
│   ├── Stage/                    Full Screen and Mini Player; Stardust/ and Visuals/ (Metal)
│   ├── MainWindow/               Now Playing, Full Screen and Desktop pages
│   ├── DesktopOverlay/           Lyrics over the desktop
│   ├── Settings/                 Settings window
│   ├── Welcome/                  First-launch guide
│   ├── Components/               KaraokeText, player controls, shared views
│   ├── Widgets/                  WidgetSync
│   └── Debug/                    Sync Debug window
├── LyricsVisualizerWidgets/      macOS Desktop Widgets (Synced Lyrics + Vinyl)
├── LyricsVisualizerIOS/          iOS companion app (Apple Music, Spotify App Remote, Live Activities)
├── LyricsVisualizerIOSWidgets/   iOS Home Screen Widgets (Synced Lyrics + Vinyl) & Live Activity UI
├── Shared/                       LRCLIB client, playback rules, WidgetSnapshot, VinylWidget, ActivityKit attributes & intents
├── LyricsVisualizerTests/        139 Swift Testing unit tests (33 suites)
├── Config/                       Info.plist & entitlements for macOS, iOS, and widget extensions
├── Frameworks/                   SpotifyiOS.xcframework (iOS App Remote SDK)
├── LyricsVisualizer.xcodeproj    Xcode project (internal target/bundle names kept for compatibility)
├── docs/                         Learning journal (GitHub Pages site)
├── PRIVACY.md                    App Store Connect privacy policy
├── LICENSE                       Business Source License 1.1
└── .github/                      Banner GIF and README screenshots
```

---

## Build and test

Requirements: Xcode 27+ on macOS 26+. Open `LyricsVisualizer.xcodeproj`, pick the **LyricsVisualizer** (macOS) or **LyricsVisualizerIOS** (iOS) scheme, and run with your own signing team. The project and targets keep the original internal name (`LyricsVisualizer`); the built app is `Lyrix.app` and displays as **Lyrix**. macOS and iOS share one bundle ID (`com.alessandrosignorile.LyricsVisualizer`) so they are a single App Store Connect app (Universal Purchase); the iOS widget is `com.alessandrosignorile.LyricsVisualizer.PhoneWidgets`.

From the command line (prefix with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` if `xcode-select` points to Command Line Tools):

```bash
xcodebuild -project LyricsVisualizer.xcodeproj -scheme LyricsVisualizer -derivedDataPath build/DerivedData build
```

```bash
xcodebuild -project LyricsVisualizer.xcodeproj -scheme LyricsVisualizer -derivedDataPath build/DerivedDataTest test
```

To build completely offline (no LRCLIB or artwork network calls), add `OFFLINE_ONLY` to `SWIFT_ACTIVE_COMPILATION_CONDITIONS`.

---

## Status: what is verified and what isn't

Current builds: macOS `0.1 (7)`, iOS `0.1 (5)`.

**Verified**

- macOS app + macOS widgets and iOS app + iOS widgets compile cleanly in both Debug and Release archive configurations.
- Build `0.1 (5)` passed Beta App Review for macOS and is live on [External TestFlight](https://testflight.apple.com/join/AVmcdYcA) for macOS and iOS. macOS `0.1 (7)` was submitted for Beta App Review on 26 Dec 2026. Both share one bundle ID; iOS is iPhone-only.
- App Store texts and iPhone 6.9" screenshots are in [`AppStore/`](AppStore/AppStoreConnect.md).
- All **139 unit tests across 33 suites** pass on macOS (LRC parser, playback clock rules, contrast ratios, LRCLIB retries, word timing, beat detector, stage shaders, custom colours, background media, Stardust layout, and widget timelines).
- Live macOS playback sync measured on Spotify and Apple Music; Demo mode, per-song timing offset, `.lrc` file import, Desktop Overlay, Full Screen layouts, and Mini Player tested on macOS.
- iOS app, Home Screen widgets, and Live Activities verified in simulator and on physical iPhone.

**Not verified yet**

- Full VoiceOver and Reduce Motion / Increase Contrast pass on all recently added stage views.
- Real singing accuracy of *Follow the singer* across a wide library (benchmarked on synthetic vocal mixes so far).

---

© 2026 Alessandro Signorile. All rights reserved.
