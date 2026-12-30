#!/bin/bash
# Release builds, from Git Bash:
#   tools/release/build.sh            the Windows and Steam Deck builds, in build/
#   tools/release/build.sh playtest   a Windows build with the F3 panel still in it (build/windows-playtest)
#   tools/release/build.sh check      the release build with tools/ inside, for check.sh (build/check)
# Needs the export templates (docs/release/README.md).
set -u
cd "$(dirname "$0")/../.." || exit 1
GODOT="${GODOT:-/c/Users/alexw/Desktop/Godot_v4.7.2-stable_win64.exe}"
LOG="${TMPDIR:-/tmp}/dinner_time_export"

export_one() { # preset, kind (release/debug), file
	mkdir -p "$(dirname "$3")"
	"$GODOT" --headless --path . "--export-$2" "$1" "$3" > "$LOG.txt" 2>&1
	local code=$?
	grep -a "SCRIPT ERROR\|Parse Error\|^ERROR" "$LOG.txt" | sort | uniq -c | head
	[ $code -eq 0 ] && echo "built $3 ($(du -m "$3" | cut -f1) MB)" || { echo "!!! $1 failed ($code), see $LOG.txt"; exit 1; }
}

case "${1:-all}" in
all)
	"$GODOT" --headless --path . --script res://tools/export_check.gd 2>&1 | grep "EXPORT !!\|checked"
	export_one "Windows" release "build/windows/Dinner Time.exe"
	export_one "Linux (Steam Deck)" release "build/linux/DinnerTime.x86_64" ;;
playtest)
	export_one "Windows" debug "build/windows-playtest/Dinner Time.exe" ;;
check)
	# The Windows preset, but with tools/ in: added for this export only.
	keep="$(mktemp)"; cp export_presets.cfg "$keep"
	trap 'cp "$keep" export_presets.cfg; rm -f "$keep"' EXIT
	python - <<'P'
s = open("export_presets.cfg", newline="").read()
own = s[:s.index("[preset.1]")].replace("[preset.0", "[preset.2").replace('name="Windows"', 'name="Windows check"', 1).replace('exclude_filter="tools/*, ', 'exclude_filter="', 1)
open("export_presets.cfg", "a", newline="").write("\n" + own)
P
	export_one "Windows check" release "build/check/check.exe" ;;
*) echo "usage: build.sh [playtest|check]"; exit 1 ;;
esac
