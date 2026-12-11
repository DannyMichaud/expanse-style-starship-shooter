#!/usr/bin/env sh
# An existing checkout can have registered script
# classes but no imported textures for newly added preloads.
cd "$(dirname "$0")" || exit 1
GODOT="${GODOT:-godot}"
needs_import() {
	[ -f .godot/global_script_class_cache.cfg ] || return 0
	for image in assets/earth/*.jpg assets/finishes/*.jpg; do
		# Godot appends the source path hash to the imported file name.
		set -- .godot/imported/"${image##*/}"-*.ctex
		[ -f "$1" ] || return 0
	done
	return 1
}
if needs_import; then
	"$GODOT" --headless --path . --import >/dev/null || exit 1
fi
exec "$GODOT" --path . "$@"
