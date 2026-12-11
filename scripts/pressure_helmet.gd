extends "res://scripts/close_mesh.gd"
## Rigid portrait helmet. Sections measured from the head pivot (Y up).
## Separate woven seals, laminated face shield, brow and breakaway catches.
const SEAL := Color("111419")
const SHELL := Color("353e47")
const RAIL := Color("636a72")
const ALLOY := Color("9aa4ac")
const LENS := Color("10222a")
const STRIPE := Color("d74219")
const SEGMENTS := 48
static var _mesh: ArrayMesh


func model() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	# Radius across, height, depth and fore/aft offset in millimetres.
	_shell([[102,-156,109,-8],[112,-145,114,-9],[125,-107,127,-12],[135,-62,137,-13],
		[139,15,142,-13],[135,67,141,-14],[119,109,129,-13],[100,131,112,-13],
		[76,150,86,-13],[42,163,47,-13],[1,168,1,-13]],SHELL,PAINT)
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
	_band(dome,LENS,GLASS,1.347)
	_band([[0.068,0.045,0.153,0.188],[0.073,0.05,0.155,0.188],
		[0.079,0.057,0.154,0.183],[0.094,0.067,0.148,0.175],
		[0.109,0.081,0.13,0.127]],SHELL,PAINT)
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


func _hardware(s: float) -> void:
	var rot := Basis(Vector3.UP,s*PI*0.5)
	var port := Vector3(s*0.142,-0.007,-0.014)
	box(port,Vector3(0.157,0.172,0.044),SHELL,PAINT,0.046,rot)
	box(port+rot.z*0.022,Vector3(0.139,0.153,0.008),SEAL,RUBBER,0.037,rot)
	box(port+rot.z*0.027,Vector3(0.127,0.139,0.009),RAIL,STEEL,0.029,rot)
	var disk := port + rot.z*0.031
	for i in 3:
		var a := disk + rot.z*i*0.003
		pipe(a,a+rot.z*0.004,0.055-i*0.008,[SEAL,ALLOY,SEAL][i],STEEL,32)
	box(disk+rot.z*0.008,Vector3(0.078,0.078,0.006),SHELL,PAINT,0.026,rot)
	for i in 6:
		var angle := i*TAU/6.0
		var v := rot * Vector3(cos(angle)*0.042,sin(angle)*0.042,0.011)
		box(disk+v,Vector3(0.006,0.006,0.005),ALLOY,STEEL,0.002,rot)
	var lamp := Vector3(s*0.147,0.06,0.062)
	box(lamp,Vector3(0.036,0.034,0.104),SEAL,RUBBER,0.01)
	box(lamp+Vector3.BACK*0.046,Vector3(0.035,0.033,0.018),RAIL,STEEL,0.006)
	for i in 2:
		box(lamp+Vector3((i-0.5)*0.012,0,0.056),Vector3(0.009,0.015,0.003),Color("aeecff"),LIGHT,0.003)
	var latch := Vector3(0.118*s,-0.083,0.112)
	var angle := Basis(Vector3.UP,s*0.84)*Basis(Vector3.BACK,-s*0.27)
	box(latch,Vector3(0.041,0.073,0.021),SEAL,RUBBER,0.008,angle)
	box(latch+angle.z*0.012,Vector3(0.035,0.063,0.012),RAIL,STEEL,0.006,angle)
	box(latch+angle.z*0.019,Vector3(0.024,0.035,0.006),STRIPE,TRIM,0.004,angle)
	box(port+Vector3(0,-0.025,-0.085),Vector3(0.044,0.107,0.032),STRIPE,TRIM,0.01,rot)
	box(port+Vector3(0,-0.024,-0.118),Vector3(0.042,0.084,0.027),SEAL,GRILLE,0.006,rot)
