extends "res://scripts/close_mesh.gd"
## One skinned surface for the near suit's sleeves, legs and joint fittings.
## Each side uses the existing upper arm, forearm, thigh, shin and boot poses.
const SIDES := 24
const SOLE := 0.3
const FABRIC := 0.4
const TROUSER := 0.5
const GASKET := Color("151a20")
const ALLOY := Color("778088")
const CARBON := Color("363b40")
const SHOULDER := PAINT + 0.025
static var _pattern: ArrayMesh
static var _digits: ImageTexture
var _skin := PackedVector2Array()


# Direction of the corneal pole in helmet-space millimetres, lid closure
# and expression. Negative values lift the brows, positive values draw
# them together. Use simulation time so a replay can hold a blink.
static func gaze(time: float, offset: float, yaw: float, pitch: float,
		concentration: float, limp: bool, strain := 0.0) -> Vector4:
	if limp:
		return Vector4(0.0,0.0,1.0,0.0)
	# Vary the length of a fixation without accumulating mutable timers.
	var scan := time*1.31+0.21*sin(2.2*time+offset)+0.13*sin(3.1*time)
	var index := floorf(scan)
	var phase := scan-index
	var shift := smoothstep(0.0,0.093,phase)
	var first := _fixation(index-1.0,offset)
	var next := _fixation(index,offset)
	var aim := first.lerp(next,shift)
	# A small refixation after a long sweep, then drift during the hold.
	aim += (next-first)*0.063*shift*(1.0-smoothstep(0.14,0.21,phase))
	aim += Vector2(sin(7.1*time),cos(8.6*time))*0.071
	aim *= (1.0-0.81*concentration)*(1.0-0.28*strain)
	aim.x += 3.35*yaw
	aim.y -= 3.1*pitch+0.64*concentration
	# Lids close quickly and relax slowly. Stagger the interval and the
	# occasional second blink independently of the scan.
	var beat := time+offset+0.41*sin(0.97*time+offset)
	var period := 3.54+0.51*cos(offset)
	var t := fposmod(beat-0.69,period)
	var blink := _blink(t)
	if cos(floorf((beat-0.69)/period)*2.8+offset)>0.85:
		blink += 0.84*_blink(t-0.29)
	# The brow follows a large change of focus more slowly than the
	# iris, then settles. Keep this reflex small on a nearby task.
	var orient := smoothstep(1.55,3.85,first.distance_to(next))
	orient *= smoothstep(0.012,0.29,phase)*(1.0-smoothstep(0.34,0.83,phase))
	var breath := sin(time*2.3+0.16*sin(time*0.75))
	var attention := (0.57+0.18*cos(offset))*orient*(1.0-concentration)
	var exertion := 0.34*concentration+0.58*strain
	var expression := exertion-attention+(0.095+0.060*strain)*breath
	return Vector4(clampf(aim.x,-4.3,4.3),clampf(aim.y,-5.4,2.8),blink,clampf(expression,-1.0,1.0))


static func _fixation(index: float, offset: float) -> Vector2:
	var x := 1.73*sin(index*2.13+offset)+0.77*cos(index*0.92)
	var y := 0.76*cos(index*1.63+offset)+0.46*sin(index*2.91)
	return Vector2(x,y)


static func _blink(t: float) -> float:
	return smoothstep(0.0,0.051,t)*(1.0-smoothstep(0.076,0.184,t))


# Print the roster number with the same strokes used on the ship.
# Pad each character to retain its own border in the mipmaps.
static func _labels() -> ImageTexture:
	if _digits == null:
		var img := Image.create(320,64,false,Image.FORMAT_L8)
		for i in 10:
			var strokes: Array = ShipDefs.GLYPHS[str(i)]
			for j in range(0,strokes.size(),4):
				var a := Vector2(strokes[j],strokes[j+1])
				var b := Vector2(strokes[j+2],strokes[j+3])
				for k in 41:
					var t := a.lerp(b,k/40.0)
					img.fill_rect(Rect2i(32*i+5+roundi(t.x*6),47-roundi(t.y*7),4,5),Color.WHITE)
		img.generate_mipmaps()
		_digits = ImageTexture.create_from_image(img)
	return _digits


func fitted(plate: Color, cloth: Color, trim: Color, stripe := Color.WHITE, slot := 0) -> MeshInstance3D:
	if _pattern == null:
		_cut(-1.0,0)
		_cut(1.0,5)
		var data := []
		data.resize(Mesh.ARRAY_MAX)
		data[Mesh.ARRAY_VERTEX] = _v
		data[Mesh.ARRAY_NORMAL] = _n
		data[Mesh.ARRAY_COLOR] = _c
		data[Mesh.ARRAY_TEX_UV] = _uv
		data[Mesh.ARRAY_TEX_UV2] = _skin
		data[Mesh.ARRAY_INDEX] = _idx
		_pattern = ArrayMesh.new()
		_pattern.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
		_pattern.custom_aabb = AABB(Vector3.ONE * -1.35,Vector3.ONE * 2.7)
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/suit_garment.gdshader")
	m.set_shader_parameter(&"twill",preload("res://assets/finishes/denim_fabric_03_nor_gl_1k.jpg"))
	m.set_shader_parameter(&"wear",preload("res://scripts/hull_finish.gd").noise_map())
	m.set_shader_parameter(&"plate",plate)
	# The stripe comes from the wearer's original assignment. The helmet
	# and arm kit therefore stay paired through reassignment or ejection.
	var role: Variant = CrewRig.STRIPE.find_key(stripe)
	var facing := plate
	match role:
		"pilot": facing = plate.lerp(Color("b5b1ab"),0.89)
		"engineer": facing = plate.lerp(Color("ad6930"),0.82)
		"captain", "gunner": facing = plate.darkened(0.35)
	m.set_shader_parameter(&"facing",facing)
	# Cut back the pilot's outer sleeve for the couch. Give maintenance
	# suits a longer abrasion panel, and the gunner more padding.
	var cut := Vector2.ZERO
	match role:
		"pilot": cut = Vector2(-0.016,0.066)
		"engineer": cut = Vector2(0.012,0.088)
		"gunner": cut = Vector2(0.007,-0.048)
		"captain": cut = Vector2(-0.006,0.0)
	m.set_shader_parameter(&"shoulder_cut",cut)
	m.set_shader_parameter(&"command",role == "captain")
	# Maintenance crews see more abrasion at the elbow and cuff. Stagger
	# older repairs across sides, even between suits of the same issue.
	var service := 0.71 if role in ["engineer","crew"] else 0.26
	m.set_shader_parameter(&"service",service+0.25*sin(slot*1.86+0.45))
	# Use the same fit for the wearer's liner and outer garment. Older
	# liners fade toward grey on the creases.
	var fit := cos(slot*1.51+1.4)
	m.set_shader_parameter(&"cloth",cloth.lightened(0.027*(1.0-fit)))
	m.set_shader_parameter(&"trim",trim)
	m.set_shader_parameter(&"digits",_labels())
	m.set_shader_parameter(&"badge",stripe)
	m.set_shader_parameter(&"roster",float(slot+1))
	m.set_shader_parameter(&"fit",fit)
	var part := MeshInstance3D.new()
	part.mesh = _pattern
	part.material_override = m
	return part


static func joint(palette: PackedVector4Array, index: int, rot: Basis, p: Vector3) -> void:
	var i := index*3
	palette[i] = Vector4(rot.x.x,rot.x.y,rot.x.z,p.x)
	palette[i+1] = Vector4(rot.y.x,rot.y.y,rot.y.z,p.y)
	palette[i+2] = Vector4(rot.z.x,rot.z.y,rot.z.z,p.z)


func _bind(index: int, blend := 0.0) -> void:
	while _skin.size() < _v.size():
		_skin.append(Vector2(index,blend))


## Compute normals across successive cross sections, sharing the seam normal
## while allowing UV to wrap. Fabric rows span both links of a joint.
func _loft(rings: Array[PackedVector3Array], color: Color, bone := -1, pivot := 0.0) -> void:
	for j in rings.size():
		var pts := rings[j]
		var norm := PackedVector3Array()
		var above := rings[maxi(j-1,0)]
		var below := rings[mini(j+1,rings.size()-1)]
		for i in SIDES + 1:
			var edge := pts[(i+1)%SIDES] - pts[posmod(i-1,SIDES)]
			norm.append(edge.cross(below[i]-above[i]).normalized())
		var d := -pts[0].y
		row(pts,norm,color,d if bone >= 0 else float(j)/(rings.size()-1),j==0)
		if bone >= 0:
			_bind(bone,smoothstep(pivot-0.096,pivot+0.096,d))


## Tapered fabric tube. Bias-cut folds gather above and below the joint
## and flatten where the stitched upper-arm band constrains the fabric.
func _sleeve(side: float, bone: int, leg: bool) -> void:
	var rings: Array[PackedVector3Array] = []
	var pivot := 0.410 if leg else 0.302
	var steps := 80 if leg else 60
	for j in steps+1:
		var d := lerpf(0.012,0.81 if leg else 0.576,float(j)/steps)
		var joint_d := absf(d-pivot)
		var radius := (0.105 if leg else 0.084) - (0.023 if leg else 0.017)*smoothstep(0.07,0.81 if leg else 0.53,d)
		var joint_weight := 1.0 - smoothstep(0.047,0.195,joint_d)
		var band := 0.0 if leg else 1.0 - smoothstep(0.013,0.031,absf(d-0.126))
		var pts := PackedVector3Array()
		for i in SIDES+1:
			var a := TAU*i/SIDES
			var bias := d + 0.013*sin(a*2.0+side+d*16.0) + 0.006*cos(a*3.0-d*19.0)
			var fold := sin(117.0*bias + 1.8*cos(d*15.0+side)) + 0.32*sin(198.0*bias)
			# Shallow drape in the cut. The material adds the local crease
			# pattern from the two limb orientations as the wearer moves.
			var r := radius + (0.0011 + 0.0019*joint_weight)*fold*(1.0-band)
			r += 0.001*band + 0.0018*cos(a*3.0 + d*14.0)
			r += 0.0016*joint_weight*cos(163.0*d + 1.64*cos(a) + 0.46*sin(a*3.0))
			# The sleeve turns inward under the palm gasket. Leave the
			# pressure seal seated when the hand turns around the grips.
			if not leg:
				# Loft the reinforcement to its stitched outline. The extra
				# layer bridges the folds beneath it, with a rolled hem.
				var span := acos(clampf(side*cos(a),-1.0,1.0))*0.55/TAU
				var edge := Vector2(maxf(span-0.049,0.0),maxf(joint_d-0.053,0.0)).length()-0.027
				var patch := 1.0-smoothstep(-0.012,0.009,edge)
				r = lerpf(r,radius+0.0054+0.0016*cos(28.0*joint_d),patch*0.88)
				r += 0.0026*(1.0-smoothstep(0.002,0.015,absf(edge+0.005)))
				r *= 1.0 - 0.86*smoothstep(0.546,0.576,d)
			else:
				r *= 1.0 - 0.17*smoothstep(0.69,0.803,d)
			pts.append(Vector3(cos(a)*r,-d,sin(a)*r))
		rings.append(pts)
	_loft(rings,Color(Color.WHITE,TROUSER if leg else FABRIC),bone,pivot)


## Profile tuples contain the distance from the articulation and the
## two cross-section radii. A signed slope follows the toe of the boot.
func _shell(profile: Array, color: Color, shift := Vector3.ZERO, slope := 0.0) -> void:
	var rings: Array[PackedVector3Array] = []
	if shift.z > 0.0:
		profile.push_front(Vector3(profile.front().x,0.0001,0.0001))
		profile.append(Vector3(profile.back().x,0.0001,0.0001))
	for p: Vector3 in profile:
		var pts := PackedVector3Array()
		for i in SIDES+1:
			var theta := TAU*i/SIDES
			var x := cos(theta)
			var z := sin(theta)
			var bevel := 0.72 if slope != 0.0 else 0.9
			var dx := p.y*signf(x)*pow(absf(x),bevel)
			var dz := p.z*signf(z)*pow(absf(z),bevel)
			pts.append(shift+Vector3(dx,-p.x-dx*slope,dz))
		rings.append(pts)
	_loft(rings,color)


func _collar(d: float, radius: float, side: float) -> void:
	_shell([Vector3(d+0.01,radius-0.007,radius-0.007),Vector3(d+0.028,radius-0.012,radius-0.012),
		Vector3(d+0.036,0.031,0.031),Vector3(d+0.037,0.005,0.005)],Color(GASKET,RUBBER))
	_shell([Vector3(d-0.029,radius-0.018,radius-0.018),Vector3(d-0.023,radius,radius),
		Vector3(d+0.019,radius,radius),Vector3(d+0.024,radius-0.019,radius-0.019)],Color(GASKET,RUBBER))
	for edge: float in [-1.0,1.0]:
		var y := d+0.014*edge
		var r := radius+0.002
		_shell([Vector3(y-0.004,r-0.004,r-0.004),Vector3(y-0.003,r,r),
			Vector3(y+0.003,r,r),Vector3(y+0.004,r-0.003,r-0.003)],Color(ALLOY,STEEL))
	for i in 5:
		var turn := Basis(Vector3.UP,i*TAU/5.0+0.15*side)
		var lock := Vector3.DOWN*d+turn.z*(radius+0.001)
		box(lock,Vector3(0.028,0.019,0.009),CARBON,RUBBER,0.003,turn)
		box(lock+turn.z*0.005,Vector3(0.018,0.006,0.003),ALLOY,STEEL,0.001,turn)


## Shape the heel, instep and toe box as one upper. The small toe slopes
## back towards the ankle and the rubber sole sits under the toe guard.
## Each section gives its height, half width and aft/forward limits.
func _boot(side: float) -> void:
	var rings: Array[PackedVector3Array] = []
	for section: Vector4 in [
		Vector4(0.075,0.046,-0.058,0.062), Vector4(0.053,0.069,-0.072,0.074),
		Vector4(0.018,0.072,-0.082,0.102), Vector4(-0.009,0.073,-0.089,0.151),
		Vector4(-0.029,0.073,-0.092,0.188), Vector4(-0.062,0.074,-0.093,0.199),
		Vector4(-0.083,0.072,-0.09,0.194)]:
		var pts := PackedVector3Array()
		for i in SIDES+1:
			var a := TAU*i/SIDES
			var x := cos(a)
			var z := sin(a)
			var u := 0.5 + 0.5*signf(z)*pow(absf(z),0.58)
			var width := section.y*(0.89+0.13*u)
			pts.append(Vector3(width*signf(x)*pow(absf(x),0.61)-side*0.009*u*u,
				section.x,lerpf(section.z,section.w,u)))
		rings.append(pts)
	_loft(rings,Color(GASKET,RUBBER))
	var toe := Vector3(-side*0.006,0,0.143)
	_shell([Vector3(-0.009,0.036,0.029),Vector3(-0.003,0.061,0.049),
		Vector3(0.017,0.071,0.059),Vector3(0.053,0.074,0.064),
		Vector3(0.068,0.071,0.061),Vector3(0.073,0.064,0.055)],
		Color(Color.WHITE,PAINT),toe,side*0.076)
	# Two cinches follow the slope of the tongue. The buckle is outboard.
	var angle := Basis(Vector3.RIGHT,0.58)
	for i in 2:
		var tab := Vector3(0,0.045-i*0.026,0.075+i*0.037)
		box(tab,Vector3(0.131,0.021,0.028),CARBON,RUBBER,0.006,angle)
		box(tab+angle.y*0.011,Vector3(0.058,0.005,0.019),ALLOY,STEEL,0.002,angle)
		box(tab+angle.x*side*0.06,Vector3(0.018,0.032,0.031),GASKET,RUBBER,0.005,angle)
	box(Vector3(0,-0.04,-0.071),Vector3(0.119,0.065,0.047),CARBON,RUBBER,0.016)
	_outsole(side)


## The heel and toe faces sit at the same rolling contacts as
## CrewRig._footprint(). Recess the instep and stagger the intermediate
## cleats so the rubber can flex between them.
func _outsole(side: float) -> void:
	var rings: Array[PackedVector3Array] = []
	# Height and contour inset in millimetres, beginning inside the upper.
	for section: Vector2 in [Vector2(-61,12),Vector2(-72,0),Vector2(-78,0),
			Vector2(-81,3),Vector2(-84,1),Vector2(-92,0),Vector2(-102,2),Vector2(-106,7)]:
		var pts := PackedVector3Array()
		for i in SIDES+1:
			var angle := TAU*i/SIDES
			var x := cos(angle)
			var z := sin(angle)
			var u := signf(z)*pow(absf(z),0.55)
			var arch := 1.0-smoothstep(0.03,0.53,absf(u+0.26))
			var width := 77.0+3.0*u-section.y-arch*(8.0-4.0*x*side)
			var center := -side*(2.0+6.0*smoothstep(0.1,1.0,u))
			pts.append(Vector3(center+width*signf(x)*pow(absf(x),0.53),
				section.x,54.0+u*(154.0-section.y))*0.001)
		rings.append(pts)
	_loft(rings,Color(CARBON,SOLE))
	var face := Basis(Vector3.RIGHT,PI*0.5)
	# Separate bottom facing so the rim can stay round.
	var center := Vector3(-0.002*side,-0.106,0.054)
	for i in SIDES:
		_tri_sole(center,rings.back()[i],rings.back()[i+1])
	var pitch := 0.004
	var inset := pitch*0.54  # front bevel of a lug
	for row_index in 9:
		var end := row_index == 0 or row_index == 8
		var z := lerpf(-0.071,0.179,row_index/8.0)
		var x := -side*(0.002+0.006*smoothstep(0.07,0.17,z))
		if end:
			box(Vector3(x,-0.114,z),Vector3(0.083,0.028+2.0*inset,0.018),GASKET,SOLE,pitch,face)
			continue
		var width := 0.049 if row_index in [2,3] else 0.057
		for sign_x: float in [-1.0,1.0]:
			var rot := Basis(Vector3.UP,0.29*sign_x*(1.0 if row_index > 3 else -1.0))*face
			var at := Vector3(x+sign_x*(width*0.5+0.006),-0.114,z)
			box(at,Vector3(width,0.021,0.018),GASKET,SOLE,pitch,rot)


func _tri_sole(center: Vector3, a: Vector3, b: Vector3) -> void:
	var i := _v.size()
	for p: Vector3 in [center,a,b]:
		_point(p,Vector3.DOWN,Vector2(p.x,p.z),Color(GASKET,RUBBER))
	_idx.append_array(PackedInt32Array([i,i+2,i+1]))


## A padded yoke runs over the deltoid and tapers into the upper sleeve.
## Cut the hem high in the armpit and longer over the outside of the arm.
## Keep the shoulder contact surface and the outboard rank patch fixed.
func _yoke(side: float) -> void:
	var rings: Array[PackedVector3Array] = []
	# Height, half-width, depth and lateral offset, in millimetres.
	var pattern := [Vector4(87,1,1,-16),Vector4(86,19,22,-16),Vector4(81,41,46,-11),
		Vector4(73,60,64,-5),Vector4(63,74,77,1),Vector4(49,84,88,6),
		Vector4(34,91,96,9),Vector4(24,94,99,10),Vector4(16,95,97,10),
		Vector4(5,96,99,10),Vector4(-13,97,98,9),Vector4(-34,95,96,9),
		Vector4(-47,93,93,8),Vector4(-55,91,91,8),Vector4(-59,92,92,8),
		Vector4(-64,92,92,8),Vector4(-68,89,91,8),Vector4(-71,85,85,7),
		Vector4(-72,73,72,6)]
	for p: Vector4 in pattern:
		var pts := PackedVector3Array()
		var skirt := smoothstep(-38.0,42.0,-p.x)
		for i in SIDES+1:
			var a := TAU*i/SIDES
			var x := cos(a)
			var z := sin(a)
			var sweep := x*side*(0.29+0.028*skirt)
			# The front returns into the axilla. Leave the pad longest
			# under the insignia and pinch it in at the sleeve seam.
			var hem := skirt*(11.0*sin(2.0*a*side+0.66)-4.0*z+8.0*z*z)
			var gather := smoothstep(0.0,73.0,p.z)*(0.21+0.79*absf(z))
			var ease := gather*(2.2*cos(a*5.0+p.x*0.037)+1.6*sin(8.0*a+p.x*0.055))
			pts.append(Vector3(side*p.w+x*(p.y+ease),p.x-p.y*sweep+hem,
				z*(p.z+ease)-skirt*2.0)*0.001)
		rings.append(pts)
	_loft(rings,Color(Color.WHITE,SHOULDER))


func _cut(side: float, bone: int) -> void:
	_sleeve(side,bone,false)
	_yoke(side)
	_bind(bone)
	_collar(0.229,0.078,side)
	# Low forearm guard, articulated clear of the cuff.
	_shell([Vector3(0.047,0.032,0.006),Vector3(0.054,0.051,0.022),
		Vector3(0.067,0.062,0.031),Vector3(0.181,0.058,0.029),
		Vector3(0.193,0.052,0.022),Vector3(0.198,0.031,0.006)],
		Color(Color.WHITE,PAINT),Vector3(0,0,0.056))
	for i in 3:
		box(Vector3(0,-0.083-i*0.012,0.086),Vector3(0.051,0.005,0.003),GASKET,RUBBER,0.002)
	_bind(bone+1)
	_sleeve(side,bone+2,true)
	_shell([Vector3(0.251,0.097,0.097),Vector3(0.256,0.108,0.108),
		Vector3(0.285,0.108,0.108),Vector3(0.29,0.095,0.095)],Color(GASKET,RUBBER))
	_bind(bone+2)
	# Knee cup overlaps the top of a tapered shin guard.
	_shell([Vector3(-0.085,0.052,0.022),Vector3(-0.063,0.076,0.046),
		Vector3(-0.021,0.086,0.057),Vector3(0.026,0.083,0.058),
		Vector3(0.058,0.074,0.049),Vector3(0.076,0.047,0.019)],
		Color(Color.WHITE,PAINT),Vector3(0,0,0.057))
	box(Vector3(0,-0.004,0.111),Vector3(0.085,0.058,0.012),CARBON,RUBBER,0.016)
	_shell([Vector3(0.086,0.053,0.031),Vector3(0.101,0.078,0.049),
		Vector3(0.143,0.081,0.051),Vector3(0.24,0.067,0.043),
		Vector3(0.257,0.059,0.039),Vector3(0.267,0.037,0.022)],
		Color(Color.WHITE,PAINT),Vector3(0,0,0.052))
	_collar(0.302,0.085,side)
	_bind(bone+3)
	_boot(side)
	_bind(bone+4)
