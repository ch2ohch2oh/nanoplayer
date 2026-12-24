<div align="center">

<img src="docs/icon.png" width="112" alt="">

# NanoPlayer

Movies and music on your Mac. Nothing in the way.

**[Download for Mac](https://github.com/ch2ohch2oh/nanoplayer/releases/latest/download/NanoPlayer.zip)** · [Website](https://ch2ohch2oh.github.io/nanoplayer/)

<sub>Free. For Apple silicon Macs with macOS 15 or later.</sub>

<br>

<img src="docs/film.png" width="820" alt="A film playing in NanoPlayer, with the controls along the bottom">

</div>

## What it does

- **Plays nearly everything.** Drop in a file or a folder, or paste a link. Underneath is [mpv](https://mpv.io), one of the best players there is.
- **Gets out of the way.** The controls appear when you move the pointer and leave when you don't.
- **Remembers your place.** Stop a film halfway and it carries on from there next time.
- **Handles subtitles.** Switch them, drop in your own, and adjust their timing and size.
- **Shrinks for music.** Songs get a small window, and a mini player when you want even less.

<div align="center">
<br>

<img src="docs/music-and-mini.png" width="820" alt="The music window, and beside it the mini player">

</div>

## Install

1. [Download NanoPlayer](https://github.com/ch2ohch2oh/nanoplayer/releases/latest/download/NanoPlayer.zip), unzip it and drag it to Applications.
2. Open it. macOS will say it can't verify the app, because it isn't notarized by Apple. Close the message.
3. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

You only need to do this once for each version.

## Shortcuts

| Action | Keys |
|---|---|
| Play or pause | <kbd>Space</kbd> |
| Play at double speed | Hold <kbd>Space</kbd> |
| Back or forward 5 seconds | <kbd>←</kbd> <kbd>→</kbd> |
| Volume | <kbd>↑</kbd> <kbd>↓</kbd> |
| Slower or faster | <kbd>[</kbd> <kbd>]</kbd> |
| Previous or next file | <kbd>B</kbd> <kbd>N</kbd> |
| Next subtitles | <kbd>S</kbd> |
| Full screen | <kbd>F</kbd> |
| Mini player | <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>M</kbd> |
| Stay on top of other windows | <kbd>T</kbd> |

The menu bar has the rest. mpv options can go in `~/.config/nanoplayer/mpv.conf`.

## Build it yourself

You need Xcode. Run `./build.sh`, then open `dist/NanoPlayer.app`. There's more in [DEVELOPING.md](DEVELOPING.md).

## License

NanoPlayer's code is under the [MIT license](LICENSE). The app you download also includes mpv, FFmpeg and other libraries, some under the GPL, so the app as a whole is shared under the [GPL, version 3](https://www.gnu.org/licenses/gpl-3.0.html). Every library's license and a link to its source are inside the app, in `Contents/Resources/Licenses`.

<sub>The film and songs in the pictures are made up.</sub>
