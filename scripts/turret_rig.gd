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
var _pivot: Vector3         # barrel pivot in ship space
var _barrel: float          # pivot-to-muzzle length in ship space
var _mount_inv: Basis
var _posed := Vector3.ZERO  # aim the nodes were last posed for


func _init(kind: String, livery: String, pos: Vector3, normal: Vector3, scale: float) -> void:
	var meshes := ShipBuilder.turret_meshes(kind, livery)
	var mb := ShipBuilder.mount_basis(normal)
	_mount_inv = mb.inverse()
	_rest = mb.scaled(Vector3.ONE * scale)
	yaw = MeshInstance3D.new()
	yaw.mesh = meshes[0]
	yaw.transform = Transform3D(_rest, pos)
	pitch = MeshInstance3D.new()
	pitch.mesh = meshes[1]
	pitch.position = Vector3(0, 0.45 if kind == "pdc" else 0.8, 0)
	yaw.add_child(pitch)
	muzzle = Vector3(0, 0, -1.6 if kind == "pdc" else -3.7)
	_pivot = pos + _rest * pitch.position
	_barrel = muzzle.length() * scale


## Points the barrel along `aim_local` (ship space, already inside the arc).
## Idle guns cost nothing: the nodes are only touched when the aim moved.
func pose(aim_local: Vector3) -> void:
	if aim_local == _posed:
		return
	_posed = aim_local
	var dm := _mount_inv * aim_local
	yaw.basis = _rest * Basis(Vector3.UP, atan2(-dm.x, -dm.z))
	pitch.basis = Basis(Vector3.RIGHT, atan2(dm.y, Vector2(dm.x, dm.z).length()))


func barrel_length() -> float:
	return _barrel


func muzzle_world() -> Vector3:
	return pitch.global_transform * muzzle


## Muzzle point in ship space with the barrel laid along unit `aim_local`.
func muzzle_local(aim_local: Vector3) -> Vector3:
	return _pivot + aim_local * _barrel


## Whether a shot along unit ship-space `aim_local` at a target `reach` from
## the muzzle would clear `ship`'s own hull.
func line_clear(ship: Ship, aim_local: Vector3, reach: float) -> bool:
	return ship.hull_clear(muzzle_local(aim_local), aim_local, reach)
