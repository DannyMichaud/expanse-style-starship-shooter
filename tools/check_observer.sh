#!/usr/bin/env bash
# Replaying the same fleet with a different listener and camera must give
# the same event sequence. Frame times and profiler lines are machine-specific.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
duration=${1:-12}
for view in observer observer-wide; do
    log="$work/$view.log"
    if ! godot --headless --fixed-fps 60 -- --autotest "--$view" --squadrons=10 \
        --factions=OUTER,SOL --templates=0,0 --seed=3 "--seconds=$duration" >"$log" 2>&1 ||
        grep -q 'ERROR:' "$log" || ! grep -q '^\[autotest\] finished' "$log"; then
        cat "$log" >&2
        exit 1
    fi
    grep -E '^\[ *[0-9]+\.[0-9]+\]|^\[autotest\] (battle started|finished)' "$log" |
        sed -E 's/ fps=[0-9.]+ / /g' >"$work/$view.events"
done
diff -u "$work/observer.events" "$work/observer-wide.events"
echo "50v50 events and totals match across both camera modes over ${duration}s."
