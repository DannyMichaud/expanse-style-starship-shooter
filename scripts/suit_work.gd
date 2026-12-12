extends MeshInstance3D
## Close-up work fittings and contact frames. The mesh, both gloves and the
## compartment sound use one action clock, stopped while pinned under thrust.
const Parts := preload("res://scripts/close_mesh.gd")
const Glove := preload("res://scripts/suit_glove.gd")
const CASE := Color("444c52")
const BOOT := Color("141920")
const LOCK := Color("b5652e")
const STEEL := Color("93989a")
const PALE := Color("bebcb1")
const GRIP_L := Vector3(-0.148,0,0)
const PIVOT := Vector3(0.227,0.304,0.494)
const LEVER := Vector3(-0.394,0,0)
const HANDLE := Vector3(-0.259,0.118,0)
const RADIUS := 0.031
const WEB := Parts.RUBBER - 0.025
const KEY := Vector3(0.063,0.083,-0.012)
const CLASP := Vector3(0,-0.043,0.088)
const BAIL := Vector3(0,0.045,0.056)
const DIE := Vector3(0,-0.225,0)
const BAND := 0.156
const ARC := TAU/3.0
static var _jaws: Array[ArrayMesh] = []

class ArmPatch extends MeshInstance3D:
	var socket := 0
	var mount := Transform3D.IDENTITY

var _collar: ArmPatch
var _installed: ArmPatch
var _spent := false
var _cycle_start := 0.0
var _last_age := 0.0
var locked := false
const PORT := Vector3(-0.044,0.244,0.524)
const GAUGE := Vector3(-0.193,-0.103,0.121)
static var _cache := {}
static var _jack_parts: Array[ArrayMesh] = []
var _ram: Array[MeshInstance3D] = []
static var _bond: ArrayMesh
static var _level: ArrayMesh
var _strips: Array[MeshInstance3D] = []
# The deck socket and nested collars stay below the moving head.
const FOOT := Vector3(0.366,-0.94,0.529)
const STAGES := 5
const JACK_STOWED := 1.013
const OUTER_STROKE := 0.48
const INNER_STROKE := 0.606
static var _lifts := {}
var _mast: Array[MeshInstance3D] = []
var _pitch := 0.0
# Position on the deck, half width and half depth of each clear opening.
const SOCKETS := {
	"brace_joint": Vector4(0.255,0.51,0.303,0.193),
	"repair": Vector4(-0.035,0.547,0.357,0.186),
	"seal": Vector4(-0.003,0.519,0.391,0.219)
}
static var _hatches := {}
var _sill: MeshInstance3D
var _well: ShaderMaterial
var _leaves: Array[MeshInstance3D] = []
var _moving := MeshInstance3D.new()
var _detail := MeshInstance3D.new()
var _kind := ""
var _throw := 0.0
var _unroll := 0.0
var _finish: Material
var _socket: ShaderMaterial
var _surface: ShaderMaterial
var _shift := Vector3.ZERO
var left := Transform3D.IDENTITY
var right := Transform3D.IDENTITY
var attitude := Vector3.ZERO
var hip_turn := Vector2.ZERO
var elbow_l := Vector3.ZERO
var elbow_r := Vector3.ZERO
var look := Vector2.ZERO
# Elevation and forward travel of each shoulder socket in the chest frame.
var shoulder_l := Vector2.ZERO
var shoulder_r := Vector2.ZERO
var contact := ""
var presenting := 0.0
var pointing := 1.0
var probe_side := 1.0
var pressure_on_suit := 0.0
var extension := 0.0
var port := Vector3.ZERO


func _init(finish: Material) -> void:
	# The casing receives its own contact state. The hand grips and
	# rotating drum still share the suit panel's original material.
	_finish = finish
	_surface = finish.duplicate() as ShaderMaterial
	material_override = _surface
	_moving.material_override = finish
	_detail.material_override = finish
	add_child(_moving)
	_moving.add_child(_detail)


# The band stays on during withdrawal and stowage. Once the helper
# switches jobs or leaves close view this visual procedure is over.
func _reset_patch() -> void:
	if is_instance_valid(_installed):
		_installed.hide()
		_installed.queue_free()
		_installed = null
	_spent = false
	_cycle_start = 0.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not visible:
		_reset_patch()


func _equip(task: String) -> void:
	_reset_patch()
	if _collar != null:
		_collar.queue_free()
		_collar = null
	if not _cache.has(task):
		var shell := Parts.new()
		var moving := Parts.new()
		var detail := Parts.new()
		match task:
			"repair": _manifold(shell,moving,detail)
			"brace_joint": _jack(shell,moving)
			"seal": _roller(shell,moving,detail)
			"triage": _slate(shell,moving,detail)
			"patch_suit", "transfer": _wrap(shell,moving,task == "transfer")
		_cache[task] = [shell.build(), moving.build(), detail.build() if task in ["repair","seal","triage"] else null]
	mesh = _cache[task][0]
	_moving.mesh = _cache[task][1]
	_detail.mesh = _cache[task][2]
	_detail.transform = Transform3D.IDENTITY
	if task == "brace_joint" and _ram.is_empty():
		for piece in _jack_parts:
			var stage := MeshInstance3D.new()
			stage.mesh = piece
			stage.material_override = _moving.material_override
			_ram.append(stage)
			add_child(stage)
	for stage in _ram:
		stage.visible = task == "brace_joint"
	material_override = _surface if task in ["seal","patch_suit"] else _finish
	_surface.set_shader_parameter(&"fixture_socket",Vector2.ZERO)
	_surface.set_shader_parameter(&"roller",Vector3.ZERO)
	_surface.set_shader_parameter(&"cuff_travel",-1.0)
	_kind = task
	var fixture := task in ["brace_joint","seal","repair"]
	# The same deck cut applies to the head, moving handle and sleeves.
	# Keep the roller and cuff parameters on their own casing material.
	if fixture and not _socket:
		_socket = _finish.duplicate() as ShaderMaterial
	for strip in _strips:
		strip.hide()
	if task in ["seal","repair"]:
		for i in (2 if task == "seal" else 1):
			if i == _strips.size():
				var strip := MeshInstance3D.new()
				strip.material_override = _socket
				add_child(strip)
				_strips.append(strip)
			_strips[i].mesh = _bond if task == "seal" else _level
	if task != "seal" and fixture:
		material_override = _socket
	_moving.material_override = _socket if fixture else _finish
	_detail.material_override = _moving.material_override
	for section in _mast:
		section.visible = fixture
		section.material_override = _socket
	for stage in _ram:
		stage.material_override = _socket
	if fixture:
		_mount(task)
		_hatch(task)


static func _upper_arm(palette: PackedVector4Array, i: int) -> Transform3D:
	var a := palette[i]
	var b := palette[i+1]
	var c := palette[i+2]
	return Transform3D(Basis(Vector3(a.x,a.y,a.z),Vector3(b.x,b.y,b.z),Vector3(c.x,c.y,c.z)),
		Vector3(a.w,b.w,c.w))


# Hand the physical part over to the patient's garment. Keep its roll
# relative to the arm so that it still follows a turn after the job ends.
func bond(garment: MeshInstance3D, palette: PackedVector4Array, side: float, previous: MeshInstance3D) -> MeshInstance3D:
	if is_instance_valid(previous):
		previous.queue_free()
	var patch := _collar
	# The slightly recessed status windows light only after closure.
	_hinge(0.0)
	for i in 2:
		var wing := patch.get_child(i) as MeshInstance3D
		wing.mesh = _jaws[2+i*2]
	patch.reparent(garment,true)
	patch.socket = 0 if side < 0.0 else 15
	patch.mount = _upper_arm(palette,patch.socket).affine_inverse() * patch.transform
	_collar = null
	_installed = patch
	_spent = true
	locked = false
	return patch


static func follow_patch(part: MeshInstance3D, palette: PackedVector4Array) -> void:
	var patch := part as ArmPatch
	patch.transform = _upper_arm(palette,patch.socket) * patch.mount


func _mount(task: String) -> void:
	var jack := task == "brace_joint"
	var gauge := task == "repair"
	var base := FOOT if jack else Vector3(PORT.x+0.01,-0.94,PORT.z) if gauge else Vector3(-0.003,-0.94,0.52)
	var top := 0.186 if jack else (PORT.y-0.214 if gauge else 0.026)
	_pitch = (top-base.y-0.043)/STAGES
	if not _lifts.has(task):
		var pieces: Array[ArrayMesh] = []
		var rails := [0.0] if jack else ([-0.132,0.132] if gauge else [-0.246,0.246])
		for i in STAGES:
			var m := Parts.new()
			if i == 0:
				var width := 0.29 if jack else (0.48 if gauge else 0.65)
				_floor_lock(m,SOCKETS[task])
				m.box(base+Vector3.UP*0.023,Vector3(width,0.014,0.247),BOOT,Parts.RUBBER,0.007)
				m.box(base+Vector3.UP*0.035,Vector3(width-0.042,0.019,0.204),CASE,Parts.STEEL,0.008)
			for x: float in rails:
				var a := base + Vector3(x,0.043+_pitch*i,0)
				var b := a + Vector3.UP*_pitch
				var r := (0.09 if jack else 0.073)-0.009*i
				m.pipe(a-Vector3.UP*0.017,b,r,CASE if i == 0 else STEEL,Parts.STEEL,24)
				m.pipe(b-Vector3.UP*0.021,b-Vector3.UP*0.003,r+0.007,LOCK,Parts.PAINT,24,true)
				m.pipe(b-Vector3.UP*0.004,b,r+0.005,BOOT,Parts.RUBBER,24,true)
			pieces.append(m.build())
		_lifts[task] = pieces
	for i in STAGES:
		if i >= _mast.size():
			var section := MeshInstance3D.new()
			section.material_override = _moving.material_override
			_mast.append(section)
			add_child(section)
		_mast[i].mesh = _lifts[task][i]


# The sole plate seats against an elastomer lip behind the doors,
# closing the well once the last barrel clears the deck.
static func _floor_lock(m: Parts, well: Vector4) -> void:
	var flat := Basis(Vector3.RIGHT,-PI*0.5)
	var center := Vector3(well.x,FOOT.y,well.y)
	var w := well.z*0.88
	var d := well.w-0.012
	m.box(center+Vector3.UP*0.011,Vector3(w*2,d*2,0.015),BOOT,Parts.RUBBER,0.014,flat)
	m.box(center+Vector3.UP*0.019,Vector3(w*2-0.017,d*2-0.016,0.007),CASE,Parts.PAINT,0.010,flat)
	for s: float in [-1.0,1.0]:
		var strip := center+Vector3(0,0.023,s*(d-0.029))
		m.box(strip,Vector3(w*2-0.058,0.032,0.004),BOOT,Parts.RUBBER,0.003,flat)
		for e: float in [-1.0,1.0]:
			var key := strip+Vector3(e*(w-0.057),0.002,0)
			m.box(key,Vector3(0.069,0.025,0.006),LOCK,Parts.PAINT,0.002,flat)
			m.pipe(key,key+Vector3.UP*0.006,0.009,STEEL,Parts.STEEL,6,true)
		m.box(strip+Vector3.UP*0.003,Vector3(w*2-0.218,0.013,0.003),STEEL,Parts.STEEL,0.001,flat)


# A captive pair of folding shutters on either side of the tool well.
# The outer pin stays in the sill, the inner pin rides a straight guide.
func _hatch(task: String) -> void:
	var size: Vector4 = SOCKETS[task]
	if not _hatches.has(task):
		var frame := Parts.new()
		var blade := Parts.new()
		_rim(frame,size.z,size.w)
		_shutter(blade,size.z*0.5,size.w)
		_hatches[task] = [frame.build(),blade.build()]
	if _sill == null:
		_sill = MeshInstance3D.new()
		_well = _finish.duplicate() as ShaderMaterial
		_sill.material_override = _well
		_mast[0].add_child(_sill)
		for i in 4:
			var leaf := MeshInstance3D.new()
			leaf.material_override = _finish
			_leaves.append(leaf)
			_mast[0].add_child(leaf)
	_sill.mesh = _hatches[task][0]
	_well.set_shader_parameter(&"socket_size",Vector2(size.z,size.w))
	for leaf in _leaves:
		leaf.mesh = _hatches[task][1]


static func _rim(m: Parts, w: float, d: float) -> void:
	var flat := Basis(Vector3.RIGHT,-PI*0.5)
	# Black throat above the existing non-slip tread. The nested inner
	# steps catch a sliver of light around the returning sole plate.
	m.box(Vector3.ZERO,Vector3(2*w+0.095,2*d+0.087,0.010),BOOT,Parts.RUBBER,0.023,flat)
	m.box(Vector3.UP*0.005,Vector3(2*w,2*d,0.003),BOOT,Parts.DISPLAY,0,flat)
	for s: float in [-1.0,1.0]:
		var rail := Vector3(0,0.012,s*(d+0.019))
		m.box(rail,Vector3(w*2.0+0.064,0.035,0.019),CASE,Parts.STEEL,0.009,flat)
		m.box(rail+Vector3.UP*0.010,Vector3(2*w-0.081,0.022,0.002),BOOT,Parts.RUBBER,0.005,flat)
		m.box(rail+Vector3.UP*0.012,Vector3(2*w-0.11,0.007,0.003),STEEL,Parts.STEEL,0.002,flat)
		var cheek := Vector3(s*(w+0.02),0.011,0)
		m.box(cheek,Vector3(0.036,2*d,0.021),Color("626b72"),Parts.PAINT,0.006,flat)
		m.box(cheek+Vector3.UP*0.011,Vector3(0.024,1.23*d,0.003),LOCK,Parts.HAZARD,0.001,flat)
		for e: float in [-1.0,1.0]:
			var pin := rail+Vector3(e*(w+0.006),0.009,0)
			m.pipe(pin,pin+Vector3.UP*0.003,0.013,BOOT,Parts.RUBBER,12,true)
			m.pipe(pin,pin+Vector3.UP*0.006,0.009,STEEL,Parts.STEEL,6,true)
			m.box(pin+Vector3.UP*0.006,Vector3(0.011,0.002,0.001),BOOT,Parts.RUBBER,0.0,flat)
			var pad := cheek+Vector3(0,0.011,e*d*0.82)
			m.box(pad,Vector3(0.026,0.046,0.003),BOOT,Parts.RUBBER,0.003,flat)
			m.box(pad+Vector3.UP*0.002,Vector3(0.011,0.03,0.003),Color("e68131"),Parts.LIGHT,0.001,flat)


static func _shutter(m: Parts, span: float, d: float) -> void:
	var flat := Basis(Vector3.RIGHT,-PI*0.5)
	m.box(Vector3.ZERO,Vector3(span-0.004,2*d-0.007,0.012),Color("586268"),Parts.PAINT,0.006,flat)
	m.box(Vector3.UP*0.006,Vector3(span-0.029,2*d-0.063,0.003),BOOT,Parts.TREAD,0.012,flat)
	for s: float in [-1.0,1.0]:
		var edge := Vector3(s*(span*0.5-0.006),0,0)
		m.box(edge,Vector3(0.011,2*d-0.01,0.014),BOOT,Parts.RUBBER,0.003,flat)
		for e: float in [-1.0,1.0]:
			var pin := edge + Vector3(0,0,d*e*0.73)
			m.pipe(pin-Vector3.BACK*0.026,pin+Vector3.BACK*0.026,0.008,STEEL,Parts.STEEL,12,true)
		var lug := Vector3(0,0,s*(d-0.015))
		m.box(lug+Vector3.UP*0.006,Vector3(span-0.046,0.011,0.003),LOCK,Parts.PAINT,0.001,flat)
		m.box(lug-Vector3.UP*0.006,Vector3(span-0.029,0.012,0.005),STEEL,Parts.STEEL,0.002,flat)


func _open_hatch(travel: float) -> void:
	var well: Vector4 = SOCKETS[_kind]
	# The deck is continuous under the doors. Expose the well from the
	# centre seam as the two folds lift, keeping each blade rigid and
	# the hinge pins at the full width of the opening.
	var stroke := smoothstep(0.0,0.195 if _kind == "brace_joint" else 0.245,travel)
	var angle := 1.475*stroke
	var pivot := Vector3(well.x,FOOT.y+0.006,well.y)
	_sill.position = pivot
	_sill.scale.x = maxf(0.001,stroke)
	_sill.visible = stroke > 0.005
	var link := well.z*0.5
	var height := 0.019 + link*0.5*sin(angle) - 0.058*(1.0-stroke)
	for i in 4:
		var s := -1.0 if i<2 else 1.0
		var x := well.z-link*cos(angle)*(0.5 if i%2==0 else 1.5)
		var rot := Basis(Vector3.BACK,angle*s*(-1.0 if i%2==0 else 1.0))
		_leaves[i].transform = Transform3D(rot,pivot+Vector3(s*x,height,0))


# Leave a visible shoulder on each sleeve at full retraction. The head
# and both grip targets travel together. The sole plate never moves.
func _raise_head(deck: Transform3D, head: Transform3D, travel: float, jack := 0.0) -> Transform3D:
	# The nested fixture is still almost a metre tall at zero stroke.
	# Bring it out of its deck socket before the gloves engage. The
	# material moves only exposed vertices, leaving the foot planted.
	_open_hatch(travel)
	var stroke := (_pitch-0.025)*(STAGES-1)
	var extension: float
	var drop: float
	if _kind == "brace_joint":
		# The collars start extending once the shoe clears the well.
		# Split the travel with the socket until the sole seats.
		extension = clampf((jack-0.35)/(JACK_STOWED+stroke-0.35),0.0,1.0)
		drop = maxf(0.0,JACK_STOWED+stroke*extension-jack)
	else:
		# The gauge drive already eases in and out with the test probe.
		# Account for its early stroke below the hatch before it clears.
		var height := 0.69 if _kind == "seal" else 0.584
		extension = travel if _kind == "repair" else smoothstep(0.19,1.0,travel)
		drop = (height+stroke*extension)*(1.0-smoothstep(0.208,0.60,travel))
	var overlap := (_pitch - 0.025)*(1.0-extension)
	_well.set_shader_parameter(&"socket_depth",drop)
	var socket := Vector2.ZERO
	if drop > 0.0 and is_inside_tree() and get_parent_node_3d():
		var foot := get_parent_node_3d().global_transform * deck * FOOT
		socket = Vector2(foot.z,drop)
	_socket.set_shader_parameter(&"fixture_socket",socket)
	if _kind == "seal":
		_surface.set_shader_parameter(&"fixture_socket",socket)
	var seat := deck.translated_local(Vector3.DOWN*(STAGES-1)*overlap)
	transform = seat * head
	var upright := head.affine_inverse()
	for i in STAGES:
		_mast[i].transform = upright.translated_local(Vector3.UP*(STAGES-1-i)*overlap)
	return seat


static func stroke(t: float, a: float, b: float, c: float, d: float) -> float:
	return smoothstep(a,b,t) - smoothstep(c,d,t)


# The head telescopes out of the deck. Only the sprung socket follows the
# applied load. Keep the gauge spindle fixed to the manifold casting.
func test_station(deck: Transform3D, deploy: float, compression: float, pressure: float) -> void:
	if _kind != "repair":
		_equip("repair")
	show()
	_raise_head(deck, Transform3D(Basis.IDENTITY,PORT), deploy)
	_moving.transform = Transform3D(Basis.IDENTITY, Vector3.DOWN * compression)
	port = deck * (PORT + _moving.position)
	_detail.transform = Transform3D(Basis(Vector3.BACK,2.04-3.68*pressure), GAUGE-_moving.position)
	# The repeat scale on the front follows the same line pressure as
	# the needle. Its divisions stay fixed as the bar rises and bleeds.
	_strips[0].visible = pressure > 0.003
	_strips[0].transform = Transform3D(Basis.from_scale(Vector3(maxf(0.003,pressure),1,1)),Vector3(-0.037,-0.159,0.107))


func _manifold(shell: Parts, socket: Parts, needle: Parts) -> void:
	shell.box(Vector3(0.017,-0.156,0),Vector3(0.584,0.153,0.178),Color("516876"),Parts.PAINT,0.026)
	shell.box(Vector3(0.017,-0.154,0.089),Vector3(0.54,0.111,0.018),BOOT,Parts.RUBBER,0.014)
	shell.box(Vector3(0.078,-0.154,0.099),Vector3(0.334,0.093,0.008),CASE,Parts.PAINT,0.01)
	shell.box(Vector3(0.078,-0.154,0.104),Vector3(0.256,0.063,0.006),BOOT,Parts.RUBBER,0.003)
	var level := Parts.new()
	level.box(Vector3(0.115,0,0.001),Vector3(0.23,0.025,0.002),Color("50ccaf"),Parts.LIGHT)
	_level = level.build()
	for i in 11:
		var tick := Vector3(-0.037+0.023*i,-0.137,0.108)
		shell.box(tick,Vector3(0.006,0.01,0.002),LOCK if i>8 else PALE,Parts.PAINT)
		shell.box(tick+Vector3(0,-0.022,0.002),Vector3(0.004,0.029,0.002),BOOT,Parts.RUBBER)
	for side: float in [-1.0,1.0]:
		var end := Vector3(0.017+side*0.274,-0.149,0)
		shell.box(end,Vector3(0.042,0.19,0.21),STEEL,Parts.STEEL,0.013)
		shell.box(end+Vector3.BACK*0.101,Vector3(0.026,0.12,0.015),LOCK,Parts.PAINT)
		for h: float in [-1.0,1.0]:
			var stud := Vector3(0.078+side*0.148,-0.154+h*0.028,0.102)
			shell.pipe(stud, stud+Vector3.BACK*0.004,0.009,BOOT,Parts.RUBBER,12,true)
			shell.pipe(stud, stud+Vector3.BACK*0.005,0.006,STEEL,Parts.STEEL,6,true)
			var bolt := end + Vector3(0,h*0.071,0.1)
			shell.pipe(bolt,bolt+Vector3.BACK*0.011,0.01,BOOT,Parts.STEEL,6,true)
	# A polished piston sinks into a fixed gland. The orange locking ears
	# travel with its black sealing face, revealing the stroke of the ram.
	shell.pipe(Vector3.DOWN*0.09,Vector3.DOWN*0.057,0.089,STEEL,Parts.STEEL,64,true)
	shell.pipe(Vector3.DOWN*0.057,Vector3.DOWN*0.052,0.057,BOOT,Parts.RUBBER,48,true)
	# The cap screws lie outside the maximum sweep of the sliding ring.
	for i in 8:
		var p := Basis(Vector3.UP,TAU*(i+0.5)/8.0) * Vector3(0.077,-0.057,0)
		shell.pipe(p,p+Vector3.UP*0.002,0.007,BOOT,Parts.RUBBER,16,true)
		shell.pipe(p,p+Vector3.UP*0.006,0.0055,STEEL,Parts.STEEL,6,true)
		shell.pipe(p,p+Vector3.UP*0.0064,0.0027,BOOT,Parts.STEEL,6,true)
	socket.pipe(Vector3.DOWN*0.074,Vector3.DOWN*0.011,0.047,PALE,Parts.STEEL,48)
	socket.pipe(Vector3.DOWN*0.018,Vector3.DOWN*0.003,0.065,LOCK,Parts.PAINT,56,true)
	socket.pipe(Vector3.DOWN*0.006,Vector3.ZERO,0.048,BOOT,Parts.RUBBER,48,true)
	for side: float in [-1.0,1.0]:
		var ear := Vector3(0.063*side,-0.004,0)
		socket.box(ear,Vector3(0.023,0.033,0.051),LOCK,Parts.PAINT)
		socket.box(ear+Vector3.BACK*0.026,Vector3(0.013,0.012,0.002),PALE,Parts.STEEL)
	# The dial can be read from the service aisle as well as from above.
	var z := Vector3.BACK
	shell.pipe(GAUGE-z*0.085,GAUGE-z*0.009,0.077,BOOT,Parts.RUBBER,64,true)
	shell.pipe(GAUGE-z*0.018,GAUGE-z*0.006,0.074,STEEL,Parts.STEEL,64,true)
	shell.pipe(GAUGE-z*0.006,GAUGE-z*0.004,0.066,BOOT,Parts.PAINT,64,true)
	for i in 29:
		var rot := Basis(z,2.16-i*4.32/28.0)
		var major := i%4 == 0
		var ink := Color("ff6a31") if i >= 24 else Color("afd8d9")
		shell.box(GAUGE+rot.y*0.053-z*0.003,Vector3(0.004,0.016 if major else 0.007,0.001),ink,Parts.LIGHT,0.0,rot)
	needle.box(Vector3(0,0.019,0),Vector3(0.006,0.068,0.003),Color("ff7739"),Parts.LIGHT,0.002)
	needle.pipe(-z*0.005,z*0.005,0.011,PALE,Parts.STEEL,16,true)


func _grip(frame: Transform3D, at: Vector3, side: float, roll := 0.0) -> Transform3D:
	var palm := frame.basis * Basis(Vector3.RIGHT,-PI*0.5) * Basis(Vector3.UP,-side*PI*0.5)*Basis(Vector3.RIGHT,roll)
	return Transform3D(palm,frame*at - palm*Glove.GRIP - _shift)


# Slide the carrying hand along the outboard rail before swinging the
# case in front of the abdomen. Keep the handle outside the pump jaws.
static func _draw(hip: Vector3, target: Vector3, lift: float) -> Vector3:
	var arc := sin(PI * lift)
	var at := hip.lerp(target, lift)
	at.x -= 0.141 * arc
	at.z += 0.112 * arc
	return at


func present(task: String, elapsed: float, lift: float, id: float, shift: Vector3, oxygen: float, partner: Vector3,
		arm: Transform3D, sleeve_weight: float, opposite: bool) -> Vector3:
	if task != _kind:
		_equip(task)
	show()
	_shift = shift
	contact = ""
	presenting = 0.0
	pressure_on_suit = 0.0
	locked = false
	probe_side = -1.0 if opposite else 1.0
	if opposite:
		shift.x *= -1
		partner.x *= -1
		_shift = shift
	var age := elapsed*(1.0+0.073*sin(id))
	var drift := sin(age*1.73 + id)
	var check := sin(age*2.23 + id*0.8)
	var near := partner.length_squared() > 0.01
	var turn := clampf(atan2(partner.x,partner.z),-1.1,1.1) if near else 0.0
	match task:
		"brace_joint":
			# Two ratchet throws, then a pause to check the jack collar.
			var t := fposmod(age,3.21)
			var full := stroke(t,0.17,0.74,0.82,1.23)
			var short := stroke(t,1.39,1.77,1.84,2.23)
			var short_throw := 0.69 + 0.12*drift
			var load := full + short*short_throw
			if (t >= 0.82 and t < 1.23) or (t >= 1.84 and t < 2.23):
				contact = "brace_ratchet"
			# Brace on the fixed post, then push off the forward boot.
			# Lead the lever with the hips. Let the knees absorb the stop
			# before bringing the weight up behind the returning elbow.
			var set_back := stroke(t,0.0,0.12,0.15,0.37) + 0.61*stroke(t,1.14,1.32,1.37,1.52)
			var drive := stroke(t,0.095,0.61,0.89,1.31) + short_throw*stroke(t,1.31,1.69,1.91,2.32)
			var catch := stroke(t,0.65,0.81,0.83,1.03) + short_throw*stroke(t,1.72,1.83,1.86,2.08)
			var return_arm := stroke(t,0.82,1.04,1.12,1.32) + short_throw*stroke(t,1.84,2.02,2.14,2.34)
			var inspect := stroke(t,2.19,2.64,2.82,3.20)
			_shift += Vector3(0.024+0.021*set_back-0.092*drive+0.018*inspect,
				0.008-0.099*drive-0.022*catch-0.011*inspect,
				-0.008-0.046*drive+0.021*load+0.016*inspect)*lift
			hip_turn = Vector2(0.084*drive-0.047*set_back,0.12*drive-0.044*return_arm)
			transform = Transform3D.IDENTITY
			# Present the handle at waist height. Pause until both hands
			# have closed, then lift to the start of the first throw.
			var lever := load
			var roll_back := return_arm
			if lift < 1.0:
				var raised := smoothstep(0.66,1.0,lift)
				lever = lerpf(0.68,load,raised)
				roll_back *= raised
			_moving.transform = Transform3D(Basis(Vector3.BACK,-0.44+0.91*lever),PIVOT)
			# The wrist rolls around the bar as the elbow tucks in.
			left = _grip(_moving.transform,LEVER,-1.0,-0.71-0.31*lever-0.11*roll_back)
			right = _grip(transform,Vector3(0.266,0.354,0.402),1.0,-0.69+0.60*drive)
			elbow_l = Vector3(-1.35,0.19-0.81*lever+0.16*roll_back,-0.37+0.23*lever)
			elbow_r = Vector3(1.56,-0.42+0.73*drive,-0.3)
			shoulder_l = Vector2(0.036-0.055*load-0.009*catch+0.022*return_arm,0.033-0.044*drive)
			shoulder_r = Vector2(-0.014+0.047*drive,0.013+0.028*drive-0.018*return_arm)
			attitude = Vector3(-0.082+0.193*load+0.043*catch-0.04*set_back,
				0.14-0.24*load+0.12*return_arm+0.07*inspect, -0.051+0.206*drive+0.044*catch)
			look = Vector2(-0.14-0.116*set_back+0.62*inspect,0.14+0.098*drive-0.083*return_arm-0.07*inspect)
		"seal":
			# Pressure pass, lift the roller clear, reset on the next track.
			var t := fposmod(age,1.98)
			var x := 0.193-0.293*stroke(t,0.09,1.05,1.24,1.85)
			var h := 0.085*stroke(t,1.08,1.31,1.74,1.98)
			var track := -0.041*cos(PI*(floorf(age/1.98)+smoothstep(1.26,1.79,t)))
			if t >= 0.09 and t < 1.05:
				contact = "seal_roller"
			var press := stroke(t,0.0,0.28,1.04,1.36)
			var across := stroke(t,0.04,0.94,1.27,1.88)
			_shift += Vector3(0.028-0.068*across,-0.032*press,0.023*press)*lift
			transform = Transform3D(Basis(Vector3.RIGHT,0.18),Vector3(-0.003,0.112,0.536))
			_moving.transform = Transform3D(Basis.IDENTITY,Vector3(x,h+RADIUS,track))
			_detail.basis = Basis(Vector3.BACK,(0.193-x)/RADIUS)
			# The first pass bonds the far half, the second the near one.
			# Retracing the surface with the roller lifted leaves it bonded.
			var pass_index := floori(age/1.98)
			var front := x if t < 1.05 else -0.1
			var tracks := Vector2(front if pass_index == 0 else -0.1,
				0.21 if pass_index == 0 else (front if pass_index == 1 else -0.1))
			_surface.set_shader_parameter(&"bonded_to",tracks)
			_surface.set_shader_parameter(&"roller",_moving.position)
			# Pressure-sensitive tracer yarns mark each pass. The
			# roller masks the leading edge while the resin is wet.
			for i in 2:
				var length := 0.193-tracks[i]
				_strips[i].visible = length > 0.001
				var size := Vector3(maxf(0.001,length)/0.293,1,1)
				_strips[i].transform = Transform3D(Basis.from_scale(size),Vector3(0.193,0,0.082*i-0.041))
			left = _grip(transform,HANDLE,-1.0,-0.27)
			right = _grip(transform*_moving.transform,Vector3.UP*0.108,1.0,-0.86-0.37*across)
			shoulder_l = Vector2(0.018*press,0.024-0.025*across)
			shoulder_r = Vector2(0.18*h-0.021*press,0.012+0.034*across)
			attitude = Vector3(0.082+0.092*press-0.45*h,0.091-0.24*across,-0.087*press+0.041*across)
			look = Vector2(0.24-0.44*across,0.21-h)
		"triage":
			# Read the linked suit, rock the selector, glance up at the crew.
			var t := fposmod(age,3.36)
			var press := stroke(t,0.37,0.64,0.76,1.06) + stroke(t,1.21,1.43,1.54,1.82)
			var scan := stroke(t,1.88,2.46,2.89,3.36)
			pointing = 1.0 - 0.72 * scan
			if press > 0.975:
				contact = "slate_click"
			var at := _draw(Vector3(-0.23,0.047,-0.1),Vector3(-0.065+0.012*drift,0.258+0.018*check,0.507),lift)
			# Lower the slate and turn to the actual suit during the
			# reading interval. The selector is still linked at both taps.
			if near:
				at += Vector3(turn*0.049,-0.076,-0.024)*scan
			var rot := Basis(Vector3.UP,1.52*(1.0-lift)+0.14*check*lift+turn*0.19*scan)*Basis(Vector3.RIGHT,0.23*lift-0.13*scan)
			transform = Transform3D(rot,at + shift)
			_moving.transform = Transform3D(Basis.IDENTITY,KEY-Vector3.UP*0.004*press)
			# The exposed strip repeats the linked crew member's air reserve.
			_detail.transform = Transform3D(Basis.from_scale(Vector3(clampf(oxygen,0.01,1.0),1,1)),
				Vector3(0.036,0.033,0.035)-_moving.position)
			left = _grip(transform,GRIP_L,-1.0,-0.19)
			var palm := rot*Basis(Vector3.UP,-0.67)*Basis(Vector3.RIGHT,-1.32)*Basis(Vector3.UP,-PI*0.5)
			var hover := Vector3(0.038+0.04*scan,0.067+0.022*scan,-0.017)*(1.0-press)
			var pad := transform*(_moving.position+Vector3.UP*0.007+hover)
			right = Transform3D(palm,pad - palm*Glove.PROBE - shift)
			shoulder_l = Vector2(0.01-0.025*scan,0.017)
			shoulder_r = Vector2(0.012-0.024*press,0.014+0.014*press)
			attitude = Vector3(-0.116-0.054*scan,0.057*check,0.027*press)
			look = Vector2(-0.14+scan*(0.46+0.07*drift),0.31-0.374*scan)
			if near:
				# Lead the arm with the eyes as the selector springs back.
				var glance := stroke(t,1.62,2.15,2.8,3.32)
				attitude.y += turn*0.22*scan
				look = look.lerp(Vector2(turn*0.92,0.155-partner.y*0.48),glance)
			# Once the second tap clears, bring the palm up over the
			# shoulder shell. The thumb stays outside the neck seal.
			var digits := Vector3(0.8,0,0.6)
			var bearing := arm.basis * Basis(digits.cross(Vector3.UP),-digits,Vector3.DOWN)
			var wrist := arm*Vector3(-0.037,0.115,0.007) + bearing.y*0.062
			# Estimate reach from the loaded shoulder. If the patient is
			# too far away or too low, leave the hand near the selector.
			var distance := wrist.distance_to(Vector3(0.32,0.387,0.046))
			var available := smoothstep(0.0,1.0,sleeve_weight) * smoothstep(0.24,0.31,distance)
			available *= 1.0-smoothstep(0.511,0.636,distance)
			available *= smoothstep(0.245,0.33,wrist.y)
			available *= smoothstep(-0.04,0.09,arm.origin.z)
			var extend := stroke(t,1.71,2.34,2.91,3.36)
			presenting = available * lift * extend
			if presenting > 0.0:
				var load := stroke(t,2.33,2.55,2.69,2.94)
				pressure_on_suit = load * smoothstep(0.95,1.0,presenting)
				if pressure_on_suit > 0.0 and t < 2.51:
					contact = "glove_rub"
				pointing *= 1.0-smoothstep(0.04,0.51,presenting)
				_shift += Vector3(0.061,-0.017,0.019)*presenting
				attitude += Vector3(0.052,0.102,-0.104-0.037*load)*presenting
				shoulder_r += Vector2(0.028-0.015*load,0.035)*presenting
				wrist -= arm.basis.y*0.004*pressure_on_suit
				right = right.interpolate_with(Transform3D(bearing,wrist-shift),presenting)
				right.origin += Vector3(0.0,0.137,0.034)*sin(PI*presenting)
				left.origin += shift-_shift
				right.origin += shift-_shift
		"patch_suit", "transfer":
			var t := fposmod(age,2.95)
			_throw = stroke(t,0.24,0.95,2.12,2.73)
			shoulder_l = Vector2(-0.008+0.024*_throw,0.024)
			shoulder_r = Vector2(0.01-0.022*_throw,0.032+0.009*_throw)
			attitude = Vector3(-0.085+0.075*_throw,0.143-0.112*_throw,0.035-0.085*_throw-0.023*check)
			look = Vector2(-0.14+0.052*drift,0.28-0.046*_throw)
			if task == "patch_suit":
				_unroll = lift
				_surface.set_shader_parameter(&"cuff_travel",_unroll)
				# The index finger finds the end of the bail just before the
				# other three fingers take the load, then eases off first.
				pointing = 0.42*stroke(t,0.04,0.29,0.42,0.72) + 0.48*stroke(t,1.83,2.12,2.23,2.76)
				extension = stroke(t,0.59,0.94,1.07,1.68)
				if _throw >= 0.975:
					contact = "cuff_press"
				elif t >= 2.45 and t < 2.63:
					contact = "glove_rub"
				var twist := 0.16*drift-0.21*_throw
				var palm := Basis(Vector3.BACK,1.77+twist)*Basis(Vector3.UP,PI-0.32)
				left = Transform3D(palm,Vector3(0.021+0.019*check,0.264+0.078*_throw,0.373+0.017*drift))
			else:
				# The carrying hand keeps the applicator. Its split collar is
				# a consumable, so only the first complete stroke delivers it.
				if age < _last_age:
					_reset_patch()
				_last_age = age
				if not _spent and _collar == null:
					_load_collar()
				if not _spent:
					_cycle_start = age - t
				var phase := age - _cycle_start
				var offer := stroke(phase,0.34,1.13,1.93,2.68)
				var collar := Basis(Vector3.UP,1.52*(1.0-lift))*Basis(Vector3.BACK,PI*0.5+0.13*drift)
				var at := _draw(Vector3(-0.287,0.052,-0.109),Vector3(-0.064,0.254+0.027*check,0.417),lift)
				var available := 0.0
				if near:
					var sleeve_at := arm*(Vector3.DOWN*BAND)
					available = smoothstep(0.0,1.0,sleeve_weight)
					available *= smoothstep(0.39,0.46,sleeve_at.x)*(1.0-smoothstep(0.757,0.83,sleeve_at.x))
					available *= 1.0 - smoothstep(0.145,0.25,absf(sleeve_at.z-0.22))
					available *= 1.0 - smoothstep(0.084,0.178,absf(partner.y))
					presenting = lift*offer*available
					look = look.lerp(Vector2(turn*0.84,0.34-0.5*partner.y),stroke(phase,0.06,0.8,2.28,2.94))
					# The open jaws straddle the arm before the lever can
					# close. Both handles travel with the die until release.
					# The free hanging arm has room for a diagonal approach.
					# On the braced side stay closer to the elbow plane.
					var roll := 0.17 if opposite else 0.46
					var bearing := arm.basis*Basis(Vector3.UP,roll)*Basis(Vector3.BACK,PI*0.5)
					var target := sleeve_at-bearing*DIE
					at = at.lerp(target-shift,presenting)
					collar = collar.slerp(bearing,presenting)
					_shift += Vector3(0.048,-0.019,0.032)*presenting
					attitude.x -= 0.134*presenting
					attitude.y += (0.21+0.12*turn)*presenting
					attitude.z -= 0.13*presenting
					shoulder_l.y += 0.04*presenting
					shoulder_r.y -= 0.021*presenting
				_throw = stroke(phase,1.12,1.61,1.87,2.42)
				pressure_on_suit = smoothstep(0.97,1.0,presenting)*(
					0.53*stroke(phase,1.08,1.23,1.30,1.52)+stroke(phase,1.34,1.61,1.77,2.03))
				pointing = 0.54*stroke(phase,0.0,0.08,0.28,0.55)+0.38*stroke(phase,1.91,2.17,2.33,2.6)
				contact = ""
				if _collar != null:
					var spread := smoothstep(0.06,0.42,phase)*(1.0-smoothstep(2.27,2.9,phase))
					_hinge(spread*(1.0-_throw)*available)
					locked = presenting > 0.999 and _throw >= 1.0
					if locked:
						contact = "cuff_press"
					elif presenting > 0.99 and phase < 1.25:
						contact = "glove_rub"
				transform = Transform3D(collar,at+shift)
				left = _grip(transform.rotated_local(Vector3.BACK,-PI*0.5),Vector3.LEFT*0.157,-1.0,-0.58-0.34*presenting)
				_latch()
	if opposite:
		# Mirror the instrument and exchange hands. The second reflection
		# keeps both wrist frames proper rotations for the arm solver.
		var mirror := Transform3D(Basis.FLIP_X, Vector3.ZERO)
		transform = mirror * transform
		var grip := left
		left = mirror * right * mirror
		right = mirror * grip * mirror
		var socket := shoulder_l
		shoulder_l = shoulder_r
		shoulder_r = socket
		_shift.x *= -1
		look.x *= -1
		attitude.y *= -1
		attitude.z *= -1
	return _shift


static func _feed(u: float) -> float:
	const RAMP := 0.13
	if u < RAMP:
		return u*u/(2.0*RAMP*(1.0-RAMP))
	if u > 1.0-RAMP:
		return 1.0-(1.0-u)*(1.0-u)/(2.0*RAMP*(1.0-RAMP))
	return (u-0.5*RAMP)/(1.0-RAMP)


## Extend the mast, unfold the lever, then fit the upper shoe.
func deploy(deck: Transform3D, travel: float) -> void:
	var jack := 0.0
	if _kind == "brace_joint":
		# One hydraulic feed. Clear the well, lift the pump to waist
		# height, then extend the rods. A short acceleration ramp at
		# either end keeps the shoe from slamming into its stops.
		var u := clampf((travel-0.155)/0.845,0.0,1.0)
		var seated := JACK_STOWED+(_pitch-0.025)*(STAGES-1)
		jack = _feed(u)*(seated+OUTER_STROKE+INNER_STROKE)
		var first := clampf(seated+OUTER_STROKE-jack,0.0,OUTER_STROKE)
		var second := clampf(seated+OUTER_STROKE+INNER_STROKE-jack,0.0,INNER_STROKE)
		_ram[0].position.y = -first
		_ram[1].position.y = -first-second
		# The mast cams the grip out as it rises. Keep the hands aimed
		# at the pickup stop above the socket during this part of the lift.
		if travel < 0.64:
			var angle := _moving.rotation.z
			_moving.basis = Basis(Vector3.BACK,lerpf(1.32,angle,smoothstep(0.445,0.64,travel)))
	var seat := _raise_head(deck,transform,travel,jack)
	var target := deck if _kind == "brace_joint" else seat
	var grips := target.translated_local(_shift).translated(-_shift)
	left = grips * left
	right = grips * right


# Bind the wrap to the solved sleeve. The second wrist then follows the
# over-centre buckle, including during the low-gravity inspection roll.
func sleeve(wrist: Vector3, fore: Basis) -> void:
	var normal := Vector3(0,-0.27,1).slide(fore.y).normalized()
	transform = Transform3D(Basis(fore.y.cross(normal),fore.y,normal),wrist + _shift + fore.y*0.128)
	_latch()


func _latch() -> void:
	# Stow the lever flat under the wrist lip. The bail swings clear of the
	# sleeve before the fingers take its weight. A hand-carried collar
	# stays fully extended from the instant it leaves the hip.
	var open := _unroll if _kind == "patch_suit" else 1.0
	var rise := smoothstep(0.0,0.22,open)
	var hinge := Vector3(0,lerpf(-0.0866,CLASP.y,open),lerpf(0.012,CLASP.z,rise))
	var angle := lerpf(-0.63,1.06*(1.0-_throw),smoothstep(0.16,0.97,open))
	var lever := Basis(Vector3.RIGHT,angle)
	lever.x *= lerpf(0.73,1.0,rise)
	# The two folding side struts extend only after the hinge clears the
	# seal, so the centre of the grip never sweeps through the wrist dial.
	var span := lerpf(0.22,1.0,smoothstep(0.12,0.65,open))
	lever.y *= span
	lever.z *= span
	_moving.transform = Transform3D(lever,hinge)
	var palm := basis * Basis(Vector3.RIGHT,PI+0.87-(0.28*_throw if _kind == "patch_suit" else 0.0))
	right = Transform3D(palm,transform*(_moving.transform*BAIL) - palm*Glove.GRIP - _shift)


static func _handle(m: Parts, at: Vector3) -> void:
	m.pipe(at-Vector3.UP*0.067,at+Vector3.UP*0.067,0.016,BOOT,Parts.TREAD,16)
	for side: float in [-1.0,1.0]:
		var end := at+Vector3.UP*side*0.064
		m.pipe(end,end+Vector3.UP*side*0.012,0.019,STEEL,Parts.STEEL,16)
		m.box(end+Vector3.UP*side*0.013,Vector3(0.031,0.012,0.031),CASE,Parts.PAINT,0.008)


static func _jack(m: Parts, arm: Parts) -> void:
	var center := Vector3(0.366,0,0.529)
	var outer := Parts.new()
	var inner := Parts.new()
	# Stepped wipers surround the rods. The smaller diameters leave room
	# for both sections to nest inside the pump barrel with the shoe down.
	m.pipe(center+Vector3.UP*0.173,center+Vector3.UP*0.451,0.058,CASE,Parts.PAINT,28)
	outer.pipe(center+Vector3.UP*0.404,center+Vector3.UP*1.182,0.045,STEEL,Parts.STEEL,28)
	inner.pipe(center+Vector3.UP*1.113,center+Vector3.UP*1.829,0.033,STEEL,Parts.STEEL,28)
	# Paired witness bands appear above each wiper only at full throw.
	for i in 2:
		var rod := outer if i == 0 else inner
		var end := center+Vector3.UP*(0.485 if i == 0 else 1.215)
		var radius := 0.0454 if i == 0 else 0.0334
		rod.pipe(end,end+Vector3.UP*0.025,radius,LOCK,Parts.PAINT,28)
		rod.pipe(end+Vector3.UP*0.032,end+Vector3.UP*0.039,radius,BOOT,Parts.PAINT,28)
	for i in 2:
		var part := m if i == 0 else outer
		var end := center+Vector3.UP*(0.448 if i == 0 else 1.178)
		var radius := 0.067 if i == 0 else 0.054
		part.pipe(end-Vector3.UP*0.021,end+Vector3.UP*0.013,radius,LOCK,Parts.PAINT,28,true)
		part.pipe(end+Vector3.UP*0.013,end+Vector3.UP*0.019,radius-0.004,STEEL,Parts.STEEL,28,true)
		part.pipe(end+Vector3.UP*0.019,end+Vector3.UP*0.026,radius-0.011,BOOT,Parts.RUBBER,28,true)
	inner.pipe(center+Vector3.UP*1.793,center+Vector3.UP*1.831,0.047,LOCK,Parts.PAINT,24,true)
	inner.box(center+Vector3.UP*1.821,Vector3(0.169,0.041,0.16),STEEL,Parts.STEEL,0.007)
	inner.box(center+Vector3.UP*1.858,Vector3(0.22,0.051,0.18),BOOT,Parts.RUBBER,0.008)
	_jack_parts = [outer.build(),inner.build()]
	m.box(center+Vector3.UP*0.29,Vector3(0.138,0.289,0.143),CASE,Parts.PAINT,0.029)
	m.box(PIVOT+Vector3(0.086,0,0.076),Vector3(0.225,0.142,0.065),BOOT,Parts.RUBBER,0.024)
	m.pipe(PIVOT+Vector3.FORWARD*0.045,PIVOT+Vector3.BACK*0.116,0.046,STEEL,Parts.STEEL,20)
	m.pipe(PIVOT+Vector3.BACK*0.11,PIVOT+Vector3.BACK*0.128,0.024,BOOT,Parts.RUBBER,6)
	m.box(PIVOT+Vector3.BACK*0.128,Vector3(0.032,0.032,0.006),STEEL,Parts.STEEL,0.011)
	var fixed := Vector3(0.266,0.354,0.402)
	_handle(m,fixed)
	for side: float in [-1.0,1.0]:
		var end := fixed + Vector3.UP*0.072*side
		m.pipe(end,end+Vector3(0.1,0,0.129),0.013,CASE,Parts.STEEL)
		arm.box(LEVER+Vector3(0.044,side*0.072,0),Vector3(0.096,0.021,0.034),LOCK,Parts.PAINT)
	arm.box(Vector3(-0.156,0,0),Vector3(0.328,0.045,0.044),CASE,Parts.PAINT,0.01)
	arm.box(Vector3(-0.178,0,0.022),Vector3(0.196,0.019,0.001),BOOT,Parts.RUBBER)
	arm.box(Vector3(-0.31,0,0),Vector3(0.027,0.162,0.041),LOCK,Parts.PAINT)
	_handle(arm,LEVER)


static func _roller(m: Parts, frame: Parts, drum: Parts) -> void:
	# One exposed cassette in the deck, tilted up on its maintenance legs.
	var top := Basis(Vector3.RIGHT,-PI*0.5)
	m.box(Vector3(0,-0.073,0),Vector3(0.651,0.121,0.355),CASE,Parts.PAINT,0.026)
	for side: float in [-1.0,1.0]:
		m.box(Vector3(0,-0.061,side*0.178),Vector3(0.574,0.067,0.008),BOOT,Parts.RUBBER)
		for k in 3:
			var latch := Vector3((k-1)*0.188,-0.044,side*0.185)
			m.box(latch,Vector3(0.064,0.064,0.021),STEEL,Parts.STEEL,0.01)
			m.box(latch+Vector3.BACK*side*0.011,Vector3(0.047,0.048,0.004),BOOT,Parts.RUBBER,0.007)
			m.box(latch+Vector3.BACK*side*0.016,Vector3(0.031,0.033,0.009),CASE,Parts.STEEL,0.004)
			var pin := latch+Vector3(0,-0.016,side*0.019)
			m.pipe(pin-Vector3.RIGHT*0.025,pin+Vector3.RIGHT*0.025,0.005,STEEL,Parts.STEEL,12,true)
		# Recessed side rails, retaining the edges of the backing cloth.
		var rail := Vector3(0.034,-0.009,side*0.126)
		m.box(rail,Vector3(0.453,0.035,0.009),BOOT,Parts.RUBBER,0.008,top)
		m.box(rail+Vector3.UP*0.005,Vector3(0.447,0.028,0.005),CASE,Parts.STEEL,0.005,top)
		for k in 5:
			var fastener := rail+Vector3((k-2)*0.103,0.008,0)
			m.pipe(fastener-Vector3.UP*0.002,fastener,0.009,BOOT,Parts.RUBBER,12,true)
			m.pipe(fastener,fastener+Vector3.UP*0.002,0.006,STEEL,Parts.STEEL,6,true)
			m.pipe(fastener,fastener+Vector3.UP*0.0025,0.003,BOOT,Parts.RUBBER,6,true)
		# Both uprights run all the way up to the grip's top crossbar.
		var leg := Vector3(-0.259,0,side*0.068)
		m.box(leg,Vector3(0.063,0.032,0.062),BOOT,Parts.RUBBER,0.009)
		m.box(leg+Vector3.UP*0.087,Vector3(0.025,0.202,0.022),LOCK,Parts.PAINT)
		m.box(leg+Vector3.UP*0.047,Vector3(0.033,0.074,0.029),CASE,Parts.STEEL,0.006)
	# The roller touches the top of the 4 mm sheet at y = 0. Sink the
	# tread under it so movement cannot expose alternating coplanar faces.
	m.box(Vector3(0.034,-0.012,0),Vector3(0.436,0.016,0.219),BOOT,Parts.TREAD,0.003)
	m.box(Vector3(0.034,-0.002,0),Vector3(0.394,0.182,0.004),PALE,Parts.RUBBER,0.001,top)
	var tape := Parts.new()
	tape.box(Vector3(-0.1465,0.0004,0),Vector3(0.293,0.044,0.0008),Color("1b383e"),Parts.RUBBER,0,top)
	for side: float in [-1.0,1.0]:
		var seam := Vector3(-0.1465,0.001,side*0.016)
		tape.box(seam,Vector3(0.293,0.005,0.0004),Color("7bbdaa"),Parts.PAINT,0,top)
	_bond = tape.build()
	_handle(m,HANDLE)
	m.box(HANDLE+Vector3.UP*0.069,Vector3(0.026,0.022,0.159),LOCK,Parts.PAINT)
	m.box(HANDLE-Vector3.UP*0.078,Vector3(0.026,0.021,0.159),CASE,Parts.STEEL)
	for side: float in [-1.0,1.0]:
		frame.box(Vector3(0,0.091,0.058*side),Vector3(0.023,0.196,0.014),LOCK,Parts.PAINT)
		frame.box(Vector3(0,0.176,0.024*side),Vector3(0.029,0.022,0.07),CASE,Parts.PAINT)
		var axis := Vector3.BACK*side
		var hub := axis*0.049
		frame.pipe(hub,hub+axis*0.018,0.022,CASE,Parts.STEEL,24,true)
		drum.pipe(hub-axis*0.001,hub+axis*0.002,0.03,STEEL,Parts.STEEL,32,true)
		drum.pipe(hub+axis*0.018,hub+axis*0.021,0.015,BOOT,Parts.RUBBER,20,true)
		drum.pipe(hub+axis*0.021,hub+axis*0.023,0.011,STEEL,Parts.STEEL,6,true)
		drum.box(axis*0.072,Vector3(0.016,0.004,0.002),LOCK,Parts.PAINT,0.001)
	_handle(frame,Vector3.UP*0.108)
	drum.pipe(Vector3.FORWARD*0.049,Vector3.BACK*0.049,RADIUS,BOOT,Parts.RUBBER,48)


static func _slate(m: Parts, key: Parts, reserve: Parts) -> void:
	m.box(Vector3.ZERO,Vector3(0.211,0.151,0.046),BOOT,Parts.RUBBER,0.021)
	m.box(Vector3(0,0,0.022),Vector3(0.194,0.136,0.019),PALE,Parts.PAINT,0.013)
	m.box(Vector3(0,0,-0.024),Vector3(0.182,0.123,0.006),BOOT,Parts.DISPLAY,0.006,Basis(Vector3.UP,PI))
	for size in [Vector3(0.026,0.081,0.002),Vector3(0.082,0.026,0.003)]:
		m.box(Vector3(-0.031,0,0.032),size,Color("107674"),Parts.PAINT,0)
	for i in 4:
		m.box(Vector3(0.054,0.033-0.021*i,0.032),Vector3(0.042,0.011,0.004),BOOT,Parts.RUBBER,0.002)
		if i != 0:
			m.box(Vector3(0.054,0.033-0.021*i,0.035),Vector3(0.024,0.004,0.002),CASE,Parts.PAINT,0.001)
	reserve.box(Vector3(0.018,0,0),Vector3(0.036,0.004,0.002),Color("47b2aa"),Parts.LIGHT,0.001)
	for side: float in [-1.0,1.0]:
		m.box(Vector3(-0.114,side*0.069,0),Vector3(0.083,0.024,0.036),CASE,Parts.PAINT)
	_handle(m,GRIP_L)
	m.box(KEY-Vector3.UP*0.009,Vector3(0.061,0.012,0.042),CASE,Parts.PAINT)
	key.box(Vector3.ZERO,Vector3(0.049,0.014,0.034),LOCK,Parts.RUBBER,0.004)


# Revolve the rubber liner, woven band and two folded beads together.
# Closing the profile around the inside of the cuff matters when the
# helper turns the empty collar end-on to check its fit.
static func _web(m: Parts, start := 0.0, sweep := TAU, scale_y := 1.0) -> void:
	var section := [
		[-69,81,BOOT],[-70,85,BOOT],[-70,92,BOOT],[-68,94,BOOT],[-61,94,BOOT],
		[-59,91,STEEL],[-43,91,PALE],[-41,93,LOCK],[-34,93,LOCK],[-32,91,LOCK],
		[32,91,PALE],[34,93,LOCK],[41,93,LOCK],[43,91,LOCK],[59,91,PALE],
		[61,94,STEEL],[68,94,BOOT],[70,92,BOOT],[70,85,BOOT],[69,81,BOOT],[-69,81,BOOT]]
	for j in range(1,section.size()):
		var a: Array = section[j-1]
		var b: Array = section[j]
		for p in [a,b]:
			var points := PackedVector3Array()
			var normals := PackedVector3Array()
			var count := ceili(40.0*sweep/TAU)
			for k in count+1:
				var angle := start+sweep*k/count
				var radial := Vector3(sin(angle),0,cos(angle))
				points.append((radial*p[1]+Vector3.UP*p[0]*scale_y)*0.001)
				normals.append((radial*(b[0]-a[0])+Vector3.UP*(a[1]-b[1])).normalized())
			m.row(points,normals,Color(b[2],WEB),0.0 if p == a else 1.0,p == a)


static func _wrap(m: Parts, clasp: Parts, transfer: bool) -> void:
	if not transfer:
		_web(m)
	else:
		# Cartridge shoe and a pair of guide rails behind the removable
		# web. The empty shoe returns to the helper after the press.
		m.box(Vector3(0,-0.008,0.0),Vector3(0.118,0.158,0.153),CASE,Parts.PAINT,0.018)
		m.box(Vector3(0,-0.096,0),Vector3(0.102,0.056,0.085),LOCK,Parts.PAINT,0.009)
		m.box(Vector3(0,-0.121,0),Vector3(0.094,0.019,0.080),BOOT,Parts.RUBBER)
		for side: float in [-1.0,1.0]:
			m.box(Vector3(0.056*side,-0.015,0),Vector3(0.016,0.139,0.126),PALE,Parts.PAINT)
			m.box(Vector3(0.060*side,-0.015,0),Vector3(0.011,0.112,0.083),BOOT,Parts.RUBBER)
		var grip := Vector3.UP*0.157
		m.pipe(grip-Vector3.RIGHT*0.073,grip+Vector3.RIGHT*0.073,0.016,BOOT,Parts.TREAD,20)
		for side: float in [-1.0,1.0]:
			m.box(Vector3(side*0.068,0.111,0),Vector3(0.021,0.116,0.038),CASE,Parts.PAINT)
			m.box(Vector3(side*0.080,0.073,0),Vector3(0.027,0.043,0.042),BOOT,Parts.RUBBER,0.006)
			var end := grip + Vector3.RIGHT*side*0.078
			m.pipe(end,end+Vector3.RIGHT*side*0.004,0.013,STEEL,Parts.STEEL,16,true)
	m.box(Vector3(0,0,0.091),Vector3(0.126,0.113,0.024),BOOT,Parts.RUBBER,0.012)
	m.box(Vector3(0,0.009,0.104),Vector3(0.112,0.082,0.009),CASE,Parts.STEEL,0.008)
	# A spring-loaded keeper bridge sits over the sliding tongue.
	m.box(Vector3(0,0.008,0.109),Vector3(0.074,0.074,0.006),BOOT,Parts.RUBBER,0.004)
	m.box(Vector3(0,0.002,0.113),Vector3(0.054,0.064,0.004),STEEL,Parts.STEEL,0.003)
	m.box(Vector3(0,0.019,0.116),Vector3(0.081,0.022,0.008),LOCK,Parts.PAINT,0.004)
	for i in 3:
		m.box(Vector3(0,-0.004-i*0.009,0.115),Vector3(0.043,0.0035,0.003),BOOT,Parts.RUBBER,0.001)
	for side: float in [-1.0,1.0]:
		for y: float in [-0.019,0.036]:
			var pin := Vector3(side*0.046,y,0.108)
			m.pipe(pin,pin+Vector3.BACK*0.003,0.005,BOOT,Parts.RUBBER,12,true)
			m.pipe(pin,pin+Vector3.BACK*0.004,0.003,STEEL,Parts.STEEL,6,true)
		var end := BAIL + Vector3.RIGHT*0.065*side
		var axis := Vector3.RIGHT*side
		clasp.pipe(axis*0.065,end,0.009,STEEL,Parts.STEEL,14)
		clasp.pipe(axis*0.078,axis*0.082,0.015,CASE,Parts.STEEL,16,true)
		clasp.pipe(axis*0.082,axis*0.084,0.007,STEEL,Parts.STEEL,6,true)
		clasp.pipe(end-axis*0.009,end+axis*0.011,0.017,CASE,Parts.STEEL,16,true)
		m.box(CLASP + Vector3.RIGHT*side*0.064,Vector3(0.022,0.039,0.058),CASE,Parts.PAINT)
	clasp.pipe(Vector3.LEFT*0.08,Vector3.RIGHT*0.08,0.013,STEEL,Parts.STEEL)
	clasp.pipe(BAIL-Vector3.RIGHT*0.071,BAIL+Vector3.RIGHT*0.071,0.016,LOCK,Parts.TREAD,24)


# A three-piece band can close around a sleeve without passing through
# the hand. Each leaf rolls about a pin on the central saddle.
func _load_collar() -> void:
	if _jaws.is_empty():
		for side: float in [0.0,-1.0,1.0]:
			var m := Parts.new()
			var start := -PI*0.5+(side-0.5)*ARC
			_web(m,start,ARC,0.78)
			if side == 0.0:
				for s: float in [-1.0,1.0]:
					var pin := Basis(Vector3.UP,-PI*0.5+s*ARC*0.5).z*0.093
					m.pipe(pin-Vector3.UP*0.055,pin+Vector3.UP*0.055,0.009,STEEL,Parts.STEEL,12,true)
			else:
				var rot := Basis(Vector3.UP,-PI*0.5+side*ARC*0.75)
				m.box(rot.z*0.093,Vector3(0.076,0.059,0.015),BOOT,Parts.RUBBER,0.008,rot)
				m.box(rot.z*0.101,Vector3(0.066,0.045,0.008),LOCK,Parts.PAINT,0.005,rot)
				m.box(rot.z*0.105,Vector3(0.054,0.023,0.004),BOOT,Parts.RUBBER,0.002,rot)
				_jaws.append(m.build())
				m.box(rot.z*0.108,Vector3(0.044,0.013,0.003),Color("5ae8ca"),Parts.LIGHT,0.001,rot)
			_jaws.append(m.build())
	_collar = ArmPatch.new()
	_collar.mesh = _jaws[0]
	_collar.material_override = _finish
	add_child(_collar)
	_collar.transform = Transform3D(Basis(Vector3.BACK,-PI*0.5),DIE)
	for i in [1,3]:
		var wing := MeshInstance3D.new()
		wing.mesh = _jaws[i]
		wing.material_override = _finish
		_collar.add_child(wing)


func _hinge(spread: float) -> void:
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var pin := Basis(Vector3.UP,-PI*0.5+side*ARC*0.5).z*0.093
		var rot := Basis(Vector3.UP,-side*1.34*spread)
		var wing := _collar.get_child(i) as MeshInstance3D
		wing.transform = Transform3D(rot,pin-rot*pin)
