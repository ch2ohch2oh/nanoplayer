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
  - `StartView`, `NoCoverView`, `ControlBar`, `PlaylistPanel`, `HoverPreview`: the pieces on screen
  - `Widgets`, `Menus`, `Icon`: buttons, messages, pop-up menus and icons they share
  - `VideoView`, `Thumbnailer`: drawing frames and hover previews
  - `Store`: recent files and where the app keeps its data
  - `App`: window, menu bar and media keys
- `Tools/icon.swift`: draws the app icon
- `Tests/NanoCoreTests`: the plain logic
- `Tests/NanoPlayerTests`: the app itself, playing sample files it makes, with no sound or window

mpv options can go in `~/.config/nanoplayer/mpv.conf`.

## License

The code here is under the [MIT license](LICENSE). The app that `build.sh` makes also contains
mpv, FFmpeg and other libraries from Homebrew, some of them under the GPL, so sharing the built
app means following their licenses too.
