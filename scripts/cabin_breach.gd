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
static var _wall_mesh: ArrayMesh
static var _outer_mesh: ArrayMesh


class Ejecta extends Node3D:
	var mist := ShaderMaterial.new()
	var shreds := MultiMesh.new()
	var scatter := OmniLight3D.new()
	var shell: MeshInstance3D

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
		# The wires keep the cabin finish. Only the panel has a layered section.
		_lining.material_override = null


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
static func coast(body: CrewDrift, pose: Transform3D, through := false) -> void:
	var clear := body.seconds_clear()
	if clear < 0.0 or clear >= LIFETIME:
		return
	var cloud := body.get_node_or_null(^"CabinEjecta") as Ejecta
	if cloud == null:
		cloud = Ejecta.new()
		cloud.name = "CabinEjecta"
		# Carry the *same* fracture into the battle view. This skin has
		# finite edges so space opens up behind the folded side channels.
		if through and clear < 0.35:
			cloud.shell = MeshInstance3D.new()
			cloud.shell.mesh = _torn_wall(true)
			cloud.add_child(cloud.shell)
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
	if cloud.shell != null:
		# The freed sheet keeps the launch frame until the trailing boots
		# clear. Its slow roll continues as the camera arcs over the rim.
		var elapsed := maxf(0.0, clear - 0.24)
		var drift := elapsed - 0.16 * (1.0 - exp(-elapsed / 0.16))
		cloud.shell.basis = Basis(Vector3(-0.38,0.9,0.25).normalized(), drift*0.56)
		cloud.shell.position = Vector3(-0.88,-0.74,-0.28) * drift
	cloud.mist.set_shader_parameter(&"mouth",mouth)
	cloud.mist.set_shader_parameter(&"clearance",clear)
	cloud.mist.set_shader_parameter(&"speed",relative.length())
	_fragments(cloud.shreds,body.age,1.0,clear)
	# The first flakes pick up the red work lamps. As the plume
	# expands beyond the shadow of the hull it scatters daylight.
	var clear_hull := smoothstep(0.12,0.97,clear)
	cloud.scatter.light_color = Color("ff8151").lerp(Color("b3dafe"),clear_hull)
	cloud.scatter.position = Vector3(-0.68,1.38,0.88 + (0.58+0.36*clear_hull)*clear*relative.length())
	cloud.scatter.light_energy = 6.2*smoothstep(0.0,0.39,clear)*(1.0-smoothstep(0.88,2.16,clear))
	cloud.scatter.visible = cloud.scatter.light_energy > 0.005


## Each control marks a corner in the cut. The height of each pulled sheet
## is continuous up to the next split. The folds straighten near the rails.
static func _torn_wall(outer := false) -> ArrayMesh:
	var stored := _outer_mesh if outer else _wall_mesh
	if stored != null:
		return stored
	var m := Parts.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2714
	# The seam unzips along the right channel and the lower left
	# corner. Across the web it tears diagonally. Keep the corners
	# in winding order so the folds can run out to the intact frame.
	var cut := PackedVector3Array([
		Vector3(0.908,-0.382,0.064),Vector3(0.787,-0.241,0.216),Vector3(0.809,0.098,0.192),
		Vector3(0.976,0.142,0.021),Vector3(0.866,0.213,0.061),Vector3(0.854,0.53,0.118),
		Vector3(0.791,0.582,0.19),Vector3(0.937,0.831,0.052),Vector3(0.925,1.12,0.031),
		Vector3(0.573,1.089,0.094),Vector3(0.446,1.198,0.046),Vector3(0.319,1.031,0.215),
		Vector3(-0.132,1.069,0.148),Vector3(-0.221,1.225,0.028),Vector3(-0.435,1.215,0.02),
		Vector3(-0.556,0.905,0.158),Vector3(-0.884,0.611,0.031),Vector3(-0.827,0.421,0.04),
		Vector3(-0.779,0.302,0.163),Vector3(-0.911,0.271,0.034),Vector3(-0.88,-0.052,0.06),
		Vector3(-0.746,-0.122,0.188),Vector3(-0.76,-0.443,0.206),Vector3(-0.963,-0.602,0.025),
		Vector3(-0.951,-1.048,0.029),Vector3(-0.726,-1.062,0.086),Vector3(-0.644,-1.174,0.043),
		Vector3(-0.301,-1.172,0.039),Vector3(-0.202,-1.046,0.131),Vector3(0.292,-1.057,0.199),
		Vector3(0.475,-1.017,0.145),Vector3(0.574,-0.818,0.223),Vector3(0.946,-0.557,0.02)
	])
	# The relief runs continuously from the jamb into the pulled face.
	# The bonded sheets behind it break along independent contours.
	var layers: Array[Color] = [
		Color(Color("333b44"),0.34), Color(Color("454b50"),0.34),
		Color(Color("454b50"),0.34), Color(Color("454b50"),0.34),
		Color(Color("454b50"),0.34), Color(Color("454b50"),0.34),
		Color(Color("b4a695"),0.46), Color(Color("554b43"),0.46),
		Color(Color("14141b"),0.55), Color(Color("867a61"),0.77),
		Color(Color("3f3b32"),0.55), Color(Color("292726"),0.65),
		Color(Color("847761"),0.77), Color(Color("251c18"),0.55),
		Color(Color("120f13"),0.55), Color(Color("635547"),0.46),
		Color(Color("232328"),0.55), Color(Color("918a78"),0.46)
	]
	var strips: Array[PackedVector3Array] = []
	var loose := PackedFloat32Array()
	var distance := PackedFloat32Array()
	var length := 0.0
	for i in cut.size():
		var a := cut[i-1]
		var b := cut[i]
		var count := ceili(a.distance_to(b) / 0.049)
		for j in count:
			var t := (j + rng.randf_range(-0.25,0.25)) / count if j > 0 else 0.0
			var p := a.lerp(b,t)
			var axis := Vector3(p.x,p.y,0)
			var out := axis.normalized()
			var root := axis / maxf(absf(axis.x)/1.105,absf(axis.y)/1.385)
			var u := length + a.distance_to(b) * t
			var roll := sin(15.0*u + 1.4*sin(u*11.0)) * 0.017
			var tooth := rng.randf_range(-0.009,0.013)
			if j > 0 and rng.randf() < 0.13:
				tooth += rng.randf_range(0.022,0.056)
			var edge := p + out * tooth + Vector3.BACK * (tooth*0.68 + roll)
			var tip := edge - Vector3.BACK * rng.randf_range(0.006,0.011)
			var rim := tip + out * (0.012 + 0.63*tooth) - Vector3.BACK*0.008
			var base := axis + out * (0.026 + roll*0.41) + Vector3.BACK*p.z*0.49
			var core := axis + out * rng.randf_range(0.065,0.094)
			var gasket := axis + out * (rng.randf_range(-0.022,0.022)+roll*0.78) - Vector3.BACK*0.13
			var inner := axis + out * (rng.randf_range(-0.035,-0.005)+roll*0.75)
			var edge_scale := 1.29 + 0.092*sin(u*6.32) + 0.032*sin(u*25.8) + tooth*1.22
			var flange := root*edge_scale + Vector3.BACK*(0.162*sin(u*4.92) - 0.11)
			var strip := PackedVector3Array([flange if outer else root*3.5, root])
			for f: float in [0.28,0.54,0.77,0.92]:
				# Draw in the shoulder behind a deep nick, so the last
				# row of paint never doubles back through the shear.
				var q := root.lerp(p + out*maxf(0.0,tooth), f)
				q.z *= f * (1.0 + sin(f*PI)*0.26)
				q.z += roll * f + sin(31.0*u + f*2.9) * f * 0.006
				strip.append(q)
			strip.append_array(PackedVector3Array([
				edge, tip, rim, base, base - Vector3.BACK*0.009,
				core + Vector3.BACK*p.z*0.16, core - Vector3.BACK*0.061,
				gasket + out*0.007 + Vector3.BACK*0.011,
				gasket, gasket - Vector3.BACK*0.009, axis - Vector3.BACK*0.16,
				inner - Vector3.BACK*0.183, inner - Vector3.BACK*0.19
			]))
			strips.append(strip)
			distance.append(u)
			loose.append(0.066 if i in [5,16,23] else 0.038 if i in [2,7,17,20,27,31] else 0.0)
		length += a.distance_to(b)
	distance.append(length)
	for i in strips.size():
		_join(m,strips,i,layers,distance[i],distance[i+1])
		if outer:
			# Exposed returns curl down under the panel. The core shows
			# when the camera looks back across the sheared edge.
			var a := strips[i][0]
			var b := strips[(i+1)%strips.size()][0]
			var axis := Vector3(a.x,a.y,0).normalized()
			var fold := Vector3.FORWARD*0.108
			m.quad(a,b,b+fold,a+fold,Color(Color("887967"),Parts.STEEL),axis)
			m.quad(a+fold,b+fold,strips[(i+1)%strips.size()][-1],strips[i][-1],Color(Color("302e2e"),Parts.PAINT),Vector3.FORWARD)
		if loose[i] > 0.0:
			_peel(m,strips[i],strips[(i+1) % strips.size()],loose[i])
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
	if outer:
		_returns(m)
	var skin := ShaderMaterial.new()
	skin.shader = preload("res://shaders/cabin_lining.gdshader")
	skin.set_shader_parameter(&"coating", preload("res://assets/finishes/blue_metal_plate_diff_1k.jpg"))
	skin.set_shader_parameter(&"grain", preload("res://assets/finishes/blue_metal_plate_rough_1k.jpg"))
	stored = m.build()
	stored.surface_set_material(0, skin)
	if outer:
		_outer_mesh = stored
	else:
		_wall_mesh = stored
	return stored


## The casing is deeper than the pressure skin. End the stiffeners at
## different distances behind the gash, with the lower one still carrying
## two lengths of the severed return line.
static func _returns(m: Parts) -> void:
	var graphite := Color("222830")
	var alloy := Color("767572")
	for side: float in [-1.0, 1.0]:
		var heel := Vector3(1.246*side,0,-0.21)
		m.box(heel,Vector3(0.252,3.25,0.28),graphite,Parts.PAINT,0.03)
		for i in 3:
			var length := 0.65+1.24*absf(sin(2.42*i+side))
			var rib := heel+Vector3(0,(i-1)*1.327,-0.46*length)
			var rot := Basis(Vector3.UP,-0.28*side)*Basis(Vector3.RIGHT,0.15*(i-1))
			m.box(rib,Vector3(0.19,0.235,length),graphite,Parts.PAINT,0.018,rot)
			for lip: float in [-1.0,1.0]:
				m.box(rib+rot.y*lip*0.122,Vector3(0.342,0.033,length*1.08),alloy,Parts.STEEL,0.008,rot)
			for v in 4:
				m.box(rib+rot*Vector3(side*0.1,0,length*(v-1.5)*0.27),Vector3(0.07,0.188,0.054),alloy,Parts.STEEL)
			# An outboard bracket carries the next section of the skin.
			var at := heel + Vector3(side*0.42,1.327*(i-1),-0.25)
			var twist := Basis(Vector3.UP,side*0.51)*Basis(Vector3.BACK,0.08*(i-1))
			m.box(at,Vector3(1.03,0.194,0.204),graphite,Parts.PAINT,0.01,twist)
			m.box(at+twist.y*0.11,Vector3(1.178,0.043,0.242),alloy,Parts.STEEL,0.007,twist)
		for j in 2:
			var pivot := heel + Vector3(0.074*side,-1.15+j*0.085,0)
			var a := pivot
			for k in 17:
				var u := (k+1)/17.0
				var b := pivot + Vector3(side*(u*1.41+0.14*sin(u*PI)),u*(0.88+0.3*j)-0.4*sin(u*TAU),-u*0.61)
				m.pipe(a,b,0.028,Color("8f5334") if j==0 else graphite,Parts.RUBBER,8)
				a = b


# A bent leaf of the insulating blanket hangs from the back of the skin.
# It carries a second crumpled fold and an exposed foil edge.
static func _peel(m: Parts, a: PackedVector3Array, b: PackedVector3Array, width: float) -> void:
	var axis := -a[1].normalized()
	var start := a[8]
	var end := b[8]
	var foil := Color(Color("968060"),0.77)
	var backing := Color(Color("272321"),0.55)
	for k in 2:
		var dir := axis * (0.73 if k == 0 else 0.32) + Vector3.FORWARD*(0.32 if k == 0 else 0.64)
		var p := start + dir * width * (0.82 + 0.35*sin(a[6].x*128.0))
		var q := end + dir * width * (0.82 + 0.35*sin(b[6].y*115.0))
		m.quad(start,end,q,p,foil,Vector3.BACK)
		m.quad(start,end,q,p,backing,Vector3.FORWARD)
		start = p
		end = q
	var dz := Vector3.BACK*0.003
	m.quad(start,end,end-dz,start-dz,Color(Color("aba18c"),0.46),axis)


# Share the shading normal along the roll, keeping a sharp crease
# between dissimilar layers. Both texture coordinates are in metres.
static func _join(m: Parts, strips: Array[PackedVector3Array], i: int,
		layers: Array[Color], u: float, v: float) -> void:
	var a := strips[i]
	var b := strips[(i+1) % strips.size()]
	var before := strips[i-1]
	var after := strips[(i+2) % strips.size()]
	var inward := -a[1].normalized()
	for k in layers.size():
		var tint := layers[k]
		if k >= 6:
			m.quad(a[k],b[k],b[k+1],a[k+1],tint,inward)
			continue
		var j := k+1
		var left := (b[k]-before[k]).cross(a[j]-a[k]).normalized()
		var right := (after[k]-a[k]).cross(b[j]-b[k]).normalized()
		if left.z < 0.0:
			left = -left
		if right.z < 0.0:
			right = -right
		var index := m._v.size()
		m._point(a[k],left,Vector2(u,a[k].distance_to(a[6])),tint)
		m._point(b[k],right,Vector2(v,b[k].distance_to(b[6])),tint)
		m._point(b[j],right,Vector2(v,b[j].distance_to(b[6])),tint)
		m._point(a[j],left,Vector2(u,a[j].distance_to(a[6])),tint)
		m._face(index,index+1,index+2,index+3)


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
