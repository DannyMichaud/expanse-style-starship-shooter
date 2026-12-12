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
static var _mesh: ArrayMesh


## Each crew slot keeps its finish across camera changes and ejection.
## Reuse the shell mesh, shader and maps. Only the sampling frame varies.
static func shell_finish(trim: Color, offset: float) -> ShaderMaterial:
	var material := finish(trim, 3.6)
	var angle := offset + 0.36
	material.set_shader_parameter(&"shell_frame", Vector4(cos(angle), sin(angle),
		fposmod(offset * 0.31, 1.0), fposmod(offset * 0.17, 1.0)))
	return material


func model() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	# Radius across, height, depth and fore/aft offset in millimetres.
	var body := [[102,-156,109,-8],[112,-145,114,-9],[125,-107,127,-12],[135,-62,137,-13],[139,15,142,-13]]
	for i in 17:
		var a := minf(1.569, i * PI / 32.0)
		body.append([135*cos(a),67+101*sin(a),141*cos(a),-14])
	_shell(body,SHELL,PAINT)
	_crown()
	_shell([[112,-154,115,-6],[123,-151,125,-6],[124,-143,125,-6],[116,-139,118,-6]],SEAL,RUBBER)
	_shell([[118,-159,121,-6],[122,-157,124,-6],[122,-153,124,-6]],ALLOY,STEEL)
	# Each band has a separate profile for the front and temples.
	_band([[-0.121,-0.076,0.137,0.149],[-0.086,-0.04,0.149,0.183],
		[0.068,0.042,0.149,0.183],[0.107,0.082,0.138,0.15]],SEAL,RUBBER)
	var dome := []
	for i in 17:
		var u := i / 16.0
		var d := sin(PI * u)
		dome.append([lerpf(-0.091,0.073,u),lerpf(-0.037,0.049,u),0.148+0.006*d,0.18+0.018*d])
	_band(dome,LENS,VISOR,1.347)
	_band([[0.068,0.045,0.153,0.188],[0.073,0.05,0.155,0.188],
		[0.079,0.057,0.154,0.183],[0.094,0.067,0.148,0.175],
		[0.109,0.081,0.13,0.127]],SHELL,PAINT)
	# Roll the visor carrier back into the crown. The last loop passes
	# below the shell so there is no sliver of daylight at the temples.
	_band([[0.109,0.081,0.13,0.127],[0.111,0.083,0.128,0.123],
		[0.111,0.083,0.117,0.099]], SEAL, RUBBER)
	_band([[0.073,0.049,0.156,0.189],[0.076,0.052,0.156,0.188]],RAIL,STEEL)
	_band([[-0.151,-0.101,0.121,0.135],[-0.132,-0.08,0.139,0.179],
		[-0.104,-0.044,0.152,0.189],[-0.089,-0.037,0.155,0.19],
		[-0.085,-0.033,0.149,0.181]],SHELL,PAINT)
	_band([[-0.102,-0.046,0.155,0.191],[-0.098,-0.042,0.156,0.192]],STRIPE,TRIM)
	box(Vector3(0,-0.125,0.173),Vector3(0.105,0.046,0.041),SEAL,RUBBER,0.013,Basis(Vector3.RIGHT,-0.33))
	for i in 8:
		box(Vector3((i-3.5)*0.011,-0.119,0.194),Vector3(0.005,0.028,0.005),RAIL,STEEL,0.002,Basis(Vector3.RIGHT,-0.33))
	for side: float in [-1.0,1.0]:
		_hardware(side)
	_mesh = build()
	return _mesh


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
func _crown() -> void:
	var profile := [[-0.255,-0.003],[-0.25,0.002],[-0.22,0.002],[-0.185,0.006],
		[-0.153,0.006],[-0.139,0.0035],[0.139,0.0035],[0.153,0.006],
		[0.185,0.006],[0.22,0.002],[0.25,0.002],[0.255,-0.003]]
	for j in range(1, profile.size()):
		var a: Array = profile[j-1]
		var b: Array = profile[j]
		var edge := mini(j, profile.size() - j)
		var tint := Color(SEAL, RUBBER) if edge < 3 else Color(SHELL, PAINT)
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
				var pos := Vector3(0,0.067,-0.014) + n * Vector3(0.135,0.101,0.141)
				points.append(pos + n * (p[1] - drop))
				normals.append((normal + n * 0.35).normalized())
			row(points, normals, tint, u, i == 0)


## Revolving the rim profile gives continuous metal faces
## between the pivot, the retaining ring and the elastomer seal.
func _bearing(center: Vector3, rot: Basis) -> void:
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
				points.append(center + (r * p[0] + rot.z * p[1]) * 0.001)
				normals.append((r * (b[1] - a[1]) + rot.z * (a[0] - b[0])).normalized())
			row(points, normals, tint, 0.0 if p == a else 1.0, p == a)


func _hardware(s: float) -> void:
	var rot := Basis(Vector3.UP,s*PI*0.5)
	var port := Vector3(s*0.142,-0.007,-0.014)
	box(port,Vector3(0.157,0.172,0.044),SHELL,PAINT,0.046,rot)
	box(port+rot.z*0.022,Vector3(0.139,0.153,0.008),SEAL,RUBBER,0.037,rot)
	box(port+rot.z*0.027,Vector3(0.127,0.139,0.009),RAIL,STEEL,0.029,rot)
	var disk := port + rot.z*0.031
	_bearing(disk, rot)
	for i in 6:
		var angle := i*TAU/6.0
		var v := rot * Vector3(cos(angle)*0.0385,sin(angle)*0.0385,0.009)
		box(disk+v,Vector3(0.005,0.005,0.002),SEAL,RUBBER,0.002,rot)
		box(disk+v+rot.z*0.001,Vector3(0.003,0.003,0.001),ALLOY,STEEL,0.001,rot)
	box(disk+rot.z*0.008,Vector3(0.038,0.01,0.003),SEAL,RUBBER,0.004,rot)
	box(disk+rot.z*0.01,Vector3(0.031,0.004,0.004),RAIL,STEEL,0.001,rot)
	var lamp := Vector3(s*0.147,0.06,0.062)
	box(lamp,Vector3(0.036,0.034,0.104),SEAL,RUBBER,0.01)
	box(lamp+Vector3.BACK*0.046,Vector3(0.035,0.033,0.018),RAIL,STEEL,0.006)
	box(lamp+Vector3.BACK*0.055,Vector3(0.029,0.024,0.003),SEAL,RUBBER,0.006)
	for i in 2:
		var lens := lamp+Vector3((i-0.5)*0.012,0,0.057)
		pipe(lens-Vector3.BACK*0.001,lens+Vector3.BACK*0.003,0.0055,ALLOY,STEEL,16)
		box(lens,Vector3(0.007,0.008,0.003),Color("aeecff"),LIGHT,0.003)
	var latch := Vector3(0.118*s,-0.083,0.112)
	var angle := Basis(Vector3.UP,s*0.84)*Basis(Vector3.BACK,-s*0.27)
	box(latch,Vector3(0.041,0.073,0.021),SEAL,RUBBER,0.008,angle)
	box(latch+angle.z*0.012,Vector3(0.035,0.063,0.012),RAIL,STEEL,0.006,angle)
	# A pivot and ribbed thumb tab inside a protective frame.
	var tab := latch + angle.z * 0.02
	box(tab, Vector3(0.026,0.046,0.006), SEAL, RUBBER, 0.004, angle)
	box(tab + angle.z * 0.004, Vector3(0.022,0.031,0.006), STRIPE, TRIM, 0.004, angle)
	pipe(tab + angle * Vector3(-0.014,0.019,0.002), tab + angle * Vector3(0.014,0.019,0.002), 0.003, ALLOY)
	for i in 3:
		box(tab + angle * Vector3(0,(i-1)*0.007,0.007), Vector3(0.017,0.002,0.003), STRIPE, TRIM, 0.0008, angle)
	box(port+Vector3(0,-0.025,-0.085),Vector3(0.044,0.107,0.032),STRIPE,TRIM,0.01,rot)
	box(port+Vector3(0,-0.024,-0.118),Vector3(0.042,0.084,0.027),SEAL,GRILLE,0.006,rot)
