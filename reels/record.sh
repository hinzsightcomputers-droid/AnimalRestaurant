#!/bin/bash
# Records a reel to a video outside the project. From the project folder, in Git Bash:
#   bash reels/record.sh stitches_patches
# Godot's Movie Maker writes an .avi (1080x1920, from the ".movie" settings in
# project.godot). If ffmpeg is there it's turned into an MP4 and the .avi is
# deleted; if not, the .avi stays. Videos go in Videos/Dinner Time Reels.
# A scenario with "screen": "game" records a real 1920x1080 game screen instead
# (an override.cfg for this run only); a four-player one also gets a tall
# <name>_phone.mp4 with the four players' views stacked.
set -e
scenario="${1:-stitches_patches}"
godot="${GODOT:-/c/Users/alexw/Desktop/Godot_v4.7.2-stable_win64.exe}"
ffmpeg="${FFMPEG:-$LOCALAPPDATA/DinnerTimeTools/ffmpeg.exe}"
out="$USERPROFILE/Videos/Dinner Time Reels"
mkdir -p "$out"
avi="$out/$scenario.avi"
mp4="$out/$scenario.mp4"

game_screen=$(grep -q '"screen": *"game"' "reels/$scenario.json" && echo yes || true)
if [ -n "$game_screen" ]; then
	printf '[display]\nwindow/size/viewport_width.movie=1920\nwindow/size/viewport_height.movie=1080\nwindow/size/window_width_override.movie=960\nwindow/size/window_height_override.movie=540\n' > override.cfg
	trap 'rm -f override.cfg' EXIT
fi
"$godot" --path . --write-movie "$avi" --fixed-fps 60 res://reels/reel_player.tscn -- --scenario="$scenario"
if [ -x "$ffmpeg" ]; then
	"$ffmpeg" -y -loglevel error -i "$avi" -c:v libx264 -crf 18 -preset medium -pix_fmt yuv420p -c:a aac -b:a 192k -movflags +faststart "$mp4"
	rm -f "$avi"
	echo "Saved: $mp4"
	if [ -n "$game_screen" ] && grep -q '"count": *4' "reels/$scenario.json"; then
		phone="${mp4%.mp4}_phone.mp4"
		"$ffmpeg" -y -loglevel error -i "$mp4" -filter_complex "[0:v]split=4[a][b][c][d];[a]crop=960:540:0:0[q1];[b]crop=960:540:960:0[q2];[c]crop=960:540:0:540[q3];[d]crop=960:540:960:540[q4];[q1][q2][q3][q4]vstack=4,scale=852:1920:flags=lanczos,setsar=1,pad=1080:1920:114:0:color=0x3b2a22[v]" -map "[v]" -map 0:a -c:v libx264 -crf 18 -preset medium -pix_fmt yuv420p -c:a aac -b:a 192k -movflags +faststart "$phone"
		echo "Saved: $phone"
	fi
else
	echo "No ffmpeg at $ffmpeg, so it's still an AVI."
	echo "Saved: $avi"
fi
