extends Node3D
## Air, flashing condensate and loose material in the close-up F6 bay.
## The origin is the pressure opening. Local +Z points out of the ship.
const Parts := preload("res://scripts/close_mesh.gd")
const FLAKES := 44
const MIST := 42
const CRYSTALS := 112

var opening := Vector3.INF
var _frame: Transform3D
var _birth: float
var _impulse: float
var _flow_time := 0.0
var _last_time: float
var _shreds := MultiMesh.new()
var _mist := ShaderMaterial.new()
var _spill := OmniLight3D.new()
var _lining := MeshInstance3D.new()
var _foreground := false
var _seeds := PackedVector3Array()
var _turn := PackedVector3Array()


func _init(finish: Material) -> void:
	# Never draw on the battle RNG. All trajectories use this fixed sample.
	var rng := RandomNumberGenerator.new()
	rng.seed = 67927
	var sheet := QuadMesh.new()
	sheet.size = Vector2(2,2)
	var spray := MultiMesh.new()
	spray.transform_format = MultiMesh.TRANSFORM_3D
	spray.use_custom_data = true
	spray.mesh = sheet
	spray.instance_count = MIST + CRYSTALS
	for i in spray.instance_count:
		var theta := rng.randf_range(0.0, TAU)
		var r := sqrt(rng.randf_range(0.06, 1.0))
		var source := Vector3(1.84*cos(theta)*r, 1.12*sin(theta)*r, -rng.randf_range(1.6,4.3))
		spray.set_instance_transform(i, Transform3D(Basis.IDENTITY, source))
		spray.set_instance_custom_data(i, Color(rng.randf(),rng.randf(),rng.randf(),float(i >= MIST)))
	_mist.shader = preload("res://shaders/cabin_mist.gdshader")
	_batch(spray, _mist)
	# Fractured hard shell with a second, folded foil face.
	var m := Parts.new()
	var a := Vector3(-0.52,-0.21,0)
	var b := Vector3(-0.27,0.34,0.12)
	var c := Vector3(0.04,0.33,0.09)
	var d := Vector3(-0.02,-0.29,0)
	for sign_z: float in [-1.0,1.0]:
		m.quad(a,b,c,d,Color(Color("abb3b9"), Parts.PAINT), Vector3.BACK*sign_z)
		m.quad(d,c,Vector3(0.53,0.15,-0.14),Vector3(0.41,-0.13,-0.11),Color(Color("d3b291"),Parts.STEEL),Vector3.BACK*sign_z)
	_shreds.transform_format = MultiMesh.TRANSFORM_3D
	_shreds.mesh = m.build()
	_shreds.instance_count = FLAKES
	_batch(_shreds,finish)
	for i in FLAKES:
		_seeds.append(Vector3(rng.randf_range(-1.72,1.72),rng.randf_range(-0.82,1.31),rng.randf_range(0.0,1.0)))
		_turn.append(Vector3(rng.randf_range(-1,1),rng.randf_range(-1,1),rng.randf_range(-1,1)).normalized())
	_spill.omni_range = 3.9
	_spill.light_color = Color("abdfff")
	_spill.position = Vector3(0.57,0.63,-0.22)
	add_child(_spill)
	_lining.material_override = finish
	add_child(_lining)


func _batch(mm: MultiMesh, finish: Material) -> void:
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = finish
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-4,-4,-6),Vector3(8,8,9))
	add_child(node)


func start(source: Vector3, mouth: Vector3, launch: bool, now: float, strength: float) -> void:
	opening = mouth
	_mist.set_shader_parameter(&"mouth", mouth)
	_birth = now
	_impulse = strength
	_last_time = now
	_flow_time = 0.0
	var out := source.direction_to(mouth)
	if out.is_zero_approx():
		out = Vector3.RIGHT
	var up := Vector3.FORWARD if absf(out.z) < 0.9 else Vector3.UP
	_frame = Transform3D(Basis.looking_at(-out, up), mouth)
	# Only the cut-away foreground wall is missing from the cabin model.
	# A crossing through that wall reveals the thickness of the torn jamb.
	_foreground = launch and out.x > 0.77
	if _foreground and _lining.mesh == null:
		_lining.mesh = _torn_wall()


func update_flow(now: float, pressure: float, leaks: int, member: Vector3, deck: Transform3D, view: Transform3D) -> void:
	transform = deck.affine_inverse() * _frame
	# Only restore the cutaway wall where the lens can see the subject
	# through the opening. This also handles oblique camera orbits.
	var lens := _frame.inverse() * view
	_lining.visible = false
	if _foreground and lens.basis.z.z > 0.42 and lens.origin.z > 0:
		var sight := lens.origin - lens.basis.z * (lens.origin.z / lens.basis.z.z)
		_lining.visible = Vector2(sight.x/0.74,sight.y/1.06).length_squared() < 0.82
	var age := now - _birth
	var surge := _impulse * exp(-3.65 * maxf(0.0,age - 0.087))
	var flow := sqrt(pressure) * minf(1.0,leaks * 0.55)
	_flow_time += maxf(0.0,now - _last_time) * maxf(surge,flow)
	_last_time = now
	visible = _lining.visible or ((pressure > 0.012 or surge > 0.012) and member.distance_to(opening) < 5.8)
	if not visible:
		return
	_mist.set_shader_parameter(&"travel", _flow_time)
	_mist.set_shader_parameter(&"density", surge + 0.24 * flow)
	_mist.set_shader_parameter(&"aperture", 0.045 + 0.46 * surge)
	_spill.light_energy = 0.75 * flow + 7.0 * surge
	# Heavy material leaves once. It accelerates toward the hole and tumbles
	# independently of the condensate while converging onto the same exit.
	var count := 0
	if age < 0.91:
		for i in int(FLAKES * _impulse):
			var p := _seeds[i]
			var spin := _turn[i]
			var u := age * (1.5 + 2.1 * p.z) - 0.24 * absf(spin.y)
			if u <= 0 or u >= 1.0:
				continue
			var progress := u * u
			var at := Vector3(p.x,p.y,-1.3 - absf(spin.z)*1.85)
			at = at.lerp(Vector3(p.x*0.22,p.y*0.36,0.56), progress)
			var size := (0.012 + 0.085 * pow(p.z, 2.0)) * smoothstep(0.0,0.09,u)
			var rot := Basis(spin, i + age * (6.0 + 20.0 * p.z))
			_shreds.set_instance_transform(count,Transform3D(rot.scaled(Vector3(1.0,0.29 + absf(spin.x),1.0)*size),at))
			count += 1
	_shreds.visible_instance_count = count


## Two separated skins, peeled lips and the sheared ends of harnesses.
static func _torn_wall() -> ArrayMesh:
	var m := Parts.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2714
	const SEGMENTS := 97
	var tips := PackedVector3Array()
	for i in SEGMENTS:
		var theta := TAU * i / SEGMENTS
		var r := 1.0 + 0.048 * sin(theta*8.0) + rng.randf_range(-0.065,0.065)
		tips.append(Vector3(0.84*cos(theta)*r,1.17*sin(theta)*r,rng.randf_range(-0.11,0.095)))
	for i in SEGMENTS:
		var a := tips[i-1]
		var b := tips[i]
		var mid := (a+b)*0.5
		var root_a := Vector3(a.x,a.y,0)
		var root_b := Vector3(b.x,b.y,0)
		var lip := Vector3.BACK * rng.randf_range(0.035,0.118)
		var edge_a := a + lip
		var edge_b := b + lip
		var outer_a := root_a*1.28
		var outer_b := root_b*1.28
		m.quad(root_a*3.5,root_b*3.5,outer_b,outer_a,Color(Color("293039"),Parts.PAINT),Vector3.BACK)
		m.quad(outer_a,outer_b,b,a,Color(Color("34302b"),Parts.PAINT),Vector3.BACK)
		# Exposed sandwich. Folded webbing bridges a gap between the
		# scorched inner liner and a thin bright cut in the outer skin.
		var inner_a := root_a * 1.045 - Vector3.BACK * 0.19
		var inner_b := root_b * 1.045 - Vector3.BACK * 0.19
		m.quad(a,b,inner_b,inner_a,Color(Color("121114"),Parts.RUBBER),-mid)
		m.quad(a,b,edge_b,edge_a,Color(Color("656365"),Parts.PAINT),-mid)
		var fold := rng.randf_range(0.462,0.494)
		var ridge := (edge_a + edge_b)*fold
		var ridge_end := (inner_a + inner_b)*fold
		for end: Vector3 in [a,b]:
			m.quad(end,ridge,ridge_end,end-Vector3.BACK*0.19,Color(Color("594b3e"), Parts.PAINT),-mid)
		var bright := -mid.normalized()*0.008
		m.quad(edge_a,edge_b,edge_b+bright,edge_a+bright,Color(Color("afa99c"),Parts.STEEL),Vector3.BACK)
		if i % 5 == 2:
			var tip := edge_a - root_a * rng.randf_range(0.04,0.164) + Vector3.BACK*0.09
			m.quad(edge_a,edge_b,tip+(b-a)*0.39,tip,Color(Color("82796a"),Parts.PAINT),Vector3.BACK)
		if i in [8,37,50,87]:
			_harness(m, mid)
	# Intact edge channels stop the torn skin from reading as a free ring.
	for side: float in [-1.0,1.0]:
		var rail := Vector3(side*1.19,0.0,0.014)
		m.box(rail,Vector3(0.127,2.62,0.066),Color("101418"),Parts.RUBBER)
		m.box(rail + Vector3.BACK*0.04,Vector3(0.096,2.59,0.036),Color("515760"),Parts.STEEL)
		for i in 7:
			var foot := rail + Vector3(0,(i-3)*0.37,0.061)
			m.pipe(foot-Vector3.BACK*0.004,foot+Vector3.BACK*0.003,0.018,Color("18171a"))
			m.pipe(foot,foot+Vector3.BACK*0.009,0.012,Color("8e877e"),Parts.STEEL,6)
			m.box(foot + Vector3.UP*0.166,Vector3(0.103,0.043,0.013),Color("252a30"),Parts.PAINT)
	return m.build()


static func _harness(m: Parts, p: Vector3) -> void:
	var start := p*1.12 - Vector3.BACK*0.12
	var elbow := p*0.923 + Vector3.BACK*0.14
	var end := elbow + Vector3(-signf(p.x)*0.038,-0.12,0.06)
	var sheath := Color("231f1a")
	m.pipe(start,elbow,0.015,sheath,Parts.RUBBER)
	m.pipe(elbow,end,0.015,sheath,Parts.RUBBER)
	for u: float in [0.0,0.81,0.92]:
		m.pipe(elbow.lerp(end,u),elbow.lerp(end,u+0.044),0.016,Color("81776b"))
	# The cable jacket ends short of the insulation and exposed strands.
	for k in 4:
		var step := Vector3(0.008*(k-1.5),0.0,0.005*(k%2))
		var wire := end + (end-elbow)*0.36 + step*2.2
		var tip := wire + Vector3(0.012*sin(k*2.8),-0.024-0.008*k,0.006)
		m.pipe(end+step,wire,0.004,Color("84341e") if k%2 else Color("696f6b"),Parts.RUBBER,6)
		m.pipe(wire,tip,0.002,Color("cd7f50"),Parts.STEEL,6)
