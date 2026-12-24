# Working on NanoPlayer

## Build

Needs an Apple silicon Mac and Xcode. The first build downloads libmpv and its libraries.

    ./build.sh          # builds dist/NanoPlayer.app
    ./build.sh --deps   # also downloads the newest libmpv again
    swift test

The app carries its own copy of libmpv and needs nothing else installed. `build.sh` uses
Homebrew's libraries for macOS 15, so the app is built for macOS 15 and later.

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
- `build.sh`: collects the libraries and puts the app together
- `Tools/icon.swift`: draws the app icon
- `Tests/NanoCoreTests`: the plain logic
- `Tests/NanoPlayerTests`: the app itself, playing sample files it makes, with no sound or window

## Release

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`.
2. Commit and push to `main`.
3. Push a matching tag, such as `git tag v1.0.1 && git push origin v1.0.1`.

GitHub Actions then builds and tests the app, plays a song and a film with it on macOS 15, and
publishes the release. It stops if the tag doesn't match the app version.
