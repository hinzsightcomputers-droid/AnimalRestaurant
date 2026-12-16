"""make_reel.py: records a reel scenario and edits it into a finished vertical video.

    python tools/reels/make_reel.py <scenario> [--voiceover <audio file>] [--captions-only] [--no-record]

Run from the project folder. It records reels/<scenario>.json with Godot's Movie
Maker (video and game audio, plus the markers file of named beats, see
scripts/reels/reel_markers.gd), then edits it with ffmpeg into
recordings/<scenario>/:
    <scenario>_raw.mp4            the whole recording, untouched (kept for re-edits)
    <scenario>_raw.markers.json   when each beat happened in it
    <scenario>_final.mp4          the finished video, 1080x1920, H.264 + AAC, 60 fps
    <scenario>_clean.mp4          the same edit with no text, for reusing footage
    <scenario>_cover.jpg          a cover frame with the hook

--no-record edits the last recording again (after changing the "edit" section).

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
        "music_volume": 0.22                     # its level under the game's sounds
    }
A label "at": "end_card" goes on the end card. Nothing important goes in the top
10% or bottom 20% of the frame: while the dialogue box is up, the picture moves
up and a soft blur of it fills the gap below.
A beat is a marker's name: "served" (the first), "served#2" (the second),
"served@last", "served:Stitches" (about Stitches), and "start" / "end" for the
recording's ends; "+1.5" or "-0.5" after it moves it by that many seconds.
Without an "edit" section the whole recording is used.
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

def run_ffmpeg(ffmpeg: str, args: list[str]) -> None:
    result = subprocess.run([ffmpeg, "-y", "-hide_banner", "-loglevel", "error", *args])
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


class Edit:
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

    def out_time(self, ref) -> float:
        """Where a beat lands in the edit (the first piece that shows it; else the next piece's start)."""
        if ref in ("end", "end_card"):
            return self.length
        t = self.beats.time(ref)
        offsets, offset = [], 0.0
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
        spans, opened = [], None
        for m in self.beats.markers:
            if m["name"] in ("line_started", "beat_choices") and opened is None:
                opened = float(m["t"])
            elif m["name"] == "line_finished" and opened is not None:
                spans.append((opened, float(m["t"]) + 3.0))
                opened = None
        if opened is not None:
            spans.append((opened, self.beats.length))
        return spans

    def shifted(self, piece) -> bool:
        start, end, _ = piece
        return any(a < end and b > start for a, b in self.dialogue_up())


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
    if has_audio:
        chains.append(f"[ac]apad=whole_dur={edit.length:.3f}[a]")
    args = ["-i", str(raw), "-filter_complex", ";".join(chains), "-map", "[v]"]
    if has_audio:
        args += ["-map", "[a]"]
    run_ffmpeg(ffmpeg, args + encode_args(edit.length, has_audio) + [str(out)])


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

def finish(ffmpeg: str, clean: Path, edit: Edit, has_audio: bool, work: Path, out: Path, hook_until: float | None = None) -> list[tuple[str, float, float]]:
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
        until = edit.length if hook_until is None else min(hook_until, edit.length)
        chains.append(f"[{last}][1:v]overlay=(W-w)/2:{top}:enable='lte(t,{until:.3f})'[h]")
        last = "h"
        shown.append(("hook", 0.0, until))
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
    audio = mix(edit, has_audio, index if music else None)
    if audio:
        chains += audio
    args = inputs + ["-filter_complex", ";".join(chains), "-map", "[v]"]
    if audio:
        args += ["-map", "[a]"]
    run_ffmpeg(ffmpeg, args + encode_args(edit.total, bool(audio)) + [str(out)])
    return shown


def music_track(edit: Edit) -> Path | None:
    choice = edit.data.get("music", True)
    if choice is False:
        return None
    track = MAIN_THEME if choice is True else ROOT / choice
    if not track.exists():
        print(f"WARNING: no music at {track}, so none.")
        return None
    return track


def mix(edit: Edit, has_audio: bool, music_input: int | None) -> list[str]:
    """The finished video's sound: the game's (sound effects, lines) on top, the music low under it,
    dipping a little more whenever the game makes a sound, fading in at the start and out at the end."""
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


def cover(ffmpeg: str, clean: Path, edit: Edit, work: Path, out: Path) -> float:
    """A frame of the clean edit (at the "cover" beat; else the first piece's middle) with the hook on it."""
    from PIL import Image
    start, end, speed = edit.pieces[0]
    at = edit.out_time(edit.data["cover"]) if edit.data.get("cover") else (end - start) / speed / 2
    at = min(at, edit.length - 0.05)
    frame = work / "cover_frame.png"
    run_ffmpeg(ffmpeg, ["-ss", f"{at:.3f}", "-i", str(clean), "-frames:v", "1", str(frame)])
    picture = Image.open(frame).convert("RGBA")
    if edit.data.get("hook"):
        box = text_box(edit.data["hook"])
        picture.alpha_composite(box, ((WIDTH - box.width) // 2, max(int(HEIGHT * SAFE_TOP), int(HEIGHT * HOOK_Y - box.height / 2))))
    picture.convert("RGB").save(out, quality=92)
    return at


# --- Main -----------------------------------------------------------------------------

def main() -> None:
    use_venv()
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # (Hooks and labels can have emoji.)
    parser = argparse.ArgumentParser(description="Record and edit a Dinner Time reel.")
    parser.add_argument("scenario", help="a scenario in reels/, without .json")
    parser.add_argument("--voiceover", help="(step 5, not built yet) an audio file of your voiceover")
    parser.add_argument("--captions-only", action="store_true", help="(step 5, not built yet)")
    parser.add_argument("--no-record", action="store_true", help="edit the last recording again")
    args = parser.parse_args()
    check_packages()

    scenario_file = ROOT / "reels" / f"{args.scenario}.json"
    if not scenario_file.exists():
        sys.exit(f"No scenario at {scenario_file}.")
    scenario_data = json.loads(scenario_file.read_text(encoding="utf-8"))
    ffmpeg = find_ffmpeg()
    folder = ROOT / "recordings" / args.scenario
    raw = folder / f"{args.scenario}_raw.mp4"
    if not args.no_record:
        record(args.scenario, folder, find_godot(), ffmpeg)
    elif not raw.exists():
        sys.exit(f"No recording at {raw} yet: run it without --no-record first.")

    length, has_audio = probe(ffmpeg, raw)
    beats = Beats(folder / f"{args.scenario}_raw.markers.json", length)
    print(f"Recording: {length:.1f} s, {len(beats.markers)} beats: {', '.join(beats.names())}")
    edit = Edit(scenario_data, beats)
    for piece in edit.pieces:
        start, end, speed = piece
        print(f"  {start:6.2f}s to {end:6.2f}s at {speed:g}x  -> {(end - start) / speed:5.2f}s"
              + ("  (moved up: dialogue)" if edit.shifted(piece) else ""))
    clean = folder / f"{args.scenario}_clean.mp4"
    final = folder / f"{args.scenario}_final.mp4"
    cut(ffmpeg, raw, edit, has_audio, clean)
    shown = finish(ffmpeg, clean, edit, has_audio, folder / "work", final)
    for what, start, stop in shown:
        print(f"  {start:5.2f}s to {stop:5.2f}s: {what}")
    cover_path = folder / f"{args.scenario}_cover.jpg"
    at = cover(ffmpeg, clean, edit, folder / "work", cover_path)
    print(f"Edited: {edit.total:.1f} s (hold {edit.hold:g} s{', end card' if edit.end_card else ''})\n"
          f"  {final}\n  {clean}\n  {cover_path} (from {at:.1f} s)")
    if not TARGET_SECONDS[0] <= edit.total <= TARGET_SECONDS[1]:
        print(f"WARNING: {edit.total:.1f} s is outside the {TARGET_SECONDS[0]:g} to {TARGET_SECONDS[1]:g} s target.")


if __name__ == "__main__":
    main()
