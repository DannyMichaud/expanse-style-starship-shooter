extends "res://scripts/close_mesh.gd"
## Chest-mounted life support controls. All dimensions in metres, relative
## to the breastplate. One cached mesh for the crew member under inspection.
const CASING := Color("313841")
const ALLOY := Color("86939c")
const BOOT := Color("101319")
const SCREEN := 0.96
static var _mesh: ArrayMesh


func model() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	box(Vector3(0,0,0.166), Vector3(0.183,0.134,0.034), BOOT, RUBBER, 0.015)
	box(Vector3(0,0,0.184), Vector3(0.174,0.128,0.017), CASING, PAINT, 0.012)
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
	_neck_ring()
	_mesh = build()
	return _mesh


func _socket(pos: Vector3, radius: float) -> void:
	pipe(pos - Vector3.BACK * 0.025, pos + Vector3.BACK * 0.006, radius, BOOT, RUBBER, 24)
	pipe(pos + Vector3.BACK * 0.004, pos + Vector3.BACK * 0.009, radius * 0.98, ALLOY, STEEL, 24)
	box(pos + Vector3.BACK * 0.011, Vector3(radius * 1.66, radius * 1.66, 0.012), BOOT, RUBBER, radius * 0.71)


## Stationary half of the helmet coupling. The rotating chin clears the
## catches, and all of the hardware stays on the existing chest draw.
func _neck_ring() -> void:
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
			finish = Color(CASING,PAINT)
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
		var rot := Basis(Vector3.UP,i*TAU/12.0)
		var lock := center + rot.z*0.156
		box(lock,Vector3(0.040,0.029,0.008),BOOT,RUBBER,0.004,rot)
		box(lock+rot.z*0.005,Vector3(0.034,0.025,0.006),CASING,PAINT,0.003,rot)
		for side: float in [-1.0,1.0]:
			var screw := lock+rot.x*0.011*side
			pipe(screw,screw+rot.z*0.009,0.003,ALLOY,STEEL,8,true)
		box(lock+rot.z*0.008,Vector3(0.007,0.015,0.002),ALLOY,TRIM if i==0 else STEEL,0.001,rot)
