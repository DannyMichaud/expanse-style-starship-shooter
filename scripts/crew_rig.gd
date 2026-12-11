class_name CrewRig
extends MultiMeshInstance3D
## Articulated pressure suit. Metres, pelvis at the origin, +Y up, +Z forward.
## One draw per sailor, including the visor, couplings, harness and life pack.
# Helmet and hard plates, pressure garment, identification bands.
const UNIFORMS := {
	"MCRN": [Color("3b3f46"), Color("181c22"), Color("de4618")],
	"UNN": [Color("b0b5bb"), Color("1d304b"), Color("558dc4")],
	"LACONIA": [Color("79859a"), Color("171c2e"), Color("8973c4")],
	"JOVIAN": [Color("b59366"), Color("413534"), Color("ffa725")],
	"CHORUS": [Color("aec3bd"), Color("173536"), Color("28b494")],
}
const SEAL := Color(0.027, 0.045, 0.069)
const METAL := Color(0.29, 0.33, 0.37)
const WEAVE := Color("252932")
const LAMP := Color(0.36, 0.86, 1.0)
const STRIPE := {"captain": Color(1.0, 0.72, 0.18), "engineer": Color(1.0, 0.29, 0.055),
	"crew": Color(0.21, 0.84, 0.58), "pilot": Color(0.19, 0.61, 1.0), "gunner": Color(0.91, 0.14, 0.105)}
static var _shape: SphereMesh
var _plate: Color
var _cloth: Color
var _trim: Color
var _count := 0
var _stripe: Color
var _offset := 0.0
var _ready_parts := false
var _phase := 0.0
var _last_pos := Vector3.INF


func _init(role: String, index: int, faction: String) -> void:
	if _shape == null:
		_shape = SphereMesh.new()
		_shape.radius = 1.0
		_shape.height = 2.0
		_shape.radial_segments = 16
		_shape.rings = 10
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/pressure_suit.gdshader")
		_shape.material = mat
	var uniform: Array = UNIFORMS.get(faction, UNIFORMS.UNN)
	_plate = uniform[0]
	_cloth = uniform[1]
	_trim = uniform[2]
	_stripe = STRIPE.get(role, _trim)
	_offset = index * 2.37
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = _shape
	multimesh.instance_count = 160
	custom_aabb = AABB(Vector3.ONE * -1.35, Vector3.ONE * 2.7)
	pose(0.0, "station", true)


func _part(p: Vector3, r: Vector3, color: Color, rot := Basis.IDENTITY, curve := 0.68,
		rough := 0.54, metal := 0.12, light := 0.0) -> void:
	multimesh.set_instance_transform(_count, Transform3D(rot * Basis.from_scale(r), p))
	if not _ready_parts:
		# Opaque surfaces use the spare alpha channel to distinguish paint,
		# woven pressure garment, and rubber seals from bare hardware.
		var tint := color.srgb_to_linear()
		if color == _plate:
			tint.a = 0.25
		elif color == _cloth or color == WEAVE:
			tint.a = 0.50
		elif color == SEAL:
			tint.a = 0.75
		multimesh.set_instance_color(_count, tint)
		multimesh.set_instance_custom_data(_count, Color(curve, rough, metal, light))
	_count += 1


func _link(a: Vector3, b: Vector3, r: float, color: Color, curve := 0.67) -> void:
	var rot := Basis(Quaternion(Vector3.UP, (b - a).normalized()))
	_part((a + b) * 0.5, Vector3(r, a.distance_to(b) * 0.5 + r * 0.22, r), color, rot, curve)


## Couch backs face aft. Under thrust feet point toward the drive. In free
## fall the leading hand reaches along the actual direction of travel.
func aboard(p: Vector3, goal: Vector3, task: String, buckled: bool, g: float,
		t: float, dt: float, section_view: bool) -> void:
	var moving := task == "transit" or (task == "brace" and not buckled)
	var delta := goal - p
	var local_pos := p
	var walk := moving and g > 0.35
	if _last_pos.is_finite():
		_phase += minf(_last_pos.distance_to(p), 1.0) * (4.6 if walk else 1.3)
	var target := Basis(Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT)
	if buckled:
		target = Basis(Vector3.UP, PI - (0.52 if section_view else 0.0))
	elif moving and delta.length_squared() > 0.002:
		if not walk:
			var up := delta.normalized()
			var face := Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.UP
			var right := up.cross(face).normalized()
			target = Basis(right, up, right.cross(up))
		elif Vector2(delta.x, delta.y).length_squared() > 0.01:
			target = target.rotated(Vector3.FORWARD, -atan2(delta.y, delta.x))
	if section_view:
		# Project the occupied aisle onto the open face of the longitudinal
		# cut. The other coordinates are the simulation's deck positions.
		p.x = 0.43
	var blend := 1.0 if not _last_pos.is_finite() else 1.0 - exp(-23.0 * dt)
	basis = basis.slerp(target, blend).orthonormalized()
	position = position.lerp(p, blend)
	_last_pos = local_pos
	pose(t, task, buckled, walk)


func pose(t: float, task: String, buckled: bool, walking := false) -> void:
	_count = 0
	var limp := task in ["down", "kia"]
	var loose := task == "adrift"
	var moving := task == "transit" or task == "brace" and not buckled
	var working := task in ["repair", "seal", "brace_joint", "patch_suit", "triage"]
	var time := t + _offset
	var breath := 0.0 if limp else sin(time * 2.3) * 0.006
	var swing := sin(_phase if moving else time * 1.35)
	var lean := 0.42 if limp else (0.25 if working else (-0.12 if buckled else 0.0))
	var torso := Basis(Vector3.RIGHT, lean) * Basis(Vector3.UP, swing * (0.12 if moving else 0.035))
	var chest := torso * Vector3(0, 0.36 + breath, 0)
	_part(Vector3.ZERO, Vector3(0.177, 0.147, 0.124), _cloth)
	_part(Vector3(0, 0.108, 0), Vector3(0.188, 0.037, 0.142), SEAL)
	_part(Vector3(0, 0.108, 0.147), Vector3(0.052, 0.034, 0.013), METAL, Basis.IDENTITY, 0.29)
	_part(torso * Vector3(0, 0.205, 0), Vector3(0.166, 0.15, 0.134), _cloth, torso)
	_part(chest, Vector3(0.209, 0.21, 0.139), _cloth, torso)
	_part(chest + torso.z * 0.098, Vector3(0.181, 0.143, 0.061), _plate, torso, 0.4)
	_part(chest - torso.z * 0.173, Vector3(0.173, 0.236, 0.078), METAL, torso, 0.37)
	_part(chest - torso.z * 0.24, Vector3(0.138, 0.175, 0.04), _plate, torso, 0.4)
	_part(chest + torso.z * 0.176, Vector3(0.087, 0.064, 0.021), SEAL, torso, 0.32)
	for i in 3:
		_part(chest + torso * Vector3(-0.016, (i - 1) * 0.023, 0.199), Vector3(0.044, 0.004, 0.004),
			LAMP if i != 2 else _stripe, torso, 0.32, 0.4, 0.0, 1.6)
	# Battery latches, heat exchanger and a recessed pressure indicator.
	for i in 5:
		_part(chest + torso * Vector3(0.0, -0.098 + i * 0.024, -0.28),
			Vector3(0.093, 0.007, 0.006), SEAL, torso, 0.29)
	_part(chest + torso * Vector3(0, 0.091, -0.279), Vector3(0.11, 0.038, 0.006), SEAL, torso, 0.32)
	_part(chest + torso * Vector3(0, 0.091, -0.286), Vector3(0.083, 0.011, 0.003), _trim, torso, 0.36)
	_part(chest + torso * Vector3(0.052, 0.0, 0.199), Vector3(0.01, 0.03, 0.004), _stripe, torso, 0.4)
	_part(chest + torso * Vector3(0.0, 0.099, 0.16), Vector3(0.067, 0.018, 0.008), WEAVE, torso, 0.32)
	var neck := chest + torso.y * 0.208
	_part(neck, Vector3(0.152, 0.053, 0.144), SEAL, torso)
	_part(neck + torso.y * 0.025, Vector3(0.157, 0.016, 0.149), METAL, torso, 0.55, 0.28, 0.68)
	var head := torso * Basis(Vector3.UP, 0.0 if limp else sin(time * 1.3) * 0.28) * Basis(Vector3.RIGHT,
		0.49 if limp else (0.18 + 0.09 * sin(time * 1.9) if buckled or working else -0.11))
	var helmet := neck + head.y * 0.174
	_part(helmet, Vector3(0.15, 0.175, 0.16), _plate, head, 0.82)
	_part(helmet + head.z * 0.076, Vector3(0.153, 0.119, 0.126), SEAL, head, 0.73)
	_part(helmet + head.z * 0.093, Vector3(0.149, 0.098, 0.122), Color(0.051, 0.113, 0.147), head, 0.76, 0.12, 0.73)
	_part(helmet + head * Vector3(0, -0.116, 0.128), Vector3(0.096, 0.031, 0.058), METAL, head, 0.44)
	for i in 5:
		_part(helmet + head * Vector3((i - 2) * 0.023, -0.117, 0.186), Vector3(0.006, 0.017, 0.005), SEAL, head, 0.38)
	_part(helmet + head.y * 0.159, Vector3(0.029, 0.019, 0.10), _trim, head)
	_part(helmet + head * Vector3(0, 0.116, 0.105), Vector3(0.128, 0.019, 0.058), _plate, head, 0.6)
	for side: float in [-1.0, 1.0]:
		var cycle := swing * side
		# Reinforced jaw rails, pack frame and waist service fittings.
		_link(helmet + head * Vector3(side * 0.133, -0.036, 0.06),
			helmet + head * Vector3(side * 0.077, -0.115, 0.144), 0.022, _plate)
		_part(chest + torso * Vector3(side * 0.15, 0.0, -0.243), Vector3(0.015, 0.19, 0.022), SEAL, torso)
		_part(chest + torso * Vector3(side * 0.146, 0.122, -0.246), Vector3(0.021, 0.027, 0.025), _trim, torso, 0.4)
		_part(Vector3(side * 0.115, 0.067, 0.132), Vector3(0.045, 0.054, 0.028), WEAVE, Basis.IDENTITY, 0.36)
		_part(Vector3(side * 0.115, 0.09, 0.158), Vector3(0.047, 0.016, 0.006), SEAL, Basis.IDENTITY, 0.36)
		_part(helmet + head.x * side * 0.149, Vector3(0.024, 0.078, 0.069), METAL, head)
		_part(helmet + head * Vector3(side * 0.153, 0.026, 0.063), Vector3(0.023, 0.018, 0.017), LAMP, head, 0.55, 0.3, 0.0, 3.0)
		_link(chest + torso * Vector3(0.156 * side, 0.16, 0.10), torso * Vector3(0.092 * side, 0.13, 0.15), 0.022, _trim)
		_part(Vector3(0.18 * side, 0.076, 0), Vector3(0.048, 0.065, 0.091), METAL, Basis.IDENTITY, 0.32)
		_part(chest + torso * Vector3(side * 0.13, 0.041, 0.146), Vector3(0.018, 0.117, 0.018), _trim, torso, 0.37)
		_part(chest + torso * Vector3(side * 0.13, -0.036, 0.166), Vector3(0.025, 0.024, 0.011), METAL, torso, 0.32)
		_part(helmet + head * Vector3(side * 0.153, -0.022, 0.022), Vector3(0.028, 0.017, 0.045), _trim, head, 0.42)
		# Flexible umbilicals curve from the helmet ring to the pack.
		var port := neck + torso * Vector3(side * 0.126, -0.017, 0.063)
		var elbow_joint := chest + torso * Vector3(side * 0.19, 0.189, -0.011)
		_link(port, elbow_joint, 0.021, SEAL)
		_link(elbow_joint, chest + torso * Vector3(side * 0.135, 0.163, -0.18), 0.021, SEAL)
		# Upper arm, elbow bearing, gauntlet and glove.
		var shoulder := chest + torso * Vector3(0.219 * side, 0.092, 0)
		var raise := 0.14
		var bend := 0.36
		var spread := 0.12
		if loose:
			raise = 0.34 + cycle * 0.45
			bend = 0.77 + sin(time * 1.9 + side) * 0.38
			spread = 0.95 + side * 0.5 + cycle * 0.16
		elif limp:
			raise = -0.16
			bend = 0.22
		elif moving:
			raise = -cycle * 0.63 if walking else 1.3 - cycle * 1.13
			bend = 0.87 if walking else 0.63 - cycle * 0.37
		elif working or buckled:
			raise = 0.55 + cycle * (0.35 if working else 0.07)
			bend = 0.87 + (0.27 if working else 0.09) * sin(time * 3.1 + side)
		var upper := torso * Basis(Vector3.BACK, side * spread) * Basis(Vector3.RIGHT, -raise)
		var fore := upper * Basis(Vector3.RIGHT, -bend) * Basis(Vector3.UP, -side * 0.23)
		var elbow := shoulder - upper.y * 0.302
		var wrist := elbow - fore.y * 0.262
		_link(shoulder, elbow, 0.083, _cloth)
		_part(shoulder, Vector3(0.097, 0.117, 0.111), _plate, upper, 0.51)
		_part(shoulder - upper.y * 0.123, Vector3(0.085, 0.024, 0.09), _trim, upper, 0.43)
		_part(elbow, Vector3.ONE * 0.084, SEAL)
		_link(elbow, wrist, 0.075, _cloth)
		_part(elbow - fore.y * 0.131 + fore.z * 0.045, Vector3(0.074, 0.105, 0.039), _plate, fore, 0.5)
		_part(elbow - fore.y * 0.06, Vector3(0.081, 0.014, 0.082), SEAL, fore, 0.41)
		_part(wrist + fore.y * 0.038, Vector3(0.085, 0.032, 0.086), SEAL, fore, 0.42)
		_part(wrist - fore.y * 0.057, Vector3(0.062, 0.094, 0.056), _cloth, fore)
		_part(wrist - fore.y * 0.053 + fore.z * 0.05, Vector3(0.031, 0.05, 0.027), SEAL, fore)
		for finger in 4:
			var pad := Vector3((finger - 1.5) * 0.027, -0.129 + absf(finger - 1.5) * 0.008, 0.027)
			_part(wrist + fore * pad, Vector3(0.015, 0.045, 0.022), SEAL, fore, 0.66)
		_part(shoulder + upper * Vector3(0.09 * side, 0, 0), Vector3(0.015, 0.048, 0.055), _stripe, upper, 0.35)
		_part(wrist + fore * Vector3(side * 0.073, 0.14, 0.0), Vector3(0.015, 0.049, 0.045), SEAL, fore, 0.35)
		_part(wrist + fore * Vector3(side * 0.087, 0.14, 0.0), Vector3(0.003, 0.035, 0.028), LAMP, fore, 0.35, 0.4, 0.0, 1.8)
		var hip := Vector3(side * 0.102, -0.042, 0)
		var lift := 0.53 if buckled else (0.33 if working else 0.08)
		var knee_bend := lift + 0.13
		if moving:
			lift = (0.15 + cycle * 0.6) if walking else (0.44 + cycle * 0.35)
			knee_bend = 0.18 + maxf(0.0, side * cos(_phase)) * 0.93 if walking else lift + 0.33
		elif loose:
			lift = 0.22 + cycle * 0.34
			knee_bend = 0.51 + cycle * 0.27
		var thigh := Basis(Vector3.BACK, side * (0.3 if loose else 0.065)) * Basis(Vector3.RIGHT, -lift)
		var shin := thigh * Basis(Vector3.RIGHT, knee_bend)
		var knee := hip - thigh.y * 0.41
		var foot := knee - shin.y * 0.401
		_link(hip, knee, 0.105, _cloth)
		_part(hip - thigh.y * 0.187 + thigh.z * 0.087, Vector3(0.078, 0.114, 0.031), WEAVE, thigh, 0.42)
		_part(hip - thigh.y * 0.116 + thigh.z * 0.112, Vector3(0.076, 0.025, 0.009), SEAL, thigh, 0.35)
		_part(hip - thigh.y * 0.136 + thigh.z * 0.125, Vector3(0.019, 0.02, 0.008), METAL, thigh, 0.35)
		_part(hip - thigh.y * 0.279, Vector3(0.11, 0.021, 0.11), SEAL, thigh, 0.58)
		_part(knee, Vector3.ONE * 0.098, SEAL)
		_part(knee + shin.z * 0.065, Vector3(0.092, 0.097, 0.06), _plate, shin, 0.48)
		_link(knee, foot, 0.092, _cloth)
		_part(foot + shin.y * 0.217, Vector3(0.095, 0.115, 0.102), _plate, shin, 0.55)
		_part(foot + shin.y * 0.112, Vector3(0.095, 0.019, 0.10), _trim, shin, 0.51)
		_part(foot + shin.z * 0.055, Vector3(0.092, 0.101, 0.159), SEAL, shin, 0.45)
		_part(foot + shin.z * 0.055 - shin.y * 0.087, Vector3(0.096, 0.026, 0.16), WEAVE, shin, 0.34)
		_part(foot + shin.z * 0.166, Vector3(0.094, 0.072, 0.054), _plate, shin, 0.43)
		for lug in 4:
			_part(foot + shin.z * (lug * 0.078 - 0.063) - shin.y * 0.114,
				Vector3(0.088, 0.009, 0.022), SEAL, shin, 0.33)
	# The last instances are the gimballed couch and its instrument bar.
	# The same rig can leave the station without carrying the chair along.
	var suit_count := _count
	if buckled or not _ready_parts:
		_part(Vector3(0, 0.012, -0.37), Vector3(0.35, 0.99, 0.055), METAL, Basis.IDENTITY, 0.33)
		_part(Vector3(0, 0.35, -0.288), Vector3(0.314, 0.627, 0.079), SEAL, Basis.IDENTITY, 0.48)
		_part(Vector3(0, 0.767, -0.235), Vector3(0.245, 0.204, 0.086), _cloth, Basis.IDENTITY, 0.53)
		_part(Vector3(0, -0.137, -0.17), Vector3(0.288, 0.22, 0.126), SEAL, Basis.IDENTITY, 0.42)
		for side: float in [-1.0, 1.0]:
			_link(Vector3(side * 0.3, -0.92, -0.31), Vector3(side * 0.3, 0.93, -0.31), 0.047, _cloth)
			_link(Vector3(side * 0.118, 0.516, 0.126), Vector3(side * 0.054, 0.083, 0.148), 0.025, SEAL)
			_link(Vector3(side * 0.286, 0.045, -0.22), Vector3(side * 0.048, 0.083, 0.14), 0.026, SEAL)
			_part(Vector3(side * 0.13, -0.758, 0.009), Vector3(0.126, 0.215, 0.14), SEAL, Basis.IDENTITY, 0.48)
			_link(Vector3(side * 0.147, -0.75, -0.09), Vector3(side * 0.147, -0.74, -0.327), 0.064, METAL)
		_link(Vector3(-0.326, -0.18, -0.33), Vector3(-0.326, -0.145, 0.61), 0.036, METAL)
		var panel := Basis(Vector3.RIGHT, 0.44)
		_part(Vector3(0, -0.129, 0.61), Vector3(0.34, 0.143, 0.029), SEAL, panel, 0.28)
		_part(Vector3(0, -0.119, 0.58), Vector3(0.311, 0.114, 0.005), LAMP, panel, 0.3, 0.2, 0.0, 1.15)
	var count := _count if buckled else suit_count
	if multimesh.visible_instance_count != count:
		multimesh.visible_instance_count = count
	if not _ready_parts:
		multimesh.reset_instances_physics_interpolation()
		_ready_parts = true
