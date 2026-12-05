<div align="center">

# LuauDOOM Mobile

**Original DOOM in Roblox, playable with touch controls. Built entirely from a phone.**

[![Roblox](https://img.shields.io/badge/Roblox-Luau-00A2FF?logo=roblox&logoColor=white)](https://create.roblox.com)
[![Touch](https://img.shields.io/badge/controls-touch-3DDC84?logo=android&logoColor=white)](#controls)
[![Build](https://img.shields.io/badge/build-Python%203-3776AB?logo=python&logoColor=white)](#quick-start)
[![Dependencies](https://img.shields.io/badge/dependencies-none-brightgreen)](#quick-start)
[![License](https://img.shields.io/badge/license-GPL--2.0-blue)](LICENSE)

[English](README.md) · [Русский](README.ru.md)

### [▶ Play on Roblox](https://www.roblox.com/share?code=19171b3559edea4eb548c35cf99d6212&type=ExperienceDetails&stamp=1796454415390)

</div>

---

This project runs the existing [LuauDOOM](https://github.com/vantoanvh/LuauDOOM) engine (a Luau port of the original DOOM source) inside a Roblox experience and adds a touch interface on top. It is **not** a new engine: the original code is converted for the stock Roblox client and driven by a small host script.

The whole pipeline works on an Android phone with Termux. No PC and no Roblox Studio.

## Play

Try the game right now: **[LuauDOOM Mobile on Roblox](https://www.roblox.com/share?code=19171b3559edea4eb548c35cf99d6212&type=ExperienceDetails&stamp=1796454415390)**. Open the link on your phone and press Play.

## Screenshots

<p align="center">
  <img src="docs/screenshot-1.jpg" alt="Gameplay on a phone: the DOOM HUD with the touch controls (MAP, OK, MENU, weapon arrows, USE, FIRE)" width="100%">
  <br><sub>Gameplay on a phone: the DOOM HUD with the touch controls (MAP, OK, MENU, weapon arrows, USE, FIRE)</sub>
</p>

<p align="center">
  <img src="docs/screenshot-2.jpg" alt="The dynamic stick: the ring stays where you touched, the knob follows your finger" width="100%">
  <br><sub>The dynamic stick: the ring stays where you touched, the knob follows your finger</sub>
</p>

<p align="center">
  <img src="docs/screenshot-3.jpg" alt="Exploring a level with the stick in use" width="100%">
  <br><sub>Exploring a level with the stick in use</sub>
</p>

## Features

- Original DOOM renderer, levels, textures, monsters and weapons (from your own `Doom1.wad`)
- Touch controls: dynamic stick, swipe-to-turn, turning while firing, run on full stick deflection
- Weapon switching with `<` `>` (cycles only through weapons you own)
- On-screen keyboard for naming saves
- Optional sound effects (packed into a single audio asset)
- Pure Python build script with zero dependencies

## How it works

```mermaid
flowchart LR
    A["Doom1.wad<br/>(yours)"] --> B["build.py"]
    C["LuauDOOM<br/>source"] --> B
    B --> D[".rbxlx place file"]
    D -- "Open Cloud upload" --> E["Roblox experience"]
    E --> F["Client: decode WAD, run LuauDOOM,<br/>draw frames to an EditableImage"]
```

1. `build.py` reads the upstream engine, converts it for the Roblox client (`const` to `local`, string requires to instance paths), splits `Doom/Info.luau` (it exceeds the 200k-character script limit) and embeds the WAD as base64 chunk modules.
2. `scripts/upload.sh` publishes the generated place through Open Cloud.
3. At runtime the client script decodes the WAD into a `buffer`, initialises the engine and writes every frame into an `EditableImage` shown on screen.

Two tiny accessors are added to the engine for the host (`getWeaponState`, `isTextEntry`). Everything else is the upstream code.

<details>
<summary><b>Why not just use the in-experience mobile editor?</b></summary>

On the author's phone the in-experience editor ran scripts in a Luau interpreter implemented in Luau (`_VERSION` reported `string-interpreted, no bytecode`), without the `Content` global needed to show an `EditableImage`. A 100,000-iteration loop took about 0.97 s there, versus about 0.013 s for a million iterations in a published experience, roughly 700 times faster. DOOM is not playable on the interpreter, so this project builds a place file externally and uploads it, and the game runs on the normal Roblox engine.

</details>

## Requirements

| What | Notes |
| --- | --- |
| Python 3 | Standard library only |
| `curl` | For the upload script |
| LuauDOOM source | Download the ZIP from the [upstream repo](https://github.com/vantoanvh/LuauDOOM) |
| `Doom1.wad` | The shareware IWAD. **Not included**, bring your own |
| A Roblox experience you own | Preferably a dedicated one, the upload **replaces its whole content** |
| EditableImage API enabled | Experience Settings, Security tab |
| Open Cloud API key | Permissions: `universe-places:write` and `universe:publish` for that experience |

## Quick start

```bash
# 0. Get the project
git clone https://github.com/CanavarIT/LuauDOOM-Mobile.git
cd LuauDOOM-Mobile

# 1. Build the place file
python3 build.py --engine LuauDOOM-main.zip --wad Doom1.wad
# -> dist/LuauDOOM-Mobile.rbxlx

# 2. Upload it to your experience
export KEY='your-open-cloud-api-key'
export PLACE=1234567890            # Place ID of your experience
bash scripts/upload.sh dist/LuauDOOM-Mobile.rbxlx

# 3. Open the experience in the Roblox app and press Play
#    (play it normally, not through an in-app editor)
```

The first launch decodes the WAD (about 4 MB) and shows progress on screen. Any error is printed on screen as text.

<details>
<summary><b>Android with Termux</b></summary>

Install [Termux](https://f-droid.org/packages/com.termux/) from F-Droid (the Google Play version is outdated), then:

```bash
pkg update
pkg install python curl git
termux-setup-storage
```

Copy the engine ZIP and your `Doom1.wad` into this folder (for example from `~/storage/downloads`) and follow the quick start above.

</details>

## Controls

```
+--------------------------------------------------+
| [roblox menu]                  [MAP] [OK] [MENU] |
|                                                  |
|  stick zone                look zone             |
|  (touch anywhere,          (drag to turn)        |
|   a ring appears)                          [ < > ]|
|                                    [USE]   [FIRE]|
+--------------------------------------------------+
```

| Control | Action |
| --- | --- |
| Left side, touch and drag | Move forward/back and strafe. Push to the edge of the ring to run |
| Right side, drag | Turn |
| `FIRE` (hold) | Shoot. Keep the finger down and drag to turn while shooting |
| `USE` | Open doors, press switches |
| `<` `>` | Previous / next owned weapon |
| `MENU` | DOOM menu (Esc equivalent) |
| `OK` | Enter, confirm in menus |
| `MAP` | Automap (Tab) |

When the game asks for a save name, an on-screen keyboard appears. A hardware keyboard also works: key presses are passed to the engine.

## Configuration

Settings are constants at the top of [`src/host.lua`](src/host.lua):

| Constant | Default | Meaning |
| --- | --- | --- |
| `WIDTH`, `HEIGHT` | `320`, `200` | Render resolution (`320x200`, `640x400` or `960x600` recommended) |
| `TURN_SENS` | `11` | Turn speed for swipes |
| `AUTORUN` | `false` | `true` to always run |

Rebuild and re-upload after changing them.

## Sound effects (optional)

Sound effects are packed into one WAV file that you upload to Roblox yourself.

```bash
python3 tools/sfx_atlas.py --engine LuauDOOM-main.zip --wad Doom1.wad
# -> dist/sfx_atlas.wav, dist/sfx_table.lua
```

1. Upload `dist/sfx_atlas.wav` in Creator Hub (Audio) and wait for moderation to pass.
2. Rebuild with the resulting asset ID: `python3 build.py --engine LuauDOOM-main.zip --wad Doom1.wad --sfx-id <ASSET_ID>`
3. Upload the new place file.

> [!IMPORTANT]
> Roblox requires you to hold the rights to any audio you upload. DOOM's sounds belong to id Software; check whether you may upload them before you do. Audio can be rejected by moderation, in which case the game simply runs without sound.

Music is not supported yet: DOOM stores it as MUS (note data), which has to be rendered to audio first.

## Known limitations

- Saves live in memory only and are lost when you leave the game.
- No music.
- Developed and tested on a single Android device. Performance depends on your phone.

## Project layout

```
build.py              place-file builder (engine conversion, WAD embedding)
src/host.lua          client script: WAD loading, rendering, touch UI
src/server.lua        disables the default Roblox character
tools/sfx_atlas.py    packs sound effects into one WAV + range table
scripts/upload.sh     Open Cloud upload with status polling
```

## Security

Never commit your API key or WAD files. `.gitignore` already excludes `*.wad`, `*.rbxlx`, `dist/` and `.env`. Revoke the API key in Creator Hub when you no longer need it.

## Credits and legal

- Mobile port, touch controls and build tooling by [CanavarIT](https://github.com/CanavarIT).
- [LuauDOOM](https://github.com/vantoanvh/LuauDOOM) by vantoanvh, the engine this project builds on.
- DOOM by id Software; LuauDOOM is based on the original source release, with modifications from Chocolate Doom.
- Licensed under **GPL-2.0**, the same as upstream. See [LICENSE](LICENSE).
- This repository contains no game data. The shareware WAD is not included; obtain it yourself under its own license.
- Not affiliated with or endorsed by id Software, Bethesda, Roblox or the LuauDOOM author. DOOM is a trademark of its respective owner.
