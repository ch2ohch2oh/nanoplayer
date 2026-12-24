# NanoPlayer

A minimal video and audio player for macOS, built on [libmpv](https://mpv.io).

<img src="docs/film.png" width="800" alt="A film playing, with the controls showing along the bottom">

<img src="docs/music.png" width="392" alt="The music window with NanoPlayer's own cover: a gold sun over black water"> <img src="docs/mini.png" width="392" alt="The mini player: title, playback buttons and timeline">

<sub>The film and songs are made up.</sub>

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
- `Tools/icon.swift`: draws the app icon
- `Tests/NanoCoreTests`: the plain logic
- `Tests/NanoPlayerTests`: the app itself, playing sample files it makes, with no sound or window

mpv options can go in `~/.config/nanoplayer/mpv.conf`.

## License

The code here is under the [MIT license](LICENSE). The app that `build.sh` makes also contains
mpv, FFmpeg and other libraries from Homebrew, some of them under the GPL, so sharing the built
app means following their licenses too.
