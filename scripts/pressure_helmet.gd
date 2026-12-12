extends "res://scripts/close_mesh.gd"
## Rigid portrait helmet. Sections measured from the head pivot (Y up).
## Separate woven seals, laminated face shield, brow and breakaway catches.
const SEAL := Color("111419")
const SHELL := Color("353e47")
const RAIL := Color("636a72")
const ALLOY := Color("9aa4ac")
const LENS := Color("10222a")
const STRIPE := Color("d74219")
const SEGMENTS := 64
const VISOR := GLASS + 0.025
const ENAMEL := PAINT + 0.025
const BADGE := PAINT + 0.038
const FILTER := {
	"captain": Color("465363"), "pilot": Color("714c25"), "gunner": Color("423950"),
	"engineer": Color("294644"), "crew": Color("223949")
}
# Dimensions in millimetres, stored with the original assignment just like
# the helmet finish. The slot supplies the finer left/right differences.
#   Half eye spacing, bridge width, socket depth, cheek projection
#   Brow height and thickness, upper lid height, outer corner slope
#   Skin pigment, undertone, iris lightness, expression line strength
#   Half eye width, lower lid depth, fold height, brow angle
const WEARER := {
	"captain": [Vector4(31.0,8.2,13.0,6.5), Vector4(14.5,3.5,4.0,0.045), Vector4(0.36,0.6,0.35,0.91),
		Vector4(14.2,3.5,3.6,0.063)],
	"pilot": [Vector4(30.4,7.5,11.0,5.5), Vector4(17.0,2.6,5.2,-0.018), Vector4(0.07,0.1,0.93,0.32),
		Vector4(14.8,4.4,3.5,0.17)],
	"gunner": [Vector4(34.1,11.5,12.0,8.5), Vector4(13.5,3.1,4.8,0.105), Vector4(0.89,0.4,0.06,0.44),
		Vector4(15.9,4.1,2.0,0.04)],
	"engineer": [Vector4(32.6,9.7,9.0,8.0), Vector4(12.8,3.8,3.2,0.145), Vector4(0.27,0.9,0.11,0.74),
		Vector4(14.1,3.9,1.5,0.085)],
	"crew": [Vector4(32.1,8.5,14.0,5.0), Vector4(15.0,4.3,4.4,0.062), Vector4(0.49,0.7,0.26,0.52),
		Vector4(15.2,3.6,2.8,0.19)]
}
static var _models := {}


## Each crew slot keeps its finish across camera changes and ejection.
## The screen filter and piping identify the wearer's original assignment.
static func shell_finish(trim: Color, offset: float, role := "crew",
		plate := SHELL, stripe := STRIPE) -> ShaderMaterial:
	var material := finish(trim, 3.6)
	var angle := offset + 0.36
	material.set_shader_parameter(&"shell_frame", Vector4(cos(angle), sin(angle),
		fposmod(offset * 0.31, 1.0), fposmod(offset * 0.17, 1.0)))
	var enamel := plate.lerp(SHELL,0.36)
	if role == "pilot":
		enamel = enamel.lerp(Color("c6c1b7"),0.70)
	elif role == "captain" or role == "gunner":
		enamel = enamel.darkened(0.31)
	enamel = enamel.lightened(0.058 * (1.0-cos(offset)))
	material.set_shader_parameter(&"enamel",enamel)
	material.set_shader_parameter(&"flash_filter",FILTER.get(role,FILTER.crew))
	material.set_shader_parameter(&"helmet_stripe",stripe)
	# Flight masks have a narrow pickup. The pilot's pressure valve
	# sits higher on the nose, with a round inlet above the chin lock.
	# Route the cheek pickup on the side of the original headset leads.
	material.set_shader_parameter(&"mask_fit", Vector4(
		1.0 if role in ["engineer","crew"] else 0.0, 1.0 if sin(offset)>=0.0 else -1.0,
		1.0 if role == "pilot" else 0.0, 1.0 if role == "engineer" else 0.0))
	var wearer: Array = WEARER.get(role, WEARER.crew)
	# Stable differences between crew sharing the same assignment.
	var bridge := sin(offset*1.61)
	var depth := cos(offset*1.19)
	var tone := sin(offset*0.79)
	var bones: Vector4 = wearer[0]
	var lids: Vector4 = wearer[1]
	var skin: Vector4 = wearer[2]
	var orbit: Vector4 = wearer[3]
	bones += Vector4(bridge,0.8*depth,-1.1*bridge,tone)
	lids += Vector4(depth,0.4*tone,0.42*bridge,0.039*depth)
	skin += Vector4(0.11*tone,0.10*depth,0.20*bridge,0.13*depth)
	orbit += Vector4(0.61*depth,0.39*tone,0.55*bridge,0.046*tone)
	# Let bone structure and pigmentation vary independently. The small
	# difference in the two arches stays with the face as it turns.
	var features := Vector4(cos(offset*1.77),sin(offset*2.63),
		0.5 + 0.5*cos(offset*1.41),0.5 + 0.5*sin(offset*3.24))
	material.set_shader_parameter(&"features", features)
	# Each face retains its width and cheek height. Fit the facepiece
	# to the nose and offset the side straps independently, in mm.
	var fit := Vector4(3.0*cos(offset*0.87),2.1*sin(offset*1.91),
		1.5*cos(offset*1.62)-0.46*(bones.y-9.0),1.05*sin(offset*0.92))
	material.set_shader_parameter(&"head_fit",fit)
	material.set_shader_parameter(&"skin_noise", preload("res://scripts/hull_finish.gd").noise_map())
	material.set_shader_parameter(&"facial_bones", bones)
	material.set_shader_parameter(&"lid_shape", lids)
	material.set_shader_parameter(&"complexion", skin.clamp(Vector4.ZERO,Vector4.ONE))
	material.set_shader_parameter(&"orbit_shape", orbit)
	return material


func model(role := "crew") -> ArrayMesh:
	# Officers and flight crew use compact fittings to clear the headrest.
	# Only three meshes are built, independent of fleet size or livery.
	var pattern := role if role in ["crew","engineer"] else "flight"
	if _models.has(pattern):
		return _models[pattern]
	_v.clear()
	_n.clear()
	_c.clear()
	_uv.clear()
	_idx.clear()
	var flight := pattern == "flight"
	# Radius across, height, depth and fore/aft offset in millimetres.
	# Flight helmets need less clearance above the headrest. The
	# engineer carries a thicker impact liner under the tool mount.
	var rise := 0.088 if flight else (0.108 if pattern == "engineer" else 0.101)
	var body := [[102,-156,109,-8],[112,-145,114,-9],[125,-107,127,-12],[135,-62,137,-13],[139,15,142,-13]]
	for i in 17:
		var a := minf(1.569, i * PI / 32.0)
		body.append([135*cos(a),67+1000.0*rise*sin(a),141*cos(a),-14])
	_shell(body,SHELL,ENAMEL)
	_crown(rise)
	_shell([[112,-154,115,-6],[123,-151,125,-6],[124,-143,125,-6],[116,-139,118,-6]],SEAL,RUBBER)
	_shell([[118,-159,121,-6],[122,-157,124,-6],[122,-153,124,-6]],ALLOY,STEEL)
	# Each band has a separate profile for the front and temples.
	_band([[-0.121,-0.076,0.137,0.149],[-0.086,-0.04,0.149,0.183],
		[0.068,0.042,0.149,0.183],[0.107,0.082,0.138,0.15]],SEAL,RUBBER)
	var dome := []
	for i in 25:
		var u := i / 24.0
		var d := sin(PI * u)
		dome.append([lerpf(-0.091,0.073,u),lerpf(-0.037,0.049,u),0.148+0.006*d,0.18+0.018*d])
	_band(dome,LENS,VISOR,1.347)
	_band([[0.068,0.045,0.153,0.188],[0.073,0.05,0.155,0.188],
		[0.079,0.057,0.154,0.183],[0.094,0.067,0.148,0.175],
		[0.109,0.081,0.13,0.127]],SHELL,ENAMEL)
	# Roll the visor carrier back into the crown. The last loop passes
	# below the shell so there is no sliver of daylight at the temples.
	_band([[0.109,0.081,0.13,0.127],[0.111,0.083,0.128,0.123],
		[0.111,0.083,0.117,0.099]], SEAL, RUBBER)
	_band([[0.073,0.049,0.156,0.189],[0.076,0.052,0.156,0.188]],RAIL,STEEL)
	# The brow catches light across a shallow rolled lip, interrupted
	# by the gasket between the two outer skins.
	_band([[0.091,0.064,0.150,0.178],[0.093,0.066,0.149,0.177],
		[0.095,0.068,0.148,0.174]],SEAL,BADGE if flight else RUBBER)
	_band([[-0.151,-0.101,0.121,0.135],[-0.132,-0.08,0.139,0.179],
		[-0.104,-0.044,0.152,0.189],[-0.089,-0.037,0.155,0.19],
		[-0.085,-0.033,0.149,0.181]],SHELL,ENAMEL)
	_band([[-0.102,-0.046,0.155,0.191],[-0.098,-0.042,0.156,0.192]],STRIPE,TRIM)
	if flight:
		var chin := Basis(Vector3.RIGHT,-0.53)
		var mouth := Vector3(0,-0.122,0.173)
		_case(mouth,Vector3(0.103,0.031,0.023),RAIL,STEEL,0.013,chin)
		_case(mouth+chin.z*0.012,Vector3(0.095,0.024,0.004),SEAL,RUBBER,0.011,chin)
		for side in [-1,1]:
			for i in 3:
				var p := mouth + chin*Vector3(0.024*side,(i-1)*0.006,0.014)
				box(p,Vector3(0.035,0.002,0.004),RAIL,STEEL,0.001,chin)
	else:
		box(Vector3(0,-0.125,0.173),Vector3(0.105,0.046,0.041),SEAL,RUBBER,0.013,Basis(Vector3.RIGHT,-0.33))
		for i in 8:
			box(Vector3((i-3.5)*0.011,-0.119,0.194),Vector3(0.005,0.028,0.005),RAIL,STEEL,0.002,Basis(Vector3.RIGHT,-0.33))
	for side: float in [-1.0,1.0]:
		_hardware(side,pattern)
	_crown_lock(rise)
	var mesh := build()
	_models[pattern] = mesh
	return mesh


func _shell(profile: Array, tint: Color, kind: float) -> void:
	for j in profile.size():
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		var lo: Array = profile[maxi(0,j-1)]
		var hi: Array = profile[mini(profile.size()-1,j+1)]
		var r: Array = profile[j]
		for i in SEGMENTS+1:
			var a := i * TAU / SEGMENTS
			ring.append(Vector3(r[0]*sin(a),r[1],r[2]*cos(a)+r[3])*0.001)
			normals.append(Vector3(sin(a),float(lo[0]-hi[0])/(hi[1]-lo[1]),cos(a)).normalized())
		row(ring,normals,Color(tint,kind),float(j)/(profile.size()-1),j==0)


func _sample(r: Array, angle: float) -> Vector3:
	return Vector3(r[2]*sin(angle),lerpf(r[0],r[1],pow(absf(sin(angle)),3.6)),r[3]*cos(angle)+0.002)


func _band(profile: Array, tint: Color, kind: float, limit := 1.48) -> void:
	for j in profile.size():
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		var lo: Array = profile[maxi(0,j-1)]
		var hi: Array = profile[mini(profile.size()-1,j+1)]
		for i in SEGMENTS+1:
			var a := limit * (2.0*i/SEGMENTS - 1.0)
			ring.append(_sample(profile[j],a))
			var across := _sample(profile[j],a+0.001) - _sample(profile[j],a-0.001)
			normals.append(across.cross(_sample(hi,a)-_sample(lo,a)).normalized())
		row(ring,normals,Color(tint,kind),float(j)/(profile.size()-1),j==0)


## Replaceable strip over the crown, swept on the same ellipsoid as
## the top of the helmet. Both ends turn down into the shell.
func _crown(rise: float) -> void:
	var profile := [[-0.255,-0.003],[-0.25,0.002],[-0.22,0.002],[-0.185,0.006],
		[-0.153,0.006],[-0.139,0.0035],[0.139,0.0035],[0.153,0.006],
		[0.185,0.006],[0.22,0.002],[0.25,0.002],[0.255,-0.003]]
	for j in range(1, profile.size()):
		var a: Array = profile[j-1]
		var b: Array = profile[j]
		var edge := mini(j, profile.size() - j)
		var tint := Color(SEAL, RUBBER) if edge < 3 else Color(SHELL, ENAMEL)
		if edge == 4:
			tint = Color(STRIPE,BADGE)
		var points := PackedVector3Array()
		var normals := PackedVector3Array()
		for i in 37:
			var u := float(i) / 36.0
			var theta := lerpf(0.35, 2.98, u)
			var arc := Vector3(0, sin(theta), cos(theta))
			var drop := 0.009 * (1.0 - smoothstep(0.0, 0.052, minf(u, 1.0-u)))
			var normal: Vector3 = (arc + Vector3.RIGHT * ((a[1]-b[1]) / (0.135 * (b[0]-a[0])))).normalized()
			points.clear()
			normals.clear()
			for p in [a, b]:
				var n := Vector3.RIGHT * sin(p[0]) + arc * cos(p[0])
				var pos := Vector3(0,0.067,-0.014) + n * Vector3(0.135,rise,0.141)
				points.append(pos + n * (p[1] - drop))
				normals.append((normal + n * 0.35).normalized())
			row(points, normals, tint, u, i == 0)


## Revolving the rim profile gives continuous metal faces
## between the pivot, the retaining ring and the elastomer seal.
func _bearing(center: Vector3, rot: Basis, scale_r: float) -> void:
	# Radius and offset from the mounting plate in millimetres.
	var profile := [[56,-1], [56,2], [53,6], [49,6], [47,4], [46,4], [46,7],
		[43,9], [34,9], [32,7], [32,4], [30,4], [29,7], [27,8], [1,8]]
	for j in range(1, profile.size()):
		var a: Array = profile[j-1]
		var b: Array = profile[j]
		var tint := Color(SEAL, RUBBER)
		if j in [2,3,4,13,14]:
			tint = Color(SHELL, PAINT)
		elif j in [6,7,8,9,10]:
			tint = Color(RAIL if j == 8 else ALLOY, STEEL)
		for p in [a, b]:
			var points := PackedVector3Array()
			var normals := PackedVector3Array()
			for i in SEGMENTS+1:
				var angle := TAU * i / SEGMENTS
				var r := rot.x * cos(angle) + rot.y * sin(angle)
				points.append(center + (r * (p[0]*scale_r) + rot.z * p[1]) * 0.001)
				normals.append((r * (b[1] - a[1]) + rot.z * ((a[0] - b[0])*scale_r)).normalized())
			row(points, normals, tint, 0.0 if p == a else 1.0, p == a)


## A radiused casing with a rolled front edge. Sweep a quarter arc at
## each corner and preserve the straight flats between them.
func _case(center: Vector3, size: Vector3, color: Color, kind: float, radius: float, rot := Basis.IDENTITY) -> void:
	var tint := Color(color, kind)
	var h := size * 0.5
	var bevel := minf(h.z * 0.8, radius * 0.34)
	var corners := PackedVector3Array()
	var edges := PackedVector3Array()
	for j in 4:
		var corner := Vector3(h.x-radius if j in [0,3] else radius-h.x,
				h.y-radius if j < 2 else radius-h.y,0)
		for k in 5:
			var angle := PI * 0.5 * (j + k * 0.25)
			corners.append(rot * corner)
			edges.append(rot * Vector3(cos(angle),sin(angle),0))
	var n := corners.size()
	var previous := 0
	for layer in 5:
		var a := maxf(layer-1,0) * PI / 6.0
		var depth := -h.z if layer == 0 else h.z - bevel * (1.0 - sin(a))
		var r := radius - bevel * (1.0 - cos(a))
		var pos := center + rot.z * depth
		var start := _v.size()
		for i in n:
			var normal := edges[i] * cos(a) + rot.z * sin(a)
			_point(pos + corners[i] + edges[i] * r,normal,Vector2(float(i)/n,layer*0.25),tint)
		if layer > 0:
			for i in n:
				var next := (i+1)%n
				_face(previous+i,previous+next,start+next,start+i)
		previous = start
		if layer == 0 or layer == 4:
			var idx := _v.size()
			var axis := rot.z if layer == 4 else -rot.z
			_point(pos,axis,Vector2(0.5,0.5),tint)
			for i in n:
				var v := corners[i] + edges[i]*r
				var uv := Vector2(v.dot(rot.x)/h.x,-v.dot(rot.y)/h.y)
				_point(pos+v,axis,Vector2(0.5,0.5)+0.5*uv,tint)
				var p := idx+1+i
				var q := idx+1+(i+1)%n
				_idx.append_array(PackedInt32Array([idx,q,p] if layer == 4 else [idx,p,q]))


## Captive release for the interchangeable crown strip. The two feet
## follow the fore and aft radii of the dome.
func _crown_lock(rise: float) -> void:
	for theta: float in [0.72,2.56]:
		var p := Vector3(0,0.067+rise*sin(theta),-0.014+0.141*cos(theta))
		var normal := Vector3(0,sin(theta)/rise,cos(theta)/0.141).normalized()
		var rot := Basis(Vector3.RIGHT,normal.cross(Vector3.RIGHT),normal)
		_case(p+normal*0.003,Vector3(0.035,0.031,0.005),SEAL,RUBBER,0.005,rot)
		_case(p+normal*0.0055,Vector3(0.031,0.025,0.004),RAIL,STEEL,0.004,rot)
		pipe(p+normal*0.007,p+normal*0.008,0.008,SEAL,RUBBER,20,true)
		pipe(p+normal*0.008,p+normal*0.009,0.006,ALLOY,STEEL,20,true)
		box(p+normal*0.009,Vector3(0.009,0.002,0.001),SEAL,RUBBER,0.0006,rot)
		for s in [-1,1]:
			box(p+rot*Vector3(s*0.012,0,0.0075),Vector3(0.002,0.012,0.001),STRIPE,TRIM,0.0005,rot)


func _hardware(s: float, pattern: String) -> void:
	var rot := Basis(Vector3.UP,s*PI*0.5)
	# Inset the visor pivot into the side wall. The flight kit omits the
	# deep bearing needed to carry lamps and the inspection camera.
	var flight := pattern == "flight"
	var scale_r := 0.69 if flight else 0.82
	var port := Vector3(s*0.135,-0.007,-0.014)
	_case(port,Vector3(0.136,0.147,0.032),SHELL,ENAMEL,0.044,rot)
	_case(port+rot.z*0.016,Vector3(0.123,0.129,0.006),SEAL,RUBBER,0.041,rot)
	_case(port+rot.z*0.020,Vector3(0.111,0.117,0.006),RAIL,PAINT if flight else STEEL,0.039,rot)
	var disk := port + rot.z*0.023
	_bearing(disk,rot,scale_r)
	for i in 6:
		var angle := i*TAU/6.0
		var v := rot * Vector3(cos(angle)*0.0385*scale_r,sin(angle)*0.0385*scale_r,0.009)
		box(disk+v,Vector3(0.005,0.005,0.002),SEAL,RUBBER,0.002,rot)
		box(disk+v+rot.z*0.001,Vector3(0.003,0.003,0.001),ALLOY,STEEL,0.001,rot)
	box(disk+rot.z*0.008,Vector3(0.038,0.01,0.003),SEAL,RUBBER,0.004,rot)
	box(disk+rot.z*0.01,Vector3(0.031,0.004,0.004),RAIL,STEEL,0.001,rot)
	var lamp := Vector3(s*0.143,0.057,0.061)
	if pattern == "flight":
		# A short rail ends at the visor pivot. It has no work light.
		_case(lamp-Vector3.BACK*0.021,Vector3(0.028,0.023,0.064),SEAL,RUBBER,0.009)
		_case(lamp+Vector3(0,0,0.008),Vector3(0.024,0.018,0.014),SHELL,ENAMEL,0.006)
		pipe(lamp+rot.z*0.011,lamp+rot.z*0.016,0.007,ALLOY,STEEL,12,true)
	elif pattern == "engineer" and s > 0.0:
		# The inspection camera clips onto the lamp rail. A recessed
		# glass element sits inside a stepped, ribbed rubber hood.
		_case(lamp,Vector3(0.052,0.048,0.094),SHELL,ENAMEL,0.015)
		_case(lamp+Vector3.UP*0.024,Vector3(0.025,0.006,0.06),SEAL,RUBBER,0.002)
		var base := lamp+Vector3.BACK*0.046
		pipe(base,base+Vector3.BACK*0.013,0.0225,RAIL,STEEL,28,true)
		for i in 3:
			var rib := base+Vector3.BACK*(0.002+0.003*i)
			pipe(rib,rib+Vector3.BACK*0.002,0.0235,SEAL,RUBBER,28,true)
		pipe(base+Vector3.BACK*0.012,base+Vector3.BACK*0.016,0.020,SEAL,RUBBER,28,true)
		pipe(base+Vector3.BACK*0.016,base+Vector3.BACK*0.017,0.014,ALLOY,STEEL,28,true)
		pipe(base+Vector3.BACK*0.017,base+Vector3.BACK*0.018,0.012,LENS,GLASS,28,true)
		pipe(base+Vector3.BACK*0.018,base+Vector3.BACK*0.019,0.008,Color("284147"),GLASS,20,true)
		pipe(base+Vector3.BACK*0.019,base+Vector3.BACK*0.0195,0.006,SEAL,GLASS,20,true)
	else:
		_case(lamp,Vector3(0.036,0.034,0.104),SEAL,RUBBER,0.013)
		_case(lamp+Vector3.BACK*0.046,Vector3(0.035,0.033,0.018),RAIL,STEEL,0.011)
		_case(lamp+Vector3.BACK*0.055,Vector3(0.029,0.024,0.003),SEAL,RUBBER,0.008)
		for i in 6:
			box(lamp+Vector3(0,0.017,0.004*i+0.007),Vector3(0.019,0.004,0.002),RAIL,STEEL,0.001)
		for i in 2:
			var lens := lamp+Vector3((i-0.5)*0.012,0,0.057)
			pipe(lens-Vector3.BACK*0.001,lens+Vector3.BACK*0.003,0.0055,ALLOY,STEEL,16)
			box(lens,Vector3(0.007,0.008,0.003),Color("aeecff"),LIGHT,0.003)
	var latch := Vector3(0.118*s,-0.083,0.112)
	var angle := Basis(Vector3.UP,s*0.84)*Basis(Vector3.BACK,-s*0.27)
	_case(latch,Vector3(0.036,0.060,0.016),SEAL,RUBBER,0.011,angle)
	_case(latch+angle.z*0.009,Vector3(0.030,0.053,0.010),RAIL,STEEL,0.009,angle)
	# A pivot and ribbed thumb tab inside a protective frame.
	var tab := latch + angle.z * 0.014
	_case(tab, Vector3(0.024,0.040,0.006), SEAL, RUBBER, 0.006, angle)
	_case(tab + angle.z * 0.004, Vector3(0.019,0.027,0.006), STRIPE, TRIM, 0.005, angle)
	pipe(tab + angle * Vector3(-0.013,0.016,0.002), tab + angle * Vector3(0.013,0.016,0.002), 0.0025, ALLOY)
	for i in 3:
		box(tab + angle * Vector3(0,(i-1)*0.007,0.007), Vector3(0.017,0.002,0.003), STRIPE, TRIM, 0.0008, angle)
	box(port+Vector3(-s*0.006,-0.025,-0.073),Vector3(0.038,0.088,0.028),STRIPE,TRIM,0.009,rot)
	box(port+Vector3(-s*0.015,-0.024,-0.102),Vector3(0.037,0.071,0.025),SEAL,GRILLE,0.006,rot)
