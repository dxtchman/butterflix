# Butterflix

One app for your **Plex**, **Jellyfin** and **Emby** servers, on Windows, macOS, Linux, iPhone/iPad and Android
(plus the web).

**Download:** the [latest release](https://github.com/dxtchman/butterflix/releases/latest) has every platform,
with install steps for each.

- **Three themes:** Cinema (black, bold, full-bleed), Glass (frosted, rounded, calm) and Wave (Jellywave's
  purple-to-blue gradients). Each theme has its own hero, navigation, cards and hover behaviour, not just
  different colours. Switch in Settings.
- **One player everywhere:** playback goes through libmpv ([media_kit](https://pub.dev/packages/media_kit)) on
  every platform. MKV, HEVC, HDR and ASS/PGS subtitles play the same on an iPhone as on a PC, and the server
  sends the original file (direct play) instead of transcoding it.
- **Several servers at once:** Continue watching and Next up are merged across servers, and search covers all of them.

## Layout

```
lib/
  core/          server-neutral model + one backend per server type
    models.dart        MediaItem, MediaLibrary, ServerAccount, PlaybackSession
    media_server.dart  the MediaServer interface + HTTP/JSON helpers
    jellyfin.dart      Jellyfin and Emby (shared API, different routes/headers) + sign-in
    plex.dart          Plex Media Server + plex.tv PIN sign-in
    demo.dart          offline demo library for trying the themes
    state.dart         Riverpod providers: accounts (tokens in the OS keyring), home, search…
  theme/
    butterflix_theme.dart ButterflixLook: everything a theme controls
    themes.dart        Cinema, Glass, Wave + ThemeData
  ui/              screens (shell, home, hero, library, details, player, search, settings, sign-in)
test/              backend parsing/route tests + widget tests for every theme on phone and desktop
```

Adding a fourth server type means implementing `MediaServer`. Adding a theme means adding a `ButterflixLook`.

## Server notes

- **Jellyfin 10.9+** uses `/Items?userId=`, `/UserViews` and `/UserItems/Resume` with an `Authorization: MediaBrowser …`
  header (works on servers with legacy authorization turned off). Quick Connect sign-in is supported.
- **Emby** uses the `/Users/{id}/…` routes with `X-Emby-Authorization` / `X-Emby-Token`; the `/emby` prefix is
  detected at sign-in.
- **Plex** signs in through plex.tv in the browser (the app never sees the password), lists the account's servers
  and picks the first address that answers (home network first, Plex relay last).

## Building

Flutter 3.50+ (`~/development/flutter/bin` on the dev PC).

```bash
flutter pub get
flutter test
flutter run -d linux          # or: windows, macos, chrome, <android device>, <iphone>
```

| Platform | Builds on | Notes |
|---|---|---|
| Linux | Linux | needs `mpv-devel` (libmpv) and `libsecret-devel`: `sudo dnf install mpv-devel libsecret-devel` |
| Android | Linux / macOS / Windows | `flutter build apk` |
| Web | anywhere | `flutter build web` (browser codecs only, no libmpv) |
| Windows | Windows | libmpv is bundled automatically |
| macOS, iOS | a Mac with Xcode | libmpv is bundled automatically; iPhone installs need signing: a free Apple ID (Sideloadly, AltStore) or an Apple Developer account |

**Fedora codecs:** Fedora's `ffmpeg-free` has no H.264/HEVC/E-AC3/VC-1 decoders, and libmpv uses whatever ffmpeg
the system has. With RPM Fusion enabled:

```bash
sudo dnf swap ffmpeg-free ffmpeg --allowerasing
sudo dnf install ffmpeg-devel mpv-devel
```

**Playback test** (opens a real window, plays a clip through libmpv, checks resume, skip intro, Up Next and
offline playback). It uses the generated 30-second clip in `integration_test/fixtures` unless
`BUTTERFLIX_TEST_CLIP` names another file or an http URL:

```bash
flutter test integration_test/player_test.dart -d linux
```

**CI** (`.github/workflows/build.yml`): every push to `main` runs the tests, builds Linux, Android, Windows,
macOS and iOS (unsigned), and runs the playback test in the real app on each: Linux under Xvfb, Windows, macOS,
an Android emulator and an iPhone simulator. Builds are downloadable from each run's Artifacts. Pushing a `vX.Y.Z`
tag publishes a Release with every download once all of that passes; its install notes are
`.github/release-notes.md`.

**Material library:** the app uses `package:material_ui`. media_kit_video's controls still use the framework's
deprecated `package:flutter/material.dart`, so `player_screen.dart` alone imports it (as `fm`) and gives the
controls that library's `Theme` and `Material`. Drop that once media_kit moves to material_ui.

## Butterflix Hub (PC companion)

`hub/` is a small Dart server that runs in a Podman container on the PC:

- **Admin panel** at http://127.0.0.1:8790: servers' status, people, paired devices, watch sync, activity.
- **Pairing:** the panel shows a one-time 6-digit code; in Butterflix, Settings → Butterflix Hub. Paired devices can
  share profiles and server sign-ins, and new devices download them (set up a household once).
- **Watch sync:** every 15 minutes, watching done in *any* app is mirrored to the same title on each person's
  other servers (watched status and newer resume points).
- **Watch Together and remote control** relay over `/ws`.

It listens on 127.0.0.1 only (like Jellyfin on the dev PC) and keeps its data owner-only in `~/butterflix-hub`.

```bash
podman build -f hub/Dockerfile -t localhost/butterflix-hub:latest .
cp deploy/butterflix-hub.container ~/.config/containers/systemd/
systemctl --user daemon-reload && systemctl --user start butterflix-hub
```

Code shared with the app (models, Plex / Jellyfin / Emby clients, For You, sync) lives in
`packages/butterflix_core`, a pure-Dart package.

## Known gaps (next milestones)

- Transcoding fallback when a file can't be direct-played (e.g. some Dolby Vision profiles)
- Disk image cache, offline downloads
- Music player (designed in already: albums/tracks are part of the model)
- Android TV / Google TV focus navigation polish
- Cast, collections and person pages, trailers, "My list"
