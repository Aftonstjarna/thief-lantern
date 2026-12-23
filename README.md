# Lantern (`ae_lantern.kpf`)

**Author:** Aftonstjarna
**Status:** v1.1.1

A portable lantern mod for *Thief: The Dark Project Remastered*. Adds a handheld streetlamp-head lantern to the Items Wheel and item slot (leaving your weapon slot free) with dynamic lighting, droppable world light, selectable activation modes, a light-only hotkey toggle, stealth visibility scaling, underwater auto-dousing, flame relighting, and live in-game settings via [Mod Configuration Menu (MCM)](https://github.com/Aftonstjarna/thief-mcm).

> **AI Notice:** AI coding assistance was used to help write, test, and document this mod. The maintainer reviews and playtests all releases.

Works identically on **Steam**, **GOG**, and **Linux / Steam Deck** — no Windows `.exe` installer, no native DLLs, and no modifications to `base.kpf`.

## Features

- **Standalone lantern (`ae_lantern.kpf`)**: Original procedural four-sided iron-and-brass streetlamp head (`aelant.bin` / `aelanth.bin`) with warm leaded glass panes, inner flame, and a stitched leather-and-brass strap. Floats smoothly in front of Garrett on the right when empty-handed and shifts smoothly to the left offhand when a weapon is drawn.
- **Four selectable models with live Items Wheel & HUD sync**: Switch in MCM between `Streetlamp Head`, `Classic Lantern` (`lantern`), `Iron Lantern` (`roblant`), and `Hanging Lamp` (`hlamp`, with a live candle-flame particle effect and 45°-rotated chains framing the flame). The Items Wheel and HUD inventory preview update automatically to match the active model.
- **Optional closed-fist hand & arm companion (`ae_lantern_fist.kpf`)**: Generated locally on your machine from your own installed `mods/thiefee.kpf` using the self-contained `patch_closed_fist.py` script attached on the [Releases](https://github.com/Aftonstjarna/thief-lantern/releases) page (no retail or Nightdive assets are distributed). Enables Garrett's raised closed-fist hand holding the lantern when no weapon is drawn, controlled by the **Show Hand & Arm** MCM toggle.
- **Native dynamic lighting**: Flame-tracked `SelfLit` light emitter with wall-clearance clipping, close-wall hotspot dampening, smooth draw/stow fade, color presets or custom hue/saturation, brightness and range sliders, and subtle open-flame flicker.
- **Droppable lit lantern**: With **Allow Dropping Lantern** enabled (on by default), pressing **Drop Item** leaves the lantern physically in the world. If lit when dropped, it stays lit on the ground with dynamic lighting, flame flicker, and a live candle flame for the `Hanging Lamp` model, can be doused with water arrows, preserves its lit state across save/load and when picked back up, and can be recalled immediately by disabling **Allow Dropping Lantern**.
- **Flexible activation & light-only toggle hotkey**: Choose between `Auto on Select` and `Use Item to Toggle` in MCM. `Use Item to Toggle` keeps the lantern stowed when selected in inventory, lets **Use Item** draw/light, relight nearby aimed flames, or turn it off, and keeps it lit while switching to other items. The **Toggle Lantern** hotkey (`set ae_lantern_toggle 1`) turns the lantern light on or off directly without pulling out the 3D lantern or arm viewmodel.
- **Stealth visibility scaling**: Holding the lit lantern illuminates your light gem and makes guards spot you easily. Stowing it or dropping it in the world immediately restores normal stealth sampling.
- **Underwater auto-dousing**: Going underwater extinguishes and stows the lantern with a sizzle sound.
- **Flame relighting**: Press **Use Item** (Right-Click / Enter / gamepad Use Item — or **Attack** while holding the lantern mainhand with the optional fist companion and no weapon drawn) to relight nearby extinguished torches (including elevated wall torches), braziers, doused fireplaces, and unlit decorative wax candles within ~6 ft (1.8 m). Player-lit decorative candles persist across saves and can still be doused with water arrows.
- **Clean save compatibility**: Viewmodel, flame, and light objects are transient so saves stay clean if the mod is disabled, while a dropped lantern persists across saves until picked back up or recalled.
- **Live MCM configuration**: Tune keybinds, activation mode, droppable setting, model, color presets or custom hue/saturation, brightness, range, flicker, stealth visibility, underwater dousing, and flame relighting in-game without restarting.

## MCM Options

Requires [Mod Configuration Menu (MCM)](https://github.com/Aftonstjarna/thief-mcm) to change settings through the in-game menu (**Extras → Mod Config → Lantern**). Without MCM, the mod works with default settings and console binds (`bind f "set ae_lantern_toggle 1"`).

| Category | Option | Default | Description |
|---|---|---|---|
| **Controls** | Toggle Lantern (KBM / Gamepad) | Unbound | Toggle the lantern light on or off without pulling out the 3D lantern or arm (`set ae_lantern_toggle 1`). |
| **Controls** | Activation Mode | Auto on Select | `Auto on Select` (lights whenever selected) or `Use Item to Toggle` (Use Item draws/toggles and keeps it lit while switching items). |
| **Appearance** | Enable Lantern | On | Enable or disable the portable lantern item. |
| **Appearance** | Show Held Lantern | On | Render the 3D lantern model in front of the camera while lit. |
| **Appearance** | Show Hand & Arm | On | Show Garrett's raised closed-fist hand holding the lantern when no weapon is drawn (requires the optional locally generated `ae_lantern_fist.kpf` companion mod). |
| **Appearance** | Lantern Model | Streetlamp Head | `Streetlamp Head`, `Classic Lantern`, `Iron Lantern`, or `Hanging Lamp`. |
| **Appearance** | Light Color Preset | Warm Gold | `Warm Gold`, `Neutral White`, `Cool Moonlight`, `Gaslight Green`, or `Custom`. |
| **Appearance** | Custom Hue (%) | 8% | Hue used when Color Preset is `Custom`. |
| **Appearance** | Custom Saturation (%) | 78% | Saturation used when Color Preset is `Custom`. |
| **Lighting** | Brightness | 100% | Dynamic light intensity (`50%`–`200%`). |
| **Lighting** | Light Range | 100% | Dynamic light falloff radius (`50%`–`200%`). |
| **Lighting** | Flame Flicker | On | Subtle open-flame brightness flicker. |
| **Gameplay** | Stealth Visibility Penalty | On | Illuminates the light gem and increases AI detection while lit. |
| **Gameplay** | Underwater Auto-Douse | On | Extinguishes and stows the lantern underwater. |
| **Gameplay** | Allow Dropping Lantern | On | Drop the lantern into the world with Drop Item (stays lit on the ground if lit, dousable by water; turning off recalls a dropped lantern). |
| **Gameplay** | Relight Unlit Flames | On | Use Item button (or mainhand Attack with no weapon drawn) relights nearby torches, hearths, and wax candles. |
| **Diagnostics** | Show Diagnostics | Off | Show live lantern status and error text in the top-left corner. |

## Installation

### Recommended: Amethyst Mod Manager (AMM)

1. Download `ae_lantern-1.1.1.zip` from the [Releases](https://github.com/Aftonstjarna/thief-lantern/releases) page.
2. Add and enable it in **Amethyst Mod Manager** using the Thief Remastered handler.
3. Launch the game.

### Manual Install

1. Download `ae_lantern-1.1.1.zip` from the [Releases](https://github.com/Aftonstjarna/thief-lantern/releases) page.
2. Extract the zip directly into your *Thief: The Dark Project Remastered* install folder (`$GAME_DIR`) so `mods/ae_lantern.kpf` merges into place:
   - **Steam (Windows):** `C:\Program Files (x86)\Steam\steamapps\common\Thief The Dark Project Remastered\`
   - **GOG (Windows):** your chosen GOG Galaxy install folder for *Thief: The Dark Project Remastered*
   - **Steam (Linux / Steam Deck):** Right-click the game in Steam → **Manage** → **Browse local files** (`~/.local/share/Steam/steamapps/common/Thief The Dark Project Remastered/`).
   - **GOG (Linux via Heroic / Lutris):** Open the game's folder from your launcher's settings menu.
3. Launch the game and enable **Lantern (`ae_lantern.kpf`)** under **Extras → Mods**, then click **Apply**.
4. *(Recommended)* Install [Mod Configuration Menu (MCM)](https://github.com/Aftonstjarna/thief-mcm) and bind **Toggle Lantern** under **Extras → Mod Config → Lantern**, or select the lantern from the Items Wheel (or item inventory).

No `local/` folder setup or `-local` launch option is needed. On Steam Deck or controllers, you can bind **Toggle Lantern (Gamepad)** in MCM or map a Steam Input button to the chosen keyboard key.

## Limitations

- Uses native Dark Engine `SelfLit` dynamic lighting rather than custom shader overrides, so real-time screen-space lantern shadows are not included in this release.

## Advanced Install

### Config / Save Paths (Windows, Wine & Steam Proton)

- **Windows / Wine:** `%USERPROFILE%\Saved Games\Nightdive Studios\Thief Remastered\`
- **Steam (Linux / Proton):** `~/.local/share/Steam/steamapps/compatdata/4200960/pfx/drive_c/users/steamuser/Saved Games/Nightdive Studios/Thief Remastered/`

To bind a hotkey manually without MCM, add a line such as `bind f "set ae_lantern_toggle 1"` to `user.bnd` in that folder.

### Optional: Generate Closed-Fist Companion (`ae_lantern_fist.zip`)

The standalone mod works without any extra files. If you want Garrett's raised closed-fist hand holding the lantern when no weapon is drawn, download the self-contained `patch_closed_fist.py` script from the [Releases](https://github.com/Aftonstjarna/thief-lantern/releases) page (Python 3 stdlib only, no repo clone needed) and run it against your own installed `mods/thiefee.kpf`:

```sh
python3 patch_closed_fist.py --game-dir "$GAME_DIR"
```

This reads `mods/thiefee.kpf` read-only and writes `ae_lantern_fist.zip` (in the current folder, or `dist/` when run from `scripts/` inside the repo) containing `mods/ae_lantern_fist.kpf`. Extract it into `$GAME_DIR/` and enable **Lantern Closed Fist** under **Extras → Mods** alongside **Lantern**.

### Build from Source

```sh
python3 scripts/build_lantern_mesh.py
python3 -m unittest discover -s tests -v
python3 pack.py
```

Outputs `dist/ae_lantern.kpf` (`ZIP_STORED`) and `dist/ae_lantern-<version>.zip` (`ZIP_DEFLATED`, root-extract layout containing `mods/ae_lantern.kpf`).

## Changelog

### `1.1.1`

- Fixed color mixing where the held or dropped lantern mesh emitted a secondary pure-white short-range light on top of the configured colored light, especially visible with saturated colors such as red or blue.
- Fixed the handheld lantern continuing to bob as if walking while Garrett is standing still; sway now tracks actual horizontal movement and settles completely when stationary.

### `1.1.0`

- Added droppable lit lantern support (**Allow Dropping Lantern** MCM option, enabled by default): pressing **Drop Item** leaves the lantern physically in the world; if lit when dropped, it stays lit on the ground with dynamic lighting, flame flicker, and a live candle flame for the `Hanging Lamp` model, can be doused with water arrows, preserves its lit state across save/load and when picked back up, and can be recalled immediately by disabling **Allow Dropping Lantern**.
- Added **Activation Mode** in MCM (`Auto on Select` or `Use Item to Toggle`): `Use Item to Toggle` keeps the lantern stowed when selected in inventory, lets **Use Item** draw/light, relight nearby aimed flames, or turn it off, and keeps the lantern lit while switching to other inventory items.
- Updated the **Toggle Lantern** hotkey (`set ae_lantern_toggle 1`) to toggle the lantern light on or off directly without pulling out the 3D lantern or arm viewmodel.
- Improved save/load persistence for manual toggle, light-only toggle, and dropped-lantern states, and removed the player stealth visibility penalty while the lantern is dropped in the world.

### `1.0.0`

- Initial clean-room release packaged as a standalone `.kpf` archive (`mods/ae_lantern.kpf`) with no installer, no native DLL, and no `base.kpf` modifications.
- Added procedural Victorian streetlamp-head lantern models (`aelant.bin` and grip-anchored `aelanth.bin`) with iron, brass, glowing leaded glass, flame, and stitched leather strap textures, floating smoothly on the right and shifting smoothly to the left offhand when a weapon is drawn.
- Added four selectable lantern models in MCM (`Streetlamp Head`, `Classic Lantern`, `Iron Lantern`, and `Hanging Lamp`) with aligned grip offsets and automatic Items Wheel / HUD preview synchronization.
- Added a live candle-flame particle effect to the `Hanging Lamp` (`hlamp`) preset and rotated its chains 45° so they frame the flame clearly.
- Added support for an optional locally generated closed-fist hand companion (`ae_lantern_fist.kpf`), generated using the self-contained `patch_closed_fist.py` release artifact and gated cleanly behind **Show Hand & Arm**.
- Added flame-tracked dynamic `SelfLit` lighting with wall-clearance clipping, close-wall dampening, draw/stow fade, color presets/custom hue & saturation, brightness/range scaling, and optional flicker.
- Added stealth light-gem visibility scaling, underwater auto-dousing, and torch/hearth/decorative-candle relighting (triggered via Use Item or mainhand Attack with no weapon drawn).
- Placed the lantern in the item slot (`InvType = Item`) so it appears natively on the Items Wheel and leaves the weapon slot free.

## AI Notice

AI coding assistance was used during development, testing, and documentation of this repository. All releases are reviewed and playtested by the maintainer.
