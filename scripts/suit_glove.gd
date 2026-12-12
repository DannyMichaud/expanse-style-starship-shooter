extends "res://scripts/close_mesh.gd"
## One skinned mesh per hand, with continuous fingers. Poses use palm space,
## with a rolling cuff, a palm and fourteen moving finger and thumb links.
const BOOT := Color("202730")
const SHELL := Color("454d58")
const ALLOY := Color("8a9196")
const GRIP := Vector3(0, -0.088, 0.049)
const GANTRY := Vector3(0, -0.088, 0.058) # 50 mm couch control
# The middle knuckle projects past the index. The outside of the hand
# cups forward and the little finger starts closer to the wrist.
const ROOTS := [Vector3(0.0375,-0.095,-0.001),Vector3(0.0125,-0.100,-0.002),
	Vector3(-0.0125,-0.096,0.001),Vector3(-0.0375,-0.088,0.003)]
const LENGTHS := [Vector3(0.0392,0.028,0.019),Vector3(0.040,0.030,0.021),
	Vector3(0.038,0.028,0.020),Vector3(0.032,0.022,0.016)]
# Grip angles fit the middle pads tangent to the handle, allowing for
# compressed insulation. The wider couch yoke needs a shallower grip.
const TOOL := [Vector3(1.027,1.563,2.374),Vector3(1.137,1.645,2.536),
	Vector3(1.032,1.623,2.419),Vector3(0.911,1.187,1.931)]
const COUCH := [Vector3(0.961,1.251,1.876),Vector3(1.060,1.329,2.020),
	Vector3(0.961,1.296,1.905),Vector3(0.868,0.922,1.486)]
# Across a cylinder the index stands off, the middle pair stay together
# and the little finger turns back in. Angles are in palm space.
const SPLAY := [Vector3(0.166,0.035,-0.104),Vector3(0.023,-0.038,-0.072),
	Vector3(-0.046,-0.062,-0.029),Vector3(-0.163,-0.058,0.072)]
const RELAXED := [Vector3(0.14,0.36,0.49),Vector3(0.32,0.74,0.94),
	Vector3(0.43,0.94,1.26),Vector3(0.56,1.19,1.56)]
# Compression under load is greatest on the two central pads. The
# index and little finger can reach around the ends of a narrow bar.
const PRESS := [Vector3(0.012,-0.006,0.164),Vector3(0.011,0.025,0.076),
	Vector3(0.016,0.017,0.108),Vector3(0.036,0.042,0.211)]
const BULK := [0.96,1.03,0.96,0.86]
# The selector is tapped obliquely, on the inside of the index cap.
const PROBE := Vector3(0.029,-0.18744,-0.001)
const THUMB := Vector3(0.034,-0.022,0.012)
# Fingers spread across a shoulder, with the outside pair dropping
# farther over the edge. The middle two pads take most of the load.
const DRAPE := [Vector3(0.26,0.67,0.87),Vector3(0.27,0.79,1.01),
	Vector3(0.36,0.97,1.24),Vector3(0.46,1.09,1.39)]
const RING := 24
const CUFF := 15
# Additional surface finishes used by suit_glove.gdshader.
const FINGER := 0.4
const INDEX := 0.5
const KNUCKLE := 0.6
const PALM := 0.7
var _bones := PackedInt32Array()
var _weights := PackedFloat32Array()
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
]
static var _palms := {}
static var _finishes := {}


static func knuckle(side: float, finger: int) -> Vector3:
	return ROOTS[finger] * Vector3(side,1,1)


func fitted(side: float, finish: ShaderMaterial) -> MeshInstance3D:
	var glove := MeshInstance3D.new()
	var joints := Skeleton3D.new()
	joints.name = "Digits"
	for i in CUFF + 1:
		joints.add_bone("link_%02d" % i)
	glove.add_child(joints)
	glove.skeleton = ^"Digits"
	glove.skin = joints.create_skin_from_rest_transforms()
	glove.mesh = _model(side)
	var trim: Color = finish.get_shader_parameter(&"trim")
	if not _finishes.has(trim):
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/suit_glove.gdshader")
		material.set_shader_parameter(&"trim",trim)
		material.set_shader_parameter(&"twill",preload("res://assets/finishes/denim_fabric_03_nor_gl_1k.jpg"))
		material.set_shader_parameter(&"wear",preload("res://scripts/hull_finish.gd").noise_map())
		_finishes[trim] = material
	glove.material_override = _finishes[trim]
	return glove


func _bind(link: int, blend := 0.0, base := false) -> void:
	var start := _bones.size()
	var end := _v.size() * 4
	_bones.resize(end)
	_weights.resize(end)
	for n in range(start,end,4):
		_bones[n] = link
		_bones[n+1] = 0 if base else maxi(link-1,0)
		_weights[n] = 1.0-blend
		_weights[n+1] = blend


# The guards sit over the flexible insulation. Each is pressed from one
# sheet and rolls down into a flat return where the binding is stitched.
func _guard(center: Vector3, rot: Basis, span: Vector3, tint: Color) -> void:
	var h := span*0.5
	var count := 24
	for layer in 5:
		var theta := maxf(0,layer-1)*PI/6.0
		var z := -h.z if layer == 0 else h.z*sin(theta)
		var edge := h.z*0.86*(1.0-cos(theta))
		var ring := _v.size()
		for k in count:
			var angle := TAU*k/count
			var x := cos(angle)
			var y := sin(angle)
			var xy := Vector3(signf(x)*pow(absf(x),0.60),signf(y)*pow(absf(y),0.60),0)
			var v := xy*Vector3(h.x-edge,h.y-edge,0) + Vector3.BACK*z
			var normal := Vector3(x*pow(absf(x),0.4)/h.x,y*pow(absf(y),0.4)/h.y,0).normalized()
			normal = normal*cos(theta) + Vector3.BACK*sin(theta)
			var uv := Vector2(v.x/h.x,-v.y/h.y)*0.5+Vector2(0.5,0.5)
			_point(center + rot*v,rot*normal,uv,tint)
		if layer == 0:
			continue
		for k in count:
			var a := ring+k
			var b := ring+(k+1)%count
			_face(a-count,b-count,b,a)
	var top := _v.size()
	_point(center+rot.z*h.z,rot.z,Vector2(0.5,0.5),tint)
	for k in count:
		_idx.append_array(PackedInt32Array([top,top-count+(k+1)%count,top-count+k]))


func _model(side: float) -> ArrayMesh:
	if _palms.has(side):
		return _palms[side]
	# The free end of the ribbed pressure bellows follows the gauntlet.
	# Work in palm space so pronation cannot twist the wrist seal shut.
	for i in 17:
		var u := i / 16.0
		var d := lerpf(-0.023,0.024,u)
		var radius := lerpf(0.067,0.041,smoothstep(0.0,0.97,u)) - 0.0027*cos(u*TAU*4.0)
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		for j in 33:
			var angle := TAU*j/32.0
			ring.append(Vector3(radius*cos(angle),-d,(radius-0.007*u)*sin(angle)))
			normals.append(Vector3(cos(angle),0.82*sin(u*TAU*4.0)-0.47,sin(angle)).normalized())
		row(ring,normals,Color(BOOT.lerp(SHELL,0.22-0.19*cos(u*TAU*4.0)),RUBBER),u,i==0)
		_bind(CUFF,smoothstep(0.14,0.94,u),true)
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
		row(ring, normals, Color(BOOT, PALM), section.x * 8.0, section.x < 0.0)
	var end := _v.size()
	_point(Vector3(0,-0.103,0),Vector3.DOWN,Vector2(0.5,0.824),Color(BOOT,PALM))
	for j in 32:
		_idx.append_array(PackedInt32Array([end,end-32+j,end-33+j]))
	var back := Basis(Vector3.UP, PI)
	_guard(Vector3(0,-0.046,-0.027),back,Vector3(0.081,0.055,0.017),Color(BOOT,RUBBER))
	_guard(Vector3(0,-0.046,-0.035),back,Vector3(0.071,0.045,0.009),Color(SHELL,PAINT))
	box(Vector3(0,-0.038,-0.040), Vector3(0.054,0.004,0.002), Color.WHITE, TRIM, 0.001, back)
	for i in 3:
		box(Vector3(0,-0.046 - i * 0.006,-0.040), Vector3(0.038 - i * 0.006,0.003,0.003),
			BOOT, RUBBER, 0.001, back)
	box(Vector3(0.043 * side,-0.033,-0.011),Vector3(0.012,0.023,0.024),ALLOY,STEEL,0.004)
	_bind(0)
	# Sew the back end of each knuckle pad to the glove. The front
	# rolls with the proximal phalanx as the fingers take the load.
	for finger in 4:
		var p := knuckle(side, finger) + Vector3(0,0.013,-0.020)
		var tilt := back * Basis(Vector3.RIGHT,0.29) * Basis(Vector3.UP,-p.x * 9.0)
		var width: float = 0.024*BULK[finger]
		var start := _v.size()
		_guard(p,tilt,Vector3(width,0.032,0.010),Color(BOOT,RUBBER))
		_guard(p+tilt.z*0.0045,tilt,Vector3(width-0.004,0.026,0.005),Color("424950",KNUCKLE))
		_bind(1+3*finger,0.0,true)
		for j in range(start,_v.size()):
			var roll := 0.30*smoothstep(-0.013,0.014,p.y-_v[j].y)
			_weights[4*j] = roll
			_weights[4*j+1] = 1.0-roll
	for finger in 4:
		_digit(knuckle(side,finger),1+3*finger,LENGTHS[finger],BULK[finger])
	_digit(Vector3(THUMB.x*side,THUMB.y,THUMB.z),13,Vector3(0.043,0.035,0),1.35)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = _v
	a[Mesh.ARRAY_NORMAL] = _n
	a[Mesh.ARRAY_COLOR] = _c
	a[Mesh.ARRAY_TEX_UV] = _uv
	a[Mesh.ARRAY_BONES] = _bones
	a[Mesh.ARRAY_WEIGHTS] = _weights
	a[Mesh.ARRAY_INDEX] = _idx
	var pattern := ArrayMesh.new()
	pattern.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
	pattern.custom_aabb = AABB(Vector3(-0.14,-0.22,-0.11),Vector3(0.28,0.29,0.27))
	_palms[side] = pattern
	return pattern


# Loft through the finger joints. The pressure pad is flatter than the
# back, with a raised welt down each side and a gusset over each crease.
func _digit(root: Vector3, first: int, lengths: Vector3, scale: float) -> void:
	var start := 0.0
	var segments := 3 if lengths.z > 0 else 2
	for i in segments:
		var length := lengths[i]
		var tip := i == segments-1
		var full := 0.012*scale*(1.0 - 0.044*i)
		var end := length-(0.005 if tip else 0.009)
		var stations := [-0.008,-0.005,-0.002,0.0,0.003,0.005,0.007,(end+0.007)*0.5,end]
		if tip:
			var cap := (0.012 if first == 1 else 0.009) * scale
			stations.append_array([length-0.003,length,length+cap*0.52,length+cap*0.86,length+cap])
		for j in stations.size():
			var d: float = stations[j]
			if tip and j == stations.size()-1:
				var pole := _v.size()
				_point(root+Vector3.DOWN*(start+d),Vector3.DOWN,Vector2(0.25,start+d),
					Color(BOOT,INDEX if first == 1 else FINGER))
				for k in RING:
					_idx.append_array(PackedInt32Array([pole,pole-RING+k,pole-RING-1+k]))
				_bind(first+i)
				continue
			var blend := 1.0 - smoothstep(-0.009,0.008 if i > 0 else 0.004,d)
			var arc := 0.0 if d <= length else asin(clampf((d-length)/(stations[-1]-length),0,1))
			var radius := full*cos(arc)
			# A continuous dorsal cover stretches across the joint. Keep
			# the pressure pad on the inside of the bend at its fitted depth.
			if i == 0:
				radius *= lerpf(1.11 if first != 13 else 1.35,0.94,smoothstep(-0.008,0.012,d))
			elif j < 7:
				radius *= [0.99,1.0,1.022,1.038,1.024,1.005,0.99][j]
			var taper := smoothstep(0.007,length,d) * (0.14 if tip else 0.09)
			var guard := smoothstep(0.001,0.009,d)*(1.0-smoothstep(end-0.005,length-0.003,d))
			# A raised pad over each phalanx tapers into gathered leather
			# at the joint. Stagger the seams along the knuckle line.
			var tuck := 1.0-smoothstep(0.0,0.007,absf(d)) if i > 0 else 0.0
			var first_vertex := _v.size()
			for k in RING+1:
				var angle := TAU*k/RING
				var x := cos(angle)
				var z := sin(angle)
				var seam := absf(z) < 0.02
				var back := smoothstep(0.13,0.72,-z)
				var shield := guard * back * smoothstep(0.29,0.82,-z)
				var width := radius*(1.0-taper)+(0.0007*cos(arc) if seam else 0.0)
				var depth := radius*(1.0+0.154*shield+0.046*back)
				depth += 0.00071*tuck*back*cos(d*970.0+first+0.8*x)
				var point := Vector3(width*signf(x)*pow(absf(x),0.75),-start-d,
					depth*signf(z)*pow(absf(z),0.63))
				var normal := Vector3(x*absf(x),-sin(arc),z*absf(z))
				normal.x *= cos(arc)
				normal.z *= cos(arc)
				normal.y += 0.22*shield*(1.0-2.0*smoothstep(0.0,end,d))
				var ink := Color("48423c") if seam else BOOT.lerp(SHELL,0.32*back+0.67*shield)
				# The outer gusset flexes without a break between its panels.
				if i > 0 and j < 7 and z < 0.0:
					ink = ink.darkened(tuck*back*0.32)
					normal.y -= 0.38*back*sin(d*970.0+first+0.8*x)*tuck
				if z > 0.35 and d > 0.005:
					ink = Color("323337")
				# A single run of thread follows the whole finger through
				# the folds. UV.y is distance in metres before skinning.
				var uv := Vector2(float(k)/RING,start+d)
				_point(root+point,normal.normalized(),uv,Color(ink,INDEX if first == 1 else FINGER))
				if k > 0 and (i > 0 or j > 0):
					var n := first_vertex+k
					_face(n-RING-2,n-RING-1,n,n-1)
			_bind(first+i,blend,i==0)
		start += length


# Each link rotates about its own rest knuckle. Keep the little and ring
# fingers a little ahead of the index as the hand closes around the grip.
static func pose(glove: MeshInstance3D, side: float, grip: float, hold: float, seated: bool, point: float,
		palm := 0.0, fore := Vector3.UP) -> void:
	var rig := glove.get_child(0) as Skeleton3D
	rig.set_bone_pose_rotation(CUFF,Quaternion(Vector3.UP,fore.normalized()))
	if seated:
		hold = 1.0
		grip = 1.0
	# Carry the loose selector pose into the reach. Otherwise the fingers
	# briefly close around an empty grip before the palm opens.
	point = minf(1.0,point + smoothstep(0.025,0.43,palm))
	var wrist := clampf(fore.z,-0.58,0.58)
	var squeeze := smoothstep(0.92,1.09,grip)
	for finger in 4:
		var rest := knuckle(side,finger)
		var joint := rest
		var closed: Vector3 = COUCH[finger] if seated else TOOL[finger]
		var lengths: Vector3 = LENGTHS[finger]
		var grasp := smoothstep((3-finger)*0.10,1.0-finger*0.037,hold)
		# Wrist extension tensions the finger flexors. Keep the response
		# on the unloaded digits as each pad comes free of the handle.
		var tension := grip + wrist*0.18*smoothstep(0.11,0.34,grip)*(1.0-grasp)
		# First flex at the middle joint. The index remains loose as the
		# ring and little fingers fold across the palm, then seats last.
		var angles: Vector3 = RELAXED[finger] * smoothstep(-0.08,0.45,tension)
		var fold := smoothstep(0.39-finger*0.064,1.06-finger*0.05,tension)
		angles = angles.lerp(Vector3(0.86,1.97,2.59),fold).lerp(closed,grasp)
		angles += (PRESS[finger] as Vector3) * (squeeze-0.56)*grasp
		var fan := (1.5-finger)*lerpf(0.137,0.015,fold)
		var spread := (SPLAY[finger] as Vector3).lerp(Vector3.ONE*fan,1.0-grasp)
		# Only the outer digits fan into the space beyond the central pair.
		# As the grip tightens, draw both back toward the shaft.
		if finger == 0 or finger == 3:
			var outward := 1.0 if finger == 0 else -1.0
			spread += outward*Vector3(0.106,0.056,-0.013)*grasp*(0.94-squeeze*0.72)
		if finger == 0:
			angles *= 1.0-point
			spread *= 1.0-point
		elif point > 0.5:
			# The selector has no bar under the remaining fingers.
			angles = angles.lerp(RELAXED[finger] * 1.15,smoothstep(0.5,1.0,point))
		var open := smoothstep(0.04+0.07*finger,0.51+0.05*finger,palm)
		var drape := smoothstep(0.69-0.035*finger,1.0,palm)
		angles = angles.lerp(DRAPE[finger] * lerpf(0.18,1.0,drape),open)
		spread = spread.lerp(Vector3.ONE*(1.5-finger)*(0.175-0.06*palm),open)
		for segment in 3:
			var rot := Basis(Vector3.RIGHT,-angles[segment])*Basis(Vector3.BACK,side*spread[segment])
			rig.set_bone_pose(1+finger*3+segment,Transform3D(rot,joint-rot*rest))
			rest -= Vector3.UP*lengths[segment]
			joint -= rot.y*lengths[segment]
	# The thumb opposes the fingers at the near face of the handle.
	var rest := Vector3(THUMB.x*side,THUMB.y,THUMB.z)
	var joint := rest
	var flex := minf(grip,1.0)
	for i in 2:
		var dir := Vector3((0.026-0.015*hold)*side,-0.017 if seated else -0.028,0.044 if seated else 0.021+0.013*flex)
		if i == 1:
			dir = Vector3((0.003-0.024*hold-0.012*flex*(1.0-hold))*side,-0.033+0.016*hold,0.004+0.021*flex)
		dir = dir.lerp(Vector3(0.017*side,-0.028,0.021) if i == 0 else Vector3(-0.009*side,-0.032,0.006),smoothstep(0.55,1.0,point))
		dir = dir.lerp(Vector3(0.031*side,-0.021,0.014 if i == 0 else 0.026),smoothstep(0.04,0.62,palm))
		var up := -dir.normalized()
		var back := -Vector3.RIGHT.slide(up).normalized()*side
		var rot := Basis(up.cross(back),up,back)
		rig.set_bone_pose(13+i,Transform3D(rot,joint-rot*rest))
		rest -= Vector3.UP*0.043
		joint -= rot.y*0.043
