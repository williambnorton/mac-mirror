# Mirror

A fullscreen camera mirror for macOS. Turns every connected display into a real-time mirror of your webcam.

## Requirements

- macOS 11 (Big Sur) or later
- Xcode Command Line Tools (`xcode-select --install`)
- A built-in or connected camera

## Install

```sh
git clone https://github.com/<your-user>/mac-mirror.git
cd mac-mirror
./build.bash
```

`Mirror.app` is produced in the current directory. Double-click it, or drag it into `/Applications`.

The first launch will prompt for camera access.

## Usage

Launch `Mirror.app`. The mirror appears fullscreen on the display your cursor was on at launch, plus on every other connected display. The dock and menu bar are hidden while it's running. An analog clock with the date sits in the upper-right of each display.

Controls:

- **Any key** — quit
- **Mouse click** (any button) — quit
- **Pinch on trackpad** — zoom from 1× to 8×; the zoom level is remembered between launches

## Building from source

`./build.bash` runs `swiftc` on `mirror.swift`, generates an icon from the 🪞 emoji using AppKit, assembles `Mirror.app` with the right `Info.plist`, and ad-hoc-signs the bundle so macOS will launch it without "damaged app" warnings.

## File layout

```
mirror.swift   — the entire application (~300 lines)
build.bash     — compile + bundle script
LICENSE        — MIT
```

## License

[MIT](LICENSE)
