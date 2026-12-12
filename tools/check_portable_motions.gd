## godot --headless -s tools/check_portable_motions.gd
## The portable motion shortlist can include extra IDs. It must keep
## every qualifying ID in the exact source order, including after swaps.
extends SceneTree


class StubBattle extends Node:
	var index
	var projectiles


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var battle := StubBattle.new()
	root.add_child(battle)
	battle.projectiles = load("res://scripts/projectile_manager.gd").new()
	battle.add_child(battle.projectiles)
	var ok := _check_round(battle) and _check_round(battle)
	battle.free()
	if ok:
		print("PASS portable motion candidates match the full ordered scan")
	quit(0 if ok else 1)


func _check_round(battle: StubBattle) -> bool:
	var pm = battle.projectiles
	var ix = load("res://scripts/ship_index.gd").new()
	battle.index = ix
	var ship = load("res://scripts/ship.gd").new()
	battle.add_child(ship)
	ship.battle = battle
	ship.battle_idx = 19
	ship.max_ang_vel = 1.0
	ship.def = {"max_g": 12.0}
	var ai = load("res://scripts/ship_ai.gd").new(ship)
	var origin := Vector3(120000.0, 0, 0)
	var drift := Vector3(0, 2950.0, 0)
	var reused := false
	var pruned := false
	var checked := 0
	# Repeated timestamp, irregular steps, next burst and clock jump.
	# Motion comes from the last tick, before the current AI update.
	var ticks := [0.0, 0.0, 0.013, 0.10, 0.159, 0.16, 0.23, 0.24, 0.25, 0.60, 0.61]
	for step in ticks.size() - 1:
		var elapsed: float = ticks[step]
		var pos := origin + drift * elapsed
		var vel := drift
		if elapsed > 0:
			pos.z += 19.99
			vel.z += 24.99
		if elapsed >= 0.24:
			pos.z += 50.0
		if elapsed >= 0.25:
			vel.z += 65.0
		var bound := 110.0 if elapsed < 0.16 else 360.0
		var accel := 75.0 if elapsed < 0.23 else 155.0
		pm.clear_all()
		# Same straight paths, rotated source order and removed IDs.
		for i in 48:
			var j := (i + int(100 * elapsed)) % 48
			if elapsed >= 0.1 and j % 7 == 0:
				continue
			var speed: float = [300.0, 6999.0, 7000.0, 12500.0, 40000.0, 42000.0][j % 6]
			var v := Vector3(speed, 0, 0)
			var t: float = [0.08, 1.4, 6.0, 6.15][j % 4]
			var offset: float = [0, 45, 110, 600, 1300, 25000][(j / 6) % 6]
			var start := origin + (drift - v) * t + Vector3(0, 0, offset)
			_append(pm, j + 1, start + v * elapsed, v, 1.0 + elapsed)
		# A new ID old enough to matter, even inside the reuse window.
		if elapsed >= 0.159:
			var shot := Vector3.RIGHT * 9500.0
			_append(pm, 49, origin + drift - shot * (1.0 - elapsed), shot, 0.3 + elapsed)
		ship.position = pos
		ship.velocity = vel
		ix.rebuild([ship], ticks[step + 1])
		if ix.motion_time != elapsed:
			printerr("FAIL incorrect motion clock")
			return false
		var ids: PackedInt32Array = ix.motion_ids[0]
		var kept: PackedInt32Array = ai._nearby_motions(ids, pos, vel, bound, accel, 0)
		# Each transition from .159 on should force a rebuild in turn
		# (new mature ID, hull, thrust, position, velocity, time).
		if elapsed >= 0.159 and ai._motion_at != elapsed:
			printerr("FAIL stale shortlist at ", elapsed)
			return false
		reused = reused or ai._motion_at < elapsed
		pruned = pruned or kept.size() < ids.size()
		var last := -1
		for k in kept:
			if k <= last or k >= pm.rail_pos.size():
				printerr("FAIL duplicate, stale or disordered motion slot")
				return false
			last = k
		for k in ids:
			var p: Vector3 = pm.rail_pos[k]
			var v: Vector3 = pm.rail_vel[k]
			var dv := vel - v
			if dv.length_squared() < 100.0:
				continue
			var t := -(pos - p).dot(dv) / dv.length_squared()
			if t < 0.08 or t > 6.0:
				continue
			var axis: Vector3 = ix.motion_dir[k]
			var d := (pos + vel * t) - (p + v * t)
			var reach := bound + accel * (0.5 * t * t)
			if (d - axis * d.dot(axis)).length_squared() <= reach * reach:
				checked += 1
				if k not in kept:
					printerr("FAIL missing motion ", pm.rail_uid[k], " at ", elapsed)
					return false
		# The controller may append a zero-age shot between index and AI.
		_append(pm, 100 + step, pos - Vector3.RIGHT * 10000.0, Vector3.RIGHT * 10000.0, 0.0)
		if elapsed >= 0.60:
			pos.x += 200000.0
			vel.y += 1000.0
		var actual := _controls(ai, ship, pos, vel, accel)
		ix.motion_dir.clear()  # Force the complete live-source path.
		if actual != _controls(ai, ship, pos, vel, accel):
			printerr("FAIL changed controls after serial append")
			return false
	ship.free()
	if not reused or not pruned or checked == 0:
		printerr("FAIL shortlist fixture did not exercise the cache")
		return false
	return true


func _append(pm, uid: int, p: Vector3, v: Vector3, age: float) -> void:
	pm.rail_pos.append(p)
	pm.rail_vel.append(v)
	pm.rail_fac.append(1)
	pm.rail_uid.append(uid)
	pm.rail_age.append(age)


func _controls(ai, ship, pos: Vector3, vel: Vector3, accel: float) -> Array:
	ship.ctl_rcs = Vector3.ZERO
	ship.ctl_burn_g = 1.0
	ship.ctl_face = Vector3.FORWARD
	ship.ctl_steer = false
	ai._evade_incoming_rail(pos, vel, Basis.IDENTITY, Vector3.FORWARD, 0, accel, 9.0, 12.0, false)
	return [ship.ctl_burn_g, ship.ctl_rcs, ship.ctl_face, ship.ctl_steer]
