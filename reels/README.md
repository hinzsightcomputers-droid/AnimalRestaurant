# Reels

Short vertical videos of the game, played from a script. Each file here is one
reel. A reel never reads or writes the real save, accounts or settings: its
state lives in memory and is gone when it closes (see `ReelSandbox`).

## Checking a scenario

    godot --path . --headless res://reels/reel_player.tscn -- --scenario=stitches_patches --check

It lists anything wrong with the file, or a summary of what it set up.

## Watching one

    godot --path . res://reels/reel_player.tscn -- --scenario=stitches_patches

A small tall window plays it through and closes by itself. Don't press anything
while it plays: real key presses still reach the game.

You can also pick one in the debug panel (F3, under Reels): it opens in its own
window, a separate launch of the game, so the game you're in isn't touched.

From the editor, open `reels/reel_player.tscn` and press F6. Its `Preview
Scenario` field in the Inspector says which one to play (empty is the first).

## Recording one

    bash reels/record.sh stitches_patches

It takes about twice as long as the reel and saves to
`Videos/Dinner Time Reels`, outside the project. The size comes from the
`.movie` settings in `project.godot` (`--resolution` doesn't change it), which
only apply while recording. Godot writes an AVI; with `ffmpeg.exe` in
`%LOCALAPPDATA%/DinnerTimeTools` it's turned into an MP4.

For the `service_*` and `tidy_*` reels there's `bash reels/record_service.sh`
(or name some): it saves each to `Videos/Dinner Time Reels/Service`, and cuts each
visit into its parts too (arrival, orders, cooking, served, bill) from the `MARK`
lines the reel prints as each part starts.

## Markers

Recording with `--write-movie` also writes `<video name>.markers.json` next to
the video: the time (in video seconds) of every named beat, so an edit can be
written in beat names instead of seconds. Each is also printed as
`MARKER <name> <seconds>`. A name can come up more than once; an edit picks
`name` (the first), `name#2` (the second) or `name@last`; `name:who` narrows
it to one customer or speaker, e.g. `served:Stitches` (the busy tables' customers
have markers too).

- A customer (`who` is their name): `customer_arrives`, `at_host_stand`,
  `seating`, `seated`, `drink_ordered`, `food_ordered`, `served`, `wants_bill`,
  `leaving`.
- Cooking (`who` is the recipe): `cooking_started`; each step's `step_<step>` as it
  starts and `<step>` when it's done, named by its file in
  `scripts/cooking/actions/` without `_action` (`crack`, `pour`, `flip`, `drizzle`,
  `top`, ...); `plated` when the plate's done.
- Dialogue (`who` is the speaker): `line_started`, `line_finished`.
- The scenario's beats: `beat_<do>`, e.g. `beat_serve`; and a `service` beat's
  parts (`arrival`, `orders`, `cooking`, `served`, `bill`).

In a reel the close-up doesn't show the step's name or its small live line at
the top (too small on a phone); its cues ("Flip!"), the result ("Perfect!
100%"), the dialogue box and emotes stay.

## The format

- `title`: a name for it.
- `meal`: `breakfast`, `lunch` or `dinner` (`data/day.json`).
- `lighting`: which meal's lighting to use. Leave it out to use the meal's own.
- `wide_seconds`: how long the opening shot of the room lasts. Optional, 2 by
  default. After it the camera follows the regular, moves in close at their
  table for `line`, and cuts to a wider shot for `serve`.
- `hour`: the time of day outdoors, for the sky on a drive and the beach campfire:
  `early_morning`, `morning`, `midday`, `afternoon`, `evening` or `late_night`.
  Leave it out to use the real time.
- `chef`, `restaurant`: the names used in lines. Optional.
- `regular`: who it's about.
  - `id`: their file in `data/characters/`.
  - `relationship`: their relationship number.
  - `stage`: optional. Checked against `relationship`, to catch a mismatch.
  - `first_visit`: true if they've never been in. Otherwise they've been in a
    few times and know the chef.
  - `memory`: any of their memory fields, e.g. `{ "rude_streak": 1 }`.
- `extras`: townsfolk already eating: `table`, `species` and `dish` each.
- `beats`: what happens, in order. Each has a `do`:
  - `walk_in`: the regular comes in and sits at `table`.
  - `line`: the chef comes over and they say the line with this `line` id (from
    their character file). If it has replies, `choices` has to come next.
    Otherwise `hold` is how long it stays up once typed, in seconds.
  - `choices`: shows the line's replies. After `read` seconds the highlight
    moves through `highlight`, a list of `{ "tone", "hold" }`, then to `pick`,
    stays there for `hold` seconds and picks it. Tones are `warm`, `playful`,
    `straight` and `rude`. A reply with no tone is named by how its text starts,
    e.g. `"pick": "Knock knock"`, in `highlight` too. `reaction` has to come next.
  - `reaction`: their reply to the choice. `emotion` replaces the one in their
    character file, and `hold` is how long it stays up once typed. If the reply
    leads to a follow-up question, another `choices` and `reaction` come next,
    for as many as it goes on (see `cheddar_knock_knock.json`).
  - `serve`: cuts to the chef arriving with `dish`, skipping the cooking and the
    trip to the kitchen, at `quality` (0 to 1).
  - `drive`: opens on Cheddar's car out front for `wide_seconds`, then the drive to
    the beach (he has to be the regular), `seconds` long, then the chef on the
    beach. `lines` is a list of his line ids to say on the way; leave it out and
    they're picked at random.
  - `beach`: starts at the beach instead, the chef just out of the car.
  - `walk`: after `drive` or `beach`, the chef walks the beach through `to`, a list
    of `[x, z]` points. The sand runs from -14 to 14 across and from 4 at the road
    to -9.6 at the water, where the pier starts, at `[0, -9.6]`.
  - `fish`: after `drive` or `beach`, the chef walks to the end of the pier and
    fishes: casts, waits for the bite, reels in and holds up `fish` (an id from
    `data/fish.json`, a beach one). It takes about 15 seconds.
  - `visit`: the chef walks up to the regular's door, knocks, and visits. At
    relationship 50 and up (`inside_stage` in `data/houses.json`) they're asked in;
    below that it stays on the porch. `hello` (at the door), `inside` (once in),
    `chat` (a list, each picked from the menu in turn) and `bye` are their line
    ids. Leave any out and it's picked as usual, but `chat` being empty goes
    straight to goodbye. Ends back outside with the door closed.
  - `cook`: a close-up of `recipe` (a file in `data/recipes/`) from start to finished
    plate, played well. Waiting on the heat goes 2.5 times as fast as usual. `station` is
    where: `stove` by default, `oven`, `microwave`, `board` (the chopping board), `table`
    (clearing or wiping the table at `table`, `kitchen` by default; a clean one gets a
    mess first) or `sink` (washing a bin of dirty dishes). `speed` plays the whole thing faster, e.g. 1.6 for a
    montage. `fov` is how wide the view is, 60 by default: less is closer. Several
    in a row cut straight from one to the next.
  - `service`: a whole visit played the way a person plays, with real button
    presses: the regular comes in the door (a wide shot of the room, then
    following them), the chef greets them at the host stand and leads them to the
    table they ask for (else `table`, `corner` by default), takes the drink order,
    makes it at the drinks counter (pours it, or brews it and pours, or grabs it),
    brings it, takes the food order, clips the ticket on the wheel, gets the
    ingredients from the freezer, chops if it needs it, cooks it in the close-up,
    serves it, goes over for a chat while they eat, prints the bill at the host
    stand and brings it. The camera is the game's own, following the chef. In a
    dialogue box the chef reads each line before going on, and at a question looks
    the replies over, tries another, then picks: the first of `tones` there is
    (`["warm", "playful", "straight"]` by default), the drink they asked for, or
    their favorite dish for "surprise me". `eat_seconds` (16) is how long they eat,
    `chat_after` (3) how long the chef waits before going over, `after` (4) how long
    it keeps going once they've paid. Their favorite dish is on the menu, plus any
    dish ids in `menu`. No `walk_in` beat: they come in by themselves. Use
    `first_visit` for meeting them.
  - `tidy`: the same kind of playing for a messy `table` (`kitchen` by default):
    with `clear` (true by default) the chef takes a dish bin from the sink, clears
    the dishes into it and washes them; with `wipe` (false by default) wipes it
    (`clear` false leaves only spills to wipe).
  - `regular`: from here on "the regular" is `id` (set up in `others`), for
    `walk_in`, `line`, `service` and the rest.
  - `next_day`: everyone goes home and the clock moves on a day (for "their
    next visit", e.g. a friend bringing up what you said; see `reel4_rude.json`).
  - `camera`: a set shot from `at` looking at `look` (`[x, y, z]`), `fov` 42 by
    default. With `on` (`subject`, `chef`, `chef:<n>`, `node:<name>` or
    `class:<class>`) they're offsets from it, following it as it moves; add
    `local: true` for offsets in its own frame (in front of it is +z). With
    `to_at`/`to_look` and `seconds` it eases slowly over to them. `outside: true`
    shows the cottage's full front and side walls (false: the room as inside
    views see it). `game: true` instead hands the camera back to the game,
    following the chef, at `fov`.
  - `style`: `toon` false or true: the art style off or on, as F7 does.
  - `light`: the light of an `hour` (`early_morning` ... `late_night`, as After
    Hours lights it by the real clock) or of a `meal`, over `fade` seconds (0).
  - `date`: the clock jumps to `date` (`YYYY-MM-DD`, today or later); with
    `banner: true` that day's banner shows, as it does when the game starts on it.
  - `busy`: townsfolk partway through their meal in free chairs: `count` (all),
    at `tables` (any) but not `leave`; `arrivals` more walk in, one every
    `arrival_gap` seconds (2.5), and wait at the host stand.
  - `chefs`: `count` chefs (2 to 4) in split screen, each with a look of their
    own and the game's own camera at `fov` (64).
  - `job`: chef `chef` (0 first) gets on with something while the reel carries
    on: `cook` (`recipe` at `station`, the `which`th one; `repeat`; `dishes` for
    a bigger bin at the sink), `walk` (along `to`, `[x, z]` points, round the
    furniture; `carry` a dish; `loop` there and back), `ring` (the bell at the
    host stand), `serve` (part of a visit with `regular`, set up in `others`, at `table`; `seated` puts them there already; `from` is `drink_order` (takes it, makes the drink, brings it, takes the food order, clips the ticket), `cooking` (freezer, board, stove, serves it), `chat` (they're eating: over for a chat), `cake` (it's their birthday: the cake ticket goes up, the chef bakes it at the oven, piping their name, and hands it over; `cake_line` picks their birthday_cake line by how it starts; see `reel8_cake.json`) or `bill` (they finish eating in `eat_seconds`, the bill is printed and brought; `then: "burner"` goes and turns the stove down after Mabel's tip); `wait` makes the reel wait for it; `fov` for its camera; in split screen each chef's quarter comes in close at the close-ups) or `stop`. A `cook` job's `close_fov` brings a split-screen quarter in close. A `serve` job's `served_line` picks their served line (by how it starts in their file), and `table_shot` cuts to a shot across their table once they've finished talking (`table_shot_scale` under 1 brings it closer).
  - `cafe`: the 24-Hour Café at night (stage 5, with `"phase": "after_hours"`):
    `settled` night owls already in their seats (`[{ "id", "activity" }]`,
    activity `reading`, `laptop`, `studying` or `chilling`), the café from the
    street for `outside_seconds` (3.5), then inside: `guest` (`{ "id",
    "activity", "drink" }`, a drink id from `data/cafe.json`) comes to the
    counter, the chef takes the order, makes the drink in the close-up (at
    `close_fov`, 40; 24 is close), brings it over, they settle in, and `watch`
    seconds later a shot of the room for `room_seconds` (4). Markers
    `cafe_outside`, `cafe_inside`, `cafe_order`, `cafe_drink`, `cafe_serve`,
    `cafe_room`. See `reel9_cafe.json`.
  - `apprentice`: stage 5's apprentice and her mishaps, in order (`mishaps`:
    `[{ "id", "highlight", "pick" }]`, ids from `data/apprentice.json`): each
    is announced, the chef walks over, looks her reactions over (`highlight`,
    any of `kind`, `playful`, `straight`, `scold`), picks `pick` and reads her
    reply, filmed over the chef's shoulder (`two_shot`, true; `talk_fov` 40).
    `"stop": true` on the last leaves the reactions up for `hold` seconds, a
    question for whoever's watching. Only her mishaps show on the message
    board meanwhile. Markers `mishap_<id>`, `react_<id>`. See
    `reel10_apprentice.json`.
  - `deliver`: a co-op delivery to the regular's house. Both chefs hop in the
    cart (`cart_seconds`, 3), then the drive: the navigator's view with the
    note on the top half, the driver's on the bottom. `route` is the note
    (`[{ "way", "style", "landmark", "side" }]`: `left`/`right`, `at`, `after` or
    `before`, an id from `data/navigator.json`, the side it stands on), `presses`
    what the driver does at each crossroads (`left`, `right`, `straight` or `ok`:
    what the note means, the default), so a wrong turn can be put in. `town_seed`
    picks the town, `drive_fov` (74) the view. The doorstep fills the screen for
    `door_seconds` (7). It's the game's own drive, so changes to it show up when
    you record again. Markers `deliver_cart`, `deliver_drive`,
    `deliver_crossroads`, `deliver_wrong`, `deliver_door`. See
    `reel11_deliver.json`.
  - `prompts`: `on` true shows the "[E] ..." prompts (hidden otherwise).
  - Any of those last ones can have `hold`: seconds to wait after it.
  - `wait`: nothing happens for `seconds`.
  - `end`: stops. Has to be the last beat.

More at the top level: `stage` (1 by default) builds the restaurant at that
stage, `others` sets up more regulars like `regular`, `date` starts on that day,
`phase: "after_hours"` starts closed for the day, `music: false` mutes the
music (the game's sounds stay), `toon: false` starts with the art style off, `screen: "game"` plays it on a real 16:9 game screen with the game's own cameras and text sizes, exactly as players see it (record.sh records it at 1920x1080, and stacks a four-player one into a tall phone video), `"regular"` can take `"lines": { "farewell": "Goodnight, dear. Turn" }`: the line of that event they say (the first time), by how it starts, whatever the day (a December reel otherwise gets the Christmas goodbyes). `messages: true` shows the game's messages on their chalk board at the bottom (the rest of the HUD stays off), `makeover` picks stage 5's signature look (the first otherwise, so its picker never comes up).
A `service` beat can also have `stop_before` (a part, e.g. `seating`, to stop
there) and `keep_camera` (the reel's own shot stays on).

Tables are the stage's own spots in `data/seating.json`: at stage 1 `corner`,
`window`, `middle` and `kitchen`; stage 2 adds booths (`nook`, `bay`), the `bar`
and `back`, `aisle`, `door`; stage 3 the patio's.

## Making a finished reel (make_reel.py)

Once, from the project folder, set up its Python packages (in PowerShell or cmd):

    py -m venv tools\reels\.venv
    tools\reels\.venv\Scripts\python -m pip install -r tools\reels\requirements.txt

Then, any time:

    py tools/reels/make_reel.py big_breakfast

It records the scenario (as above, video, game sound and markers), then edits it
with ffmpeg into `recordings/<scenario>/`: `<scenario>_final.mp4` (1080x1920,
H.264 + AAC, 60 fps), `<scenario>_clean.mp4` (the same with no text) and
`<scenario>_cover.jpg` (a frame with the hook on it), keeping
the recording as `<scenario>_raw.mp4` with its markers. `--no-record` edits the
last recording again, after you change the `edit` section.

The `edit` section, in beat names (see Markers; `start` and `end` are the
recording's ends, and `+1.5` / `-0.5` moves a beat by seconds):

- `segments`: `[from, to, speed]` in order, e.g. `["cooking_started", "plated", 2]`.
- `cold_open`: `[from, to]`, one short piece shown first.
- `hold_end`: seconds the last frame stays (2.5).
- `hook`: text in a white box near the top (14% down) the whole time.
- `label`: `{ "text", "at" }`, a second box under the hook that fades in at
  that beat; `labels` is a list of them, each with `until` too, for one per
  shot. `"at": "end_card"` puts it on the end card.
- `end_card`: true adds 1.5 seconds of the logo and "Coming 2027" on cream.
- `cover`: the beat for the cover frame (the first piece's middle otherwise).
- `music`: the background track, a path from the project folder (the main
  theme, `design/sound/music/Dinner Time Main Theme.wav`, by default), or
  false for none. `music_volume` is its level (0.22). It fades in over 1 second
  and out over the last 1.5, and dips a little more whenever the game makes a
  sound, so the sound effects and dialogue stay on top. Only `_final.mp4` has
  it: `_clean.mp4` keeps just the game's sound. (The scenario's own top-level
  `"music": false` is the game's music during recording, a different thing.)

Nothing important sits in the top 10% or bottom 20% (where the app's buttons
go): while the dialogue box is up, the picture moves up 64 pixels and a soft
blur of it fills the gap below.

It warns when the result isn't 15 to 25 seconds.

### Voiceover and captions

    py tools/reels/make_reel.py big_breakfast --voiceover "C:\path\to\my voice.m4a"

(add `--no-record` to keep the last recording). Your recording (m4a, mp3 or
wav) is copied in as `voiceover.<ext>` and transcribed on this PC
(faster-whisper's small model; the first time downloads it, about 500 MB) into
`transcript.json`: every word with its start and end. It starts 0.3 s in, on
top of the mix: the game's sound and the music duck under it while you talk.
If it runs past the edit, the end holds longer (it says by how much); if it's
shorter, the edit stays as it is. Captions are burned into `_final.mp4`
(also saved as `captions.srt`): Fredoka SemiBold 80 px, cream with a dark
brown outline, the word being said in gold, 2 to 4 words at a time, about 64%
down (higher while the dialogue box is up). With captions the hook only shows
for the first 3 seconds.

Misheard a word? Fix it in `recordings/<scenario>/transcript.json`, then

    py tools/reels/make_reel.py big_breakfast --captions-only

which redoes the video from it without recording or transcribing again.

### A selfie intro (you waving)

    py tools/reels/make_reel.py reel8_cake --no-record --selfie "C:\path\to\selfie.mp4"

Film the voiceover as a selfie video, waving at the start. The reel opens on
you, filling the frame, through your first sentence ("Day 54 of building my
dream video game from scratch!"), then cuts to the game. The selfie's whole
sound is the voiceover, in sync from the first frame, and captioned as above;
the hook shows after the cut, not over your face. `"intro": 2.5` in the edit
section sets your seconds on screen instead. (`--selfie` or `--voiceover`, not
both.)

### Reels in parts

A reel can join several scenarios: `"parts": ["reel4_rude", "reel4_nice"]` in
place of beats (see `reel4_remember.json`, `reel6_realtime.json`,
`reel7_details.json`). Each part is recorded into its own
`recordings/<part>/` and cut by its own edit section (segments and labels);
the reel's own edit has the hook, end card and music. In its labels a beat is
`<part>/<beat>`, and a part's name alone is where it starts.
