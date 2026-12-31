# No AI art at launch (2026-12-30)

Alex wants no AI art in the released game. This is what is AI-made today and
the proposed way out. The plan is a proposal until Alex okays it.

No new AI art from here on: no Meshy, ChatGPT images or Suno.

## What is AI-made now

| What | How many | Made with | Where |
|---|---|---|---|
| Regulars: Stitches, Cheddar, Mabel, Zakk, Evaroo | 5 | Meshy (Zakk's and Evaroo's files say so; the other three have Meshy animation sets) | design/characters |
| The chef: body, hair, clothes, accessories | 1 body, 37 pieces | Meshy | assets/chef, assets/wardrobe |
| Kitchen, dining room and food | 56 models | ChatGPT picture, then Meshy | design/restaurant |
| Decor (café and garden themes) | 35 models | ChatGPT picture, then Meshy | design/decor |
| Outdoors: trees, cottages, rocks, cart | 22 models | ChatGPT picture, then Meshy | design/woodland |
| Room textures: floors, walls, cabinets, brick | 8 | ChatGPT | assets/textures/room |
| Logo, icon and studio logo | several versions | ChatGPT (tagged in the older files) | design/logo, assets/*.png |
| Music | 8 tracks | Suno (tagged inside every file) | design/sound/music |

## Not sure

- **10 townsfolk models from "Cozy Critters"** (design/characters/Extras, plus
  maple-the-cat and clyde-the-frog). The files name that maker but not whether
  AI was used. Alex: where did they come from?
- **Shapes built in code** (131 decor items in data/decor.json, the fireplace,
  vines, the cottage front, house furniture, food in the close-ups). No image
  or model generator, but Claude wrote the code. Alex decides if these count.
- **Face parts** (assets/face) and the **emotion pictures**
  (design/animations/emotion_effects): no AI tag, source not recorded.

## Already fine

- KayKit packs (Kay Lousberg, CC0): 225 restaurant models, 74 furniture, 105
  forest, plus city, Halloween and characters.
- Ultimate Food Pack: 103 food models. Check its license page; the folder has
  no license file.
- Sound effects from Mixkit. Check each one's license covers games.

## Proposed plan

1. **Logo and key art** by an artist, by Jan 17-22. Brief:
   https://claude.ai/artifact/CfPeXAWQkQuKg2oNMJ8LLh
2. **Rooms, props, trees and textures:** swap to human-made packs. Start with
   one kitchen corner so Alex can judge the look, then the dining room,
   outdoors and decor. Anything the packs lack (many dishes: hotteok, omurice,
   mochi, dumplings and so on) goes on the artist's list or stays a code shape.
3. **The five regulars and the chef** by a 3D character artist, from Alex's
   sketches and character bibles. Rig to the same bones (see
   docs/character_asset_spec.md) so they drop in. Ask for them by mid-March.
4. **Other townsfolk** from one human-made animal pack in a matching style.
5. **Music:** a composer, or licensed human-made tracks. At least the main
   theme, 4 time-of-day themes and 3 character songs.
6. **A check** that fails the release build while any AI file would ship.

The artist can replace pack pieces with custom ones in updates after launch.

## Store page and socials

- Screenshots and the trailer should only show swapped areas, or the page
  needs the AI disclosure until the swap is done.
- The Feb 7 trailer needs music that isn't from Suno.
