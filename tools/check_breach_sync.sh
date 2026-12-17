#!/usr/bin/env bash
# Run one local multiplayer match. Compare the server's permanent crew slots
# and the detached section against what the client actually receives.
set -euo pipefail
cd "$(dirname "$0")/.."
port=${1:-29565}
work=$(mktemp -d)
server=
cleanup() {
    if [[ -n $server ]]; then
        kill "$server" 2>/dev/null || true
        wait "$server" 2>/dev/null || true
    fi
    if [[ $1 != 0 ]]; then cat "$work"/*.log >&2; fi
    rm -rf "$work"
}
trap 'cleanup "$?"' EXIT
cat >"$work/probe.gd" <<'PROBE'
extends SceneTree

var step := 0
var dedicated := "--server" in OS.get_cmdline_user_args()
var initial := PackedStringArray()

func roster(people) -> PackedStringArray:
	var result := PackedStringArray()
	for c in people:
		var traits := Vector4(c.g_tolerance, c.zero_g_agility, c.juice_discipline, c.skill)
		result.append("%d/%s/%s/%s/%s" % [c.slot, c.name, c.origin, c.base_role, traits])
	result.sort()
	return result

func _process(_dt):
	var battle = current_scene
	if battle == null or battle.name != "Battle" or battle.ships.is_empty():
		return false
	var ship = battle.ships[0]
	if step == 0 and battle.time > 1.2:
		step = 1
		initial = roster(ship.crew)
		print("SYNC before ", ship.crew.size(), " ", initial)
		if dedicated:
			var hit = ship.armor_hit(Vector3(-200, 0, 0), Vector3(200, 0, 0))
			var report = ship.take_kinetic(hit, 2200, 35, 0, 0, 0, null)
			battle.on_kinetic_hit(ship, null, report, true, hit)
	if step == 1 and battle.time > 2.1:
		step = 2
		if dedicated:
			var loose = ship.crew.back()
			loose.buckled = false
			loose.pinned = false
			loose.pos = Vector3(44, 0, 0)
			loose.section_idx = ship.structure.section_at(loose.pos)
			ship.crew_sys._expose(loose.section_idx, Vector3(46.78, 0, 0), Vector3.RIGHT, 3, 1)
			var joint = ship.structure.joints[2]
			ship.structure.damage(joint, joint.hp * 0.999, [])
			ship.structure.flush()
			if ship.structure.attached != 127 or not battle.effects.fragments.is_empty():
				push_error("A weakened joint released before failure")
			ship._start_breach(ship.mod.reactor, 0.1)
	if step == 2 and battle.time > 3.4:
		step = 3
		var debris = battle.effects.fragments
		var aboard := roster(ship.crew)
		var outside := roster(battle.effects.adrift)
		var accounted := aboard + outside
		accounted.sort()
		if accounted != initial:
			push_error("Crew identity changed during the breach")
		print("SYNC aboard ", ship.crew.size(), " ", aboard)
		print("SYNC outside ", battle.effects.adrift.size(), " ", outside)
		print("SYNC wreck ", ship.alive, " ", ship.structure.attached, " ", debris.size(),
			" ", ship.mod.drive.hp, " ", ship.mod.sensors.hp, " ",
			debris[0].velocity if not debris.is_empty() else Vector3.ZERO)
	return false
PROBE

common=(godot --headless -s "$work/probe.gd" -- "--port=$port" --seed=3)
# Each peer starts its simulation clock independently. Keep
# the server alive past the client deadline even if startup is slower.
timeout 55s "${common[@]}" --server --mp-auto-start=1 --mp-test-seconds=9 >"$work/server.log" 2>&1 &
server=$!
for ((i=0; i<100; i++)); do
    if grep -q 'dedicated server listening' "$work/server.log"; then break; fi
    kill -0 "$server"
    sleep 0.1
done
grep -q 'dedicated server listening' "$work/server.log"
timeout 42s "${common[@]}" --connect=127.0.0.1 --name=BreachCheck --mp-auto-ready --mp-test-seconds=6 \
    --mp-team=MCRN --mp-ship=donnager >"$work/client.log" 2>&1
wait "$server"
server=
for peer in server client; do
    log="$work/$peer.log"
    if grep -q 'ERROR:' "$log"; then exit 1; fi
    grep -q '^\[mp-verify\].*reason=finished' "$log"
    grep '^SYNC ' "$log" >"$work/$peer.txt"
    grep -q '^SYNC before 12 ' "$log"
    grep -q '^SYNC aboard 11 ' "$log"
    grep -q '^SYNC outside 1 \["11/' "$log"
    grep -q '^SYNC wreck false 3 0 0\.0 350\.0 ' "$log"
done
diff -u "$work/server.txt" "$work/client.txt"
echo "Both peers agree on the full roster, the person overboard, damage and vaporized reactor wreck."
