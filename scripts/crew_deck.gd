extends MeshInstance3D
## The near side of one open flight-deck bay in F6. Coordinates below
## are metres from deck level, with the removable bulkhead facing +Z.
const Parts := preload("res://scripts/close_mesh.gd")
const DECK := Basis(Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT)
const INK := Color("111820")
const SEAL := Color("080c12")
const FACE := Color("485261")
const EDGE := Color("88939e")
const SKIN := Color("a3a9a8")
const COOL := Color("ceeaff")
const WARM := Color("ffa250")
static var _room: ArrayMesh
static var _shaft: ArrayMesh
static var _stand: ArrayMesh
var _origin_x := INF
var _finish: ShaderMaterial
var _mount := MeshInstance3D.new()


func _init(trim: Color) -> void:
	if _room == null:
		var room := Parts.new()
		for i in range(-5, 6):
			_bay(room, i)
		for side: float in [-1.0,1.0]:
			_end_wall(room, side)
		_room = room.build()
		var lift := Parts.new()
		for i in range(-4, 5):
			_lift(lift, i)
		_shaft = lift.build()
		var pedestal := Parts.new()
		_pedestal(pedestal)
		_stand = pedestal.build()
	mesh = _room
	_finish = Parts.finish(trim)
	material_override = _finish
	_mount.mesh = _stand
	_mount.material_override = _finish
	add_child(_mount)


## The fourth wall is installed only for the lighting bake.
static func reflected_wall() -> ArrayMesh:
	var m := Parts.new()
	for i in range(-4,5):
		var x := i*1.32
		m.box(Vector3(x,1.4,-3.42),Vector3(1.29,2.8,0.34),INK,Parts.PAINT,0.08)
		m.box(Vector3(x,1.43,-3.21),Vector3(1.18,0.84,0.094),SEAL,Parts.DISPLAY,0.034)
		m.box(Vector3(x,2.14,-3.19),Vector3(1.11,0.051,0.14),COOL,Parts.LIGHT,0.01)
		m.box(Vector3(x,0.47,-3.19),Vector3(0.64,0.051,0.14),WARM,Parts.LIGHT,0.01)
		m.box(Vector3(x,0.866,-3.04),Vector3(1.18,0.08,0.54),EDGE,Parts.STEEL,0.026)
	return m.build()


func station(p: Vector3, seated: bool, pressure: float, climbing: bool) -> void:
	# Floor cassettes and equipment repeat at 1.32 and 6.4 m respectively.
	# Rebase on a whole repeat so the crew can pass down a long corridor.
	mesh = _shaft if climbing else _room
	# Allow for short crossings of a cell boundary without shifting the
	# rear wall halfway through a stride.
	if absf(_origin_x - p.x) > 2.46 or seated or climbing:
		_origin_x = snappedf(p.x, 2.64)
	var origin := Vector3(_origin_x, snappedf(p.y, 6.4), p.z + 0.94)
	if climbing:
		origin = Vector3(p.x, p.y, snappedf(p.z, 2.9))
	transform = Transform3D(DECK, origin)
	_mount.visible = seated
	_mount.position = DECK.inverse() * (p - position) - Vector3.UP * 0.94
	_finish.set_shader_parameter(&"pressure", pressure)


static func _lift(m: Parts, index: int) -> void:
	var y := index * 2.9
	m.box(Vector3(0,y,-1.03), Vector3(3.4,2.9,0.16), FACE, Parts.PAINT, 0)
	m.box(Vector3(0,y,-0.89), Vector3(1.33,2.43,0.141), INK, Parts.GRILLE, 0.12)
	for side: float in [-1.0,1.0]:
		m.box(Vector3(side*1.68,y,0),Vector3(0.125,2.9,2.14),FACE,Parts.STEEL,0)
		m.box(Vector3(side*1.62,y+1.25,0),Vector3(0.195,0.4,2.2),EDGE,Parts.PAINT,0.048)
		m.box(Vector3(side*1.25,y,-0.92),Vector3(0.171,2.58,0.18),INK,Parts.RUBBER)
		m.box(Vector3(side*1.25,y,-0.823),Vector3(0.071,1.88,0.032),COOL,Parts.LIGHT)
		m.pipe(Vector3(side*0.36,y-1.45,-0.51), Vector3(side*0.36,y+1.45,-0.51), 0.032, WARM, Parts.TRIM)
	for j in 10:
		var at := Vector3(0,y-1.45+j*0.29,-0.51)
		m.pipe(at-Vector3.RIGHT*0.36, at+Vector3.RIGHT*0.36, 0.024, EDGE)


static func _end_wall(m: Parts, side: float) -> void:
	var rot := Basis(Vector3.UP, -side*PI*0.5)
	var p := Vector3(side*8.73,1.4,0.0)
	m.box(p,Vector3(8,3.0,0.12),INK,Parts.RUBBER,0,rot)
	for j in 5:
		var at := p+rot*Vector3((j-2)*1.48,0,0.08)
		m.box(at,Vector3(1.44,2.68,0.18),FACE,Parts.PAINT,0.16,rot)
		m.box(at+rot.z*0.09,Vector3(1.08,2.19,0.09),INK,Parts.RUBBER,0.101,rot)
		m.box(at+rot.z*0.14,Vector3(0.94,2.08,0.045),EDGE,Parts.PAINT,0.08,rot)
		m.box(at+rot*Vector3(0,0.63,0.166),Vector3(0.9,0.13,0.011),WARM,Parts.TRIM,0,rot)
		m.box(at+rot*Vector3(0,1.21,0.181),Vector3(0.98,0.045,0.019),COOL,Parts.LIGHT,0,rot)


static func _pedestal(m: Parts) -> void:
	m.box(Vector3(0,0.057,0), Vector3(1.86,0.114,0.8), FACE, Parts.PAINT, 0.07)
	for side: float in [-1.0, 1.0]:
		m.box(Vector3(0,0.122,side*0.32), Vector3(1.79,0.074,0.091), EDGE, Parts.STEEL, 0.029)
		for x: float in [-0.63,0.61]:
			m.box(Vector3(x,0.16,0.284*side), Vector3(0.22,0.135,0.155), INK, Parts.RUBBER, 0.037)
			var a := Vector3(x,0.18,side*0.278)
			var b := Vector3(x*0.55,0.53,side*0.283)
			m.pipe(a,b,0.034,SKIN,Parts.STEEL,16)
			m.pipe(a,a.lerp(b,0.55),0.056,EDGE)
			for i in 4:
				var t := i * 0.065 + 0.36
				m.pipe(a.lerp(b,t),a.lerp(b,t+0.05),0.059,INK,Parts.RUBBER)
		m.box(Vector3(0,0.519,side*0.283), Vector3(1.63,0.074,0.08), FACE, Parts.STEEL, 0.029)
		m.box(Vector3(0,0.524,side*0.326), Vector3(0.68,0.034,0.008), WARM, Parts.HAZARD, 0)

	# Console gantry and load-bearing hand controls. The grip centre
	# coincides with the closed glove at the midpoint of its resting pose.
	var screen := Basis(Vector3.BACK, 0.53) * Basis(Vector3.UP, -PI * 0.5)
	var pivot := Vector3(0.047, 1.543, 0)
	m.box(pivot, Vector3(0.678,0.271,0.046), INK, Parts.PAINT, 0.038, screen)
	for side: float in [-1.0, 1.0]:
		var end := pivot + Vector3.BACK * 0.316 * side
		var anchor := Vector3(0.345,0.536,side*0.305)
		var hinge := Vector3(0.345,1.217,side*0.316)
		m.pipe(anchor, hinge, 0.028, EDGE)
		m.pipe(hinge, end, 0.021, EDGE)
		m.pipe(anchor, anchor.lerp(hinge,0.57), 0.052, FACE, Parts.PAINT)
		for pt: Vector3 in [anchor,hinge,end]:
			m.box(pt, Vector3(0.107,0.088,0.072), FACE, Parts.PAINT, 0.025)
			m.box(pt + Vector3.BACK*0.035*side, Vector3(0.056,0.053,0.007), INK, Parts.RUBBER, 0.022)
		var grip := Vector3(-0.186,1.457,side*0.262)
		var base := Vector3(0.037,1.392,side*0.268)
		m.pipe(end, base, 0.025, EDGE)
		m.pipe(base, grip+Vector3.RIGHT*0.042, 0.024, EDGE)
		m.pipe(grip-Vector3.RIGHT*0.092,grip+Vector3.RIGHT*0.076,0.025,INK,Parts.RUBBER)
		m.box(grip-Vector3.RIGHT*0.082,Vector3(0.037,0.074,0.071),FACE,Parts.PAINT,0.015)
		m.box(grip+Vector3(-0.082,0.037,0),Vector3(0.021,0.007,0.029),WARM,Parts.TRIM)
		var display := pivot + screen*Vector3(side*0.153,0,0.027)
		m.box(display,Vector3(0.296,0.224,0.011),SEAL,Parts.DISPLAY,0.012,screen)
		m.box(pivot+screen*Vector3(side*0.159,0,-0.025),Vector3(0.24,0.156,0.016),FACE,Parts.GRILLE,0.017,screen)
		# The limb restraints and shock rails sit on the same sled.
		m.box(Vector3(0.83,0.87,side*0.152), Vector3(0.108,0.316,0.265),INK,Parts.RUBBER,0.04)
		m.box(Vector3(0.914,0.86,side*0.152), Vector3(0.064,0.526,0.269),FACE,Parts.PAINT,0.031)
		m.box(Vector3(0.948,0.89,side*0.152), Vector3(0.018,0.081,0.224),WARM,Parts.TRIM,0.005)


static func _bay(m: Parts, index: int) -> void:
	var x := index * 1.6
	var back := -3.43
	var mode := posmod(index, 4)
	m.box(Vector3(x,1.5,back-0.1), Vector3(1.6,3.0,0.21), INK, Parts.RUBBER, 0.0)
	m.box(Vector3(x,1.44,back+0.072), Vector3(1.48,2.59,0.14), FACE, Parts.PAINT, 0.174)
	# Recessed equipment racks and sealed lockers alternate with instrument bays.
	for side: float in [-1.0,1.0]:
		m.box(Vector3(x+side*0.614,1.43,back+0.205), Vector3(0.096,2.05,0.172), EDGE, Parts.PAINT, 0.034)
		m.box(Vector3(x+side*0.614,1.47,back+0.291), Vector3(0.064,1.19,0.008), INK, Parts.GRILLE, 0)
		m.box(Vector3(x+side*0.614,2.227,back+0.301), Vector3(0.064,0.197,0.025), WARM, Parts.TRIM)
	for j in 3:
		var y := 0.518 + 0.28 * j
		m.box(Vector3(x,y,back+0.183), Vector3(1.076,0.27,0.148), FACE, Parts.PAINT, 0.035)
		m.box(Vector3(x,y,back+0.262), Vector3(0.86,0.193,0.019), EDGE if mode == 2 else INK, Parts.GRILLE)
		for side: float in [-1.0,1.0]:
			m.pipe(Vector3(x+side*0.472,y-0.08,back+0.302),Vector3(x+side*0.472,y+0.08,back+0.302),0.018,EDGE)
			for dy: float in [-0.08,0.08]:
				m.box(Vector3(x+side*0.472,y+dy,back+0.28), Vector3(0.051,0.057,0.083), INK)
	if mode == 0:
		m.box(Vector3(x,1.75,back+0.186), Vector3(1.076,1.031,0.197), INK, Parts.RUBBER, 0.067)
		m.box(Vector3(x,1.807,back+0.293), Vector3(0.984,0.644,0.019), SEAL, Parts.DISPLAY, 0.025)
		for j in 16:
			var pos := Vector3(x+(j-7.5)*0.059,1.372,back+0.296)
			m.box(pos,Vector3(0.046,0.069,0.041),EDGE if j%4 else INK)
			m.box(pos+Vector3(0,0.058,0.004),Vector3(0.021,0.007,0.018),WARM if j%5 else COOL,Parts.LIGHT,0.0)
		m.box(Vector3(x,1.207,back+0.367), Vector3(1.121,0.061,0.362), FACE, Parts.PAINT, 0.025)
	else:
		for side: float in [-1.0,1.0]:
			var at := Vector3(x+side*0.267,1.75,back+0.204)
			m.box(at, Vector3(0.525,1.04,0.221), SKIN if mode == 2 else FACE, Parts.PAINT, 0.047)
			m.box(at+Vector3(0,0.313,0.112),Vector3(0.517,0.119,0.005),WARM,Parts.TRIM if mode==2 else Parts.GRILLE,0)
			m.box(at+Vector3(-side*0.18,-0.06,0.121),Vector3(0.074,0.31,0.018),INK,Parts.RUBBER)
			m.box(at+Vector3(-side*0.18,-0.06,0.136),Vector3(0.031,0.183,0.034),EDGE,Parts.STEEL)
	# Pressurisation trunk, structure, cold-work strip and kick lights.
	for top in [false, true]:
		var y := 2.57 if top else 0.23
		var tilt := Basis(Vector3.RIGHT, 0.72 if top else -0.72)
		m.box(Vector3(x,y,back+0.35), Vector3(1.53,0.532,0.121), FACE, Parts.PAINT, 0.058, tilt)
		m.box(Vector3(x,y,back+0.35)+tilt.z*0.067, Vector3(1.376,0.161,0.038), INK, Parts.RUBBER, 0.041, tilt)
		m.box(Vector3(x,y,back+0.35)+tilt.z*0.089, Vector3(1.23,0.053,0.011), COOL if top else WARM, Parts.LIGHT if top or mode==1 else Parts.STEEL, 0.023, tilt)
	for j in 3:
		var a := Vector3(x+0.751,0.18,back+0.17+j*0.105)
		m.pipe(a,a+Vector3.UP*2.36,0.045 if j else 0.061,EDGE if j else INK)
	for j in 5:
		m.box(Vector3(x+0.751,0.44+j*0.453,back+0.255),Vector3(0.132,0.053,0.431),FACE)
	for j in 7:
		var z := back + 0.793 + j * 1.32
		var floor_rot := Basis(Vector3.RIGHT,-PI*0.5)
		m.box(Vector3(x,-0.053,z), Vector3(1.6,1.32,0.092), INK, Parts.RUBBER, 0, floor_rot)
		m.box(Vector3(x,-0.032,z), Vector3(1.58,1.301,0.063), FACE, Parts.PAINT, 0.073, floor_rot)
		for k in 3:
			m.box(Vector3(x+0.489*(k-1),0.0,z), Vector3(0.467,1.156,0.007), INK, Parts.TREAD, 0.047, floor_rot)
		m.box(Vector3(x,2.88,z), Vector3(1.6,1.32,0.121), FACE, Parts.PAINT, 0, Basis(Vector3.RIGHT,PI*0.5))
		m.box(Vector3(x+0.744,2.776,z), Vector3(0.117,0.188,1.32), INK, Parts.PAINT, 0.023)
		if j%2 == 0:
			m.box(Vector3(x,2.783,z), Vector3(1.417,0.088,0.294), INK)
			m.box(Vector3(x,2.734,z), Vector3(1.29,0.012,0.121), COOL, Parts.LIGHT, 0)
		if j == 1 or j == 3:
			m.box(Vector3(x,0.003,z+0.616), Vector3(1.53,0.045,0.004), WARM, Parts.HAZARD, 0, floor_rot)
