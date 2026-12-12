extends "res://scripts/close_mesh.gd"
## One skinned mesh per hand, with continuous fingers. Poses use palm space,
## with a rolling cuff, a palm and fourteen moving finger and thumb links.
const BOOT := Color("202730")
const SHELL := Color("454d58")
const ALLOY := Color("8a9196")
const GRIP := Vector3(0, -0.088, 0.049)
const GANTRY := Vector3(0, -0.088, 0.058) # 50 mm couch control
# Lengths between the three knuckles and the centre of the fingertip.
const LENGTHS := [Vector3(0.0392,0.028,0.019),Vector3(0.038,0.029,0.021),
	Vector3(0.0368,0.027,0.020),Vector3(0.034,0.024,0.017)]
# Grip angles fit the middle pads tangent to the handle, allowing for
# compressed insulation. The wider couch yoke needs a shallower grip.
const TOOL := [Vector3(1.041,1.492,2.419),Vector3(1.081,1.499,2.454),
	Vector3(1.067,1.407,2.324),Vector3(0.988,1.162,2.007)]
const COUCH := [Vector3(0.969,1.192,1.915),Vector3(1.008,1.202,1.949),
	Vector3(1.002,1.12,1.831),Vector3(0.944,0.984,1.6)]
const PROBE := Vector3(0.0375,-0.1932,-0.001)
const THUMB := Vector3(0.034,-0.022,0.012)
# Fingers spread across a shoulder, with the outside pair dropping
# farther over the edge. The middle two pads take most of the load.
const DRAPE := [Vector3(0.26,0.67,0.87),Vector3(0.27,0.79,1.01),
	Vector3(0.36,0.97,1.24),Vector3(0.46,1.09,1.39)]
const RING := 16
const CUFF := 15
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
	Vector4(0.103, 0.0, 0.0, -10.0),
]
static var _palms := {}


static func knuckle(side: float, finger: int) -> Vector3:
	return Vector3(side * (1.5 - finger) * 0.025, -0.097 + 0.002 * (finger - 1) ** 2, -0.001)


func fitted(side: float, finish: Material) -> MeshInstance3D:
	var glove := MeshInstance3D.new()
	var joints := Skeleton3D.new()
	joints.name = "Digits"
	for i in CUFF + 1:
		joints.add_bone("link_%02d" % i)
	glove.add_child(joints)
	glove.skeleton = ^"Digits"
	glove.skin = joints.create_skin_from_rest_transforms()
	glove.mesh = _model(side)
	glove.material_override = finish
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
		box(p, Vector3(0.023,0.026,0.012), BOOT,RUBBER,0.008,tilt)
		box(p + tilt.z * 0.006, Vector3(0.019,0.021,0.004), Color("343a40"),RUBBER,0.008,tilt)
	_bind(0)
	for finger in 4:
		var scale := 1.0 - 0.055 * maxf(0.0,finger-1)
		_digit(knuckle(side,finger),1+3*finger,LENGTHS[finger],scale)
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
			stations.append_array([length-0.003,length,length+0.004*scale,length+0.0064*scale,length+0.007*scale])
		for j in stations.size():
			var d: float = stations[j]
			var blend := 1.0 - smoothstep(-0.008,0.006 if i > 0 else 0.003,d)
			var arc := 0.0 if d < length else asin(clampf((d-length)/(0.007*scale),0,1))
			var radius := full*cos(arc)
			# Pinch the gusset on either side of the bearing. The
			# cap tapers towards the nail but leaves the grip pad full.
			if i == 0:
				radius *= lerpf(1.11 if first != 13 else 1.35,0.94,smoothstep(-0.008,0.012,d))
			elif j < 7:
				radius *= [0.90,1.03,0.93,1.07,1.01,0.89,0.96][j]
			var taper := smoothstep(0.007,length,d) * (0.14 if tip else 0.09)
			var guard := smoothstep(0.005,0.007,d)*(1.0-smoothstep(end,length-0.001,d))
			var first_vertex := _v.size()
			for k in RING+1:
				var angle := TAU*k/RING
				var x := cos(angle)
				var z := sin(angle)
				var seam := absf(z) < 0.02
				var shield := guard * smoothstep(0.35,0.68,-z)
				var width := radius*(1.0-taper)+(0.0007*cos(arc) if seam else 0.0)
				var depth := radius*(1.0+0.13*shield) + 0.0011*shield
				var point := Vector3(width*signf(x)*pow(absf(x),0.75),-start-d,
					depth*signf(z)*pow(absf(z),0.63))
				var normal := Vector3(x*absf(x),-sin(arc),z*absf(z))
				normal.x *= cos(arc)
				normal.z *= cos(arc)
				if z < -0.34:
					normal.y += 0.45*shield if j == 6 else (-0.32*shield if j == 8 else 0.0)
				var ink := Color("857769") if seam else BOOT.lerp(SHELL,shield)
				if j == 3 and z < -0.34:
					ink = Color("50545a")
				if z > 0.35 and d > 0.005:
					ink = Color("323337")
				# All sides use the same finish. Interpolating material IDs
				# across this continuous skin would cross the lamp range.
				_point(root+point,normal.normalized(),Vector2(float(k)/RING,d/length),Color(ink,RUBBER))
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
	for finger in 4:
		var rest := knuckle(side,finger)
		var joint := rest
		var angles: Vector3 = COUCH[finger] if seated else TOOL[finger]
		var lengths: Vector3 = LENGTHS[finger]
		var free := clampf(grip+(finger-1.5)*0.13,0.0,1.0)
		var grasp := smoothstep((3-finger)*0.04,0.90+(3-finger)*0.03,hold)
		var curl := lerpf(free,1.0,grasp)
		# The outer two fingers fan a few millimetres along the grip.
		var spread := side*(1.5-finger)*lerpf(0.106,0.043,curl)
		if finger == 0:
			curl *= 1.0-point
			spread *= 1.0-point
		var open := smoothstep(0.02+0.05*finger,0.48+0.05*finger,palm)
		spread = lerpf(spread,side*(1.5-finger)*(0.175-0.06*palm),open)
		var axis := Basis(Vector3.BACK,spread)
		for segment in 3:
			var angle := angles[segment]*curl
			if segment == 0:
				angle *= 0.82+0.18*grasp
			if segment == 2:
				angle += maxf(0.0,grip-1.0)*0.92*curl
			angle = lerpf(angle, DRAPE[finger][segment] * smoothstep(0.68,1.0,palm),open)
			var rot := axis*Basis(Vector3.RIGHT,-angle)
			rig.set_bone_pose(1+finger*3+segment,Transform3D(rot,joint-rot*rest))
			rest -= Vector3.UP*lengths[segment]
			joint -= rot.y*lengths[segment]
	# The thumb opposes the fingers at the near face of the handle.
	var rest := Vector3(THUMB.x*side,THUMB.y,THUMB.z)
	var joint := rest
	for i in 2:
		var dir := Vector3((0.025-0.014*hold)*side,-0.017 if seated else -0.026,0.044 if seated else 0.022+0.013*grip)
		if i == 1:
			dir = Vector3((0.003-0.024*hold)*side,-0.033+0.016*hold,0.004+0.021*grip)
		dir = dir.lerp(Vector3(0.031*side,-0.021,0.014 if i == 0 else 0.026),smoothstep(0.04,0.62,palm))
		var up := -dir.normalized()
		var back := -Vector3.RIGHT.slide(up).normalized()*side
		var rot := Basis(up.cross(back),up,back)
		rig.set_bone_pose(13+i,Transform3D(rot,joint-rot*rest))
		rest -= Vector3.UP*0.043
		joint -= rot.y*0.043
