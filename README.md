# Lantern (`ae_lantern.kpf`)

**Author:** Aftonstjarna

A clean-room, open-source portable lantern mod for *Thief: The Dark Project Remastered*. Adds a handheld streetlamp-head lantern to the Items Wheel and item slot (leaving your weapon slot free) with dynamic lighting, stealth visibility scaling, underwater auto-dousing, flame relighting, and live in-game settings via [Mod Configuration Menu (MCM)](https://github.com/Aftonstjarna/thief-mcm).

> **AI Notice:** AI coding assistance was used to help write, test, and document this mod. The maintainer reviews and playtests all releases.

Works identically on **Steam**, **GOG**, and **Linux / Steam Deck** — no Windows `.exe` installer, no native DLLs, and no modifications to `base.kpf`.

## Features

- **Custom streetlamp-head 3D lantern (`aelant.bin` / `aelanth.bin`)**: Original procedural four-sided iron-and-brass streetlamp head with warm leaded glass panes, inner flame, and a stitched leather-and-brass hanging strap. Switchable in MCM to retail `lantern`, `roblant`, or `hlamp` models.
- **Animated hand holding the strap**: Reuses Garrett's native HD hand and arm (`armbh`) with the blackjack draw, idle, relight, and stow animations (`d99bbegn`, `d99brelx`, `GBMID`, `d99bdown`). The lantern strap anchors to Garrett's hand so gravity keeps the lantern hanging vertically, and automatically shifts cleanly to the left without the arm whenever a weapon is drawn.
- **Native dynamic lighting**: Camera-tracked light emitter with wall-clearance clipping, close-wall hotspot dampening, smooth draw/stow fade, and subtle open-flame flicker.
- **Stealth visibility scaling**: Holding the lit lantern illuminates your light gem and makes guards spot you easily. Stowing it immediately restores normal stealth sampling.
- **Underwater auto-dousing**: Going underwater extinguishes and stows the lantern with a sizzle sound.
- **Flame relighting**: Press the Use Item button while holding the lit lantern to relight nearby extinguished torches, braziers, doused fireplaces, and unlit decorative wax candles (within ~1.5 m). Player-lit decorative candles persist across saves and can still be doused with water arrows.
- **Clean save compatibility**: Runtime item, viewmodel, and light objects are transient so saves stay clean if the mod is disabled.
- **Live MCM configuration**: Tune keybinds, model, color presets or custom hue/saturation, brightness, range, flicker, stealth visibility, underwater dousing, and flame relighting in-game without restarting.

## MCM Options

Requires [Mod Configuration Menu (MCM)](https://github.com/Aftonstjarna/thief-mcm) to change settings through the in-game menu (**Extras → Mods / MCM → Lantern**). Without MCM, the mod works with default settings and console binds (`bind f "set ae_lantern_toggle 1"`).

| Category | Option | Default | Description |
|---|---|---|---|
| **Controls** | Toggle Lantern (KBM / Gamepad) | Unbound | Draw or stow the lantern (`set ae_lantern_toggle 1`). |
| **Appearance** | Enable Lantern | On | Enable or disable the portable lantern item. |
| **Appearance** | Show Held Lantern | On | Render the 3D lantern model in front of the camera while lit. |
| **Appearance** | Show Hand & Arm | On | Show Garrett's hand holding the lantern strap with blackjack arm animations when no weapon is drawn. |
| **Appearance** | Lantern Model | Streetlamp Head | `Streetlamp Head`, `Classic Lantern`, `Iron Lantern`, or `Hanging Lamp`. |
| **Appearance** | Light Color Preset | Warm Gold | `Warm Gold`, `Neutral White`, `Cool Moonlight`, `Gaslight Green`, or `Custom`. |
| **Appearance** | Custom Hue (%) | 8% | Hue used when Color Preset is `Custom`. |
| **Appearance** | Custom Saturation (%) | 78% | Saturation used when Color Preset is `Custom`. |
| **Lighting** | Brightness | 100% | Dynamic light intensity (`50%`–`200%`). |
| **Lighting** | Light Range | 100% | Dynamic light falloff radius (`50%`–`200%`). |
| **Lighting** | Flame Flicker | On | Subtle open-flame brightness flicker. |
| **Gameplay** | Stealth Visibility Penalty | On | Illuminates the light gem and increases AI detection while lit. |
| **Gameplay** | Underwater Auto-Douse | On | Extinguishes and stows the lantern underwater. |
| **Gameplay** | Relight Unlit Flames | On | Use Item button relights nearby torches, hearths, and wax candles. |

## Installation

1. Download `ae_lantern-<version>.zip` from the [Releases](https://github.com/Aftonstjarna/thief-lantern/releases) page.
2. Extract the zip directly into your *Thief: The Dark Project Remastered* install folder so `mods/ae_lantern.kpf` merges into place:
   - **Steam (Windows):** `C:\Program Files (x86)\Steam\steamapps\common\Thief The Dark Project Remastered\`
   - **GOG (Windows):** your chosen GOG Galaxy install folder for *Thief: The Dark Project Remastered*
   - **Steam (Linux / Steam Deck):** Right-click the game in Steam → **Manage** → **Browse local files** (`~/.local/share/Steam/steamapps/common/Thief The Dark Project Remastered/`).
   - **GOG (Linux via Heroic / Lutris):** Open the game's folder from your launcher's settings menu.
3. Launch the game and enable **Lantern (`ae_lantern.kpf`)** under **Extras** → **Mods**, then apply changes.
4. *(Recommended)* Install [Mod Configuration Menu (MCM)](https://github.com/Aftonstjarna/thief-mcm) and bind **Toggle Lantern** under **MCM → Lantern**, or select the lantern from the Items Wheel (or item inventory).

*(On Steam Deck or controllers, you can bind **Toggle Lantern (Gamepad)** in MCM or map a Steam Input button to the chosen keyboard key.)*

## Limitations (Beta)

- Uses native Dark Engine `SelfLit` dynamic lighting rather than custom shader overrides, so real-time screen-space lantern shadows are not included in this release.

## Advanced Install

### Config / Save Paths (Linux & Proton)

- **Steam (Proton):** `~/.local/share/Steam/steamapps/compatdata/4200960/pfx/drive_c/users/steamuser/Saved Games/Nightdive Studios/Thief Remastered/`
- **Windows / Wine:** `%USERPROFILE%\Saved Games\Nightdive Studios\Thief Remastered\`

To bind a hotkey manually without MCM, add a line such as `bind f "set ae_lantern_toggle 1"` to `user.bnd` in that folder.

### Build from Source

```sh
python3 scripts/build_lantern_mesh.py
python3 -m unittest discover -s tests -v
python3 pack.py
```

Outputs `dist/ae_lantern.kpf` (`ZIP_STORED`) and `dist/ae_lantern-<version>.zip` (`ZIP_DEFLATED`, root-extract layout containing `mods/ae_lantern.kpf`).

## Changelog

### `0.1.0-beta.1` *(implemented, pending human playtesting)*

- Initial clean-room release packaged as a standalone `.kpf` archive (`mods/ae_lantern.kpf`) with no installer, no native DLL, and no `base.kpf` modifications.
- Added procedural Victorian streetlamp-head lantern models (`aelant.bin` and grip-anchored `aelanth.bin`) with iron, brass, glowing leaded glass, flame, and stitched leather hanging strap textures.
- Added Garrett's native bare hand and arm (`armbh`) driven by blackjack draw/idle/relight/stow animations with the lantern strap anchored to the hand (plus a **Show Hand & Arm** MCM toggle; shifts to the left standalone when a weapon is drawn).
- Added dynamic `SelfLit` lighting with wall-clearance clipping, close-wall dampening, draw/stow fade, and optional flicker.
- Added stealth light-gem visibility scaling, underwater auto-dousing, and torch/hearth/decorative-candle relighting.
- Added MCM page for keybinds, model selection, color presets/custom hue & saturation, brightness, range, and gameplay toggles.
- Placed the lantern in the item slot (`InvType = Item`) so it appears natively on the Items Wheel and leaves the weapon slot free.

## AI Notice

AI coding assistance was used during development, testing, and documentation of this repository. All releases are reviewed and playtested by the maintainer.
