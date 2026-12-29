# Outro for iOS

Native SwiftUI Navidrome/Subsonic music client for iOS — companion to
[Outro for Android](https://github.com/jazzy1133/outro). Classic black design (true black, neutral grays,
brass accent by default with a user accent picker), lit hero buttons, calm motion, Plus Jakarta Sans (OFL, see
`Outro/Resources/plus-jakarta-sans-OFL.txt`).

Status: **0.5.1.** Player layout constrained to screen width, accent preview contrast fixed (WCAG on-accent + real lit pill), mini-player scroll clearance on all tabs, diagnostics deduped (routine queue/scrobble calls suppressed), player artist name opens more songs by the first artist and album name opens the album. 0.5.0: Classic black + accent picker (brass default,
curated + custom colours, live preview), glass transparency
(mini-player, tab bar, sheets, artwork-tinted player), Playing Next
queue (reorder, swipe remove, clear, save as playlist, next preview),
sorted searchable Settings with icon rows, offline mode, Recently
Added grid, playlist/artist filters, album/artist radio, persisted
playback speed. Plus the 0.4.0 full build: Login (Keychain), Home (Top Pick, Continue
Listening, Pinned, rails, Heavy Rotation), Library (playlists with
create/add/remove/rename/delete, favorites, loved albums/artists, artists
with top songs + related, albums/songs with sorts + grid density, genres,
downloaded, smart mixes, internet radio, stats), search, full player
(queue, shuffle/repeat, speed, star, synced lyrics via server/LRCLIB with
manual search + timing offset, sleep timer, ReplayGain, fade transition,
EQ presets, song radio, download), offline downloads with
auto-download-on-play + storage cap, artwork disk cache, settings
export/import, scrobbling, queue restore, system AirPlay route picker.
No casting code, no Party Queue. LiveContainer limits: no
widgets/CarPlay/extensions; downloads run in foreground/while playing.

Bundle ID `app.outro.ios` (the Phase 0 spike was `app.outro.spike`, so
0.2 installs as a new app in LiveContainer; the spike can be deleted).
The Xcode target keeps the spike name `OutroSpike` so the CI workflow
builds unchanged.

## Build

CI builds an unsigned IPA on every push (`.github/workflows/build.yml`,
GitHub Actions macOS runner, XcodeGen project from `project.yml`) and
uploads it as a workflow artifact. Import the IPA into LiveContainer,
which signs it on-device.

Locally on macOS: install [XcodeGen](https://github.com/yonaskolb/XcodeGen),
run `xcodegen generate`, build the `OutroSpike` scheme with signing
disabled.
