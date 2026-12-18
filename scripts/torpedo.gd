class_name Torpedo
extends Node3D
## Fusion-drive torpedo with zero-effort-miss guidance, arming delay,
## proximity fuse and a blast warhead. Stepped by Battle.

const ACCEL := 40.0 * 9.81
const ACCEL_SQ := ACCEL * ACCEL
const FUEL := 60.0
const IGNITION := 0.8            # s of cold coast out of the tube before the drive lights
const PLUME_LENGTH := 16.0
const BODY_LENGTH := 5.0
const WAKE_STEP := 0.08          # s between wake samples (Effects.torpedo_wake)
const WAKE_LIFE := 1.2           # s a stretch of wake glows
const ARM := 2.5
const PROX := 14.0
const BLAST_R := 48.0
const BLAST_DMG := 2800.0
const MASS_T := 0.4            # what it hands wreckage it slams into
const LIFETIME := 150.0
const MAX_CLOSING := 4500.0      # guidance stops accelerating along the LOS past this
const JINK_RANGE := 9000.0       # terminal evasive maneuvering against PDC fire
const JINK_FRAC := 0.35
const ECM_RANGE := 16000.0       # the target's jamming works on the seeker inside this range
const ECM_RANGE_SQ := ECM_RANGE * ECM_RANGE
const BURN_THROUGH := 1500.0     # closer than this the seeker burns through the jamming
const BURN_THROUGH_SQ := BURN_THROUGH * BURN_THROUGH
const ECM_BREAK_RATE := 0.06     # chance per second of a broken lock at ECM strength 1
const STEALTH_SEEK := 5000.0     # the seeker only finds a hidden (stealth) target inside this range
const STEALTH_SEEK_SQ := STEALTH_SEEK * STEALTH_SEEK

var battle: Node
var shooter: Ship
var target: Ship
var faction_id: int
var velocity := Vector3.ZERO
var accel_vec := Vector3.ZERO
var prev_position := Vector3.ZERO
var sim_pos := Vector3.ZERO      # thread-safe cached position updated on main thread
var sim_basis := Basis.IDENTITY  # cached orientation to avoid Node3D transform getters
var age := 0.0
var fuel := FUEL
var alive := true
var burning := false
var uid := 0   # unique per torpedo; PDC rounds fired at it refer to it by this

static var _next_uid := 0
static var _hit_cands: Array = []   # shared single-thread broadphase scratch
var _jink := Vector3.ZERO
var _jink_t := 0.0
var _spoofed := false
var _ignited := false
var _coast_puff_done := false
var _last_look := Vector3.ZERO
var lost_lock := 0.0   # seconds left coasting after the target's ECM broke the lock
var _plume: MeshInstance3D
var _wake_head: MeshInstance3D
var _wake_drift := Vector3.ZERO   # the launching ship's velocity: the frame the wake is laid in
var _wake_at := Vector3.ZERO      # last wake sample and its battle time (< 0: no wake being laid)
var _wake_t := -1.0

static var _body_mesh: Mesh
static var _plume_mesh: Mesh
static var _plume_mat: Material
static var _wake_head_mesh: Mesh
static var _wake_head_pool_mat: ShaderMaterial


## Share the same resources across local and remote instances. Initialize
## all three together, including the wake needed after a client round.
static func prepare_meshes() -> void:
	if _body_mesh != null:
		return
	var cm := CapsuleMesh.new()
	cm.radius = 0.55
	cm.height = BODY_LENGTH
	cm.radial_segments = 8
	cm.rings = 2
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.25, 0.25, 0.27)
	m.metallic = 0.7
	cm.material = m
	_body_mesh = cm
	# As on the show: a fat golden plume, white-hot at the nozzle and
	# cooling to orange, trailing a golden wake that reads as a missile
	# from afar. Both fleets' torpedoes look alike; the HUD tells them apart.
	var pm := CylinderMesh.new()
	pm.top_radius = 0.45
	pm.bottom_radius = 2.4
	pm.height = 1.0
	pm.radial_segments = 8
	pm.cap_top = false
	pm.cap_bottom = false
	_plume_mesh = pm
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/plume.gdshader")
	sm.set_shader_parameter("intensity", 1.6)
	sm.set_shader_parameter("core_color", Color(1.0, 0.96, 0.8))
	sm.set_shader_parameter("edge_color", Color(1.0, 0.72, 0.25))
	sm.set_shader_parameter("tail_color", Color(1.0, 0.52, 0.12))
	sm.set_shader_parameter("tail_mix", 1.0)
	sm.set_shader_parameter("pinch_strength", 0.22)
	_plume_mat = sm
	var wm := QuadMesh.new()
	wm.size = Vector2.ONE
	var ws := ShaderMaterial.new()
	ws.shader = preload("res://shaders/torp_wake_head.gdshader")
	ws.set_shader_parameter(&"life", WAKE_LIFE)
	wm.material = ws
	_wake_head_mesh = wm
	var wp := ShaderMaterial.new()
	wp.shader = preload("res://shaders/torp_wake_head_pool.gdshader")
	wp.set_shader_parameter(&"life", WAKE_LIFE)
	_wake_head_pool_mat = wp
	# Force lazy mesh uploads and the material variants during loading.
	if DisplayServer.get_name() != "headless":
		cm.get_rid()
		pm.get_rid()
		wm.get_rid()
		sm.get_rid()
		m.get_rid()
		ws.get_rid()
		wp.get_rid()


func setup(p_battle: Node, p_shooter: Ship, p_target: Ship, pos: Vector3, vel: Vector3) -> void:
	battle = p_battle
	_next_uid += 1
	uid = _next_uid
	shooter = p_shooter
	target = p_target
	faction_id = shooter.faction_id
	fuel = FUEL * float(shooter.def.tech.torp_range)
	position = pos
	prev_position = pos
	sim_pos = pos
	velocity = vel
	_wake_drift = shooter.velocity
	burning = false
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	prepare_meshes()
	# Rendered via RenderLod's 3 shared MultiMesh pools (body, plume, wake head)
	# using interpolated prev_position -> position: 0 child nodes and 3 draws total.
	# Cold-launch pressurized gas puff out of the torpedo tube.
	var rel_v := vel - shooter.velocity
	var launch_dir := rel_v.normalized() if rel_v.length_squared() > 1.0 else shooter.forward()
	battle.effects.torpedo_launch_puff(pos, shooter.velocity, launch_dir)


## Lightweight client-side visual torpedo (no guidance/damage simulation).
func setup_visual_remote(p_battle: Node, p_uid: int, p_fac: int, pos: Vector3, vel: Vector3) -> void:
	battle = p_battle
	uid = p_uid
	faction_id = p_fac
	position = pos
	prev_position = pos
	sim_pos = pos
	velocity = vel
	burning = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	prepare_meshes()


func step(dt: float) -> void:
	if not alive:
		return
	age += dt
	var pos := position
	prev_position = pos
	var a := Vector3.ZERO
	if age > IGNITION and fuel > 0.0:
		if target == null or target.is_out():
			target = _reacquire(pos)
		if target != null and _seeker_locked(pos, dt):
			a = _guidance(pos, dt)
			fuel -= dt
	accel_vec = a
	velocity += a * dt
	pos += velocity * dt
	position = pos
	sim_pos = pos
	var a2 := a.length_squared()
	var look := a if a2 > 1.0 else velocity
	var look2 := a2 if a2 > 1.0 else look.length_squared()
	if look2 > 1e-4:
		var look_dir := look / sqrt(look2)
		if look_dir.dot(_last_look) < 0.9998:
			_last_look = look_dir
			var up := Vector3.UP if absf(look_dir.y) < 0.95 else Vector3.RIGHT
			var nb := Basis.looking_at(look_dir, up)
			sim_basis = nb
			global_basis = nb
	var is_burning := a2 > 0.0
	if not _ignited and not is_burning and not _coast_puff_done and age >= IGNITION * 0.5:
		_coast_puff_done = true
		battle.effects.torpedo_coast_puff(pos, velocity, sim_basis.y)
	if is_burning != burning:
		burning = is_burning
		if is_burning and not _ignited:
			_ignited = true
			battle.effects.torpedo_ignition(pos, velocity, sim_basis.z)
	_lay_wake(is_burning, dt)
	if age > ARM:
		_check_hits(pos, dt)
	if alive and age > LIFETIME:
		kill(false)


## Samples the wake every WAKE_STEP while the drive burns, and closes it when
## the drive cuts. Samples are taken at the tick's start (prev_position): the
## rendered frame lies between the tick's start and end, so a sample never
## shows ahead of the torpedo.
func _lay_wake(is_burning: bool, dt: float) -> void:
	var t: float = battle.time - dt
	if is_burning and _wake_t >= 0.0 and t - _wake_t < WAKE_STEP:
		return
	var nozzle := prev_position + sim_basis.z * (BODY_LENGTH * 0.5)
	if _wake_t >= 0.0:
		battle.effects.torpedo_wake(_wake_at, _wake_t, nozzle, t, _wake_drift)
	if is_burning:
		_wake_at = nozzle
		_wake_t = t
	else:
		_wake_t = -1.0


func _guidance(pos: Vector3, dt: float) -> Vector3:
	var r := target.aim_point() - pos
	var d2 := r.length_squared()
	if d2 < 1.0:
		return Vector3.ZERO
	var d := sqrt(d2)
	var los := r / d
	var vr := target.velocity - velocity
	var closing := -vr.dot(los)
	var tgo := (-closing + sqrt(maxf(closing * closing + 2.0 * ACCEL * d, 0.0))) / ACCEL
	if tgo < 0.05:
		tgo = 0.05
	var zem := r + vr * tgo + target.accel * (0.5 * tgo * tgo)
	var a_cmd := zem * (3.0 / (tgo * tgo))
	var lateral := a_cmd - los * a_cmd.dot(los)
	var lat2 := lateral.length_squared()
	if lat2 >= ACCEL_SQ:
		return lateral * (ACCEL / sqrt(lat2))
	var fwd := 0.0 if closing > MAX_CLOSING else sqrt(ACCEL_SQ - lat2)
	var a := lateral + los * fwd
	# Terminal evasion: random lateral jinks spoil PDC firing solutions.
	if d < JINK_RANGE and d > 600.0:
		_jink_t -= dt
		if _jink_t <= 0.0:
			_jink_t = randf_range(0.2, 0.45)
			var perp := los.cross(Vector3.UP if absf(los.y) < 0.9 else Vector3.RIGHT).normalized()
			_jink = perp.rotated(los, randf() * TAU) * (ACCEL * JINK_FRAC)
		a = (a + _jink).limit_length(ACCEL * 1.1)
	return a


## Seeker vs. the target's jamming and stealth. A broken lock leaves the
## torpedo coasting (drive cut, no jinking) until it reacquires a couple of
## seconds later; a hidden target is only found close in.
func _seeker_locked(pos: Vector3, dt: float) -> bool:
	if lost_lock > 0.0:
		lost_lock -= dt
		return false
	var d2 := pos.distance_squared_to(target.sim_pos)
	if target.hidden and d2 > STEALTH_SEEK_SQ:
		return false
	if d2 < ECM_RANGE_SQ and d2 > BURN_THROUGH_SQ and randf() < target.ecm_strength() * ECM_BREAK_RATE * dt:
		lost_lock = randf_range(1.5, 3.5)
		if not _spoofed:   # stats count torpedoes, not individual lock breaks
			_spoofed = true
			battle.on_torpedo_spoofed(self)
		return false
	return true


func _reacquire(pos: Vector3) -> Ship:
	var best: Ship = null
	var best_d2 := 40000.0 * 40000.0
	var index: ShipIndex = battle.index
	var efac := 1 - faction_id
	var epos: PackedVector3Array = index.seen_pos[efac]
	var eships: Array = index.seen[efac]
	var best_i := -1
	for i in epos.size():
		var d2 := epos[i].distance_squared_to(pos)
		if d2 < best_d2:
			best_d2 = d2
			best_i = i
	if best_i >= 0:
		best = eships[best_i]
	return best


## Fast-path step using precomputed C++17 ZEM guidance, ECM/jink rolls,
## kinematics, and ship+wreck broadphase results from `FleetBatch.run_torpedoes()`.
func step_from_batch(dt: float, new_pos: Vector3, new_vel: Vector3, new_acc: Vector3,
		new_jink: Vector3, new_fuel: float, new_jink_t: float, new_lost_lock: float, flags: int) -> void:
	if not alive:
		return
	var prev_p := sim_pos
	prev_position = prev_p
	age += dt
	lost_lock = new_lost_lock
	if (flags & 4) != 0 and not _spoofed:
		_spoofed = true
		battle.on_torpedo_spoofed(self)
	if (flags & 8) != 0:
		_jink = new_jink
	fuel = new_fuel
	_jink_t = new_jink_t
	accel_vec = new_acc
	velocity = new_vel
	position = new_pos
	sim_pos = new_pos
	var a2 := new_acc.length_squared()
	var look := new_acc if a2 > 1.0 else new_vel
	var look2 := a2 if a2 > 1.0 else look.length_squared()
	if look2 > 1e-4:
		var look_dir := look / sqrt(look2)
		if look_dir.dot(_last_look) < 0.9998:
			_last_look = look_dir
			var up := Vector3.UP if absf(look_dir.y) < 0.95 else Vector3.RIGHT
			var nb := Basis.looking_at(look_dir, up)
			sim_basis = nb
			basis = nb
	var is_burning := a2 > 0.0
	if not _ignited and not is_burning and not _coast_puff_done and age >= IGNITION * 0.5:
		_coast_puff_done = true
		battle.effects.torpedo_coast_puff(new_pos, new_vel, sim_basis.y)
	if is_burning != burning:
		burning = is_burning
		if is_burning and not _ignited:
			_ignited = true
			battle.effects.torpedo_ignition(new_pos, new_vel, sim_basis.z)
	_lay_wake(is_burning, dt)
	if age > ARM:
		var hit_wreck := ((flags & 16) != 0) and _check_wreck_hits(new_pos)
		if not hit_wreck and (flags & 2) != 0:
			if (flags & 32) != 0:
				_check_single_ship_hit(battle.ships[flags >> 6], new_pos, dt)
			else:
				_check_ship_hits(new_pos, dt)
	if alive and age > LIFETIME:
		kill(false)


func _check_single_ship_hit(o: Ship, pos: Vector3, dt: float) -> void:
	if o.alive and o.faction_id == faction_id:
		return
	if battle._batch != null and battle._batch.fleet_pose_valid and o._pose_tick != battle._batch._kin_tick:
		battle._batch.sync_ship_pose(o)
	var op := o.sim_pos
	var index: ShipIndex = battle.index
	var v_len := velocity.length()
	var idx_age := maxf(dt, (battle.time - index._last_tick) + dt) if index._last_tick > 0.0 else dt
	var ship_step := index.max_speed * idx_age
	var seg_len := (pos - prev_position).length()
	var broad := o.radius + PROX + seg_len + ship_step + (v_len + index.max_speed) * 0.02
	if op.distance_squared_to(pos) > broad * broad:
		return
	var reach := o.radius + PROX + velocity.distance_to(o.velocity) * 0.02
	if Ballistics.point_segment_distance(op, prev_position + (op - o.prev_position), pos) > reach:
		return
	var h := o.hit_test(prev_position, pos)
	if not h.is_empty():
		_detonate(o, h.point, bool(h.get("open_breach", false)))
		return
	if o.alive and o == target:
		var pr := o.proximity(prev_position, pos)
		if pr[0] < PROX:
			_detonate(o, pr[1])


func _check_hits(pos: Vector3, dt: float) -> void:
	if _check_wreck_hits(pos):
		return
	_check_ship_hits(pos, dt)


func _check_ship_hits(pos: Vector3, dt: float) -> void:
	# Candidates from the tick-start index: widen its radius by how far ships
	# (and this torpedo) can have moved since, and by the largest reach below.
	var index: ShipIndex = battle.index
	var v_len := velocity.length()
	var idx_age := maxf(dt, (battle.time - index._last_tick) + dt) if index._last_tick > 0.0 else dt
	var ship_step := index.max_speed * idx_age
	var seg_len := (pos - prev_position).length()
	var seg := seg_len + ship_step
	var r := index.max_radius + PROX + (v_len + index.max_speed) * 0.02 + seg + ship_step
	if not index.query_near(pos, r, _hit_cands):
		return
	var base_pad := PROX + seg_len + ship_step
	for s in _hit_cands:
		var o: Ship = s
		if o.alive and o.faction_id == faction_id:
			continue
		if battle._batch != null and battle._batch.fleet_pose_valid and o._pose_tick != battle._batch._kin_tick:
			battle._batch.sync_ship_pose(o)
		var op := o.sim_pos
		# Cheap squared-distance reject before computing relative velocity sqrt or segment distance.
		var broad := o.radius + base_pad + (v_len + index.max_speed) * 0.02
		if op.distance_squared_to(pos) > broad * broad:
			continue
		var reach := o.radius + PROX + velocity.distance_to(o.velocity) * 0.02
		if Ballistics.point_segment_distance(op, prev_position + (op - o.prev_position), pos) > reach:
			continue
		var h := o.hit_test(prev_position, pos)
		if not h.is_empty():
			_hit_cands.clear()
			_detonate(o, h.point, bool(h.get("open_breach", false)))
			return
		if o.alive and o == target:
			var pr := o.proximity(prev_position, pos)
			if pr[0] < PROX:
				_hit_cands.clear()
				_detonate(o, pr[1])
				return
	_hit_cands.clear()


## Torn-off wreckage in its path stops it (either fleet's): it detonates
## against the piece. Returns true if it did.
func _check_wreck_hits(pos: Vector3) -> bool:
	var fx: Effects = battle.effects
	var has_wrecks := not fx._wreck_cells.is_empty()
	var has_tears := fx._tear_free_count > 0
	if not has_wrecks and not has_tears:
		return false
	if has_wrecks:
		var seg_len := (pos - prev_position).length()
		for fr: ShipFragment in fx.wreck_near(pos):
			if not fr.alive:
				continue
			var reach := fr.radius + seg_len + (fr.position - fr.prev_position).length()
			if fr.position.distance_squared_to(pos) > reach * reach:
				continue
			var h := fr.hit_test(prev_position, pos)
			if h.is_empty():
				continue
			var wp: Vector3 = fr.position + fr.basis * (h.point as Vector3)
			fr.impulse((velocity - fr.velocity) * MASS_T, wp)
			fx.warhead(wp, fr.velocity)
			fx.debris(wp, fr.velocity, 10, 1.2, fr.livery)
			kill(true)
			return true
	if has_tears:
		var tb_lo: Vector3 = fx._tear_free_bounds.position - Vector3(2.5, 2.5, 2.5)
		var tb_hi: Vector3 = fx._tear_free_bounds.end + Vector3(2.5, 2.5, 2.5)
		if maxf(prev_position.x, pos.x) >= tb_lo.x and minf(prev_position.x, pos.x) <= tb_hi.x \
				and maxf(prev_position.y, pos.y) >= tb_lo.y and minf(prev_position.y, pos.y) <= tb_hi.y \
				and maxf(prev_position.z, pos.z) >= tb_lo.z and minf(prev_position.z, pos.z) <= tb_hi.z:
			var tc_wp: Vector3 = fx.hit_tear_chunk(prev_position, pos, -1, velocity, 1.0 / Engine.physics_ticks_per_second, shooter, true)
			if tc_wp != Vector3.INF:
				kill(true)
				return true
	return false


func _detonate(o: Ship, local_point: Vector3, open_breach := false) -> void:
	if battle._batch != null and battle._batch.fleet_pose_valid and (o._xf_stale or o._pose_tick != battle._batch._kin_tick):
		battle._batch.sync_ship_pose(o, true)
	var wp := o.sim_pos + o.sim_basis * local_point
	var rep := o.take_blast(local_point, BLAST_R, BLAST_DMG, shooter, open_breach)
	battle.effects.warhead(wp, o.velocity)
	battle.effects.debris(wp, o.velocity, 20, 1.45, o.def.livery)
	if is_instance_valid(o):
		var scar_sz := clampf(maxf(BLAST_R * 0.78, o.length * 0.15), 12.0, 48.0)
		battle.effects.blast_scars(o, local_point, scar_sz, 1.0)
	if o.alive:
		battle.on_torpedo_hit(self, o, rep, local_point)
	kill(true)


## Destroys the torpedo. `detonated` = warhead went off (vs. shot down / fizzled).
func kill(detonated: bool) -> void:
	if not alive:
		return
	alive = false
	burning = false
	visible = false
	if _wake_t >= 0.0:   # the wake up to here outlives the torpedo
		battle.effects.torpedo_wake(_wake_at, _wake_t, position + global_basis * Vector3(0.0, 0.0, BODY_LENGTH * 0.5), battle.time, _wake_drift)
		_wake_t = -1.0
	if not detonated:
		battle.effects.torpedo_puff(position, velocity)
