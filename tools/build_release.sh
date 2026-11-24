#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

mkdir -p dist/linux dist/windows

echo "[1/3] Rebuilding Godot resource/class cache..."
godot --headless --import --path "$ROOT"

echo "[2/3] Exporting Linux x86_64 self-contained binary..."
godot --headless --path "$ROOT" --export-release "Linux/X11" "$ROOT/dist/linux/FlipAndBurn.x86_64"
chmod +x "$ROOT/dist/linux/FlipAndBurn.x86_64"

echo "[3/3] Exporting Windows x86_64 self-contained binary..."
godot --headless --path "$ROOT" --export-release "Windows Desktop" "$ROOT/dist/windows/FlipAndBurn.exe"

cat > "$ROOT/dist/README_PLAY.txt" <<'EOF'
FLIP & BURN — Expanse-Style Newtonian Fleet Combat
==================================================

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

cp "$ROOT/dist/README_PLAY.txt" "$ROOT/dist/linux/README_PLAY.txt"
cp "$ROOT/dist/README_PLAY.txt" "$ROOT/dist/windows/README_PLAY.txt"

echo ""
echo "Build complete:"
ls -lh "$ROOT/dist/linux/FlipAndBurn.x86_64" "$ROOT/dist/windows/FlipAndBurn.exe"
