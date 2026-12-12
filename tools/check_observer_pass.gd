extends SceneTree
## godot --headless --fixed-fps 30 -s tools/check_observer_pass.gd -- --autotest --observer --cinematic --squadrons=10 --factions=OUTER,SOL --templates=0,0 --seed=3 --seconds=12

var _frames := 0
var _last := Vector3.ZERO
var _low := INF
var _high := -INF
var _edge := 0.0
var _turn := 0.0
var _broadside := 0.0


func _process(_dt: float) -> bool:
	_sample.call_deferred()
	return false


func _sample() -> void:
	if current_scene == null or current_scene.name != "Battle":
		return
	var battle = current_scene
	if battle.director == null:
		push_error("Run with --observer")
		quit(1)
		return
	var camera: Camera3D = battle.camera
	var ship = battle.director.subject
	if ship == null:
		return
	# Measure the actual pose, including the opening camera travel, drift,
	# combat push and ship rotation. All eight corners must stay on screen.
	var model: Transform3D = ship.get_global_transform_interpolated()
	var view := camera.global_transform.affine_inverse() * model
	var bounds: AABB = ship.hull_mesh.mesh.get_aabb()
	var ratio := root.get_visible_rect().size.aspect()
	var tangent := tan(deg_to_rad(0.5 * camera.fov))
	for i in 8:
		var p := view * bounds.get_endpoint(i)
		if p.z >= -camera.near:
			push_error("Opening pass crossed the hull")
			quit(1)
			return
		_edge = maxf(_edge, maxf(absf(p.x) / ratio, absf(p.y)) / (-p.z * tangent))
	var x := view.origin.x / (-view.origin.z * ratio * tangent)
	_low = minf(_low, x)
	_high = maxf(_high, x)
	var heading := camera.global_basis.z
	_broadside = maxf(_broadside, absf(model.basis.z.dot(heading)))
	if _frames > 0:
		_turn = maxf(_turn, _last.angle_to(heading))
	_last = heading
	_frames += 1
	if _frames == 225:
		print("Opening pass. Frame extent %.3f, travel %.3f, largest turn %.2f deg, max axial view %.3f" %
				[_edge, 0.5 * (_high - _low), rad_to_deg(_turn), _broadside])
		if _edge > 0.94 or _high - _low < 0.20 or _turn > deg_to_rad(1.0) or _broadside > 0.80:
			push_error("Opening pass lost framing or continuity")
			quit(1)
		else:
			quit(0)
