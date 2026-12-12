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
const FINISH := preload("res://scripts/hull_finish.gd")
const Garment := preload("res://scripts/suit_garment.gd")
const Glove := preload("res://scripts/suit_glove.gd")
const SuitPanel := preload("res://scripts/suit_panel.gd")
const Helmet := preload("res://scripts/pressure_helmet.gd")
const WEB_SUITS := "res://web_cache/suits.res"
const Work := preload("res://scripts/suit_work.gd")
const Tester := preload("res://scripts/repair_kit.gd")
const BRANCHES := {"MCRN": "MCRN", "UNN": "UNN", "LACONIA": "LIN", "JOVIAN": "JFS", "CHORUS": "CHOR"}
static var _shape: SphereMesh
static var _close_shape: SphereMesh
var _garment: MeshInstance3D
var _arm_patch: MeshInstance3D
var _palette := PackedVector4Array()
var _gloves: Array[MeshInstance3D] = []
var _helmet: MeshInstance3D
var _controls: MeshInstance3D
var _duty: Work
var _job := ""
var work_contact := ""
var assisting := false
var linked_oxygen := 1.0
var partner_offset := Vector3.ZERO
var _sleeve := Transform3D.IDENTITY
var _sleeve_weight := 0.0
var _knee_load := 0.0
var _opposite := false
# Signed by the receiving shoulder. The helmet and arm lag behind the load.
var _support := 0.0
var _load := 0.0
var _lag := 0.0
var _settling := 0.0
var _sway := 0.0
var _sway_speed := 0.0
var _breathing := false
var _tester: MeshInstance3D
var _pump: MeshInstance3D
var _held_tool := Transform3D.IDENTITY
var _tool_release := Transform3D.IDENTITY
var _station := Transform3D.IDENTITY
var _leaving := INF
# Upper arm, forearm and glove for each hand in deck space.
var _last_arm: Array[Basis] = [Basis.IDENTITY,Basis.IDENTITY,Basis.IDENTITY,
	Basis.IDENTITY,Basis.IDENTITY,Basis.IDENTITY]
var _close := false
var _branch: int
var _plate: Color
var _cloth: Color
var _trim: Color
var _count := 0
var _stripe: Color
var _base_role: String
var _slot: int
var _offset := 0.0
var _ready_parts := false
const STRIDE := 1.16 # mean metres between heel strikes on the same side
const STANDING_WIDTH := 0.156 # centreline to each boot
const LEAD := STRIDE * 0.25 # distance from belt to planted ankle at contact
# In a supported kneel the hard face of the knee cup and the rounded
# toe of the folded boot both rest on the deck, 0.94 m below the rig.
const KNEE_REST := Vector3(0.176, -0.823, 0.147)
const REAR_ANKLE := Vector3(0.176, -0.817, KNEE_REST.z - sqrt(0.401*0.401 - 0.006*0.006))
const FOLDED_BOOT := 2.409
var _phase := 0.0
var _gait := 0.0
var _momentum := 0.0
var _surge := 0.0
var _steer := 0.0
var _corner := 0.0
var _pivot := 0.0
var _course := Vector3.BACK
var _support_pose := Vector3.ZERO
var _pack := Vector3.ZERO
var _strap := 0.0
var _catch := 0.0
var _braking_side := 0.0
var _bar_load := 0.0
var _bar_lag := 0.0
var _care_shift := 0.0
var _work_lag := 0.0
var _returning := false
var _last_tool := ""
var _last_hand := 0.0
var _release_age := INF
var _first_step := -1
var _step_load := Vector3.ZERO # previous, planted, incoming heel
var _launch := Vector2.ZERO
var _remaining := INF
var _stopping := false
var _stop_time := 0.0
var _support_side := 0.0
var _footfalls: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
var _strikes := Vector2i(-1,-1)
var _on_deck := false
var _right_first := false
var _braced := 0.0
var _plant := Vector2.ZERO
var _approach := 0.0
var _effort := 0.0
var _work := 0.0
var _testing_time := 0.0
## Negative until both gloves touch the tester. The listener follows the
## rendered grip so pinning, a lost task or a release also stops the cues.
var tester_stroke := -1.0
var tester_rate := 1.0
## Only the camera subject hears a recorded breathing cycle.
var chest_lift := NAN
var _heading := 0.0
var _shift := Vector3.ZERO
var _last_pos := Vector3.INF


# Reuse the hull stroke alphabet for the stitched ID tapes. The last
# three atlas rows are blank to keep the UV boundaries power-of-two.
static func _id_tapes() -> ImageTexture:
	var img := Image.create(160, 320, false, Image.FORMAT_L8)
	var row := 0
	for word: String in BRANCHES.values():
		var x := 80.0 - (word.length() * 4.5 - 1.5) * 3.0
		for ch in word:
			var strokes: Array = ShipDefs.GLYPHS[ch]
			for i in range(0, strokes.size(), 4):
				var start := Vector2(strokes[i], strokes[i + 1])
				var end := Vector2(strokes[i + 2], strokes[i + 3])
				for j in 33:
					var q := start.lerp(end, j / 32.0)
					img.fill_rect(Rect2i(roundi(x + q.x * 6) - 2, row * 40 + 30 - roundi(q.y * 5), 5, 5), Color.WHITE)
			x += 27.0
		row += 1
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# The web export saves the same mesh dictionaries the procedural
# builders fill. Load them only for the first high-detail closeup.
static func _load_suits() -> void:
	var suits := load(WEB_SUITS)
	if suits != null:
		Garment._pattern = suits.get_meta(&"pattern")
		Glove._palms = suits.get_meta(&"palms")
		SuitPanel._kits = suits.get_meta(&"panels")
		Helmet._models = suits.get_meta(&"helmets")


func set_closeup(enabled: bool, member: CrewMember = null) -> void:
	_breathing = enabled and member != null and not member.dead()
	if enabled:
		if _controls == null:
			if Garment._pattern == null and OS.has_feature("web") and ResourceLoader.exists(WEB_SUITS):
				_load_suits()
			var panel := SuitPanel.new()
			_controls = MeshInstance3D.new()
			_controls.mesh = panel.model(_base_role)
			_controls.material_override = panel.finish(_trim, 5.4)
			add_child(_controls)
		if member != null:
			var material := _controls.material_override as ShaderMaterial
			material.set_shader_parameter(&"reserves", Vector2(member.oxygen, member.suit_integrity))
	if enabled == _close:
		return
	_close = enabled
	_ready_parts = false
	if enabled and _helmet == null:
		_garment = Garment.new().fitted(_plate,_cloth,_trim,_stripe,_slot)
		_palette.resize(30)
		add_child(_garment)
		var builder := Helmet.new()
		_helmet = MeshInstance3D.new()
		_helmet.mesh = builder.model(_base_role)
		_helmet.material_override = builder.shell_finish(_trim,_offset,_base_role,_plate,_stripe)
		add_child(_helmet)
		for side: float in [-1.0, 1.0]:
			var glove := Glove.new().fitted(side, _controls.material_override)
			add_child(glove)
			_gloves.append(glove)
		if OS.has_feature("web"):
			# Match the wider body bounds. Crossing the edge of a light
			# volume can otherwise trigger a new WebGL program per fitting.
			for part: MeshInstance3D in [_helmet, _controls, _gloves[0], _gloves[1]]:
				part.extra_cull_margin = 1.25
	if _helmet != null:
		_helmet.visible = enabled
		_garment.visible = enabled
		_controls.visible = enabled
		for glove in _gloves:
			glove.visible = enabled
	if _tester != null:
		_tester.hide()
	if _duty != null:
		_duty.hide()
	if enabled and _close_shape == null:
		_close_shape = SphereMesh.new()
		_close_shape.radius = 1.0
		_close_shape.height = 2.0
		_close_shape.radial_segments = 40
		_close_shape.rings = 26
		_close_shape.material = _shape.material
	var mesh := _close_shape if enabled else _shape
	if multimesh.mesh != mesh:
		multimesh.mesh = mesh


## Build the shared suit mesh, markings and shader during battle loading.
## An ejection may be the first time a crew member appears in the scene.
static func prepare_mesh() -> void:
	if _shape != null:
		return
	_shape = SphereMesh.new()
	_shape.radius = 1.0
	_shape.height = 2.0
	_shape.radial_segments = 16
	_shape.rings = 10
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/pressure_suit.gdshader")
	mat.set_shader_parameter(&"twill", preload("res://assets/finishes/denim_fabric_03_nor_gl_1k.jpg"))
	mat.set_shader_parameter(&"tapes", _id_tapes())
	mat.set_shader_parameter(&"textile", FINISH.noise_map())
	_shape.material = mat
	mat.shader.get_rid()
	_shape.get_rid()


func _init(role: String, index: int, faction: String) -> void:
	prepare_mesh()
	_branch = maxi(BRANCHES.keys().find(faction), 0)
	var uniform: Array = UNIFORMS.get(faction, UNIFORMS.UNN)
	_plate = uniform[0]
	_cloth = uniform[1]
	_trim = uniform[2]
	_stripe = STRIPE.get(role, _trim)
	_base_role = role
	_slot = index
	_offset = index * 2.37
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = _shape
	multimesh.instance_count = 192
	custom_aabb = AABB(Vector3.ONE * -1.35, Vector3.ONE * 2.7)
	pose(0.0, "station", true)


func _part(p: Vector3, r: Vector3, color: Color, rot := Basis.IDENTITY, curve := 0.68,
		rough := 0.54, metal := 0.12, light := 0.0, tape := false, sleeve := false) -> void:
	multimesh.set_instance_transform(_count, Transform3D(rot * Basis.from_scale(r), p + _shift))
	if not _ready_parts:
		# Opaque surfaces use the spare alpha channel to distinguish paint,
		# woven pressure garment, and rubber seals from bare hardware.
		var tint := color.srgb_to_linear()
		if sleeve:
			# Sew the stripe to the deformed sleeve. Its otherwise constant
			# material parameters store the faction colour for this part.
			tint.a = 0.59
			var pigment := _trim.srgb_to_linear()
			rough = pigment.r
			metal = pigment.g
			light = pigment.b
		elif tape:
			tint.a = 0.025 + float(_branch) * 0.035
		elif color == _plate:
			tint.a = 0.25
		elif color == _cloth or color == WEAVE:
			tint.a = 0.55 if r.y > r.x * 1.65 and color == _cloth else 0.46
		elif color == SEAL:
			tint.a = 0.75
		elif color == _trim:
			tint.a = 0.87
		elif color == LAMP and r.x > 0.2:
			tint.a = 0.94
		multimesh.set_instance_color(_count, tint)
		multimesh.set_instance_custom_data(_count, Color(curve, rough, metal, light))
	_count += 1


func _link(a: Vector3, b: Vector3, r: float, color: Color, curve := 0.67) -> void:
	var rot := Basis(Quaternion(Vector3.UP, (b - a).normalized()))
	_part((a + b) * 0.5, Vector3(r, a.distance_to(b) * 0.5 + r * 0.22, r), color, rot, curve)


# Both tasks can be performed left-handed. Choose once, before lifting
# the instrument. Keep the last good frame while the hand withdraws.
func _reach_partner(other: CrewRig, first: bool, dt: float) -> float:
	var active := _close and _job in ["triage", "transfer"]
	var near := active and other != null and other.visible and other._close
	var side := 0.0
	if near:
		var relative := transform.affine_inverse() * other.transform
		if first or (_work < 0.24 and _testing_time == 0.0):
			_opposite = relative.origin.x < 0.0
		var socket := 0 if relative.origin.dot(relative.basis.x) > 0.0 else 15
		var p := other._palette
		var shoulder := Vector3(p[socket].w,p[socket+1].w,p[socket+2].w)
		var axis := p[socket+1]
		var up := relative.basis * Vector3(axis.x,axis.y,axis.z)
		var at := relative * shoulder
		if _opposite:
			up.x *= -1
			at.x *= -1
		# A moving or sideways sleeve can leave reach. Fade to the
		# remote reading rather than stretching either limb.
		near = at.x > 0.25 and up.y > 0.55
		if near:
			_sleeve = Transform3D(Basis(Quaternion(Vector3.UP,up.normalized())),at)
			side = -1.0 if socket == 0 else 1.0
	elif not active:
		_opposite = false
	_sleeve_weight = move_toward(_sleeve_weight, 1.0 if near else 0.0, 4.2*dt) if active else 0.0
	# Let go with the hand first. A retreating shoulder can move out
	# of reach in a few frames, but the pack still has to come up
	# over the planted foot before the rear knee can leave the deck.
	var low := (1.0 - smoothstep(0.07, 0.23, _sleeve.origin.y)) if near else 0.0
	_knee_load = move_toward(_knee_load, low, dt * (4.2 if near else 1.03)) if active else 0.0
	return side


# Choose a distance once per heel strike. Both legs can reconstruct the
# last two steps, including the interval where both boots are planted.
func _step_length(step: int, load: float) -> float:
	# A longer pair of steps gives way to a shorter checking step.
	# Keep some persistent left/right bias across changes in cadence.
	var reach := 0.149*sin(step*1.94 + _offset) + 0.093*sin(step*0.83)
	var bias := cos(_offset) * (0.043 if step%2 == 0 else -0.043)
	return clampf(STRIDE * 0.5 * (1.0 + reach + bias) - 0.055*load, 0.412, 0.694)


# A checking step lands wide. A long step lands closer to the centre
# line. Choose the lateral position with the length, before heel strike.
func _heel_inset(length: float, weight: float) -> float:
	return maxf(0.0, 0.021 - 0.012*weight + 0.128*(length-0.55))


func _heel_pitch(strike: int, strain: float) -> float:
	return 0.324 + 0.04*sin(strike*1.77+_offset) - 0.048*strain


func _advance_walk(travel: float) -> void:
	var step := floori(_phase / PI)
	if _gait == 0.0:
		_step_load = Vector3.ONE * _effort
	var length := _step_length(step, _step_load.y)
	if _gait == 0.0:
		# Start over a stationary foot, accounting for a staggered
		# work stance. Remember the other boot's starting depth too.
		_first_step = step
		_launch = Vector2(-_plant.x, _plant.y) * 0.13
		_phase = (step + (LEAD - _launch[step % 2]) / length) * PI
	var distance := (_phase / PI - step) * length + travel
	while distance >= length:
		distance -= length
		step += 1
		# Under load take shorter, wider steps. A change in thrust can
		# affect the next footfall but must never move a planted sole.
		_step_load = Vector3(_step_load.y, _step_load.z, _effort)
		length = _step_length(step, _step_load.y)
	_phase = (step + distance / length) * PI


# Heel and toe match the tread endpoints used for the contact shadow.
# Keep them in deck space until the ankle is solved against the moving hip.
func _footprint(side: float, gait: float, strain: float, variation: float, plant: float) -> Transform3D:
	var leg := 0 if side < 0.0 else 1
	var boot := Basis(Vector3.UP, side * 0.108)
	var at := Vector3(side * STANDING_WIDTH, -0.817 + 0.035 * sin(PI * plant), 0.13 * side * plant)
	var support := _stopping and _support_side == side
	if support:
		# Keep the loaded sole in deck space through the braking step.
		# Wait for the opposite heel before setting this boot down in
		# its working stance or taking a short closing step at rest.
		var fixed := transform.affine_inverse() * _footfalls[leg]
		var anchor := fixed.origin
		var finish := smoothstep(0.22,0.46,_stop_time)
		if Vector2(anchor.x,anchor.z).length() > 0.49:
			# The crew member changed decks during the stop.
			finish = 1.0
		elif _job != "" and _work > 0.0:
			finish = smoothstep(0.0,0.84,plant)
		else:
			at.y += 0.042*sin(PI*finish)
		at.x = lerpf(anchor.x,at.x,finish)
		at.z = lerpf(anchor.z,at.z,finish)
		boot = fixed.basis.slerp(boot,finish)
		if finish >= 1.0:
			_support_side = 0.0
	if gait <= 0.0:
		return Transform3D(boot, at)
	var step := floori(_phase / PI)
	var length := _step_length(step, _step_load.y)
	var advance := fposmod(_phase / PI, 1.0) * length
	var phase := fposmod(_phase / TAU + (0.5 if side > 0.0 else 0.0), 1.0)
	var previous := _step_length(step - 1, _step_load.x) if phase >= 0.5 else 0.0
	var depth := minf(LEAD - previous - advance, _remaining)
	# The first and last steps meet the wider standing stance.
	var narrow := smoothstep(0.0, 0.21, _remaining - depth)
	if step - (1 if phase >= 0.5 else 0) <= _first_step:
		narrow = 0.0
	# Index the heel strike, not the current frame. The same shoe
	# continues to bear weight across the next heel strike.
	var strike := step - (1 if phase >= 0.5 else 0)
	var weight := _step_load.x if phase >= 0.5 else _step_load.y
	var support_length := previous if phase >= 0.5 else length
	var inset := _heel_inset(support_length,weight) * narrow
	var next_inset := 0.0
	# Delay toe-off under load. The pack transfers between two
	# planted boots for longer before the back knee drives through.
	var stance := 0.578 + 0.034*weight + 0.011*sin(strike*1.87+_offset)
	# Lift the trailing tread as soon as the opposite heel has taken
	# the weight. A pivot leaves less time for swinging through.
	var turning := maxf(absf(_corner),_pivot)
	stance -= 0.046*turning
	var push := 0.61 + 0.057*sin(strike*1.27+_offset) - 0.047*weight
	# Carry a long stride farther over the ball of the foot. On the
	# short checking step lift early enough to let the knee through.
	var stride := clampf((support_length-0.55)/0.135,-1.0,1.0)*(1.0-turning)
	stance += 0.022*stride
	push += 0.051*stride
	var pitch := push * smoothstep(0.36, stance, phase)
	var fulcrum := 0.193
	var swing := 0.0
	var flex := Basis.IDENTITY
	var clearance := 0.0
	if phase < stance:
		# Roll from heel to sole. Push off on the leading tread.
		if phase < 0.128:
			pitch = -_heel_pitch(strike,weight) * (1.0 - smoothstep(0.0, 0.128, phase))
			fulcrum = -0.085
	else:
		var start := step == _first_step
		var from := LEAD - _launch[step % 2] if start else 0.0
		var launch := 0.5 + 0.5 * from / length if start else stance
		var u := smoothstep(launch, 1.0, phase)
		# A shorter step can swing through earlier, leaving the boot
		# time to seek the deck while the far heel starts to rise.
		u += (0.24+0.11*side+0.40*sin(1.17*step+_offset))*u*(1.0-u)*(1.0-turning)
		swing = u
		# Interpolate between fixed footprints. Shorten the last
		# step before it reaches the work site.
		var landing := minf(LEAD + length - advance, _remaining)
		if start:
			depth = from + _launch[1 - step % 2] - advance
		depth = lerpf(depth, landing, u)
		next_inset = _heel_inset(_step_length(step+1,_step_load.z),_step_load.z)
		next_inset *= smoothstep(0.0,0.21,_remaining-landing)
		inset = lerpf(inset,next_inset,u)
		var arc := 4.0 * u * (1.0 - u)
		at.y += (0.035 + 0.005 * variation + 0.004 * side - 0.005*strain) * arc * (1.58 - u) * gait
		# Keep the heel clear until the heading is locked at contact.
		var flight := clampf((phase-launch)/maxf(0.001,1.0-launch),0.0,1.0)
		at.y += (0.009 + 0.022*absf(_corner)) * sin(PI*flight) * gait
		# Clear the opposite ankle on the inside edge of the tread.
		# The ankle straightens before the heel takes the next load.
		var pass_by := arc * gait * (1.0 - u)
		clearance = side * (0.037 - 0.009 * variation + 0.059*absf(_corner)) * pass_by
		flex = Basis(Vector3.UP, side*pass_by*(0.13+0.032*variation))
		flex *= Basis(Vector3.BACK, side*pass_by*(0.215-0.06*strain))
		# The ankle trails the flexing knee before the toes rise.
		# Transfer the pivot while the entire sole clears the deck.
		pitch *= 0.0 if start else 1.0 - smoothstep(stance, 0.842, phase)
		pitch -= _heel_pitch(strike+2,_step_load.z) * (u if start else smoothstep(0.771, 0.949, phase))
		fulcrum = -0.085 if start else lerpf(0.193, -0.085, smoothstep(0.758, 0.838, phase))
	var settle := smoothstep(0.0, 1.0, gait) if _stopping else 1.0
	if _stopping and phase >= 0.5 and depth < 0.0:
		# Recover the trailing foot when the waypoint drops out.
		at.y += 0.037 * sin(PI * settle) * smoothstep(0.0, 0.18, -depth)
	if not support:
		at.x -= side * inset * settle
		at.z += depth * settle
		# Store both heel strikes before the boot rolls off the toe.
		# A change of heading can steer the swinging foot, never the
		# planted tread. The cutaway projects away one axis of travel.
		if _on_deck and not _stopping and (phase < stance or _strikes[leg] == strike):
			var pivoting := turning
			var inverse := transform.affine_inverse()
			var landing := at
			if phase < stance:
				landing.z = depth
			else:
				landing.z = minf(LEAD+length-advance,_remaining)
				landing.x = side * (STANDING_WIDTH - next_inset)
			if pivoting > 0.001:
				# During a reversal the route can run almost straight back
				# under the wearer. Plant for that line of travel while
				# the pelvis is still rotating toward it.
				var turn := Basis(Vector3.UP,0.52*_corner)
				boot = turn*boot
				var other := inverse * _footfalls[1-leg].origin
				var step_to := turn.x * side * 0.169 + 0.167*_course
				step_to.z += 0.43*maxf(0.0,landing.z-LEAD)
				landing.x = lerpf(landing.x,step_to.x,pivoting)
				landing.z = lerpf(landing.z,step_to.z,pivoting)
				landing.x = side*maxf(side*landing.x, minf(0.384,side*other.x+0.258+0.034*pivoting))
				# Step past the toe when turning forward. On a reversal,
				# catch the weight behind the planted heel instead.
				landing.z += 0.156*smoothstep(0.0,0.14,side*other.x)*smoothstep(0.20,0.73,_course.z)
				var cross := smoothstep(-0.082,0.11,side*other.x) * (1.0-smoothstep(0.05,0.58,_course.z))
				landing.z = lerpf(landing.z,minf(landing.z,maxf(-0.225,other.z-0.4)),cross)
				landing.x = lerpf(landing.x,side*0.284,cross)
			if phase < stance and _strikes[leg] != strike:
				_footfalls[leg] = transform * Transform3D(boot,landing)
				_strikes[leg] = strike
			var fixed := inverse * _footfalls[leg]
			at.x = lerpf(fixed.origin.x, landing.x, swing)
			at.z = lerpf(fixed.origin.z, landing.z, swing)
			boot = fixed.basis.slerp(boot,swing)
		at.x += clearance
		boot *= flex
	if not _stopping and phase < 0.5:
		_support_side = side
		if not _on_deck:
			_footfalls[leg] = transform * Transform3D(boot, at)
	var pivot := Vector3(0, -0.123, fulcrum)
	var rock := Basis(Vector3.RIGHT, pitch * gait)
	return Transform3D(boot * rock, at + boot * (pivot - rock * pivot))


## Couch backs face aft. Under thrust feet point toward the drive. In free
## fall the leading hand reaches along the actual direction of travel.
func aboard(p: Vector3, goal: Vector3, task: String, buckled: bool, g: float,
		t: float, dt: float, section_view: bool, partner: CrewRig = null) -> void:
	var moving := task in ["transit", "brace"] and not buckled
	var delta := goal - p
	var local_pos := p
	# Treat the last few centimetres as part of the same stride. The next
	# simulation tick may still say transit while the target is underfoot.
	var along_deck := Vector2(delta.x, delta.y).length_squared() > 0.0004
	var walk := moving and g > 0.35 and (along_deck or absf(delta.z) < 0.02)
	var first := not _last_pos.is_finite()
	var last_heading := _heading
	var departing := walk and _gait == 0.0
	_on_deck = not section_view
	if departing or section_view:
		_strikes = Vector2i(-2,-2)
	if first:
		_heading = 0.0
		_bar_load = 0.0
		_bar_lag = 0.0
		_care_shift = 0.0
	var target := Basis(Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT)
	if buckled:
		target = Basis(Vector3.UP, PI - (0.52 if section_view else 0.0))
	elif moving and delta.length_squared() > 0.002:
		if not walk:
			var up := delta.normalized()
			var face := Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.UP
			var right := up.cross(face).normalized()
			target = Basis(right, up, right.cross(up))
		elif _job == "repair" and _work > 0.0 and not first:
			# Pull the ferrule clear before turning toward a new assignment.
			_heading = lerp_angle(_heading, -atan2(delta.y,delta.x), 1.0-smoothstep(0.16,0.65,_work))
		else:
			_heading = -atan2(delta.y, delta.x)
	if walk and not first:
		# The eyes pick the route before the shoulders and belt come
		# around. A reversal takes several short steps under the pack.
		var error := angle_difference(last_heading,_heading)
		_steer = lerpf(_steer, clampf(error,-1.0,1.0), 1.0-exp(-6.6*dt))
		var rate := (3.48-0.47*_effort) * (0.28+0.72*smoothstep(0.0,0.49,absf(_steer)))
		_heading = rotate_toward(last_heading,_heading,dt*rate)
	else:
		_steer = 0.0
	if not buckled and (walk or not moving):
		# Keep facing the work site when the last waypoint drops out.
		target = target.rotated(Vector3.FORWARD, _heading)
	if section_view:
		# Project the occupied aisle onto the open face of the longitudinal
		# cut. The other coordinates are the simulation's deck positions.
		p.x = 0.43
	var previous := transform
	var blend := 1.0 if first else 1.0 - exp(-23.0 * dt)
	basis = basis.slerp(target, blend).orthonormalized()
	var steering := previous.basis.z.signed_angle_to(basis.z,previous.basis.y) if walk and not first else 0.0
	_corner = lerpf(_corner,clampf(steering/maxf(dt*3.4,0.001),-1.0,1.0),1.0-exp(-12.0*dt)) if walk else 0.0
	# Let the outside foot finish the pivot before accelerating back
	# into a full stride. The pack takes longer to come out of a turn.
	_pivot = lerpf(_pivot,absf(_corner),1.0-exp(-6.4*dt)) if walk else 0.0
	_course = basis.transposed() * delta.normalized() if walk and along_deck else Vector3.BACK
	var before := position
	# Let the pelvis check its motion during a pivot. Follow the new
	# line as the outside boot takes the load.
	position = position.lerp(p, blend*(1.0-0.46*absf(_corner)-0.24*_pivot))
	# Use actual rendered displacement for the stance leg. In the cutaway
	# the aisle is projected and motion along its hidden axis still counts.
	var travel := 0.0
	if not first:
		travel = _last_pos.distance_to(local_pos) if section_view else position.distance_to(before)
		if walk and (_gait > 0.0 or travel > dt * 0.04 or absf(steering) > dt*0.1):
			var advance := travel + 0.41*absf(steering)
			if _pivot > 0.14 and _gait > 0.0:
				# During the pivot the torso can overtake the boots.
				# Limit cadence on the quickest recovery steps.
				advance = minf(advance,dt*3.55*_step_length(floori(_phase/PI),_step_load.y))
			_advance_walk(minf(advance,1.0))
			if departing and _on_deck:
				# Start with the actual stance at the old heading.
				for leg in 2:
					var side := 2.0*leg - 1.0
					var foot := Vector3(side*STANDING_WIDTH,-0.817,_launch[leg])
					_footfalls[leg] = previous * Transform3D(Basis(Vector3.UP,side*0.108),foot)
					_strikes[leg] = _first_step - (0 if leg == _first_step%2 else 1)
			_remaining = delta.length() if section_view else position.distance_to(goal)
		elif moving and not walk:
			_phase += minf(travel, 1.0) * 1.3
		elif _gait > 0.0:
			_remaining = maxf(0.0, _remaining - travel)
	_last_pos = local_pos
	var planted := not buckled and task not in ["down", "kia"] and (walk or not moving)
	var active := walk and (travel > dt * 0.04 or absf(steering) > dt*0.1)
	# Finish the swing into the work stance. Keep the supporting
	# boot down until its partner has taken the load.
	if first or not planted:
		_right_first = false
		_support_side = 0.0
	elif not active and not _stopping:
		_right_first = _gait > 0.0 and fposmod(_phase, TAU) < PI
		_braking_side = _support_side
	_stopping = not active
	_stop_time = _stop_time + dt if _stopping else 0.0
	_gait = move_toward(_gait, 1.0 if active else 0.0, dt * (8.0 if active else 4.6)) if planted and not first else 0.0
	# The pack keeps moving after the sole lands. Use measured deck speed
	# so a shuffle into place doesn't carry the same weight as a stride.
	var pace := clampf(travel / maxf(dt, 0.001), 0.0, 1.4) if active else 0.0
	# The harness catches up a little later than the belt. On stopping,
	# let the shoulders keep going while the pelvis checks its travel.
	_surge = lerpf(_surge, pace - _momentum, 1.0-exp(-11.0*dt)) if planted and not first else 0.0
	# The knees arrest the belt first. The chest follows through
	# and takes longer to recover, even on a stop without a job.
	_catch = lerpf(_catch, maxf(0.0,-_surge), 1.0-exp(-5.8*dt)) if planted and not first else 0.0
	_momentum = lerpf(_momentum, pace, 1.0 - exp(-6.7 * dt)) if planted and not first else 0.0
	if first or not planted:
		_approach = 0.0
	elif walk:
		_approach = move_toward(_approach, 1.0 - smoothstep(0.1, 0.78, delta.length()), dt * 5.0)
	else:
		_approach *= exp(-dt * 7.2 * smoothstep(0.05,0.38,_stop_time))
	# Release the previous fitting before reaching for a different one.
	var job := task if task in ["repair", "seal", "brace_joint", "patch_suit", "triage"] else ""
	if job == "patch_suit" and assisting:
		job = "transfer"
	if _work <= 0.0 or first or not planted:
		_job = job
	var work := 1.0 if _job == job and job != "" else 0.0
	# A second patient on the opposite side can arrive before the kit
	# is stowed. Finish putting it away before changing the probe hand.
	if (_close and partner != null and partner.visible and partner._close
			and _testing_time > 0.0 and job in ["triage", "transfer"]):
		var across := basis.x.dot(partner.position - position)
		if absf(across) > 0.25 and (across < 0.0) != _opposite:
			work = 0.0
	# Keep the handedness of the last loaded grip through a short pause
	# or a change of partners. The station may disappear before the
	# operator has finished shifting back onto the other boot.
	if first or not planted:
		_release_age = INF
	elif work < _work and not _returning and _work > 0.68:
		_last_tool = _job
		_last_hand = -1.0 if _job in ["brace_joint","patch_suit"] else 1.0
		if _job in ["triage","transfer"]:
			_last_hand = -1.0 if _opposite else 1.0
		_release_age = 0.0
	_returning = work < _work
	_release_age += dt
	if first or not planted or not _close or not _returning:
		_leaving = INF
	elif walk and _work > 0.64 and _job in ["brace_joint","seal"] and is_inf(_leaving):
		_leaving = 0.0
	_leaving += dt
	var speed := 1.21 if _job == "repair" and work > 0.0 else 1.85
	if _job == "brace_joint":
		speed = 0.87 if work > 0.0 else 1.13
	elif _job == "seal":
		speed = 1.36
	elif _job == "triage" or _job == "transfer":
		speed = 1.11 if work > 0.0 else 1.06
	_work = move_toward(_work, work, dt * speed) if planted and not first else work
	# Keep the shoulders forward until the hips are over the support
	# foot. The back straightens after the kit comes off the knee.
	var lifting := _job in ["triage", "transfer"] and work < _work
	var follow_rate := 3.15 if lifting else 4.4
	_work_lag = lerpf(_work_lag, _work, 1.0 - exp(-follow_rate * dt)) if planted and not first else _work
	# Stay in a staggered stance while exchanging tools. Avoid taking
	# two closing steps only to plant the same feet again. Walking
	# clears the brace even if the hands are still putting a tool away.
	var waiting := _braced >= 0.96 and (_release_age < 1.32 or work > 0.0)
	_braced = move_toward(_braced, 1.0 if waiting else _work, dt * speed) if planted and not first else _work
	if active:
		_braced = 0.0
	var initial := smoothstep(0.0, 0.48, _braced)
	var second := smoothstep(0.48, 0.96, _braced)
	_plant = Vector2(second, initial) if _right_first else Vector2(initial, second)
	if _work == 0.0:
		_testing_time = 0.0
	elif _work >= 1.0 and g <= CrewMember.PIN_G:
		_testing_time += dt * (1.0 if _job == "repair" else 1.0 - 0.19 * _effort)
	var receiving := _breathing and not first and not moving and not buckled
	_load = lerpf(_load, _support, 1.0-exp(-15.0*dt)) if receiving else 0.0
	_lag = lerpf(_lag, _load, 1.0-exp(-6.1*dt)) if receiving else 0.0
	_settling = lerpf(_settling, _lag, 1.0-exp(-3.6*dt)) if receiving and task == "down" else 0.0
	if receiving and task == "down":
		# The unsupported arm carries on through a change of direction.
		# Exact damped spring response over dt, driven by glove pressure.
		const DRAG := 2.9
		const RATE := 5.5
		var decay := exp(-DRAG*dt)
		var c := decay*cos(RATE*dt)
		var s := decay*sin(RATE*dt)/RATE
		var error := _sway - _load
		_sway = _load + error*c + (_sway_speed + DRAG*error)*s
		_sway_speed = _sway_speed*c - (DRAG*_sway_speed + (RATE*RATE + DRAG*DRAG)*error)*s
	else:
		_sway = 0.0
		_sway_speed = 0.0
	_support = 0.0
	var side := _reach_partner(partner, first, dt)
	var strain := smoothstep(0.55, 3.0, g) if planted else 0.0
	_effort = lerpf(_effort, strain, 1.0 - exp(-7.0 * dt)) if planted and not first else strain
	# The pack follows the solved belt and feet, including short steps
	# and the last check before the operator plants at the station.
	if first or not planted:
		_pack = Vector3.ZERO
		_strap = 0.0
	else:
		# Settle the pack once on a long crossing, starting on the
		# forward swing of the preferred hand. Leave both arms free
		# to balance on corners and through the braking step.
		var steps := _phase/PI - _first_step
		if (_first_step%2 == 0) == (cos(_offset) > 0.0):
			steps -= 1.0
		var secure := active and _work == 0.0 and _remaining > 1.04 and absf(_steer) < 0.1
		var take_hold := secure and steps > 1.85 and steps < 3.51
		_strap = move_toward(_strap,1.0 if take_hold else 0.0,dt*(1.96 if take_hold else 2.18))
	pose(t, task, buckled, walk, Vector3.ZERO, true)
	_pack = _pack.lerp(_support_pose,1.0-exp(-dt*(10.0-2.3*_effort))) if planted else Vector3.ZERO
	# Follow the actual handle and palm instead of running a second
	# animation clock. The load decays through the release of each grip.
	var engaged := planted and _duty != null and _duty.visible
	var pressure := _duty.hip_turn.x if engaged and _job == "brace_joint" else 0.0
	var care := _duty.presenting * _duty.probe_side if engaged and _job == "triage" else 0.0
	_bar_load = lerpf(_bar_load, pressure, 1.0 - exp(-8.0 * dt)) if planted else 0.0
	_bar_lag = lerpf(_bar_lag, _bar_load, 1.0 - exp(-5.6 * dt)) if planted else 0.0
	_care_shift = lerpf(_care_shift, care, 1.0 - exp(-5.2 * dt)) if planted else 0.0
	if side != 0.0 and _duty != null and _duty.visible:
		partner._support = side * _duty.pressure_on_suit
		if _job == "transfer" and _duty.locked:
			partner._arm_patch = _duty.bond(partner._garment, partner._palette, side, partner._arm_patch)


## Keep the tester clipped to the belt until both hands have reached the
## grips. The moving jaw and its corresponding palm use the same stroke.
func _tool_pose(pull: float, seat: float, belt: Basis) -> Transform3D:
	if _tester == null:
		_tester = MeshInstance3D.new()
		_tester.mesh = Tester.new().housing()
		_tester.material_override = _controls.material_override
		add_child(_tester)
		_pump = MeshInstance3D.new()
		_pump.mesh = Tester.new().pump()
		_pump.material_override = _tester.material_override
		_tester.add_child(_pump)
	var frame := belt * Basis(Vector3.RIGHT,0.02)
	var center := belt * Vector3(0,0.019,0.222) + _shift
	if _job == "repair" and _work > 0.0:
		# Unclip, clear the chest and reach over the port before dropping
		# straight onto the gasket. Keep the ferrule concentric while the
		# operator twists against the spring and bears down on the return.
		var reach := smoothstep(0.37,0.82,_work)
		var rise := smoothstep(0.37,0.735,_work)
		var dock := smoothstep(0.82,0.94,_work)
		if _work >= 0.94 and _testing_time < 0.09:
			work_contact = "tester_seat"
		var twist := 0.12 * pull - 0.052 * seat
		var align := smoothstep(0.73,0.88,_work)
		frame = frame.slerp(Basis.IDENTITY.slerp(_duty.basis,align) * Basis(Vector3.UP,twist),reach)
		var at := Work.PORT.lerp(_duty.port,align) - frame*Tester.FERRULE
		center.x = lerpf(center.x,at.x,reach)
		center.z = lerpf(center.z,at.z,reach)
		center.y = lerpf(center.y,at.y,rise) + 0.064 * (rise-dock)
	_tester.transform = Transform3D(frame,center)
	_held_tool = _tester.transform.translated(-_shift)
	_tool_release = transform * _tester.transform
	_tester.show()
	_pump.position.x = Tester.STROKE * pull
	return _held_tool


# Both the resting glove and the leg need the same bent knee, in belt space.
static func _planted_knee(hip: Vector3, foot: Vector3, guide: Vector3) -> Vector3:
	var down := (foot - hip).normalized()
	var forward := guide.slide(down).normalized()
	var distance := hip.distance_to(foot)
	var link := distance * 0.5 + (0.41 * 0.41 - 0.401 * 0.401) / (2.0 * distance)
	return hip + down * link + forward * sqrt(maxf(0.0, 0.41 * 0.41 - link * link))


# The pad rests flat against the deck. Solve the belt height backwards
# from the rear thigh while the weight rolls toward the other knee.
static func _kneel_height(shift: Vector3, pelvis: Basis, rear: float) -> float:
	var hip := pelvis * Vector3(rear*0.102,-0.05,0.0)
	var above := shift + hip - KNEE_REST*Vector3(rear,1,1)
	return sqrt(maxf(0.0,0.41*0.41 - above.x*above.x - above.z*above.z)) - above.y


static func _kneeling_boot(side: float, front: bool) -> Transform3D:
	if front:
		return Transform3D(Basis(Vector3.UP,side*0.153),Vector3(side*0.176,-0.817,0.346))
	return Transform3D(Basis(Vector3.RIGHT,FOLDED_BOOT),REAR_ANKLE*Vector3(side,1,1))


# The supporting arm occasionally gives a little under the pack.
# A quicker dip and a longer slump each end in a slow recovery.
static func _sag_cycle(t: float) -> float:
	var phase := fposmod(t, 16.7)
	return Work.stroke(phase, 1.65, 2.33, 3.15, 5.73) + 0.84 * Work.stroke(phase, 9.34, 10.69, 12.86, 15.72)


## Share the pace of the tuck and extension with the spinning rig.
func drift_clock(age: float) -> float:
	return age * (0.96 + 0.06*sin(_offset))


## During free flight t is age since ejection, spin is angular velocity in
## the suit frame. Sample directly so seeking or swapping rigs preserves pose.
func pose(t: float, task: String, buckled: bool, walking := false, spin := Vector3.ZERO, on_deck := false) -> void:
	_count = 0
	if not on_deck:
		_support = 0.0
		_load = 0.0
		_lag = 0.0
		_settling = 0.0
		_sway = 0.0
		_sway_speed = 0.0
	var limp := task in ["down", "kia"]
	var loose := task == "adrift"
	var moving := task in ["transit", "brace"] and not buckled
	var time := t + _offset
	var breath := 0.0 if limp else chest_lift
	# A living casualty settles into the suit on the exhale. Keep the
	# same forward foot even if a different helper comes alongside.
	var slumped := task == "down" and on_deck and _breathing and not buckled
	var forward_foot := 0.0
	var heave := 0.0
	var sag := 0.0
	var slip := 0.0
	var loll := 0.0
	var slouch := 0.0
	if slumped:
		forward_foot = 1.0 if sin(_offset) >= 0.0 else -1.0
		var cycle := time*1.87 + 0.35*sin(time*0.91)
		heave = sin(cycle + 0.29*sin(cycle)) * (0.82 + 0.18*sin(time*0.68))
		breath = heave * 0.007
		# A longer, uneven settling motion as the weight rolls between
		# the supported wrist and the rear thigh over several breaths.
		sag = 0.68 * sin(0.87*time + 0.68*sin(0.48*time)) + 0.32 * cos(1.59*time)
		var rest := time + 0.42*sin(0.53*time)
		slip = _sag_cycle(rest)
		loll = _sag_cycle(rest-0.39)
		# Shift over the knee first, then let the upper back give.
		# Successive dips vary in depth even at a similar breathing rate.
		slouch = _sag_cycle(rest-0.21)*(0.79 + 0.21*sin(0.51*time))
	if is_nan(breath):
		breath = sin(time * 2.3 + 0.16 * sin(time * 0.75)) * 0.006
	var grounded := walking or (not moving and not buckled and not loose and not limp)
	# For a departing suit t is its flight age. Preserve the last loaded
	# stance briefly while the torso unloads and the arms fly out.
	var release := smoothstep(0.0, 0.24, t) if loose else 0.0
	var load_factor := 1.0 - release if grounded or loose else 0.0
	var gait := smoothstep(0.0,1.0,_gait) * load_factor
	var momentum := _momentum * load_factor
	var brake := momentum * (1.0 - gait) if _stopping else 0.0
	# Carry the reaching arm and sightline through the final footfall.
	# The hands are already coming up as the job takes over.
	var arriving := _approach * smoothstep(0.0,0.26,_stop_time) if grounded and _stopping and _job in ["brace_joint", "seal"] else 0.0
	var strain := _effort * load_factor
	var work := smoothstep(0.0, 1.0, _work) * load_factor
	# When letting go, the far elbow comes off the fitting first. The
	# shoulders and gaze follow the returning hands past the belt.
	var unwind := maxf(0.0, _work_lag - _work) * (1.0 - gait) if grounded else 0.0
	# A raised glove is still under the operator's gaze while the
	# other hand seeks its next purchase. The head moves on first.
	var from_knee := _last_tool in ["triage","transfer"]
	var inspecting := _last_tool == "patch_suit"
	var roller := _last_tool == "seal"
	var lever := _last_tool == "brace_joint"
	var exchange := 0.0
	var linger := 0.0
	if grounded and _release_age < 1.6:
		var free := (1.0-gait) * (1.0-smoothstep(0.04,0.54,_work))
		exchange = free * Work.stroke(_release_age,0.0,0.42,0.93,1.55)
		linger = free * Work.stroke(_release_age,0.0,0.36,0.81,1.25)
	var loaded_side := exchange * _last_hand
	var handling := _close and grounded and _job in ["", "repair"]
	var working := _close and grounded and _job != "" and _job != "repair" and _work > 0.0
	var fixture_side := 1.0 if _job == "brace_joint" else -1.0
	var ready_hand := 0.0
	if working and _job in ["brace_joint","seal"] and is_inf(_leaving):
		# Spot the rising fitting and get the steadying arm in front
		# of the body before taking hold of it.
		ready_hand = Work.stroke(_work,0.0,0.26,0.37,0.76) * (1.0-exchange)
	var engagement := smoothstep(0.04,0.94,_work) if working else 0.0
	var carried := loose and _tester != null and _tester.visible
	var dropping := carried and _job == "repair" and _work > 0.37
	var hold := smoothstep(0.0, 0.37, _work) * load_factor if handling or dropping else 0.0
	var lift_tool := smoothstep(0.37, 1.0, _work) * load_factor if handling or dropping else 0.0
	# Draw slowly against resistance, compress, then pause to check the gauge.
	var pull := 0.0
	var brace := 0.0
	var seat := 0.0
	var pressure := 0.0
	var inspect := 0.0
	tester_rate = 1.0
	if lift_tool > 0.0:
		tester_rate = 0.95 + 0.06 * sin(_offset)
		var beat := fposmod(_testing_time * tester_rate, 2.56)
		if beat >= 1.34:
			tester_rate *= 1.55
		pull = lift_tool * (Work.stroke(beat,0.09,0.7,0.79,1.15) + 0.73 * Work.stroke(beat,1.34,1.73,1.81,2.15))
		# Take the load before each draw, then follow the piston into
		# its seat. Let the case settle while reading the instrument.
		brace = lift_tool * (Work.stroke(beat,0.0,0.52,0.76,1.09) + 0.74 * Work.stroke(beat,1.23,1.62,1.78,2.08))
		seat = lift_tool * (Work.stroke(beat,0.91,1.14,1.16,1.36) + 0.71 * Work.stroke(beat,1.93,2.15,2.17,2.46))
		# Each return adds pressure. Read the gauge as the line bleeds off.
		pressure = 0.18 + 0.36 * Work.stroke(beat,0.82,1.17,1.31,2.56) + 0.54 * Work.stroke(beat,1.84,2.19,2.28,2.56)
		inspect = Work.stroke(beat,1.98,2.27,2.39,2.56)
	tester_stroke = pull if handling and _work >= 0.37 else -1.0
	var swing := sin(_phase if moving and not walking else time * 1.35)
	var lean := 0.42 if limp else (-0.12 if buckled else 0.25 * work + 0.105 * gait + 0.081 * strain)
	lean += 0.105 * (hold - lift_tool) - 0.085 * brace + 0.082 * seat
	lean -= 0.044*absf(_lag)
	# The pelvis drops during double support and shifts over the stance
	# foot. The opposite arm leads at heel strike, half a step before the
	# maximum lateral shift. Lower the centre of mass during a hard burn.
	var variation := sin(_phase * 0.37 + _offset)
	var drive_step := 0.64*sin(_phase*1.94/PI + _offset) + 0.36*sin(_phase*0.83/PI)
	# Load the planted leg early. Spend most of single support above
	# that ankle rather than drifting uniformly between the boots.
	var transfer := _phase - 0.18 + 0.086*drive_step - 0.034*strain
	# The feet shuffle around a loaded pivot faster than the pack
	# can follow. Keep the elbows in and ride low until facing out.
	var pivoting := maxf(absf(_corner),_pivot) if grounded else 0.0
	var stride := gait * (1.0-0.71*pivoting)
	var shift := (sin(transfer) + 0.079*sin(3.0*transfer)) * stride
	# Sink into the new support, then vault over a lengthening leg.
	# Under load keep some knee flexion even at the top of the step.
	var compression := (0.5 + 0.5 * cos(2.0*transfer - 0.89) - 0.11*cos(4.0*transfer + 0.41)) * gait
	var follow := sin(transfer - 0.51) * stride
	var impact := cos(2.0 * _phase - 1.42) * stride
	# Load the pack harder on longer steps, then stay low for the
	# short recovery. Follow the same variation through the shoulders.
	var push := maxf(0.0,_surge) * gait if grounded else 0.0
	var check := maxf(0.0,-_surge) * (1.0-work) if grounded else 0.0
	var overstep := _catch * (1.0-work) if grounded else 0.0
	var brace_side := _braking_side * overstep * smoothstep(0.0,0.13,_stop_time)
	var corner := _corner * gait if grounded else 0.0
	var look_ahead := _steer * gait if grounded else 0.0
	# Absorb the load on one hip. As the trailing boot comes down,
	# transfer to the opposite side before the back straightens.
	var catch_weight := brace_side * (1.0 - 2.0*smoothstep(0.08,0.32,_stop_time))
	lean += (0.05 + 0.019 * drive_step) * impact + (0.023 + 0.052 * _approach - 0.042 * variation + 0.019 * strain) * gait
	lean += 0.29*push + 0.16*check
	lean += (0.09 + 0.49*smoothstep(0.11,0.29,_stop_time))*overstep
	lean += 0.078 * momentum + 0.091 * brake
	lean += 0.127 * arriving
	lean += 0.27 * unwind
	lean += (0.17 if from_knee or roller else 0.102) * exchange + 0.09*ready_hand
	# The belt leads the stepping leg. The pack and shoulders counterturn.
	var hip_roll := -0.068*shift - 0.032*follow + 0.15*catch_weight
	var belt_twist := (0.188 + 0.032*drive_step - 0.048*strain) * cos(_phase + 0.19) * stride
	belt_twist += 0.18*brace_side - 0.13*corner
	var pelvis := Basis(Vector3.BACK, hip_roll) * Basis(Vector3.UP, belt_twist)
	_shift = Vector3(-(0.084 + 0.005 * variation + 0.003 * strain) * shift, -0.042 * strain - 0.028 * work, 0.0)
	_shift.y += (0.010 + 0.031 * strain) * gait - (0.039 + 0.013 * drive_step) * compression - 0.047 * brake
	_shift.z += (0.019 * sin(2.0*transfer) - 0.024 * _approach) * gait + 0.024 * brake
	_shift.x += 0.106*catch_weight + 0.028*corner
	_shift.y -= 0.055*push + 0.083*check + 0.084*overstep + 0.060*absf(corner)
	_shift.z += 0.041*push - 0.071*check - 0.039*overstep
	_shift += Vector3(0.027 * brace - 0.017 * seat,-0.02 * brace - 0.029 * seat,0.021 * seat - 0.022 * brace)
	if slumped:
		# Sink back towards the folded boot under pressure. The rear
		# knee stays on deck while the pelvis travels in an arc above it.
		_shift = Vector3(-forward_foot*(0.037-0.009*heave), 0.0, -0.051+0.009*heave)
		_shift += Vector3(-0.035*_lag, 0.0, -0.074*absf(_lag)-0.028*absf(_settling))
		_shift += Vector3(0.016*forward_foot, 0.0, -0.006) * sag
		pelvis = Basis(Vector3.BACK,0.096*forward_foot-0.073*_lag) * Basis(Vector3.UP,-0.127*forward_foot-0.106*_lag)
		lean = 0.260 + 0.081*sag - 0.053*heave + 0.255*absf(_lag) - 0.174*absf(_settling)
		_shift += Vector3(0.026*forward_foot,0.0,-0.042)*slip
		_shift.y += _kneel_height(_shift,pelvis,-forward_foot)
		lean += 0.086*slip
	else:
		_shift += Vector3(-0.018*_lag,-0.019*absf(_load),-0.014*absf(_lag))
	# Brace with one boot at a time, shifting onto the planted side.
	if grounded:
		_shift.x += 0.019 * (sin(PI * _plant.x) - sin(PI * _plant.y))
		_shift += Vector3(0.055*loaded_side,-0.034*exchange,-0.018*exchange)
		_shift += Vector3(0.046 * _care_shift, -0.063 * absf(_care_shift), 0.029 * absf(_care_shift))
		_shift += Vector3(-0.051, -0.058, -0.026) * unwind
	# A wide pivot can leave the trailing toe far behind the hip.
	# Lower the pelvis as needed while the leg extends, before
	# positioning the spine and the kit relative to the belt.
	var boots: Array[Transform3D] = []
	_support_pose = Vector3.ZERO
	if grounded:
		for leg in 2:
			var side := 2.0*leg - 1.0
			boots.append(_footprint(side,gait,strain,variation,_plant[leg]))
		if gait > 0.0:
			# Keep the belt above the supporting feet when a reversal
			# brings both treads to one side of the moving route.
			var middle := (boots[0].origin + boots[1].origin)*0.5
			_shift.x += clampf(0.52*middle.x,-0.127,0.127)*pivoting*gait
			_shift.z += 0.24*middle.z*pivoting*gait
			for leg in 2:
				var side := 2.0*leg - 1.0
				var above := _shift + pelvis * Vector3(side*0.102,-0.050,0) - boots[leg].origin
				var rise := sqrt(maxf(0.0,0.808*0.808 - above.x*above.x - above.z*above.z))
				_shift.y -= clampf(above.y-rise,0.0,0.122)
			# Local belt displacement in metres and the signed distance
			# between the ankles along the direction of travel.
			_support_pose = Vector3(_shift.x, _shift.y + 0.012*strain, boots[1].origin.z - boots[0].origin.z)
	var working_turn := Vector2.ZERO
	var kneeling := 0.0
	var nod := 0.0
	var cant := 0.0
	work_contact = ""
	var testing := handling and _work > 0.0
	if (working or testing) and _duty == null:
		_duty = Work.new(_controls.material_override)
		_duty.hide()
		add_child(_duty)
	if working:
		var drawing := _job == "triage" or _job == "transfer"
		var fixture := _job == "brace_joint" or _job == "seal"
		if fixture and (task == _job or not _duty.visible):
			_station = transform
		# Lower the helper and carried kit together for a kneeling
		# patient. Measure the sleeve in this lowered working frame.
		var crouch := Vector3.ZERO
		if drawing:
			kneeling = smoothstep(0.04, 0.97, minf(_work, _knee_load))
			crouch.y = -0.31 * kneeling
		_shift = _duty.present(_job,_testing_time,smoothstep(0.32,1.0,_work),_offset,_shift,linked_oxygen,
			basis.inverse() * partner_offset, _sleeve.translated(-crouch), _sleeve_weight, _opposite)
		if kneeling > 0.0:
			_shift += crouch
			_duty.position += crouch
			# Maintain the hand and reader targets as the loaded knee
			# comes to rest or the torso shifts across to the patient.
			var settle := _kneel_height(_shift,pelvis,-_duty.probe_side) * smoothstep(0.76,1.0,kneeling)
			_shift.y += settle
			_duty.left.origin.y -= settle
			_duty.right.origin.y -= settle
		if fixture:
			# Reach for the grips while the mast comes up.
			# Keep the base planted when the operator starts to walk away.
			_duty.deploy(transform.affine_inverse() * _station, minf(1.0,_work/0.89))
			engagement = smoothstep(0.36,0.98,_work)
			if _job == "brace_joint":
				var hip_turn := _duty.hip_turn * engagement
				# As the handle bottoms, the knees carry the pack through
				# the stop. Keep both hands fixed in the jack's frame.
				# Under high acceleration the operator is already crouching.
				# Shorten the extra travel to keep the wrists in line.
				var leverage := 1.0 - 0.76*strain
				var trailing := _bar_load * engagement * leverage
				var drive := hip_turn.x * leverage
				var recoil := trailing - drive
				# Push off the right boot first. The pack is still travelling
				# down and left when the bar starts coming back up.
				var overrun := (_bar_lag - _bar_load) * engagement
				var displace := Vector3(-0.57*drive + 0.42*recoil, -0.32*trailing, -0.18*trailing)
				_shift += displace
				_duty.left.origin -= displace
				_duty.right.origin -= displace
				pelvis *= Basis(Vector3.BACK,1.62*hip_turn.x) * Basis(Vector3.UP,hip_turn.y + 1.08*recoil)
				lean += 0.93*trailing + 0.66*recoil
				working_turn = Vector2(-1.16*drive+0.84*recoil,0.95*trailing+1.66*overrun*leverage)
				cant = 0.83*hip_turn.x + 5.1*overrun
				nod = -0.68*trailing + 0.94*recoil + 2.8*overrun
		elif drawing:
			# Bend toward the carrier before lifting. Unwind under the weight.
			var reach := Work.stroke(_work,0.0,0.31,0.37,0.85)
			lean -= 0.102 * reach
			if _job == "triage":
				# Put the weight on the patient's side as the palm lands.
				# Unwind toward the reader after easing off the shell.
				var palm := _duty.probe_side * _duty.presenting
				working_turn = Vector2(0.147 * palm + 0.062 * _care_shift, -0.122 * palm + 0.048 * _care_shift)
				lean += 0.105 * absf(_care_shift) + 0.086 * _duty.pressure_on_suit
				nod = 0.086 * absf(palm) - 0.132 * absf(_care_shift)
		lean += engagement * _duty.attitude.x
		if _work >= 1.0:
			work_contact = _duty.contact
	elif testing or dropping:
		# Only the ram moves under load. Leave the fitting on its deck
		# when the operator steps away or gets pulled through the breach.
		if testing and (task == "repair" or not _duty.visible):
			_station = transform
		var seating := smoothstep(0.94,1.0,_work) * (1.0-smoothstep(0.0,0.08,t) if dropping else 1.0)
		var sink := seating * (0.012 - 0.009*brace + 0.016*seat)
		_duty.test_station(transform.affine_inverse()*_station,smoothstep(0.0,0.79,_work),sink,seating*pressure)
	elif _duty != null:
		_duty.hide()
	var tool := Transform3D.IDENTITY
	var follow_handle := 0.0
	# Keep the tester clipped during unrelated work. Only a tester in
	# the hands at the breach may tumble away from its owner.
	if _close and (grounded or (carried and not dropping)):
		tool = _tool_pose(pull, seat, pelvis)
	elif dropping:
		# In the cabin crossing, let the released case tumble independently
		# in the launch frame. The exterior suit has no tool attached.
		var dropped := _tool_release
		dropped.origin += dropped.basis * Vector3(-1.6 * t,0.78 * t - 3.1 * t * t,1.1 * t)
		dropped.basis *= Basis(Vector3.RIGHT, t * 3.1) * Basis(Vector3.UP, t * 2.6)
		_tester.transform = transform.affine_inverse() * dropped
		# Follow the actual bars as the fingers peel off. Let the arms
		# carry on from the launch pose once the case spins clear.
		follow_handle = 1.0 - smoothstep(0.025,0.115,t)
		tool = _held_tool.interpolate_with(_tester.transform.translated(-_shift),follow_handle)
	elif _tester != null:
		_tester.hide()
	# Move the belt over the loaded boot but bend back at the waist.
	# The pack trails the pelvis through each change of support.
	var crossing := gait * (1.0-pivoting) * (1.0-_approach) if grounded else 0.0
	# Tuck one arm up alongside the pack for a couple of steps.
	# The rib cage rolls toward that side, then follows the belt
	# through the next change of support as the arm opens again.
	var carry := crossing * smoothstep(-0.22,0.86,sin(0.47*_phase+_offset))
	var tucked_side := cos(_offset)
	# A short stride produces less counterturn. After each landing
	# the belt starts to climb while the pack is still sinking.
	var pack_lag := clampf(-_pack.x / 0.064,-1.0,1.0) * crossing
	var counterturn := clampf(_pack.z / 0.46,-1.0,1.0) * (1.0-pivoting)
	var rebound := clampf((_support_pose.y-_pack.y) / 0.024,-1.0,1.0) * crossing
	lean += (0.034*crossing + 0.071*carry + 0.047*rebound) * (1.0-0.78*strain)
	var roll := 0.016 * follow - 0.094 * shift + (0.015 * work * swing) + 0.085 * brace - 0.058 * seat
	roll += (0.014*pack_lag - 0.034*carry*tucked_side) * (1.0-0.55*strain)
	roll += 0.103 * _load + 0.11 * unwind
	roll -= 0.149*corner + 0.23*brace_side
	roll += (0.069 if lever else -0.078)*loaded_side
	if slumped:
		# Yield into the near socket before rolling away from the glove.
		roll += (-0.065+0.024*heave+0.051*sag+0.119*slip)*forward_foot
		roll += -0.077*_load + 0.125*_lag - 0.109*_settling
	var stride_swing := -0.43*cos(_phase - 0.19 - 0.105*drive_step - 0.16*strain) * (1.0-0.75*pivoting)
	stride_swing += 0.57*counterturn
	var yaw := lerpf(swing * (0.12 if moving and not walking else 0.035), (0.164 + 0.031 * variation) * stride_swing, gait)
	yaw += 0.165 * pull - 0.058 * seat
	yaw += 0.108 * _load - 0.27 * unwind
	yaw += 0.31*look_ahead + 0.13*corner - 0.31*brace_side
	yaw += (-0.18 if inspecting else 0.21)*loaded_side
	if slumped:
		yaw += 0.087*forward_foot - 0.22*_settling
	var recover := smoothstep(0.41,1.23,t) if loose else 0.0
	var turn := Vector3.ZERO
	var sight := Vector3.ZERO
	var sweep := Vector2.ZERO
	var guard := 0.0
	var balance := 0.0
	var trail := 0.0
	var steady := 0.0
	var radio := 0.0
	var radio_side := 1.0
	var draw_in := 0.0
	if recover > 0.0:
		# Track a fixed direction in the launch frame as the suit rolls
		# past it. The extremities follow the shoulders and hips late.
		turn = spin.limit_length(2.4) * 0.5
		var rate := spin.length()
		if rate > 0.001:
			sight = Basis(spin/rate, -t*rate) * Vector3.FORWARD * smoothstep(0.0,1.0,rate)
		var effort := drift_clock(t)
		var slow := effort*0.83 + _offset
		balance = 0.52*sin(slow) + 0.31*sin(1.84*slow) + 0.34*sight.x
		trail = 0.52*sin(slow-0.28) + 0.31*sin(1.84*slow-0.49) + 0.34*(sight.x+0.48*turn.cross(sight).x)
		# One missed handhold. Once the ship is out of reach, cover
		# the face and bring the free glove to the helmet receiver.
		radio_side = -1.0 if cos(_offset) < 0.0 else 1.0
		var grab := Work.stroke(effort,0.41,1.02,1.19,2.04)
		sweep = Vector2(grab,0.0) if radio_side > 0.0 else Vector2(0.0,grab)
		radio = Work.stroke(effort,1.89,3.06,4.26,5.34)
		guard = Work.stroke(effort,1.15,1.89,2.13,3.04)
		guard += 0.77*Work.stroke(effort,3.54,4.79,5.18,6.51)
		# Lengthen the body after the tuck. The hand at the receiver
		# trails the other one. Later the wrists drift back in at
		# different rates rather than reaching on every revolution.
		steady = smoothstep(3.25,6.23,effort) * (0.81 + 0.14*turn.length())
		draw_in = Work.stroke(effort,6.68,8.44,8.95,10.69)
		var twist := sweep.x - sweep.y + radio_side*(0.57*radio-0.51*draw_in)
		lean += recover * (0.09 + 0.34*guard - 0.18*steady + 0.24*draw_in - 0.09*sight.y - 0.074*turn.x)
		roll += recover * (0.238*twist - 0.089*turn.z + 0.14*balance)
		yaw += recover * (0.425*twist - 0.16*turn.y + 0.18*balance)
		pelvis = Basis(Vector3.BACK,-0.67*roll) * Basis(Vector3.UP,-0.58*yaw)
	if working:
		roll += engagement * _duty.attitude.z + working_turn.y
		yaw += engagement * _duty.attitude.y + working_turn.x
	var waist := Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, lean) * Basis(Vector3.UP, yaw)
	var torso := waist
	var chest := torso * Vector3(0, 0.36 + breath, 0)
	# Articulate above the lumbar seal. The load over one boot bends
	# the rib cage before the opposite arm finishes coming through.
	if slumped:
		lean += 0.157*slouch - 0.037*heave + 0.132*absf(_settling)
		roll += 0.113*forward_foot*slouch - 0.084*_settling
		yaw -= 0.179*forward_foot*slouch + 0.093*_settling
	elif gait > 0.0:
		# The belt receives the load. Keep the shoulders closer to level
		# as the free leg comes through under the pack.
		roll += (0.016*shift - 0.027*pack_lag - 0.011*variation*gait) * (1.0-0.31*strain)
		lean += 0.022*gait + 0.034*sin(2.0*_phase - 1.1)*stride
		yaw += (0.074*stride_swing + 0.072*sin(0.63*_phase+_offset) - 0.066*_approach)*gait
		yaw += 0.022*pack_lag + 0.084*carry*tucked_side
	if slumped or gait > 0.0:
		torso = Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, lean) * Basis(Vector3.UP, yaw)
		chest = waist.y*0.205 + torso.y*(0.155 + breath)
	_part(Vector3.ZERO, Vector3(0.177, 0.147, 0.124), _cloth, pelvis)
	_part(pelvis * Vector3(0, 0.108, 0), Vector3(0.188, 0.037, 0.142), SEAL, pelvis)
	_part(pelvis * Vector3(0, 0.108, 0.147), Vector3(0.052, 0.034, 0.013), METAL, pelvis, 0.29)
	_part(waist * Vector3(0, 0.205, 0), Vector3(0.166, 0.15, 0.134), _cloth, waist)
	_part(chest, Vector3(0.209, 0.21, 0.139), _cloth, torso)
	_part(chest + torso.z * 0.098, Vector3(0.181, 0.143, 0.061), _plate, torso, 0.4)
	_part(chest - torso.z * 0.173, Vector3(0.173, 0.236, 0.078), _plate, torso, 0.37)
	for i in 3:
		_part(chest + torso * Vector3(0.0, -0.183 - i * 0.013, -0.239 + 0.004 * i),
			Vector3(0.093 - 0.023 * i, 0.004, 0.005), _trim, torso, 0.39)
	_part(chest - torso.z * 0.24, Vector3(0.138, 0.175, 0.04), _plate, torso, 0.4)
	if _close:
		_controls.transform = Transform3D(torso, chest + _shift)
	else:
		_part(chest + torso.z * 0.176, Vector3(0.087, 0.064, 0.021), SEAL, torso, 0.32)
		for i in 3:
			_part(chest + torso * Vector3(-0.016, (i - 1) * 0.023, 0.199), Vector3(0.044, 0.004, 0.004),
				LAMP if i != 2 else _stripe, torso, 0.32, 0.4, 0.0, 1.6)
	# Battery latches, heat exchanger and a recessed pressure indicator.
	for i in 5:
		_part(chest + torso * Vector3(0.0, -0.098 + i * 0.024, -0.28),
			Vector3(0.093, 0.007, 0.006), SEAL, torso, 0.29)
	_part(chest + torso * Vector3(0, 0.091, -0.279), Vector3(0.11, 0.038, 0.006), SEAL, torso, 0.32)
	_part(chest + torso * Vector3(0, 0.091, -0.286), Vector3(0.098, 0.029, 0.004), WEAVE,
		torso * Basis(Vector3.UP, PI), 0.22, 0.74, 0.0, 0.0, true)
	if not _close:
		_part(chest + torso * Vector3(0.052, 0.0, 0.199), Vector3(0.01, 0.03, 0.004), _stripe, torso, 0.4)
	_part(chest + torso * Vector3(0.0, 0.101, 0.155), Vector3(0.079, 0.024, 0.007),
		WEAVE, torso, 0.24, 0.72, 0.0, 0.0, true)
	# Segmented abdominal bellows follow the bending torso under the breastplate.
	for rib in 3:
		_part(waist * Vector3(0, 0.157 + rib * 0.029, 0.106), Vector3(0.128, 0.012, 0.033), SEAL, waist, 0.46)
	var neck := chest + torso.y * 0.208
	_part(neck, Vector3(0.152, 0.053, 0.144), SEAL, torso)
	_part(neck + torso.y * 0.024, Vector3(0.159, 0.014, 0.152), METAL, torso, 0.65, 0.28, 0.68)
	_part(neck - torso.y * 0.008, Vector3(0.158, 0.008, 0.151), _trim, torso, 0.7)
	var gaze := sin(time * 1.3) * 0.28
	gaze = lerpf(gaze, swing * 0.13 + 0.11 * sin(time * 3.1 - 0.4), work)
	var pitch := 0.49 if limp else lerpf(-0.11, 0.09 + 0.064 * sin(time * 1.9), 1.0 if buckled else work)
	pitch -= 0.067*momentum + 0.136*brake
	# Keep the sightline in the aisle while the collar twists underneath.
	# Settle on one side for a few steps, then look down to place the
	# last boot. The head still yields a little when the pack lands.
	var aisle_glance := 0.0
	if gait > 0.0:
		aisle_glance = smoothstep(0.12,0.79,sin(_phase*0.28 + _offset)) * (1.0-_approach)*(1.0-pivoting)
		var ahead := 0.085*sin(time*1.42) + 0.39*aisle_glance - 0.19*_approach
		var down := 0.114 + 0.068*strain + 0.11*aisle_glance + 0.22*_approach
		down += 0.100*carry + 0.036*rebound
		# Check the harness as the hand comes up. Find the aisle
		# again while the glove is still resting on the strap.
		var glance := smoothstep(0.08,0.9,_strap)*(1.0-smoothstep(0.0,0.4,aisle_glance))
		ahead += 0.19*tucked_side*glance
		down += 0.117*glance
		gaze = lerpf(gaze, ahead - 0.80*yaw, gait)
		gaze += 0.74*look_ahead + 0.17*corner
		pitch = lerpf(pitch, down - lean + 0.023*cos(2.0*_phase - 2.04), gait)
	pitch += 0.092 * arriving
	pitch -= 0.21*overstep
	pitch += 0.54 * unwind
	gaze = lerpf(gaze, _last_hand*(0.48 if from_knee else 0.21) - 0.61*yaw, linger)
	pitch += (0.36 if inspecting or roller else 0.20)*linger
	gaze = lerpf(gaze, 0.19*fixture_side - 0.68*yaw,ready_hand)
	pitch = lerpf(pitch,0.49 - 0.78*lean,ready_hand)
	gaze = lerpf(gaze, -yaw - 0.072 + 0.19 * pull - 0.31 * inspect, hold)
	pitch = lerpf(pitch, 0.29 - 0.085 * lift_tool + 0.038 * pull + 0.16 * inspect, hold)
	if recover > 0.0:
		gaze = lerpf(gaze,0.42*sight.x + 0.18*(sweep.y-sweep.x) - 0.24*turn.y,recover)
		pitch = lerpf(pitch,0.035 + 0.21*guard - 0.23*sight.y - 0.094*turn.x,recover)
		gaze = lerpf(gaze,0.19*radio_side + 0.059*sight.x,radio)
		pitch = lerpf(pitch,0.094 + 0.048*sight.y,radio)
	if working:
		gaze = lerpf(gaze, _duty.look.x - yaw * 0.63, engagement)
		pitch = lerpf(pitch, _duty.look.y + nod, engagement)
		if _job == "triage" or _job == "transfer":
			var glance := Work.stroke(_work,0.0,0.28,0.34,0.83)
			gaze = lerpf(gaze, -0.61 * _duty.probe_side, glance)
			pitch = lerpf(pitch, 0.44, glance)
	var tilt := -roll * 0.81 + cant
	if gait > 0.0:
		# Looking sideways out of a tilted collar would bank the horizon.
		tilt -= gait * sin(yaw + gaze) * sin(lean)
	if limp:
		gaze = 0.0
	if slumped:
		# The helmet hangs back on impact. Its weight follows the
		# shoulder through the collar, then keeps going on release.
		tilt = (-0.118+0.105*sag+0.334*loll)*forward_foot + 0.042*sin(1.64*time-0.68)
		tilt += 0.41*_settling - 0.17*(_load-_lag) + 0.14*_sway
		gaze = (0.14+0.15*sag-0.43*loll)*forward_foot + 0.046*sin(1.31*time-0.51) + 0.62*_settling
		pitch += -0.075 + 0.096*sag + 0.054*sin(time*1.87-0.65) + 0.113*loll
		pitch += 0.103*absf(_settling) - 0.148*(absf(_load)-absf(_lag))
	var head := Basis(Vector3.BACK, tilt) * torso * Basis(Vector3.UP, gaze) * Basis(Vector3.RIGHT, pitch)
	var helmet := neck + head.y * 0.174
	if _close:
		_helmet.transform = Transform3D(head, helmet + _shift)
		var lens := _helmet.material_override as ShaderMaterial
		# Eyes lead the helmet during a scan. Use the same simulation clock
		# as the skeleton so pausing a replay also holds a blink in place.
		lens.set_shader_parameter(&"eyes", Garment.gaze(time, _offset, gaze, pitch, maxf(hold, engagement), limp, strain))
		var reading := _tester != null and _tester.visible
		lens.set_shader_parameter(&"reading", reading)
		if reading:
			lens.set_shader_parameter(&"helmet_to_tester", _tester.transform.affine_inverse() * _helmet.transform)
	else:
		_part(helmet, Vector3(0.15, 0.175, 0.16), _plate, head, 0.82)
		_part(helmet + head.z * 0.076, Vector3(0.157, 0.12, 0.114), SEAL, head, 0.68)
		_part(helmet + head.z * 0.089, Vector3(0.151, 0.098, 0.13), Color(0.056, 0.107, 0.138), head, 0.84, 0.086, 0.57)
		_part(helmet + head * Vector3(0, -0.116, 0.128), Vector3(0.096, 0.031, 0.058), METAL, head, 0.44)
		for i in 5:
			_part(helmet + head * Vector3((i - 2) * 0.023, -0.117, 0.186), Vector3(0.006, 0.017, 0.005), SEAL, head, 0.38)
		_part(helmet + head.y * 0.159, Vector3(0.018, 0.019, 0.10), _trim, head)
		_part(helmet + head * Vector3(0, 0.112, 0.091), Vector3(0.114, 0.018, 0.058), _plate, head, 0.6)
	for side: float in [-1.0, 1.0]:
		var cycle := swing * side
		# Reinforced jaw rails, pack frame and waist service fittings.
		if not _close:
			_link(helmet + head * Vector3(side * 0.133, -0.036, 0.06),
				helmet + head * Vector3(side * 0.077, -0.115, 0.144), 0.022, _plate)
		_part(chest + torso * Vector3(side * 0.15, 0.0, -0.243), Vector3(0.015, 0.19, 0.022), SEAL, torso)
		_part(chest + torso * Vector3(side * 0.146, 0.122, -0.246), Vector3(0.021, 0.027, 0.025), _trim, torso, 0.4)
		_part(pelvis * Vector3(side * 0.115, 0.067, 0.132), Vector3(0.045, 0.054, 0.028), WEAVE, pelvis, 0.36)
		_part(pelvis * Vector3(side * 0.115, 0.09, 0.158), Vector3(0.047, 0.016, 0.006), SEAL, pelvis, 0.36)
		if not _close:
			_part(helmet + head.x * side * 0.149, Vector3(0.024, 0.078, 0.069), METAL, head)
			var lamp := helmet + head * Vector3(side * 0.148, 0.039, 0.067)
			_part(lamp, Vector3(0.024, 0.022, 0.036), SEAL, head, 0.44)
			_part(lamp + head.z * 0.034, Vector3(0.014, 0.009, 0.005), LAMP, head, 0.39, 0.3, 0.0, 3.6)
			# Paired clamps lock the visor hinge to the chin frame.
			var jaw := helmet + head * Vector3(0.119 * side, -0.071, 0.112)
			_part(jaw, Vector3(0.026, 0.034, 0.028), _plate, head, 0.42)
			_part(jaw + head.z * 0.025, Vector3(0.013, 0.017, 0.008), SEAL, head, 0.36)
			_part(jaw + head.z * 0.032, Vector3(0.008, 0.006, 0.003), _trim, head, 0.42)
			var pivot := helmet + head * Vector3(side * 0.169, -0.007, -0.009)
			_part(pivot, Vector3(0.012, 0.044, 0.044), SEAL, head)
			_part(pivot + head.x * side * 0.01, Vector3(0.006, 0.031, 0.031), METAL, head, 0.9, 0.33, 0.74)
			_part(pivot + head.x * side * 0.015, Vector3(0.003, 0.016, 0.016), _trim, head)
		var buckle := chest + torso * Vector3(side * 0.126, -0.058, 0.173)
		_link(buckle, torso * Vector3(side * 0.09, 0.112, 0.157), 0.017, _trim, 0.36)
		if _close:
			# Padded hip socket beneath the seat's release hardware.
			_part(pelvis * Vector3(0.18 * side, 0.076, 0), Vector3(0.039, 0.07, 0.086), WEAVE, pelvis, 0.47)
		else:
			_link(chest + torso * Vector3(side * 0.125, 0.131, 0.159),
				chest + torso * Vector3(side * 0.169, 0.163, 0.009), 0.023, _trim, 0.35)
			_part(pelvis * Vector3(0.18 * side, 0.076, 0), Vector3(0.048, 0.065, 0.091), METAL, pelvis, 0.32)
			_part(chest + torso * Vector3(side * 0.126, 0.041, 0.166), Vector3(0.022, 0.103, 0.009), _trim, torso, 0.37)
		_part(buckle, Vector3(0.031, 0.032, 0.013), METAL, torso, 0.3, 0.37, 0.71)
		_part(buckle + torso.z * 0.014, Vector3(0.021, 0.019, 0.006), SEAL, torso, 0.31)
		_part(buckle + torso.z * 0.022, Vector3(0.017, 0.006, 0.003), _trim, torso, 0.32)
		if not _close:
			_part(helmet + head * Vector3(side * 0.153, -0.022, 0.022), Vector3(0.028, 0.017, 0.045), _trim, head, 0.42)
		# Flexible umbilicals curve from the helmet ring to the pack.
		var port := neck + torso * Vector3(side * 0.126, -0.017, 0.063)
		var elbow_joint := chest + torso * Vector3(side * 0.19, 0.189, -0.011)
		_link(port, elbow_joint, 0.021, SEAL)
		_link(elbow_joint, chest + torso * Vector3(side * 0.135, 0.163, -0.18), 0.021, SEAL)
		# Upper arm, elbow bearing, gauntlet and glove.
		var reach_back := sweep.x if side < 0.0 else sweep.y
		var counter := sweep.y if side < 0.0 else sweep.x
		var receiver := radio if side == radio_side else 0.0
		var extend := 0.0
		if steady > 0.0:
			var drift := 0.77 + 0.13*side*balance + 0.09*side*sight.y
			var recapture := draw_in if side != radio_side else 0.92*draw_in
			extend = steady * drift * (1.0 - recapture) * (1.0 - receiver)
		var shoulder_lift := 0.016 if grounded else 0.034
		var socket := Vector2(-0.021 * compression + side * shoulder_lift * follow, -side * 0.038 * stride_swing * gait)
		socket.x -= side*0.019*shift
		var close_hand := smoothstep(-0.33,0.33,side*tucked_side)
		var arm_tuck := carry * close_hand
		socket += Vector2(0.029*arm_tuck-0.013*rebound,0.032*arm_tuck - 0.016*side*pack_lag)
		var carrying := side == _last_hand
		socket += Vector2(0.022,0.029) * exchange * (1.0 if carrying else -0.58)
		socket += Vector2(-0.055*overstep, side*(0.064*brace_side-0.039*corner))
		socket += Vector2(0.034 * side, 0.031) * unwind
		var on_knee := slumped and side == forward_foot
		var on_pad := 1.0 if slumped and not on_knee else 0.0
		var hip := pelvis * Vector3(side * 0.102, -0.050, 0)
		var placement := Transform3D.IDENTITY
		var planted_knee := Vector3.ZERO
		var knee_guide := Vector3.BACK
		if grounded or slumped:
			if slumped:
				placement = _kneeling_boot(side,on_knee)
				if on_knee:
					socket += Vector2(0.003, 0.057)
			else:
				var leg := 0 if side < 0.0 else 1
				placement = boots[leg]
				if kneeling > 0.0:
					# Leave space for the raised knee under the slate.
					# Roll the other boot over its toe as the hips drop.
					var front := side == _duty.probe_side
					var step := smoothstep(0.0,0.4,kneeling) if front else smoothstep(0.4,1.0,kneeling)
					placement = placement.interpolate_with(_kneeling_boot(side,front),step)
					if not front:
						on_pad = smoothstep(0.78,1.0,kneeling)
						var fold := FOLDED_BOOT * step
						var toe := maxf(0.193*sin(fold)+0.123*cos(fold),0.202*sin(fold)+0.017*cos(fold))
						placement.origin.y += maxf(0.0,toe - 0.123)
			placement.origin -= _shift
			if grounded:
				# The knees track the toes. Turn them out a little farther
				# to catch the pack when both boots widen for the stop.
				knee_guide.x = side * (0.14 - 0.062*gait + 0.112*check + 0.075*brake + 0.04*strain)
				# Lead the wide pivot with the outside knee. Keep the
				# opposite kneecap clear as the free leg swings through.
				knee_guide.x += side * (0.43*pivoting + 0.11*maxf(0.0,-side*corner))
				knee_guide.x *= 1.0 - smoothstep(0.0,0.36,kneeling)
			if on_pad > 0.0:
				var pad := KNEE_REST*Vector3(side,1,1) - _shift
				knee_guide = knee_guide.lerp((pad-hip).normalized(),on_pad)
			planted_knee = _planted_knee(hip, placement.origin, knee_guide)
		socket += Vector2(side * (0.023 * brace - 0.015 * seat), 0.021 * lift_tool + side * (0.017 * seat - 0.024 * pull))
		if recover > 0.0:
			socket += Vector2(0.028*reach_back - 0.018*counter,0.044*reach_back + 0.024*guard) * recover
		if working:
			socket += (_duty.shoulder_l if side < 0.0 else _duty.shoulder_r) * engagement
		var pushed := maxf(0.0,side*_load)
		socket += Vector2(-0.051 if slumped else -0.031,-0.017)*pushed
		if slumped:
			# The resting elbow folds when the load arrives on that side.
			if on_knee:
				socket.x -= 0.010*pushed
			socket.x += 0.028*maxf(0.0,-side*_lag)
		# A rising or protracting clavicle also brings the arm inward.
		var width := sqrt(0.218 * 0.218 - socket.length_squared())
		var shoulder := chest + torso * Vector3(width * side, 0.077 + socket.x, socket.y)
		var raise := 0.14
		var bend := 0.36
		var spread := 0.088 if buckled else 0.12
		if loose:
			var gather := smoothstep(0.43, 1.94, t + side * 0.19)
			raise = lerpf(0.14 + 0.41 * work, 0.34 + cycle * 0.34 + 0.29 * gather, release)
			bend = lerpf(0.36 + 0.51 * work, 0.77 + sin(time * 1.9 + side) * 0.38 + 0.45 * gather, release)
			spread = lerpf(0.12, 0.95 + side * 0.5 + cycle * 0.16 - (0.41 + side * 0.24) * gather, release)
			var arc := side * (0.31*balance - 0.15*turn.y) + 0.17*sight.y
			raise = lerpf(raise,0.55 + arc + 0.84*reach_back - 0.31*counter + 0.17*guard,recover)
			bend = lerpf(bend,clampf(1.14 - 0.71*reach_back + 0.62*guard + 0.33*side*trail,0.26,2.03),recover)
			spread = lerpf(spread,0.64 + 0.49*reach_back - 0.19*guard + side*(0.22*sight.x-0.11*turn.z),recover)
			# Check the swing with the free hand while the reaching arm
			# continues over the helmet. The elbow unfolds after the lift.
			extend *= 1.0 - 0.88*reach_back
			raise += 0.43*reach_back*recover
			bend = maxf(0.21, bend - 0.19*reach_back*recover)
			raise = lerpf(raise,0.13+0.28*sight.y,extend)
			spread = lerpf(spread,1.49-0.18*turn.z*side,extend)
			bend = lerpf(bend,0.44 + 0.15*side*trail,extend)
			# The glove that checked the receiver comes back across
			# the chest while the other elbow settles toward the hip.
			raise += (0.32 if side == radio_side else -0.17)*draw_in
			bend += 0.38*draw_in
			spread -= 0.13*draw_in
		elif limp:
			raise = -0.16
			bend = 0.22
			if slumped:
				# The free arm hangs under the shoulder. The cuff trails
				# the elbow as the chest rocks on and off the resting arm.
				raise = lean - 0.158 + 0.20*(loll-slip) + 0.19*side*(_lag-_sway)
				bend += 0.075*sin(1.4*time-0.6*side) + 0.31*absf(_settling)
				bend += 0.39*loll - 0.11*slip
				spread += 0.089 + 0.23*maxf(0.0,-side*_lag) + 0.17*slouch
				spread += 0.115*side*(_sway-_lag)
		elif grounded:
			raise = lerpf(0.14, 0.55 + cycle * 0.32, work)
			bend = lerpf(0.36, 0.87 + 0.27 * sin(time * 3.1 + side), work)
			raise -= (0.32 + 0.19 * side) * unwind
			bend += (0.59 - 0.26 * side) * unwind
			spread += 0.31 * unwind
			if side == fixture_side:
				raise += 0.33*ready_hand
				bend += 0.53*ready_hand
			if exchange > 0.0:
				# Keep the patched forearm up for a last look. Ease the
				# roller back by the elbow, or lift off the jack handle.
				if carrying:
					raise += (0.40 if inspecting else (0.21 if lever or from_knee else 0.085))*exchange
					bend += (0.99 if inspecting or lever else 0.83)*exchange
					spread += (0.13 if roller else 0.058)*exchange
				else:
					raise += (0.29 if lever else 0.082)*exchange
					bend += (0.47 if _last_tool == "repair" else 0.22)*exchange
					spread += 0.088*exchange
			if gait > 0.0 or arriving > 0.0 or overstep > 0.0:
				# Keep one hand near the harness while checking the aisle.
				# Let the other elbow swing freely. Start bringing the
				# working hand forward before braking for the fixture.
				var ready := maxf((1.0-close_hand)*aisle_glance, close_hand*_approach)
				# Accelerate through the bottom of the arm swing and let
				# the forearm fall behind as the shoulder checks the pack.
				var pass_phase := _phase - 0.22 + 0.19*side - 0.33*ready - 0.15*strain
				pass_phase -= 0.28*arm_tuck + 0.17*side*pack_lag
				var drive := side*(0.61*cos(pass_phase - 0.093*sin(2.0*pass_phase)) - 0.39*counterturn)
				var lag := side*cos(_phase - 0.98 - 0.23*side - 0.27*variation - 0.21*strain)
				var amplitude := 0.293 + 0.047*variation + 0.07*drive_step - 0.057*strain
				amplitude *= (1.0 - 0.63*arm_tuck + 0.14*(carry-arm_tuck)) * (1.0-0.84*pivoting)
				var sweep_arm := amplitude * drive * (1.0-0.81*ready)
				raise = lerpf(raise, 0.092 + sweep_arm + 0.045*push, gait)
				bend = lerpf(bend, 0.55 + 0.13*strain + 0.19*lag + 0.13*close_hand + 0.85*ready, gait)
				bend += arm_tuck*(0.83 - 0.13*lag) + 0.20*pivoting*(1.0 - 0.85*lag)
				bend -= 0.12*rebound*(1.0-arm_tuck)
				spread += 0.070*(carry-arm_tuck)
				raise += 0.104 * arriving
				bend += (0.28 + 0.47*close_hand) * arriving
				spread += gait * (0.046 + 0.055 * (1.0 - drive * drive) + 0.034 * lag - 0.041 * drive)
				spread += 0.25*check + 0.091*push
				# Swing the outside elbow clear while pivoting. The
				# free hand carries on after the shoulders check.
				spread += maxf(0.0,-side*corner)*0.32 + 0.17*overstep
				raise += (0.41-0.24*close_hand)*overstep - side*0.21*corner
				bend += (0.32 + 0.24*close_hand)*overstep
		elif moving:
			raise = 1.3 - cycle * 1.13
			bend = 0.63 - cycle * 0.37
		elif buckled:
			raise = 0.55 + cycle * 0.023
			bend = 0.87 + 0.027 * sin(time * 3.1 + side)
		if pushed > 0.0:
			raise += 0.16*pushed
			spread += 0.23*maxf(0.0,side*_lag)
		var upper := torso * Basis(Vector3.BACK, side * spread) * Basis(Vector3.RIGHT, -raise)
		if grounded and gait > 0.0:
			upper *= Basis(Vector3.UP, -side * (0.24 + 0.11 * side * cos(_phase - 0.48)) * gait)
		if recover > 0.0:
			upper *= Basis(Vector3.UP,-side*recover*(0.31 + 0.12*guard - 0.22*reach_back + 0.16*side*balance))
		var fore := upper * Basis(Vector3.RIGHT, -bend) * Basis(Vector3.UP, -side * 0.23)
		var elbow := shoulder - upper.y * 0.302
		var wrist := elbow - fore.y * 0.262
		# Solve both links against the gantry or the current pump position.
		# Interpolate the endpoint during approach, keeping limb lengths fixed.
		var grasp := Basis.IDENTITY
		var seated := _close and buckled and not limp
		var arm := 0 if side < 0.0 else 3
		var let_go := 0.0
		if grounded and is_finite(_leaving):
			let_go = 1.0-smoothstep(0.0,0.39 if side == fixture_side else 0.46,_leaving)
		var touch := hold
		if dropping:
			# The pads start to open before the wrists pull away.
			touch = 1.0 - smoothstep(0.021,0.24,t)
		if working:
			touch = engagement
			if _job == "brace_joint" or _job == "seal":
				# The stabilizing hand goes on first and releases last.
				if _job == "brace_joint":
					touch = smoothstep(0.30,0.66,_work) if side == fixture_side else smoothstep(0.39,0.69,_work)
				else:
					touch = smoothstep(0.27,0.90,_work) if side == fixture_side else smoothstep(0.50,0.98,_work)
				if is_finite(_leaving):
					touch = 0.0
			elif _job == "patch_suit":
				touch = smoothstep(0.09,0.64,_work) if side < 0.0 else smoothstep(0.44,1.0,_work)
			elif _job == "triage" or _job == "transfer":
				# The carrying hand holds the entire draw. The other glove
				# approaches only after the case has cleared the belt.
				touch = smoothstep(0.61,0.98,_work) if side == _duty.probe_side else smoothstep(0.01,0.32,_work)
		var webbing := smoothstep(0.0,1.0,_strap) * (1.0-touch) if grounded and side*tucked_side >= 0.0 else 0.0
		if receiver > 0.0:
			touch = receiver
		if seated or on_knee or touch > 0.0 or webbing > 0.0:
			# The control bars on the couch run vertically. Their diameter
			# puts the wrist 9 mm farther outboard than the pump handle.
			grasp = Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, -side * PI * 0.5)
			var target := Vector3(0.262 * side, 0.186, 0.517) - grasp * Glove.GANTRY
			var guide := Vector3(side * 0.22, -1.0, 0.0)
			if receiver > 0.0:
				# Follow the tilted helmet with the palm. Let the elbow
				# swing forward while both lengths stay fixed.
				grasp = head * Basis(Vector3.BACK,PI) * Basis(Vector3.UP,side*PI*0.5)
				var cup := helmet + head * Vector3(side*0.169,-0.007,-0.014)
				target = wrist.lerp(cup - grasp*Vector3(0,-0.056,0.029),receiver)
				guide = torso * Vector3(side*0.77,-0.52,0.96)
			elif on_knee:
				# Lay the palm over the round knee pad with the fingers
				# falling over its front edge. Let the elbow swing out.
				grasp = Basis(Vector3.LEFT, Vector3.UP, Vector3.FORWARD) * Basis(Vector3.RIGHT, 1.01)
				target = planted_knee + Vector3(0.033 * side, 0.116, -0.011) - grasp * Glove.GRIP
				guide = Vector3(side * 0.74, -0.56, -0.81)
			elif hold > 0.0:
				# Roll about the bar as the moving jaw extends. With no
				# roll, the right wrist folds back against the cuff.
				var roll_grip := (-0.64 + side * 0.32 * pull + maxf(side,0.0) * (0.17 * pull - 0.24 * seat)) * lift_tool
				grasp = tool.basis * grasp * Basis(Vector3.RIGHT, roll_grip)
				var stroke := Tester.STROKE * pull
				if dropping:
					stroke = lerpf(stroke,_pump.position.x,follow_handle)
				var handle := tool * Vector3(side * Tester.GRIP + maxf(side,0.0) * stroke,0,0)
				target = wrist.lerp(handle - grasp * Glove.GRIP, touch)
				guide = Vector3(1.4*side,-0.55,-0.28)
			elif working:
				var goal := _duty.left if side < 0.0 else _duty.right
				grasp = goal.basis
				target = wrist.lerp(goal.origin,touch)
				# Choose one side of the handle throughout the throw. Projecting
				# a rotating grip alone would flip the elbow near full extension.
				guide = Vector3(1.56*side,-0.85,-0.3)
				if _job == "brace_joint":
					# Leave room for the rising jack to pass the fingers.
					target.z -= 0.36 * touch * (1.0-touch)
					guide = _duty.elbow_l if side < 0.0 else _duty.elbow_r
					if side > 0.0:
						# Tuck the supporting elbow in line with the fixed
						# grip as the operator crouches under acceleration.
						guide = guide.lerp(grasp.y, 0.49 * strain)
				elif _job == "transfer":
					var bend_at := Vector3(0.44*side,-0.817,-1.05) if side == _duty.probe_side else Vector3(0.35*side,-1.0,-0.6)
					guide = guide.lerp(bend_at,_duty.presenting)
				elif _job == "triage" and side == _duty.probe_side:
					guide = Vector3(side,0.15,-0.15).lerp(Vector3(0.04*side,0.55,-0.81),_duty.presenting)
				elif _job == "patch_suit":
					guide = Vector3(-1.0,-0.76,0.91) if side < 0.0 else Vector3(1.0,-0.76,-0.7)
			if webbing > 0.0:
				# Settle the palm against the webbing slide and clear
				# the chest box on the way up. A new grip can take
				# over mid-reach if the route is interrupted.
				var palm_frame := torso * Basis(Vector3.BACK,side*0.59) * Basis(Vector3.RIGHT,PI)
				var keeper := chest + torso * Vector3(0.126*side,0.084,0.186)
				var secure := keeper - palm_frame*Glove.GRIP + torso.z * (0.35*(1.0-webbing))
				target = (target if touch > 0.0 else wrist) + (secure-wrist)*webbing
				touch += webbing
				grasp = grasp.slerp(palm_frame,webbing/touch)
				guide = guide.lerp(torso * Vector3(side*0.54,-1.0,0.31),webbing/touch)
			var reach := (target - shoulder).limit_length(0.563)
			wrist = shoulder + reach
			var direction := reach.normalized()
			var pole := guide.slide(direction).normalized()
			if working and _job == "transfer" and side != _duty.probe_side:
				# Follow the handle while lifting. When the clamp crosses the
				# chest, lead with the elbow so the sleeve clears the harness.
				pole = (pole + grasp.y.slide(direction) * 1.4).normalized()
				var outside := torso * Vector3(1.2*side, -0.58, 0.88)
				var lead := smoothstep(0.06, 0.88, _duty.presenting)
				pole = pole.lerp(outside.slide(direction).normalized(), lead).normalized()
			if touch > 0.0 and touch < 1.0:
				var free := (elbow - shoulder).slide(direction).normalized()
				pole = free.lerp(pole, touch).normalized()
			var span := (reach.length_squared() + 0.302 * 0.302 - 0.262 * 0.262) / (2.0 * reach.length())
			elbow = shoulder + direction * span + pole * sqrt(maxf(0.0, 0.302 * 0.302 - span * span))
			upper = Basis(Quaternion(-upper.y, (elbow - shoulder).normalized())) * upper
			fore = Basis(Quaternion(-fore.y, (wrist - elbow).normalized())) * fore
		# When turning away, carry the last loaded arm forward in
		# deck space. Solving for a handle now behind the shoulder
		# would flip the elbow as it passes the rib cage.
		if let_go > 0.0:
			upper = upper.slerp(basis.transposed()*_last_arm[arm],let_go)
			fore = fore.slerp(basis.transposed()*_last_arm[arm+1],let_go)
			elbow = shoulder - upper.y*0.302
			wrist = elbow - fore.y*0.262
		if working and _job == "patch_suit" and side < 0.0:
			_duty.sleeve(wrist,fore)
		var first := 0 if side < 0.0 else 5
		if _close:
			Garment.joint(_palette,first,upper,shoulder+_shift)
			Garment.joint(_palette,first+1,fore,elbow+_shift)
		else:
			# Keep the sleeve's cross-section aligned with its band when the
			# wearer twists a raised arm. A shortest-arc link can roll here.
			_part((shoulder + elbow) * 0.5, Vector3(0.086, 0.17, 0.086), _cloth,
				upper * Basis(Vector3.RIGHT, PI), 0.55, 0.54, 0.12, 0.0, false, true)
			_part(shoulder + upper.x * side * 0.017, Vector3(0.088, 0.097, 0.11), _plate, upper, 0.62)
			_part(elbow, Vector3.ONE * 0.084, SEAL)
			_part((elbow+wrist)*0.5, Vector3(0.078,0.156,0.078), _cloth, fore * Basis(Vector3.RIGHT, PI), 0.58)
			_part(elbow - fore.y * 0.131 + fore.z * 0.045, Vector3(0.074, 0.105, 0.039), _plate, fore, 0.5)
			_part(elbow - fore.y * 0.06, Vector3(0.081, 0.014, 0.082), SEAL, fore, 0.41)
			_part(wrist + fore.y * 0.038, Vector3(0.089, 0.028, 0.089), SEAL, fore, 0.45)
		# Turn both wrists inward and curl the fingertips around a grip.
		var grip := 0.26 if loose or limp else lerpf(0.65, 0.58 + 0.24 * cycle, work)
		if loose and _close:
			# A short reflexive extension as the grip lets go, followed by
			# a relaxed resting curl. The two hands unload out of phase.
			var free_time := t - 0.023 * side
			grip += 0.13 - 0.26 * (smoothstep(0.01,0.16,free_time)-smoothstep(0.29,0.98,free_time))
		if recover > 0.0:
			grip = lerpf(grip,0.43 + 0.32*guard - 0.32*reach_back - 0.19*extend + 0.13*side*trail,recover)
		var hand := fore * Basis(Vector3.UP, -side * (0.46 + 0.1 * cycle)) * Basis(Vector3.RIGHT, -0.14 * grip)
		if slumped and not on_knee:
			hand *= Basis(Vector3.RIGHT, 0.21*loll + 0.052*side*_sway_speed)
			hand *= Basis(Vector3.BACK, 0.22*(_sway-_lag))
		if grounded and gait > 0.0:
			# A relaxed wrist lags the elbow through the bottom of the arc.
			var trail_hand := side * cos(_phase - 1.54) * gait
			hand *= Basis(Vector3.RIGHT, -0.156 * trail_hand + 0.055 * impact)
			hand *= Basis(Vector3.BACK, 0.09 * side * trail_hand)
			grip += 0.105 * trail_hand - 0.063 * impact
		if recover > 0.0:
			hand *= Basis(Vector3.RIGHT,recover*(0.23*reach_back + 0.16*side*trail - 0.11*turn.x))
			hand *= Basis(Vector3.BACK,recover*(0.17*trail - 0.12*turn.z))
		if seated or on_knee:
			hand = grasp
		elif touch > 0.0:
			# Square the palm before contact and lift it clear before
			# unwinding the wrist on the way back to the elbow.
			hand = hand.slerp(grasp, smoothstep(0.0,0.76,touch) if receiver > 0.0 else touch)
			# Keep the wrist turning with the case while the last pads
			# come away. The fingers unload much faster than the arm.
			if dropping:
				touch *= 1.0 - smoothstep(0.0,0.074 + 0.006*side,t)
				grip = lerpf(0.08,grip,smoothstep(0.067,0.16,t))
			grip = lerpf(grip, 0.33 if receiver > 0.0 else 1.02 + 0.065 * pull, touch*touch if dropping else touch)
		if working and _job == "brace_joint" and _work < 0.72:
			# Only curl the fingers once the bar has settled in the palm.
			var wrap := smoothstep(0.56,0.72,_work + (0.035 if side == fixture_side else 0.0))
			grip = lerpf(grip,0.23,touch*(1.0-wrap))
			touch *= wrap
		if _close:
			if let_go > 0.0:
				hand = hand.slerp(basis.transposed()*_last_arm[arm+2],let_go)
				grip = lerpf(grip,0.24,let_go)
			elif working and _job in ["brace_joint","seal"]:
				_last_arm[arm] = basis*upper
				_last_arm[arm+1] = basis*fore
				_last_arm[arm+2] = basis*hand
			var point := 0.0
			var palm := 0.56 * receiver
			if working and _job in ["triage", "transfer", "patch_suit"] and side == _duty.probe_side:
				point = touch * _duty.pointing
				if _job == "triage":
					palm = touch * _duty.presenting
			if slumped:
				grip = 0.33 + 0.092*side + 0.033*sin(1.7*time+side) - 0.13*maxf(0.0,_lag*side)
			if working and _job == "patch_suit" and side < 0.0:
				# The free glove stiffens briefly as the buckle closes.
				grip = lerpf(grip,0.51+0.11*swing-0.37*_duty.extension,touch)
				hand = Basis(Quaternion(-hand.y,-fore.y).slerp(Quaternion.IDENTITY,1.0-touch))*hand
				touch = 0.0
			var glove := _gloves[0 if side < 0.0 else 1]
			glove.transform = Transform3D(hand,wrist + _shift)
			Glove.pose(glove,side,grip,touch,seated,point,palm,hand.transposed()*fore.y)
		else:
			_part(wrist - hand.y * 0.053, Vector3(0.054, 0.069, 0.036), _cloth, hand)
			var thumb := Vector3(side * 0.043, -0.062 + 0.012 * hold, 0.027 + 0.014 * hold)
			_part(wrist + hand * thumb, Vector3(0.019, 0.046, 0.02),
				SEAL, hand * Basis(Vector3.RIGHT, -0.69 - 0.42 * hold))
			for finger in 4:
				var pad := Vector3((finger - 1.5) * 0.025, -0.102 + absf(finger - 1.5) * 0.006, 0.008)
				var phalanx := hand * Basis(Vector3.RIGHT, -grip - 0.12 * finger)
				var joint := wrist + hand * pad
				_part(joint - phalanx.y * 0.021, Vector3(0.013, 0.028, 0.015), WEAVE, phalanx, 0.66)
		_part(shoulder + upper * Vector3(0.102 * side, 0, 0), Vector3(0.009, 0.044, 0.051), SEAL, upper, 0.35)
		for chevron in 3:
			_part(shoulder + upper * Vector3(0.113 * side, (chevron - 1) * 0.019, 0),
				Vector3(0.003, 0.005, 0.034 - 0.007 * chevron), _stripe, upper, 0.29)
		_part(wrist + fore * Vector3(side * 0.073, 0.14, 0.0), Vector3(0.015, 0.049, 0.045), SEAL, fore, 0.35)
		_part(wrist + fore * Vector3(side * 0.087, 0.14, 0.0), Vector3(0.003, 0.035, 0.028), LAMP, fore, 0.35, 0.4, 0.0, 1.8)
		var lift := 0.53 if buckled else 0.08
		var knee_bend := lift + 0.13
		var splay := 0.065
		if moving and not walking:
			lift = 0.44 + cycle * 0.35
			knee_bend = lift + 0.33
		elif loose:
			# One boot clears the deck first. Draw up the leading knee,
			# then let the trailing leg catch up as the suit settles.
			# Use flight age on both sides of the cabin camera handoff.
			var lead := 1.0 if side * cos(_offset * 1.2) > 0.0 else 0.0
			var elapsed := maxf(0.0, t - 0.23 * (1.0 - lead))
			var tuck := smoothstep(0.06, 0.77, elapsed)
			var fold := smoothstep(0.0, 0.57, elapsed)
			var lag := sin(elapsed * (1.46 + 0.24 * side) + _offset + side)
			lift += tuck * (0.26 + 0.92 * lead + 0.13 * lag)
			knee_bend += fold * (0.46 + 1.05 * lead + 0.17 * lag)
			splay += release * (0.14 + 0.07 * (1.0 - lead) - 0.08 * tuck + 0.04 * lag)
			# Extend one leg against the reach, leaving the other knee
			# tucked. Let the shin and boot catch up after the hip reverses.
			lift = lerpf(lift,clampf(0.54 + 0.56*guard + 0.78*counter - 0.58*reach_back + side*(0.52*balance+0.15*sight.z), -0.27, 1.56),recover)
			knee_bend = lerpf(knee_bend,clampf(0.79 + 0.62*guard + 0.83*counter - 0.62*reach_back + 0.52*side*trail,0.16,2.03),recover)
			splay = lerpf(splay,0.23 + 0.16*reach_back + 0.11*side*sight.y + 0.19*extend - 0.068*guard,recover)
			var lengthen := steady*(1.0 - draw_in) * (0.86 if side == radio_side else 0.61)
			lift = lerpf(lift,0.04 + 0.18*side*trail,lengthen)
			knee_bend = lerpf(knee_bend,0.24 + 0.11*side*balance,lengthen)
			lift += 0.63*draw_in if side != radio_side else -0.26*draw_in
			knee_bend += 0.71*draw_in if side != radio_side else -0.14*draw_in
		var thigh := Basis(Vector3.BACK, side * splay) * Basis(Vector3.RIGHT, -lift)
		if recover > 0.0:
			thigh = pelvis * thigh * Basis(Vector3.UP,side*recover*(0.1 + 0.12*trail))
		var shin := thigh * Basis(Vector3.RIGHT, knee_bend)
		var knee := hip - thigh.y * 0.41
		var foot := knee - shin.y * 0.401
		# During stance use the same fixed-length links solved for the glove.
		var boot := shin
		if recover > 0.0:
			boot *= Basis(Vector3.RIGHT,recover*(0.11 + 0.19*side*trail - 0.12*turn.x - 0.18*guard))
			boot *= Basis(Vector3.UP,recover*(0.13*side - 0.14*turn.y + 0.13*balance))
		if grounded or slumped:
			boot = placement.basis
			foot = placement.origin
			knee = planted_knee
			var axis := (Vector3.BACK if on_pad > 0.0 else knee_guide).cross(foot - hip).normalized()
			var up := (hip - knee).normalized()
			if on_pad > 0.0:
				axis = axis.slide(up).normalized()
			thigh = Basis(axis, up, axis.cross(up))
			up = (knee - foot).normalized()
			# Once down, the shin guard rests flat. Let the thigh turn
			# above it rather than rolling the pad off its contact face.
			if on_pad > 0.0:
				axis = axis.slide(up).normalized().slerp(up.cross(Vector3.DOWN).normalized(),on_pad)
			shin = Basis(axis, up, axis.cross(up))
		if _close:
			Garment.joint(_palette,first+2,thigh,hip+_shift)
			Garment.joint(_palette,first+3,shin,knee+_shift)
			Garment.joint(_palette,first+4,boot,foot+_shift)
		else:
			_part((hip+knee)*0.5, Vector3(0.109,0.234,0.112), _cloth, thigh * Basis(Vector3.RIGHT, PI), 0.51)
		_part(hip - thigh.y * 0.187 + thigh.z * 0.087, Vector3(0.078, 0.114, 0.031), WEAVE, thigh, 0.42)
		_part(hip - thigh.y * 0.116 + thigh.z * 0.112, Vector3(0.076, 0.025, 0.009), SEAL, thigh, 0.35)
		_part(hip - thigh.y * 0.136 + thigh.z * 0.125, Vector3(0.019, 0.02, 0.008), METAL, thigh, 0.35)
		if not _close:
			_part(hip - thigh.y * 0.279, Vector3(0.11, 0.021, 0.11), SEAL, thigh, 0.58)
			_part(knee, Vector3.ONE * 0.098, SEAL)
			_part(knee + shin.z * 0.065, Vector3(0.092, 0.097, 0.06), _plate, shin, 0.48)
			_part((knee+foot)*0.5, Vector3(0.094,0.217,0.094), _cloth, shin * Basis(Vector3.RIGHT, PI), 0.52)
			_part(foot + shin.y * 0.217, Vector3(0.095, 0.115, 0.102), _plate, shin, 0.55)
			_part(foot + shin.y * 0.112, Vector3(0.095, 0.019, 0.10), _trim, shin, 0.51)
			_part(foot + boot.z * 0.032, Vector3(0.075, 0.076, 0.132), SEAL, boot, 0.45)
			_part(foot + boot.z * 0.055 - boot.y * 0.087, Vector3(0.078, 0.024, 0.154), WEAVE, boot, 0.34)
			_part(foot + boot.z * 0.151 - boot.y * 0.028, Vector3(0.075, 0.047, 0.055), _plate, boot, 0.43)
			for lug in 4:
				_part(foot + boot.z * (lug * 0.078 - 0.063) - boot.y * 0.114,
					Vector3(0.069, 0.009, 0.022), SEAL, boot, 0.33)
	if _close:
		_garment.material_override.set_shader_parameter(&"palette",_palette)
		if is_instance_valid(_arm_patch):
			Work.follow_patch(_arm_patch, _palette)
	# The last instances are the gimballed couch and its instrument bar.
	# The same rig can leave the station without carrying the chair along.
	_shift = Vector3.ZERO
	var suit_count := _count
	if buckled or not _ready_parts:
		_part(Vector3(0, 0.012, -0.37), Vector3(0.35, 0.99, 0.055), METAL, Basis.IDENTITY, 0.33)
		_part(Vector3(0, 0.35, -0.288), Vector3(0.314, 0.627, 0.079), SEAL, Basis.IDENTITY, 0.48)
		_part(Vector3(0, 0.767, -0.235), Vector3(0.245, 0.204, 0.086), _cloth, Basis.IDENTITY, 0.53)
		_part(Vector3(0, -0.137, -0.17), Vector3(0.288, 0.22, 0.126), SEAL, Basis.IDENTITY, 0.42)
		for side: float in [-1.0, 1.0]:
			_link(Vector3(side * 0.3, -0.92, -0.31), Vector3(side * 0.3, 0.93, -0.31), 0.047, _cloth)
			_link(Vector3(side * 0.118, 0.516, 0.126), Vector3(side * 0.054, 0.083, 0.148), 0.025, SEAL)
			if not _close:
				_link(Vector3(side * 0.286, 0.045, -0.22), Vector3(side * 0.048, 0.083, 0.14), 0.026, SEAL)
			_part(Vector3(side * 0.13, -0.758, 0.009), Vector3(0.126, 0.215, 0.14), SEAL, Basis.IDENTITY, 0.48)
			_link(Vector3(side * 0.147, -0.75, -0.09), Vector3(side * 0.147, -0.74, -0.327), 0.064, METAL)
		# The deck supplies the detailed control yoke in close-up.
		if not _close:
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
