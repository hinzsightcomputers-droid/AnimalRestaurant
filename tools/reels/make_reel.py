"""make_reel.py: records a reel scenario and edits it into a finished vertical video.

    python tools/reels/make_reel.py <scenario> [--selfie <video> | --voiceover <audio file> [--intro <video> --intro-at <s>]] [--captions-only] [--no-record]

Run from the project folder. It records reels/<scenario>.json with Godot's Movie
Maker (video and game audio, plus the markers file of named beats, see
scripts/reels/reel_markers.gd), then edits it with ffmpeg into
recordings/<scenario>/:
    <scenario>_raw.mp4            the whole recording, untouched (kept for re-edits)
    <scenario>_raw.markers.json   when each beat happened in it
    <scenario>_final.mp4          the finished video, 1080x1920, H.264 + AAC, 60 fps
    <scenario>_clean.mp4          the same edit with no text, for reusing footage
    <scenario>_cover.jpg          a cover frame with the hook
    transcript.json, captions.srt your voiceover's words and times, and its captions (with --voiceover)

--no-record edits the last recording again (after changing the "edit" section).

--selfie takes a selfie video of you saying the voiceover (waving hello at the
start): the reel opens on you for its first sentence ("Day 54 of building my
dream video game from scratch!"), then cuts to the game, and the whole video's
sound is the voiceover, captioned. "intro": 2.5 in the edit section sets how
long you're on screen instead (seconds).

--intro with --voiceover does the same with a video of you that has no talking in
it (at your desk, waving): the reel opens on it, from --intro-at seconds in, for
the voiceover's first sentence. The voiceover starts with it.

The edit is the scenario's "edit" section, written in beat names, not seconds:
    "edit": {
        "segments": [["cooking_started", "step_flip", 2], ["step_flip", "plated", 1], ...],
        "cold_open": ["plated", "plated+1.5"],   # optional, shown first (1x)
        "hold_end": 2.5,                         # seconds the last frame stays
        "hook": "POV: ...",                      # a box near the top the whole time
        "label": {"text": "...", "at": "line_started:Stitches"},   # a second box, from that beat
        "labels": [{"text": "...", "at": "...", "until": "..."}],  # or several, each for a while
        "end_card": true,                        # 1.5 s of the logo and "Coming 2027" at the end
        "cover": "plated",                       # the beat for the cover frame (the first piece's middle)
        "music": "design/sound/music/x.wav",     # the background track (the main theme); false for none
        "music_volume": 0.22,                    # its level under the game's sounds
        "voice_sync": [["sugar in the salt", "mishap_salt_sugar"], ...],
                                                 # the voiceover waits (a pause before that phrase)
                                                 # until the beat is on screen; never earlier
        "caption_fixes": [["seem the milk", "Steam the milk."], ...]
                                                 # misheard words, put right in the captions
    }
A label "at": "end_card" goes on the end card. Nothing important goes in the top
10% or bottom 20% of the frame: while the dialogue box is up, the picture moves
up and a soft blur of it fills the gap below.
A beat is a marker's name: "served" (the first), "served#2" (the second),
"served@last", "served:Stitches" (about Stitches), and "start" / "end" for the
recording's ends; "+1.5" or "-0.5" after it moves it by that many seconds.
Without an "edit" section the whole recording is used.

A reel can be several scenarios one after another: "parts": ["reel4_rude",
"reel4_nice"] in place of beats. Each part is recorded and cut by its own
"edit" section (its segments and labels; its hook and end card are left out),
and the reel's own "edit" has the hook, end card, music and labels for the whole;
there a beat is "<part>/<beat>" ("reel4_nice/line_started:Cheddar"), and a
part's name alone is where it starts ("reel4_nice+0.5": that far in).
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
VENV_PYTHON = HERE / ".venv" / "Scripts" / "python.exe"
FONT = HERE / "fonts" / "Fredoka-SemiBold.ttf"
EMOJI_FONT = Path(os.environ.get("WINDIR", "C:/Windows")) / "Fonts" / "seguiemj.ttf"
LOGO = ROOT / "design" / "logo" / "Final dinnertime_logo_transparent.png"
CREAM, BROWN, INK = (255, 243, 214), (59, 29, 16), (31, 26, 23)
FPS = 60
WIDTH, HEIGHT = 1080, 1920
TARGET_SECONDS = (15.0, 25.0)
SAFE_TOP, SAFE_BOTTOM = 0.10, 0.20   # of the height: nothing important in these
DIALOGUE_BOTTOM = 1570               # the dialogue box's lowest row in a 1080x1920 reel
DIALOGUE_SHIFT = DIALOGUE_BOTTOM - int(HEIGHT * (1 - SAFE_BOTTOM)) + 30   # moved up this far while it's up
HOOK_Y = 0.14                        # the hook box's middle, from the top
END_CARD_SECONDS = 1.5
MAIN_THEME = ROOT / "design" / "sound" / "music" / "Dinner Time Main Theme.wav"
MUSIC_VOLUME = 0.22                  # the music's level under the game's sounds
MUSIC_FADE_IN, MUSIC_FADE_OUT = 1.0, 1.5
VOICE_AT = 0.3                       # the voiceover starts this far in (a selfie's: at once, it's in sync)
INTRO_MIN, INTRO_MAX, INTRO_DEFAULT = 1.5, 4.5, 2.5   # the selfie intro's seconds, when it can't be read from your words
HOOK_WITH_CAPTIONS = 3.0             # with voiceover captions the hook shows only this long
CAPTION_FONT_NAME, CAPTION_SIZE, CAPTION_MARGIN = "Fredoka SemiBold", 80, 90
CAPTION_CREAM, CAPTION_GOLD, CAPTION_OUTLINE, CAPTION_OUTLINE_PX = "FFF3D6", "FFD15C", "3B1D10", 8
CAPTION_Y = 0.64                     # the captions' middle, from the top
CAPTION_Y_ABOVE_DIALOGUE = 870       # ... while the dialogue box is up (1301-1506 moved up; with choices from ~950)


# --- Setup checks ---------------------------------------------------------------------

SETUP = ("Set it up once, from the project folder (in PowerShell or cmd):\n"
         "    py -m venv tools\\reels\\.venv\n"
         "    tools\\reels\\.venv\\Scripts\\python -m pip install -r tools\\reels\\requirements.txt")


def use_venv() -> None:
    """Runs this again with the venv's Python (it has the packages), if this isn't it."""
    if Path(sys.prefix).resolve() == (HERE / ".venv").resolve():
        return
    if not VENV_PYTHON.exists():
        sys.exit("The reels' Python packages aren't installed.\n" + SETUP)
    sys.exit(subprocess.run([str(VENV_PYTHON), str(Path(__file__).resolve()), *sys.argv[1:]]).returncode)


def check_packages() -> None:
    try:
        import PIL  # noqa: F401
    except ImportError:
        sys.exit("Pillow is missing from tools/reels/.venv.\n" + SETUP)
    if not FONT.exists():
        sys.exit(f"The caption font is missing: {FONT}. It comes with the project (git checkout it).")

def find_ffmpeg() -> str:
    here = Path(os.environ.get("LOCALAPPDATA", "")) / "DinnerTimeTools" / "ffmpeg.exe"
    for candidate in (os.environ.get("FFMPEG"), str(here), shutil.which("ffmpeg")):
        if candidate and Path(candidate).exists():
            return candidate
    sys.exit("ffmpeg isn't installed. Download the 'essentials' build from https://www.gyan.dev/ffmpeg/builds/,\n"
             "unzip it and copy bin\\ffmpeg.exe to %LOCALAPPDATA%\\DinnerTimeTools\\ffmpeg.exe (or set FFMPEG to its path).")


def find_godot() -> str:
    default = Path.home() / "Desktop" / "Godot_v4.7.2-stable_win64.exe"
    for candidate in (os.environ.get("GODOT"), str(default), shutil.which("godot")):
        if candidate and Path(candidate).exists():
            return candidate
    sys.exit(f"Godot isn't at {default}. Set GODOT to the Godot .exe's path.")


# --- Recording ------------------------------------------------------------------------

def record(scenario: str, folder: Path, godot: str, ffmpeg: str) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    avi = folder / f"{scenario}_raw.avi"
    print(f"Recording {scenario} (a Godot window opens; it closes when the reel ends)...")
    godot_run = subprocess.Popen([godot, "--path", str(ROOT), "--write-movie", str(avi), "--fixed-fps", str(FPS),
                                  "res://reels/reel_player.tscn", "--", f"--scenario={scenario}"],
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    problems = []
    for line in godot_run.stdout:
        if "Reel stopped" in line or "SCRIPT ERROR" in line or "Parse Error" in line:
            problems.append(line.strip())
            print(line.rstrip())
    if godot_run.wait() != 0:
        sys.exit("The recording stopped early" + (f": {problems[0]}" if problems else " (Godot quit with an error)."))
    if not avi.exists():
        sys.exit("Godot didn't write a video. Is the scenario name right?")
    raw = folder / f"{scenario}_raw.mp4"
    run_ffmpeg(ffmpeg, ["-i", str(avi), "-vf", "scale=out_range=tv,format=yuv420p", "-c:v", "libx264", "-crf", "16", "-preset", "medium",
                        "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", str(raw)])
    avi.unlink()
    print(f"Recorded: {raw}")


# --- Markers --------------------------------------------------------------------------

class Beats:
    def __init__(self, path: Path, length: float):
        data = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {"markers": []}
        self.markers = data.get("markers", [])
        self.length = length

    def names(self) -> list[str]:
        seen = []
        for m in self.markers:
            label = m["name"] + (f":{m['who']}" if m.get("who") else "")
            if label not in seen:
                seen.append(label)
        return seen

    def time(self, ref) -> float:
        if isinstance(ref, (int, float)):
            return float(ref)
        match = re.fullmatch(r"\s*([^+\-]+?)\s*([+\-]\s*[\d.]+)?\s*", str(ref))
        if not match:
            raise SystemExit(f"Can't read the beat '{ref}'.")
        base, shift = match.group(1), float(match.group(2).replace(" ", "")) if match.group(2) else 0.0
        return max(0.0, min(self.length, self._base(base) + shift))

    def _base(self, ref: str) -> float:
        if ref == "start":
            return 0.0
        if ref == "end":
            return self.length
        nth, last = 1, False
        if "@last" in ref:
            ref, last = ref.replace("@last", ""), True
        elif "#" in ref:
            ref, number = ref.split("#", 1)
            nth = int(number)
        name, _, who = ref.partition(":")
        found = [m for m in self.markers if m["name"] == name and (not who or m.get("who", "").lower() == who.lower())]
        if not found or (not last and len(found) < nth):
            raise SystemExit(f"No beat '{ref}' in the recording. It has: {', '.join(self.names())}")
        return float((found[-1] if last else found[nth - 1])["t"])


# --- Editing --------------------------------------------------------------------------

def run_ffmpeg(ffmpeg: str, args: list[str], cwd: Path | None = None) -> None:
    result = subprocess.run([ffmpeg, "-y", "-hide_banner", "-loglevel", "error", *args], cwd=cwd)
    if result.returncode != 0:
        sys.exit("ffmpeg failed (see above).")


def probe(ffmpeg: str, video: Path) -> tuple[float, bool]:
    """(length in seconds, has an audio track)"""
    out = subprocess.run([ffmpeg, "-hide_banner", "-i", str(video)], capture_output=True, text=True).stderr
    duration = re.search(r"Duration: (\d+):(\d+):([\d.]+)", out)
    seconds = int(duration.group(1)) * 3600 + int(duration.group(2)) * 60 + float(duration.group(3)) if duration else 0.0
    return seconds, "Audio:" in out


def atempo(speed: float) -> str:
    """atempo takes 0.5..2 at a time: chain it for more."""
    parts = []
    while speed > 2.0:
        parts.append("atempo=2.0")
        speed /= 2.0
    while speed < 0.5:
        parts.append("atempo=0.5")
        speed /= 0.5
    parts.append(f"atempo={speed:.4f}")
    return ",".join(parts)


class Timeline:
    """What every edit has: its length, the hold at the end, the end card, a selfie intro in front."""
    data: dict
    cut_length: float
    hold: float
    length: float
    total: float
    end_card: bool
    lead: float = 0.0   # the selfie intro's seconds, before the game

    def add_intro(self, seconds: float) -> None:
        self.lead = seconds
        self.cut_length += seconds
        self.length += seconds
        self.total += seconds

    def extend_hold(self, seconds: float) -> None:
        self.hold += seconds
        self.length += seconds
        self.total += seconds


class Edit(Timeline):
    """The scenario's edit, in seconds: the pieces (from, to, speed) in order, and when things show."""

    def __init__(self, scenario_data: dict, beats: Beats):
        self.data = scenario_data.get("edit", {})
        self.beats = beats
        self.pieces: list[tuple[float, float, float]] = []
        self.cold_open = bool(self.data.get("cold_open"))
        if self.cold_open:
            cold = self.data["cold_open"]
            self.pieces.append((beats.time(cold[0]), beats.time(cold[1]), float(cold[2]) if len(cold) > 2 else 1.0))
        for segment in self.data.get("segments", [["start", "end", 1]]):
            self.pieces.append((beats.time(segment[0]), beats.time(segment[1]), float(segment[2]) if len(segment) > 2 else 1.0))
        for start, end, _speed in self.pieces:
            if end - start < 0.05:
                raise SystemExit(f"A segment is empty ({start:.2f}s to {end:.2f}s): check its beats' order.")
        self.hold = float(self.data.get("hold_end", 2.5))
        self.cut_length = sum((end - start) / speed for start, end, speed in self.pieces)
        self.length = self.cut_length + self.hold   # the edit, before the end card
        self.end_card = bool(self.data.get("end_card"))
        self.total = self.length + (END_CARD_SECONDS if self.end_card else 0.0)

    def as_part(self) -> "Edit":
        """For a reel of parts: no hold or end card of its own."""
        self.hold, self.length, self.end_card = 0.0, self.cut_length, False
        self.total = self.length
        return self

    def dialogue_out(self) -> list[tuple[float, float]]:
        """When the dialogue box is on screen, in the edit's seconds."""
        spans, offset = [], self.lead
        for start, end, speed in self.pieces:
            for a, b in self.dialogue_up():
                if a < end and b > start:
                    spans.append((offset + (max(a, start) - start) / speed, offset + (min(b, end) - start) / speed))
            offset += (end - start) / speed
        if spans and spans[-1][1] >= self.cut_length - 0.05:
            spans.append((self.cut_length, self.length))   # Still up through the hold.
        return spans

    def out_time(self, ref) -> float:
        """Where a beat lands in the edit (the first piece that shows it; else the next piece's start)."""
        if ref in ("end", "end_card"):
            return self.length
        t = self.beats.time(ref)
        offsets, offset = [], self.lead
        for start, end, speed in self.pieces:
            offsets.append(offset)
            offset += (end - start) / speed
        order = list(range(1 if self.cold_open else 0, len(self.pieces))) + ([0] if self.cold_open else [])
        for i in order:
            start, end, speed = self.pieces[i]
            if start <= t <= end:
                return offsets[i] + (t - start) / speed
        for i in order:
            if self.pieces[i][0] >= t:
                return offsets[i]
        return self.length

    def labels(self) -> list[dict]:
        found = list(self.data.get("labels", []))
        if self.data.get("label"):
            found.insert(0, self.data["label"])
        return found

    def dialogue_up(self) -> list[tuple[float, float]]:
        """When the dialogue box is on screen, in recording seconds."""
        spans, opened, mishap = [], None, False
        markers = self.beats.markers
        for i, m in enumerate(markers):
            if m["name"].startswith("mishap_"):
                mishap = True
            if m["name"] in ("line_started", "beat_choices") and opened is None:
                opened = float(m["t"])
            elif m["name"] == "line_finished" and opened is not None:
                close = float(m["t"]) + 3.0
                if mishap:   # The apprentice's choices stay up till you pick (or, unpicked, till the beat ends).
                    nxt = next((n for n in markers[i + 1:] if n["name"].startswith(("react_", "beat_"))), None)
                    close = max(close, float(nxt["t"]) if nxt else self.beats.length)
                    mishap = False
                spans.append((opened, close))
                opened = None
        if opened is not None:
            spans.append((opened, self.beats.length))
        return spans

    def shifted(self, piece) -> bool:
        start, end, _ = piece
        return any(a < end and b > start for a, b in self.dialogue_up())


class Joined(Timeline):
    """A reel of parts: each part's cut edit, one after another, then the reel's hold and end card."""

    def __init__(self, scenario_data: dict, parts: list[tuple[str, Edit]]):
        self.data = scenario_data.get("edit", {})
        self.parts = parts
        self.offsets, t = {}, 0.0
        for name, part in parts:
            self.offsets[name] = t
            t += part.length
        self.pieces = parts[0][1].pieces   # (the cover's default: the first piece's middle)
        self.hold = float(self.data.get("hold_end", 2.5))
        self.cut_length = t
        self.length = t + self.hold
        self.end_card = bool(self.data.get("end_card"))
        self.total = self.length + (END_CARD_SECONDS if self.end_card else 0.0)

    def _part(self, name: str) -> Edit:
        for part_name, part in self.parts:
            if part_name == name:
                return part
        raise SystemExit(f"No part '{name}' in this reel (its parts: {', '.join(n for n, _ in self.parts)}).")

    def out_time(self, ref) -> float:
        if ref in ("end", "end_card"):
            return self.length
        name, _, beat = str(ref).partition("/")
        shift = 0.0
        moved = re.fullmatch(r"(.+?)\s*([+\-]\s*[\d.]+)", name) if not beat else None
        if moved:   # "<part>+1.5": that far into the part
            name, shift = moved.group(1), float(moved.group(2).replace(" ", ""))
        part = self._part(name.strip())
        return self.lead + self.offsets[name.strip()] + (part.out_time(beat.strip()) if beat else shift)

    def dialogue_out(self) -> list[tuple[float, float]]:
        spans = []
        for name, part in self.parts:
            spans += [(self.lead + self.offsets[name] + a, self.lead + self.offsets[name] + b) for a, b in part.dialogue_out()]
        if spans and spans[-1][1] >= self.cut_length - 0.05:
            spans.append((self.cut_length, self.length))
        return spans

    def labels(self) -> list[dict]:
        found = list(self.data.get("labels", []))
        if self.data.get("label"):
            found.insert(0, self.data["label"])
        for name, part in self.parts:
            for label in part.labels():
                moved = dict(label, at=f"{name}/{label['at']}")
                if label.get("until"):
                    moved["until"] = f"{name}/{label['until']}"
                found.append(moved)
        return found


def join(ffmpeg: str, parts: list[Path], edit: Joined, has_audio: bool, out: Path) -> None:
    """The parts' cut videos one after another, the last frame held."""
    args, streams = [], ""
    for n, part in enumerate(parts):
        args += ["-i", str(part)]
        streams += f"[{n}:v]" + (f"[{n}:a]" if has_audio else "")
    chains = [f"{streams}concat=n={len(parts)}:v=1:a={1 if has_audio else 0}[vc]" + ("[ac]" if has_audio else ""),
              f"[vc]tpad=stop_mode=clone:stop_duration={edit.hold:.3f},format=yuv420p[v]"]
    length = edit.length - edit.lead
    if has_audio:
        chains.append(f"[ac]apad=whole_dur={length:.3f}[a]")
    args += ["-filter_complex", ";".join(chains), "-map", "[v]"] + (["-map", "[a]"] if has_audio else [])
    run_ffmpeg(ffmpeg, args + encode_args(length, has_audio) + [str(out)])


def cut(ffmpeg: str, raw: Path, edit: Edit, has_audio: bool, out: Path) -> None:
    """The clean edit: the pieces, each at its speed, joined, the last frame held. While the dialogue box
    is up, the picture moves up out of the bottom safe zone, a blur of it filling the gap."""
    chains = []
    for i, piece in enumerate(edit.pieces):
        start, end, speed = piece
        chain = (f"[0:v]trim=start={start:.3f}:end={end:.3f},setpts=(PTS-STARTPTS)/{speed},fps={FPS},"
                 f"scale={WIDTH}:{HEIGHT}:force_original_aspect_ratio=decrease,pad={WIDTH}:{HEIGHT}:(ow-iw)/2:(oh-ih)/2,setsar=1")
        if edit.shifted(piece):
            chains.append(chain + f",split[p{i}][q{i}]")
            chains.append(f"[q{i}]boxblur=28:2,eq=brightness=-0.03[b{i}]")
            chains.append(f"[b{i}][p{i}]overlay=0:-{DIALOGUE_SHIFT}[v{i}]")
        else:
            chains.append(chain + f"[v{i}]")
        if has_audio:
            chains.append(f"[0:a]atrim=start={start:.3f}:end={end:.3f},asetpts=PTS-STARTPTS,{atempo(speed)}[a{i}]")
    inputs = "".join(f"[v{i}]" + (f"[a{i}]" if has_audio else "") for i in range(len(edit.pieces)))
    chains.append(f"{inputs}concat=n={len(edit.pieces)}:v=1:a={1 if has_audio else 0}[vc]" + ("[ac]" if has_audio else ""))
    chains.append(f"[vc]tpad=stop_mode=clone:stop_duration={edit.hold:.3f},scale=out_range=tv,format=yuv420p[v]")
    length = edit.length - edit.lead   # (the game's part: the selfie goes in front after)
    if has_audio:
        chains.append(f"[ac]apad=whole_dur={length:.3f}[a]")
    args = ["-i", str(raw), "-filter_complex", ";".join(chains), "-map", "[v]"]
    if has_audio:
        args += ["-map", "[a]"]
    run_ffmpeg(ffmpeg, args + encode_args(length, has_audio) + [str(out)])


def intro_seconds(edit: Timeline, words: list[dict]) -> float:
    """How long the selfie shows: the edit's "intro", else through your first sentence."""
    if edit.data.get("intro"):
        return float(edit.data["intro"])
    for word in words:
        if word["word"][-1:] in ".!?":
            return min(INTRO_MAX, max(INTRO_MIN, word["end"] + 0.25))
    return INTRO_DEFAULT


def put_intro(ffmpeg: str, selfie: Path, seconds: float, game: Path, has_audio: bool, out: Path,
              start: float = 0.0) -> None:
    """The selfie from start (filling the frame, its own sound left out: that's the voiceover track), then the game."""
    chains = [f"[0:v]trim={start:.3f}:{start + seconds:.3f},setpts=PTS-STARTPTS,fps={FPS},"
              f"scale={WIDTH}:{HEIGHT}:force_original_aspect_ratio=increase,crop={WIDTH}:{HEIGHT},setsar=1,"
              f"scale=out_range=tv,format=yuv420p[iv]",
              "[1:v]setsar=1,format=yuv420p[gv]"]
    if has_audio:
        chains.append(f"anullsrc=r=48000:cl=stereo,atrim=0:{seconds:.3f}[ia]")
        chains.append("[1:a]aresample=48000,aformat=channel_layouts=stereo[ga]")
        chains.append("[iv][ia][gv][ga]concat=n=2:v=1:a=1[v][a]")
    else:
        chains.append("[iv][gv]concat=n=2:v=1:a=0[v]")
    args = ["-i", str(selfie), "-i", str(game), "-filter_complex", ";".join(chains), "-map", "[v]"]
    if has_audio:
        args += ["-map", "[a]"]
    length, _ = probe(ffmpeg, game)
    run_ffmpeg(ffmpeg, args + encode_args(seconds + length, has_audio) + [str(out)])


def encode_args(length: float, has_audio: bool) -> list[str]:
    audio = ["-c:a", "aac", "-b:a", "192k", "-ar", "48000"] if has_audio else []
    return audio + ["-c:v", "libx264", "-crf", "18", "-preset", "medium", "-pix_fmt", "yuv420p", "-r", str(FPS),
                    "-movflags", "+faststart", "-t", f"{length:.3f}"]


# --- Text -----------------------------------------------------------------------------

_FONT_CHARS: set[int] | None = None


def _in_font(char: str) -> bool:
    global _FONT_CHARS
    if _FONT_CHARS is None:
        from fontTools.ttLib import TTFont
        _FONT_CHARS = set(TTFont(str(FONT))["cmap"].getBestCmap())
    return ord(char) in _FONT_CHARS or char in " \n"


def _runs(text: str) -> list[tuple[str, bool]]:
    """The text in runs of (characters, is emoji): emoji come from Windows' emoji font."""
    runs: list[tuple[str, bool]] = []
    for char in text.replace("\ufe0f", ""):
        emoji = not _in_font(char)
        if runs and runs[-1][1] == emoji:
            runs[-1] = (runs[-1][0] + char, emoji)
        else:
            runs.append((char, emoji))
    return runs


def _fonts(size: int):
    from PIL import ImageFont
    emoji = ImageFont.truetype(str(EMOJI_FONT), size) if EMOJI_FONT.exists() else None
    return ImageFont.truetype(str(FONT), size), emoji


def _width(text: str, fonts) -> float:
    font, emoji = fonts
    return sum((emoji if is_emoji and emoji else font).getlength(run) for run, is_emoji in _runs(text))


def _draw_line(draw, x: float, y: float, text: str, fonts, fill) -> None:
    font, emoji = fonts
    for run, is_emoji in _runs(text):
        use = emoji if is_emoji and emoji else font
        if is_emoji and emoji:
            draw.text((x, y + font.size * 0.08), run, font=use, embedded_color=True)
        else:
            draw.text((x, y), run, font=use, fill=fill)
        x += use.getlength(run)


def _wrap(text: str, fonts, max_width: float) -> list[str]:
    lines: list[str] = []
    for paragraph in text.split("\n"):
        line = ""
        for word in paragraph.split(" "):
            attempt = f"{line} {word}".strip()
            if line and _width(attempt, fonts) > max_width:
                lines.append(line)
                line = word
            else:
                line = attempt
        lines.append(line)
    return lines


def text_box(text: str, size: int = 54, max_width: int = 880):
    """Instagram's own text style: dark words on white, a rounded box behind each line."""
    from PIL import Image, ImageDraw
    fonts = _fonts(size)
    lines = _wrap(text, fonts, max_width)
    pad_x, pad_y, radius = 30, 14, 24
    line_h = int(size * 1.28)
    widths = [_width(line, fonts) for line in lines]
    box_w = int(max(widths) + pad_x * 2)
    box_h = line_h * len(lines) + pad_y * 2
    image = Image.new("RGBA", (box_w + 8, box_h + 8), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    for i, w in enumerate(widths):
        left = (box_w - (w + pad_x * 2)) / 2 + 4
        top = 4 + i * line_h + (0 if i == 0 else pad_y)
        bottom = 4 + (i + 1) * line_h + pad_y * (2 if i == len(lines) - 1 else 1)
        draw.rounded_rectangle((left, top, left + w + pad_x * 2, bottom), radius, fill=(255, 255, 255, 255))
    for i, (line, w) in enumerate(zip(lines, widths)):
        _draw_line(draw, (box_w - w) / 2 + 4, 4 + pad_y + i * line_h + (line_h - size) * 0.3, line, fonts, INK)
    return image


def end_card_image(label: str | None):
    from PIL import Image, ImageDraw
    card = Image.new("RGBA", (WIDTH, HEIGHT), CREAM + (255,))
    if LOGO.exists():
        logo = Image.open(LOGO).convert("RGBA")
        logo.thumbnail((840, 700))
        card.alpha_composite(logo, ((WIDTH - logo.width) // 2, int(HEIGHT * 0.40) - logo.height // 2))
    fonts = _fonts(96)
    draw = ImageDraw.Draw(card)
    words = "Coming 2027"
    _draw_line(draw, (WIDTH - _width(words, fonts)) / 2, int(HEIGHT * 0.59), words, fonts, BROWN)
    if label:
        box = text_box(label, 50)
        card.alpha_composite(box, ((WIDTH - box.width) // 2, int(HEIGHT * 0.68)))
    return card


# --- The finished video ---------------------------------------------------------------

def finish(ffmpeg: str, clean: Path, edit: Timeline, has_audio: bool, work: Path, out: Path,
           voice: Path | None = None, captions: Path | None = None, voice_at: float = VOICE_AT) -> list[tuple[str, float, float]]:
    """The clean edit with the hook and labels over it, then the end card. Returns what shows when."""
    work.mkdir(exist_ok=True)
    inputs = ["-i", str(clean)]
    chains, last, shown = [], "0:v", []
    hook_bottom = int(HEIGHT * SAFE_TOP)
    hook = edit.data.get("hook")
    if hook:
        box = text_box(hook)
        top = max(int(HEIGHT * SAFE_TOP), int(HEIGHT * HOOK_Y - box.height / 2))
        hook_bottom = top + box.height
        box.save(work / "hook.png")
        inputs += ["-loop", "1", "-i", str(work / "hook.png")]
        since = edit.lead   # (not over your face)
        until = edit.length if captions is None else min(since + HOOK_WITH_CAPTIONS, edit.length)
        chains.append(f"[{last}][1:v]overlay=(W-w)/2:{top}:enable='between(t,{since:.3f},{until:.3f})'[h]")
        last = "h"
        shown.append(("hook", since, until))
    end_label = None
    for n, label in enumerate(edit.labels()):
        if label.get("at") == "end_card":
            end_label = label["text"]
            continue
        start = edit.out_time(label["at"])
        stop = edit.out_time(label["until"]) if label.get("until") else edit.length
        if stop <= start:
            stop = edit.length
        box = text_box(label["text"], 50)
        box.save(work / f"label{n}.png")
        index = sum(1 for a in inputs if a == "-i")
        inputs += ["-loop", "1", "-i", str(work / f"label{n}.png")]
        fade = min(0.3, (stop - start) / 3)
        chains.append(f"[{index}:v]format=rgba,fade=t=in:st={start:.3f}:d={fade:.3f}:alpha=1,"
                      f"fade=t=out:st={stop - fade:.3f}:d={fade:.3f}:alpha=1[l{n}]")
        chains.append(f"[{last}][l{n}]overlay=(W-w)/2:{hook_bottom + 22}:enable='between(t,{start:.3f},{stop:.3f})'[o{n}]")
        last = f"o{n}"
        shown.append((label["text"], start, stop))
    if captions:
        fonts = os.path.relpath(FONT.parent, captions.parent).replace("\\", "/")
        chains.append(f"[{last}]subtitles=filename={captions.name}:fontsdir={fonts}[cap]")
        last = "cap"
        shown.append(("captions", 0.0, edit.length))
    chains.append(f"[{last}]format=yuv420p,setsar=1[main]")
    if edit.end_card:
        end_card_image(end_label).convert("RGB").save(work / "end_card.png")
        index = sum(1 for a in inputs if a == "-i")
        inputs += ["-loop", "1", "-t", f"{END_CARD_SECONDS}", "-i", str(work / "end_card.png")]
        chains.append(f"[{index}:v]fps={FPS},scale={WIDTH}:{HEIGHT},setsar=1,format=yuv420p,"
                      f"fade=t=in:st=0:d=0.25:color=0x{bytes(CREAM).hex()}[card]")
        chains.append("[main][card]concat=n=2:v=1:a=0[v]")
        shown.append(("end card" + (f" + {end_label}" if end_label else ""), edit.length, edit.total))
    else:
        chains.append("[main]null[v]")
    music = music_track(edit)
    if music:
        index = sum(1 for a in inputs if a == "-i")
        inputs += ["-stream_loop", "-1", "-i", str(music)]
        shown.append((f"music: {music.name}", 0.0, edit.total))
    music_input = index if music else None
    voice_input = None
    if voice:
        voice_input = sum(1 for a in inputs if a == "-i")
        inputs += ["-i", str(voice)]
        shown.append(("voiceover", voice_at, edit.total))
    audio = mix(edit, has_audio, music_input, voice_input, voice_at)
    if audio:
        chains += audio
    args = inputs + ["-filter_complex", ";".join(chains), "-map", "[v]"]
    if audio:
        args += ["-map", "[a]"]
    run_ffmpeg(ffmpeg, args + encode_args(edit.total, bool(audio)) + [str(out)], cwd=captions.parent if captions else None)
    return shown


def music_track(edit: Timeline) -> Path | None:
    choice = edit.data.get("music", True)
    if choice is False:
        return None
    track = MAIN_THEME if choice is True else ROOT / choice
    if not track.exists():
        print(f"WARNING: no music at {track}, so none.")
        return None
    return track


def mix(edit: Timeline, has_audio: bool, music_input: int | None, voice_input: int | None = None,
        voice_at: float = VOICE_AT) -> list[str]:
    """The finished video's sound: your voiceover on top (game and music ducked under it while you talk),
    then the game's (sound effects, lines), the music low under it, dipping a little more whenever the
    game makes a sound, fading in at the start and out at the end."""
    total = edit.total
    chains = bed(edit, has_audio, music_input)
    if voice_input is None:
        return chains
    delay = max(1, int(voice_at * 1000))
    voice = (f"[{voice_input}:a]aresample=48000,aformat=channel_layouts=stereo,highpass=f=80,"
             f"loudnorm=I=-16:TP=-1.5:LRA=11,aresample=48000,adelay={delay}|{delay},apad=whole_dur={total:.3f},atrim=0:{total:.3f}")
    if not chains:
        return [voice + ",alimiter=limit=0.95[a]"]
    chains[-1] = chains[-1].replace("[a]", "[bed]")
    chains.append(voice + ",asplit=2[voice][vkey]")
    chains.append("[bed][vkey]sidechaincompress=threshold=0.015:ratio=8:attack=20:release=450:makeup=1[ducked]")
    chains.append("[ducked][voice]amix=inputs=2:normalize=0:duration=first,alimiter=limit=0.95[a]")
    return chains


def bed(edit: Timeline, has_audio: bool, music_input: int | None) -> list[str]:
    """The game's sound and the music, ending in [a]."""
    total = edit.total
    if music_input is None:
        return [f"[0:a]apad=whole_dur={total:.3f},atrim=0:{total:.3f}[a]"] if has_audio else []
    chains = []
    if has_audio:
        chains.append(f"[0:a]apad=whole_dur={total:.3f},atrim=0:{total:.3f},asplit=2[game][key]")
    volume = float(edit.data.get("music_volume", MUSIC_VOLUME))
    chains.append(f"[{music_input}:a]atrim=0:{total:.3f},asetpts=PTS-STARTPTS,aresample=48000,"
                  f"aformat=channel_layouts=stereo,volume={volume:.3f},"
                  f"afade=t=in:st=0:d={MUSIC_FADE_IN},afade=t=out:st={max(0.0, total - MUSIC_FADE_OUT):.3f}:d={MUSIC_FADE_OUT}[music]")
    if not has_audio:
        chains.append("[music]anull[a]")
        return chains
    chains.append("[key]aresample=48000,aformat=channel_layouts=stereo[keyed]")
    chains.append("[music][keyed]sidechaincompress=threshold=0.04:ratio=3:attack=15:release=350[under]")
    chains.append("[game]aresample=48000,aformat=channel_layouts=stereo[top]")
    chains.append("[top][under]amix=inputs=2:normalize=0:duration=first,alimiter=limit=0.95[a]")
    return chains


def cover(ffmpeg: str, clean: Path, edit: Timeline, work: Path, out: Path) -> float:
    """A frame of the clean edit (at the "cover" beat; else the first piece's middle) with the hook on it."""
    from PIL import Image
    start, end, speed = edit.pieces[0]
    at = edit.out_time(edit.data["cover"]) if edit.data.get("cover") else edit.lead + (end - start) / speed / 2
    at = min(at, edit.length - 0.05)
    frame = work / "cover_frame.png"
    run_ffmpeg(ffmpeg, ["-ss", f"{at:.3f}", "-i", str(clean), "-frames:v", "1", str(frame)])
    picture = Image.open(frame).convert("RGBA")
    if edit.data.get("hook"):
        box = text_box(edit.data["hook"])
        picture.alpha_composite(box, ((WIDTH - box.width) // 2, max(int(HEIGHT * SAFE_TOP), int(HEIGHT * HOOK_Y - box.height / 2))))
    picture.convert("RGB").save(out, quality=92)
    return at


# --- Voiceover and captions -----------------------------------------------------------

def transcribe(ffmpeg: str, voice: Path, out: Path) -> dict:
    """Your voiceover, word by word with times (faster-whisper's small model, on the CPU)."""
    os.environ.setdefault("HF_HUB_DISABLE_SYMLINKS_WARNING", "1")
    try:
        import numpy
        from faster_whisper import WhisperModel
    except ImportError:
        sys.exit("faster-whisper is missing from tools/reels/.venv.\n" + SETUP)
    print("Transcribing the voiceover (the first time downloads the model, about 500 MB)...")
    model = WhisperModel("small", device="cpu", compute_type="int8")
    # Decoded here (16 kHz mono) rather than by faster-whisper, whose reader trips on newer PyAV.
    pcm = subprocess.run([ffmpeg, "-hide_banner", "-loglevel", "error", "-i", str(voice), "-f", "f32le", "-ac", "1",
                          "-ar", "16000", "-"], capture_output=True, check=True).stdout
    segments, info = model.transcribe(numpy.frombuffer(pcm, dtype=numpy.float32), word_timestamps=True, vad_filter=True)
    words = [{"word": w.word.strip(), "start": round(w.start, 3), "end": round(w.end, 3)}
             for segment in segments for w in (segment.words or []) if w.word.strip()]
    transcript = {"voiceover": voice.name, "language": info.language, "words": words}
    out.write_text(json.dumps(transcript, indent=1, ensure_ascii=False), encoding="utf-8")
    print(f"  {len(words)} words: {' '.join(w['word'] for w in words)}")
    return transcript


def _plain(word: str) -> str:
    return re.sub(r"[^\w']", "", word.lower())


def _find(words: list[dict], phrase: str, after: int = 0) -> int | None:
    wanted = [_plain(w) for w in phrase.split() if _plain(w)]
    have = [_plain(w["word"]) for w in words]
    for i in range(after, len(words) - len(wanted) + 1):
        if have[i:i + len(wanted)] == wanted:
            return i
    return None


def fix_words(words: list[dict], fixes: list) -> list[dict]:
    """The edit's "caption_fixes": each misheard phrase swapped for what was said (its words share the time)."""
    words = [dict(w) for w in words]
    for old, new in fixes or []:
        i = _find(words, old)
        if i is None:
            continue   # (Already fixed, or heard right this time.)
        count = len([w for w in old.split() if _plain(w)])
        start, end, new_words = words[i]["start"], words[i + count - 1]["end"], new.split()
        if len(new_words) == count:
            replaced = [dict(words[i + k], word=w) for k, w in enumerate(new_words)]
        else:
            step = (end - start) / len(new_words)
            replaced = [{"word": w, "start": round(start + k * step, 2), "end": round(start + (k + 1) * step, 2)}
                        for k, w in enumerate(new_words)]
        words[i:i + count] = replaced
    return words


def sync_voice(ffmpeg: str, voice: Path, words: list[dict], edit: Timeline, syncs: list, voice_at: float,
               out: Path) -> tuple[Path, list[dict]]:
    """The edit's "voice_sync": a pause goes in before each phrase so it starts as its beat shows (never earlier).
    Returns the voiceover with the pauses and its words' new times."""
    import numpy as np
    words = [dict(w) for w in words]
    gaps, after = [], 0   # (where in the voiceover, seconds of silence)
    for phrase, beat in syncs or []:
        i = _find(words, phrase, after)
        if i is None:
            print(f"  voice_sync: no '{phrase}' in the voiceover (see transcript.json); left as it is.")
            continue
        after = i + 1
        wait = edit.out_time(beat) - (voice_at + words[i]["start"])
        if wait < 0.05:
            continue
        cut_at = (words[i - 1]["end"] + words[i]["start"]) / 2 if i else max(0.0, words[i]["start"] - 0.05)
        shifted = sum(g for _, g in gaps)
        gaps.append((cut_at - shifted, wait))   # (in the original voiceover's seconds)
        for w in words[i:]:
            w["start"], w["end"] = round(w["start"] + wait, 2), round(w["end"] + wait, 2)
        print(f"  '{phrase}' waits {wait:.1f} s for {beat}")
    if not gaps:
        return voice, words
    rate = 48000
    pcm = subprocess.run([ffmpeg, "-hide_banner", "-loglevel", "error", "-i", str(voice), "-vn", "-f", "f32le", "-ac", "2",
                          "-ar", str(rate), "-"], capture_output=True, check=True).stdout
    audio = np.frombuffer(pcm, np.float32).reshape(-1, 2)
    pieces, last = [], 0
    for at, wait in gaps:
        cut = min(len(audio), int(at * rate))
        pieces += [audio[last:cut], np.zeros((int(wait * rate), 2), np.float32)]
        last = cut
    pieces.append(audio[last:])
    subprocess.run([ffmpeg, "-y", "-hide_banner", "-loglevel", "error", "-f", "f32le", "-ac", "2", "-ar", str(rate),
                    "-i", "-", "-c:a", "pcm_s16le", str(out)], input=np.concatenate(pieces).tobytes(), check=True)
    return out, words


def caption_groups(words: list[dict]) -> list[list[dict]]:
    """2 to 4 words a caption, breaking at pauses and the ends of sentences."""
    groups: list[list[dict]] = []
    for word in words:
        group = groups[-1] if groups else None
        if group:
            gap = word["start"] - group[-1]["end"]
            sentence_end = group[-1]["word"][-1:] in ".?!,;:…"
            if len(group) < 4 and not (len(group) >= 2 and (gap >= 0.3 or sentence_end)) and gap < 0.7:
                group.append(word)
                continue
        groups.append([word])
    # A lone word left at the end joins the caption before it, when that has room.
    if len(groups) > 1 and len(groups[-1]) == 1 and len(groups[-2]) < 4 and groups[-1][0]["start"] - groups[-2][-1]["end"] < 0.7:
        groups[-2] += groups.pop()
    return groups


def _ass_time(t: float) -> str:
    cs = max(0, int(round(t * 100)))
    return f"{cs // 360000}:{cs // 6000 % 60:02d}:{cs // 100 % 60:02d}.{cs % 100:02d}"


def _srt_time(t: float) -> str:
    ms = max(0, int(round(t * 1000)))
    return f"{ms // 3600000:02d}:{ms // 60000 % 60:02d}:{ms // 1000 % 60:02d},{ms % 1000:03d}"


def _bgr(rgb: str) -> str:
    return f"&H00{rgb[4:6]}{rgb[2:4]}{rgb[0:2]}&".upper()


def write_captions(transcript: dict, at: float, edit: Timeline, ass: Path, srt: Path) -> int:
    """The captions as an ASS file (burned in by libass: the spoken word in gold) and an SRT."""
    groups = caption_groups(transcript["words"])
    dialogue = edit.dialogue_out()
    events, srt_lines = [], []
    for n, group in enumerate(groups):
        start = group[0]["start"] + at
        end = group[-1]["end"] + at + 0.5
        if n + 1 < len(groups):
            end = min(end, groups[n + 1][0]["start"] + at)
        end = min(end, edit.length)
        if end <= start:
            continue
        up = any(a < end and b > start for a, b in dialogue)
        y = CAPTION_Y_ABOVE_DIALOGUE if up else int(HEIGHT * CAPTION_Y)
        texts = [w["word"].replace("{", "(").replace("}", ")").replace("\\", "/") for w in group]
        for i, word in enumerate(group):
            word_start = start if i == 0 else word["start"] + at
            word_end = end if i + 1 == len(group) else group[i + 1]["start"] + at
            if word_end <= word_start:
                continue
            line = " ".join((f"{{\\c{_bgr(CAPTION_GOLD)}}}{t}{{\\c{_bgr(CAPTION_CREAM)}}}" if j == i else t)
                            for j, t in enumerate(texts))
            events.append(f"Dialogue: 0,{_ass_time(word_start)},{_ass_time(word_end)},Caption,,0,0,0,,"
                          f"{{\\an5\\pos({WIDTH // 2},{y})}}{line}")
        srt_lines.append(f"{len(srt_lines) + 1}\n{_srt_time(start)} --> {_srt_time(end)}\n{' '.join(texts)}\n")
    ass.write_text("\n".join([
        "[Script Info]", "ScriptType: v4.00+", f"PlayResX: {WIDTH}", f"PlayResY: {HEIGHT}",
        "WrapStyle: 0", "ScaledBorderAndShadow: yes", "",
        "[V4+ Styles]",
        "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, "
        "Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, "
        "MarginR, MarginV, Encoding",
        f"Style: Caption,{CAPTION_FONT_NAME},{CAPTION_SIZE},{_bgr(CAPTION_CREAM)},{_bgr(CAPTION_CREAM)},"
        f"{_bgr(CAPTION_OUTLINE)},&H8C000000&,0,0,0,0,100,100,0,0,1,{CAPTION_OUTLINE_PX},5,5,{CAPTION_MARGIN},{CAPTION_MARGIN},0,1",
        "", "[Events]", "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text",
        *events, ""]), encoding="utf-8-sig")
    srt.write_text("\n".join(srt_lines), encoding="utf-8")
    return len(srt_lines)


# --- Main -----------------------------------------------------------------------------

def main() -> None:
    use_venv()
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # (Hooks and labels can have emoji.)
    parser = argparse.ArgumentParser(description="Record and edit a Dinner Time reel.")
    parser.add_argument("scenario", help="a scenario in reels/, without .json")
    parser.add_argument("--voiceover", help="your voiceover (m4a, mp3 or wav): transcribed, mixed in and captioned")
    parser.add_argument("--selfie", help="a selfie video of you saying the voiceover: its start opens the reel, its sound is the voiceover")
    parser.add_argument("--intro", help="with --voiceover: a video of you (no talking) that opens the reel")
    parser.add_argument("--intro-at", type=float, default=0.0, help="where in --intro to start (seconds)")
    parser.add_argument("--captions-only", action="store_true",
                        help="redo the captions from transcript.json (fix a misheard word there first), no recording")
    parser.add_argument("--no-record", action="store_true", help="edit the last recording again")
    args = parser.parse_args()
    if args.selfie and args.voiceover:
        sys.exit("Give --selfie or --voiceover, not both (the selfie's sound is the voiceover).")
    if args.intro and not args.voiceover:
        sys.exit("--intro goes with --voiceover.")
    check_packages()

    scenario_file = ROOT / "reels" / f"{args.scenario}.json"
    if not scenario_file.exists():
        sys.exit(f"No scenario at {scenario_file}.")
    scenario_data = json.loads(scenario_file.read_text(encoding="utf-8"))
    ffmpeg = find_ffmpeg()
    folder = ROOT / "recordings" / args.scenario
    raw = folder / f"{args.scenario}_raw.mp4"
    transcript_path = folder / "transcript.json"
    voice, selfie, intro, intro_at = None, False, None, 0.0
    if args.captions_only:
        args.no_record = True
        if not transcript_path.exists():
            sys.exit(f"No {transcript_path} yet: run it with --voiceover first.")
        transcript = json.loads(transcript_path.read_text(encoding="utf-8"))
        voice = folder / transcript["voiceover"]
        selfie = bool(transcript.get("selfie"))
        if transcript.get("intro"):
            intro, intro_at = folder / transcript["intro"], float(transcript.get("intro_at", 0.0))
        if not voice.exists():
            sys.exit(f"The voiceover {voice} is gone: run it with --voiceover again.")
    elif args.voiceover or args.selfie:
        selfie = bool(args.selfie)
        source = Path(args.selfie or args.voiceover).expanduser().resolve()
        if not source.exists():
            sys.exit(f"No {'selfie' if selfie else 'voiceover'} at {source}.")
        folder.mkdir(parents=True, exist_ok=True)
        voice = folder / f"{'selfie' if selfie else 'voiceover'}{source.suffix.lower()}"
        if source != voice:
            shutil.copyfile(source, voice)
        if args.intro:
            source = Path(args.intro).expanduser().resolve()
            if not source.exists():
                sys.exit(f"No intro video at {source}.")
            intro, intro_at = folder / f"intro{source.suffix.lower()}", args.intro_at
            if source != intro:
                shutil.copyfile(source, intro)
    names = scenario_data.get("parts") or [args.scenario]
    raws, edits, has_audio = [], [], True
    for name in names:
        part_folder = ROOT / "recordings" / name
        part_raw = part_folder / f"{name}_raw.mp4"
        part_file = ROOT / "reels" / f"{name}.json"
        if not part_file.exists():
            sys.exit(f"No scenario at {part_file}.")
        if not args.no_record:
            record(name, part_folder, find_godot(), ffmpeg)
        elif not part_raw.exists():
            sys.exit(f"No recording at {part_raw} yet: run it without --no-record first.")
        length, sound = probe(ffmpeg, part_raw)
        has_audio = has_audio and sound
        beats = Beats(part_folder / f"{name}_raw.markers.json", length)
        print(f"Recording{f' ({name})' if len(names) > 1 else ''}: {length:.1f} s, {len(beats.markers)} beats: {', '.join(beats.names())}")
        part_edit = Edit(json.loads(part_file.read_text(encoding="utf-8")), beats)
        for piece in part_edit.pieces:
            start, end, speed = piece
            print(f"  {start:6.2f}s to {end:6.2f}s at {speed:g}x  -> {(end - start) / speed:5.2f}s"
                  + ("  (moved up: dialogue)" if part_edit.shifted(piece) else ""))
        raws.append(part_raw)
        edits.append(part_edit)
    edit = Joined(scenario_data, [(n, e.as_part()) for n, e in zip(names, edits)]) if "parts" in scenario_data else edits[0]
    work = folder / "work"
    work.mkdir(parents=True, exist_ok=True)
    captions = None
    opens = selfie or intro is not None   # the reel opens on you
    voice_at = 0.0 if opens else VOICE_AT
    if voice:
        if not args.captions_only:
            transcript = transcribe(ffmpeg, voice, transcript_path)
            if opens:
                if selfie:
                    transcript["selfie"] = True
                else:
                    transcript["intro"], transcript["intro_at"] = intro.name, intro_at
                transcript_path.write_text(json.dumps(transcript, indent=1, ensure_ascii=False), encoding="utf-8")
        voice_length, _ = probe(ffmpeg, voice)
        words = fix_words(transcript["words"], edit.data.get("caption_fixes"))
        if opens:
            edit.add_intro(intro_seconds(edit, words))
            print(f"  You're on screen for the first {edit.lead:.1f} s.")
        voice_track, words = sync_voice(ffmpeg, voice, words, edit, edit.data.get("voice_sync"), voice_at,
                                        work / "voice_synced.wav")
        transcript = dict(transcript, words=words)
        spoken_end = voice_at + (words[-1]["end"] if words else voice_length)
        if spoken_end + 0.5 > edit.length:
            extra = spoken_end + 0.5 - edit.length
            edit.extend_hold(extra)
            print(f"The voiceover runs {extra:.1f} s past the edit, so the end holds {extra:.1f} s longer ({edit.hold:.1f} s).")
        captions = work / "captions.ass"
        count = write_captions(transcript, voice_at, edit, captions, folder / "captions.srt")
        print(f"  {count} captions: {folder / 'captions.srt'}")
    clean = folder / f"{args.scenario}_clean.mp4"
    final = folder / f"{args.scenario}_final.mp4"
    game = work / "game_part.mp4" if opens else clean
    if isinstance(edit, Joined):
        pieces = []
        for (name, part_edit), part_raw in zip(edit.parts, raws):
            pieces.append(work / f"part_{name}.mp4")
            cut(ffmpeg, part_raw, part_edit, has_audio, pieces[-1])
        join(ffmpeg, pieces, edit, has_audio, game)
    else:
        cut(ffmpeg, raws[0], edit, has_audio, game)
    if opens:
        put_intro(ffmpeg, voice if selfie else intro, edit.lead, game, has_audio, clean, intro_at)
    shown = finish(ffmpeg, clean, edit, has_audio, work, final, voice_track if voice else None, captions, voice_at)
    for what, start, stop in shown:
        print(f"  {start:5.2f}s to {stop:5.2f}s: {what}")
    cover_path = folder / f"{args.scenario}_cover.jpg"
    at = cover(ffmpeg, clean, edit, folder / "work", cover_path)
    print(f"Edited: {edit.total:.1f} s (hold {edit.hold:.1f} s{', end card' if edit.end_card else ''})\n"
          f"  {final}\n  {clean}\n  {cover_path} (from {at:.1f} s)")
    if not TARGET_SECONDS[0] <= edit.total <= TARGET_SECONDS[1]:
        print(f"WARNING: {edit.total:.1f} s is outside the {TARGET_SECONDS[0]:g} to {TARGET_SECONDS[1]:g} s target.")


if __name__ == "__main__":
    main()
