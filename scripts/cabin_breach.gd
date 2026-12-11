extends Node3D
## Air, flashing condensate and loose material in the close-up F6 bay.
## The origin is the pressure opening. Local +Z points out of the ship.
const Parts := preload("res://scripts/close_mesh.gd")
const FLAKES := 44
const MIST := 42
const CRYSTALS := 112
const LIFETIME := 2.36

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
var _loom: Skeleton3D
var _pivots := PackedVector3Array()
var _axes := PackedVector3Array()
var _rates := PackedFloat32Array()
var _starts := PackedInt32Array()
var _foreground := false
# The sample and topology are immutable and shared across both cameras.
static var _seeds := PackedVector3Array()
static var _turn := PackedVector3Array()
static var _spray: MultiMesh
static var _flake: Mesh


class Ejecta extends Node3D:
	var mist := ShaderMaterial.new()
	var shreds := MultiMesh.new()
	var scatter := OmniLight3D.new()

	func _process(_dt: float) -> void:
		var suit := get_parent() as CrewDrift
		if not suit._tracked or suit.seconds_clear() >= LIFETIME:
			hide()
			queue_free()


static func _samples() -> void:
	if _spray != null:
		return
	# Never draw on the battle RNG. All trajectories use this fixed sample.
	var rng := RandomNumberGenerator.new()
	rng.seed = 67927
	var sheet := QuadMesh.new()
	sheet.size = Vector2(2,2)
	_spray = MultiMesh.new()
	_spray.transform_format = MultiMesh.TRANSFORM_3D
	_spray.use_custom_data = true
	_spray.mesh = sheet
	_spray.instance_count = MIST + CRYSTALS
	for i in _spray.instance_count:
		var theta := rng.randf_range(0.0, TAU)
		var r := sqrt(rng.randf_range(0.06, 1.0))
		var source := Vector3(1.84*cos(theta)*r, 1.12*sin(theta)*r, -rng.randf_range(1.6,4.3))
		_spray.set_instance_transform(i, Transform3D(Basis.IDENTITY, source))
		_spray.set_instance_custom_data(i, Color(rng.randf(),rng.randf(),rng.randf(),float(i >= MIST)))
	# Fractured hard shell with a second, folded foil face.
	var m := Parts.new()
	var a := Vector3(-0.52,-0.21,0)
	var b := Vector3(-0.27,0.34,0.12)
	var c := Vector3(0.04,0.33,0.09)
	var d := Vector3(-0.02,-0.29,0)
	for sign_z: float in [-1.0,1.0]:
		m.quad(a,b,c,d,Color(Color("abb3b9"), Parts.PAINT), Vector3.BACK*sign_z)
		m.quad(d,c,Vector3(0.53,0.15,-0.14),Vector3(0.41,-0.13,-0.11),Color(Color("d3b291"),Parts.STEEL),Vector3.BACK*sign_z)
		# Bent backing foil and torn, partially delaminated corners,
		# enough thickness to catch a highlight even at grazing angles.
		m.quad(a,d,d+Vector3(-0.03,0.01,-0.049),a+Vector3(0.01,0.00,-0.033),
			Color(Color("666c6e"),Parts.STEEL), Vector3.DOWN*sign_z)
		m.quad(a,b,Vector3(-0.29,0.32,0.35),Vector3(-0.37,-0.12,0.13),
			Color(Color("838991"),Parts.STEEL),Vector3.LEFT*sign_z)
		m.quad(a,Vector3(-0.37,-0.12,0.13),Vector3(-0.37,-0.13,-0.04),a+Vector3(0.01,0.00,-0.033),
			Color(Color("a47032"),Parts.PAINT),Vector3.DOWN*sign_z)
	_flake = m.build()
	for i in FLAKES:
		_seeds.append(Vector3(rng.randf_range(-1.72,1.72),rng.randf_range(-0.82,1.31),rng.randf_range(0.0,1.0)))
		_turn.append(Vector3(rng.randf_range(-1,1),rng.randf_range(-1,1),rng.randf_range(-1,1)).normalized())


static func _cloud(parent: Node3D, material: ShaderMaterial, chips: MultiMesh, finish: Material) -> void:
	_samples()
	material.shader = preload("res://shaders/cabin_mist.gdshader")
	_batch(parent, _spray, material)
	chips.transform_format = MultiMesh.TRANSFORM_3D
	chips.mesh = _flake
	chips.instance_count = FLAKES
	_batch(parent, chips, finish)


func _init(finish: Material) -> void:
	_cloud(self, _mist, _shreds, finish)
	_spill.omni_range = 3.9
	_spill.light_color = Color("abdfff")
	_spill.position = Vector3(0.57,0.63,-0.22)
	add_child(_spill)
	_lining.material_override = finish
	add_child(_lining)


static func _batch(parent: Node3D, mm: MultiMesh, finish: Material) -> void:
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = finish
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if parent is Ejecta:
		node.custom_aabb = AABB(Vector3(-7,-7,-2),Vector3(14,14,48))
	else:
		node.custom_aabb = AABB(Vector3(-4,-4,-6),Vector3(8,8,9))
	parent.add_child(node)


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
		_rig_wires()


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
	if _lining.visible:
		_flex_wires(age, surge, flow)
	_mist.set_shader_parameter(&"travel", _flow_time)
	_mist.set_shader_parameter(&"density", surge + 0.24 * flow)
	_mist.set_shader_parameter(&"aperture", 0.045 + 0.46 * surge)
	_spill.light_energy = 0.75 * flow + 7.0 * surge
	_fragments(_shreds, age, _impulse)


# Keep both cameras on the same ballistic paths and spin phase. Accelerate
# through the narrowing opening, then preserve the exit tangent in vacuum.
static func _fragments(chips: MultiMesh, age: float, impulse: float, clear := -1.0) -> void:
	var count := 0
	var outside := clear >= 0.0
	if outside or age < 1.0:
		for i in int(FLAKES * impulse):
			var p := _seeds[i]
			var spin := _turn[i]
			var rate := 1.5 + 2.1*p.z
			var u := age*rate - 0.24*absf(spin.y)
			if u <= 0.0 or (not outside and u > 1.2):
				continue
			var h := 1.32 + 0.94*absf(spin.z)
			var v := Vector3(1.32*spin.y,1.47*spin.x,2.0*rate*h)
			var lip := Vector3(p.x*0.22,p.y*0.36,0.12)
			var at := lip + v*((u-1.0)/rate)
			if u < 1.0:
				var q := u*u
				var start := Vector3(p.x,p.y,lip.z-h)
				at = start.lerp(lip,q*(2.0-q)) + v*(q*(q-1.0)/(2.0*rate))
			# The denser panels pick up less speed than paper and film.
			var size := (0.182 - 0.145*p.z)*(0.58+0.56*absf(spin.z))*smoothstep(0.0,0.09,u)
			if outside:
				size *= smoothstep(-0.10,0.08,at.z) * (1.0-smoothstep(1.61+0.42*p.z,LIFETIME,clear))
			else:
				size *= 1.0-smoothstep(1.03,1.2,u)
			if size < 0.001:
				continue
			var rot := Basis(spin, i + age * (6.0 + 20.0*p.z))
			# Long strips, flatter foil and crushed folded panels can share
			# the same topology. Keep each scale in its own rotating frame.
			var shape := Vector3(1.0,0.21+spin.x*spin.x,0.22+1.4*absf(spin.y))
			chips.set_instance_transform(count,Transform3D(rot.scaled_local(shape*size),at))
			count += 1
	chips.visible_instance_count = count


## In the battle viewport the opening coasts in the launch frame. Work
## relative to the interpolated body so neither ship acceleration nor the
## tumbling suit can drag the plume along after the air has escaped.
static func coast(body: CrewDrift, pose: Transform3D) -> void:
	var clear := body.seconds_clear()
	if clear < 0.0 or clear >= LIFETIME:
		return
	var cloud := body.get_node_or_null(^"CabinEjecta") as Ejecta
	if cloud == null:
		cloud = Ejecta.new()
		cloud.name = "CabinEjecta"
		cloud.top_level = true
		cloud.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_cloud(cloud, cloud.mist, cloud.shreds, Parts.finish(Color.WHITE,3.0))
		cloud.scatter.omni_range = 3.4
		cloud.scatter.light_color = Color("a2ceff")
		cloud.add_child(cloud.scatter)
		body.add_child(cloud)
	var relative := body.velocity - body._coast
	var up := body.deck_up()
	var normal := body._start.direction_to(body._exit)
	if normal.is_zero_approx():
		normal = body.outward()
	if absf(up.dot(normal)) > 0.9:
		up = body._rotation.x
	var mouth := pose.origin - relative*clear
	cloud.global_transform = Transform3D(Basis.looking_at(-normal,up),mouth)
	cloud.mist.set_shader_parameter(&"mouth",mouth)
	cloud.mist.set_shader_parameter(&"clearance",clear)
	cloud.mist.set_shader_parameter(&"speed",relative.length())
	_fragments(cloud.shreds,body.age,1.0,clear)
	# Brief cool scatter from sunlit condensate as the warm rim drops out.
	cloud.scatter.position = Vector3(-0.68,1.38,0.88 + 0.94*clear*relative.length())
	cloud.scatter.light_energy = 5.8*smoothstep(0.0,0.49,clear)*(1.0-smoothstep(0.71,1.9,clear))
	cloud.scatter.visible = cloud.scatter.light_energy > 0.005


## Each control marks a corner in the cut. The height of each pulled sheet
## is continuous up to the next split. The folds straighten near the rails.
static func _torn_wall() -> ArrayMesh:
	var m := Parts.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2714
	var cut := PackedVector3Array([
		Vector3(0.91,-0.36,0.027),Vector3(0.83,-0.23,0.08),Vector3(0.811,0.086,0.176),
		Vector3(0.944,0.181,0.029),Vector3(0.874,0.205,0.042),Vector3(0.84,0.542,0.088),
		Vector3(0.756,0.62,0.15),Vector3(0.693,0.83,0.117),Vector3(0.586,0.887,0.064),
		Vector3(0.33,1.157,0.023),Vector3(0.26,1.134,0.115),Vector3(-0.125,1.106,0.165),
		Vector3(-0.20,1.229,0.013),Vector3(-0.375,1.104,0.018),Vector3(-0.58,0.999,0.074),
		Vector3(-0.713,0.733,0.173),Vector3(-0.871,0.67,0.009),Vector3(-0.815,0.424,0.024),
		Vector3(-0.788,0.287,0.093),Vector3(-0.863,0.243,0.012),Vector3(-0.838,-0.05,0.052),
		Vector3(-0.78,-0.109,0.127),Vector3(-0.784,-0.434,0.161),Vector3(-0.927,-0.543,0.01),
		Vector3(-0.703,-0.7,0.029),Vector3(-0.538,-0.92,0.09),Vector3(-0.383,-1.046,0.116),
		Vector3(-0.334,-1.172,0.04),Vector3(0.021,-1.157,0.025),Vector3(0.265,-1.077,0.128),
		Vector3(0.533,-1.014,0.177),Vector3(0.602,-0.981,0.055),Vector3(0.742,-0.729,0.019)
	])
	# From intact paint to the scuffed fold, bright shear, rolled underside,
	# charred core, gasket and the separate cabin liner.
	var layers: Array[Color] = [
		Color(Color("293039"),Parts.PAINT), Color(Color("393735"),Parts.PAINT),
		Color(Color("2b2826"),Parts.PAINT), Color(Color("423e37"),Parts.RUBBER),
		Color(Color("847a69"),Parts.PAINT), Color(Color("101010"),Parts.STEEL),
		Color(Color("030305"),Parts.STEEL), Color(Color("241f18"),Parts.STEEL), Color(Color("625447"),Parts.RUBBER),
		Color(Color("090608"),Parts.STEEL), Color(Color("272527"),Parts.STEEL),
		Color(Color("867c69"),Parts.PAINT)
	]
	var prev := PackedVector3Array()
	var first := PackedVector3Array()
	for i in cut.size():
		var a := cut[i-1]
		var b := cut[i]
		var count := ceili(a.distance_to(b)/0.082)
		for j in count:
			var t := (j + rng.randf_range(0.0,0.5)) / count if j > 0 else 0.0
			var p := a.lerp(b,t)
			var axis := Vector3(p.x,p.y,0)
			var out := axis.normalized()
			var root := axis/maxf(absf(axis.x)/1.105,absf(axis.y)/1.385)
			var edge := p + out * rng.randf_range(-0.013,0.019)
			if j > 0 and rng.randf() < 0.15:
				edge += out * rng.randf_range(0.026,0.066)
			edge.z += rng.randf_range(-0.007,0.007)
			var fold := root.lerp(p,0.41)
			fold.z *= 0.33
			var turn := root.lerp(p,0.78)
			turn.z *= 0.82
			# Keep the far lining independent from local nicks in the outer plate.
			var inner := axis + out * rng.randf_range(-0.043,0.001)
			var core := axis + out * rng.randf_range(0.074,0.114)
			var gasket := axis + out*rng.randf_range(-0.035,0.047) - Vector3.BACK*0.13
			var strip := PackedVector3Array([
				root*3.5, root, fold, turn, edge, edge - Vector3.BACK*0.007,
				core + Vector3.BACK*p.z*0.44, core - Vector3.BACK*0.059,
				gasket, gasket - Vector3.BACK*0.008,
				axis - Vector3.BACK*0.16, inner - Vector3.BACK*0.184, inner - Vector3.BACK*0.19
			])
			if prev.is_empty():
				first = strip
			else:
				_join(m,prev,strip,layers)
				if i in [2,5,7,16,17,20,23,27,31]:
					_peel(m,prev,strip,0.063 if i in [5,16,23] else 0.035)
			prev = strip
	_join(m,prev,first,layers)
	# Broken ends of the spaced shear webs remain inside the exposed core.
	for rib in [Vector3(0.91,0.49,0),Vector3(0.93,0.156,0),Vector3(-0.899,0.478,0),Vector3(-0.91,-0.27,0)]:
		var axis := Vector3.LEFT*signf(rib.x)
		var foot: Vector3 = rib - axis*0.12
		var tip: Vector3 = rib + axis*rng.randf_range(0.072,0.11) + Vector3.UP*rng.randf_range(-0.025,0.052)
		var back := Vector3.FORWARD*0.129
		var edge := tip + back + axis*rng.randf_range(-0.044,0.041)
		for lift in [Vector3.ZERO, Vector3.DOWN*0.006]:
			m.quad(foot+lift,foot+back+lift,edge+lift,tip+lift,Color(Color("343230"),Parts.PAINT),Vector3.UP if lift.is_zero_approx() else Vector3.DOWN)
		m.quad(tip,edge,edge-Vector3.UP*0.006,tip-Vector3.UP*0.006,Color(Color("796f65"),Parts.PAINT),axis)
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


# A few tears leave the bonded backing attached to the folded metal.
# Each flap follows the same bend as its parent, with a frayed free edge.
static func _peel(m: Parts, a: PackedVector3Array, b: PackedVector3Array, width: float) -> void:
	var axis := -a[1].normalized()
	var start := a[5]
	var end := b[5]
	var p := start + axis*(width + (start.z-a[3].z)*0.32) - Vector3.BACK*0.036
	var q := end - b[1].normalized()*(width + (end.z-b[3].z)*0.32) - Vector3.BACK*0.036
	var foil := Color(Color("40372d"),Parts.RUBBER)
	m.quad(start,end,q,p,foil,Vector3.BACK)
	m.quad(start,end,q,p,foil,Vector3.FORWARD)
	m.quad(p,q,q-Vector3.BACK*0.003,p-Vector3.BACK*0.003,Color(Color("776858"),Parts.PAINT),axis)


static func _join(m: Parts, a: PackedVector3Array, b: PackedVector3Array, layers: Array[Color]) -> void:
	var inward := -a[1].normalized()
	for i in layers.size():
		m.quad(a[i],b[i],b[i+1],a[i+1],layers[i],Vector3.BACK if i < 4 else inward)


# One skinned mesh, created only when a departing suit crosses this wall.
# The bind pose is in breach coordinates. Each joint owns successive rows
# of a tube, including the ferrule on the last section of each loose end.
func _rig_wires() -> void:
	_loom = Skeleton3D.new()
	_lining.add_child(_loom)
	var m := Parts.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4592
	_harness(m,rng,Vector3(-0.89,0.847,-0.082),Vector3(-0.513,0.766,-0.079),
		Vector3(-0.644,0.694,0.185),Vector3(-0.587,0.594,0.148),0.015,true)
	_harness(m,rng,Vector3(0.953,0.645,-0.086),Vector3(0.676,0.437,0.129),
		Vector3(0.693,0.298,0.122),Vector3(0.972,0.032,-0.052),0.009,false)
	_harness(m,rng,Vector3(0.394,-1.152,-0.073),Vector3(0.31,-0.92,0.038),
		Vector3(0.511,-0.901,0.163),Vector3(0.425,-0.895,0.202),0.012,true)
	# Attach weights before the first upload to avoid a GPU readback.
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = m._v
	arrays[Mesh.ARRAY_NORMAL] = m._n
	arrays[Mesh.ARRAY_TEX_UV] = m._uv
	arrays[Mesh.ARRAY_COLOR] = m._c
	arrays[Mesh.ARRAY_INDEX] = m._idx
	_starts.append(m._v.size())
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	bones.resize(m._v.size()*4)
	weights.resize(bones.size())
	for i in _loom.get_bone_count():
		for j in range(_starts[i],_starts[i+1]):
			bones[j*4] = i
			weights[j*4] = 1.0
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var wires := MeshInstance3D.new()
	wires.mesh = mesh
	wires.skeleton = NodePath("..")
	wires.material_override = _lining.material_override
	_loom.add_child(wires)


func _hinge(m: Parts, parent: int, pivot: Vector3, axis: Vector3, rate: float) -> int:
	var i := _loom.add_bone("Joint%d" % _pivots.size())
	if parent >= 0:
		_loom.set_bone_parent(i,parent)
	_starts.append(m._v.size())
	_pivots.append(pivot)
	_axes.append(axis)
	_rates.append(rate)
	return i


# Damped response to the initial blast plus the remaining pressure load.
# Use breach age so a paused camera or a late cut never replays the kick.
func _flex_wires(age: float, surge: float, flow: float) -> void:
	var force := 0.64*surge + 0.31*flow
	var rebound := _impulse*exp(-3.1*age)
	for i in _pivots.size():
		var axis := _axes[i]
		var bend := force - 0.64*rebound*cos(_rates[i]*age)
		var rot := Basis(axis.normalized(),axis.length()*bend)
		_loom.set_bone_pose(i,Transform3D(rot,_pivots[i] - rot*_pivots[i]))


func _harness(m: Parts, rng: RandomNumberGenerator, a: Vector3, b: Vector3,
		c: Vector3, d: Vector3, radius: float, torn: bool) -> void:
	var sheath := Color(Color("241e1b" if torn else "403227"),Parts.RUBBER)
	var normal := Vector3.BACK
	var tangent := Vector3.ZERO
	# The intact loop can only twist around the line between its two clamps.
	# The two severed jackets instead bend in the direction of the outflow.
	var axis := (d-a).cross(Vector3.BACK).normalized()
	var rate := 0.25/radius
	var parent := _hinge(m,-1,a,axis*0.038 if torn else a.direction_to(d)*0.27,rate)
	const STEPS := 13
	for i in STEPS+1:
		var t := float(i)/STEPS
		var center := a.bezier_interpolate(b,c,d,t)
		if torn and i > 1:
			var hinge := a.bezier_interpolate(b,c,d,float(i-1)/STEPS)
			parent = _hinge(m,parent,hinge,axis*0.034,rate*(1.0+0.35*t))
		tangent = a.bezier_derivative(b,c,d,t).normalized()
		normal = normal.slide(tangent).normalized()
		var across := tangent.cross(normal)
		var points := PackedVector3Array()
		var normals := PackedVector3Array()
		for j in 9:
			var n := normal*cos(TAU*j/8) + across*sin(TAU*j/8)
			points.append(center + n*radius)
			normals.append(n)
		m.row(points,normals,sheath,t,i==0)
	if not torn:
		return
	m.pipe(d-tangent*0.025,d-tangent*0.016,radius*1.075,Color("8b7764"),Parts.PAINT)
	var insulation := [Color("7f361c"),Color("856d47"),Color("282935"),Color("666a69")]
	for k in insulation.size():
		var splay := normal*cos(TAU*k/4) + tangent.cross(normal)*sin(TAU*k/4)
		var start := d + splay*radius*0.52 - tangent*0.004
		var kink := start + tangent*rng.randf_range(0.02,0.047) + splay*rng.randf_range(0.004,0.013)
		var wire := kink + (tangent+splay*rng.randf_range(-0.22,0.59))*rng.randf_range(0.012,0.075)
		var tip := wire + (kink.direction_to(wire) + normal*rng.randf_range(-0.35,0.35))*rng.randf_range(0.006,0.031)
		var flex := tangent.cross(Vector3.BACK + splay*0.38).normalized()
		_hinge(m,parent,start,flex*0.54,clampf(4.8/start.distance_to(tip),35.0,75.0))
		m.pipe(start,kink,radius*0.26,insulation[k],Parts.RUBBER,6)
		m.pipe(kink,wire,radius*0.26,insulation[k],Parts.RUBBER,6)
		m.pipe(wire,tip,radius*0.127,Color("aa6a47"),Parts.STEEL,5)
