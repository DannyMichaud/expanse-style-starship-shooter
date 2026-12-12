#!/usr/bin/env bash
# Build release exports (Linux, Windows, Web).
# Usage: ./tools/build_release.sh [linux] [linux-native] [windows] [web]   (linux + windows by default)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

targets=("$@")
if [[ ${#targets[@]} -eq 0 ]]; then
	targets=(linux windows)
fi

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
		web)
			(
				# Bake shared data outside the browser's single frame loop.
				# Leave an existing manual bake available for inspection.
				if [[ ! -d web_cache ]]; then
					mkdir web_cache
					trap 'rm -rf -- "$ROOT/web_cache"' EXIT
				fi
				for asset in hulls crew sfx; do
					godot --headless --path "$ROOT" -s "tools/bake_web_$asset.gd"
				done
				rm -rf dist/web
				mkdir -p dist/web
				echo "[web] Exporting WebGL2 browser build..."
				godot --headless --path "$ROOT" --export-release "Web" "$ROOT/dist/web/index.html"
				echo "[web] Exported dist/web/ ($(du -sh dist/web | cut -f1))"
			)
			;;
		*)
			echo "build_release.sh: unknown target '$t' (linux, windows, web)" >&2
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
