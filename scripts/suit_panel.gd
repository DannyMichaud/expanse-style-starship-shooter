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
	_mesh = build()
	return _mesh


func _socket(pos: Vector3, radius: float) -> void:
	pipe(pos - Vector3.BACK * 0.025, pos + Vector3.BACK * 0.006, radius, BOOT, RUBBER, 24)
	pipe(pos + Vector3.BACK * 0.004, pos + Vector3.BACK * 0.009, radius * 0.98, ALLOY, STEEL, 24)
	box(pos + Vector3.BACK * 0.011, Vector3(radius * 1.66, radius * 1.66, 0.012), BOOT, RUBBER, radius * 0.71)
