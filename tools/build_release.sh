#!/usr/bin/env bash
# Build release exports (Linux, Windows, Web).
# Usage: ./tools/build_release.sh [linux] [linux-native] [windows] [web] [web-native]   (linux + windows by default)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

targets=("$@")
if [[ ${#targets[@]} -eq 0 ]]; then
	targets=(linux windows)
fi

# Existing exports can include images and engine archives. Keep them
# out of subsequent Godot imports and resource scans.
mkdir -p "$ROOT/dist"
touch "$ROOT/dist/.gdignore"
echo "[import] Rebuilding Godot resource/class cache..."
godot --headless --import --path "$ROOT"

for t in "${targets[@]}"; do
	case "$t" in
		linux|linux-native)
			mkdir -p "dist/$t"
			if [[ "$t" == linux-native ]]; then
				./tools/build_broadphase.sh "dist/$t/broadphase"
			fi
			echo "[$t] Exporting Linux x86_64..."
			godot --headless --path "$ROOT" --export-release "Linux/X11" "$ROOT/dist/$t/FlipAndBurn.x86_64"
			chmod +x "$ROOT/dist/$t/FlipAndBurn.x86_64"
			;;
		windows)
			mkdir -p dist/windows
			echo "[windows] Exporting Windows x86_64 self-contained binary..."
			godot --headless --path "$ROOT" --export-release "Windows Desktop" "$ROOT/dist/windows/FlipAndBurn.exe"
			;;
		web|web-native)
			(
				# Select the optional static template just for this invocation.
				# The stock Web target still uses the installed Godot template.
				local_data=
				stage=
				own_cache=false
				cleanup_web_export() {
					if [[ -n "$local_data" ]]; then rm -rf -- "$local_data"; fi
					if [[ $own_cache == true ]]; then rm -rf -- "$ROOT/web_cache"; fi
					if [[ -n "$stage" ]]; then
						if [[ -d "$stage/previous" && ! -e dist/web ]]; then
							mv -- "$stage/previous" dist/web || return 1
						fi
						rm -rf -- "$stage"
					fi
				}
				trap cleanup_web_export EXIT
				if [[ $t == web-native ]]; then
					for tool in patch python3; do
						command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 2; }
					done
					template="$ROOT/dist/templates/web_nothreads_release.zip"
					if [[ ! -f "$template" ]]; then
						echo "Run ./tools/build_web_template.sh /path/to/godot-4.7.2-stable first." >&2
						exit 2
					fi
					if [[ $(uname -s) != Linux || $(godot --version) != 4.7.2.stable* ]]; then
						echo "The custom Web exporter needs the Godot 4.7.2 stable editor on Linux." >&2
						exit 2
					fi
					local_data=$(mktemp -d)
					templates="$local_data/godot/export_templates/4.7.2.stable"
					mkdir -p "$templates"
					echo 4.7.2.stable >"$templates/version.txt"
					ln -s "$template" "$templates/web_nothreads_release.zip"
					export XDG_DATA_HOME="$local_data"
				fi
				# Bake shared data outside the browser's single frame loop.
				# Leave an existing manual bake available for inspection.
				if [[ ! -d web_cache ]]; then
					mkdir web_cache
					own_cache=true
				fi
				for asset in hulls crew sfx; do
					godot --headless --path "$ROOT" -s "tools/bake_web_$asset.gd"
				done
				# Keep the previous playable export until validation succeeds.
				stage=$(mktemp -d "$ROOT/dist/.web-export-XXXXXXXX")
				mkdir "$stage/play"
				echo "[web] Exporting WebGL2 browser build..."
				godot --headless --path "$ROOT" --export-release "Web" "$stage/play/index.html"
				if [[ $t == web-native ]]; then
					# Self-contained editors can ignore XDG_DATA_HOME and use a
					# different template that still accepts the JavaScript patches.
					python3 - "$template" "$stage/play/index.wasm" <<-'PY'
					from pathlib import Path
					import sys
					from zipfile import ZipFile

					with ZipFile(sys.argv[1]) as template:
					    if template.read("godot.wasm") != Path(sys.argv[2]).read_bytes():
					        sys.exit("Web engine mismatch. Check the editor's self-contained template overrides.")
					PY
					# Match the pinned Godot shell and audio processor exactly. Fail
					# the export if a new template needs a different integration.
					patch --batch --forward -F0 -d "$stage/play" -p1 < "$ROOT/native/web/playback.patch"
				fi
				if [[ -d dist/web ]]; then mv -- dist/web "$stage/previous"; fi
				mv -- "$stage/play" dist/web
				echo "[web] Exported dist/web/ ($(du -sh dist/web | cut -f1))"
			)
			;;
		*)
			echo "build_release.sh: unknown target '$t' (linux, linux-native, windows, web, web-native)" >&2
			exit 2
			;;
	esac
done

if [[ -d dist/linux || -d dist/linux-native || -d dist/windows ]]; then
	cat > "$ROOT/dist/README_PLAY.txt" <<'EOF'
FLIP & BURN — Expanse-Style Newtonian Fleet Combat
==================================================

Cloud imagery from Matt Eason’s Live Cloud Maps and NASA Earth Observatory.
Contains modified EUMETSAT data.
Mask breathing by xTokioBeatlex, Freesound 571004, CC0.

QUICK START
-----------
- Linux   : Run ./FlipAndBurn.x86_64
- Windows : Double-click FlipAndBurn.exe

FIRST TIME PLAYING?
-------------------
Click "INTERACTIVE CIC TUTORIAL · 12 LESSONS" from the Main Menu!
Watch the live Demo AI walk through every flight, railgun, torpedo, PDC, and
crew mechanic, or press F2 anytime to take manual control. Press F1 in-game
for the full Controls Reference.

HOSTING & JOINING MULTIPLAYER (UDP)
-----------------------------------
1. Click "MULTIPLAYER · 75v50 FLEET & SKIRMISH" from the Main Menu.
2. Host: Pick a callsign & UDP port (default 24565), click "HOST SERVER".
   - Choose Fleet Battle (75 UNN vs 50 MCRN with Squadrons & Reserves; press F4
     mid-battle to take command of any friendly AI ship!) or Player-Only
     Skirmish (even teams, Point-Buy ship selection, configurable First-to-X).
   - Share your LAN IP (shown in the lobby bar) for local play, or your public
     IP with UDP port 24565 forwarded (or Tailscale / ZeroTier).
3. Join: Enter the host's IP (or IP:Port) and click "JOIN SERVER".
4. Headless Dedicated Server (optional):
   ./FlipAndBurn.x86_64 --headless -- --server --port=24565 --mp-mode=fleet
   (Windows: FlipAndBurn.exe --headless -- --server --port=24565 --mp-mode=fleet)
EOF
	for target in linux linux-native windows; do
		if [[ -d "dist/$target" ]]; then
			cp "$ROOT/dist/README_PLAY.txt" "$ROOT/dist/$target/README_PLAY.txt"
		fi
	done
fi
