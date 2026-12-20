# Lyrix — testi per App Store Connect

Pagina: App Store Connect → Lyrix → Distribution. I testi da incollare sono in inglese (lingua principale en-US); le istruzioni sono in italiano.
I limiti di caratteri sono stati controllati con uno script (vedi in fondo).

---

## 1. Informazioni dell'app (valgono per iOS e macOS)

**Name** — lascia quello già presente su App Store Connect.

**Subtitle** (max 30) — su App Store Connect ora c'è `Live lyrics, stage & widgets` (lo usa anche il cartello finale del video Mac). Proposta alternativa:
```
Synced lyrics for Mac & iPhone
```
Alternativa più breve: `Synced lyrics, word by word` (vera su Mac; su iPhone l'evidenziazione è per riga).

**Category** — Primary: `Music` · Secondary: `Entertainment`

**Privacy Policy URL**
```
https://github.com/AleSignorile12/Lyrix-Music-Visualizer/blob/main/PRIVACY.md
```

**Copyright**
```
2026 Alessandro Signorile
```

**App Privacy** → `Data Not Collected`.
Motivo: niente account, analytics o server tuo. A LRCLIB vanno solo titolo, artista e durata per la ricerca in tempo reale, senza identificativi.

**Age Rating** — i testi arrivano da un database pubblico e non sono filtrati, quindi possono contenere linguaggio esplicito. Risposte consigliate: *Profanity or Crude Humor: Infrequent/Mild*, *Mature/Suggestive Themes: Infrequent/Mild*, tutto il resto *None*. Risultato atteso: 12+ (decidi tu).

---

## 2. Versione iOS 0.1

**Promotional Text** (max 170)
```
Lyrics that keep time with the song. Follow along in the app, on your Home Screen, on the Lock Screen and in the Dynamic Island. No account, no tracking.
```

**Description** (max 4000)
```
Lyrix shows the lyrics of the song you are listening to, in time with the music.

Play a song in Apple Music or Spotify and Lyrix finds its synced lyrics, highlights the line being sung and scrolls with the song. Tap any line to jump to that moment.

ALWAYS IN VIEW
• Synced Lyrics widget, small and medium: the current line, the next one, progress, artwork and playback controls.
• Vinyl widget: a record that spins on its own timeline, made to sit next to Synced Lyrics.
• Live Activity on the Lock Screen and in the Dynamic Island, so the current line is one glance away.

TRY IT IN SECONDS
A built-in demo song with original lyrics lets you see every feature without a music account.

PRIVATE BY DESIGN
Lyrix has no accounts, no analytics, no ads and no server of its own. To find lyrics it sends only the song's title, artist and length to LRCLIB, a free public lyrics database. Everything else stays on your iPhone.

ALSO ON MAC
The same purchase includes Lyrix for Mac: word-by-word highlighting, a full-screen stage with music-reactive visuals, a floating vinyl mini player, a click-through desktop overlay and desktop widgets.

Lyrics come from LRCLIB and may not be available for every song.
```

**Keywords** (max 100, senza spazi dopo le virgole)
```
lyrics,karaoke,sing along,lrc,widget,lock screen,live activity,now playing,song text,vinyl,words
```

**Support URL**
```
https://github.com/AleSignorile12/Lyrix-Music-Visualizer
```

**Marketing URL** (facoltativo) — stesso link, oppure lascia vuoto.

**Screenshots iPhone** — caricati (4 di 10) nello spazio **iPhone with Dynamic Island**: `screenshots/iphone-1206x2622/01–04` (gli originali 1320 × 2868 sono in `screenshots/iphone-1320x2868`).

**Header e Search Results (iOS)** — caricati: `creative/ios-header-5244x2950.png` e `creative/ios-search-results-3840x2560.png` (solo PNG, sotto 10 MB).
Basta riempire uno dei due spazi; l'altro App Store Connect lo ricava. Niente iPad: dalla build 4 l'app iOS è solo per iPhone.
Attenzione: la build 3 già caricata dichiara ancora l'iPad, quindi per l'App Store va inviata la build 4.

**What's New** — non serve per la prima versione.

---

## 3. Versione macOS 0.1

**Promotional Text** (max 170)
```
Lyrics that keep time with the song, word by word. Full screen, a floating vinyl mini player, a desktop overlay and widgets. No account, no tracking.
```

**Description** (max 4000)
```
Lyrix follows the song playing in Spotify or Apple Music on your Mac and lights up the lyrics word by word, in time with the singer.

PUT THE LYRICS WHERE YOU WANT THEM
• Full Screen: a stage with 22 music-reactive moving-light visuals, or your own colours, images and videos. Choose Stardust, Poster, Word or Lines layouts and 15 display typefaces.
• Mini Player: an always-on-top vinyl card with real cover art and word-by-word lyrics, available in every Space.
• Desktop Overlay: a click-through line of lyrics that floats over your other apps, with adjustable size.
• Desktop widgets: Synced Lyrics and a spinning Vinyl.

IN TIME, EVERY TIME
• Word-by-word highlighting on every song. When a song only has line timing, Lyrix estimates each word from its syllables.
• Follow the singer (optional): on-device voice detection pauses the fill when the singer pauses. Audio is never recorded or sent anywhere.
• Click a line to seek the player there, and nudge the timing per song. Lyrix remembers it.
• Open your own .lrc files, or pick another version when recordings differ in length.

TRY IT IN SECONDS
A built-in demo song with original lyrics lets you try every mode without a music account.

PRIVATE BY DESIGN
No accounts, no analytics, no ads and no server of its own. To find lyrics Lyrix sends only the song's title, artist and length to LRCLIB, a free public lyrics database.

ALSO ON IPHONE
The same purchase includes Lyrix for iPhone, with Home Screen widgets and a Live Activity on the Lock Screen and in the Dynamic Island.

Lyrics come from LRCLIB and may not be available for every song.
```

**Keywords** (max 100)
```
lyrics,karaoke,sing along,lrc,overlay,mini player,full screen,desktop widget,now playing,vinyl,words
```

**Support URL** — come per iOS.

**Screenshots Mac** — caricati (6 di 10): `screenshots/mac-2880x1800/01–06`, riprese reali di Lyrix su sfondi resi con gli shader dell'app, titoli in Unbounded e testi in SF Pro.

**App Preview Mac** — caricato (1 di 3): `preview/lyrix-mac-preview.mp4` (1920 × 1080, 30 fps, 27 s, H.264, 9 MB). La versione ad alta qualità è `preview/lyrix-mac-preview-hq.mp4` (78 MB): per usarla, trascinala tu nella pagina, perché il caricamento automatico accetta al massimo 10 MB.

---

## 4. App Review Information (iOS e macOS)

**Sign-in required** — No.

**Notes**
```
Lyrix needs no account. The quickest way to review it is the built-in demo song, which has original lyrics written for the app.

iPhone: open Lyrix and tap "Try Demo Song" (or "Demo" at the top right). The lyrics scroll in time; tap a line to jump to it. Go to the Home Screen to see the Synced Lyrics and Vinyl widgets, and lock the device to see the Live Activity. With real music: choose Apple Music and allow media access, or choose Spotify (the Spotify app must be installed) and tap "Connect & Open Spotify".

Mac: choose Lyrics > Play Demo (Shift-Command-D). Try Full Screen (Shift-Command-F), the Mini Player (Shift-Command-M) and the Desktop Overlay (Desktop page, "Show on desktop"). With real music, play a song in Spotify or Music and allow Automation when macOS asks. Follow the singer (Settings > Timing) is optional and asks for System Audio Recording; audio is processed only on device.

Lyrics are fetched from LRCLIB (lrclib.net), a free public lyrics database. Only title, artist and song length are sent.
```

---

## 5. TestFlight

**Beta App Description**
```
Lyrix shows the lyrics of the song you are listening to, in time with the music, on Mac and iPhone. It follows Spotify and Apple Music, with widgets, a Live Activity on iPhone and a full-screen stage, mini player and desktop overlay on Mac. No account needed: a built-in demo song lets you try everything.
```

**What to Test** (build 0.1 (3))
```
New in this build: one app for Mac and iPhone, now named Lyrix everywhere.

Please try:
• iPhone: play a song in Apple Music or Spotify and check that the lyrics stay in time. Tap a line to jump to it.
• iPhone: add the Synced Lyrics and Vinyl widgets to your Home Screen, then lock the phone and check the Live Activity.
• Mac: play a song and try Full Screen, the Mini Player, the Desktop Overlay and the desktop widgets.
• No music handy? Use the built-in demo song.

Tell us when lyrics are missing, wrong or out of time, with the song title and artist.
```

**Feedback Email** — la tua email.
