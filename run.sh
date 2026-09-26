#!/usr/bin/env sh
# Launch the game. On a fresh checkout Godot must scan the project once so
# the global script classes (class_name) are registered before running.
cd "$(dirname "$0")" || exit 1
GODOT="${GODOT:-godot}"
if [ ! -f .godot/global_script_class_cache.cfg ]; then
	"$GODOT" --headless --path . --import >/dev/null 2>&1
fi
exec "$GODOT" --path . "$@"
