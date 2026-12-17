class_name RcsFx
extends RefCounted
## Cold-gas nitrogen/steam RCS attitude & translation thruster plumes for a Ship.
## Uses a single MultiMeshInstance3D child of the ship with fixed nozzle transforms
## written once at setup; step() only updates INSTANCE_CUSTOM when jets fire and
## hides the node completely when idle (zero per-tick node churn).

const ATTACK_RATE := 28.0
const DECAY_RATE := 11.0
const DEADZONE := 0.045

var ship: Ship
var _mmi: MultiMeshInstance3D
var _mm: MultiMesh
var _count := 0
var _section := PackedInt32Array()
var _chunk := PackedInt32Array()
var _is_fore := PackedByteArray()
var _torque_w := PackedVector3Array()
var _trans_w := PackedVector3Array()
var _len := PackedFloat32Array()
var _rad := PackedFloat32Array()
var _seed := PackedFloat32Array()
var _intensity := PackedFloat32Array()
var _vis := false
var lod_enabled := true
var _has_active_data := false

static var _plume_mesh: ArrayMesh
static var _plume_mat: ShaderMaterial


func _init(p_ship: Ship) -> void:
	ship = p_ship
	if _plume_mesh == null:
		_build_shared()
	var nozzles: Array = ShipBuilder.get_geometry(ship.def).rcs_ports
	var reach := clampf(ship.length * 0.082, 3.4, 24.0)
	_count = nozzles.size()
	_mm = ShipBuilder.pooled_multimesh(_plume_mesh, maxi(_count, 1), true)
	_mm.visible_instance_count = _count
	_section.resize(_count)
	_chunk.resize(_count)
	_chunk.fill(-1)
	_is_fore.resize(_count)
	_torque_w.resize(_count)
	_trans_w.resize(_count)
	_len.resize(_count)
	_rad.resize(_count)
	_seed.resize(_count)
	_intensity.resize(_count)
	_intensity.fill(0.0)

	var base_seed := float(hash(ship.ship_name) & 1023) * 0.013
	var lay := ship.structure.layout
	var chunks: Array = lay.get("chunks", [])
	for i in _count:
		var n: Dictionary = nozzles[i]
		var pos: Vector3 = n.pos
		var dir: Vector3 = n.dir
		_section[i] = n.section
		if not chunks.is_empty():
			var best_d := 2.4
			var best_c := -1
			for cid in lay.section_chunks[int(n.section)]:
				var d := Ship.aabb_distance(chunks[cid].aabb, pos)
				if d < best_d:
					best_d = d
					best_c = cid
			_chunk[i] = best_c
		_is_fore[i] = 1 if n.fore else 0
		_torque_w[i] = n.torque
		_trans_w[i] = n.trans
		_len[i] = reach*n.scale
		_rad[i] = maxf(n.radius*7.1, 0.18*_len[i])
		_seed[i] = base_seed + float(i) * 1.618034
		# Align mesh +Y with the nozzle exhaust direction.
		var y := dir.normalized()
		var ref := Vector3.BACK if absf(y.z) < 0.9 else Vector3.UP
		var x := y.cross(ref).normalized()
		var z := x.cross(y)
		_mm.set_instance_transform(i, Transform3D(Basis(x, y, z), pos))
		_mm.set_instance_custom_data(i, Color(0.0, _seed[i], _len[i], _rad[i]))
	_mm.reset_instances_physics_interpolation()

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "RcsFx"
	_mmi.multimesh = _mm
	_mmi.material_override = _plume_mat
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.visibility_range_end = clampf(ship.length * 85.0, 12000.0, 24000.0)
	var pad := clampf(ship.length * 0.12, 6.0, 32.0)
	_mmi.custom_aabb = ship.hull_bounds.grow(pad)
	_mmi.visible = false
	ship.add_child(_mmi)


## Shared exhaust sleeve with a closed throat. The shader integrates a
## projected gas column across it, including when looking into the jet.
static func _build_shared() -> void:
	var verts := PackedVector3Array()
	const SEGS := 8
	for i in SEGS:
		var a := TAU * float(i) / SEGS
		var b := TAU * float(i + 1) / SEGS
		var u := Vector3(cos(a), 0.0, sin(a))
		var v := Vector3(cos(b), 0.0, sin(b))
		var u0 := u * 0.12
		var v0 := v * 0.12
		var u1 := u + Vector3.UP
		var v1 := v + Vector3.UP
		verts.append_array([u0, v0, v1, u0, v1, u1, u0, Vector3.ZERO, v0])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	_plume_mesh = ArrayMesh.new()
	_plume_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_plume_mat = ShaderMaterial.new()
	_plume_mat.shader = preload("res://shaders/rcs_plume.gdshader")
	_plume_mat.set_shader_parameter(&"flow", preload("res://scripts/hull_finish.gd").noise_map())


## Enables or disables RCS plume simulation & rendering for distant/off-screen LOD.
func set_lod_enabled(enabled: bool) -> void:
	if lod_enabled == enabled:
		return
	lod_enabled = enabled
	RenderLod.track_parent(_mmi, enabled)
	if not enabled and _vis:
		_vis = false
		_mmi.visible = false
		_intensity.fill(0.0)


## Updates all RCS plumes from ship-local angular acceleration `local_alpha` (rad/s^2)
## and ship-local translation command `rcs_cmd` (-1..1 per axis).
func step(dt: float, local_alpha: Vector3, rcs_cmd: Vector3) -> void:
	if not lod_enabled or _count == 0:
		return
	if not ship.alive or ship.derelict:
		if _vis:
			_vis = false
			_mmi.visible = false
			_intensity.fill(0.0)
		return

	var trans := Vector3.ZERO
	if rcs_cmd != Vector3.ZERO and ship.power() > 0.0 and ship.station_factor("pilot") > 0.0:
		trans = rcs_cmd.limit_length(1.0)
	var inv_a := 1.0 / maxf(ship.ang_accel, 0.015)
	var ang := local_alpha * inv_a
	var any_cmd := ang.length_squared() > 1e-4 or trans.length_squared() > 1e-4
	if not any_cmd and not _vis:
		return

	var fore_eff := ship.module_eff("rcs_fore") if any_cmd else 0.0
	var aft_eff := ship.module_eff("rcs_aft") if any_cmd else 0.0
	var attached := ship.structure.attached
	# Ship.set_lod can hide the bank and zero the CPU intensities without
	# touching the MultiMesh. Replace stale ports on the first burn back.
	var refresh := not _vis and _has_active_data
	var any_active := false
	var atk := minf(1.0, dt * ATTACK_RATE)
	var dec := minf(1.0, dt * DECAY_RATE)
	for i in _count:
		var target := 0.0
		var drive := 0.0
		var mounted := (attached & (1 << _section[i])) != 0 and (_chunk[i] < 0 or ship.structure.has_chunk(_chunk[i]))
		if any_cmd and mounted:
			var eff := fore_eff if _is_fore[i] == 1 else aft_eff
			if eff > 0.05:
				# Combine signed demands before opening a valve. Rotation
				# and translation can cancel at just one end of the ship.
				drive = _torque_w[i].dot(ang) * 1.35 + _trans_w[i].dot(trans)
				if drive > DEADZONE:
					target = clampf((drive - DEADZONE) / (1.0 - DEADZONE), 0.18, 1.0) * (0.45 + 0.55 * eff)
		var prev := _intensity[i]
		var cur := lerpf(prev, target, atk if target > prev else dec)
		# A reversal closes the old port before its opposite fires.
		if not mounted or drive < -DEADZONE or cur < 0.012:
			cur = 0.0
		if cur > 0.0:
			any_active = true
		if refresh or absf(cur - prev) > 0.002 or (cur == 0.0 and prev != 0.0):
			_intensity[i] = cur
			_mm.set_instance_custom_data(i, Color(cur, _seed[i], _len[i], _rad[i]))

	_has_active_data = any_active
	if any_active != _vis:
		_vis = any_active
		_mmi.visible = any_active
