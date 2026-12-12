extends "res://scripts/close_mesh.gd"
## Portable pressure tester. The fixed grip and sliding pump share their
## centres with the glove targets. All dimensions in metres.
const GRIP := 0.153
const STROKE := 0.096
const FERRULE := Vector3(-0.014,-0.142,0)
const CASE := Color("5e6467")
const BOOT := Color("151920")
const ALLOY := Color("b6b4aa")
const SAFETY := Color("df831e")
static var _housing: ArrayMesh
static var _pump: ArrayMesh


func _handle(side: float) -> void:
	var x := side * GRIP
	pipe(Vector3(x,-0.07,0), Vector3(x,0.07,0), 0.015, BOOT, TREAD, 16)
	for i in 9:
		var p := Vector3(x,0.012 * (i - 4),0)
		pipe(p, p + Vector3.UP * 0.003, 0.016, CASE, RUBBER, 16)
	for end: float in [-1.0,1.0]:
		var cap := Vector3(x,0.07 * end,0)
		box(cap, Vector3(0.042,0.021,0.044), BOOT, RUBBER, 0.008)
		box(cap + Vector3(-0.032 * side,0,0), Vector3(0.071,0.017,0.03), CASE, STEEL, 0.004)
		box(cap + Vector3.BACK * 0.022, Vector3(0.018,0.012,0.003), ALLOY, STEEL, 0.004)


func housing() -> ArrayMesh:
	if _housing != null:
		return _housing
	_handle(-1.0)
	box(Vector3(-0.014,0,0), Vector3(0.163,0.17,0.079), BOOT, RUBBER, 0.017)
	box(Vector3(-0.014,0,0.021), Vector3(0.157,0.161,0.052), CASE, PAINT, 0.014)
	# The hex union seats flush against the spring-loaded service port.
	pipe(FERRULE + Vector3.UP*0.064, FERRULE, 0.027, ALLOY, STEEL, 24, true)
	pipe(FERRULE + Vector3.UP*0.061, FERRULE + Vector3.UP*0.045, 0.037, BOOT, RUBBER, 20, true)
	pipe(FERRULE + Vector3.UP*0.034, FERRULE + Vector3.UP*0.01, 0.04, SAFETY, PAINT, 8, true)
	pipe(FERRULE + Vector3.UP*0.009, FERRULE, 0.036, ALLOY, STEEL, 24, true)
	# Operator's display, then the service side with a removable filter,
	# recessed catches and a pair of status lamps.
	var back := Basis(Vector3.UP, PI)
	box(Vector3(-0.012,0,-0.042), Vector3(0.142,0.11,0.014), CASE, STEEL, 0.011, back)
	box(Vector3(-0.012,0,-0.05), Vector3(0.126,0.08,0.005), BOOT, DISPLAY, 0.005, back)
	box(Vector3(-0.015,0.017,0.048), Vector3(0.124,0.092,0.011), BOOT, RUBBER, 0.008)
	box(Vector3(-0.015,0.017,0.054), Vector3(0.113,0.084,0.011), SAFETY, PAINT, 0.007)
	for i in 6:
		var vent := Vector3(-0.03,0.042 - i * 0.01,0.059)
		box(vent, Vector3(0.058,0.006,0.004), BOOT, RUBBER, 0.002)
		box(vent + Vector3(0,0.002,0.002), Vector3(0.056,0.002,0.004), CASE, STEEL, 0.001)
	box(Vector3(0.02,0.018,0.061), Vector3(0.022,0.064,0.005), BOOT, RUBBER, 0.003)
	for i in 2:
		box(Vector3(0.02,0.035 - 0.015 * i,0.064), Vector3(0.011,0.005,0.002),
			Color("65cdbd") if i == 0 else Color("e99941"), LIGHT, 0.001)
	box(Vector3(-0.015,-0.049,0.048), Vector3(0.087,0.018,0.006), ALLOY, HAZARD, 0.002)
	for side: float in [-1.0,1.0]:
		for end: float in [-1.0,1.0]:
			var bolt := Vector3(-0.015 + 0.062 * side,0.067 * end,0.048)
			box(bolt, Vector3(0.01,0.01,0.006), ALLOY, STEEL, 0.004)
			box(bolt + Vector3.BACK * 0.003, Vector3(0.007,0.001,0.001), BOOT, RUBBER, 0.0)
		var y := 0.053 * side
		pipe(Vector3(0.063,y,0), Vector3(0.08,y,0), 0.017, ALLOY, STEEL, 16)
		pipe(Vector3(0.077,y,0), Vector3(0.086,y,0), 0.015, BOOT, RUBBER, 16)
	_housing = build()
	return _housing


func pump() -> ArrayMesh:
	if _pump != null:
		return _pump
	_handle(1.0)
	box(Vector3(0.098,0,0), Vector3(0.022,0.156,0.045), SAFETY, PAINT, 0.006)
	for end: float in [-1.0,1.0]:
		var y := 0.053 * end
		pipe(Vector3(0.077 - STROKE,y,0), Vector3(0.096,y,0), 0.009, ALLOY, STEEL, 16)
		box(Vector3(0.098,y,0.021), Vector3(0.014,0.014,0.006), BOOT, RUBBER, 0.005)
	_pump = build()
	return _pump
