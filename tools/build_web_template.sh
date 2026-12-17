#!/usr/bin/env bash
# Build the optional single-threaded web template with the same scan as Linux.
# Usage: ./tools/build_web_template.sh /path/to/godot-4.7.2-stable
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
src="$(cd "${1:?Pass the Godot 4.7.2 source directory}" && pwd)"
for field in 'major = 4' 'minor = 7' 'patch = 2' 'status = "stable"'; do
	if ! grep -Fqx "$field" "$src/version.py"; then
		echo 'Expected Godot 4.7.2 stable source.' >&2
		exit 2
	fi
done
for tool in scons emcc patch; do
	command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 2; }
done
# Work in a copy so an engine checkout, its build settings and the installed
# templates are never modified. Nix archives may have pre-1980 timestamps.
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/engine" "$work/modules/fleet" "$root/dist/templates"
tar -C "$src" --exclude='./.git' --exclude='./bin' --exclude='./.sconsign*' \
	--exclude='./custom.py' -cf - . | tar -C "$work/engine" -xmf -
chmod -R u+w "$work/engine"
cd "$root"
cp native/{broadphase.cpp,fracture_surface.h,hull_cut.h,fleet_sim.h} native/web/{config.py,SCsub,register_types.h,register_types.cpp,gdextension_interface.h} "$work/modules/fleet/"
cd "$work/engine"
patch --batch --forward -F0 -p1 < "$root/native/web/webgl.patch"
patch --batch --forward -F0 -p1 < "$root/native/web/triangle_subset.patch"
modules=()
for name in fleet gdscript navigation_2d navigation_3d multiplayer enet websocket mbedtls \
		text_server_adv svg freetype jpg webp bcdec regex noise; do
	modules+=("module_${name}_enabled=yes")
done
scons -j"${JOBS:-5}" platform=web target=template_release threads=no proxy_to_pthread=no \
	dlink_enabled=no custom_modules="$work/modules" modules_enabled_by_default=no "${modules[@]}" \
	lto="${WEB_LTO:-none}" optimize=speed initial_memory=128 use_closure_compiler=no debug_symbols=no
cp bin/godot.web.template_release.wasm32.nothreads.zip "$root/dist/templates/web_nothreads_release.zip"
echo "Built dist/templates/web_nothreads_release.zip"
