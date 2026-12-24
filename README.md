# NanoPlayer

A minimal video and audio player for macOS, built on [libmpv](https://mpv.io).

## Build

Needs an Apple silicon Mac, Xcode and mpv (`brew install mpv`).

    ./build.sh          # builds dist/NanoPlayer.app
    ./build.sh --deps   # also collects libmpv again, after upgrading it
    swift test

The app carries its own copy of libmpv, so it needs at least the macOS version those
libraries were built for. `build.sh` writes that version into the app.

## Code

- `Sources/NanoCore`: plain logic with no interface
- `Sources/Cmpv`: the few libmpv declarations the app uses
- `Sources/NanoPlayer`
  - `Player`: wraps mpv; all playback state lives here
  - `PlayerView`: layout, menus, pointer and keyboard
  - `ControlBar`, `Panels`, `Widgets`: the pieces on screen
  - `VideoView`, `Thumbnailer`: drawing frames and hover previews
  - `App`: window, menu bar and media keys
- `Tools/icon.swift`: draws the app icon
- `Tests/NanoCoreTests`: the plain logic
- `Tests/NanoPlayerTests`: the app itself, playing sample files it makes, with no sound or window

mpv options can go in `~/.config/nanoplayer/mpv.conf`.
