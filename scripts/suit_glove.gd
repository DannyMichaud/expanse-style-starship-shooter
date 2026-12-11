extends "res://scripts/close_mesh.gd"
## Fitted palm, cuff keeper and the fixed side of the knuckle guards.
## The four articulated fingers and opposing thumb follow in CrewRig.
const BOOT := Color("202730")
const SHELL := Color("454d58")
const ALLOY := Color("8a9196")
const GRIP := Vector3(0, -0.088, 0.049)
const GANTRY := Vector3(0, -0.088, 0.058) # 50 mm couch control
const LENGTHS := Vector3(0.038, 0.028, 0.022)
const ANGLES := Vector3(1.015, 1.59, 2.38)
# Tip of a straight right index finger, including the padded end cap.
const PROBE := Vector3(0.0375, -0.1932, -0.001)
const REST := Vector3(0.746, 1.54, 2.07)
# Wrist to knuckles. Distances, half-widths, half-depths and slope of the
# normal in the direction of the wrist. Flatten the palm under the handle.
const SECTIONS := [
	Vector4(-0.019, 0.041, 0.034, 0.0),
	Vector4(0.009, 0.043, 0.034, 0.0),
	Vector4(0.043, 0.050, 0.031, 0.0),
	Vector4(0.070, 0.051, 0.027, -0.12),
	Vector4(0.088, 0.050, 0.022, -0.3),
	Vector4(0.096, 0.047, 0.015, -0.75),
	Vector4(0.101, 0.035, 0.011, -1.6),
	Vector4(0.103, 0.0, 0.0, -10.0),
]
static var _palms := {}


static func knuckle(side: float, finger: int) -> Vector3:
	return Vector3(side * (1.5 - finger) * 0.025, -0.097 + 0.002 * (finger - 1) ** 2, -0.001)


func model(side: float) -> ArrayMesh:
	if _palms.has(side):
		return _palms[side]
	for section: Vector4 in SECTIONS:
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		for j in 33:
			var angle := TAU * float(j) / 32.0
			var c := cos(angle)
			var s := sin(angle)
			ring.append(Vector3(section.y * signf(c) * pow(absf(c), 0.72), -section.x,
				section.z * signf(s) * pow(absf(s), 0.72)))
			normals.append(Vector3(c,section.w,s).normalized())
		row(ring, normals, Color(BOOT, RUBBER), section.x * 8.0, section.x < 0.0)
	var back := Basis(Vector3.UP, PI)
	box(Vector3(0,-0.046,-0.027), Vector3(0.081,0.055,0.017), BOOT, RUBBER, 0.014, back)
	box(Vector3(0,-0.046,-0.035), Vector3(0.071,0.045,0.009), SHELL, PAINT, 0.011, back)
	box(Vector3(0,-0.038,-0.040), Vector3(0.054,0.004,0.002), Color.WHITE, TRIM, 0.001, back)
	for i in 3:
		box(Vector3(0,-0.046 - i * 0.006,-0.040), Vector3(0.038 - i * 0.006,0.003,0.003),
			BOOT, RUBBER, 0.001, back)
	box(Vector3(0.043 * side,-0.033,-0.011),Vector3(0.012,0.023,0.024),ALLOY,STEEL,0.004)
	for finger in 4:
		var p := knuckle(side, finger) + Vector3(0,0.012,-0.020 + absf(finger - 1.5) * 0.002)
		var tilt := back * Basis(Vector3.RIGHT,0.34) * Basis(Vector3.UP,-p.x * 8.0)
		box(p, Vector3(0.024,0.028,0.016), BOOT,RUBBER,0.008,tilt)
		box(p + tilt.z * 0.008, Vector3(0.021,0.021,0.008), SHELL,PAINT,0.006,tilt)
	_palms[side] = build()
	return _palms[side]
