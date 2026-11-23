class_name Torpedo
extends Node3D
## Fusion-drive torpedo with zero-effort-miss guidance, arming delay,
## proximity fuse and a blast warhead. Stepped by Battle.

const ACCEL := 40.0 * 9.81
const FUEL := 60.0
const IGNITION := 0.8            # s of cold coast out of the tube before the drive lights
const PLUME_LENGTH := 16.0
const BODY_LENGTH := 5.0
const WAKE_STEP := 0.08          # s between wake samples (Effects.torpedo_wake)
const WAKE_LIFE := 1.2           # s a stretch of wake glows
const ARM := 2.5
const PROX := 14.0
const BLAST_R := 32.0
const BLAST_DMG := 950.0
const LIFETIME := 150.0
const MAX_CLOSING := 4500.0      # guidance stops accelerating along the LOS past this
const JINK_RANGE := 9000.0       # terminal evasive maneuvering against PDC fire
const JINK_FRAC := 0.35
const ECM_RANGE := 16000.0       # the target's jamming works on the seeker inside this range
const BURN_THROUGH := 1500.0     # closer than this the seeker burns through the jamming
const ECM_BREAK_RATE := 0.06     # chance per second of a broken lock at ECM strength 1
const STEALTH_SEEK := 5000.0     # the seeker only finds a hidden (stealth) target inside this range

var battle: Node
var shooter: Ship
var target: Ship
var faction_id: int
var velocity := Vector3.ZERO
var accel_vec := Vector3.ZERO
var prev_position := Vector3.ZERO
var age := 0.0
var fuel := FUEL
var alive := true
var uid := 0   # unique per torpedo; PDC rounds fired at it refer to it by this

static var _next_uid := 0
var _jink := Vector3.ZERO
var _jink_t := 0.0
var _spoofed := false
var _ignited := false
var _coast_puff_done := false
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
	velocity = vel
	_wake_drift = shooter.velocity
	if _body_mesh == null:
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
	var body := MeshInstance3D.new()
	body.mesh = _body_mesh
	body.rotation.x = PI * 0.5
	add_child(body)
	_plume = MeshInstance3D.new()
	_plume.mesh = _plume_mesh
	_plume.material_override = _plume_mat
	_plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Unit cone along +Y (nozzle end) turned to trail behind (+Z), stretched.
	_plume.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5) * Basis.from_scale(Vector3(1, PLUME_LENGTH, 1)),
		Vector3(0, 0, BODY_LENGTH * 0.5 + PLUME_LENGTH * 0.5))
	add_child(_plume)
	_plume.visible = false
	# The wake from its last sample up to the torpedo (placed on the GPU; the
	# older wake is in Effects).
	_wake_head = MeshInstance3D.new()
	_wake_head.mesh = _wake_head_mesh
	_wake_head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wake_head.extra_cull_margin = 16384.0
	_wake_head.visible = false
	_wake_head.set_instance_shader_parameter(&"drift", _wake_drift)
	add_child(_wake_head)
	# Cold-launch pressurized gas puff out of the torpedo tube.
	var rel_v := vel - shooter.velocity
	var launch_dir := rel_v.normalized() if rel_v.length_squared() > 1.0 else shooter.forward()
	battle.effects.torpedo_launch_puff(pos, shooter.velocity, launch_dir)


func step(dt: float) -> void:
	if not alive:
		return
	age += dt
	prev_position = position
	var a := Vector3.ZERO
	if age > IGNITION and fuel > 0.0:
		if target == null or target.is_out():
			target = _reacquire()
		if target != null and _seeker_locked(dt):
			a = _guidance()
			fuel -= dt
	accel_vec = a
	velocity += a * dt
	position += velocity * dt
	var look := a if a.length_squared() > 1.0 else velocity
	if look.length_squared() > 1e-4:
		var up := Vector3.UP if absf(look.normalized().y) < 0.95 else Vector3.RIGHT
		global_basis = Basis.looking_at(look.normalized(), up)
	var burning := a != Vector3.ZERO
	if not _ignited and not burning and not _coast_puff_done and age >= IGNITION * 0.5:
		_coast_puff_done = true
		battle.effects.torpedo_coast_puff(position, velocity, global_basis.y)
	if burning != _plume.visible:
		_plume.visible = burning
		if burning and not _ignited:
			_ignited = true
			battle.effects.torpedo_ignition(position, velocity, global_basis.z)
	_lay_wake(burning, dt)
	if age > ARM:
		_check_hits()
	if alive and age > LIFETIME:
		kill(false)


## Samples the wake every WAKE_STEP while the drive burns, and closes it when
## the drive cuts. Samples are taken at the tick's start (prev_position): the
## rendered frame lies between the tick's start and end, so a sample never
## shows ahead of the torpedo.
func _lay_wake(burning: bool, dt: float) -> void:
	var t: float = battle.time - dt
	if burning and _wake_t >= 0.0 and t - _wake_t < WAKE_STEP:
		return
	if _wake_t >= 0.0:
		battle.effects.torpedo_wake(_wake_at, _wake_t, prev_position, t, _wake_drift)
	if burning:
		_wake_at = prev_position
		_wake_t = t
		_wake_head.set_instance_shader_parameter(&"tail", Vector4(_wake_at.x, _wake_at.y, _wake_at.z, _wake_t))
	else:
		_wake_t = -1.0
	_wake_head.visible = burning


func _guidance() -> Vector3:
	var r := target.aim_point() - position
	var d := r.length()
	if d < 1.0:
		return Vector3.ZERO
	var los := r / d
	var vr := target.velocity - velocity
	var closing := -vr.dot(los)
	var tgo := (-closing + sqrt(maxf(closing * closing + 2.0 * ACCEL * d, 0.0))) / ACCEL
	tgo = maxf(tgo, 0.05)
	var zem := r + vr * tgo + target.accel * (0.5 * tgo * tgo)
	var a_cmd := zem * (3.0 / (tgo * tgo))
	var lateral := a_cmd - los * a_cmd.dot(los)
	if lateral.length() >= ACCEL:
		return lateral.normalized() * ACCEL
	var fwd := sqrt(ACCEL * ACCEL - lateral.length_squared())
	if closing > MAX_CLOSING:
		fwd = 0.0
	var a := lateral + los * fwd
	# Terminal evasion: random lateral jinks spoil PDC firing solutions.
	if d < JINK_RANGE and d > 600.0:
		_jink_t -= get_physics_process_delta_time()
		if _jink_t <= 0.0:
			_jink_t = randf_range(0.2, 0.45)
			var perp := los.cross(Vector3.UP if absf(los.y) < 0.9 else Vector3.RIGHT).normalized()
			_jink = perp.rotated(los, randf() * TAU) * ACCEL * JINK_FRAC
		a = (a + _jink).limit_length(ACCEL * 1.1)
	return a


## Seeker vs. the target's jamming and stealth. A broken lock leaves the
## torpedo coasting (drive cut, no jinking) until it reacquires a couple of
## seconds later; a hidden target is only found close in.
func _seeker_locked(dt: float) -> bool:
	if lost_lock > 0.0:
		lost_lock -= dt
		return false
	var d := position.distance_to(target.position)
	if target.hidden and d > STEALTH_SEEK:
		return false
	if d < ECM_RANGE and d > BURN_THROUGH and randf() < target.ecm_strength() * ECM_BREAK_RATE * dt:
		lost_lock = randf_range(1.5, 3.5)
		if not _spoofed:   # stats count torpedoes, not individual lock breaks
			_spoofed = true
			battle.on_torpedo_spoofed(self)
		return false
	return true


func _reacquire() -> Ship:
	var best: Ship = null
	var best_d := 40000.0
	for s in battle.index.enemies_of(faction_id):
		var o: Ship = s
		var d := o.position.distance_to(position)
		if d < best_d:
			best_d = d
			best = o
	return best


func _check_hits() -> void:
	# Candidates from the tick-start index: widen its radius by how far ships
	# (and this torpedo) can have moved since, and by the largest reach below.
	var index: ShipIndex = battle.index
	var dt := get_physics_process_delta_time()
	var seg := (position - prev_position).length() + index.max_speed * dt
	var r := index.max_radius + PROX + (velocity.length() + index.max_speed) * 0.02 + seg + index.max_speed * dt
	for s in index.near(position, r):
		var o: Ship = s
		if o.faction_id == faction_id or not o.alive:
			continue
		var reach := o.radius + PROX + velocity.distance_to(o.velocity) * 0.02
		if Ballistics.point_segment_distance(o.position, prev_position + (o.position - o.prev_position), position) > reach:
			continue
		var h := o.hit_test(prev_position, position)
		if not h.is_empty():
			_detonate(o, h.point)
			return
		if o == target:
			var pr := o.proximity(prev_position, position)
			if pr[0] < PROX:
				_detonate(o, pr[1])
				return


func _detonate(o: Ship, local_point: Vector3) -> void:
	var wp := o.global_transform * local_point
	var rep := o.take_blast(local_point, BLAST_R, BLAST_DMG, shooter)
	battle.effects.warhead(wp)
	battle.effects.debris(wp, o.velocity, 10, 1.2, o.def.livery)
	if o.alive:
		var n := Vector3(local_point.x, local_point.y, 0.0)
		battle.effects.vent(o, local_point, n.normalized() if n.length() > 0.1 else Vector3.UP, 25.0)
		battle.effects.blast_scars(o, local_point, clampf(o.length * 0.1, 7.0, 36.0), 0.6)
	battle.on_torpedo_hit(self, o, rep)
	kill(true)


## Destroys the torpedo. `detonated` = warhead went off (vs. shot down / fizzled).
func kill(detonated: bool) -> void:
	if not alive:
		return
	alive = false
	visible = false
	if _wake_t >= 0.0:   # the wake up to here outlives the torpedo
		battle.effects.torpedo_wake(_wake_at, _wake_t, position, battle.time, _wake_drift)
		_wake_t = -1.0
	if not detonated:
		battle.effects.torpedo_puff(position)
