extends "res://scripts/close_mesh.gd"
## Chest-mounted life support controls. All dimensions in metres, relative
## to the breastplate. Cache one kit per assignment across the fleet.
const CASING := Color("313841")
const ALLOY := Color("86939c")
const BOOT := Color("101319")
const SCREEN := 0.96
const FLIGHT := Color("a5aca7")
const SAFETY := Color("bb6f2b")
const ARAMID := Color("292f39")
static var _kits := {}


func model(role := "crew") -> ArrayMesh:
	if role not in ["pilot","captain","engineer","gunner"]:
		role = "crew"
	if _kits.has(role):
		return _kits[role]
	_v.clear()
	_n.clear()
	_c.clear()
	_uv.clear()
	_idx.clear()
	_console(role)
	_harness(role)
	_neck_ring(role)
	_yoke(role)
	var mesh := build()
	_kits[role] = mesh
	return mesh


## The display always reads from the same two sensors. Keep its lid,
## control guards and dial together when fitting a compact housing.
func _console(role: String) -> void:
	var housing := FLIGHT if role == "pilot" else CASING
	if role == "gunner":
		housing = Color("24242a")
	box(Vector3(0,0,0.166), Vector3(0.183,0.134,0.034), BOOT, RUBBER, 0.015)
	box(Vector3(0,0,0.184), Vector3(0.174,0.128,0.017), housing, PAINT, 0.012)
	box(Vector3(-0.022,0.019,0.194), Vector3(0.106,0.066,0.009), BOOT, RUBBER, 0.006)
	box(Vector3(-0.022,0.019,0.199), Vector3(0.095,0.054,0.003), Color("0a1117"), SCREEN, 0.003)
	# A recessed rotary control beside the display, with a knurled rim.
	var knob := Vector3(0.055,0.023,0.193)
	_socket(knob, 0.023)
	for i in 16:
		var rot := Basis(Vector3.BACK, i * TAU / 16.0)
		box(knob + rot * Vector3(0,0.017,0.012), Vector3(0.003,0.004,0.009), ALLOY, STEEL, 0.0005, rot)
	box(knob + Vector3(0.004,0.006,0.018), Vector3(0.003,0.012,0.002), Color.WHITE, TRIM, 0.0006, Basis(Vector3.BACK,-0.61))
	for i in 5:
		box(Vector3(0.053, -0.015 - i * 0.007, 0.193), Vector3(0.038,0.004,0.003), BOOT, RUBBER, 0.0015)
	# Mechanical switches and protective rails, spaced for gloved hands.
	for i in 3:
		var pos := Vector3(-0.058 + 0.035 * i,-0.034,0.193)
		box(pos, Vector3(0.026,0.032,0.006), BOOT, RUBBER, 0.004)
		box(pos + Vector3(0,0,0.006), Vector3(0.019,0.023,0.011), CASING, PAINT, 0.002, Basis(Vector3.RIGHT, -0.19))
		box(pos + Vector3(0,0.005,0.013), Vector3(0.012,0.003,0.002), ALLOY, TRIM if i == 0 else STEEL, 0.0004)
	for i in 4:
		var x := -0.075 + 0.035 * i
		pipe(Vector3(x,-0.051,0.192), Vector3(x,-0.048,0.21), 0.002, ALLOY)
		pipe(Vector3(x,-0.048,0.21), Vector3(x,-0.023,0.21), 0.002, ALLOY)
		pipe(Vector3(x,-0.023,0.21), Vector3(x,-0.019,0.192), 0.002, ALLOY)
	for side: float in [-1.0,1.0]:
		for y: float in [-0.052,0.052]:
			var screw := Vector3(0.078 * side,y,0.193)
			box(screw, Vector3(0.007,0.007,0.002), ALLOY, STEEL, 0.003)
			box(screw + Vector3.BACK * 0.001, Vector3(0.004,0.001,0.001), BOOT, RUBBER, 0.0, Basis(Vector3.BACK,0.67 * side))
	var scale := Vector3.ONE
	var shift := Vector3.ZERO
	match role:
		"pilot":
			scale = Vector3(0.76,0.84,1)
			shift = Vector3(-0.027,0.004,-0.004)
		"captain":
			scale = Vector3(0.89,0.91,1)
			shift = Vector3(0.015,0.004,0)
		"gunner":
			scale = Vector3(1.04,0.83,1)
			shift = Vector3(0,-0.012,0)
	for i in _v.size():
		_v[i] = _v[i]*scale + shift
		_n[i] = (_n[i]/scale).normalized()
	match role:
		"pilot":
			# Quick disconnect on the flight suit. The short flexible
			# section turns down and in behind the groin restraint.
			var socket := Vector3(0.073,0.008,0.174)
			_socket(socket,0.032)
			pipe(socket+Vector3.BACK*0.016,socket+Vector3.BACK*0.022,0.023,FLIGHT,PAINT,20,true)
			pipe(socket+Vector3.BACK*0.022,socket+Vector3.BACK*0.028,0.018,BOOT,RUBBER,20,true)
			_lead(socket+Vector3.BACK*0.024,Vector3(0.064,-0.086,0.223),
				Vector3(0.10,-0.142,0.114),0.014)
		"engineer":
			# Raised guard rails take the impact of tools on the deck.
			for s in [-1.0,1.0]:
				var rail := Vector3(s*0.092,0,0.183)
				box(rail,Vector3(0.018,0.126,0.042),BOOT,RUBBER,0.006)
				box(rail+Vector3.BACK*0.017,Vector3(0.013,0.108,0.012),SAFETY,PAINT,0.005)
				for y in [-0.041,0.041]:
					var p := rail+Vector3(0,y,0.023)
					pipe(p,p+Vector3.BACK*0.002,0.003,ALLOY,STEEL,8,true)
			box(Vector3(0,-0.084,0.16),Vector3(0.122,0.042,0.037),BOOT,RUBBER,0.009)
			for i in 3:
				_socket(Vector3((i-1)*0.037,-0.085,0.172),0.014)
		"gunner":
			# A sloping shroud keeps the hard edge off the chin on a
			# sudden stop. The display remains visible under the return.
			box(Vector3(0,0.056,0.175),Vector3(0.198,0.034,0.042),BOOT,RUBBER,0.012,Basis(Vector3.RIGHT,0.44))
			for s in [-1.0,1.0]:
				box(Vector3(s*0.065,0.053,0.20),Vector3(0.039,0.009,0.004),Color("97362d"),PAINT,0.002)
			box(Vector3(0,-0.076,0.174),Vector3(0.189,0.019,0.034),CASING,RUBBER,0.007)
		"captain","crew":
			# The command set clips beside the display. The smaller
			# crew microphone rides on the left shoulder webbing.
			var comm := Vector3(-0.095,0.015,0.186) if role == "captain" else Vector3(-0.126,0.046,0.181)
			var size := 0.063 if role == "captain" else 0.046
			box(comm,Vector3(size,0.089,0.024),BOOT,RUBBER,0.01)
			box(comm+Vector3.BACK*0.013,Vector3(size-0.007,0.081,0.007),CASING,PAINT,0.006)
			for i in 5:
				box(comm+Vector3(0,0.026-i*0.008,0.017),Vector3(size-0.02,0.005,0.003),BOOT,RUBBER,0.002)
			box(comm+Vector3(0,-0.022,0.018),Vector3(0.021,0.011,0.005),SAFETY if role == "captain" else ALLOY,PAINT,0.003)
			_lead(comm+Vector3.UP*0.042,Vector3(-0.106,0.176,0.197),Vector3(-0.167,0.166,0.035),0.006)


## The corrugations follow the hose, including on the inside of a turn.
func _lead(a: Vector3, b: Vector3, c: Vector3, radius: float) -> void:
	var prev := a
	for i in range(1,33):
		var t := i/32.0
		var p := a.lerp(b,t).lerp(b.lerp(c,t),t)
		pipe(prev,p,radius,BOOT,RUBBER)
		if i%2 == 0:
			pipe(prev,prev.lerp(p,0.7),radius*1.12,CASING,RUBBER)
		prev = p


# Run the load tape under the slide and over the yoke. The camber
# goes flat at the slide, then opens up as the tape turns onto the pack.
func _shoulder_tape(side: float) -> void:
	var path := PackedVector3Array([Vector3(126,-60,167),Vector3(126,-29,169),
		Vector3(125,17,170),Vector3(125,57,169),Vector3(126,71,166),
		Vector3(126,84,164),Vector3(126,96,166),Vector3(127,110,169),
		Vector3(131,133,164),Vector3(139,154,150),Vector3(152,171,122),
		Vector3(164,179,83),Vector3(170,180,39),Vector3(171,176,-11),
		Vector3(166,169,-72),Vector3(153,149,-146)])
	var profile := PackedVector2Array([Vector2(-21,0),Vector2(-19,3),
		Vector2(-16,3),Vector2(-15,2),Vector2(0,3),Vector2(15,2),
		Vector2(16,3),Vector2(19,3),Vector2(21,0),Vector2(19,-3),
		Vector2(-19,-3),Vector2(-21,0)])
	for i in path.size():
		var scale := Vector3(side,1,1)
		var t := (path[mini(i+1,path.size()-1)]-path[maxi(i-1,0)])*scale
		var out := Vector3(0,-t.z,t.y).normalized()
		var across := t.cross(out).normalized()
		var camber := smoothstep(0,48,absf(path[i].y-84))*3.6
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		for j in profile.size():
			var p := profile[j]
			var edge := profile[(j+1)%11]-profile[(j+10)%11]
			var lift := camber*(1.0-p.x*p.x/441.0)
			ring.append((path[i]*scale+across*p.x+out*(p.y+lift))*0.001)
			normals.append((out*edge.x-across*(edge.y-edge.x*camber*2.0*p.x/441.0)).normalized())
		row(ring,normals,Color(ARAMID,TRIM),float(i)/(path.size()-1),i==0)


func _harness(role: String) -> void:
	for side: float in [-1.0,1.0]:
		_shoulder_tape(side)
		# The webbing folds through a two-bar slide. Its return runs
		# behind the face of the slide and back into the stitched tail.
		var keeper := Vector3(0.126*side,0.084,0.173)
		for edge: float in [-1.0,1.0]:
			box(keeper+Vector3(0.024*edge,0.0,0.0),Vector3(0.005,0.027,0.013),CASING,STEEL,0.002)
			box(keeper+Vector3(0.0,0.011*edge,0.004),Vector3(0.047,0.006,0.006),ALLOY,STEEL,0.002)
		box(keeper+Vector3(0,0,0.003),Vector3(0.042,0.010,0.005),BOOT,RUBBER,0.002)
		# Low-profile hose coupling and corrugated return to the pack.
		var fitting := Vector3(0.146 * side,-0.094,0.143)
		_socket(fitting, 0.021)
		var prev := fitting + Vector3.BACK * 0.014
		for i in range(1,29):
			var u := i / 28.0
			var next := fitting + Vector3(side * 0.064 * sin(PI * u * 0.74), -0.064 * sin(PI * u),
				0.014 + 0.052 * sin(PI * u) - 0.319 * u * u)
			pipe(prev, next, 0.012 if i % 2 else 0.013, BOOT if i % 2 else CASING, RUBBER)
			prev = next
		# Separate frame tube and clamps on the outside of the pack.
		var rail := Vector3(side*0.171,0,-0.182)
		pipe(rail-Vector3.UP*0.17,rail+Vector3.UP*0.169,0.011,BOOT,RUBBER)
		for y in [-0.14,0.1]:
			var bracket: Vector3 = rail+Vector3.UP*y
			box(bracket,Vector3(0.104,0.025,0.032),CASING,PAINT,0.007,Basis(Vector3.UP,side*PI*0.5))
			pipe(bracket,bracket+Vector3.RIGHT*side*0.02,0.007,ALLOY,STEEL,10,true)
		if role == "engineer":
			box(rail+Vector3.RIGHT*side*0.01,Vector3(0.044,0.163,0.015),SAFETY,PAINT,0.007,Basis(Vector3.UP,side*PI*0.5))


func _socket(pos: Vector3, radius: float) -> void:
	pipe(pos - Vector3.BACK * 0.025, pos + Vector3.BACK * 0.006, radius, BOOT, RUBBER, 24)
	pipe(pos + Vector3.BACK * 0.004, pos + Vector3.BACK * 0.009, radius * 0.98, ALLOY, STEEL, 24)
	box(pos + Vector3.BACK * 0.011, Vector3(radius * 1.66, radius * 1.66, 0.012), BOOT, RUBBER, radius * 0.71)


## Stationary half of the helmet coupling. The rotating chin clears the
## catches, and all of the hardware stays on the existing chest draw.
func _neck_ring(role: String) -> void:
	var center := Vector3(0,0.208,0)
	# Heights and radii in millimetres. Capture the flat elastomer seal
	# between stepped lips, then roll back onto the padded neck.
	var profile := [Vector2(-31,142),Vector2(-27,154),Vector2(-22,157),
		Vector2(-19,157),Vector2(-17,154),Vector2(-13,154),Vector2(-11,158),
		Vector2(-6,158),Vector2(-4,154),Vector2(7,154),Vector2(9,158),
		Vector2(15,158),Vector2(17,155),Vector2(21,155),Vector2(23,161),
		Vector2(27,161),Vector2(31,158),Vector2(35,145),Vector2(36,122),
		Vector2(38,115),Vector2(42,109),Vector2(48,104),Vector2(50,94)]
	for j in range(1,profile.size()):
		var finish := Color(BOOT,RUBBER)
		if j in [2,3,7,11,12,16,17]:
			finish = Color(FLIGHT if role == "pilot" else CASING,PAINT)
		elif j in [4,6,10,14,15]:
			finish = Color(ALLOY,STEEL)
		elif j == 5:
			finish = Color(ALLOY,TRIM)
		var delta: Vector2 = profile[j]-profile[j-1]
		for k in [j-1,j]:
			var ring := PackedVector3Array()
			var normals := PackedVector3Array()
			var section: Vector2 = profile[k]
			for i in 65:
				var a := TAU*i/64.0
				var radial := Vector3(sin(a),0,cos(a))
				ring.append(center + (section.y*radial + Vector3.UP*section.x)*0.001)
				normals.append((delta.x*radial - Vector3.UP*delta.y).normalized())
			row(ring,normals,finish,float(k-j+1),k<j)
	# Recessed index marks along the locking track. Keep the side
	# couplings clear of the two hoses that run back to the pack.
	for i in 12:
		if i in [2,10]:
			continue
		if role == "pilot" and i%3 != 0:
			continue
		var rot := Basis(Vector3.UP,i*TAU/12.0)
		var lock := center + rot.z*0.156
		box(lock,Vector3(0.040,0.029,0.008),BOOT,RUBBER,0.004,rot)
		var catch := SAFETY if role == "engineer" else CASING
		box(lock+rot.z*0.005,Vector3(0.034,0.025,0.006),catch,PAINT,0.003,rot)
		for side: float in [-1.0,1.0]:
			var screw := lock+rot.x*0.011*side
			pipe(screw,screw+rot.z*0.009,0.003,ALLOY,STEEL,8,true)
		box(lock+rot.z*0.008,Vector3(0.007,0.015,0.002),ALLOY,TRIM if i==0 else STEEL,0.001,rot)


## Quilted shoulder yoke under the seal. The bias cut drops at the
## side of the neck, rounding over the shoulder straps into the pack.
func _yoke(role: String) -> void:
	var face := ARAMID
	var rise := 0.0
	match role:
		"pilot":
			face = Color("83857d")
			rise = 0.009
		"engineer":
			face = Color("775437")
			rise = 0.005
		"gunner":
			face = BOOT
			rise = 0.013
		"captain":
			face = Color("283342")
	var profile := [Vector3(115,145,130),Vector3(128,168,147),Vector3(132,179,151),
		Vector3(135,180,154),Vector3(138,178,150),Vector3(147,186,156),
		Vector3(158,183,156),Vector3(169,177,155),Vector3(173,169,152),
		Vector3(177,167,155),Vector3(181,162,155),Vector3(186,149,145)]
	for j in profile.size():
		var f: Vector3 = profile[j]
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		var delta: Vector3 = profile[mini(j+1,profile.size()-1)]-profile[maxi(j-1,0)]
		var weight := sin(PI*j/(profile.size()-1))
		for i in 81:
			var a := TAU*i/80.0
			var radial := Vector3(sin(a),0,cos(a))
			var wave := 0.0014*sin(27.0*a+0.4*j)+0.0024*sin(14.0*a-0.2*j)
			var p := Vector3(radial.x*f.y,f.x,radial.z*f.z)*0.001
			p += radial*weight*(wave+rise)
			p.y += weight*(wave-0.009*radial.x*radial.x)
			ring.append(p)
			normals.append((delta.x*radial-Vector3.UP*lerpf(delta.y,delta.z,radial.z*radial.z)).normalized())
		row(ring,normals,Color(BOOT if j<4 or j==8 else face,0.17),j/11.0,j==0)
