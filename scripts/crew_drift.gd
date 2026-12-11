class_name CrewDrift
extends Node3D
## Follow a short pressure-driven path through the breach, then coast without
## drag. Position is evaluated from launch to avoid accumulating metre-scale
## rounding errors alongside a fast-moving ship.
var member: CrewMember
var source_ship_id: int
var velocity: Vector3
var age := 0.0
var _rotation: Basis
var _spin: Vector3
var _start: Vector3
var _exit: Vector3
var _coast: Vector3
var _duration: float
var _rig: CrewRig
var _tracked := false


func _init(c: CrewMember, ship: Ship, launch: Dictionary) -> void:
	member = c
	source_ship_id = ship.get_instance_id()
	_start = launch.start
	_exit = launch.exit
	_coast = launch.coast
	velocity = launch.velocity
	_rotation = launch.rotation
	_spin = launch.spin
	_duration = maxf(0.05, 2.0 * _start.distance_to(_exit) / maxf(velocity.distance_to(_coast), 1.0))
	transform = Transform3D(_rotation, _start)
	if DisplayServer.get_name() != "headless":
		_rig = CrewRig.new(c.base_role, c.slot, ship.faction)
		_rig.visibility_range_end = 1600.0
		add_child(_rig)


func step(dt: float, camera_pos: Vector3) -> void:
	age += dt
	if age < _duration:
		position = _start.lerp(_exit, pow(age / _duration, 2)) + _coast * age
	else:
		position = _exit + _coast * _duration + velocity * (age - _duration)
	basis = Basis(_spin.normalized(), _spin.length() * age) * _rotation
	member.update_medical(dt, true)
	if _rig != null and (_tracked or position.distance_squared_to(camera_pos) < 1600.0 * 1600.0):
		if _tracked:
			_rig.set_closeup(true, member)
		_rig.pose(age, "adrift" if member.capable() else "down", false)


func outward() -> Vector3:
	return (velocity - _coast).normalized()


func follow(enabled: bool) -> void:
	if _tracked == enabled:
		return
	_tracked = enabled
	if _rig != null:
		_rig.set_closeup(enabled, member)
		_rig.pose(age, "adrift" if member.capable() else "down", false)
