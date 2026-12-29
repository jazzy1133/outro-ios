# Outro for iOS

Native SwiftUI Navidrome/Subsonic music client for iOS — companion to
[Outro for Android](https://github.com/jazzy1133/outro).

Status: Phase 0 spike. `OutroSpike` is a small test app proving background
audio, lock-screen Now Playing + remote commands, the AirPlay route picker,
and download-while-playing in a sideloaded (LiveContainer) unsigned IPA
built on GitHub Actions macOS runners.

## Build

CI builds an unsigned `OutroSpike.ipa` on every push (see
`.github/workflows/build.yml`) and uploads it as a workflow artifact.
Import the IPA into LiveContainer, which signs it on-device, then run the
four tests listed in the app.

Locally on macOS: install [XcodeGen](https://github.com/yonaskolb/XcodeGen),
run `xcodegen generate`, then build the `OutroSpike` scheme with signing
disabled.
