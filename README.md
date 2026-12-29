# Lumiloop

[Русский](README.ru.md)

Live video wallpapers for macOS 14 and later. Lumiloop lives in the menu bar and plays videos beneath your desktop icons, with a separate wallpaper for every display. The interface is currently in Russian.

![Lumiloop window](docs/window.jpg)

## Features

- **Stays out of the way.** Playback pauses when windows cover the desktop, when the screen sleeps or locks, and at 20% battery or below.
- **Your folder is the library.** Drop MP4, MOV or M4V files into `~/Movies/Wallpapers` and they appear on their own. Subfolders become categories.
- **Rotation.** Pick wallpapers, an interval from one minute to one day, and sequential or shuffled order. Changes crossfade.
- **Matching still image.** The first frame becomes the regular macOS wallpaper, so it is there when Lumiloop is not running. Removing the live wallpaper restores your previous picture.
- **Download by link** with [yt-dlp](https://github.com/yt-dlp/yt-dlp). Formats macOS cannot play are converted with ffmpeg.
- **Your own server.** Host the folder on any static file hosting and download wallpapers from it one at a time.

## Install

1. Download `Lumiloop.zip` from the [latest release](https://github.com/FerilySunlight/lumiloop/releases/latest) and unzip it.
2. Move `Lumiloop.app` to Applications and open it.
3. The app is not notarized by Apple, so macOS blocks the first launch. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.

Link downloads also need `brew install yt-dlp ffmpeg`.

## Build

```bash
git clone https://github.com/FerilySunlight/lumiloop.git
cd lumiloop
./build_app.sh
open Lumiloop.app
```

Full Xcode is not required, Command Line Tools with the macOS 26 SDK are enough. Link downloads also need `brew install yt-dlp ffmpeg`.

On first launch Lumiloop adds itself to login items. You can turn this off in its settings.

## Tests

```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift test --scratch-path .build/tests
```

Set `LUMILOOP_HOME` to a folder path to run the app with separate data and without changing the system wallpaper.

## Privacy

Lumiloop has no analytics and no accounts. It connects only to links you paste and to a server you add yourself.

## License

[MIT](LICENSE). The license covers the app's code. Wallpapers belong to their authors, so ask before republishing someone else's work.
