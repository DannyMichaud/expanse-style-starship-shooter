#!/usr/bin/env bash
# Records the silent, looping gameplay clip shown on this game's cover on the
# site's home page (games/<slug>/preview.webm + preview.mp4, 640x360, 30 fps).
# Game-specific settings live in preview.conf next to this script.
#
#   tools/preview/preview.sh record [frames]
#       Records HEAD (not the working tree) with --write-movie on a private Xvfb
#       display, with user data isolated so real saves/profiles are never touched.
#       Prints the AVI path and writes a contact sheet (one tile every 3 s).
#   tools/preview/preview.sh encode <avi> <start_s> [dur_s] [site_repo]
#       Cuts a loop starting at start_s (pick it from the contact sheet) and
#       writes both files into <site_repo>/games/<slug>/ (default ../p2ds-slopporium).
#
# Needs godot, Xvfb and ffmpeg (falls back to `nix shell nixpkgs#ffmpeg`).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
# shellcheck source=/dev/null
source "$here/preview.conf" # SLUG, REC_SCRIPT, GAME_ARGS, FRAMES, CROP

ff() {
	if command -v ffmpeg >/dev/null; then ffmpeg "$@"; else nix shell nixpkgs#ffmpeg -c ffmpeg "$@"; fi
}

record() {
	local frames=${1:-$FRAMES}
	local work
	work=$(mktemp -d "${TMPDIR:-/tmp}/preview-$SLUG.XXXXXX")
	echo "Work dir: $work"
	mkdir -p "$work/game" "$work/xdg/data" "$work/xdg/config" "$work/xdg/cache"
	git -C "$repo" archive HEAD | tar -x -C "$work/game"
	# The import cache only speeds up the import; HEAD's sources are what run.
	[[ -d $repo/.godot ]] && cp -a "$repo/.godot" "$work/game/"
	mkdir -p "$work/game/rec"
	cp "$here/$REC_SCRIPT" "$work/game/rec/"
	export XDG_DATA_HOME=$work/xdg/data XDG_CONFIG_HOME=$work/xdg/config XDG_CACHE_HOME=$work/xdg/cache
	(cd "$work/game" && godot --headless --path . --import >/dev/null 2>&1 || true)

	local fdfile=$work/display
	Xvfb -displayfd 3 -screen 0 1920x1080x24 -nolisten tcp 3>"$fdfile" &
	local xpid=$!
	trap 'kill $xpid 2>/dev/null || true' EXIT
	for _ in $(seq 50); do [[ -s $fdfile ]] && break; sleep 0.1; done
	export DISPLAY=":$(head -n1 "$fdfile")"

	(cd "$work/game" && godot --path . --audio-driver Dummy --write-movie "$work/rec.avi" \
		--fixed-fps 30 --quit-after "$frames" -s "res://rec/$REC_SCRIPT" -- "${GAME_ARGS[@]}")
	kill $xpid 2>/dev/null || true
	trap - EXIT

	ff -hide_banner -loglevel error -y -i "$work/rec.avi" \
		-vf "fps=1/3,scale=400:-1,tile=5x8" -frames:v 1 "$work/sheet.png"
	echo "Recorded: $work/rec.avi"
	echo "Contact sheet: $work/sheet.png (tile n, counting from 0, starts at n*3 s)"
	echo "Next: $0 encode $work/rec.avi <start_s>"
}

# Loop cut: the last FADE seconds cross-fade into frames from just before the
# cut, so the seam is a short dissolve. Two-pass VP9 plus H.264 for Safari.
encode() {
	local in=$1 start=$2 dur=${3:-8} site=${4:-$repo/../p2ds-slopporium}
	local fade=0.6 vcrf=33 hcrf=24
	local out=$site/games/$SLUG
	[[ -d $out ]] || { echo "No $out (wrong site repo path?)" >&2; exit 1; }
	local pre="" total off
	[[ $CROP != none ]] && pre="crop=$CROP,"
	total=$(awk "BEGIN{print $dur+$fade}")
	off=$(awk "BEGIN{print $dur-$fade}")
	local fc="[0:v]${pre}scale=640:360:flags=lanczos:in_range=pc:out_range=tv,fps=30,setsar=1,format=yuv420p,split[a][b];\
[a]trim=start=$fade:end=$total,setpts=PTS-STARTPTS[main];\
[b]trim=start=0:end=$fade,setpts=PTS-STARTPTS[head];\
[main][head]xfade=transition=fade:duration=$fade:offset=$off,format=yuv420p[v]"
	local log
	log=$(mktemp -u "${TMPDIR:-/tmp}/vp9log.XXXXXX")
	local src=(-hide_banner -loglevel error -y -ss "$start" -t "$total" -i "$in" -filter_complex "$fc" -map "[v]" -an)
	local vp9=(-c:v libvpx-vp9 -b:v 0 -crf "$vcrf" -deadline good -cpu-used 1 -row-mt 1 -g 240 -passlogfile "$log")
	ff "${src[@]}" "${vp9[@]}" -pass 1 -f null /dev/null
	ff "${src[@]}" "${vp9[@]}" -pass 2 "$out/preview.webm"
	ff "${src[@]}" -c:v libx264 -color_range tv -profile:v main -level 3.1 -preset veryslow -crf "$hcrf" \
		-pix_fmt yuv420p -movflags +faststart "$out/preview.mp4"
	rm -f "$log"*
	ls -l "$out/preview.webm" "$out/preview.mp4"
}

case ${1:-} in
	record) shift; record "$@" ;;
	encode) shift; [[ $# -ge 2 ]] || { sed -n '2,16p' "$0"; exit 1; }; encode "$@" ;;
	*) sed -n '2,16p' "$0"; exit 1 ;;
esac
