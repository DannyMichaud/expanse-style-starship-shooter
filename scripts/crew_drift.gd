class_name CrewDrift
extends Node3D
## Follow a short pressure-driven path through the breach, then coast without
## drag. Position is evaluated from launch to avoid accumulating metre-scale
## rounding errors alongside a fast-moving ship.
# A standing suit points its head toward the bow, not the ship's dorsal axis.
const UPRIGHT := Basis(Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT)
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
	transform = Transform3D(_rotation * UPRIGHT, _start)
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
	basis = Basis(_spin.normalized(), _spin.length() * age) * _rotation * UPRIGHT
	member.update_medical(dt, true)
	if _rig != null and (_tracked or _rig._close or position.distance_squared_to(camera_pos) < 1600.0 * 1600.0):
		_rig.set_closeup(_tracked, member)
		var spin := basis.transposed() * _spin
		var weight := smoothstep(0.44, 1.01, seconds_clear()) if _tracked else 0.0
		var tilt := _precession(spin) if weight > 0.0 else Vector3.ZERO
		# Give the hands and gaze the apparent spin in the tilted frame.
		# The rate stays the same, so reacquiring the hull does not skip.
		var local_spin := spin
		if tilt.length_squared() > 0.000001:
			local_spin = spin.rotated(tilt.normalized(), -weight * tilt.length())
		_rig.pose(age, "adrift" if member.capable() else "down", false, false, local_spin)
		_rig.transform = _balance_pose(spin, tilt, weight) if weight > 0.0 else Transform3D.IDENTITY


func _precession(spin: Vector3) -> Vector3:
	var axis := spin.normalized()
	# The principal inertia along the spine is smaller than across
	# the pack. An oblique launch couples the two rotations. Evaluate
	# that bounded precession in the suit frame so swapping cameras
	# mid-flight cannot restart it. A pure roll or flip has no wobble.
	var tilt := axis.cross(Vector3.UP) * axis.y
	var phase := spin.length() * (seconds_clear() - 0.44)
	var precession := tilt * (1.0 - cos(phase)) + axis.cross(tilt) * sin(phase)
	return precession * 0.38


## The rig pivots at the belt. After the boots clear the opening, move the
## belt opposite the weight of the moving limbs. Use the solved pose, so
## resuming a close view mid-tumble needs no previous frames. The launch
## transform, shared with the simulation and debris, stays untouched.
func _balance_pose(spin: Vector3, turn: Vector3, weight: float) -> Transform3D:
	var center := Vector3(0, 0.07, 0.04)
	var shift := Vector3.ZERO
	var axis := spin.normalized()
	var tuck := 0.0
	var bones := _rig._palette
	for side in 2:
		var sign_x := -1.0 if side == 0 else 1.0
		var i := (4 + side * 5) * 3
		var boot := Vector3(bones[i].w, bones[i+1].w, bones[i+2].w)
		var hand := _rig._gloves[side].position
		var arm := Vector3(sign_x * 0.29, 0.32, 0.04)
		var leg := Vector3(sign_x * 0.18, -0.74, 0.08)
		# A folding thigh shifts mass even when the heel stays near
		# the belt. Track both lever arms about the loaded pack.
		var knee := Vector3(bones[i-3].w, bones[i-2].w, bones[i-1].w)
		var thigh := Vector3(sign_x * 0.118, -0.40, 0.018)
		shift += (hand - arm) * 0.037 + (boot - leg) * 0.064 + (knee - thigh) * 0.068
		turn -= (thigh - center).cross(knee - thigh) * 0.43
		turn -= (arm - center).cross(hand - arm) * 0.43
		turn -= (leg - center).cross(boot - leg) * 0.37
		# A tuck draws mass closer to the spin axis. Give the suit a
		# small angular lead until the wearer extends again.
		tuck += (arm - center).cross(axis).length_squared() - (hand - center).cross(axis).length_squared()
		tuck += 2.0 * ((leg - center).cross(axis).length_squared() - (boot - center).cross(axis).length_squared())
	# A compact pose speeds up the roll over the duration of the
	# tuck. Accumulate a small phase lead through the two folds and
	# give it back as the arms and legs extend. These integrated
	# pulses depend only on flight age, even after switching views.
	var lead := 0.0
	if member.capable():
		var t := _rig.drift_clock(age)
		lead = 0.147 * (smoothstep(1.22,2.48,t) - smoothstep(2.49,3.92,t))
		lead += 0.162 * (smoothstep(3.97,5.34,t) - smoothstep(5.47,6.82,t))
		lead -= 0.183 * (smoothstep(5.69,7.39,t) - smoothstep(7.84,9.78,t))
	turn += spin.limit_length(1.8) * (0.17 * tuck + lead)
	var angle := turn.length()
	# Round off the recoil at full extension to avoid a hard stop.
	var response := 0.32 * tanh(angle / 0.32)
	var rotation := Basis(turn / angle, response * weight) if angle > 0.0001 else Basis.IDENTITY
	return Transform3D(rotation, center - rotation * (center + shift * weight))


## Camera and simulation share the same crossing time. Use the launch
## frame until clear of the hull, even if the parent changes course.
func seconds_clear() -> float:
	return age - _duration


func deck_pose() -> Transform3D:
	var travel := (_exit - _start) * pow(clampf(age / _duration, 0.0, 1.0), 2)
	var inverse := _rotation.transposed()
	return Transform3D(inverse * basis, member.pos + inverse * travel)


func deck_up() -> Vector3:
	var up := -_rotation.z
	if absf(up.dot(outward())) > 0.9:
		up = _rotation.y
	return up


func outward() -> Vector3:
	return (velocity - _coast).normalized()


## The camera toggles tracking between physics steps. Change the interpolated
## suit mesh only on the next simulation tick, including on release.
func follow(enabled: bool) -> void:
	_tracked = enabled
