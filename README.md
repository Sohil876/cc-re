<p align="center">
  <img src="src/assets/images/project-images/project-icon.png" alt="CC-RE Icon" width="180" />
</p>

<h1 align="center">CC-RE</h1>

<p align="center">
  A clean-room implementation for playing <b>City Connection</b> (USA) NES version.
</p>

______________________________________________________________________

On first launch, point the app to your own legally dumped `.nes` ROM.

All sprites, stages, road layouts, and audio are extracted and baked locally.

## Requirements

- A legally dumped **City Connection (USA)** `.nes` ROM file
- **Godot 4.7+** only needed to run or build from source

## Platforms

- **Android**
- **Linux, Windows, macOS** (untested)

## Download & Run

### Android

1. Download the latest APK from the [Releases](https://github.com/Sohil876/cc-re/releases/latest) page.
1. Install the APK on your device (enable *Install unknown apps* if prompted).
1. On first launch, select your **City Connection (USA)** `.nes` ROM to bake the local assets.

### Desktop

1. Clone this repository and open `project.godot` in **Godot 4.7+** (Mobile renderer).
1. Press **F5** to run, or export a build for your OS from **Project → Export**.

## Controls

**Touch**

- **Swipe Left / Right:** Turn around (hold to boost)
- **Swipe Up:** Short hop (hold to jump to the upper road)
- **Swipe Down:** Fast fall
- **Tap:** Throw oil
- **Pause icon / Back:** Pause

**Keyboard** *(untested)*

- **Arrows / WASD:** Turn, boost, tier jump (`Up`/`W`), fast fall (`Down`/`S`)
- **Space:** Short hop (hold to extend)
- **Z / X / Ctrl:** Throw oil
- **Enter / Space:** Start game
- **Esc / P:** Pause

**Gamepad** *(untested)*

- **D-Pad / Left Stick Left & Right:** Turn around (hold to boost)
- **A / Cross:** Short hop (hold to extend)
- **D-Pad / Left Stick Up:** Tier jump
- **D-Pad / Left Stick Down:** Fast fall
- **X / Square, B / Circle, RB / R1:** Throw oil
- **Start:** Pause

## License

The source code is licensed under **GPLv3 only** (`GPL-3.0-only`). See [LICENSE](LICENSE) for the full text.

## Legal Notice

**CC-RE** is an unofficial, independent open-source project and is not affiliated with, endorsed by, or associated with City Connection Co., Ltd., Jaleco, or Nintendo.

No copyrighted ROMs, graphics, sprites, or audio files are included in this repository. Users must provide their own legally obtained ROM dump to generate local game assets.
