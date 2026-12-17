#!/usr/bin/env sh
# Optional single-precision Godot 4.7 extension. All generated artifacts are local.
set -eu
cd "$(dirname "$0")/.."
case "$(uname -s)-$(uname -m)" in
	Linux-x86_64) ;;
	*) echo "No native scan for this platform. GDScript remains available." >&2; exit 1 ;;
esac
out=${1:-.godot/broadphase}
mkdir -p "$out"
# A release inside the checkout must not auto-register its copy on editor startup.
touch "$out/.gdignore"
scratch=$(mktemp -d "$out"/build.XXXXXXXX)
trap 'rm -rf "$scratch"' EXIT
(cd "$scratch" && "${GODOT:-godot}" --audio-driver Dummy --headless --dump-gdextension-interface)
"${CXX:-c++}" -std=c++17 -O3 -fPIC -shared -fvisibility=hidden -ffp-contract=off \
	-Wall -Wextra -I"$scratch" native/broadphase.cpp -o "$scratch/scan.so"
cat >"$scratch/scan.gdextension" <<'EOF'
[configuration]
entry_symbol = "broadphase_init"
compatibility_minimum = "4.7"
[libraries]
linux.x86_64.single = "scan.so"
EOF
mv "$scratch"/scan.so "$scratch"/scan.gdextension "$out"/
