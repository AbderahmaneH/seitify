# Seitify

A personal, ad-free Android music player. It plays files on the phone, streams
audio from YouTube without the video, and saves links from many sites as MP3 or MP4.

## Install on your phone

1. Copy `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` to the phone.
   Very old 32-bit phones need `app-armeabi-v7a-release.apk` instead.
2. Open it, and allow installing from that app when Android asks.
3. Open Seitify and allow music, video and notification access.

Android 10 or newer is required. The first download takes longer because Seitify
unpacks its tools and updates yt-dlp. Your phone needs internet for that one time.

## Rebuild

```
flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64
```

Builds are signed with this PC's debug key. Updates install over the old version as
long as they come from the same PC. Keep `~/.android/debug.keystore` if you want that
to survive a new PC, because a different key means uninstalling first, and uninstalling
wipes your likes and playlists.

## Using it

- **Search** finds your own files as you type. Press search on the keyboard to look on YouTube.
- **Downloads** takes a pasted link, or share a link to Seitify from YouTube or a browser.
  Seitify checks the link and shows every format it can really be saved in, with file sizes,
  or says why it cannot be saved. Files go to `Music/Seitify` and `Movies/Seitify`.
- **Find videos on any site** (on Downloads) opens a browser. Play the video on the page and
  Seitify catches the file it fetches, even on sites yt-dlp cannot read. Log in there for
  sites that need an account, and the download uses that login.
- **Watch** plays any video with picture: files on the phone, YouTube in up to 1080p, and
  other sites. Double-tap a side to jump 10 seconds, hold for double speed, drag to scrub.
  Leaving the app shrinks it into a floating window, and "Keep listening as audio" carries
  on in the music player from the same moment.
- **Widgets**: a Now playing widget and a Shortcuts widget. Settings → Home screen widgets
  shows them and can place them.
- **Your greeting**: tap it on Home to set your name or your own words.
- **Backup** in Settings saves likes, playlists and settings to `Download/Seitify`, which
  survives uninstalling.
- **Library** has songs, videos, albums, artists, folders and playlists.
  Videos play as audio only.
- **Now playing** has lyrics, the queue, speed, a sleep timer and an equalizer. Tap or swipe up
  on the mini player to open it, and pull it down to close it. Swipe the album sleeve, or the
  mini player, sideways to change the song.
- **Settings** sets light, dark or system theme, and streaming quality separately for Wi-Fi and
  mobile data.

| Quality | Bitrate | Data per hour |
| --- | --- | --- |
| Data saver | about 50 kbps | about 22 MB |
| Normal | about 130 kbps | about 58 MB |
| High | about 160 kbps | about 75 MB |

Streaming only ever fetches audio, and buffers about a minute ahead, so skipping a song
wastes about 1 MB. Looking up a song also costs a little data. Save songs you replay
often as MP3, because a saved song uses no data at all.

## If online songs stop working

YouTube changes often. Seitify first asks YouTube directly, and falls back to yt-dlp if
that fails, so songs keep playing but start more slowly. Seitify updates yt-dlp by itself
once a day, and **Settings → yt-dlp → Update** does it right away. Local files never
depend on this.

## How it fits together

- `lib/audio/handler.dart` owns the queue, the player and the notification.
- `lib/net/online.dart` handles search and turns pages into audio URLs.
- `lib/net/youtube.dart` asks YouTube for streams directly, without python.
- `lib/net/formats.dart` works out what a link can be saved as.
- `lib/net/dash.dart` builds the DASH manifest that lets YouTube video play above 360p.
- `lib/ui/video_screen.dart` is the video player.
- `android/.../Widgets.kt` draws both home screen widgets, and the previews in Settings.
- `android/.../BrowserActivity.kt` is the browser that catches videos.
- `android/.../Engine.kt` wraps yt-dlp, which runs as a real process on the phone.
- `android/.../DownloadService.kt` keeps downloads running after you leave the app.
- `android/.../Bridge.kt` is everything Dart can call.
- `lib/ui/theme.dart` holds every colour for both themes, and `motion.dart` the shared animation.
- `lib/ui/now_playing.dart` is the player, and `record.dart` the sleeve and spinning record.

Things that are easy to break:

- `android/app/proguard-rules.pro` is required. Without it the release build crashes on
  launch or cannot update yt-dlp, while debug builds work fine. Always test a release build.
- The yt-dlp bundled in the library is too old for YouTube and gets 403 errors, so the
  first update has to succeed.
- Stream requests need `Range: bytes=0-` or YouTube stalls them. See `online.dart`.
- Most YouTube clients return links that answer 403 for as long as the pre-roll ad would
  last. That looks exactly like a dead link. The visionOS client has no such wait, which is
  why `youtube.dart` and `FAST_YOUTUBE` in `Engine.kt` both use it. If YouTube closes it, both
  fall back by themselves, and `online.dart` waits out `available_at`.
- A download starts from the details the link check fetched (`--load-info-json`), so
  nothing is read twice.

- Colours come from `context.colors`, never from constants, so that they fade when the theme
  changes. `test/theme_test.dart` checks that both palettes stay readable.
- Do not use `SweepGradient`. It crashed the Android emulator's graphics outright, taking the
  whole emulator down with no log, so it could not be proven safe on phones either.
- The wave on the seek bar is drawn from the track's id. It is decoration, not the real audio.
- YouTube sends picture and sound as separate files above 360p. `dash.dart` needs each
  stream's `initRange` and `indexRange`; without them it throws, and video falls back to
  yt-dlp's best single file, which is often 360p.
- Widget buttons send the same media-button signal a headset does, to audio_service's
  receiver. Widgets cannot be tested on the `aosp_atd` emulator, which has no home screen,
  but `renderWidget` draws the real layout to a picture.

`test/ui_test.dart` drives the real screens and gestures. To review the design, set
`SEITIFY_SHOTS` to a folder and run it with `--update-goldens`, and every screen is saved there
as a PNG in both themes.

The logo source is in `branding/`. The fonts are Bricolage Grotesque and Figtree, both
under the SIL Open Font License, with the licenses in `assets/fonts/`.
