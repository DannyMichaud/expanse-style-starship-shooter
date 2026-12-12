extends MeshInstance3D
## Close-up work fittings and contact frames. The mesh, both gloves and the
## compartment sound use one action clock, stopped while pinned under thrust.
const Parts := preload("res://scripts/close_mesh.gd")
const Glove := preload("res://scripts/suit_glove.gd")
const CASE := Color("444c52")
const BOOT := Color("141920")
const LOCK := Color("b5652e")
const STEEL := Color("93989a")
const PALE := Color("bebcb1")
const GRIP_L := Vector3(-0.148,0,0)
const PIVOT := Vector3(0.227,0.304,0.494)
const LEVER := Vector3(-0.394,0,0)
const HANDLE := Vector3(-0.259,0.118,0)
const RADIUS := 0.031
const KEY := Vector3(0.063,0.083,-0.012)
const CLASP := Vector3(0,-0.043,0.088)
const BAIL := Vector3(0,0.045,0.056)
static var _cache := {}
var _moving := MeshInstance3D.new()
var _detail := MeshInstance3D.new()
var _kind := ""
var _throw := 0.0
var _shift := Vector3.ZERO
var left := Transform3D.IDENTITY
var right := Transform3D.IDENTITY
var attitude := Vector3.ZERO
var look := Vector2.ZERO
var contact := ""
var presenting := 0.0
var pointing := 1.0


func _init(finish: Material) -> void:
	material_override = finish
	_moving.material_override = finish
	_detail.material_override = finish
	add_child(_moving)
	_moving.add_child(_detail)


func _equip(task: String) -> void:
	if not _cache.has(task):
		var shell := Parts.new()
		var moving := Parts.new()
		var detail := Parts.new()
		match task:
			"brace_joint": _jack(shell,moving)
			"seal": _roller(shell,moving,detail)
			"triage": _slate(shell,moving,detail)
			"patch_suit", "transfer": _wrap(shell,moving,task == "transfer")
		_cache[task] = [shell.build(), moving.build(), detail.build() if task in ["seal","triage"] else null]
	mesh = _cache[task][0]
	_moving.mesh = _cache[task][1]
	_detail.mesh = _cache[task][2]
	_kind = task


static func _stroke(t: float, a: float, b: float, c: float, d: float) -> float:
	return smoothstep(a,b,t) - smoothstep(c,d,t)


func _grip(frame: Transform3D, at: Vector3, side: float, roll := 0.0) -> Transform3D:
	var palm := frame.basis * Basis(Vector3.RIGHT,-PI*0.5) * Basis(Vector3.UP,-side*PI*0.5)*Basis(Vector3.RIGHT,roll)
	return Transform3D(palm,frame*at - palm*Glove.GRIP - _shift)


func present(task: String, elapsed: float, lift: float, id: float, shift: Vector3, oxygen: float, partner: Vector3,
		sleeve_at: Vector3, sleeve_weight: float) -> Vector3:
	if task != _kind:
		_equip(task)
	show()
	_shift = shift
	contact = ""
	presenting = 0.0
	var age := elapsed*(1.0+0.073*sin(id))
	var drift := sin(age*1.73 + id)
	var check := sin(age*2.23 + id*0.8)
	var near := partner.length_squared() > 0.01
	var turn := clampf(atan2(partner.x,partner.z),-1.1,1.1) if near else 0.0
	match task:
		"brace_joint":
			# Two ratchet throws, then a pause to check the jack collar.
			var t := fposmod(age,3.21)
			var full := _stroke(t,0.17,0.74,0.82,1.23)
			var short := _stroke(t,1.39,1.77,1.84,2.23)
			var load := full + short*(0.69 + 0.12*drift)
			if (t >= 0.82 and t < 1.23) or (t >= 1.84 and t < 2.23):
				contact = "brace_ratchet"
			# Transfer weight to the loaded side while the jack stays fixed.
			_shift += Vector3(-0.028,-0.012,0.014)*load*lift
			transform = Transform3D.IDENTITY
			_moving.transform = Transform3D(Basis(Vector3.BACK,-0.44+0.91*load),PIVOT)
			left = _grip(_moving.transform,LEVER,-1.0,-0.82)
			right = _grip(transform,Vector3(0.266,0.354,0.402),1.0,-0.25)
			attitude = Vector3(0.132*load-0.03,0.141-0.114*load,0.103*load)
			look = Vector2(0.38*smoothstep(2.19,2.69,t)*(1.0-smoothstep(2.73,3.21,t)),0.08+0.139*load)
		"seal":
			# Pressure pass, lift the roller clear, reset on the next track.
			var t := fposmod(age,1.98)
			var x := 0.193-0.293*_stroke(t,0.09,1.05,1.24,1.85)
			var h := 0.085*_stroke(t,1.08,1.31,1.74,1.98)
			var track := -0.041*cos(PI*(floorf(age/1.98)+smoothstep(1.26,1.79,t)))
			if t >= 0.09 and t < 1.05:
				contact = "seal_roller"
			_shift += Vector3(x*0.134,h*0.09,0.012-0.18*h)*lift
			transform = Transform3D(Basis(Vector3.RIGHT,0.18),Vector3(-0.003,0.112,0.536))
			_moving.transform = Transform3D(Basis.IDENTITY,Vector3(x,h+RADIUS,track))
			_detail.basis = Basis(Vector3.BACK,(0.193-x)/RADIUS)
			left = _grip(transform,HANDLE,-1.0,-0.27)
			right = _grip(transform*_moving.transform,Vector3.UP*0.108,1.0,-0.62+x*1.52)
			attitude = Vector3(0.15-0.97*h,0.57*x,-0.164*x)
			look = Vector2(x*1.03,0.213-h)
		"triage":
			# Read the linked suit, rock the selector, glance up at the crew.
			var t := fposmod(age,3.36)
			var press := _stroke(t,0.37,0.64,0.76,1.06) + _stroke(t,1.21,1.43,1.54,1.82)
			var scan := _stroke(t,1.88,2.46,2.89,3.36)
			pointing = 1.0 - 0.72 * scan
			if press > 0.975:
				contact = "slate_click"
			var at := Vector3(-0.057,0.049,0.239).lerp(Vector3(-0.065+0.012*drift,0.258+0.018*check,0.507),lift)
			at.z += 0.071*sin(PI*lift)
			# Lower the slate and turn to the actual suit during the
			# reading interval. The selector is still linked at both taps.
			if near:
				at += Vector3(turn*0.049,-0.076,-0.024)*scan
			var rot := Basis(Vector3.UP,0.14*check*lift+turn*0.19*scan)*Basis(Vector3.RIGHT,0.23*lift-0.13*scan)
			transform = Transform3D(rot,at + shift)
			_moving.transform = Transform3D(Basis.IDENTITY,KEY-Vector3.UP*0.004*press)
			# The exposed strip repeats the linked crew member's air reserve.
			_detail.transform = Transform3D(Basis.from_scale(Vector3(clampf(oxygen,0.01,1.0),1,1)),
				Vector3(0.036,0.033,0.035)-_moving.position)
			left = _grip(transform,GRIP_L,-1.0,-0.19)
			var palm := rot*Basis(Vector3.UP,-0.67)*Basis(Vector3.RIGHT,-1.32)*Basis(Vector3.UP,-PI*0.5)
			var hover := Vector3(0.038+0.04*scan,0.067+0.022*scan,-0.017)*(1.0-press)
			var pad := transform*(_moving.position+Vector3.UP*0.007+hover)
			right = Transform3D(palm,pad - palm*Glove.PROBE - shift)
			attitude = Vector3(-0.116-0.054*scan,0.057*check,0.027*press)
			look = Vector2(-0.14+scan*(0.46+0.07*drift),0.31-0.374*scan)
			if near:
				attitude.y += turn*0.22*scan
				look = look.lerp(Vector2(turn*0.84,0.055-partner.y*0.48),scan)
		"patch_suit", "transfer":
			var t := fposmod(age,2.95)
			_throw = _stroke(t,0.24,0.95,2.12,2.73)
			var twist := 0.16*drift-0.21*_throw
			var palm := Basis(Vector3.BACK,1.77+twist)*Basis(Vector3.UP,PI-0.32)
			left = Transform3D(palm,Vector3(0.021+0.019*check,0.264+0.078*_throw,0.373+0.017*drift))
			attitude = Vector3(-0.077+0.059*_throw,0.126,-0.033*check)
			look = Vector2(-0.14+0.052*drift,0.28-0.046*_throw)
			if task == "transfer":
				# Prepare a separate collar for a crewmate in the free hand.
				var collar := Basis(Vector3.BACK,PI*0.5+twist)
				var at := Vector3(-0.046,0.043,0.256).lerp(Vector3(-0.032,0.274+0.027*check,0.418),lift)
				at.z += 0.072*sin(PI*lift)
				if near:
					var offer := _stroke(t,0.88,1.57,1.95,2.69)
					look = look.lerp(Vector2(turn*0.8,0.02),offer)
					attitude.y += 0.12*turn*offer
					at += Vector3(0.057*turn,0.018,0.037)*offer
					# Turn the closed clamp to the sleeve for a size check.
					# Keep the grip and buckle in both hands throughout.
					var side := signf(sleeve_at.x)
					var reach := absf(sleeve_at.x)
					presenting = lift * offer * smoothstep(0.0,1.0,sleeve_weight)
					presenting *= smoothstep(0.39,0.48,reach) * (1.0-smoothstep(0.71,0.81,reach))
					presenting *= 1.0 - smoothstep(0.102,0.21,absf(sleeve_at.z-0.27))
					# The near cuff and handle project different distances from the clamp centre.
					var gap := 0.292 if side > 0 else 0.311
					var target := Vector3(clampf(side*(reach-gap),-0.38,0.42),clampf(sleeve_at.y,0.25,0.365),clampf(sleeve_at.z,0.21,0.34))
					at = at.lerp(target-shift,presenting)
					collar = Basis(Vector3.UP,0.53*side*presenting)*collar
					attitude.y += (0.38*side-0.126)*presenting
					attitude.z -= 0.21*side*presenting
				transform = Transform3D(collar,at+shift)
				left = _grip(transform.rotated_local(Vector3.BACK,-PI*0.5),Vector3.LEFT*0.157,-1.0,-0.22)
				_latch()
	return _shift


# Bind the wrap to the solved sleeve. The second wrist then follows the
# over-centre buckle, including during the low-gravity inspection roll.
func sleeve(wrist: Vector3, fore: Basis) -> void:
	var normal := Vector3(0,-0.27,1).slide(fore.y).normalized()
	transform = Transform3D(Basis(fore.y.cross(normal),fore.y,normal),wrist + _shift + fore.y*0.128)
	_latch()


func _latch() -> void:
	_moving.transform = Transform3D(Basis(Vector3.RIGHT,1.06*(1.0-_throw)),CLASP)
	var palm := basis * Basis(Vector3.RIGHT,PI+0.87)
	right = Transform3D(palm,transform*(_moving.transform*BAIL) - palm*Glove.GRIP - _shift)


static func _handle(m: Parts, at: Vector3) -> void:
	m.pipe(at-Vector3.UP*0.067,at+Vector3.UP*0.067,0.016,BOOT,Parts.TREAD,16)
	for side: float in [-1.0,1.0]:
		var end := at+Vector3.UP*side*0.064
		m.pipe(end,end+Vector3.UP*side*0.012,0.019,STEEL,Parts.STEEL,16)
		m.box(end+Vector3.UP*side*0.013,Vector3(0.031,0.012,0.031),CASE,Parts.PAINT,0.008)


static func _jack(m: Parts, arm: Parts) -> void:
	var center := Vector3(0.366,0,0.529)
	# The column bears on the upper and lower deck plates, independent of
	# the operator's moving pelvis. The lever turns about its real axle.
	m.pipe(center+Vector3.DOWN*0.912,center+Vector3.UP*1.85,0.041,STEEL,Parts.STEEL,20)
	m.pipe(center+Vector3.DOWN*0.91,center+Vector3.UP*0.246,0.058,CASE,Parts.PAINT,20)
	for y: float in [-0.916,1.858]:
		m.box(center+Vector3.UP*y,Vector3(0.22,0.051,0.18),BOOT,Parts.RUBBER,0.008)
		m.box(center+Vector3.UP*y*0.968,Vector3(0.169,0.041,0.16),STEEL,Parts.STEEL,0.007)
	for y: float in [-0.44,0.089,0.461,1.16]:
		m.pipe(center+Vector3.UP*y,center+Vector3.UP*(y+0.041),0.067,LOCK,Parts.PAINT,16)
	m.box(center+Vector3.UP*0.29,Vector3(0.138,0.289,0.143),CASE,Parts.PAINT,0.029)
	m.box(PIVOT+Vector3(0.086,0,0.076),Vector3(0.225,0.142,0.065),BOOT,Parts.RUBBER,0.024)
	m.pipe(PIVOT+Vector3.FORWARD*0.045,PIVOT+Vector3.BACK*0.116,0.046,STEEL,Parts.STEEL,20)
	m.pipe(PIVOT+Vector3.BACK*0.11,PIVOT+Vector3.BACK*0.128,0.024,BOOT,Parts.RUBBER,6)
	m.box(PIVOT+Vector3.BACK*0.128,Vector3(0.032,0.032,0.006),STEEL,Parts.STEEL,0.011)
	var fixed := Vector3(0.266,0.354,0.402)
	_handle(m,fixed)
	for side: float in [-1.0,1.0]:
		var end := fixed + Vector3.UP*0.072*side
		m.pipe(end,end+Vector3(0.1,0,0.129),0.013,CASE,Parts.STEEL)
		arm.box(LEVER+Vector3(0.044,side*0.072,0),Vector3(0.096,0.021,0.034),LOCK,Parts.PAINT)
	arm.box(Vector3(-0.156,0,0),Vector3(0.328,0.045,0.044),CASE,Parts.PAINT,0.01)
	arm.box(Vector3(-0.178,0,0.022),Vector3(0.196,0.019,0.001),BOOT,Parts.RUBBER)
	arm.box(Vector3(-0.31,0,0),Vector3(0.027,0.162,0.041),LOCK,Parts.PAINT)
	_handle(arm,LEVER)


static func _roller(m: Parts, frame: Parts, drum: Parts) -> void:
	# One exposed cassette in the deck, tilted up on its maintenance legs.
	var upright := Basis(Vector3.RIGHT,-0.18)
	m.box(Vector3(0,-0.073,0),Vector3(0.651,0.121,0.355),CASE,Parts.PAINT,0.026)
	for side: float in [-1.0,1.0]:
		var post := Vector3(side*0.246,-0.09,0)
		m.pipe(post,post-upright.y*0.966,0.039,CASE,Parts.PAINT,14)
		m.box(post-upright.y*0.944,Vector3(0.146,0.049,0.184),BOOT,Parts.RUBBER,0.01,upright)
		m.box(Vector3(0,-0.061,side*0.178),Vector3(0.574,0.067,0.008),BOOT,Parts.RUBBER)
		for k in 3:
			m.box(Vector3((k-1)*0.188,-0.044,side*0.185),Vector3(0.064,0.064,0.021),STEEL,Parts.STEEL,0.01)
		m.box(Vector3(-0.259,0.052,side*0.068),Vector3(0.025,0.13,0.022),LOCK,Parts.PAINT)
	m.box(Vector3(0.034,-0.008,0),Vector3(0.436,0.016,0.219),BOOT,Parts.TREAD,0.003)
	m.box(Vector3(0.034,-0.002,0),Vector3(0.394,0.004,0.182),PALE,Parts.RUBBER,0.001)
	_handle(m,HANDLE)
	m.box(HANDLE+Vector3.UP*0.069,Vector3(0.026,0.022,0.159),LOCK,Parts.PAINT)
	for side: float in [-1.0,1.0]:
		frame.box(Vector3(0,0.091,0.058*side),Vector3(0.023,0.196,0.014),LOCK,Parts.PAINT)
		frame.box(Vector3(0,0.176,0.024*side),Vector3(0.029,0.022,0.07),CASE,Parts.PAINT)
		drum.box(Vector3(0,0,side*0.049),Vector3(0.046,0.046,0.01),STEEL,Parts.STEEL,0.018)
	_handle(frame,Vector3.UP*0.108)
	drum.pipe(Vector3.FORWARD*0.049,Vector3.BACK*0.049,RADIUS,BOOT,Parts.RUBBER,24)
	drum.pipe(Vector3.FORWARD*0.069,Vector3.BACK*0.069,0.009,STEEL,Parts.STEEL,8)
	drum.box(Vector3(0,0,0.069),Vector3(0.017,0.007,0.003),CASE,Parts.PAINT,0.001)


static func _slate(m: Parts, key: Parts, reserve: Parts) -> void:
	m.box(Vector3.ZERO,Vector3(0.211,0.151,0.046),BOOT,Parts.RUBBER,0.021)
	m.box(Vector3(0,0,0.022),Vector3(0.194,0.136,0.019),PALE,Parts.PAINT,0.013)
	m.box(Vector3(0,0,-0.024),Vector3(0.182,0.123,0.006),BOOT,Parts.DISPLAY,0.006,Basis(Vector3.UP,PI))
	for size in [Vector3(0.026,0.081,0.002),Vector3(0.082,0.026,0.003)]:
		m.box(Vector3(-0.031,0,0.032),size,Color("107674"),Parts.PAINT,0)
	for i in 4:
		m.box(Vector3(0.054,0.033-0.021*i,0.032),Vector3(0.042,0.011,0.004),BOOT,Parts.RUBBER,0.002)
		if i != 0:
			m.box(Vector3(0.054,0.033-0.021*i,0.035),Vector3(0.024,0.004,0.002),CASE,Parts.PAINT,0.001)
	reserve.box(Vector3(0.018,0,0),Vector3(0.036,0.004,0.002),Color("47b2aa"),Parts.LIGHT,0.001)
	for side: float in [-1.0,1.0]:
		m.box(Vector3(-0.114,side*0.069,0),Vector3(0.083,0.024,0.036),CASE,Parts.PAINT)
	_handle(m,GRIP_L)
	m.box(KEY-Vector3.UP*0.009,Vector3(0.061,0.012,0.042),CASE,Parts.PAINT)
	key.box(Vector3.ZERO,Vector3(0.049,0.014,0.034),LOCK,Parts.RUBBER,0.004)


static func _wrap(m: Parts, clasp: Parts, transfer: bool) -> void:
	if transfer:
		var grip := Vector3.UP*0.157
		m.pipe(grip-Vector3.RIGHT*0.073,grip+Vector3.RIGHT*0.073,0.016,BOOT,Parts.TREAD,16)
		for side: float in [-1.0,1.0]:
			m.box(Vector3(side*0.068,0.111,0),Vector3(0.021,0.116,0.038),CASE,Parts.PAINT)
		m.pipe(Vector3.DOWN*0.071,Vector3.UP*0.071,0.085,BOOT,Parts.RUBBER,32)
	m.pipe(Vector3.DOWN*0.069,Vector3.UP*0.069,0.091,PALE,Parts.RUBBER,32)
	for side: float in [-1.0,1.0]:
		for y: float in [0.033,0.061]:
			var pos := Vector3.UP*side*y
			m.pipe(pos,pos+Vector3.UP*0.009*side,0.094,LOCK if y < 0.05 else BOOT,Parts.RUBBER,32)
		var end := BAIL + Vector3.RIGHT*0.065*side
		clasp.pipe(Vector3.RIGHT*0.065*side,end,0.009,STEEL,Parts.STEEL)
		m.box(CLASP + Vector3.RIGHT*side*0.064,Vector3(0.022,0.039,0.058),CASE,Parts.PAINT)
	m.box(Vector3(0,0,0.091),Vector3(0.126,0.113,0.024),BOOT,Parts.RUBBER,0.012)
	clasp.pipe(Vector3.LEFT*0.08,Vector3.RIGHT*0.08,0.013,STEEL,Parts.STEEL)
	clasp.pipe(BAIL-Vector3.RIGHT*0.071,BAIL+Vector3.RIGHT*0.071,0.016,LOCK,Parts.TREAD,16)
