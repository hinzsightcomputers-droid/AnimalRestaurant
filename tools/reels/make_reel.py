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

--no-record edits the last recording again (after changing the "edit" section).

The edit is the scenario's "edit" section, written in beat names, not seconds:
    "edit": {
        "segments": [["cooking_started", "step_flip", 2], ["step_flip", "plated", 1], ...],
        "cold_open": ["plated", "plated+1.5"],   # optional, shown first (1x)
        "hold_end": 2.5                          # seconds the last frame stays
    }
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
FPS = 60
WIDTH, HEIGHT = 1080, 1920
TARGET_SECONDS = (15.0, 25.0)


# --- Setup checks ---------------------------------------------------------------------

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
    subprocess.run([godot, "--path", str(ROOT), "--write-movie", str(avi), "--fixed-fps", str(FPS),
                    "res://reels/reel_player.tscn", "--", f"--scenario={scenario}"], check=True)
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


def plan(scenario_data: dict, beats: Beats) -> tuple[list[tuple[float, float, float]], float]:
    """The pieces in order, as (from, to, speed) in seconds, and the hold at the end."""
    edit = scenario_data.get("edit", {})
    pieces = []
    cold = edit.get("cold_open")
    if cold:
        pieces.append((beats.time(cold[0]), beats.time(cold[1]), float(cold[2]) if len(cold) > 2 else 1.0))
    for segment in edit.get("segments", [["start", "end", 1]]):
        speed = float(segment[2]) if len(segment) > 2 else 1.0
        pieces.append((beats.time(segment[0]), beats.time(segment[1]), speed))
    for start, end, speed in pieces:
        if end - start < 0.05:
            raise SystemExit(f"A segment is empty ({start:.2f}s to {end:.2f}s): check its beats' order.")
    return pieces, float(edit.get("hold_end", 2.5))


def cut(ffmpeg: str, raw: Path, pieces, hold: float, has_audio: bool, out: Path) -> float:
    """The pieces, each at its speed, joined, the last frame held; returns the length."""
    chains = []
    for i, (start, end, speed) in enumerate(pieces):
        chains.append(f"[0:v]trim=start={start:.3f}:end={end:.3f},setpts=(PTS-STARTPTS)/{speed},fps={FPS}[v{i}]")
        if has_audio:
            chains.append(f"[0:a]atrim=start={start:.3f}:end={end:.3f},asetpts=PTS-STARTPTS,{atempo(speed)}[a{i}]")
    inputs = "".join(f"[v{i}]" + (f"[a{i}]" if has_audio else "") for i in range(len(pieces)))
    chains.append(f"{inputs}concat=n={len(pieces)}:v=1:a={1 if has_audio else 0}[vc]" + ("[ac]" if has_audio else ""))
    chains.append(f"[vc]scale={WIDTH}:{HEIGHT}:force_original_aspect_ratio=decrease,pad={WIDTH}:{HEIGHT}:(ow-iw)/2:(oh-ih)/2,"
                  f"setsar=1,tpad=stop_mode=clone:stop_duration={hold:.3f},scale=out_range=tv,format=yuv420p[v]")
    length = sum((end - start) / speed for start, end, speed in pieces) + hold
    if has_audio:
        chains.append(f"[ac]apad=whole_dur={length:.3f}[a]")
    args = ["-i", str(raw), "-filter_complex", ";".join(chains), "-map", "[v]"]
    if has_audio:
        args += ["-map", "[a]", "-c:a", "aac", "-b:a", "192k", "-ar", "48000"]
    args += ["-c:v", "libx264", "-crf", "18", "-preset", "medium", "-pix_fmt", "yuv420p", "-r", str(FPS),
             "-movflags", "+faststart", "-t", f"{length:.3f}", str(out)]
    run_ffmpeg(ffmpeg, args)
    return length


# --- Main -----------------------------------------------------------------------------

def main() -> None:
    parser = argparse.ArgumentParser(description="Record and edit a Dinner Time reel.")
    parser.add_argument("scenario", help="a scenario in reels/, without .json")
    parser.add_argument("--voiceover", help="(step 5, not built yet) an audio file of your voiceover")
    parser.add_argument("--captions-only", action="store_true", help="(step 5, not built yet)")
    parser.add_argument("--no-record", action="store_true", help="edit the last recording again")
    args = parser.parse_args()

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
    pieces, hold = plan(scenario_data, beats)
    for start, end, speed in pieces:
        print(f"  {start:6.2f}s to {end:6.2f}s at {speed:g}x  -> {(end - start) / speed:5.2f}s")
    clean = folder / f"{args.scenario}_clean.mp4"
    total = cut(ffmpeg, raw, pieces, hold, has_audio, clean)
    final = folder / f"{args.scenario}_final.mp4"
    shutil.copyfile(clean, final)  # (Text comes in step 3.)
    print(f"Edited: {total:.1f} s (hold {hold:g} s)\n  {final}\n  {clean}")
    if not TARGET_SECONDS[0] <= total <= TARGET_SECONDS[1]:
        print(f"WARNING: {total:.1f} s is outside the {TARGET_SECONDS[0]:g} to {TARGET_SECONDS[1]:g} s target.")


if __name__ == "__main__":
    main()
