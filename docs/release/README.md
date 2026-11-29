# Release builds and the store checklist

## Making a build

`export_presets.cfg` has two presets:
- **Windows**: `build/windows/Dinner Time.exe`, with the game packed inside it.
- **Linux (Steam Deck)**: `build/linux/DinnerTime.x86_64`.

`build/` is ignored by git.

1. **Export templates (once).** Install the Godot 4.7.2 export templates: Editor > Manage Export Templates > Download and Install, about 1 GB. They aren't installed on the dev laptop yet.
2. **Check what's left out.** Run:

       godot --headless --path . --script res://tools/export_check.gd

   It must say `0 problem(s)`. It lists anything the game ships that depends on a file the preset leaves out.
3. **Export.** Use Project > Export > Windows > Export Project, or:

       godot --headless --path . --export-release "Windows" "build/windows/Dinner Time.exe"

4. **Play it.** Run the .exe from `build/windows`, not the editor. A first launch should go:
   - the logo
   - the street
   - naming the restaurant
   - a new chef
   - into the restaurant

   Use a gamepad for at least part of it.

### What the preset leaves out, and why

- Always left out:
  - `tools/`: test and bot scenes
  - `docs/`
- Left out because nothing in the game uses them (2026-11-28):
  - `design/concept/`, `design/textures/`, `design/logo/`
  - `design/restaurant/previews/`, `design/decor/previews/`
  - `design/assets/Ultimate Food Pack - Oct 2019/`: the old free pack, replaced in the art pass
  - `design/animations/Meshy Animations/`: not hooked up yet. **Take it off the exclude list when the Meshy animations go in** (roadmap: "Hook up the Meshy animations").
- Not left out: the `*_0.jpg` files next to the Meshy models. They look like concept pictures, but they're the textures Godot pulled out of the models, and the models need them.
- The JSON data files are included by the preset's `include_filter="*.json"`. Godot only packs resources by default, and the game reads these with FileAccess.

### Size

Without the exclusions the game's data pack was 915 MB. With them it's 751 MB.

Most of what's left is:
- the Meshy models and their textures (`design/restaurant`, `design/decor`, `design/characters`)
- the music (QOA-compressed WAVs, 269 MB as source files)

Ways to shrink it further, if it matters:
- Smaller textures on the Meshy models, which use 2048 or 4096 pixel textures. They could be imported at half size (`process/size_limit`).
- Ogg Vorbis for the long music.

### Checked so far (without templates)

The data pack was exported on its own (`--export-pack`, no templates needed) and run with the editor's exe (`--main-pack`). It's laid out the same as a real build. Both passed with 0 problems:
- a brand-new player, from the logo into the restaurant, gamepad only (tools/gamepad_fresh_check)
- every menu, the shop and photo mode on a copy of a day-8 save (tools/gamepad_check)

## Store checklist (Steam)

Decisions only Alex can make are marked **(Alex)**.

- [ ] **Launch price (Alex).**
- [ ] Store page text: short description, long description, features, tags **(Alex)**.
- [ ] Capsule images:
  - header 920x430
  - small 462x174
  - main 1232x706
  - vertical 748x896
  - page background 1438x810
  - library assets: 600x900 capsule, 3840x1240 hero, logo
- [ ] Screenshots: at least 5 at 1920x1080.
  - Candidates are in `docs/store_screenshots/first_pass`.
  - Retake once the townsfolk have models (see that README).
- [ ] Trailer (roadmap: "Trailer").
- [ ] Content survey (age rating), and a privacy note if anything is collected. The game collects nothing.
- [ ] System requirements, from docs/perf/2026-11-28.md:
  - **Minimum:** Windows 10 64-bit, a 4-core CPU, 8 GB RAM, built-in graphics like Intel UHD (12th gen), 1 GB disk.
  - **Recommended:** a dedicated graphics card for 3–4 player split screen at 1080p.
  - These were measured on one laptop. Confirm on another PC if possible.
- [ ] Steam Deck: the game plays fully with a controller and uses built-in graphics (Effects: Light). To check on a real Deck:
  - text is readable at 1280x800
  - nothing needs a keyboard or mouse
  - it suspends and resumes cleanly
- [ ] Windows exe icon. Godot sets it from `assets/icon.png` only if rcedit is set up (Editor Settings > Export > Windows > rcedit). Otherwise the .exe shows Godot's icon.
- [ ] Code signing (optional). Unsigned builds show a SmartScreen warning when downloaded directly. Steam installs avoid most of that.
- [ ] Steamworks (achievements, cloud saves) isn't in the game. Steam Cloud can still sync the save folder without code (Auto-Cloud). The saves are in the user folder: `%APPDATA%/Godot/app_userdata/AnimalRestaurant`.
  - project.godot pins that folder (`config/custom_user_dir_name`), so the project's old name lives on in it. Renaming it to "Dinner Time" would have to happen **before launch**, with the playtesters' saves moved over; afterwards players would lose theirs **(Alex)**.
