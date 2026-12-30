#!/bin/bash
# Runs checks on the release build itself (first: tools/release/build.sh check):
#   SAVE=<folder with a save's .json files> tools/release/check.sh gamepad cafe drink
#   SAVE=none tools/release/check.sh gamepad_fresh       a brand-new player
#   TAG=_pie DISHES=cherry_pie SAVE=... tools/release/check.sh closeup_steps
# Its own test folder each time, so the real save is never touched. A release
# build won't take a scene on the command line, so each gets an override.cfg.
# The last line matters even when every check is ok: a crash as the game
# closes only shows in the release build (exit 139, or 127).
set -u
HERE="$(cd "$(dirname "$0")/../.." && pwd)/build/check"
OUT="$(cygpath -u "$TEMP")/dinner-time-release-check"
SAVE="${SAVE:?set SAVE to a folder with a save, or none}"
for name in "$@"; do
	run="$name${TAG:-}"; data="$OUT/$run/appdata"; user="$data/Godot/app_userdata/AnimalRestaurant"
	rm -rf "${OUT:?}/$run"; mkdir -p "$user" "$OUT/$run/shots" "$HERE/$run"
	[ "$SAVE" = none ] || cp "$SAVE"/*.json "$user"/ || exit 1
	ln -f "$HERE/check.exe" "$HERE/$run/check.exe"
	printf '[application]\nrun/main_scene="res://tools/%s_check.tscn"\n' "$name" > "$HERE/$run/override.cfg"
	APPDATA="$(cygpath -w "$data")" SHOTS="$(cygpath -m "$OUT/$run/shots")" timeout "${LIMIT:-300}" "$HERE/$run/check.exe" --resolution "${SIZE:-1280x800}" > "$OUT/$run/log.txt" 2>&1
	code=$?
	grep -a "FAIL\|SCRIPT ERROR\|!!" "$OUT/$run/log.txt" | sort | uniq -c | head -12
	echo "== $run: exit $code, $(grep -ac ' ok ' "$OUT/$run/log.txt") ok, $(grep -ac 'FAIL\|!!' "$OUT/$run/log.txt") failed"
done
