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
var _is_fore := PackedByteArray()
var _torque_w := PackedVector3Array()
var _trans_w := PackedVector3Array()
var _len := PackedFloat32Array()
var _rad := PackedFloat32Array()
var _seed := PackedFloat32Array()
var _intensity := PackedFloat32Array()
var _vis := false
var lod_enabled := true
var _needs_clear := false

static var _plume_mesh: ArrayMesh
static var _plume_mat: ShaderMaterial


func _init(p_ship: Ship) -> void:
	ship = p_ship
	if _plume_mesh == null:
		_build_shared()
	var nozzles := _compute_nozzles()
	_count = nozzles.size()
	_mm = ShipBuilder.pooled_multimesh(_plume_mesh, maxi(_count, 1), true)
	_mm.visible_instance_count = _count
	_section.resize(_count)
	_is_fore.resize(_count)
	_torque_w.resize(_count)
	_trans_w.resize(_count)
	_len.resize(_count)
	_rad.resize(_count)
	_seed.resize(_count)
	_intensity.resize(_count)
	_intensity.fill(0.0)

	var base_seed := float(hash(ship.ship_name) & 1023) * 0.013
	for i in _count:
		var n: Dictionary = nozzles[i]
		var pos: Vector3 = n.pos
		var dir: Vector3 = n.dir
		_section[i] = ship.structure.section_at(pos)
		_is_fore[i] = 1 if n.fore else 0
		_torque_w[i] = n.torque
		_trans_w[i] = n.trans
		_len[i] = n.len
		_rad[i] = n.rad
		_seed[i] = base_seed + float(i) * 1.618034
		# Align mesh +Y with the nozzle exhaust direction.
		var y := dir.normalized()
		var ref := Vector3.BACK if absf(y.z) < 0.9 else Vector3.UP
		var x := y.cross(ref).normalized()
		var z := x.cross(y)
		_mm.set_instance_transform(i, Transform3D(Basis(x, y, z), pos + y * 0.12))
		_mm.set_instance_custom_data(i, Color(0.0, _seed[i], _len[i], _rad[i]))
	_mm.reset_instances_physics_interpolation()

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "RcsFx"
	_mmi.multimesh = _mm
	_mmi.material_override = _plume_mat
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.visibility_range_end = clampf(ship.length * 24.0, 3200.0, 6000.0)
	var pad := clampf(ship.length * 0.12, 6.0, 32.0)
	_mmi.custom_aabb = ship.hull_bounds.grow(pad)
	_mmi.visible = false
	ship.add_child(_mmi)


## Builds one shared low-poly open cone + crossed axial mist fins along +Y
## (y = 0 at nozzle throat, y = 1 at tip; 24 triangles total).
static func _build_shared() -> void:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var segs := 8
	var r0 := 0.14
	var r1 := 1.0
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var p00 := Vector3(c0 * r0, 0.0, s0 * r0)
		var p10 := Vector3(c1 * r0, 0.0, s1 * r0)
		var p01 := Vector3(c0 * r1, 1.0, s0 * r1)
		var p11 := Vector3(c1 * r1, 1.0, s1 * r1)
		var n0 := Vector3(c0, 0.22, s0).normalized()
		var n1 := Vector3(c1, 0.22, s1).normalized()
		verts.append(p00); norms.append(n0)
		verts.append(p10); norms.append(n1)
		verts.append(p11); norms.append(n1)
		verts.append(p00); norms.append(n0)
		verts.append(p11); norms.append(n1)
		verts.append(p01); norms.append(n0)
	# Crossed axial fins ensure soft volume even when viewed near end-on.
	for fin in 2:
		var ang := fin * PI * 0.5
		var ax := Vector3(cos(ang), 0.0, sin(ang))
		var fn := Vector3(-sin(ang), 0.0, cos(ang))
		var a0 := ax * (r0 * 0.85)
		var a1 := ax * (r1 * 0.72) + Vector3(0.0, 0.92, 0.0)
		var b0 := -ax * (r0 * 0.85)
		var b1 := -ax * (r1 * 0.72) + Vector3(0.0, 0.92, 0.0)
		verts.append(b0); norms.append(fn)
		verts.append(a0); norms.append(fn)
		verts.append(a1); norms.append(fn)
		verts.append(b0); norms.append(fn)
		verts.append(a1); norms.append(fn)
		verts.append(b1); norms.append(fn)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	_plume_mesh = ArrayMesh.new()
	_plume_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_plume_mat = ShaderMaterial.new()
	_plume_mat.shader = preload("res://shaders/rcs_plume.gdshader")


## Computes surface-seated bow/stern/flank attitude & translation nozzle layout
## scaled to ship dimensions.
func _compute_nozzles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var hb := ship.hull_bounds
	var z_fore: float = ship.mod["rcs_fore"].aabb.get_center().z if ship.mod.has("rcs_fore") else (hb.position.z + hb.size.z * 0.12)
	var z_aft: float = ship.mod["rcs_aft"].aabb.get_center().z if ship.mod.has("rcs_aft") else (hb.end.z - hb.size.z * 0.18)
	var probe_x := maxf(hb.size.x * 0.85, 6.0)
	var probe_y := maxf(hb.size.y * 0.85, 6.0)
	var plen := clampf(ship.length * 0.082, 3.4, 24.0)
	var prad := clampf(ship.length * 0.022, 0.75, 5.6)

	for ring in [[z_fore, true], [z_aft, false]]:
		var z: float = ring[0]
		var fore: bool = ring[1]
		var sgn_z := -1.0 if fore else 1.0
		# 4 cardinal outward attitude & lateral-translation jets.
		var cardinals := [
			# Top (+Y exhaust -> pushes -Y -> pitch down if fore, pitch up if aft)
			[Vector3(0.0, probe_y, z), Vector3.UP, Vector3(sgn_z, 0.0, 0.0), Vector3.DOWN],
			# Bottom (-Y exhaust -> pushes +Y -> pitch up if fore, pitch down if aft)
			[Vector3(0.0, -probe_y, z), Vector3.DOWN, Vector3(-sgn_z, 0.0, 0.0), Vector3.UP],
			# Starboard (+X exhaust -> pushes -X -> yaw left (+Y) if fore, yaw right (-Y) if aft)
			[Vector3(probe_x, 0.0, z), Vector3.RIGHT, Vector3(0.0, -sgn_z, 0.0), Vector3.LEFT],
			# Port (-X exhaust -> pushes +X -> yaw right (-Y) if fore, yaw left (+Y) if aft)
			[Vector3(-probe_x, 0.0, z), Vector3.LEFT, Vector3(0.0, sgn_z, 0.0), Vector3.RIGHT],
		]
		for c in cardinals:
			var sp := ship.surface_point(c[0])
			out.append({
				"pos": sp[0], "dir": c[1], "fore": fore,
				"torque": c[2], "trans": c[3], "len": plen, "rad": prad,
			})
		# 4 tangential flank roll jets on port & starboard clusters.
		var stbd_p: Vector3 = ship.surface_point(Vector3(probe_x, 0.0, z))[0]
		var port_p: Vector3 = ship.surface_point(Vector3(-probe_x, 0.0, z))[0]
		# Starboard firing +Y pushes stbd down -> roll -Z; firing -Y pushes stbd up -> roll +Z.
		out.append({"pos": stbd_p, "dir": Vector3.UP, "fore": fore, "torque": Vector3(0, 0, -1), "trans": Vector3.ZERO, "len": plen * 0.78, "rad": prad * 0.85})
		out.append({"pos": stbd_p, "dir": Vector3.DOWN, "fore": fore, "torque": Vector3(0, 0, 1), "trans": Vector3.ZERO, "len": plen * 0.78, "rad": prad * 0.85})
		# Port firing +Y pushes port down -> roll +Z; firing -Y pushes port up -> roll -Z.
		out.append({"pos": port_p, "dir": Vector3.UP, "fore": fore, "torque": Vector3(0, 0, 1), "trans": Vector3.ZERO, "len": plen * 0.78, "rad": prad * 0.85})
		out.append({"pos": port_p, "dir": Vector3.DOWN, "fore": fore, "torque": Vector3(0, 0, -1), "trans": Vector3.ZERO, "len": plen * 0.78, "rad": prad * 0.85})
		# 2 axial braking/prograde translation jets on the flanks.
		var z_dir := Vector3.FORWARD if fore else Vector3.BACK
		var z_push := -z_dir
		out.append({"pos": stbd_p, "dir": z_dir, "fore": fore, "torque": Vector3.ZERO, "trans": z_push, "len": plen * 0.88, "rad": prad * 0.9})
		out.append({"pos": port_p, "dir": z_dir, "fore": fore, "torque": Vector3.ZERO, "trans": z_push, "len": plen * 0.88, "rad": prad * 0.9})
	return out


## Enables or disables RCS plume simulation & rendering for distant/off-screen LOD.
func set_lod_enabled(enabled: bool) -> void:
	if lod_enabled == enabled:
		return
	lod_enabled = enabled
	if not enabled and _vis:
		_vis = false
		_mmi.visible = false
		_needs_clear = true


## Updates all RCS plumes from ship-local angular acceleration `local_alpha` (rad/s^2)
## and ship-local translation command `rcs_cmd` (-1..1 per axis).
func step(dt: float, local_alpha: Vector3, rcs_cmd: Vector3) -> void:
	if not lod_enabled or _count == 0:
		return
	if _needs_clear:
		_needs_clear = false
		for i in _count:
			if _intensity[i] != 0.0:
				_intensity[i] = 0.0
				_mm.set_instance_custom_data(i, Color(0.0, _seed[i], _len[i], _rad[i]))
	if not ship.alive or ship.derelict:
		if _vis:
			_vis = false
			_mmi.visible = false
			_intensity.fill(0.0)
		return

	var has_power := ship.power() > 0.0 and ship.station_factor("pilot") > 0.0
	var trans := rcs_cmd.limit_length(1.0) if has_power else Vector3.ZERO
	var inv_a := 1.0 / maxf(ship.ang_accel, 0.015)
	var ang := local_alpha * inv_a
	var fore_eff := ship.module_eff("rcs_fore")
	var aft_eff := ship.module_eff("rcs_aft")
	var attached := ship.structure.attached

	var any_cmd := ang.length_squared() > 1e-4 or trans.length_squared() > 1e-4
	if not any_cmd and not _vis:
		return

	var any_active := false
	var atk := minf(1.0, dt * ATTACK_RATE)
	var dec := minf(1.0, dt * DECAY_RATE)
	for i in _count:
		var target := 0.0
		if any_cmd and (attached & (1 << _section[i])) != 0:
			var eff := fore_eff if _is_fore[i] == 1 else aft_eff
			if eff > 0.05:
				var drive := maxf(0.0, _torque_w[i].dot(ang)) * 1.35 + maxf(0.0, _trans_w[i].dot(trans))
				if drive > DEADZONE:
					target = clampf((drive - DEADZONE) / (1.0 - DEADZONE), 0.18, 1.0) * (0.45 + 0.55 * eff)
		var prev := _intensity[i]
		var cur := lerpf(prev, target, atk if target > prev else dec)
		if cur < 0.012:
			cur = 0.0
		if cur > 0.0:
			any_active = true
		if absf(cur - prev) > 0.002 or (cur == 0.0 and prev != 0.0):
			_intensity[i] = cur
			_mm.set_instance_custom_data(i, Color(cur, _seed[i], _len[i], _rad[i]))

	if any_active != _vis:
		_vis = any_active
		_mmi.visible = any_active
