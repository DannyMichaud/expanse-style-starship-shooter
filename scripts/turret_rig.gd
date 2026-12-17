class_name TurretRig
extends RefCounted
## Scene nodes of a traversing gun (PDC or railgun turret): a yaw carriage
## (base mesh) placed on the hull and a pitching barrel on top of it. The
## carriage carries the mount pose and scale itself, and the muzzle is a
## point rather than a node, so a gun costs two nodes: large fleets carry
## thousands of guns, and the engine does per-node transform work each tick.

var yaw: MeshInstance3D     # add to the ship
var pitch: MeshInstance3D
var muzzle := Vector3.ZERO  # muzzle point in `pitch` space
var _rest: Basis            # carriage basis at zero traverse (mount basis, scaled)
var _mount_pos := Vector3.ZERO
var _pivot: Vector3         # barrel pivot in ship space
var _barrel: float          # pivot-to-muzzle length in ship space
var _mount_inv: Basis
var _posed := Vector3.ZERO  # aim the nodes were last posed for
var _vis_enabled := true
var _pose_dirty := false
var _world_hold := false


func _init(kind: String, livery: String, pos: Vector3, normal: Vector3, scale: float) -> void:
	var meshes := ShipBuilder.turret_meshes(kind, livery)
	var mb := ShipBuilder.mount_basis(normal)
	_mount_inv = mb.inverse()
	_rest = mb.scaled(Vector3.ONE * scale)
	_mount_pos = pos
	_posed = -mb.z
	yaw = MeshInstance3D.new()
	yaw.mesh = meshes[0]
	yaw.transform = Transform3D(_rest, pos)
	pitch = MeshInstance3D.new()
	pitch.mesh = meshes[1]
	pitch.position = Vector3(0, 0.45 if kind == "pdc" else 0.8, 0)
	if kind == "pdc":
		# 1.5-3 m PDC turrets are sub-pixel beyond ~3-4 km and cast no meaningful
		# shadow at battle scale; cull cleanly without touching tracers.
		yaw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pitch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		yaw.visibility_range_end = 18000.0
		pitch.visibility_range_end = 18000.0
	else:
		pitch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		yaw.visibility_range_end = 45000.0
		pitch.visibility_range_end = 45000.0
	yaw.add_child(pitch)
	muzzle = Vector3(0, 0, -1.6 if kind == "pdc" else -3.7)
	_pivot = pos + _rest * pitch.position
	_barrel = muzzle.length() * scale


## Points the barrel along `aim_local` (ship space, already inside the arc).
## Idle guns and distant LOD-hidden guns skip touching Node3D transforms while
## keeping `_posed` exact for simulation queries.
func pose(aim_local: Vector3) -> void:
	if aim_local == _posed:
		return
	_posed = aim_local
	if not _vis_enabled or _world_hold:
		_pose_dirty = true
		return
	_apply_pose(aim_local)


func _apply_pose(aim_local: Vector3) -> void:
	_pose_dirty = false
	if not is_instance_valid(yaw) or not is_instance_valid(pitch):
		return
	var dm := _mount_inv * aim_local
	yaw.basis = _rest * Basis(Vector3.UP, atan2(-dm.x, -dm.z))
	pitch.basis = Basis(Vector3.RIGHT, atan2(dm.y, Vector2(dm.x, dm.z).length()))


## Toggles turret node visibility for distance/frustum LOD and disables C++
## physics interpolation while LOD-hidden (slashes SceneTree churn on 100v100
## fleets), syncing any deferred aim pose immediately when re-shown.
func set_lod_visible(vis: bool) -> void:
	if _world_hold:
		_world_hold = false
		_vis_enabled = vis
		if not is_instance_valid(yaw):
			return
		if vis:
			yaw.top_level = false
			yaw.position = _mount_pos
			_apply_pose(_posed)
			yaw.visible = true
			yaw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
			yaw.reset_physics_interpolation()
		else:
			yaw.visible = false
			yaw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			yaw.top_level = true
			yaw.transform = Transform3D(_rest, _mount_pos)
			_pose_dirty = true
		return
	if _vis_enabled == vis:
		return
	_vis_enabled = vis
	if not is_instance_valid(yaw):
		return
	yaw.visible = vis
	yaw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT if vis else Node.PHYSICS_INTERPOLATION_MODE_OFF
	if vis:
		if _pose_dirty:
			_apply_pose(_posed)
		yaw.reset_physics_interpolation()


## Displays the turret immediately during a mid-tick _process() frame at the
## ship's exact interpolated world pose (top_level + interpolation OFF), avoiding
## both bare-hull pop-in and Godot 4.7's one-frame child visibility jump until
## end_world_hold() restores parent interpolation cleanly on the next physics tick.
func hold_world_pose(ship_interp_xf: Transform3D, aim_local: Vector3) -> void:
	_posed = aim_local
	_pose_dirty = false
	_vis_enabled = true
	_world_hold = true
	if not is_instance_valid(yaw) or not is_instance_valid(pitch):
		return
	var dm := _mount_inv * aim_local
	var yb := _rest * Basis(Vector3.UP, atan2(-dm.x, -dm.z))
	pitch.basis = Basis(Vector3.RIGHT, atan2(dm.y, Vector2(dm.x, dm.z).length()))
	yaw.top_level = true
	yaw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	yaw.visible = true
	yaw.global_transform = ship_interp_xf * Transform3D(yb, _mount_pos)


## Hands a mid-tick world-held turret back to normal parent physics interpolation
## at the physics tick boundary (zero jump, zero reversal).
func end_world_hold(aim_local: Vector3) -> void:
	_world_hold = false
	_vis_enabled = true
	_posed = aim_local
	if not is_instance_valid(yaw) or not is_instance_valid(pitch):
		return
	yaw.top_level = false
	yaw.position = _mount_pos
	_apply_pose(aim_local)
	yaw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	yaw.visible = true
	yaw.reset_physics_interpolation()


## Forces the visual pose to match `aim_local` (useful if a caller skipped pose()
## while the ship was far away and just re-entered near range).
func sync_pose(aim_local: Vector3) -> void:
	_posed = aim_local
	if _vis_enabled and not _world_hold:
		_apply_pose(aim_local)
	else:
		_pose_dirty = true


## A hidden mount may have moved since its last rendered pose. Freeze
## the current simulation pose as its section leaves the ship.
func release_pose(aim_local: Vector3) -> Node3D:
	if _world_hold:
		end_world_hold(aim_local)
		return yaw
	set_lod_visible(true)
	sync_pose(aim_local)
	return yaw


func barrel_length() -> float:
	return _barrel


## Computes world muzzle directly from parent transform + cached aim, avoiding
## mid-tick child global_transform tree walks and staying exact while LOD-hidden.
func muzzle_world() -> Vector3:
	var par := yaw.get_parent() as Node3D
	if par != null:
		return par.global_transform * (_pivot + _posed * _barrel)
	return pitch.global_transform * muzzle


## Muzzle point in ship space with the barrel laid along unit `aim_local`.
func muzzle_local(aim_local: Vector3) -> Vector3:
	return _pivot + aim_local * _barrel


## Whether a shot along unit ship-space `aim_local` at a target `reach` from
## the muzzle would clear `ship`'s own hull.
func line_clear(ship: Ship, aim_local: Vector3, reach: float) -> bool:
	return ship.hull_clear(muzzle_local(aim_local), aim_local, reach)
