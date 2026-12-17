class_name ShipFragment
extends Node3D
## A piece torn off a ship (Ship.break_away): its hull sections and the guns,
## scars and vents that were on them, tumbling away as wreckage. It keeps the
## hit boxes of its sections, so rounds and torpedoes strike it like a hull
## (ProjectileManager, Torpedo), ships run into it (WreckCollisions) and its
## momentum takes the blow.
## The node sits at the piece's centre so it tumbles about that; `body`
## holds the piece in the ship space it came from.

const RELEASE_BLEND := 0.16

var velocity := Vector3.ZERO
var ang_vel := Vector3.ZERO
var body := Node3D.new()
var alive := true                   # false once dropped from the field (Effects.break_off)
var livery := ""
var parent: Ship = null             # torn from this ship; it ignores the piece until they part
var origin_ship_id := 0             # instance_id of original ship (for sibling fragment clearance)
var sibling_ignore: Dictionary = {} # fragment instance_id -> true until separated after birth
var mass_t := 1.0
var hull_boxes: Array[AABB] = []    # in this node's space
var hull_bounds := AABB()
var _armor_mesh: TriangleMesh
var _lost_cuts: Array = []          # pending analytic chunk-cut wounds until async clipped armor_mesh arrives
var _hull_origin := Vector3.ZERO
var radius := 0.0
var prev_position := Vector3.ZERO   # at the start of the last step()
var inertia := 1.0                  # scalar fallback (max principal inertia)
var inertia_body := Vector3.ONE     # t*m^2 principal diagonal in body space
var is_chunk := false               # true for standalone detached chunk fragments (evicted before macro wrecks)
var net_key := Vector3i.ZERO        # deterministic multiplayer identity: (ship_net_id, mask_or_chunk, is_chunk)
var _released_at := -1.0
var _unzip_delay := 0.0
var _remote_frame := Transform3D.IDENTITY
var _remote_ang_vel := Vector3.ZERO
var _blend_from := 0.0
var _coast_ticks := 0
var _flare_at := -1.0
var _flare_origin := Vector3.ZERO
var _flare_size := 0.0
var _vis_pin_owner: Node3D = null
var _vis_blend_t := -1.0
var _vis_blend_dur := 0.22
var _vis_blend_from_com := Transform3D.IDENTITY
var _vis_blend_rot_err := Quaternion.IDENTITY
var _vis_blend_vel := Vector3.ZERO
var _vis_blend_ang_vel := Vector3.ZERO
var _vis_blend_frame := 0
var _birth_pframe := -1
var _skip_step_pframe := -1
var _prev_hull_pose := Transform3D.IDENTITY
var _has_prev_hull := false


func _init() -> void:
	# Match the ship before Effects attaches any newly uploaded panels.
	process_priority = -1
	add_child(body)


## Sets the piece's hit boxes (`boxes` in the space of the ship it came from,
## whose `com` this node sits on) and its mass.
func set_hull(boxes: Array[AABB], com: Vector3, p_mass_t: float, armor_mesh: TriangleMesh) -> void:
	_armor_mesh = armor_mesh
	_hull_origin = com
	hull_boxes.clear()
	for b in boxes:
		hull_boxes.append(AABB(b.position - com, b.size))
	hull_bounds = hull_boxes[0] if not hull_boxes.is_empty() else AABB()
	radius = 0.0
	for b in hull_boxes:
		hull_bounds = hull_bounds.merge(b)
		for i in 8:
			radius = maxf(radius, b.get_endpoint(i).length())
	mass_t = maxf(p_mass_t, 1.0)
	var sz := hull_bounds.size.max(Vector3.ONE * 0.6)
	inertia_body = Vector3(
		mass_t * (sz.y * sz.y + sz.z * sz.z) / 12.0,
		mass_t * (sz.x * sz.x + sz.z * sz.z) / 12.0,
		mass_t * (sz.x * sz.x + sz.y * sz.y) / 12.0
	).max(Vector3.ONE * maxf(mass_t * 0.25, 0.5))
	inertia = maxf(inertia_body.x, maxf(inertia_body.y, inertia_body.z))
	prev_position = position
	if is_instance_valid(parent):
		_prev_hull_pose = Transform3D(parent.prev_basis, parent.prev_position)
		_has_prev_hull = true
	else:
		_prev_hull_pose = global_transform * Transform3D(Basis.IDENTITY, -_hull_origin)
		_has_prev_hull = true


## Use the battle clock on both peers. A late event must not restart the
## countdown, and a discarded piece leaves no independent timer behind.
func carry_flare(cue: Dictionary) -> void:
	var fx := get_parent() as Effects
	if not alive or fx == null or cue.at <= fx.battle.time:
		return
	_flare_at = cue.at
	_flare_origin = cue.origin
	_flare_size = cue.size


## Only clients receive a launch pose. Reliable events can precede the
## corresponding snapshot by several frames, especially while loading.
func sync_release(ship_pose: Transform3D, released_at: float, now: float, unzip_delay := 0.0) -> void:
	_remote_frame = ship_pose.translated_local(_hull_origin)
	_remote_ang_vel = ang_vel
	_released_at = released_at
	_unzip_delay = maxf(0.0, unzip_delay)
	_coast_ticks = 0
	_blend_from = maxf(released_at + _unzip_delay, now)


static func advance_spin(b: Basis, w: Vector3, ib: Vector3, dt: float) -> Array:
	if not w.is_finite():
		return [b, Vector3.ZERO]
	var w0_sq := w.length_squared()
	if w0_sq <= 1e-12 or dt <= 0.0:
		return [b, w]
	var wb := b.transposed() * w
	var l_b := Vector3(ib.x * wb.x, ib.y * wb.y, ib.z * wb.z)
	var dw_b := l_b.cross(wb)
	wb += Vector3(dw_b.x / maxf(ib.x, 0.1), dw_b.y / maxf(ib.y, 0.1), dw_b.z / maxf(ib.z, 0.1)) * dt
	var nw := b * wb
	if not nw.is_finite():
		return [b, w]
	# Prevent explicit-Euler spin blowup on thin plates over long battles.
	var max_w := minf(sqrt(w0_sq) * 1.02, 16.0)
	var w_len := nw.length()
	if w_len > max_w:
		nw *= max_w / w_len
		w_len = max_w
	if w_len > 1e-5:
		var ax := nw / w_len
		if ax.is_normalized():
			b = (Basis(ax, w_len * dt) * b).orthonormalized()
	return [b, nw]


func _remote_pose(now: float) -> Transform3D:
	if now < _released_at + _unzip_delay and is_instance_valid(parent):
		return parent.global_transform.translated_local(_hull_origin)
	var age := maxf(0.0, now - (_released_at + _unzip_delay))
	# Match the host's fixed-step translation AND anisotropic Euler precession,
	# including single-precision rounding far from the world origin.
	# Bound catch-up work after a stalled client or a clock correction.
	var tick := 1.0 / Engine.physics_ticks_per_second
	var elapsed := floori(age / tick)
	for i in range(_coast_ticks, mini(elapsed, _coast_ticks + 64)):
		_remote_frame.origin += velocity * tick
		var sp := advance_spin(_remote_frame.basis, _remote_ang_vel, inertia_body, tick)
		_remote_frame.basis = sp[0]
		_remote_ang_vel = sp[1]
		_coast_ticks += 1
	var rem := age - _coast_ticks * tick
	var pose := _remote_frame.translated(velocity * rem)
	if rem > 0.0:
		pose.basis = advance_spin(_remote_frame.basis, _remote_ang_vel, inertia_body, rem)[0]
	# Stay exactly on the visible hull until release. Ease out of the
	# interpolated parent over the first few frames, even for late arrivals.
	if now < _blend_from + RELEASE_BLEND and is_instance_valid(parent):
		if parent is Ship:
			(parent as Ship).sync_node_pose()
		var hull := parent.global_transform.translated_local(_hull_origin)
		return hull.interpolate_with(pose, smoothstep(0.0, RELEASE_BLEND, now - _blend_from))
	return pose


## Computes the exact frame-current visual world Transform3D of `owner_node`
## (either a Ship or another ShipFragment's `body`) regardless of `_process`
## tree traversal order, preventing 1-frame stale reads or tick-0 FTI jumps.
static func owner_visual_pose(owner_node: Node3D) -> Transform3D:
	if owner_node == null or not is_instance_valid(owner_node):
		return Transform3D.IDENTITY
	if owner_node is Ship:
		return (owner_node as Ship).get_interpolated_pose()
	var par := owner_node.get_parent()
	if par is ShipFragment and (par as ShipFragment).body == owner_node:
		return (par as ShipFragment).get_visual_body_pose()
	return owner_node.get_global_transform_interpolated() if owner_node.is_physics_interpolated_and_enabled() else owner_node.global_transform


## Returns the authoritative physics-tick world Transform3D of `owner_node`
## (never an interpolated `top_level` visual pose).
static func owner_phys_pose(owner_node: Node3D) -> Transform3D:
	if owner_node == null or not is_instance_valid(owner_node):
		return Transform3D.IDENTITY
	if owner_node is Ship:
		var os := owner_node as Ship
		return Transform3D(os.sim_basis, os.sim_pos)
	var par := owner_node.get_parent()
	if par is ShipFragment and (par as ShipFragment).body == owner_node:
		var pf := par as ShipFragment
		return pf.global_transform * Transform3D(Basis.IDENTITY, -pf._hull_origin)
	return owner_node.global_transform


## Returns the previous physics-tick world Transform3D of `owner_node` for
## continuous TearChunk interpolation across birth and release transitions.
static func owner_prev_pose(owner_node: Node3D) -> Transform3D:
	if owner_node == null or not is_instance_valid(owner_node):
		return Transform3D.IDENTITY
	if owner_node is Ship:
		var os := owner_node as Ship
		return Transform3D(os.prev_basis, os.prev_position)
	var par := owner_node.get_parent()
	if par is ShipFragment and (par as ShipFragment).body == owner_node:
		var pf := par as ShipFragment
		if pf._has_prev_hull:
			return pf._prev_hull_pose
		return pf.global_transform * Transform3D(Basis.IDENTITY, -pf._hull_origin)
	return owner_node.global_transform


## Returns this fragment's exact frame-current visual body Transform3D on demand.
func get_visual_body_pose() -> Transform3D:
	if _vis_pin_owner != null:
		if is_instance_valid(_vis_pin_owner) and not _vis_pin_owner.is_queued_for_deletion():
			return owner_visual_pose(_vis_pin_owner)
		return body.global_transform
	if _vis_blend_t >= 0.0:
		if Engine.get_process_frames() == _vis_blend_frame:
			return _vis_blend_from_com * Transform3D(Basis.IDENTITY, -_hull_origin)
		var target_com := get_global_transform_interpolated()
		var alpha := smoothstep(0.0, _vis_blend_dur, _vis_blend_t)
		var cur_origin := _vis_blend_from_com.origin.lerp(target_com.origin, alpha)
		var q_rem := Quaternion.IDENTITY.slerp(_vis_blend_rot_err, 1.0 - alpha)
		var cur_basis := (target_com.basis * Basis(q_rem)).orthonormalized()
		return Transform3D(cur_basis, cur_origin) * Transform3D(Basis.IDENTITY, -_hull_origin)
	if is_processing() and is_instance_valid(parent) and (parent.is_physics_interpolated_and_enabled() or parent._proc_interp_hold):
		var p_xf := owner_visual_pose(parent)
		if (p_xf.origin + p_xf.basis * _hull_origin).distance_squared_to(position) <= 40000.0:
			return p_xf
	var self_xf := get_global_transform_interpolated() if is_physics_interpolated_and_enabled() else global_transform
	return self_xf * Transform3D(Basis.IDENTITY, -_hull_origin)


## Keeps a detached rider-bearing fragment's visible body locked to its parent
## hull until its extracted 3D armor plate + parent hull hole upload atomically,
## so turrets never disappear or float during async extraction while physical
## kinematics remain 100% deterministic for multiplayer parity.
func pin_visual_to_owner(owner_node: Node3D) -> void:
	if owner_node == null or not is_instance_valid(owner_node):
		return
	_vis_pin_owner = owner_node
	_vis_blend_t = -1.0
	body.visible = true
	body.top_level = true
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	body.global_transform = owner_visual_pose(owner_node)
	set_process(true)


## Unpins the visible body on the exact frame the parent hole opens, starting
## at the exact opening pose (0.0 m / 0.0 deg initial error) and smoothly
## easing in COM space (zero lever-arm swing!) onto the physical trajectory.
func release_visual_pin() -> void:
	if _vis_pin_owner == null:
		return
	var pin_pose: Transform3D
	var owner_v := velocity
	var owner_w := Vector3.ZERO
	var owner_center := Vector3.ZERO
	if is_instance_valid(_vis_pin_owner) and not _vis_pin_owner.is_queued_for_deletion():
		pin_pose = owner_visual_pose(_vis_pin_owner)
		if _vis_pin_owner is Ship:
			var ps := _vis_pin_owner as Ship
			owner_v = ps.velocity
			owner_w = ps.ang_vel
			owner_center = pin_pose.origin
		else:
			if _vis_pin_owner.get_parent() is ShipFragment:
				var pf := _vis_pin_owner.get_parent() as ShipFragment
				owner_v = pf.velocity
				owner_w = pf.ang_vel
				owner_center = (pin_pose * Transform3D(Basis.IDENTITY, pf._hull_origin)).origin
	else:
		pin_pose = body.global_transform
	_vis_blend_from_com = pin_pose * Transform3D(Basis.IDENTITY, _hull_origin)
	var target_com0 := get_global_transform_interpolated()
	var sep_d := _vis_blend_from_com.origin.distance_to(target_com0.origin)
	# Scale blend duration so closing speed stays well below forward motion (no world-space reversal).
	_vis_blend_dur = clampf(maxf(0.22, 2.4 * sep_d / maxf(owner_v.length(), 25.0)), 0.22, 0.90)
	# Capture fixed initial release-relative rotation offset (always in shortest
	# hemisphere, w >= 0) so decaying it to IDENTITY over the blend can NEVER
	# cross 180 deg or flip hemispheres regardless of spin speed or delay.
	var q_err := (target_com0.basis.inverse() * _vis_blend_from_com.basis).orthonormalized().get_rotation_quaternion()
	if q_err.w < 0.0:
		q_err = -q_err
	_vis_blend_rot_err = q_err
	_vis_blend_vel = owner_v + owner_w.cross(_vis_blend_from_com.origin - owner_center)
	_vis_blend_ang_vel = owner_w
	_vis_blend_frame = Engine.get_process_frames()
	_vis_pin_owner = null
	_vis_blend_t = 0.0
	body.visible = true
	body.top_level = true
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	body.global_transform = pin_pose
	set_process(true)


## On release the hull is rendered between its last two poses. A newly
## spawned body has no such history, so draw it on that same hull until
## the first independent physics step. Leave the collider at release.
func match_hull() -> void:
	if _vis_pin_owner != null or _vis_blend_t >= 0.0:
		return
	if is_instance_valid(parent) and (parent.is_physics_interpolated_and_enabled() or parent._proc_interp_hold):
		var p_xf := owner_visual_pose(parent)
		if (p_xf.origin + p_xf.basis * _hull_origin).distance_squared_to(position) > 40000.0:
			return
		body.top_level = true
		body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		body.global_transform = p_xf


func _process(dt: float) -> void:
	if _vis_pin_owner != null:
		if is_instance_valid(_vis_pin_owner) and not _vis_pin_owner.is_queued_for_deletion():
			body.global_transform = owner_visual_pose(_vis_pin_owner)
		return
	if _vis_blend_t >= 0.0:
		if Engine.get_process_frames() == _vis_blend_frame:
			body.global_transform = _vis_blend_from_com * Transform3D(Basis.IDENTITY, -_hull_origin)
			return
		_vis_blend_t += dt
		_vis_blend_from_com.origin += _vis_blend_vel * dt
		var target_com := get_global_transform_interpolated()
		var alpha := smoothstep(0.0, _vis_blend_dur, _vis_blend_t)
		var cur_origin := _vis_blend_from_com.origin.lerp(target_com.origin, alpha)
		var q_rem := Quaternion.IDENTITY.slerp(_vis_blend_rot_err, 1.0 - alpha)
		var cur_basis := (target_com.basis * Basis(q_rem)).orthonormalized()
		body.global_transform = Transform3D(cur_basis, cur_origin) * Transform3D(Basis.IDENTITY, -_hull_origin)
		if _vis_blend_t >= _vis_blend_dur:
			_vis_blend_t = -1.0
			body.top_level = false
			body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
			body.transform = Transform3D(Basis.IDENTITY, -_hull_origin)
			body.reset_physics_interpolation()
			_suppress_shutter_if_near()
			set_process(false)
		return
	match_hull()


func _suppress_shutter_if_near() -> void:
	if not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam != null and global_position.distance_squared_to(cam.global_position) < 25000000.0:
		ShipBuilder._ORBITAL_LENS.suppress_shutter(2)


func step(dt: float) -> void:
	var cur_pf := Engine.get_physics_frames()
	if _skip_step_pframe == cur_pf:
		prev_position = position
		return
	if _birth_pframe < cur_pf and is_processing() and _vis_pin_owner == null and _vis_blend_t < 0.0:
		set_process(false)
		if body.top_level:
			body.top_level = false
			body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
			body.transform = Transform3D(Basis.IDENTITY, -_hull_origin)
			body.reset_physics_interpolation()
			_suppress_shutter_if_near()
	prev_position = position
	_prev_hull_pose = global_transform * Transform3D(Basis.IDENTITY, -_hull_origin)
	_has_prev_hull = true
	if _released_at >= 0.0:
		global_transform = _remote_pose((get_parent() as Effects).battle.time)
	else:
		position += velocity * dt
		var sp := advance_spin(basis, ang_vel, inertia_body, dt)
		basis = sp[0]
		ang_vel = sp[1]
	if _flare_at >= 0.0:
		var fx := get_parent() as Effects
		if not alive or is_queued_for_deletion() or fx == null:
			_flare_at = -1.0
		elif fx.battle.time >= _flare_at:
			# A clock jump can skip the entire flash. Drop it in that case.
			if fx.battle.time - _flare_at < 0.18:
				var point := body.global_transform * _flare_origin
				var drift := velocity + ang_vel.cross(global_basis * (_flare_origin - _hull_origin))
				fx.fragment_flare(point, drift, _flare_size, dt)
			_flare_at = -1.0


## Installs lightweight analytic chunk-cut volumes for Frame-0 hole pass-through
## while the exact clipped TriangleMesh builds asynchronously on WorkerThreadPool.
func set_pending_chunk_cuts(def: Dictionary, lay: Dictionary, lost_chunks: PackedInt32Array) -> void:
	_lost_cuts.clear()
	if lost_chunks.is_empty():
		return
	var chunks: Array = lay.get("chunks", [])
	for ci in lost_chunks:
		if ci >= 0 and ci < chunks.size():
			_lost_cuts.append(HullFracture.chunk_cut(def, lay, chunks[ci], 1.0))


## Replaces the Frame-0 fallback armor mesh with the worker-built exact clipped BVH.
func apply_clipped_armor(clipped: TriangleMesh) -> void:
	_armor_mesh = clipped
	_lost_cuts.clear()


## Sweeps a world-space segment (a round's or torpedo's last step) against the
## piece, compensating for its own motion. Same result as Ship.hit_test, in
## this node's space; {} on a miss.
func hit_test(p0: Vector3, p1: Vector3) -> Dictionary:
	if hull_boxes.is_empty():
		return {}
	var inv_b := basis.inverse()
	var la := inv_b * (p0 - prev_position)
	var lb := inv_b * (p1 - position)
	if _armor_mesh == null:
		return Ballistics.sweep_boxes(la, lb, hull_boxes, hull_bounds) if is_chunk else {}
	var hit := Ballistics.sweep_plating(la, lb, hull_boxes, hull_bounds, _armor_mesh, _hull_origin)
	if hit.is_empty() or _lost_cuts.is_empty():
		return hit
	# Before the async clipped TriangleMesh lands (or on headless), pass cleanly
	# through any contact lying inside a missing chunk wound volume.
	var ship_p: Vector3 = (hit.point as Vector3) + _hull_origin
	var in_hole := false
	for cut: Dictionary in _lost_cuts:
		if (cut.box as AABB).has_point(ship_p) and HullFracture._field_in_box(cut, ship_p) >= -0.05:
			in_hole = true
			break
	if not in_hole:
		return hit
	var seg := lb - la
	var seg_len := seg.length()
	if seg_len < 1e-4:
		return {}
	var dir := seg / seg_len
	var past_la: Vector3 = (hit.point as Vector3) + dir * 0.15
	if (lb - past_la).dot(dir) <= 0.01:
		return {}
	var hit2 := Ballistics.sweep_plating(past_la, lb, hull_boxes, hull_bounds, _armor_mesh, _hull_origin)
	if hit2.is_empty():
		return {}
	var ship_p2: Vector3 = (hit2.point as Vector3) + _hull_origin
	for cut: Dictionary in _lost_cuts:
		if (cut.box as AABB).has_point(ship_p2) and HullFracture._field_in_box(cut, ship_p2) >= -0.05:
			return {}
	hit2.frac = clampf(la.distance_to(hit2.point) / seg_len, 0.0, 1.0)
	return hit2


## Momentum `j` (t*m/s, world) delivered at world point `at`.
func impulse(j: Vector3, at: Vector3) -> void:
	velocity += j / mass_t
	var tau_b := basis.transposed() * (at - position).cross(j)
	ang_vel += basis * Vector3(tau_b.x / inertia_body.x, tau_b.y / inertia_body.y, tau_b.z / inertia_body.z)


## Re-anchors a remote fragment's kinematic coasting state after an authoritative
## server-side collision impulse so peers stay in exact velocity/spin parity.
func sync_impulse(pose: Transform3D, vel: Vector3, w: Vector3, at: float, now: float) -> void:
	velocity = vel
	ang_vel = w
	_remote_ang_vel = w
	_remote_frame = pose
	_released_at = at
	_unzip_delay = 0.0
	_blend_from = -1e9
	_coast_ticks = 0
	parent = null
	global_transform = _remote_pose(now)
	prev_position = position
