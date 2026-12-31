# Release builds and the store checklist

## Making a build

`export_presets.cfg` has two presets:
- **Windows**: `build/windows/Dinner Time.exe`, with the game packed inside it.
- **Linux (Steam Deck)**: `build/linux/DinnerTime.x86_64`.

`build/` is ignored by git.

1. **Export templates (once).** Install the Godot 4.7.2 export templates: Editor > Manage Export Templates > Download and Install, about 1 GB. On the dev laptop since 2026-12-30 (just the Windows and Linux 64-bit ones).
2. **Check what's left out.** Run:

       godot --headless --path . --script res://tools/export_check.gd

   It must say `0 problem(s)`. It lists anything the game ships that depends on a file the preset leaves out.
3. **Export.** From Git Bash (steps 2 and 3 together, about 2 minutes):

       tools/release/build.sh            # Windows and Steam Deck
       tools/release/build.sh playtest   # Windows with the F3 panel still in it

   F3 (debug panel), F4 and F7 only work in the editor and the playtest build, not in the release.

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

### Checking the release build itself

The checks in `tools/` can run on real release code:

    tools/release/build.sh check
    SAVE=none tools/release/check.sh gamepad_fresh          # a brand-new player
    SAVE=<folder with a save> tools/release/check.sh gamepad cafe drink

Do this for each beta build. It finds things the editor hides. On 2026-12-30:
the release build crashed as it closed if anything made of dough had been
baked (the recipes' own copies of some cooking steps held a light nothing
freed). Fixed; every dish now closes cleanly.

Passing on the release build (2026-12-30): a brand-new player from the logo to
the restaurant and every menu at 1280x800, gamepad only; every dish's close-up;
drinks; the café; the rooftop; event nights; the apprentice; star unlocks;
buying a stage; the prep cook.

## Store checklist (Steam)

Decisions only Alex can make are marked **(Alex)**.

- [ ] **Launch price (Alex).**
- [ ] Store page text: short description, long description, features, tags **(Alex)**.
  - Draft for Alex to rewrite (2026-12-30): https://claude.ai/artifact/RqNut9XQ67gPurBhX184af. It also has the tags, page settings and an AI disclosure draft.
- [ ] Steam dates, read on Valve's own pages 2026-12-30:
  - Next Fest February 2027 is **cancelled**. The next is June 14-21 (register by April 25), only for games that release after June 21, so an April 11 launch misses it.
  - **Couch Co-Op Fest, February 8-15**: needs local co-op, takes unreleased games with a public Coming Soon page, no demo or discount needed. Set Co-Op > Local under Basic Info, then register at partner.steamgames.com/optin/sale/couch_coop_2027.
  - Store page review takes 3-5 business days; send it at least 7 days before it should go live. It has to be public at least 2 weeks before launch.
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
  - text is readable at 1280x800 (looks fine in pictures taken at that size)
  - nothing needs a keyboard or mouse
  - it suspends and resumes cleanly
- [x] Windows exe icon: Stitches, set by the export (no rcedit needed in Godot 4.7).
- [ ] Code signing (optional). Unsigned builds show a SmartScreen warning when downloaded directly. Steam installs avoid most of that.
- [ ] Steamworks (achievements, cloud saves) isn't in the game. Steam Cloud can still sync the save folder without code (Auto-Cloud). The saves are in the user folder: `%APPDATA%/Godot/app_userdata/AnimalRestaurant`.
  - project.godot pins that folder (`config/custom_user_dir_name`), so the project's old name lives on in it. Renaming it to "Dinner Time" would have to happen **before launch**, with the playtesters' saves moved over; afterwards players would lose theirs **(Alex)**.
