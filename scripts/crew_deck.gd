extends MeshInstance3D
## The near side of one open flight-deck bay in F6. Coordinates below
## are metres from deck level, with the removable bulkhead facing +Z.
const Parts := preload("res://scripts/close_mesh.gd")
const Breach := preload("res://scripts/cabin_breach.gd")
const DECK := Basis(Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT)
const INK := Color("111820")
const SEAL := Color("080c12")
const FACE := Color("485261")
const EDGE := Color("88939e")
const SKIN := Color("a3a9a8")
const COOL := Color("ceeaff")
const WARM := Color("ffa250")
# Material subtypes in equipment.gdshader.
const VESSEL := 0.014
const HATCH_SKIN := 0.031
const WEBBING := 0.231
const LEGEND := 0.337
const PRESSURE := 0.37
const ATTITUDE := 0.418
const MOTION := 0.438
const WALL_BAYS := 6
const BAY_WIDTH := 1.6
const STORES_BACK := -4.06
const TRACK_LIP := 0.128
const PITCH := 1.32
const FIRST_PANEL := -3.43 + 0.793
const DECK_ROWS := 9
const NEAR_WALL := FIRST_PANEL + (DECK_ROWS - 0.5) * PITCH
const WEB_DECK := "res://web_cache/deck.res"
const WEB_BRIDGE := "res://web_cache/bridge.res"
const WEB_PLANT := "res://web_cache/plant.res"
static var _room: ArrayMesh
static var _plating: ArrayMesh
static var _glazing: ArrayMesh
static var _life_support: ArrayMesh
static var _engineering: ArrayMesh
static var _operations: ArrayMesh
static var _stores: Array[ArrayMesh] = []
static var _bridge_stores: Array[ArrayMesh] = []
static var _plant_stores: Array[ArrayMesh] = []
static var _shaft: ArrayMesh
static var _stand: ArrayMesh
var _origin_x := INF
var _finish: ShaderMaterial
var _floor := MeshInstance3D.new()
var _lining := ShaderMaterial.new()
var _mount := MeshInstance3D.new()
var _equipment := MeshInstance3D.new()
var _lockers := MeshInstance3D.new()
var _ports := MeshInstance3D.new()
var _lamps: Array[SpotLight3D] = []
var _breach: Breach
var _section := -1
var _pressure := 1.0
var _leaks := 0
var _previous := -INF


func _init(trim: Color) -> void:
	# The web export bakes the static meshes. Keep materials, lighting
	# and station placement live, and load each section on first use.
	if _room == null and OS.has_feature("web") and ResourceLoader.exists(WEB_DECK):
		var deck := load(WEB_DECK)
		if deck != null:
			_room = deck.get_meta(&"room")
			_plating = deck.get_meta(&"plating")
			_glazing = deck.get_meta(&"glazing")
			_life_support = deck.get_meta(&"life_support")
			_shaft = deck.get_meta(&"shaft")
			_stand = deck.get_meta(&"stand")
			_stores.assign(deck.get_meta(&"stores"))
			_bridge_stores.assign(deck.get_meta(&"bridge_stores"))
	if _room == null:
		var room := Parts.new()
		var floor_panels := Parts.new()
		var air := Parts.new()
		var glass := Parts.new()
		for i in range(-WALL_BAYS, WALL_BAYS + 1):
			_bay(room, air, glass, floor_panels, i)
		for side: float in [-1.0,1.0]:
			_end_wall(room, side)
			_service_frame(room, side)
		_return_duct(room)
		_room = room.build()
		_plating = floor_panels.build()
		_glazing = glass.build()
		var laminate := StandardMaterial3D.new()
		laminate.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		laminate.albedo_color = Color(0.13, 0.25, 0.31, 0.24)
		laminate.roughness = 0.10
		laminate.metallic_specular = 0.78
		_glazing.surface_set_material(0, laminate)
		_life_support = air.build()
		# Alternate medical and service stores across consecutive runs.
		# On the bridge the port display takes the place of the EVA bin.
		for order in 2:
			var cases := Parts.new()
			var x := WALL_BAYS * BAY_WIDTH * (0.5 - order)
			_locker_pair(cases,x)
			_bridge_stores.append(cases.build())
			# The lower shelf belongs to this run. Keep its contents in
			# the same place as the deck rebases one bay group over.
			_umbilical(cases,Vector3(2*BAY_WIDTH-x,1.475,-3.194))
			_case(cases,Vector3(2*BAY_WIDTH+x,1.475,-3.194),false)
			_stores.append(cases.build())
		var lift := Parts.new()
		for i in range(-4, 5):
			_lift(lift, i)
		_shaft = lift.build()
		var pedestal := Parts.new()
		_pedestal(pedestal)
		_stand = pedestal.build()
	mesh = _room
	_finish = Parts.finish(trim)
	_finish.set_shader_parameter(&"cabin", true)
	material_override = _finish
	_lining.shader = preload("res://shaders/cabin_lining.gdshader")
	_lining.set_shader_parameter(&"walkway",true)
	_lining.set_shader_parameter(&"fleet",trim)
	_lining.set_shader_parameter(&"coating",preload("res://assets/finishes/blue_metal_plate_diff_1k.jpg"))
	_lining.set_shader_parameter(&"grain",preload("res://assets/finishes/blue_metal_plate_rough_1k.jpg"))
	_floor.mesh = _plating
	_floor.material_override = _lining
	add_child(_floor)
	_equipment.material_override = _finish
	_equipment.mesh = _life_support
	add_child(_equipment)
	_lockers.material_override = _finish
	_lockers.mesh = _stores[0]
	add_child(_lockers)
	_ports.mesh = _glazing
	_ports.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ports)
	_mount.mesh = _stand
	_mount.material_override = _finish
	add_child(_mount)
	if OS.has_feature("web"):
		# Keep the small fixtures paired with the same light types when
		# the camera changes seats. The physical light ranges stay fixed.
		for fixture: MeshInstance3D in [_mount, _ports, _lockers]:
			fixture.extra_cull_margin = 1.0
	# Every third equipment bay carries a hooded work light. A cone
	# reaches the equipment face without lighting the open side of F6.
	for i in range(-WALL_BAYS, WALL_BAYS, 3):
		var lamp := SpotLight3D.new()
		lamp.position = _lamp_position(i) + Vector3.DOWN * 0.028
		# Cross-light the instruments and point the storage lamps at the
		# retaining straps. Leave the passage between work areas darker.
		var bench := i%WALL_BAYS == 0
		lamp.basis = Basis.looking_at(Vector3(-0.31,-1.22,-1.31) if bench else Vector3(-0.49,-1.12,-2.12))
		lamp.spot_angle = 47.0 if bench else 38.0
		lamp.spot_angle_attenuation = 1.74
		lamp.spot_range = 3.46 if bench else 4.04
		lamp.shadow_enabled = RenderingServer.get_current_rendering_method() == "forward_plus"
		lamp.shadow_bias = 0.018
		lamp.shadow_normal_bias = 0.36
		lamp.shadow_blur = 1.87
		_lamps.append(lamp)
		add_child(lamp)


static func _locker_pair(cases: Parts, x: float) -> void:
	_rescue(cases,Vector3(-x,0,STORES_BACK))
	_service(cases,Vector3(x,0,STORES_BACK))
	for side: float in [-1.0,1.0]:
		var id := Vector3(side*x-BAY_WIDTH-0.313,2.132,-3.032)
		_legend(cases,id,"01" if side < 0 else "02",0.091,SKIN)
		_decal(cases,id+Vector3(0,-0.072,0),0.156,0.014,Color("70b9ab") if side < 0 else WARM)
		if side > 0:
			_inspection_card(cases,Vector3(side*x-BAY_WIDTH+0.319,1.392,-3.034))


static func _lamp_position(index: int) -> Vector3:
	return Vector3(index*BAY_WIDTH + 0.47,2.668,-1.484)


static func _kit_position(run: int) -> Vector2:
	var rack := 2*BAY_WIDTH - WALL_BAYS*BAY_WIDTH*(0.5-posmod(run,2))
	return Vector2(rack+0.184,FIRST_PANEL)


func _locker_order() -> void:
	# Aisle numbers increase toward -X in deck space. In operations
	# keep the casualty roll beside NAV instead of beside the pumps.
	var order := roundi(position.y / (WALL_BAYS * BAY_WIDTH))
	var stores := _stores[posmod(order,2)]
	if _equipment.mesh == _operations:
		stores = _bridge_stores[posmod(order+1,2)]
	elif _equipment.mesh == _engineering:
		stores = _plant_stores[posmod(order,2)]
		_lining.set_shader_parameter(&"kit", _kit_position(order))
	if _lockers.mesh != stores:
		_lockers.mesh = stores
	# The standby bank runs at half brightness. Like the stores, it
	# stays in the same aisle across a shift in the camera origin.
	for i in _lamps.size():
		var bank := posmod(order + (i >> 1) - 1, 2)
		var energy := 10.8 if i%2 == 0 else 9.3
		_lamps[i].light_energy = energy if bank == 0 else 0.5*energy


## The fourth wall is installed only for the lighting bake.
static func reflected_wall() -> ArrayMesh:
	var m := Parts.new()
	for i in range(-4,5):
		var x := i*1.32
		m.box(Vector3(x,1.4,-3.42),Vector3(1.29,2.8,0.34),INK,Parts.PAINT,0.08)
		m.box(Vector3(x,1.43,-3.21),Vector3(1.18,0.84,0.094),SEAL,Parts.DISPLAY,0.034)
		m.box(Vector3(x,2.14,-3.19),Vector3(1.11,0.051,0.14),COOL,Parts.LIGHT,0.01)
		m.box(Vector3(x,0.47,-3.19),Vector3(0.64,0.051,0.14),WARM,Parts.LIGHT,0.01)
		m.box(Vector3(x,0.866,-3.04),Vector3(1.18,0.08,0.54),EDGE,Parts.STEEL,0.026)
	return m.build()


func station(p: Vector3, seated: bool, pressure: float, climbing: bool) -> void:
	# Floor cassettes and equipment repeat at 1.32 and 9.6 m respectively.
	# Rebase on a whole repeat so the crew can pass down a long corridor.
	mesh = _shaft if climbing else _room
	_equipment.visible = not climbing
	_floor.visible = not climbing
	_lockers.visible = not climbing
	_ports.visible = not climbing
	# The equipment occupies the first row. Use the rest of the open
	# floor before rebasing, so crossing a bay leaves the far wall fixed.
	var row := (p.x-_origin_x-FIRST_PANEL)/PITCH
	if row < 0.70 or row > 5.46 or seated or climbing:
		_origin_x = snappedf(p.x, 2*PITCH)
	var origin := Vector3(_origin_x, snappedf(p.y, WALL_BAYS * BAY_WIDTH), p.z + 0.94)
	if climbing:
		origin = Vector3(p.x, p.y, snappedf(p.z, 2.9))
	transform = Transform3D(DECK, origin)
	if not climbing:
		_locker_order()
	for lamp in _lamps:
		lamp.visible = not climbing
	_mount.visible = seated
	_mount.position = DECK.inverse() * (p - position) - Vector3.UP * 0.94
	var sled := Vector3(_mount.position.x, _mount.position.z, 1.0 if seated else 0.0)
	_finish.set_shader_parameter(&"sled",sled)
	_lining.set_shader_parameter(&"sled",sled)
	_lining.set_shader_parameter(&"deck_origin",Vector2(-position.y,position.x))
	_finish.set_shader_parameter(&"aisle",-position.y)
	_finish.set_shader_parameter(&"deck_row",position.x)
	_lining.set_shader_parameter(&"pressure",pressure)
	_finish.set_shader_parameter(&"pressure", pressure)


## Sample the viewed compartment only. Changing seats or opening the camera
## in an already venting room must not replay the initial pressure impulse.
func atmosphere(cs: CrewSystem, member: CrewMember, launch: CrewDrift, now: float, view: Transform3D) -> void:
	var si := member.section_idx
	var p := cs.section_pressure[si]
	var leaks := cs.section_breaches[si]
	var changed := si != _section or now - _previous > 0.4
	if si != _section:
		# Use the same module-to-section map as the damage model. A
		# disabled drive still occupies its bay after the power fails.
		var sections: Dictionary = cs.ship.structure.layout.module_section
		var plant := false
		var ops := false
		for module: Dictionary in cs.ship.def.modules:
			if module.type == "cic" and sections[module.id] == si:
				ops = true
			if module.type in ["drive", "reactor"] and sections[module.id] == si:
				plant = true
		if plant:
			_equipment.mesh = _plant()
		elif ops:
			_equipment.mesh = _ops()
		else:
			_equipment.mesh = _life_support
		_locker_order()
		_lining.set_shader_parameter(&"plant",plant)
		_lining.set_shader_parameter(&"bridge",ops and not plant)
		_finish.set_shader_parameter(&"plant",plant)
		_finish.set_shader_parameter(&"bridge",ops and not plant)
		# Shield the glass on the watch station from direct glare.
		for lamp in _lamps:
			lamp.light_specular = 0.18 if _equipment.mesh == _operations else 0.56
		_finish.set_shader_parameter(&"bay_seed", Vector2(0.343*si,0.718*si))
	var task_light := Color("ffdda7") if _equipment.mesh == _engineering else Color("b6deff")
	var reserve := smoothstep(0.03,0.54,p)
	for i in _lamps.size():
		var normal := task_light if i%2 == 0 else Color("b7cbe2")
		_lamps[i].light_color = Color("ff4724").lerp(normal,reserve)
	if _equipment.mesh == _operations and _equipment.visible:
		# Use the same local axes as the pilot. Orbital up points away
		# from the centre of the planet, even in a zero-g coast.
		var local := cs.ship.sim_basis.transposed()
		var up := local * Vector3.UP
		var speed := local * cs.ship.velocity
		_finish.set_shader_parameter(&"attitude",Vector4(up.x,up.y,up.z,cs.ship.g_load))
		_finish.set_shader_parameter(&"motion",Vector4(speed.x,speed.y,speed.z,cs.ship.ang_vel.length()))
	var loss := 0.0 if changed else maxf(0.0, _pressure - p)
	if launch != null or leaks > 0:
		# A second hull hit or a separation can overwrite the compartment's
		# last leak on the very same tick. Follow the suit's actual path.
		var opening := cs._breach_pos[si]
		if launch != null:
			opening = member.pos + launch._rotation.transposed() * (launch._exit - launch._start)
		if _breach == null:
			_breach = Breach.new(_finish)
			add_child(_breach)
		if changed or _breach.opening != opening or (launch == null and leaks > _leaks):
			if launch == null:
				_breach.start(member.pos, opening, false, now, minf(1.0, loss * 3.3))
			else:
				_breach.start(member.pos, opening, true, now - launch.age, 1.0)
		_breach.update_flow(now, p, leaks, member.pos, transform, view)
	elif _breach != null:
		_breach.visible = false
		_breach.opening = Vector3.INF
	_section = si
	_pressure = p
	_leaks = leaks
	_previous = now


static func _lift(m: Parts, index: int) -> void:
	var y := index * 2.9
	m.box(Vector3(0,y,-1.03), Vector3(3.4,2.9,0.16), FACE, Parts.PAINT, 0)
	m.box(Vector3(0,y,-0.89), Vector3(1.33,2.43,0.141), INK, Parts.GRILLE, 0.12)
	for side: float in [-1.0,1.0]:
		m.box(Vector3(side*1.68,y,0),Vector3(0.125,2.9,2.14),FACE,Parts.STEEL,0)
		m.box(Vector3(side*1.62,y+1.25,0),Vector3(0.195,0.4,2.2),EDGE,Parts.PAINT,0.048)
		m.box(Vector3(side*1.25,y,-0.92),Vector3(0.171,2.58,0.18),INK,Parts.RUBBER)
		m.box(Vector3(side*1.25,y,-0.823),Vector3(0.071,1.88,0.032),COOL,Parts.LIGHT)
		m.pipe(Vector3(side*0.36,y-1.45,-0.51), Vector3(side*0.36,y+1.45,-0.51), 0.032, WARM, Parts.TRIM)
	for j in 10:
		var at := Vector3(0,y-1.45+j*0.29,-0.51)
		m.pipe(at-Vector3.RIGHT*0.36, at+Vector3.RIGHT*0.36, 0.024, EDGE)


static func _end_wall(m: Parts, side: float) -> void:
	var rot := Basis(Vector3.UP, -side*PI*0.5)
	var p := Vector3(side*((WALL_BAYS + 0.5)*BAY_WIDTH - 0.07),1.4,0.0)
	# Cover the full depth of the pressure sheet. At the end of a long
	# stride the viewer can see back past the original five locker bays.
	var depth := NEAR_WALL - STORES_BACK
	m.box(p + Vector3.BACK * (STORES_BACK + 0.5 * depth),
			Vector3(depth,3.0,0.12),INK,Parts.RUBBER,0,rot)
	_freight(m,Vector3(p.x-0.662*side,0,FIRST_PANEL+PITCH),rot,side<0)
	for j in 8:
		var along := (j-2)*1.48
		var at := p+rot*Vector3(along if j < 5 else side*along,0,0.08)
		m.box(at,Vector3(1.44,2.68,0.18),FACE,Parts.PAINT,0.16,rot)
		m.box(at+rot.z*0.09,Vector3(1.19,2.19,0.09),INK,Parts.RUBBER,0.101,rot)
		if j == (1 if side<0 else 4):
			_jump_seats(m,at,rot,side>0)
		elif j == 5 or (side<0 and j==0):
			_pack_rack(m,at,rot,j==5 and side<0)
		elif j == 2:
			# The passage ends at a filter bank in a bolted frame.
			m.box(at+rot.z*0.136,Vector3(1.07,1.91,0.026),FACE,Parts.GRILLE,0,rot)
			for i in 13:
				m.box(at+rot*Vector3(0,(i-6)*0.14,0.161),Vector3(1.05,0.033,0.046),EDGE,Parts.STEEL,0,rot)
			for sign_x: float in [-1.0,1.0]:
				m.box(at+rot*Vector3(sign_x*0.379,0,0.171),Vector3(0.073,2.041,0.039),INK,Parts.PAINT,0,rot)
		elif j % 2:
			# A stiffened plate with captive latches either side of the web.
			m.box(at+rot.z*0.137,Vector3(1.03,2.08,0.036),EDGE,Parts.PAINT,0.07,rot)
			m.box(at+rot*Vector3(0,-0.032,0.167),Vector3(0.112,2.01,0.038),FACE,Parts.PAINT,0,rot)
			for i in 2:
				var pin := at+rot*Vector3(0,(i-0.5)*1.052,0.17)
				m.box(pin,Vector3(0.894,0.078,0.035),FACE,Parts.PAINT,0,rot)
				m.box(pin+rot.z*0.016,Vector3(0.236,0.049,0.008),WARM,Parts.TRIM,0,rot)
			if j == 3 and side > 0:
				_reel(m,at+rot.z*0.186,rot)
		else:
			for i in 3:
				var cover := at+rot*Vector3(0,(i-1)*0.67,0.143)
				m.box(cover,Vector3(1.04,0.634,0.046),EDGE if i == 1 else FACE,Parts.PAINT,0.063,rot)
				m.box(cover+rot.z*0.031,Vector3(0.32,0.135,0.025),INK,Parts.RUBBER,0,rot)
				m.box(cover+rot.z*0.044,Vector3(0.248,0.026,0.006),EDGE,Parts.STEEL,0,rot)
		if j % 2:
			m.box(at+rot*Vector3(0,1.21,0.181),Vector3(0.98,0.045,0.019),COOL,Parts.LIGHT,0,rot)


## Fold-up seats face the cross aisle. The pins hold the pans upright,
## with the loose ends of the shoulder belts clipped to the release.
static func _jump_seats(m: Parts, wall: Vector3, rot: Basis, starboard: bool) -> void:
	var frame := Transform3D(rot,wall)
	var rail := frame*Vector3(0,-0.81,0.17)
	m.pipe(rail-rot.x*0.57,rail+rot.x*0.57,0.043,EDGE,Parts.STEEL,12,true)
	for side: float in [-1.0,1.0]:
		var seat := frame.translated_local(Vector3(0.301*side,0,0))
		var head := seat*Vector3(0,0.286,0.19)
		m.box(head,Vector3(0.372,0.273,0.209),Color("827662"),WEBBING,0.055,rot)
		m.box(seat*Vector3(0,-0.207,0.158),Vector3(0.519,0.773,0.12),FACE,WEBBING,0.049,rot)
		for edge: float in [-1.0,1.0]:
			var hinge := seat*Vector3(0.246*edge,-0.822,0.17)
			m.box(hinge,Vector3(0.067,0.209,0.262),FACE,Parts.STEEL,0.017,rot)
			m.box(hinge+rot.z*0.128,Vector3(0.04,0.074,0.032),WARM,Parts.TRIM,0.006,rot)
			var run := rot*Basis(Vector3.BACK,-0.25*edge)
			var strap := seat*Vector3(0.113*edge,-0.066,0.235)
			m.box(strap,Vector3(0.067,0.524,0.018),Color("ad8354"),WEBBING,0,run)
			m.box(strap+run.y*0.186,Vector3(0.081,0.047,0.047),EDGE,Parts.STEEL,0.006,run)
		var catch_at := seat*Vector3(0,-0.296,0.249)
		m.pipe(catch_at,catch_at+rot.z*0.032,0.067,EDGE,Parts.STEEL,12,true)
		m.pipe(catch_at,catch_at+rot.z*0.042,0.051,Color("b44328"),Parts.PAINT,8,true)
		var pan := seat*Vector3(0,-0.602,0.271)
		m.box(pan,Vector3(0.435,0.423,0.115),Color("626c71"),Parts.PAINT,0.048,rot)
		m.box(pan+rot.z*0.059,Vector3(0.355,0.311,0.011),INK,Parts.RUBBER,0.026,rot)
		_legend(m,pan+rot.z*0.067,"%02d" % ((3 if starboard else 1)+int(side>0)),0.123,SKIN,rot)
	var sign_at := frame*Vector3(0,0.711,0.136)
	m.box(sign_at,Vector3(1.025,0.216,0.043),FACE,Parts.TRIM,0.014,rot)
	_legend(m,sign_at+rot.z*0.024,"SEATS",0.104,Color.WHITE,rot)


## Stores packed under tension. Follow the curves of the loads with
## the retaining belts and pull the buckles against the outer roll.
static func _pack_rack(m: Parts, wall: Vector3, rot: Basis, rescue: bool) -> void:
	var frame := Transform3D(rot,wall)
	var end := frame*Vector3(0,0.91,0.179)
	m.box(end,Vector3(1.142,0.144,0.127),FACE,Parts.TRIM,0.009,rot)
	_legend(m,end+rot.z*0.065,"RESCUE" if rescue else "STORES",0.088,Color.WHITE,rot)
	for j in 4:
		var shelf := frame*Vector3(0,-0.958+j*0.451,0.227)
		m.box(shelf,Vector3(1.113,0.049,0.328),FACE,Parts.STEEL,0.008,rot)
		var roll := shelf+Vector3.UP*0.236
		var tone := Color("b5562b") if rescue else Color("aca084")
		if j==0 or (j==2 and not rescue):
			m.box(roll,Vector3(1.017,0.377,0.316),Color("547375"),Parts.PAINT,0.053,rot)
			m.box(roll+rot.z*0.159,Vector3(0.914,0.263,0.026),INK,Parts.GRILLE,0,rot)
			m.box(roll+rot.z*0.184,Vector3(0.332,0.086,0.077),EDGE,Parts.STEEL,0.018,rot)
			continue
		m.pipe(roll-rot.x*0.491,roll+rot.x*0.491,0.186,tone,Parts.RUBBER,16,true)
		var patch := roll+rot.z*0.19
		m.box(patch,Vector3(0.242,0.093,0.019),Color("e4d4b3"),Parts.PAINT,0.007,rot)
		_legend(m,patch+rot.z*0.011,"KIT%d" % j,0.045,INK,rot)
		for side: float in [-1.0,1.0]:
			var band := roll+rot.x*(0.314*side+0.032*sin(j*4.0))
			m.pipe(band-rot.x*0.034,band+rot.x*0.034,0.194,INK,WEBBING,16)
			var buckle := band+rot*Vector3(0,-0.029,0.194)
			m.box(buckle,Vector3(0.096,0.081,0.023),EDGE,Parts.STEEL,0.008,rot)
			m.box(buckle+rot.z*0.017,Vector3(0.06,0.042,0.011),INK,Parts.RUBBER,0,rot)


## Retractable service line on the end bulkhead. The hose pays out
## behind an open handwheel and locks into its clip below the drum.
static func _reel(m: Parts, hub: Vector3, rot: Basis) -> void:
	var axle := rot.z
	var oxide := Color("b34f2c")
	m.pipe(hub-axle*0.037,hub+axle*0.083,0.421,INK,Parts.RUBBER,32,true)
	m.pipe(hub+axle*0.082,hub+axle*0.11,0.43,oxide,Parts.PAINT,32,true)
	m.pipe(hub+axle*0.11,hub+axle*0.277,0.319,INK,Parts.RUBBER,32,true)
	var line := PackedVector3Array()
	var wheel := PackedVector3Array()
	var face := hub+axle*0.312
	for i in 97:
		var a := i*TAU/32.0
		var radial := rot.x*cos(a)-rot.y*sin(a)
		line.append(hub+radial*0.344+axle*(0.141+0.00136*i))
		if i <= 32:
			wheel.append(face+radial*0.406)
	for p: Vector3 in [Vector3(0.346,-0.338,0.272),Vector3(0.311,-0.49,0.256),
			Vector3(0.253,-0.615,0.222),Vector3(0.149,-0.692,0.179),Vector3(-0.146,-0.692,0.179)]:
		line.append(hub+rot*p)
	_hose(m,line,0.027,axle,Color(Color("393636"),Parts.RUBBER))
	_hose(m,wheel,0.029,axle,Color(oxide,Parts.PAINT))
	for i in 3:
		var spoke := rot*Basis(Vector3.BACK,i*TAU/3.0+0.62)
		m.box(face+spoke.y*0.235,Vector3(0.072,0.361,0.031),oxide,Parts.PAINT,0.01,spoke)
		m.box(face+spoke*Vector3(0,0.337,0.017),Vector3(0.063,0.049,0.005),SKIN,Parts.PAINT,0,spoke)
	m.pipe(face-axle*0.048,face+axle*0.039,0.136,oxide,Parts.PAINT,20,true)
	m.pipe(face+axle*0.038,face+axle*0.054,0.098,EDGE,Parts.STEEL,18,true)
	m.pipe(face+axle*0.054,face+axle*0.075,0.054,INK,Parts.STEEL,6,true)
	var plug := line[-1]
	m.box(plug+rot*Vector3(-0.103,0,-0.125),Vector3(0.198,0.186,0.159),FACE,Parts.PAINT,0.018,rot)
	m.pipe(plug,plug-rot.x*0.21,0.058,EDGE,Parts.STEEL,12,true)
	m.box(plug-rot.x*0.095,Vector3(0.043,0.151,0.148),oxide,Parts.PAINT,0.009,rot)


## Frame the cross aisle between the hatch and the end stores. These
## uprights lie outside the whole walkable run, including the shoulder
## room needed to help a second sailor. The raised trunk clears the lamps.
static func _service_frame(m: Parts, side: float) -> void:
	var rot := Basis(Vector3.UP,-side*PI*0.5)
	var foot := Vector3(side*4*BAY_WIDTH,0,FIRST_PANEL+PITCH)
	var inward := rot.z
	var amber := Color("c98c45")
	m.box(foot+Vector3.UP*0.071,Vector3(1.48,0.134,0.752),INK,Parts.RUBBER,0.036,rot)
	var crown := foot+Vector3.UP*2.54
	m.box(crown,Vector3(1.47,0.24,0.68),FACE,Parts.PAINT,0.041,rot)
	m.box(crown+inward*0.348,Vector3(1.04,0.128,0.018),INK,Parts.GRILLE,0,rot)
	for end: float in [-1.0,1.0]:
		var column := foot+rot.x*0.624*end
		m.box(column+Vector3.UP*1.46,Vector3(0.157,2.71,0.46),FACE,Parts.PAINT,0.028,rot)
		m.box(column+Vector3.UP*1.46+inward*0.24,Vector3(0.108,2.56,0.029),INK,Parts.RUBBER,0.012,rot)
		m.box(column+Vector3.UP*0.143,Vector3(0.205,0.246,0.8),EDGE,Parts.STEEL,0.024,rot)
		var cap := column+Vector3.UP*2.197+inward*0.264
		m.box(cap,Vector3(0.043,0.267,0.015),COOL,Parts.LIGHT,0.006,rot)
		var handle := column+Vector3.UP*1.28+inward*0.378
		m.pipe(handle-Vector3.UP*0.576,handle+Vector3.UP*0.576,0.032,amber,Parts.PAINT,10)
		for height: float in [-0.56,0.56]:
			var anchor := handle+Vector3.UP*height
			m.pipe(anchor-inward*0.161,anchor,0.044,INK,Parts.RUBBER,8,true)
			m.box(anchor-inward*0.114,Vector3(0.143,0.11,0.057),EDGE,Parts.STEEL,0.009,rot)
		# Two parallel overhead rails carry the line back to the rack.
		var root := column+Vector3.UP*2.645
		m.box(root+inward*1.98,Vector3(0.106,0.227,4.1),FACE,Parts.PAINT,0.032,rot)
		m.box(root+inward*1.98-Vector3.UP*0.116,Vector3(0.165,0.032,4.1),EDGE,Parts.STEEL,0.009,rot)
		for j in 3:
			var tab := root+inward*(0.63+1.6*j)
			m.box(tab+Vector3.UP*0.065,Vector3(0.188,0.226,0.139),INK,Parts.RUBBER,0.015,rot)
	for k in 3:
		var y := 0.344 + k*0.401
		var drawer := foot+Vector3.UP*y
		m.box(drawer,Vector3(1.104,0.391,0.653),INK,Parts.RUBBER,0.025,rot)
		var front := drawer+inward*0.338
		m.box(front,Vector3(1.023,0.323,0.036),FACE if k!=1 else amber,Parts.PAINT,0.031,rot)
		m.box(front+inward*0.021,Vector3(0.544,0.173,0.014),INK,Parts.GRILLE,0.015,rot)
		_legend(m,front+rot*Vector3(-0.394,0,0.022),"0%d"%(k+1),0.074,SKIN,rot)
		m.box(front+rot*Vector3(0.392,0,0.035),Vector3(0.12,0.119,0.051),EDGE,Parts.STEEL,0.013,rot)
	# Service side holds a live pressure readout. The other side has
	# the spare supply loop behind a retaining yoke.
	var hub := foot+Vector3.UP*1.848
	m.box(hub-inward*0.189,Vector3(1.112,1.091,0.112),INK,Parts.GRILLE,0.012,rot)
	if side > 0:
		_air_cart(m,foot+Vector3.BACK*1.486,rot)
		var tilt := rot*Basis(Vector3.RIGHT,-0.091)
		m.box(hub,Vector3(0.991,0.748,0.386),FACE,Parts.PAINT,0.045,tilt)
		m.box(hub+tilt.z*0.193,Vector3(0.949,0.561,0.037),INK,Parts.RUBBER,0.015,tilt)
		m.box(hub+tilt.z*0.215,Vector3(0.877,0.483,0.012),SEAL,PRESSURE,0,tilt)
		_legend(m,hub+tilt*Vector3(0,0.32,0.195),"RETURN",0.052,SKIN,tilt)
		var loop := PackedVector3Array()
		for i in 21:
			var t := i/20.0
			loop.append(hub+rot*Vector3(0.28-0.664*t,-0.332-0.171*sin(PI*t),0.168+0.288*sin(PI*t)))
		_hose(m,loop,0.029,Vector3.UP,Color(INK,Parts.RUBBER))
	else:
		_freight(m,foot+Vector3.BACK*1.486,rot,false)
		for j in 4:
			var loop := PackedVector3Array()
			for k in 25:
				var a := TAU*k/24.0
				loop.append(hub+rot*Vector3(0.39*cos(a),0.416*sin(a),j*0.083-0.074))
			_hose(m,loop,0.043,inward,Color(Color("996640") if j==2 else FACE,Parts.RUBBER))
		m.box(hub+inward*0.215,Vector3(0.118,1.151,0.064),INK,WEBBING,0,rot)
		m.box(hub+inward*0.244,Vector3(0.143,0.116,0.066),EDGE,Parts.STEEL,0.012,rot)


## A removable air bank docked to the end post. The track pins, load
## frame and upright bottles are entirely beyond the cross aisle.
static func _air_cart(m: Parts, foot: Vector3, rot: Basis) -> void:
	var rear := foot-rot.z*0.211
	var zinc := Color("6d797e")
	var oxide := Color("a65c31")
	m.box(foot+Vector3.UP*0.087,Vector3(1.146,0.141,0.722),INK,Parts.RUBBER,0.029,rot)
	m.box(foot+Vector3.UP*0.164,Vector3(1.16,0.049,0.744),zinc,Parts.STEEL,0.015,rot)
	m.box(foot+rot*Vector3(0,0.102,0.365),Vector3(0.704,0.054,0.014),WARM,Parts.HAZARD,0,rot)
	m.box(rear+Vector3.UP*0.934,Vector3(0.967,1.493,0.091),FACE,Parts.GRILLE,0.017,rot)
	for side: float in [-1.0,1.0]:
		var post := rear+rot.x*0.473*side
		var shoe := post+rot.z*0.22
		m.box(shoe+Vector3.UP*0.051,Vector3(0.163,0.102,0.809),FACE,Parts.STEEL,0.009,rot)
		m.box(post+Vector3.UP*1.014,Vector3(0.086,1.896,0.141),zinc,Parts.STEEL,0.017,rot)
		m.pipe(post+Vector3.UP*1.895,shoe+rot*Vector3(0,1.713,0.084),0.024,EDGE)
		m.pipe(shoe+rot*Vector3(0,1.713,0.084),shoe+rot*Vector3(0,1.713,0.281),0.031,oxide,Parts.RUBBER,10,true)
		var heel := foot+rot.x*0.225*side
		var neck := heel+Vector3.UP*1.51
		var enamel := Color(SKIN if side<0 else Color("678a8b"),Parts.PAINT)
		for j in 7:
			var a := maxf(0,j-1)*PI/10
			var y := 0.201 if j==0 else 1.347+0.163*sin(a)
			var rim := PackedVector3Array()
			var normals := PackedVector3Array()
			for i in 19:
				var radial := Vector3(cos(i*TAU/18),0,sin(i*TAU/18))
				rim.append(heel+Vector3.UP*y+radial*(0.034+0.16*cos(a)))
				normals.append(radial*cos(a)+Vector3.UP*sin(a))
			m.row(rim,normals,enamel,j/6.0,j==0)
		m.pipe(heel+Vector3.UP*0.178,heel+Vector3.UP*0.321,0.205,INK,Parts.RUBBER,14,true)
		m.pipe(neck-Vector3.UP*0.008,neck+Vector3.UP*0.13,0.048,EDGE,Parts.STEEL,12,true)
		var valve := neck+Vector3.UP*0.104
		m.box(valve,Vector3(0.171,0.074,0.091),FACE,Parts.STEEL,0.012,rot)
		m.pipe(valve+rot.x*side*0.069,valve+rot.x*side*0.112,0.057,oxide,Parts.PAINT,10,true)
		for y: float in [0.513,1.267]:
			var band := heel+Vector3.UP*y
			m.pipe(band,band+Vector3.UP*0.069,0.199,INK,Parts.RUBBER,18,true)
		m.pipe(heel+Vector3.UP*1.183,heel+Vector3.UP*1.252,0.199,oxide,Parts.RUBBER,18,true)
		var plate := heel+rot*Vector3(0,1.037,0.192)
		m.box(plate,Vector3(0.24,0.139,0.016),FACE,Parts.PAINT,0.018,rot)
		_legend(m,plate+rot.z*0.009,"AIR",0.067,SKIN,rot)
		var line := PackedVector3Array()
		for i in 19:
			var t := i/18.0
			line.append(valve+rot*Vector3(side*0.218*t,-0.198*t+0.265*sin(PI*t),-0.203*t))
		_hose(m,line,0.017,rot.z,Color(INK,Parts.RUBBER))
	m.box(rear+Vector3.UP*1.865,Vector3(0.963,0.121,0.087),FACE,Parts.STEEL,0,rot)
	for y: float in [0.55,1.301]:
		var strap := foot+rot*Vector3(0,y,0.205)
		m.box(strap,Vector3(1.042,0.074,0.019),Color("624735"),WEBBING,0,rot)
		for side: float in [-1.0,1.0]:
			m.box(strap+rot*Vector3(side*0.511,0,-0.229),Vector3(0.019,0.074,0.46),INK,WEBBING,0,rot)
		m.box(strap+rot.z*0.012,Vector3(0.139,0.099,0.038),EDGE,Parts.STEEL,0.011,rot)
		m.box(strap+rot.z*0.031,Vector3(0.067,0.046,0.013),INK,Parts.RUBBER,0,rot)


## A cargo sled locked into both tracks at the terminal stop. Each
## case sits on the rail below it with its own retention strap.
static func _freight(m: Parts, foot: Vector3, rot: Basis, tall: bool) -> void:
	var count := 3 if tall else 2
	var height := 0.18+0.417*count
	m.box(foot+Vector3.UP*0.099,Vector3(1.372,0.142,0.643),FACE,Parts.PAINT,0.029,rot)
	m.box(foot+rot*Vector3(0,0.105,0.322),Vector3(0.779,0.059,0.017),WARM,Parts.HAZARD,0,rot)
	for side: float in [-1.0,1.0]:
		var shoe := foot+rot.x*(side*0.62)
		m.box(shoe+Vector3.UP*0.049,Vector3(0.108,0.094,0.664),INK,Parts.RUBBER,0.013,rot)
		m.box(shoe+Vector3.UP*height*0.5,Vector3(0.086,height,0.444),FACE,Parts.PAINT,0.014,rot)
		m.box(shoe+rot*Vector3(0,0.354,0.222),Vector3(0.093,0.278,0.038),EDGE,Parts.STEEL,0,rot)
		var handle := shoe+rot*Vector3(side*0.09,height-0.282,0.035)
		m.pipe(handle-Vector3.UP*0.193,handle+Vector3.UP*0.193,0.025,EDGE,Parts.STEEL,8)
		for h: float in [-0.178,0.178]:
			var grip := handle+Vector3.UP*h
			m.pipe(grip,grip-rot.x*side*0.116,0.028,INK,Parts.RUBBER,8)
	for i in count:
		var load_at := foot+Vector3.UP*(0.374+i*0.417)
		var tone := Color("bf8043") if i==1 else Color("6d807f")
		m.box(load_at,Vector3(1.143,0.403,0.578),INK,Parts.RUBBER,0.033,rot)
		m.box(load_at+rot.z*0.272,Vector3(1.059,0.344,0.073),tone,Parts.PAINT,0.032,rot)
		m.box(load_at+rot.z*0.306,Vector3(0.87,0.247,0.027),FACE,Parts.PAINT,0.012,rot)
		_legend(m,load_at+rot.z*0.321,"KIT" if i==1 else "SPARES",0.064,SKIN,rot)
		for side: float in [-1.0,1.0]:
			var strap := load_at+rot.x*side*0.314
			m.box(strap+rot.z*0.323,Vector3(0.061,0.412,0.013),INK,WEBBING,0,rot)
			for h: float in [-0.201,0.201]:
				m.box(strap+rot*Vector3(0,h,0.014),Vector3(0.061,0.01,0.628),INK,WEBBING,0,rot)
			var latch := strap+rot*Vector3(0,-0.056,0.334)
			m.box(latch,Vector3(0.092,0.101,0.032),EDGE,Parts.STEEL,0.005,rot)
			m.box(latch+rot.z*0.017,Vector3(0.054,0.052,0.008),INK,Parts.RUBBER,0,rot)


static func _pedestal(m: Parts) -> void:
	# The load spreader overlaps the grating and takes four isolation
	# mounts. The carriage sits inside this rim, under the shock rails.
	var flat := Basis(Vector3.RIGHT, -PI * 0.5)
	m.box(Vector3(0,0.009,0), Vector3(2.02,0.946,0.031), SEAL, Parts.RUBBER, 0.09, flat)
	m.box(Vector3(0,0.037,0), Vector3(1.93,0.887,0.044), FACE, Parts.PAINT, 0.068, flat)
	m.box(Vector3(0,0.077,0), Vector3(1.86,0.80,0.074), INK, Parts.PAINT, 0.066, flat)
	m.box(Vector3(0,0.109,0), Vector3(1.69,0.457,0.023), SEAL, Parts.GRILLE, 0.036, flat)
	for side: float in [-1.0, 1.0]:
		m.box(Vector3(0,0.122,side*0.32), Vector3(1.79,0.074,0.091), FACE, Parts.STEEL, 0.029)
		m.box(Vector3(0,0.151,side*0.32), Vector3(1.58,0.023,0.037), EDGE, Parts.STEEL, 0)
		for end: float in [-1.0, 1.0]:
			var foot := Vector3(0.819 * end, 0.068, 0.39 * side)
			m.box(foot, Vector3(0.173,0.143,0.105), INK, Parts.RUBBER, 0.032, flat)
			m.box(foot + Vector3.UP * 0.05, Vector3(0.16,0.137,0.037), EDGE, Parts.STEEL, 0.028, flat)
			m.pipe(foot + Vector3.UP * 0.065, foot + Vector3.UP * 0.082, 0.036, SEAL, Parts.RUBBER, 12, true)
			m.pipe(foot + Vector3.UP * 0.08, foot + Vector3.UP * 0.095, 0.024, SKIN, Parts.STEEL, 6, true)
		# Electrical coupling between the fixed supply and sprung sled.
		var plug := Vector3(-0.28,0.193,0.356*side)
		m.box(plug, Vector3(0.173,0.118,0.118), FACE, Parts.PAINT, 0.018)
		m.box(plug+Vector3(0,0,0.06*side), Vector3(0.096,0.033,0.01), WARM, Parts.TRIM, 0)
		_hose(m, PackedVector3Array([plug, Vector3(-0.16,0.188,0.359*side),
			Vector3(-0.086,0.209,0.36*side), Vector3(-0.043,0.256,0.36*side),
			Vector3(-0.047,0.321,0.36*side), Vector3(-0.121,0.437,0.35*side),
			Vector3(-0.146,0.503,0.305*side)]), 0.017, Vector3.BACK, INK)
		for x: float in [-0.63,0.61]:
			m.box(Vector3(x,0.16,0.284*side), Vector3(0.22,0.135,0.155), INK, Parts.RUBBER, 0.037)
			var a := Vector3(x,0.18,side*0.278)
			var b := Vector3(x*0.55,0.53,side*0.283)
			# Pivot boots, piston collar and paired pressure feeds.
			m.box(a + Vector3.BACK*side*0.079, Vector3(0.119,0.099,0.028), EDGE, Parts.STEEL, 0.036)
			m.box(a + Vector3.BACK*side*0.095, Vector3(0.061,0.057,0.014), SEAL, Parts.RUBBER, 0.023)
			var mid := Vector3(x*0.411,0.185,side*0.282)
			for i in 2:
				var drop := Vector3(0,0.024*i,side*0.024*i)
				m.pipe(a+drop, mid+drop, 0.011, INK, Parts.RUBBER)
				m.pipe(mid+drop, b+drop, 0.011, INK, Parts.RUBBER)
			m.box(mid, Vector3(0.071,0.159,0.059), FACE, Parts.PAINT, 0.013)
			m.pipe(a,b,0.034,SKIN,Parts.STEEL,16)
			m.pipe(a,a.lerp(b,0.55),0.056,EDGE)
			for i in 4:
				var t := i * 0.065 + 0.36
				m.pipe(a.lerp(b,t),a.lerp(b,t+0.05),0.059,INK,Parts.RUBBER)
		m.box(Vector3(0,0.519,side*0.283), Vector3(1.63,0.074,0.08), FACE, Parts.STEEL, 0.029)
		m.box(Vector3(0,0.524,side*0.326), Vector3(0.68,0.034,0.008), WARM, Parts.HAZARD, 0)

	# Console gantry and load-bearing hand controls. The grip centre
	# coincides with the closed glove at the midpoint of its resting pose.
	var screen := Basis(Vector3.BACK, 0.53) * Basis(Vector3.UP, -PI * 0.5)
	var pivot := Vector3(0.047, 1.543, 0)
	m.box(pivot, Vector3(0.678,0.271,0.046), INK, Parts.PAINT, 0.038, screen)
	for side: float in [-1.0, 1.0]:
		var end := pivot + Vector3.BACK * 0.316 * side
		var anchor := Vector3(0.345,0.536,side*0.305)
		var hinge := Vector3(0.345,1.217,side*0.316)
		m.pipe(anchor, hinge, 0.028, EDGE)
		m.pipe(hinge, end, 0.021, EDGE)
		# Keep the display lead beside the strut, clamped away from the grip.
		var conduit := Vector3(0.049,0,side*0.014)
		m.pipe(anchor+conduit, hinge+conduit, 0.009, INK, Parts.RUBBER)
		m.pipe(hinge+conduit, end+conduit, 0.009, INK, Parts.RUBBER)
		for i in 3:
			var h := 0.41 + 0.131*i
			m.pipe(anchor.lerp(hinge,h), anchor.lerp(hinge,h+0.038), 0.057, INK if i!=1 else EDGE)
		for i in 3:
			var f := 0.15 + 0.309*i
			m.box(hinge.lerp(end,f)+conduit*0.5, Vector3(0.09,0.031,0.052), FACE, Parts.PAINT, 0.007, Basis(Vector3.BACK,0.746))
		m.pipe(anchor, anchor.lerp(hinge,0.57), 0.052, FACE, Parts.PAINT)
		for pt: Vector3 in [anchor,hinge,end]:
			m.box(pt, Vector3(0.107,0.088,0.072), FACE, Parts.PAINT, 0.025)
			m.box(pt + Vector3.BACK*0.035*side, Vector3(0.056,0.053,0.007), INK, Parts.RUBBER, 0.022)
			m.box(pt + Vector3.BACK*0.039*side, Vector3(0.029,0.029,0.008), EDGE, Parts.STEEL, 0.011)
		var grip := Vector3(-0.186,1.457,side*0.262)
		var base := Vector3(0.037,1.392,side*0.268)
		m.pipe(end, base, 0.025, EDGE)
		m.pipe(base, grip+Vector3.RIGHT*0.042, 0.024, EDGE)
		m.pipe(grip-Vector3.RIGHT*0.092,grip+Vector3.RIGHT*0.076,0.025,INK,Parts.RUBBER)
		m.box(grip-Vector3.RIGHT*0.082,Vector3(0.037,0.074,0.071),FACE,Parts.PAINT,0.015)
		m.box(grip+Vector3(-0.082,0.037,0),Vector3(0.021,0.007,0.029),WARM,Parts.TRIM)
		var display := pivot + screen*Vector3(side*0.153,0,0.027)
		m.box(display,Vector3(0.296,0.224,0.011),SEAL,Parts.DISPLAY,0.012,screen)
		m.box(pivot+screen*Vector3(side*0.159,0,-0.025),Vector3(0.24,0.156,0.016),FACE,Parts.GRILLE,0.017,screen)
		# The limb restraints and shock rails sit on the same sled.
		_lap_restraint(m, side)
		_calf_rest(m, side)
		m.box(Vector3(0.83,0.87,side*0.152), Vector3(0.108,0.316,0.265),INK,Parts.RUBBER,0.04)
		m.box(Vector3(0.914,0.86,side*0.152), Vector3(0.064,0.526,0.269),FACE,Parts.PAINT,0.031)
		m.box(Vector3(0.948,0.89,side*0.152), Vector3(0.018,0.081,0.224),WARM,Parts.TRIM,0.005)


## The lap belt takes the load at the side rail. It passes through
## the adjuster at the hip and rolls onto the central belt lock.
static func _lap_restraint(m: Parts, side: float) -> void:
	var path := PackedVector3Array([
		Vector3(-0.042,0.627,0.298), Vector3(-0.048,0.685,0.299),
		Vector3(-0.072,0.838,0.251), Vector3(-0.079,0.911,0.236),
		Vector3(-0.085,0.982,0.224), Vector3(-0.089,1.011,0.212),
		Vector3(-0.095,1.044,0.196), Vector3(-0.104,1.075,0.163),
		Vector3(-0.108,1.093,0.119), Vector3(-0.108,1.104,0.047)])
	var hem := PackedVector2Array([Vector2(-0.036,0),Vector2(-0.034,0.005),
		Vector2(-0.029,0.006),Vector2(-0.026,0.004),Vector2(0.026,0.004),
		Vector2(0.029,0.006),Vector2(0.034,0.005),Vector2(0.036,0),
		Vector2(0.033,-0.005),Vector2(-0.033,-0.005),Vector2(-0.036,0)])
	for i in path.size():
		var tangent := path[mini(i+1,path.size()-1)]-path[maxi(0,i-1)]
		var outward := Vector3(0,-tangent.z,tangent.y*side).normalized()
		var center := path[i]*Vector3(1,1,side)
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		for j in hem.size():
			var edge := hem[(j+1)%10]-hem[(j+9)%10]
			ring.append(center+Vector3.RIGHT*hem[j].x+outward*hem[j].y)
			normals.append((outward*edge.x-Vector3.RIGHT*edge.y).normalized())
		m.row(ring,normals,Color(Color("807866"),WEBBING),float(i)/(path.size()-1),i==0)
	# Padded receiver, exposed guide bars and inset thumb release.
	var point := Vector3(-0.08,0.945,side*0.224)
	var rot := Basis(Vector3.RIGHT,-0.16*side)*Basis(Vector3.BACK,0.10)
	var face := rot.z*side
	m.box(point,Vector3(0.128,0.156,0.033),INK,Parts.RUBBER,0.033,rot)
	m.box(point+face*0.017,Vector3(0.111,0.127,0.019),EDGE,Parts.STEEL,0.022,rot)
	m.box(point+face*0.027,Vector3(0.097,0.11,0.012),FACE,Parts.PAINT,0.019,rot)
	for edge: float in [-1.0,1.0]:
		var bar := point+rot.y*0.044*edge+face*0.034
		m.box(bar,Vector3(0.079,0.018,0.006),SEAL,Parts.RUBBER,0.005,rot)
		m.pipe(bar-rot.x*0.044,bar+rot.x*0.044,0.005,SKIN,Parts.STEEL,8)
		var pin := point+rot.x*0.038*edge+face*0.032
		m.pipe(pin,pin+face*0.005,0.005,EDGE,Parts.STEEL,6,true)
	m.pipe(point+face*0.031,point+face*0.039,0.032,INK,Parts.RUBBER,16,true)
	m.pipe(point+face*0.038,point+face*0.042,0.023,EDGE,Parts.STEEL,12,true)
	m.box(point+face*0.044,Vector3(0.043,0.016,0.009),WARM,Parts.TRIM,0.004,rot)
	# The stitched end turns around a pin in the side rail.
	var rail := Vector3(-0.045,0.675,side*0.30)
	m.box(rail,Vector3(0.112,0.061,0.068),FACE,Parts.STEEL,0.015)
	m.pipe(rail-Vector3.RIGHT*0.053,rail+Vector3.RIGHT*0.053,0.016,EDGE,Parts.STEEL,10,true)


## The wrap follows the slope of a seated shin. Both ends disappear
## into the side cheeks, with the release tabs facing out of the seat.
static func _calf_rest(m: Parts, side: float) -> void:
	var center := Vector3(0.645, 1.115, side * 0.143)
	var slope := Basis(Vector3.BACK, -0.13)
	var pad := center + slope * Vector3.DOWN * 0.173
	m.box(pad, Vector3(0.232, 0.139, 0.254), INK, Parts.RUBBER, 0.042, slope)
	for edge: float in [-1.0, 1.0]:
		m.box(pad + slope * Vector3(0,0.072,edge * 0.116), Vector3(0.14,0.136,0.043), FACE, Parts.PAINT, 0.021, slope)
	# Sweep the padded webbing as one continuous band with rolled edges.
	var profile := PackedVector2Array([Vector2(-0.043,0), Vector2(-0.04,0.006),
		Vector2(-0.034,0.006), Vector2(-0.032,0.004), Vector2(0.032,0.004),
		Vector2(0.034,0.006), Vector2(0.04,0.006), Vector2(0.043,0),
		Vector2(0.039,-0.005), Vector2(-0.039,-0.005), Vector2(-0.043,0)])
	for i in 23:
		var phase := i / 22.0
		var angle := lerpf(-0.49, PI + 0.49, phase)
		var mid := center + slope * Vector3(0,0.115*sin(angle),0.111*cos(angle))
		var outward := slope * Vector3(0,sin(angle),cos(angle))
		var edge := PackedVector3Array()
		var normals := PackedVector3Array()
		for j in profile.size():
			var offset := profile[j]
			var tangent := profile[(j + 1) % 10] - profile[(j + 9) % 10]
			edge.append(mid + offset.x * slope.x + offset.y * outward)
			normals.append((tangent.x * outward - tangent.y * slope.x).normalized())
		m.row(edge, normals, Color(FACE, WEBBING), phase, i == 0)
	var clip := pad + slope * Vector3(0,0.082,side * 0.142)
	m.box(clip, Vector3(0.11,0.069,0.038), EDGE, Parts.STEEL, 0.012, slope)
	m.box(clip + Vector3.BACK * side * 0.021, Vector3(0.069,0.037,0.014), WARM, Parts.TRIM, 0.006, slope)


## Small painted legends. The hull stencil alphabet also gives the service
## markings a consistent physical height. One face per stroke, no text nodes.
static func _legend(m: Parts, p: Vector3, label: String, height: float, ink: Color, rot := Basis.IDENTITY, kind := Parts.PAINT) -> void:
	var scale := height/5.0
	var origin := p - rot*Vector3((label.length()*4.5-1.5)*0.5,2.5,0)*scale
	for ch in label:
		var strokes: Array = ShipDefs.GLYPHS[ch]
		for i in range(0,strokes.size(),4):
			var a := origin+rot*Vector3(strokes[i],strokes[i+1],0)*scale
			var b := origin+rot*Vector3(strokes[i+2],strokes[i+3],0)*scale
			var step := (b-a).normalized()*scale*0.34
			var width := rot.z.cross(step)
			m.quad(a-step-width,a-step+width,b+step+width,b+step-width,Color(ink,kind),rot.z)
		origin += rot.x*4.5*scale


## Sweep a round sleeve around a curved centreline. The guide must be
## transverse to the curve, to keep the section stable through the bends.
static func _hose(m: Parts, path: PackedVector3Array, radius: float, guide: Vector3, tint: Color, sides := 8) -> void:
	var closed := path[0].is_equal_approx(path[-1])
	for i in path.size():
		var tangent := (path[mini(i+1,path.size()-1)] - path[maxi(0,i-1)]).normalized()
		if closed and (i==0 or i==path.size()-1):
			tangent = (path[1]-path[-2]).normalized()
		var across := tangent.cross(guide).normalized()
		var up := across.cross(tangent)
		var points := PackedVector3Array()
		var normals := PackedVector3Array()
		for j in sides+1:
			var normal := up*cos(j*TAU/sides)+across*sin(j*TAU/sides)
			points.append(path[i]+normal*radius)
			normals.append(normal)
		m.row(points,normals,tint,float(i)/(path.size()-1),i==0)


## Manual override. Both throw rods go from a spindle under the wheel
## through guides on the door to the centre pair of locking dogs.
static func _handwheel(m: Parts, hub: Vector3) -> void:
	for side: float in [-1.0,1.0]:
		var end := hub + Vector3(side*0.59,0,0.025)
		m.pipe(hub+Vector3.BACK*0.025,end,0.013,EDGE)
		m.box(end,Vector3(0.093,0.057,0.049),FACE,Parts.STEEL,0.009)
		m.box(hub+Vector3(0.38*side,0,0.022),Vector3(0.056,0.114,0.055),INK,Parts.RUBBER,0.008)
		m.box(hub+Vector3(0.38*side,0,0.052),Vector3(0.043,0.071,0.017),EDGE,Parts.STEEL,0.004)
	m.box(hub+Vector3.BACK*0.018,Vector3(0.306,0.285,0.044),INK,Parts.RUBBER,0.085)
	m.pipe(hub,hub+Vector3.BACK*0.102,0.064,EDGE,Parts.STEEL,16)
	var pivot := hub+Vector3.BACK*0.105
	var path := PackedVector3Array()
	for i in 29:
		var theta := i*TAU/28.0
		var radial := Vector3(cos(theta),sin(theta),0)
		path.append(pivot + radial*0.188)
		if i%7 == 0 and i<28:
			m.pipe(pivot, path[i], 0.016,EDGE)
			m.pipe(pivot+radial*0.138,path[i],0.022,FACE)
	_hose(m,path,0.022,Vector3.BACK,Color(WARM,Parts.TRIM))
	m.box(pivot,Vector3(0.135,0.135,0.032),FACE,Parts.STEEL,0.041)
	m.box(pivot+Vector3.BACK*0.021,Vector3(0.062,0.062,0.022),INK,Parts.RUBBER,0.019)
	m.box(pivot+Vector3.BACK*0.033,Vector3(0.036,0.008,0.006),SKIN,Parts.PAINT,0)


static func _handset(m: Parts, cradle: Vector3) -> void:
	m.box(cradle,Vector3(0.168,0.493,0.089),FACE,Parts.PAINT,0.024)
	m.box(cradle+Vector3.BACK*0.103,Vector3(0.065,0.345,0.061),INK,Parts.RUBBER,0.019)
	for side: float in [-1.0,1.0]:
		var pad := cradle+Vector3(0,0.152*side,0.082)
		m.box(pad,Vector3(0.114,0.086,0.114),EDGE,Parts.PAINT,0.023)
		m.box(pad+Vector3.BACK*0.058,Vector3(0.084,0.059,0.008),INK,Parts.GRILLE,0)
	var cable := PackedVector3Array()
	for i in 17:
		var t := float(i)/16.0
		cable.append(cradle+Vector3(0.083*sin(PI*t),-0.178-0.24*t-0.193*sin(PI*t),0.067+0.032*sin(PI*t)))
	_hose(m,cable,0.012,Vector3.BACK,Color(INK,Parts.RUBBER))
	m.box(cradle+Vector3(0,-0.418,0.012),Vector3(0.096,0.073,0.124),EDGE,Parts.STEEL,0.011)


## Bulkhead communications. Keep the handset, flexible return loop and
## guarded keys entirely behind the existing edge of the writing shelf.
static func _console(m: Parts, at: Vector3) -> void:
	m.box(at+Vector3(0,1.75,0.186),Vector3(1.076,1.031,0.197),INK,Parts.RUBBER,0.067)
	var face := at+Vector3(-0.105,1.811,0.302)
	m.box(face,Vector3(0.802,0.647,0.098),FACE,Parts.STEEL,0.041)
	m.box(face+Vector3.BACK*0.052,Vector3(0.753,0.553,0.026),SEAL,Parts.DISPLAY,0.016)
	m.box(face+Vector3(0,0.314,0.059),Vector3(0.823,0.034,0.173),FACE,Parts.PAINT,0.009)
	_legend(m,at+Vector3(-0.105,2.216,0.287),"COMMS",0.043,SKIN)
	_handset(m,at+Vector3(0.411,1.809,0.324))
	var panel := at+Vector3(-0.105,1.367,0.341)
	m.box(panel,Vector3(0.801,0.177,0.137),FACE,Parts.PAINT,0.022)
	for bank in 3:
		var start := panel+Vector3((bank-1)*0.25,0,0.071)
		m.box(start,Vector3(0.233,0.136,0.021),SEAL,Parts.RUBBER,0)
		for i in 4:
			var p := start+Vector3((i-1.5)*0.053,-0.012,0.012)
			m.box(p,Vector3(0.036,0.068,0.034),EDGE if i else FACE,Parts.PAINT,0,Basis(Vector3.RIGHT,0.24 if i%2 else -0.22))
			m.box(p+Vector3(0,0.055,0),Vector3(0.021,0.007,0.009),WARM if i else COOL,Parts.LIGHT,0)
	m.box(at+Vector3(0,1.207,0.367),Vector3(1.121,0.061,0.362),FACE,Parts.PAINT,0.025)
	# Sloping shelf braces flank a recessed cooling intake and foot rail.
	m.box(at+Vector3(0,0.819,0.15),Vector3(0.781,0.416,0.047),INK,Parts.GRILLE,0.033)
	for i in 6:
		m.box(at+Vector3(0,0.688+i*0.051,0.191),Vector3(0.711,0.013,0.046),FACE,Parts.PAINT,0,Basis(Vector3.RIGHT,0.51))
	for side: float in [-1.0,1.0]:
		var post := at+Vector3(side*0.446,0.55,0.428)
		m.box(post+Vector3(0,0,-0.133),Vector3(0.073,0.077,0.328),FACE,Parts.PAINT,0.009)
		m.pipe(post+Vector3(0,0.301,-0.27),post+Vector3(0,0.642,0.056),0.022,EDGE)
	m.pipe(at+Vector3(-0.45,0.552,0.426),at+Vector3(0.45,0.552,0.426),0.027,EDGE)


## Short insulated lines couple the removable canisters to a regulator
## above them. The flared ferrules sit clear of the cylinder shoulders.
static func _regulator(m: Parts, at: Vector3) -> void:
	var base := at+Vector3(0,2.085,0.421)
	m.box(base-Vector3.BACK*0.123,Vector3(0.267,0.157,0.31),INK,Parts.RUBBER,0.033)
	m.box(base+Vector3.BACK*0.031,Vector3(0.216,0.129,0.047),EDGE,Parts.STEEL,0.028)
	for side: float in [-1.0,1.0]:
		var line := PackedVector3Array()
		for j in 21:
			var t := float(j)/20.0
			var depth := 0.425+0.069*sin(PI*t)
			var x := lerpf(0.236,0.083,t)+0.077*sin(TAU*t)
			line.append(at+Vector3(side*x,1.969+0.092*t-0.277*sin(PI*t),depth))
		_hose(m,line,0.022,Vector3.BACK,Color(INK,Parts.RUBBER))
		for j in [0,18]:
			m.pipe(line[j],line[j+2],0.029,EDGE,Parts.STEEL,8)
			m.pipe(line[j],line[j+1],0.031,FACE,Parts.PAINT,8)
		var fitting := at+Vector3(0.236*side,1.969,0.368)
		m.pipe(fitting,line[0],0.036,EDGE)
		m.box(line[0],Vector3(0.068,0.068,0.048),FACE,Parts.STEEL,0.019)
		m.box(line[0]+Vector3.BACK*0.028,Vector3(0.045,0.021,0.018),WARM,Parts.TRIM,0)
		_legend(m,at+Vector3(0.236*side,1.355,0.466),"AIR",0.054,INK)
	# Captive shutoff with a guard against accidental release.
	m.box(base+Vector3.BACK*0.061,Vector3(0.058,0.094,0.027),SEAL,Parts.RUBBER,0.012)
	m.box(base+Vector3.BACK*0.085,Vector3(0.023,0.068,0.035),WARM,Parts.TRIM,0.007)


## Sealed transfer hatch. The blade sits behind the coaming and the
## handrails, with clearance for the central release wheel.
# Carry the opening through the door and both skins of the bulkhead. The
# octagons run clockwise from the top left, from outside to inside.
static func _rim(at: Vector3, w: float, h: float, r: float) -> PackedVector3Array:
	var loop := PackedVector3Array([Vector3(-w+r,h,0),Vector3(w-r,h,0),Vector3(w,h-r,0),Vector3(w,-h+r,0),
		Vector3(w-r,-h,0),Vector3(-w+r,-h,0),Vector3(-w,-h+r,0),Vector3(-w,h-r,0)])
	for i in loop.size():
		loop[i] += at
	return loop


static func _hatch(m: Parts, glass: Parts, at: Vector3) -> void:
	var port := at + Vector3(0,1.748,0.401)
	var rim := _rim(at+Vector3(0,1.5,-0.09),0.8,1.5,0.002)
	# Centre Y, depth, half-width, half-height, clipped corner, finish.
	for step: Array in [
			[1.50,0.005,0.8,1.5,0.002,INK,Parts.RUBBER],
			[1.237,0.18,0.74,1.21,0.244,FACE,Parts.PAINT],
			[1.237,0.29,0.726,1.203,0.229,INK,Parts.RUBBER],
			[1.237,0.333,0.705,1.191,0.216,EDGE,Parts.STEEL],
			[1.237,0.344,0.678,1.17,0.204,INK,Parts.RUBBER],
			[1.237,0.375,0.654,1.138,0.189,INK,Parts.RUBBER],
			[1.237,0.396,0.609,1.101,0.173,FACE,Parts.PAINT],
			[1.748,0.396,0.387,0.229,0.107,FACE,HATCH_SKIN],
			[1.748,0.430,0.361,0.205,0.101,INK,Parts.RUBBER],
			[1.748,0.441,0.336,0.177,0.092,EDGE,Parts.STEEL],
			[1.748,0.416,0.306,0.146,0.075,INK,Parts.RUBBER],
			[1.748,0.32,0.301,0.140,0.074,FACE,Parts.STEEL],
			[1.748,0.301,0.312,0.152,0.081,INK,Parts.RUBBER]]:
		var inner := _rim(at+Vector3(0,step[0],step[1]),step[2],step[3],step[4])
		for i in 8:
			var toward := Vector3.BACK if step[1] >= 0.396 or step[0] < 1.748 else port - inner[i]
			m.quad(rim[i-1],rim[i],inner[i],inner[i-1],Color(step[5],step[6]),toward)
		rim = inner
	glass.box(port-Vector3.BACK*0.012,Vector3(0.65,0.329,0.008),COOL,Parts.GLASS,0.077)
	# A recessed service passage provides real parallax in the window.
	var rear := at + Vector3(0,1.748,-1.31)
	m.box(rear,Vector3(3.2,1.94,0.16),INK,Parts.PAINT)
	for side: float in [-1.0,1.0]:
		m.box(rear+Vector3(side*0.83,0,0.86),Vector3(0.15,1.9,1.62),FACE,Parts.PAINT)
		m.box(rear+Vector3(side*0.72,0.12,0.86),Vector3(0.046,0.049,1.2),COOL,Parts.LIGHT)
		for i in 3:
			var jamb := rear + Vector3(side*0.638,0,0.18+0.46*i)
			m.box(jamb,Vector3(0.137,1.7,0.095),EDGE,Parts.STEEL,0.023)
			m.box(jamb+Vector3(0,-0.08,0.052),Vector3(0.137,0.139,0.022),WARM,Parts.TRIM)
	m.box(rear+Vector3(0,0,0.126),Vector3(1.08,1.30,0.094),FACE,Parts.PAINT,0.082)
	m.box(rear+Vector3(0,0,0.187),Vector3(0.96,1.19,0.047),INK,Parts.RUBBER,0.069)
	m.box(rear+Vector3(0,0.04,0.226),Vector3(0.51,0.32,0.041),COOL,Parts.DISPLAY,0.033)
	m.box(rear+Vector3(0,0.27,0.231),Vector3(0.83,0.047,0.036),COOL,Parts.LIGHT,0.014)
	for i in 3:
		var base := rear+Vector3(-0.32+i*0.106,-0.31,0.23)
		m.pipe(base,base+Vector3.UP*0.16,0.029,WARM,Parts.TRIM)
	m.box(port + Vector3(0,0.172,0.061), Vector3(0.388,0.009,0.016), COOL, Parts.LIGHT, 0)
	for side: float in [-1.0,1.0]:
		var rail := at + Vector3(0.544*side,1.345,0.48)
		for height: float in [-0.46,0.46]:
			var pad := rail + Vector3.UP*height
			m.pipe(pad-Vector3.BACK*0.09, pad, 0.022, EDGE)
			m.box(pad, Vector3(0.06,0.072,0.061), INK, Parts.RUBBER, 0.017)
		m.pipe(rail-Vector3.UP*0.46, rail+Vector3.UP*0.46, 0.021, WARM, Parts.TRIM)
		for i in 3:
			var dog := at + Vector3(0.643*side,0.566+i*0.643,0.406)
			m.box(dog, Vector3(0.174,0.089,0.065), EDGE, Parts.STEEL, 0.018)
			m.box(dog, Vector3(0.068,0.145,0.079), INK, Parts.RUBBER, 0.021)
	# Kick plate, recessed linkage, and a striped sill clear of the moving blade.
	m.box(at+Vector3(0,0.533,0.401), Vector3(0.871,0.43,0.023), INK, Parts.PAINT, 0.074)
	for j in 5:
		m.box(at+Vector3(0,0.414+j*0.06,0.419), Vector3(0.732,0.031,0.022), FACE, Parts.STEEL, 0.01)
	_handwheel(m,at+Vector3(0,1.209,0.397))
	_legend(m,at+Vector3(0,0.856,0.399),"LOCK",0.053,SKIN)
	# Direction of travel, visible below the wheel even from above.
	var arrow := at+Vector3(0.186,0.856,0.399)
	m.box(arrow,Vector3(0.124,0.009,0.002),SKIN,Parts.PAINT,0)
	for sign_y: float in [-1.0,1.0]:
		m.box(arrow+Vector3(-0.047,0.013*sign_y,0.002),Vector3(0.044,0.009,0.002),SKIN,Parts.PAINT,0,Basis(Vector3.BACK,sign_y*0.7))
	m.box(at+Vector3(0,0.062,0.428), Vector3(1.017,0.056,0.032), WARM, Parts.HAZARD, 0.0)
	for i in 3:
		m.box(at+Vector3(-0.098+i*0.098,2.117,0.403), Vector3(0.071,0.031,0.023), COOL if i == 0 else INK, Parts.LIGHT if i == 0 else Parts.PAINT, 0)


## Two recirculation canisters sit between the crossbars. The pipe
## shoulders taper to the valve, with a return line into the plenum.
static func _scrubbers(m: Parts, at: Vector3) -> void:
	m.box(at + Vector3(0,1.335,0.13), Vector3(1.1,1.927,0.093), SEAL, Parts.GRILLE, 0.081)
	for side: float in [-1.0,1.0]:
		var foot := at + Vector3(side*0.236,0.527,0.312)
		m.pipe(foot, foot + Vector3.UP*1.26, 0.148, SKIN if side < 0 else EDGE, Parts.PAINT, 20)
		m.pipe(foot, foot + Vector3.UP*0.152, 0.153, INK, Parts.RUBBER, 16)
		m.pipe(foot + Vector3.UP*1.067, foot + Vector3.UP*1.181, 0.151, WARM, Parts.TRIM, 20)
		var shoulder := foot + Vector3.UP*1.26
		for k in 6:
			var theta := k * PI / 12.0
			var rim := PackedVector3Array()
			var normals := PackedVector3Array()
			for i in 21:
				var radial := Vector3(cos(i*PI/10),0,sin(i*PI/10))
				var n := radial * cos(theta) + Vector3.UP * sin(theta)
				rim.append(shoulder + n * 0.148)
				normals.append(n)
			m.row(rim, normals, Color(EDGE,Parts.STEEL), float(k)/5.0, k==0)
		var valve := shoulder + Vector3.UP*0.182
		m.box(valve, Vector3(0.13,0.135,0.121), INK, Parts.RUBBER, 0.018)
		m.box(valve + Vector3.BACK*0.062, Vector3(0.061,0.057,0.044), WARM, Parts.TRIM, 0.021)
		m.pipe(valve, valve+Vector3.UP*0.215, 0.027, EDGE)
		m.pipe(valve+Vector3.UP*0.215, valve+Vector3(0,0.215,-0.18), 0.027, EDGE)
		for y: float in [0.284,0.95]:
			m.pipe(foot + Vector3.UP*y, foot + Vector3.UP*(y + 0.065), 0.159, INK, Parts.RUBBER, 20)
			m.box(foot + Vector3(0,y+0.03,0.153), Vector3(0.098,0.077,0.035), EDGE, Parts.STEEL, 0.013)
		m.box(foot + Vector3(0,0.708,0.148), Vector3(0.125,0.163,0.007), INK, Parts.PAINT, 0.007)
		for j in 4:
			m.box(foot + Vector3(-0.013,0.75-j*0.028,0.153), Vector3(0.077 if j else 0.091,0.017 if j else 0.035,0.005), SKIN, Parts.PAINT, 0)
	for y: float in [0.453,2.246]:
		m.box(at + Vector3(0,y,0.27), Vector3(1.123,0.15,0.417), FACE, Parts.PAINT, 0.035)
		m.box(at + Vector3(0,y,0.479), Vector3(0.79,0.068,0.006), INK, Parts.GRILLE, 0.0)


## Supply lines dive into a common regulator at staggered heights.
static func _manifold(m: Parts, at: Vector3) -> void:
	m.box(at+Vector3(0,1.35,0.124), Vector3(1.1,1.96,0.081), SEAL, Parts.RUBBER, 0.023)
	for i in 5:
		var pos := at + Vector3((i-2)*0.157,0.402,0.242)
		var angle := pos + Vector3.UP*(0.69+0.123*i)
		var offset := angle + Vector3(-0.102,0.142,0)
		var r := 0.047 if i%2 else 0.063
		m.pipe(pos, angle, r, EDGE)
		m.pipe(angle - Vector3.UP*0.023, offset + Vector3.UP*0.023, r, EDGE)
		m.pipe(offset, Vector3(offset.x,2.234,offset.z), r, EDGE)
		for joint: Vector3 in [angle-Vector3.UP*0.147,offset+Vector3.UP*0.186]:
			m.pipe(joint-Vector3.UP*0.05, joint+Vector3.UP*0.05, r+0.013, INK, Parts.RUBBER)
			m.pipe(joint-Vector3.UP*0.023, joint+Vector3.UP*0.023, r+0.015, WARM, Parts.TRIM)
	for y: float in [0.463,2.157]:
		m.box(at+Vector3(0,y,0.261), Vector3(1.123,0.186,0.327), FACE, Parts.PAINT, 0.035)
		m.box(at+Vector3(0,y,0.427), Vector3(0.731,0.063,0.012), EDGE, Parts.GRILLE, 0)
	# The guard bridges the service well, with both feet anchored in the jambs.
	for y: float in [0.744,1.463]:
		for side: float in [-1.0,1.0]:
			var foot := at+Vector3(0.616*side,y,0.27)
			m.box(foot + Vector3.BACK*0.085, Vector3(0.061,0.075,0.202), INK, Parts.RUBBER)
		m.pipe(at+Vector3(-0.616,y,0.408), at+Vector3(0.616,y,0.408), 0.023, EDGE)


## The floor cassettes already close the underside of the tread. Keep
## just the clipped contact face and a chamfer meeting the plate below.
static func _tread(m: Parts, at: Vector3, half_width: float) -> void:
	var color := Color(INK,Parts.TREAD)
	var corners := PackedVector3Array()
	for side: float in [-1.0,1.0]:
		corners.append(at+Vector3(-half_width*side,0,-0.531*side))
		corners.append(at+Vector3(-(half_width-0.047)*side,0,-0.578*side))
		corners.append(at+Vector3((half_width-0.047)*side,0,-0.578*side))
		corners.append(at+Vector3(half_width*side,0,-0.531*side))
	var top := PackedVector3Array()
	for i in 8:
		var p := corners[i]
		top.append(p+(at-p).normalized()*0.002+Vector3.UP*0.0035)
		corners[i].y = -0.0005
	for i in 8:
		m.quad(corners[i-1],corners[i],top[i],top[i-1],color,Vector3.UP)
	m.quad(top[0],top[1],top[2],top[3],color,Vector3.UP)
	m.quad(top[0],top[3],top[4],top[7],color,Vector3.UP)
	m.quad(top[4],top[5],top[6],top[7],color,Vector3.UP)


## The grating and lift-out covers have open throats in the cassette. The
## continuous pressure sheet is 12 cm below the walking surface. All outer
## lips are at or below the 3.5 mm tread, including the folded pull bars.
static func _floor_panel(m: Parts, p: Vector3, slot: int, row: int) -> void:
	var flat := Basis(Vector3.RIGHT,-PI*0.5)
	var track := row%2 == 1
	var depth := 1.18 if track else 1.301
	var hatch := slot == 0 and not track
	var vent := (slot == 1 and track) or (slot == 4 and not track)
	var anchor := (slot == 3 and track) or (slot == 5 and not track)
	var broad := slot in [2,5] and slot%2 == row%2
	if hatch or vent or anchor:
		var width := 0.952 if hatch else 0.464
		var dx := 0.2445 if hatch else (-0.489 if slot in [3,4] else 0.0)
		var center := p + Vector3.RIGHT*dx
		# The two long side pieces and the short returns at the ends
		# stop at the hole rather than extending through the fittings.
		for side: float in [-1.0,1.0]:
			var w := 0.79 - width*0.5 - side*dx
			m.box(p+Vector3(side*(0.79-w*0.5),-0.032,0),Vector3(w,depth,0.063),FACE,Parts.PAINT,0,flat)
			if not track:
				m.box(center+Vector3(0,-0.032,side*0.615),Vector3(width,0.071,0.063),FACE,Parts.PAINT,0,flat)
		if vent:
			_grating(m,center,flat)
		if anchor:
			_mooring(m,center,flat)
	else:
		m.box(p-Vector3.UP*0.032,Vector3(1.58,depth,0.063),FACE,Parts.PAINT,0.051,flat)
	if track:
		# Two open tie-down tracks locate each cargo sled. Their edges
		# sit below the tread. Leave the hatch threshold uninterrupted.
		for side: float in [-1.0,1.0]:
			var rail := p + Vector3.BACK*side*0.62
			m.box(rail-Vector3.UP*0.035,Vector3(1.592,0.064,0.034),SEAL,Parts.RUBBER,0,flat)
			for lip: float in [-1.0,1.0]:
				m.box(rail+Vector3(0,-0.009,lip*0.022),Vector3(1.59,0.021,0.023),SKIN,TRACK_LIP,0,flat)
	if broad:
		for side: float in [-1.0,1.0]:
			_tread(m,p+Vector3.RIGHT*0.366*side,0.354)
	else:
		for k in range(-1,2):
			if (hatch and k>=0) or ((vent or anchor) and k==(-1 if slot in [3,4] else 0)):
				continue
			_tread(m,p+Vector3.RIGHT*0.489*k,0.2335)
	for side: float in [-1.0,1.0]:
		var latch := p+Vector3(side*0.755,0,side*0.443)
		m.box(latch,Vector3(0.047,0.131,0.004),SEAL,Parts.RUBBER,0,flat)
		m.box(latch+Vector3.UP*0.002,Vector3(0.025,0.072,0.002),EDGE,Parts.STEEL,0,flat)
		if slot == 2 and row < 2:
			var lamp := p + Vector3(side*0.755,-0.0005,0)
			m.box(lamp,Vector3(0.046,0.461,0.005),INK,Parts.RUBBER,0,flat)
			m.box(lamp+Vector3.UP*0.003,Vector3(0.018,0.327,0.002),WARM,Parts.LIGHT,0,flat)
	# Keep the sill clearance visible without striping the entire aisle.
	if slot == 2 and row==0:
		m.box(p+Vector3(0,0.001,0.614),Vector3(1.46,0.047,0.003),WARM,Parts.HAZARD,0,flat)


## A pair of recessed lashing rings. Each ring lies on its stop beneath
## the walking surface and has a straight tail through the hinge barrel.
static func _mooring(m: Parts, p: Vector3, flat: Basis) -> void:
	var alloy := Color("899294")
	m.box(p-Vector3.UP*0.081,Vector3(0.462,1.155,0.071),SEAL,Parts.RUBBER,0,flat)
	for side: float in [-1.0,1.0]:
		var well := p+Vector3.BACK*side*0.301
		var rim := p+Vector3.RIGHT*side*0.192
		m.box(rim-Vector3.UP*0.024,Vector3(0.076,1.15,0.051),alloy,Parts.STEEL,0,flat)
		for sign_x: float in [-1.0,1.0]:
			var pin := rim+Vector3.BACK*sign_x*0.522
			m.pipe(pin,pin+Vector3.UP*0.003,0.018,INK,Parts.STEEL,6,true)
		m.box(p+Vector3(0,-0.024,side*0.482),Vector3(0.311,0.186,0.051),FACE,Parts.PAINT,0,flat)
		m.box(p+Vector3(0,0.002,side*0.474),Vector3(0.267,0.052,0.001),WARM,Parts.HAZARD,0,flat)
		well.y = -0.023
		var ring := PackedVector3Array()
		for j in 13:
			var a := j*PI/12
			ring.append(well+Vector3(0.105*cos(a),0,-side*(0.061+0.105*sin(a))))
		ring.append(well-Vector3.RIGHT*0.105)
		ring.append(well+Vector3.RIGHT*0.105)
		ring.append(ring[0])
		_hose(m,ring,0.016,Vector3.UP,Color(SKIN,Parts.STEEL),6)
		m.box(well-Vector3(0,0.019,0.163*side),Vector3(0.122,0.009,0.057),INK,Parts.RUBBER,0,flat)
		m.pipe(well-Vector3.RIGHT*0.072,well+Vector3.RIGHT*0.072,0.025,FACE,Parts.PAINT,10,true)
	m.box(p-Vector3.UP*0.024,Vector3(0.311,0.211,0.051),alloy,Parts.STEEL,0,flat)
	m.box(p+Vector3.UP*0.002,Vector3(0.283,0.173,0.002),INK,Parts.TREAD,0.022,flat)


## A pair of feeds below the foot grating. The bars bridge the opening;
## their undersides are dark against the carrier and still pass light.
static func _grating(m: Parts, p: Vector3, flat: Basis) -> void:
	for side: float in [-1.0,1.0]:
		var tube := p+Vector3(0.099*side,-0.084,0)
		m.pipe(tube-Vector3.BACK*0.609,tube+Vector3.BACK*0.609,0.031,
			Color("985335") if side < 0 else EDGE,Parts.STEEL,8)
		m.box(p+Vector3(0.208*side,-0.021,0),Vector3(0.043,1.152,0.044),INK,Parts.PAINT,0,flat)
		var end := p+Vector3(0,-0.018,0.542*side)
		m.box(end,Vector3(0.407,0.062,0.041),FACE,Parts.PAINT,0,flat)
		m.box(end+Vector3.UP*0.021,Vector3(0.213,0.019,0.001),WARM,Parts.TRIM,0,flat)
	for j in 20:
		var rung := p+Vector3(0,-0.012,(j-9.5)*0.051)
		m.box(rung,Vector3(0.394,0.029,0.029),Color("66717a"),Parts.STEEL,0,flat)
	m.box(p-Vector3.UP*0.024,Vector3(0.039,1.107,0.044),INK,Parts.PAINT,0,flat)


## A bridge console has recessed restraint anchors instead of the pump
## access panel. The spring-loaded bails are shown folded into their wells.
static func _restraints(m: Parts, p: Vector3, flat: Basis) -> void:
	var alloy := Color("495e70")
	m.box(p-Vector3.UP*0.064,Vector3(0.951,1.154,0.037),SEAL,Parts.RUBBER,0,flat)
	m.box(p-Vector3.UP*0.022,Vector3(0.933,0.733,0.044),alloy,Parts.PAINT,0,flat)
	for side: float in [-1.0,1.0]:
		var foot := p + Vector3.RIGHT*side*0.211
		m.box(foot+Vector3.UP*0.001,Vector3(0.379,0.666,0.004),INK,Parts.TREAD,0.052,flat)
		var well := p + Vector3.BACK*side*0.438
		for dx: float in [-0.314,0.314]:
			m.box(well+Vector3(dx,-0.022,0),Vector3(0.305,0.143,0.044),alloy,Parts.PAINT,0,flat)
			m.box(well+Vector3(dx,0.001,0),Vector3(0.188,0.037,0.002),Color("6498ac"),Parts.PAINT,0,flat)
		m.box(well+Vector3(0,-0.022,side*0.102),Vector3(0.933,0.062,0.044),alloy,Parts.PAINT,0,flat)
		# The short ends pivot in cheeks bolted to the side of the recess.
		var rod := well+Vector3(0,-0.016,-0.031*side)
		m.pipe(rod-Vector3.RIGHT*0.106,rod+Vector3.RIGHT*0.106,0.016,EDGE,Parts.STEEL,8)
		for end: float in [-1.0,1.0]:
			var axle := well+Vector3(0.107*end,-0.017,0.038*side)
			m.pipe(axle,rod+Vector3.RIGHT*0.102*end,0.015,EDGE,Parts.STEEL,8,true)
			m.box(axle+Vector3.RIGHT*end*0.022,Vector3(0.069,0.052,0.037),FACE,Parts.STEEL,0.006,flat)


## These inserts follow the equipment mesh on section changes. The
## cutout is common to the two types and repeats on whole deck pitches.
static func _station_floor(m: Parts, x: float, bridge: bool) -> void:
	var flat := Basis(Vector3.RIGHT,-PI*0.5)
	for row in range(0,7,2):
		var p := Vector3(x+0.2445,0,FIRST_PANEL + row*PITCH)
		if bridge:
			_restraints(m,p,flat)
		else:
			_access_plate(m,p,flat)


## A load-bearing panel with two recessed lifting wells, quarter-turn
## fasteners and inset anti-slip pads clear of the moving parts.
static func _access_plate(m: Parts, p: Vector3, flat: Basis) -> void:
	var alloy := Color("6f7b80")
	m.box(p-Vector3.UP*0.076,Vector3(0.952,1.154,0.051),SEAL,Parts.RUBBER,0,flat)
	m.box(p-Vector3.UP*0.023,Vector3(0.927,0.73,0.048),alloy,Parts.PAINT,0,flat)
	for side: float in [-1.0,1.0]:
		var well := p+Vector3(0,0,0.422*side)
		m.box(p+Vector3(0,-0.023,0.523*side),Vector3(0.927,0.088,0.048),alloy,Parts.PAINT,0,flat)
		for end: float in [-1.0,1.0]:
			var cheek := well + Vector3(0.311*end,-0.023,0)
			m.box(cheek,Vector3(0.305,0.114,0.048),alloy,Parts.PAINT,0,flat)
			var pin := cheek+Vector3(0.082*end,0.018,0)
			m.pipe(pin,pin+Vector3.UP*0.007,0.031,INK,Parts.STEEL,10,true)
			m.box(pin+Vector3.UP*0.008,Vector3(0.038,0.007,0.001),EDGE,Parts.STEEL,0,flat)
			var hinge := well+Vector3.RIGHT*0.133*end
			m.box(hinge-Vector3.UP*0.024,Vector3(0.058,0.076,0.043),FACE,Parts.STEEL,0,flat)
		m.pipe(well+Vector3(-0.138,-0.015,0),well+Vector3(0.138,-0.015,0),0.017,SKIN,Parts.STEEL,10)
		m.box(p+Vector3(0.353*side,0.002,0),Vector3(0.163,0.638,0.003),INK,Parts.TREAD,0.038,flat)
		m.box(p+Vector3(0.133*side,0.002,0),Vector3(0.186,0.638,0.003),INK,Parts.TREAD,0.038,flat)
	m.box(p+Vector3(0,0.002,0.523),Vector3(0.446,0.049,0.002),WARM,Parts.HAZARD,0,flat)
	_legend(m,p+Vector3(0,0.002,-0.522),"SVC",0.052,INK,flat)


## Feed and return pass through a suspended tray above the terminal,
## clear of the strip lights and no lower than the overhead beams.
static func _tray(m: Parts, x: float) -> void:
	var center := Vector3(x,2.761,-2.571)
	m.box(center+Vector3.UP*0.043,Vector3(1.465,0.035,0.286),INK,Parts.RUBBER,0)
	m.box(center-Vector3.RIGHT*0.748,Vector3(0.082,0.098,0.286),FACE,Parts.PAINT,0.011)
	for j in 3:
		var line := center+Vector3.BACK*((j-1)*0.083)
		m.pipe(line-Vector3.RIGHT*0.755,line+Vector3.RIGHT*0.755,0.034,FACE if j else EDGE,Parts.STEEL,8)
	for side: float in [-1.0,1.0]:
		var foot := center+Vector3.RIGHT*side*0.551
		m.box(foot-Vector3.UP*0.045,Vector3(0.056,0.027,0.334),EDGE,Parts.STEEL,0)
		for z: float in [-0.153,0.153]:
			m.box(foot+Vector3(0,0.012,z),Vector3(0.055,0.111,0.029),FACE,Parts.PAINT,0)


## A lagged return crosses the tops of three racks behind the hoist.
## The smaller sensor leads follow it in the same suspension saddles.
static func _return_duct(m: Parts) -> void:
	var run := Vector3(-3.706,2.358,-1.778)
	var span := 3.52
	var jacket := Color("6a776f")
	var ochre := Color("c18448")
	for end: float in [-1.0,1.0]:
		var bend := run+Vector3.RIGHT*(span if end>0 else 0.0)
		var tube := PackedVector3Array()
		for k in 10:
			var a := k*PI/18.0
			tube.append(bend+Vector3(end*0.186*sin(a),0.186*(1-cos(a)),0))
		tube.append(bend+Vector3(end*0.186,0.488,0))
		_hose(m,tube,0.103,Vector3.BACK,Color(EDGE,Parts.STEEL),14)
		var boot := tube[-1]
		m.pipe(boot,boot-Vector3.UP*0.145,0.161,INK,Parts.RUBBER,14,true)
		m.pipe(boot-Vector3.UP*0.137,boot-Vector3.UP*0.168,0.143,EDGE,Parts.STEEL,14,true)
		m.pipe(bend-Vector3.RIGHT*0.056,bend+Vector3.RIGHT*0.056,0.131,FACE,Parts.STEEL,14,true)
	# Shallow pleats, gathered into cuffs at either end.
	for k in 81:
		var rim := PackedVector3Array()
		var normals := PackedVector3Array()
		var u := k/80.0
		for j in 15:
			var a := j*TAU/14
			var d := Vector3(0,cos(a),sin(a))
			var radius := 0.109+0.005*(k%2)+0.004*sin(a*3.0+k*0.76)
			var x := u*span+0.012*cos(2*a+u*22.0)
			rim.append(run+Vector3.RIGHT*x+d*radius)
			normals.append((d+Vector3.RIGHT*0.231*sin(k*1.77+a)).normalized())
		m.row(rim,normals,Color(jacket,WEBBING),u,k==0)
	for j in 4:
		var clamp_at := run+Vector3.RIGHT*(0.21+j*1.033)
		m.box(clamp_at+Vector3.UP*0.285,Vector3(0.068,0.39,0.056),FACE,Parts.STEEL,0)
		m.pipe(clamp_at-Vector3.RIGHT*0.036,clamp_at+Vector3.RIGHT*0.036,0.127,INK,Parts.RUBBER,14,true)
		m.pipe(clamp_at-Vector3.RIGHT*0.014,clamp_at+Vector3.RIGHT*0.014,0.131,EDGE,Parts.STEEL,14)
		var block := clamp_at+Vector3(0,-0.101,0.084)
		m.box(block,Vector3(0.105,0.118,0.093),FACE,Parts.PAINT,0.015)
		m.pipe(block,block+Vector3.BACK*0.061,0.022,EDGE,Parts.STEEL,6,true)
		if j == 3:
			continue
		for lead in 2:
			var path := PackedVector3Array()
			for k in 13:
				var t := k/12.0
				var sag := 0.074 if j==0 else 0.027
				path.append(block+Vector3(t*1.033,-0.029-sag*sin(t*PI),0.031*lead))
			_hose(m,path,0.014,Vector3.BACK,Color(ochre if lead else INK,Parts.RUBBER),6)
	var mark := run+Vector3(0.642,0,0.116)
	m.box(mark,Vector3(0.424,0.089,0.028),INK,Parts.RUBBER,0.013)
	_legend(m,mark+Vector3.BACK*0.016,"RETURN",0.052,SKIN)


## Removable jumper from the coolant rack to the pump. Three brackets
## carry the load through the service loop into the upper connector.
static func _jumper(m: Parts) -> void:
	var z := -2.906
	var low := Vector3(0.456,0.852,z)
	var high := Vector3(1.079,2.247,z)
	# Both terminal boxes extend back through the sockets to the rack.
	m.box(low+Vector3(0,0.04,-0.177),Vector3(0.198,0.142,0.451),FACE,Parts.PAINT,0.019)
	m.box(high+Vector3(0.034,0,-0.172),Vector3(0.125,0.189,0.442),FACE,Parts.PAINT,0.014)
	m.box(low+Vector3(0,0.038,0.052),Vector3(0.158,0.081,0.011),INK,Parts.RUBBER,0.01)
	var lid := high + Vector3(0.034,0,0.055)
	m.box(lid,Vector3(0.09,0.147,0.017),INK,Parts.RUBBER,0.008)
	m.box(lid+Vector3.BACK*0.011,Vector3(0.041,0.076,0.019),EDGE,Parts.STEEL,0.005)
	for side: float in [-1.0,1.0]:
		var bolt := lid+Vector3(0,0.057*side,0.008)
		m.pipe(bolt,bolt+Vector3.BACK*0.006,0.009,SKIN,Parts.STEEL,6,true)
	for i in 3:
		m.box(low+Vector3(-0.045+i*0.045,0.037,0.059),Vector3(0.029,0.041,0.01),
			EDGE if i else WARM,Parts.STEEL,0)
	for j in 3:
		var clip := Vector3(0.751,0.893+j*0.453,z)
		m.box(clip-Vector3.BACK*0.052,Vector3(0.198,0.053,0.059),INK,Parts.RUBBER,0.009)
		m.box(clip+Vector3.BACK*0.029,Vector3(0.207,0.039,0.013),EDGE,Parts.STEEL,0.006)
		for side: float in [-1.0,1.0]:
			var ear := clip+Vector3(side*0.086,0,0)
			m.box(ear,Vector3(0.023,0.041,0.059),FACE,Parts.STEEL,0)
			m.pipe(ear+Vector3.BACK*0.034,ear+Vector3.BACK*0.041,0.01,INK,Parts.STEEL,6,true)
	for k in 3:
		var d := (k-1)*0.052
		var bottom := low + Vector3(-d,-0.031,0)
		var top := high + Vector3(-0.028,-d,0)
		for port in [bottom,top]:
			var axis := Vector3.DOWN if port == bottom else Vector3.LEFT
			m.pipe(port-axis*0.009,port+axis*0.03,0.025,EDGE,Parts.STEEL,8,true)
			m.pipe(port+axis*0.029,port+axis*0.074,0.023,INK,Parts.RUBBER,8,true)
			m.pipe(port+axis*0.051,port+axis*0.064,0.024,SKIN,Parts.PAINT,8)
		# A twisted pair runs between the heavier conductors. Separate
		# strands enter a shared gland. Offset their turns concentrically.
		for strand in (2 if k == 1 else 1):
			var shift := 0.010*(1-2*strand) if k == 1 else 0.0
			var radius := 0.1475+d+shift
			var path := PackedVector3Array([bottom+Vector3(-shift,-0.049,0)])
			for i in 11:
				var a := PI*i/10.0
				path.append(Vector3(0.6035-radius*cos(a),0.717-radius*sin(a),z))
			if k == 1:
				for i in 33:
					var u := float(i)/32.0
					var phase := 4.0*TAU*u
					var delta := Vector3(cos(phase),0,sin(phase))*shift
					path.append(Vector3(0.751,0.753+1.241*u,z)+delta)
			else:
				for j in 5:
					var bow := 0.013*signf(d) if j%2==1 else 0.0
					path.append(Vector3(0.751+d+bow,0.893+j*0.2265,z+absf(bow)))
			for i in 7:
				var a := PI*i/12.0
				path.append(Vector3(0.96-(0.209-d-shift)*cos(a),2.038+(0.209-d-shift)*sin(a),z))
			path.append(top+Vector3(-0.056,-shift,0))
			var ink := Color("b46439")
			if k == 1:
				ink = Color("c3b79d") if strand else Color("586980")
			_hose(m,path,0.010 if k == 1 else 0.020,Vector3.BACK,
				Color(INK if k == 2 else ink,Parts.RUBBER),6 if k == 1 else 8)


## The face of the glass sits below two clamping strips. The scales
## on the laminate use the same height-relative units as the shader.
static func _monitor(m: Parts, p: Vector3, rot: Basis, w: float, readout: float) -> void:
	var h := w/1.67
	var glass := p+rot.z*0.095
	var x := rot.x*w*0.5
	var y := rot.y*h*0.5
	m.quad(glass-x+y,glass+x+y,glass+x-y,glass-x-y,Color(SEAL,readout),rot.z)
	for side: float in [-1.0,1.0]:
		var rail := glass+rot.x*side*(w*0.5-0.002)
		m.box(rail,Vector3(0.049,h-0.012,0.047),INK,Parts.RUBBER,0.011,rot)
		m.box(rail+rot.z*0.022,Vector3(0.023,h-0.089,0.012),FACE,Parts.STEEL,0,rot)
		for end: float in [-1.0,1.0]:
			var pin := rail+rot*Vector3(0,(h*0.5-0.088)*end,0.028)
			m.pipe(pin,pin+rot.z*0.005,0.009,EDGE,Parts.STEEL,6,true)
	# Blackened sunshade with short returns over the upper corners.
	var lip := glass+rot*Vector3(0,h*0.5,0.008)
	m.box(lip,Vector3(w+0.044,0.021,0.061),INK,Parts.PAINT,0.008,rot)
	for side: float in [-1.0,1.0]:
		var cheek := lip+rot.x*(w*0.5+0.011)*side
		m.box(cheek+rot*Vector3(0,-0.066,-0.021),Vector3(0.016,0.146,0.079),FACE,Parts.PAINT,0,rot)
	var film := glass+rot.z*0.001
	if readout == ATTITUDE:
		_legend(m,film+rot*Vector3(-0.61,0.37,0)*h,"PITCH",0.025,COOL,rot,LEGEND)
		_legend(m,film+rot*Vector3(0.61,0.37,0)*h,"LOAD",0.025,COOL,rot,LEGEND)
		for i in 4:
			var tick := film+rot*Vector3(0.49,i*0.2-0.3,0)*h
			_legend(m,tick,str(4*i),0.023,COOL,rot,LEGEND)
	elif readout == MOTION:
		_legend(m,film+rot*Vector3(0.57,0.394,0)*h,"MPS",0.023,COOL,rot,LEGEND)
		for i in 3:
			var row := film+rot*Vector3(-0.744,0.293-i*0.163,0)*h
			_legend(m,row,["R","U","A"][i],0.026,COOL,rot,LEGEND)
		_legend(m,film+rot*Vector3(-0.703,-0.218,0)*h,"TURN",0.017,COOL,rot,LEGEND)
		_legend(m,film+rot*Vector3(-0.703,-0.302,0)*h,"G",0.018,COOL,rot,LEGEND)


## The watch can read all three screens together. The wings turn in toward
## the navigator, with the live attitude and velocity displays at eye level.
## Keep the outer bezel and wrist rail behind the machinery bay's envelope.
static func _bridge_console(m: Parts, index: int) -> void:
	var wing := posmod(index+1,WALL_BAYS)-1
	var x := index*BAY_WIDTH
	var wall := Vector3(x,1.709,-3.211)
	var panel := Basis(Vector3.UP,-0.189*wing)
	var screen := wall + Vector3(0.113 if wing < 0 else 0.0,0,0.111+0.133*absi(wing))
	var w := 1.162 if wing < 0 else (1.436 if wing == 0 else 1.334)
	var h := w/1.67
	var readout := Parts.DISPLAY if wing < 0 else (ATTITUDE if wing == 0 else MOTION)
	m.box(wall,Vector3(1.597,1.318,0.184),INK,Parts.RUBBER,0.033)
	# Articulated backplate and the rubber seal around the recessed glass.
	m.box(screen-panel.z*0.08,Vector3(w-0.172,h-0.141,0.265),FACE,Parts.STEEL,0.047,panel)
	m.box(screen,Vector3(w+0.113,h+0.106,0.143),EDGE,Parts.PAINT,0.054,panel)
	m.box(screen+panel.z*0.071,Vector3(w+0.063,h+0.06,0.044),INK,Parts.RUBBER,0.029,panel)
	_monitor(m,screen,panel,w,readout)
	for side: float in [-1.0,1.0]:
		var lower := screen + panel*Vector3(side*(w*0.5-0.067),-h*0.5-0.014,0.094)
		for k in 3:
			var key := lower+panel.x*((k-1)*0.031)
			m.box(key,Vector3(0.023,0.009,0.004),EDGE if k else COOL,Parts.PAINT if k else Parts.LIGHT,0,panel)
	if wing < 0:
		var hook := wall+Vector3(-0.608,0.126,0.348)
		m.box(hook-Vector3.BACK*0.213,Vector3(0.212,1.064,0.387),FACE,Parts.PAINT,0.034)
		_handset(m,hook)
	# The continuous brow shades the screens from the existing work lights.
	var brow := wall + Vector3(0,0.603,0.194)
	m.box(brow,Vector3(1.598,0.143,0.412),FACE,Parts.PAINT,0.021)
	m.box(brow+Vector3.BACK*0.211,Vector3(1.579,0.109,0.029),INK,Parts.RUBBER,0.013)
	var title := "COMMS" if wing < 0 else ("NAV" if wing == 0 else "VECTOR")
	_legend(m,brow+Vector3.BACK*0.228,title,0.056,SKIN)
	for side: float in [-1.0,1.0]:
		m.box(brow+Vector3(0.497*side,0,0.223),Vector3(0.453,0.061,0.009),EDGE,Parts.GRILLE,0)
	# Knee recess with braced supports and a foothold below the desk.
	m.box(Vector3(x,0.753,-3.205),Vector3(1.59,0.729,0.214),INK,Parts.PAINT,0.019)
	m.box(Vector3(x,0.73,-3.091),Vector3(1.167,0.413,0.034),FACE,Parts.GRILLE,0.026)
	for side: float in [-1.0,1.0]:
		var root := Vector3(x+0.676*side,0.596,-3.102)
		m.box(root,Vector3(0.131,0.557,0.266),FACE,Parts.STEEL,0.026)
		m.pipe(root,root+Vector3(0,0.276,0.283),0.043,EDGE,Parts.STEEL,12)
		m.box(root+Vector3(0,-0.152,0.152),Vector3(0.094,0.097,0.36),FACE,Parts.PAINT,0.012)
		m.box(root+Vector3(0,-0.152,0.319),Vector3(0.133,0.138,0.079),INK,Parts.RUBBER,0.034)
	var rail := Vector3(x,0.444,-2.79)
	m.pipe(rail-Vector3.RIGHT*0.671,rail+Vector3.RIGHT*0.671,0.031,EDGE)
	m.pipe(rail-Vector3.RIGHT*0.446,rail+Vector3.RIGHT*0.446,0.036,INK,Parts.RUBBER)
	var slope := Basis(Vector3.RIGHT,-0.854)
	var deck := Vector3(x,0.999,-3.017)
	m.box(deck,Vector3(1.594,0.555,0.134),FACE,Parts.PAINT,0.029,slope)
	m.box(deck+slope.z*0.067,Vector3(1.55,0.51,0.027),INK,Parts.RUBBER,0.023,slope)
	m.box(Vector3(x,0.852,-2.779),Vector3(1.576,0.119,0.102),INK,Parts.RUBBER,0.037)
	m.box(Vector3(x,0.832,-2.724),Vector3(1.35,0.012,0.007),Color("478cb1"),Parts.PAINT,0)
	_bridge_controls(m,deck+slope.z*0.081,slope,wing)
	if wing < 0:
		_watch_headset(m, Vector3(x+0.708,0.858,-2.593))


## Comms headset clipped beneath the wrist rail. The return lead
## stays captive at both ends even when the deck loses gravity.
static func _watch_headset(m: Parts, hook: Vector3) -> void:
	m.box(hook-Vector3.BACK*0.083,Vector3(0.084,0.043,0.209),FACE,Parts.PAINT,0.014)
	m.box(hook+Vector3(0,0.021,0.027),Vector3(0.081,0.066,0.019),WARM,Parts.PAINT,0.006)
	var band := PackedVector3Array()
	for i in 25:
		var a := i*PI/24
		band.append(hook+Vector3(0.134*cos(a),0.143*sin(a)-0.108,0.024*cos(a)))
	_hose(m,band,0.014,Vector3.BACK,Color(INK,Parts.RUBBER))
	_hose(m,band.slice(4,21),0.019,Vector3.BACK,Color(Color("7a6245"),WEBBING))
	for side: float in [-1.0,1.0]:
		var end := band[0] if side > 0 else band[-1]
		var cup := end-Vector3.UP*0.086
		var axis := Vector3(side,0,side*0.18)
		m.pipe(end,cup,0.009,EDGE)
		m.pipe(cup-axis*0.081,cup-axis*0.038,0.062,INK,Parts.RUBBER,16,true)
		m.pipe(cup-axis*0.04,cup,0.068,FACE,Parts.PAINT,16,true)
		m.pipe(cup,cup+axis*0.006,0.043,INK,Parts.GRILLE,12,true)
		m.pipe(cup+axis*0.006,cup+axis*0.011,0.021,WARM,Parts.PAINT,12,true)
	var wire := PackedVector3Array()
	for i in 25:
		var t := i/24.0
		wire.append(hook+Vector3(0.126+0.153*t,-0.228*(1.0-t)-0.203*sin(PI*t),0.025-0.16*t))
	_hose(m,wire,0.006,Vector3.BACK,Color(INK,Parts.RUBBER),6)
	m.pipe(wire[-1]-Vector3.UP*0.079,wire[-1],0.014,EDGE,Parts.STEEL,8,true)


## Taper the sides into the key bed. Only the top and four sides show.
static func _keycap(m: Parts, p: Vector3, rot: Basis, ink: Color) -> void:
	var top := p+rot.z*0.0165
	var x := rot.x*0.032
	var y := rot.y*0.031
	var cap := Color(ink,Parts.PAINT)
	m.quad(top-x-y,top-x+y,top+x+y,top+x-y,cap,rot.z)
	for side: float in [-1.0,1.0]:
		var row := top + y*side
		var foot := p + y*side*1.16-rot.z*0.008
		m.quad(row-x,row+x,foot+x*1.16,foot-x*1.16,cap,y*side)
		row = top+x*side
		foot = p+x*side*1.16-rot.z*0.008
		m.quad(row-y,row+y,foot+y*1.16,foot-y*1.16,cap,x*side)


static func _key_label(wing: int, side: float, column: int, row: int) -> String:
	var i := 5*(2-row)+column
	if wing < 0:
		return ["1","2","3","4","ALL","5","6","7","8","MIC","9","0","LOG","CLR","SET"][i]
	if wing > 0:
		return ["VEL","ACC","POS","ORI","REF","R","T","N","REL","SIM","1","2","3","CLR","SET"][i]
	if side < 0:
		return ["7","8","9","0","DEL","4","5","6","H","M","1","2","3","S","SET"][i]
	return ["POS","DIR","ALT","VEL","REF","1","2","3","4","LOG","5","6","7","CLR","SET"][i]


## The outboard stations have gain and scale knobs. The central plotting
## console has two keypads and a captive ball for use in a pressure glove.
static func _bridge_controls(m: Parts, at: Vector3, rot: Basis, wing: int) -> void:
	for side: float in [-1.0,1.0]:
		var bank := at + rot.x*0.483*side
		m.box(bank,Vector3(0.493,0.403,0.027),FACE,Parts.PAINT,0.019,rot)
		m.box(bank+rot.z*0.015,Vector3(0.451,0.369,0.009),SEAL,Parts.RUBBER,0,rot)
		for i in 5:
			var column := bank+rot.x*(i-2)*0.085
			if wing == 0 or side != wing:
				for row in 3:
					var key := column+rot*Vector3(0,(row-1)*0.089-0.024,0.026)
					var numeric := i < 3 and wing == 0 and side < 0
					var cap := SKIN if numeric else (Color("a5743d") if i == 4 and row == 2 else FACE)
					_keycap(m,key,rot,cap)
					var glyph := _key_label(wing,side,i,row)
					_legend(m,key+rot.z*0.017,glyph,0.027 if glyph.length()==1 else 0.018,INK if numeric else SKIN,rot)
			else:
				var root := column + rot*Vector3(0,-0.031,0.025)
				m.box(root,Vector3(0.053,0.205,0.041),EDGE,Parts.STEEL,0.009,rot)
				m.box(root+rot.z*0.025,Vector3(0.027,0.171,0.011),INK,Parts.RUBBER,0,rot)
				var grip := root+rot*Vector3(0,-0.071 if i in [1,4] else 0.071,0.099)
				m.pipe(root,grip,0.01,EDGE,Parts.STEEL,8)
				m.box(grip,Vector3(0.048,0.036,0.047),WARM if i==0 else SKIN,Parts.PAINT,0.007,rot)
			var lit := (i + wing) % 3 != 0
			m.box(column+rot*Vector3(0,0.137,0.023),Vector3(0.044,0.014,0.009),
				(COOL if side < 0 else WARM) if lit else FACE,Parts.LIGHT if lit else Parts.PAINT,0,rot)
	var socket := at+rot.y*0.013
	m.box(socket,Vector3(0.388,0.379,0.042),FACE,Parts.PAINT,0.029,rot)
	if wing != 0:
		for j in 2:
			var dial := socket+rot.x*(j-0.5)*0.179
			var turn := rot*Basis(Vector3.BACK,0.92-1.24*j+0.54*wing)
			for tick in 13:
				var axis := rot*Basis(Vector3.BACK,(tick-6)*0.373)
				var mark := dial+axis*Vector3(0,0.085,0.022)
				var x := axis.x*0.0025
				var y := axis.y*(0.008 if tick%3==0 else 0.004)
				m.quad(mark-x-y,mark-x+y,mark+x+y,mark+x-y,Color(WARM if tick == 0 else SKIN,Parts.PAINT),axis.z)
			_legend(m,dial+rot*Vector3(0,-0.122,0.022),("VOL" if wing < 0 else "RNG") if j==0 else "DIM",0.025,SKIN,rot)
			m.pipe(dial,dial+rot.z*0.034,0.079,SEAL,Parts.RUBBER,18,true)
			m.pipe(dial,dial+rot.z*0.091,0.061,EDGE,Parts.STEEL,18,true)
			m.pipe(dial+rot.z*0.041,dial+rot.z*0.081,0.064,INK,Parts.RUBBER,18)
			m.box(dial+turn*Vector3(0,0.032,0.093),Vector3(0.008,0.049,0.006),INK,Parts.RUBBER,0,turn)
		return
	m.pipe(socket,socket+rot.z*0.043,0.146,EDGE,Parts.STEEL,24,true)
	m.pipe(socket,socket+rot.z*0.054,0.123,INK,Parts.RUBBER,24,true)
	for i in 8:
		var theta := 0.195+1.374*i/7.0
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		for j in 25:
			var a := j*TAU/24.0
			var normal := rot*Vector3(cos(a)*cos(theta),sin(a)*cos(theta),sin(theta))
			vertices.append(socket+rot.z*0.029+normal*0.109)
			normals.append(normal)
		m.row(vertices,normals,Color(Color("b9894c"),Parts.PAINT),float(i)/7.0,i==0)


## Two patch leads link the navigation recorder and its standby. Each
## jack locks into a socket in the front panel. Keep the loops clear of
## adjacent drawer handles and the horizontal status lamps.
static func _patch_panel(m: Parts, rack: Vector3) -> void:
	for i in 2:
		var tint := Color("c77e39") if i == 0 else Color("6a96aa")
		var a := rack+Vector3(0.091+0.106*i,0.407,0.264)
		var b := a-Vector3.UP*(0.221*(3-i))
		for plug: Vector3 in [a,b]:
			m.pipe(plug,plug+Vector3.BACK*0.018,0.043,INK,Parts.RUBBER,10,true)
			m.pipe(plug,plug+Vector3.BACK*0.049,0.032,EDGE,Parts.STEEL,8,true)
			m.pipe(plug+Vector3.BACK*0.048,plug+Vector3.BACK*0.086,0.023,tint,Parts.RUBBER,8,true)
		var loop := PackedVector3Array()
		for k in 15:
			var u := float(k)/14.0
			var bow := sin(PI*u)
			loop.append(a.lerp(b,smoothstep(0.0,1.0,u))+Vector3((i-0.5)*0.184*bow,0,0.083+0.108*bow))
		_hose(m,loop,0.012,Vector3.RIGHT,Color(tint,Parts.RUBBER))


static func _ops() -> ArrayMesh:
	if _operations == null and OS.has_feature("web") and ResourceLoader.exists(WEB_BRIDGE):
		_operations = load(WEB_BRIDGE) as ArrayMesh
	if _operations != null:
		return _operations
	var m := Parts.new()
	for i in range(-WALL_BAYS, WALL_BAYS + 1):
		var slot := posmod(i, WALL_BAYS)
		if slot in [5,0,1]:
			_bridge_console(m,i)
			if slot == 5:
				_log_pocket(m,i*BAY_WIDTH)
			if slot == 0:
				_station_floor(m,i*BAY_WIDTH,true)
				_overhead(m,i*BAY_WIDTH,false)
		elif slot == 2:
			_hatch_sign(m,i,"CIC",Color("478cb1"))
		if slot != 4:
			continue
		var rack := Vector3(i * BAY_WIDTH, 1.40, -3.18)
		m.box(rack, Vector3(1.09,2.09,0.25), INK, Parts.RUBBER, 0.076)
		m.box(rack+Vector3.BACK*0.127, Vector3(1.02,1.96,0.075), FACE, Parts.PAINT, 0.046)
		var title := rack+Vector3(0,0.878,0.18)
		m.box(title,Vector3(0.86,0.128,0.044),INK,Parts.PAINT,0.011)
		_legend(m,title+Vector3.BACK*0.024,"DATA",0.065,SKIN)
		m.box(rack+Vector3(0,-0.789,0.171),Vector3(0.87,0.22,0.028),INK,Parts.GRILLE)
		for j in 6:
			var tray := rack+Vector3(0,0.628-j*0.221,0.183)
			m.box(tray,Vector3(0.931,0.2,0.051),SEAL,Parts.RUBBER,0.013)
			m.box(tray+Vector3.BACK*0.042,Vector3(0.886,0.16,0.075),FACE,Parts.STEEL,0.009)
			_legend(m,tray+Vector3(-0.389,0,0.081),"0%d" % (j+1),0.041,SKIN)
			var pull := tray+Vector3(-0.215,0,0.117)
			m.pipe(pull-Vector3.RIGHT*0.134,pull+Vector3.RIGHT*0.134,0.015,EDGE)
			for side: float in [-1.0,1.0]:
				var end := pull+Vector3.RIGHT*0.134*side
				m.pipe(end-Vector3.BACK*0.05,end,0.016,EDGE)
			var slot_face := tray+Vector3(0.145,0,0.081)
			if j in [0,5]:
				m.box(slot_face,Vector3(0.227,0.108,0.021),INK,Parts.RUBBER,0.007)
				_tag(m,slot_face+Vector3.BACK*0.012,"NAV" if j == 0 else "LOG")
			else:
				m.box(slot_face,Vector3(0.24,0.097,0.014),INK,Parts.GRILLE,0)
			m.box(tray+Vector3(0.367,0,0.082),Vector3(0.05,0.024,0.021),COOL if j % 3 else WARM,Parts.LIGHT)
		_patch_panel(m,rack)
	_operations = m.build()
	return _operations


static func _plant() -> ArrayMesh:
	if _engineering == null and OS.has_feature("web") and ResourceLoader.exists(WEB_PLANT):
		var plant := load(WEB_PLANT)
		if plant != null:
			_engineering = plant.get_meta(&"engineering")
			_plant_stores.assign(plant.get_meta(&"stores"))
	if _engineering != null:
		return _engineering
	var m := Parts.new()
	for i in range(-WALL_BAYS, WALL_BAYS + 1):
		var at := Vector3(i * BAY_WIDTH, 0, -3.43)
		if posmod(i,WALL_BAYS) in [5,0,1]:
			_service_bay(m,i,true)
		match posmod(i, WALL_BAYS):
			0:
				_station_floor(m,at.x,false)
				_coolant(m, at)
			1: _circulator(m, at)
			2: _hatch_sign(m,i,"ENG",Color("c27d38"))
		if posmod(i,WALL_BAYS) in [1,4]:
			_overhead(m,at.x,true)
	# Only the interchangeable racks move between runs. The forward
	# pair carries cooling and tools, the return pair power and air.
	# Swap the same cached mesh as the locker contents on each rebase.
	for order in 2:
		var cases := Parts.new()
		var x := WALL_BAYS * BAY_WIDTH * (0.5 - order)
		_locker_pair(cases,x)
		var coil := Vector3(BAY_WIDTH-x,0,-3.43)
		var tools := coil+Vector3.RIGHT*BAY_WIDTH
		_exchanger(cases,coil)
		_step(cases,coil.x)
		_case(cases,tools+Vector3(0,1.995,0.236),true)
		_umbilical(cases,tools+Vector3(0,1.475,0.236))
		_tool_roll(cases,tools)
		_tool_cover(cases,tools.x)
		var kit := _kit_position(order)
		_field_bag(cases, Vector3(kit.x,0,kit.y))
		var power := Vector3(BAY_WIDTH+x,0,-3.43)
		var air := power+Vector3.RIGHT*BAY_WIDTH
		_distribution(cases,power)
		_scrubbers(cases,air)
		_regulator(cases,air)
		_plant_stores.append(cases.build())
	_jumper(m)
	_pump_cradle(m)
	_sample_rack(m)
	_hoist_supply(m)
	_engineering = m.build()
	return _engineering


## A sliding cover keeps the tool pockets closed during hard burns.
## Here the bottom and top tracks are locked back, the folds gathered
## into a retaining strap so the roll can be reached from the aisle.
static func _tool_cover(m: Parts, x: float) -> void:
	var seam := Vector3(x-0.541,1.432,-2.573)
	var canvas := Color("485d65")
	for end: float in [-1.0,1.0]:
		var rail := seam+Vector3.UP*(end*0.91)
		m.box(rail+Vector3.RIGHT*0.54,Vector3(1.349,0.047,0.074),FACE,Parts.STEEL,0.008)
		m.box(rail+Vector3(0.54,0,0.036),Vector3(1.278,0.017,0.007),SEAL,Parts.RUBBER,0)
		for dx: float in [-0.072,1.16]:
			var peg := rail+Vector3.RIGHT*dx
			m.box(peg-Vector3.BACK*0.258,Vector3(0.068,0.087,0.617),INK,Parts.STEEL,0.011)
			m.pipe(peg,peg+Vector3.BACK*0.054,0.023,EDGE,Parts.STEEL,6,true)
		for k in 5:
			var slide := rail+Vector3.RIGHT*k*0.069
			m.box(slide-Vector3.UP*(0.035*end),Vector3(0.038,0.103,0.054),EDGE,Parts.STEEL,0.008)
	# Bias the stack toward the jamb as the strap takes up the fabric.
	for i in 35:
		var v := i/34.0
		var gather := 1.0 - smoothstep(0.025,0.34,absf(v-0.423))
		var width := 0.282 - 0.097*gather
		var points := PackedVector3Array()
		var normals := PackedVector3Array()
		for j in 41:
			var u := j/40.0
			var fold := u*4.0*TAU + 0.33*sin(9*v+2*u)
			var r := 0.056 - gather*0.021
			var wrinkle := 0.009*sin(23*v+fold) * sin(v*PI)
			var p := Vector3(width*u,1.695*(v-0.5),r*sin(fold)+wrinkle)
			points.append(seam+p)
			normals.append(Vector3(-4.0*TAU*r*cos(fold),-0.055*cos(23*v+fold),width).normalized())
		m.row(points,normals,Color(canvas,WEBBING),v,i == 0)
	var buckle := seam+Vector3(0.096,-0.129,0.042)
	m.box(buckle,Vector3(0.229,0.095,0.022),Color("a16738"),WEBBING,0.009)
	for side: float in [-1.0,1.0]:
		var pin := buckle+Vector3(0.112*side,0,-0.061)
		m.box(pin,Vector3(0.012,0.093,0.131),Color("a16738"),WEBBING,0)
	m.box(buckle+Vector3.BACK*0.017,Vector3(0.093,0.112,0.031),INK,Parts.RUBBER,0.016)
	m.box(buckle+Vector3.BACK*0.036,Vector3(0.044,0.064,0.012),EDGE,Parts.STEEL,0.009)


## The reservoir and pump share one cantilevered cradle. Its return
## crosses the jamb, well behind the walkable edge of the first row.
static func _pump_cradle(m: Parts) -> void:
	var foot := Vector3(0.71,0.289,-2.664)
	var oxide := Color("985e39")
	var alloy := Color("737f83")
	m.box(foot,Vector3(2.782,0.138,0.58),INK,Parts.PAINT,0.035)
	m.box(foot+Vector3(0,0.051,0.293),Vector3(2.753,0.038,0.035),alloy,Parts.STEEL,0.008)
	for x: float in [-0.529,0.831,1.959]:
		var seat := Vector3(x,foot.y,-2.921)
		m.box(seat,Vector3(0.13,0.201,0.553),FACE,Parts.STEEL,0.013)
		m.pipe(seat-Vector3.BACK*0.27-Vector3.UP*0.202,seat+Vector3.BACK*0.463,0.046,alloy)
		var pin := seat+Vector3.BACK*0.544
		m.box(pin,Vector3(0.14,0.149,0.061),FACE,Parts.STEEL,0.012)
		m.pipe(pin,pin+Vector3.BACK*0.048,0.037,EDGE,Parts.STEEL,6,true)
	# Separate pipe diameters and bends for the feed and return.
	var front := -2.479
	for line in 2:
		var tube := PackedVector3Array()
		var z := front - 0.165*line
		var y := 0.517 + 0.179*line
		var radius := 0.086 if not line else 0.043
		for side: float in [-1.0,1.0]:
			var leg := PackedVector3Array()
			var x := -0.538 + line*0.089 if side < 0 else 1.168 - line*0.109
			var socket := Vector3(x,(0.918 if side < 0 else 1.085)+line*0.172,z)
			var outward := -Vector3.RIGHT*side
			var bend := 0.196 - line*0.054
			# Turn into the wall through the rubber socket.
			for j in 9:
				var a := j*PI/16
				var corner := socket+Vector3(0,-0.12*(1.0-cos(a)),-0.12*(1.0-sin(a)))
				leg.append(corner)
			m.pipe(socket-Vector3.BACK*0.756,socket-Vector3.BACK*0.108,radius+0.017,FACE,Parts.STEEL,12,true)
			m.pipe(socket-Vector3.BACK*0.202,socket-Vector3.BACK*0.149,radius+0.028,INK,Parts.RUBBER,12,true)
			for j in 9:
				var a := j*PI/16
				var curve := Vector3(x,y+bend*(1-sin(a)),z)+outward*bend*(1-cos(a))
				leg.append(curve)
			if side > 0:
				leg.reverse()
			tube.append_array(leg)
		_hose(m,tube,radius,Vector3(1,0,1).normalized(),Color(oxide if line else alloy,Parts.STEEL),12)
		for x: float in [-0.275,0.493,0.774]:
			var coupling := Vector3(x,y,z)
			m.pipe(coupling-Vector3.RIGHT*0.048,coupling+Vector3.RIGHT*0.048,radius+0.016,INK,Parts.RUBBER,12,true)
			m.pipe(coupling-Vector3.RIGHT*0.025,coupling+Vector3.RIGHT*0.025,radius+0.021,EDGE,Parts.STEEL,12,true)
			if not line:
				m.box(coupling-Vector3.UP*0.132,Vector3(0.087,0.11,0.144),FACE,Parts.STEEL,0.009)
	var label := Vector3(0.104,0.523,front+0.093)
	m.box(label,Vector3(0.484,0.146,0.045),INK,Parts.RUBBER,0.029)
	_legend(m,label+Vector3.BACK*0.024,"RETURN",0.067,SKIN)
	_decal(m,label+Vector3(0,-0.047,0.024),0.333,0.012,Color("d09552"))


## The pump samples go into numbered bottles on the drip tray. The
## returns clip into the carrier by the neck to keep both hands free.
static func _sample_rack(m: Parts) -> void:
	var p := Vector3(1.605,0.368,-2.564)
	m.box(p,Vector3(0.54,0.041,0.267),FACE,Parts.STEEL,0.008)
	m.box(p+Vector3(0,0.127,-0.106),Vector3(0.493,0.271,0.026),INK,Parts.PAINT,0.01)
	for i in 3:
		var base := p+Vector3((i-1)*0.154,0.021,0.007)
		var h := 0.277 if i==0 else 0.21
		var neck := base+Vector3.UP*h
		var tone := Color("be6b35") if i==0 else Color("b5b29c")
		m.pipe(base,neck,0.065,tone,Parts.PAINT,14,true)
		m.pipe(base,base+Vector3.UP*0.046,0.073,INK,Parts.RUBBER,14,true)
		m.pipe(neck,neck+Vector3.UP*0.029,0.037,EDGE,Parts.STEEL,12,true)
		m.pipe(neck+Vector3.UP*0.018,neck+Vector3.UP*0.061,0.046,INK,Parts.RUBBER,12,true)
		m.box(neck+Vector3(0,0.063,0),Vector3(0.029,0.025,0.11),WARM,Parts.TRIM,0.004,Basis(Vector3.UP,0.71*i))
		m.pipe(neck-Vector3.UP*0.042,neck-Vector3.UP*0.017,0.069,FACE,Parts.STEEL,14,true)
		m.box(neck+Vector3(0,-0.029,-0.079),Vector3(0.051,0.024,0.054),EDGE,Parts.STEEL,0.002)
		_legend(m,base+Vector3(0,0.139,0.066),str(i+1),0.051,INK)
	m.box(p+Vector3(0,0.1,0.079),Vector3(0.499,0.046,0.016),INK,WEBBING,0)
	for side: float in [-1.0,1.0]:
		m.box(p+Vector3(0.245*side,0.1,-0.011),Vector3(0.011,0.046,0.181),INK,WEBBING,0)
		m.box(p+Vector3(0.225*side,0.1,0.094),Vector3(0.041,0.061,0.026),EDGE,Parts.STEEL,0.006)


## A travelling cable supply follows the hoist. The shallow bends stay
## above the drum's lowest point, even at the end of the rail.
static func _hoist_supply(m: Parts) -> void:
	var end := Vector3(-1.19,2.43,-0.968)
	var anchor := end+Vector3(3.74,0,0)
	var spans := [0.0,1.273,2.237,2.916,3.398,3.74]
	for j in spans.size():
		var shoe := end+Vector3.RIGHT*float(spans[j])
		var fixed := j==0 or j==spans.size()-1
		m.box(shoe,Vector3(0.199 if fixed else 0.078,0.191,0.134),FACE,Parts.STEEL,0.009)
		m.box(shoe+Vector3.BACK*0.066,Vector3(0.145 if fixed else 0.047,0.112,0.019),WARM,Parts.TRIM,0.004)
		m.pipe(shoe,shoe+Vector3.BACK*0.081,0.016,EDGE,Parts.STEEL,6,true)
		if j==0:
			continue
		var span: float = spans[j]-spans[j-1]
		for k in 2:
			var curve := PackedVector3Array()
			for step in 11:
				var t := step*0.1
				var sag := (0.097+0.029*j)*sin(t*PI)
				curve.append(shoe+Vector3(span*(t-1),-0.054-sag,0.032*k-0.017))
			_hose(m,curve,0.014,Vector3.BACK,Color(INK if k==0 else Color("bc8745"),Parts.RUBBER),6)
	var mount := anchor+Vector3(0,-0.123,0)
	m.box(mount,Vector3(0.312,0.158,0.107),INK,Parts.PAINT,0.009)
	_legend(m,mount+Vector3.BACK*0.055,"LIFT",0.054,SKIN)


## Portable work light and shift card clipped beside the coolant vessel.
## Both the handle and the plug seat on the frame. The cable hangs free.
static func _inspection_lamp(m: Parts) -> void:
	var rail := Vector3(-0.821,1.423,-2.901)
	m.box(rail-Vector3.BACK*0.107,Vector3(0.134,1.116,0.244),FACE,Parts.PAINT,0.02)
	var slant := Basis(Vector3.BACK,0.119)
	var center := rail+Vector3(-0.022,0.202,0.089)
	var head := center+slant.y*0.192
	var tail := center-slant.y*0.192
	var amber := Color("b97636")
	m.pipe(tail,head,0.052,INK,Parts.RUBBER,10,true)
	m.box(center+slant.z*0.049,Vector3(0.074,0.322,0.024),Color("b5aba0"),Parts.LIGHT,0.011,slant)
	for side: float in [-1.0,1.0]:
		var clip_at := center+slant.y*side*0.179
		m.box(clip_at-slant.z*0.061,Vector3(0.169,0.051,0.096),EDGE,Parts.STEEL,0.011,slant)
		m.pipe(clip_at-slant.y*0.027,clip_at+slant.y*0.027,0.077,amber,Parts.PAINT,12,true)
		var guard := slant*Vector3(0.042*side,0,0.062)
		m.pipe(tail+guard,head+guard,0.007,EDGE,Parts.STEEL,6,true)
	var handle := tail-slant.y*0.169
	m.pipe(tail,handle,0.034,INK,Parts.RUBBER,10,true)
	m.pipe(handle+slant.y*0.023,handle,0.047,amber,Parts.PAINT,10,true)
	var plug := rail+Vector3(-0.038,-0.437,0.048)
	m.pipe(plug-Vector3.BACK*0.067,plug,0.041,INK,Parts.RUBBER,10,true)
	var wire := PackedVector3Array()
	for k in 21:
		var t := k/20.0
		var loop := Vector3(0.081*sin(t*TAU),-0.408*sin(t*PI),0.05*sin(t*PI))
		wire.append(handle.lerp(plug,t)+loop)
	_hose(m,wire,0.009,Vector3.BACK,Color(Color("43342b"),Parts.RUBBER),6)
	var pad := rail+Vector3(-0.128,-0.247,0.046)
	m.box(pad-Vector3.BACK*0.022,Vector3(0.209,0.261,0.057),INK,Parts.RUBBER,0.017)
	_inspection_card(m,pad+Vector3.BACK*0.007)


## A soft repair kit clipped to the track under the tool roll. The two
## straps pinch the canvas. Keep the loose grip folded under the stays.
static func _field_bag(m: Parts, p: Vector3) -> void:
	var duck := Color("a5794b")
	var tape := Color("393636")
	var center := p + Vector3.UP*0.265
	m.box(p+Vector3.UP*0.034,Vector3(1.094,0.066,0.452),INK,Parts.RUBBER,0.026)
	for j in 41:
		var x := (j-20)*0.026
		var gather := 1.0 - smoothstep(0.019,0.095,absf(absf(x)-0.286))
		var end := smoothstep(0.395,0.534,absf(x))
		var radius := 1.0 - 0.105*gather - 0.236*end
		var points := PackedVector3Array()
		var normals := PackedVector3Array()
		for k in 33:
			var a := k*TAU/32
			var y := cos(a)
			var z := sin(a)
			var fold := 0.017*sin(35*x+4*a) + 0.011*cos(63*x-9*a)
			var r := radius + fold*(1.0-gather)
			var dy := signf(y)*pow(absf(y),0.53)
			var dz := signf(z)*pow(absf(z),0.53)
			points.append(center+Vector3(x, 0.228*dy*r, 0.207*dz*r))
			var slope := signf(x)*(end-0.23*gather) - 0.14*cos(35*x+4*a)
			normals.append(Vector3(slope,y*absf(y),z*absf(z)).normalized())
		m.row(points,normals,Color(duck,WEBBING),j/40.0,j==0)
		if j == 0 or j == 40:
			var axis := Vector3.RIGHT*signf(x)
			for i in range(0,32,2):
				m.quad(center+axis*0.52,points[i],points[i+1],points[i+2],Color(duck,WEBBING),axis)
			_hose(m,points,0.009,axis,Color(INK,Parts.RUBBER),6)
	# A clipped manifest in the outside pocket, clear of the buckles.
	var pocket := center+Vector3(0,-0.049,0.203)
	m.box(pocket,Vector3(0.418,0.193,0.059),tape,WEBBING,0.039)
	m.box(pocket+Vector3(0,0.036,0.029),Vector3(0.411,0.113,0.017),duck,WEBBING,0.016)
	_tag(m,pocket+Vector3(0.012,0.036,0.039),"ENG")
	for side: float in [-1.0,1.0]:
		var eye := p+Vector3.RIGHT*0.286*side
		# Webbing rises in front, wraps the crown and returns to the rail.
		var path := PackedVector3Array([Vector3(0,0.042,0.212),Vector3(0,0.313,0.195),
			Vector3(0,0.422,0.176),Vector3(0,0.464,0.121),Vector3(0,0.479,0.057),
			Vector3(0,0.479,-0.084),Vector3(0,0.441,-0.169),Vector3(0,0.37,-0.201),
			Vector3(0,0.043,-0.215)])
		for i in range(1,path.size()):
			var a := eye+path[i-1]
			var b := eye+path[i]
			var y := a.direction_to(b)
			var frame := Basis(Vector3.RIGHT,y,Vector3.RIGHT.cross(y))
			m.box(a.lerp(b,0.5),Vector3(0.061,a.distance_to(b)+0.006,0.013),INK,WEBBING,0,frame)
		var latch := eye+Vector3(0,0.184,0.212)
		m.box(latch,Vector3(0.091,0.108,0.034),EDGE,Parts.STEEL,0.008)
		m.box(latch+Vector3.BACK*0.017,Vector3(0.067,0.084,0.019),INK,Parts.RUBBER,0.005)
		m.box(latch+Vector3(0,-0.012,0.031),Vector3(0.051,0.041,0.017),WARM,Parts.PAINT,0.004)
		m.box(eye+Vector3(0,0.051,0.223),Vector3(0.119,0.075,0.056),FACE,Parts.STEEL,0.009)
		var grip := center+Vector3(0.15*side,0.161,0.18)
		m.pipe(grip,grip+Vector3(0.098*side,-0.047,-0.06),0.016,tape,WEBBING,8)
	var grip := center+Vector3(0,0.161,0.18)
	m.pipe(grip-Vector3.RIGHT*0.15,grip+Vector3.RIGHT*0.15,0.024,INK,Parts.RUBBER,12,true)


static func _hatch_sign(m: Parts, index: int, label: String, tint: Color) -> void:
	var badge := Vector3(index*BAY_WIDTH+0.302,2.132,-3.029)
	m.box(badge,Vector3(0.284,0.129,0.011),tint,Parts.PAINT,0.01)
	_legend(m,badge+Vector3.BACK*0.006,label,0.069,INK)
	for side: float in [-1.0,1.0]:
		var strip := badge + Vector3(side*0.481-0.302,-0.44,-0.004)
		_decal(m,strip,0.091,0.564,tint)
		_decal(m,strip-Vector3.UP*0.32,0.091,0.031,tint)


## Expansion vessel and a replaceable filter. The retaining bands follow
## the cylindrical shell, and both feet fasten through the back of the rack.
static func _coolant(m: Parts, at: Vector3) -> void:
	var body := at+Vector3(-0.164,1.434,0.432)
	var enamel := Color("8c918c")
	var brass := Color("bd9767")
	var gasket := Color("342d2a")
	m.box(at+Vector3(0,1.403,0.17),Vector3(1.097,2.01,0.092),INK,Parts.GRILLE,0.024)
	# Roll the shoulder into each neck, keeping the barrel straight
	# across both saddles. One continuous strip avoids seams at the bends.
	var stations := PackedVector2Array()
	for side: float in [-1.0,1.0]:
		for j in 7:
			var theta := PI / 12.0 * (6-j if side < 0 else j)
			stations.append(Vector2(0.044+0.193*cos(theta),side*(0.509+0.168*sin(theta))))
	for i in stations.size():
		var points := PackedVector3Array()
		var normals := PackedVector3Array()
		var slope := stations[mini(i+1,stations.size()-1)] - stations[maxi(i-1,0)]
		for j in 33:
			var a := TAU*j/32
			var radial := Vector3(cos(a),0,sin(a))
			points.append(body+radial*stations[i].x+Vector3.UP*stations[i].y)
			normals.append((radial*slope.y-Vector3.UP*slope.x).normalized())
		m.row(points,normals,Color(enamel,VESSEL),float(i)/(stations.size()-1),i == 0)
	for side: float in [-1.0,1.0]:
		var neck := body+Vector3.UP*side*0.662
		m.pipe(neck,neck+Vector3.UP*side*0.105,0.057,INK,Parts.RUBBER,16)
		m.pipe(neck+Vector3.UP*side*0.035,neck+Vector3.UP*side*0.068,0.071,brass,Parts.STEEL,8,true)
		var band := body+Vector3.UP*(0.323*side)
		m.box(band-Vector3.BACK*0.193,Vector3(0.614,0.128,0.155),FACE,Parts.STEEL,0.015)
		for width: float in [0.066,0.049]:
			var end := Vector3.UP*0.5*width
			m.pipe(band-end,band+end,0.243 if width > 0.05 else 0.247,
				INK if width > 0.05 else FACE,Parts.STEEL,24)
		var latch := band+Vector3.BACK*0.248
		m.box(latch,Vector3(0.136,0.105,0.043),INK,Parts.RUBBER,0.013)
		m.box(latch+Vector3.BACK*0.021,Vector3(0.111,0.061,0.031),EDGE,Parts.STEEL,0.008)
		for dx: float in [-0.034,0.034]:
			var stud := latch+Vector3(dx,0,0.037)
			m.pipe(stud,stud+Vector3.BACK*0.007,0.012,brass,Parts.STEEL,6,true)
		var line := body+Vector3.UP*side*0.762
		var bend := PackedVector3Array()
		for j in 7:
			var theta := j * PI / 12
			bend.append(line+Vector3(0.074-0.074*cos(theta),0.074*sin(theta)*side,0))
		# Run the return to the left of the jumper's low connector.
		var offset := Vector3.LEFT*0.139 if side < 0 and at.x == 0.0 else Vector3.ZERO
		bend.append(line+Vector3(0.471,0.074*side,0)+offset)
		for j in range(1,7):
			var theta := j * PI / 12
			bend.append(line+Vector3(0.471+0.058*sin(theta),side*(0.016+0.058*cos(theta)),0)+offset)
		var pipe_end := bend[-1]
		if offset != Vector3.ZERO:
			for j in 13:
				var u := float(j)/12.0
				bend.append(pipe_end+Vector3.UP*(0.219+0.193*u)-offset*smoothstep(0,1,u))
		bend.append(pipe_end-Vector3.UP*side*0.589-offset)
		_hose(m,bend,0.031,Vector3.BACK,Color(EDGE,Parts.STEEL))
		var coupling := pipe_end-Vector3.UP*side*0.117
		m.pipe(coupling,coupling+Vector3.UP*side*0.077,0.05,gasket,Parts.RUBBER,12)
	var filter := body+Vector3(0.529,0.084,0)
	m.pipe(filter-Vector3.UP*0.426,filter+Vector3.UP*0.426,0.103,Color("895138"),Parts.PAINT,18,true)
	for j in 2:
		var shoulder := filter+Vector3.UP*(0.279-j*0.041)
		m.pipe(shoulder,shoulder+Vector3.UP*(0.015+0.011*j),0.105,Color("daa75e"),Parts.PAINT,18)
	var tag := filter+Vector3(0,-0.146,0.093)
	m.box(tag,Vector3(0.142,0.162,0.033),FACE,Parts.STEEL,0.012)
	_legend(m,tag+Vector3(0,0.029,0.018),"F2",0.051,SKIN)
	for j in 5:
		var w: float = [0.106,0.048,0.092,0.071,0.061][j]
		_decal(m,tag+Vector3(-0.053+w*0.5,-0.016-j*0.009,0.017),w,0.004,SKIN)
	for side: float in [-1.0,1.0]:
		var cap := filter+Vector3.UP*side*0.401
		m.pipe(cap-Vector3.UP*0.036,cap+Vector3.UP*0.036,0.116,EDGE,Parts.STEEL,18,true)
		m.pipe(cap+Vector3.UP*side*0.036,cap+Vector3.UP*side*0.068,0.077,INK,Parts.RUBBER,8,true)
		m.box(cap-Vector3.BACK*0.16,Vector3(0.195,0.064,0.202),FACE,Parts.STEEL,0.012)
	var plate := body+Vector3.BACK*0.23
	m.box(plate,Vector3(0.321,0.181,0.036),INK,Parts.RUBBER,0.014)
	_legend(m,plate+Vector3(0,0.028,0.019),"COOLANT",0.042,SKIN)
	_decal(m,plate+Vector3(0,-0.035,0.019),0.253,0.026,Color("d9984e"))


static func _circulator(m: Parts, at: Vector3) -> void:
	# Supply and return behind a bolted housing. The right run leaves
	# the volute higher and the two lines have different diameters.
	m.box(at+Vector3(0,1.4,0.16),Vector3(1.11,2.03,0.09),SEAL,Parts.GRILLE,0.044)
	var hub := at + Vector3(0,1.43,0.34)
	for side: float in [-1.0,1.0]:
		var bend := hub + Vector3(side*0.38,side*0.146,0)
		var end := bend + Vector3.UP * (0.97*side - side*0.146)
		var r := 0.081 if side < 0 else 0.109
		var elbow := PackedVector3Array([bend-Vector3.RIGHT*side*0.29])
		var sweep := r*1.42
		for j in 7:
			var angle := PI*j/12.0
			elbow.append(bend+Vector3(sin(angle)-1.0,1.0-cos(angle),0)*sweep*side)
		elbow.append(end)
		_hose(m,elbow,r,Vector3.BACK,Color(EDGE,Parts.STEEL),16)
		m.pipe(end-Vector3.UP*side*0.021,end+Vector3.UP*side*0.021,r+0.015,FACE,Parts.STEEL,16,true)
		for t: float in [0.24,0.51,0.92]:
			var p := bend.lerp(end,t)
			m.pipe(p-Vector3.UP*0.026,p+Vector3.UP*0.026,r+0.029,INK,Parts.RUBBER,16)
			m.pipe(p-Vector3.UP*0.013,p+Vector3.UP*0.013,r+0.032,EDGE,Parts.STEEL,16)
		var bracket := bend.lerp(end,0.73)
		m.box(bracket,Vector3(0.31,0.072,0.31),FACE,Parts.PAINT,0.02)
		m.box(bracket+Vector3.BACK*0.16,Vector3(0.26,0.043,0.014),WARM,Parts.TRIM,0)
	m.pipe(hub-Vector3.BACK*0.14,hub+Vector3.BACK*0.081,0.387,FACE,Parts.PAINT,48)
	for band in [[0.08,0.409,EDGE],[0.118,0.412,INK],[0.134,0.409,FACE],
			[0.176,0.302,INK],[0.198,0.276,EDGE],[0.219,0.252,FACE],[0.24,0.134,INK],[0.265,0.103,EDGE]]:
		var front: Vector3 = hub + Vector3.BACK * band[0]
		m.pipe(front,front+Vector3.BACK*0.044,band[1],band[2],Parts.STEEL,48 if band[1]>0.24 else 28,true)
	for j in 16:
		var axis := Basis(Vector3.BACK, TAU * j / 16)
		var stud := hub + axis * Vector3(0.357,0,0.177)
		m.pipe(stud,stud+Vector3.BACK*0.011,0.038,INK,Parts.STEEL,10,true)
		m.pipe(stud,stud+Vector3.BACK*0.038,0.026,EDGE,Parts.STEEL,6,true)
		m.pipe(stud+Vector3.BACK*0.037,stud+Vector3.BACK*0.046,0.013,FACE,Parts.STEEL,8,true)
		if j % 2 == 0:
			# Cast ribs taper down towards the outer edge of the housing.
			m.box(hub+axis*Vector3(0.187,0,0.261),Vector3(0.133,0.021,0.046),EDGE,Parts.STEEL,0,axis*Basis(Vector3.UP,0.21))
	# Recessed inspection plug with a paint witness mark across the cap.
	var plug := hub+Vector3.BACK*0.309
	m.pipe(plug,plug+Vector3.BACK*0.006,0.064,INK,Parts.RUBBER,20,true)
	m.pipe(plug,plug+Vector3.BACK*0.014,0.042,FACE,Parts.STEEL,6,true)
	_decal(m,plug+Vector3(0.083,0,0.002),0.034,0.018,Color("d19551"))
	_decal(m,plug+Vector3(0.024,0,0.015),0.029,0.018,Color("d19551"))
	var badge := at + Vector3(-0.117,2.044,0.261)
	m.box(badge,Vector3(0.613,0.217,0.137),INK,Parts.PAINT,0.023)
	_legend(m,badge+Vector3.BACK*0.071,"PUMP1" if at.x < 0.0 else "PUMP2",0.079,SKIN)
	m.box(badge+Vector3(0,-0.086,0.069),Vector3(0.478,0.009,0.005),COOL,Parts.LIGHT,0)
	m.box(at+Vector3(0.109,0.71,0.264),Vector3(0.571,0.302,0.16),FACE,Parts.PAINT,0.028)
	m.box(at+Vector3(0.109,0.71,0.352),Vector3(0.483,0.218,0.03),INK,PRESSURE,0.009)
	_legend(m,at+Vector3(0.109,0.838,0.345),"ATM",0.022,SKIN)


## The reserve feeds fold into the breaker cabinet from a narrow
## junction box at the top of the bay. Keep the loops behind the
## stowed isolator handle, out of the path of the adjacent air bottles.
static func _distribution(m: Parts, at: Vector3) -> void:
	var p := at+Vector3(0,1.394,0.181)
	m.box(p,Vector3(1.095,1.97,0.137),SEAL,Parts.GRILLE,0.057)
	var head := p+Vector3(0,0.817,0.134)
	m.box(head,Vector3(1.032,0.241,0.25),FACE,Parts.PAINT,0.032)
	m.box(head+Vector3.BACK*0.119,Vector3(0.906,0.15,0.056),INK,Parts.PAINT,0.011)
	_legend(m,head+Vector3.BACK*0.149,"DC",0.071,SKIN)
	var board := p+Vector3(0,-0.312,0.169)
	m.box(board,Vector3(1.029,1.206,0.308),Color("566270"),Parts.PAINT,0.048)
	m.box(board+Vector3.BACK*0.15,Vector3(0.904,1.097,0.047),INK,Parts.RUBBER,0.037)
	for side: float in [-1.0,1.0]:
		var tab := head+Vector3(0.31*side,0,0.151)
		_decal(m,tab,0.227,0.036,Color("b87937") if side < 0 else Color("57808b"))
		var clamp_pos := p+Vector3(side*0.368,0.494,0.236)
		m.box(clamp_pos-Vector3.BACK*0.072,Vector3(0.253,0.062,0.22),INK,Parts.RUBBER,0)
		m.box(clamp_pos+Vector3.BACK*0.049,Vector3(0.227,0.031,0.019),EDGE,Parts.STEEL,0)
		for j in 3:
			var tint := Color("9d4b2a") if side < 0 else Color("456580")
			var origin := p+Vector3(side*(0.206+0.067*j),0.299,0.167)
			var lead := PackedVector3Array()
			for k in 13:
				var u := float(k)/12.0
				var bow := sin(PI*u)
				lead.append(origin+Vector3(side*0.095*bow*bow,0.405*u,0.076*bow))
			_hose(m,lead,0.024,Vector3.BACK,Color(INK if j==1 else tint,Parts.RUBBER))
			for end: Vector3 in [lead[0],lead[-1]]:
				m.pipe(end-Vector3.UP*0.028,end+Vector3.UP*0.028,0.032,EDGE,Parts.STEEL,8)
	# Removable banks of ceramic breakers. A steel loop sits proud of
	# the reset toggles so a passing sleeve cannot catch them.
	for row in 3:
		var bank := board+Vector3(0,0.366-row*0.245,0.174)
		m.box(bank,Vector3(0.821,0.219,0.072),FACE,Parts.STEEL,0.013)
		_legend(m,bank+Vector3(-0.348,0,0.038),"0%d" % (row+1),0.04,SKIN)
		for j in 6:
			var fuse := bank+Vector3(-0.236+0.102*j,0,0.058)
			var open := row==2 and j>2
			m.box(fuse,Vector3(0.094,0.148,0.061),Color("b4b2a3"),Parts.PAINT,0)
			m.box(fuse+Vector3(0,0.043,0.034),Vector3(0.062,0.018,0.014),INK if open else Color("3f745e"),Parts.PAINT,0)
			m.box(fuse+Vector3(0,-0.039 if open else -0.008,0.045),Vector3(0.067,0.047,0.053),INK,Parts.RUBBER,0)
		m.box(bank+Vector3(0.354,0,0.04),Vector3(0.029,0.047,0.016),COOL if row<2 else WARM,Parts.LIGHT,0)
		var rail := bank+Vector3(0,-0.092,0.156)
		m.pipe(rail-Vector3.RIGHT*0.379,rail+Vector3.RIGHT*0.379,0.012,EDGE,Parts.STEEL,8)
		for side: float in [-1.0,1.0]:
			var post := rail+Vector3.RIGHT*side*0.379
			m.pipe(post-Vector3.BACK*0.122,post+Vector3.BACK*0.012,0.016,EDGE,Parts.STEEL,8,true)
	var lock := board+Vector3(0,-0.386,0.187)
	m.box(lock,Vector3(0.817,0.19,0.069),FACE,Parts.PAINT,0.019)
	_tag(m,lock+Vector3(-0.251,0,0.036),"DC")
	m.box(lock+Vector3(0.121,0,0.041),Vector3(0.419,0.111,0.019),INK,Parts.RUBBER,0)
	for side: float in [-1.0,1.0]:
		m.box(lock+Vector3(0.121+0.149*side,0,0.084),Vector3(0.042,0.056,0.081),EDGE,Parts.STEEL,0)
	m.pipe(lock+Vector3(-0.066,0,0.119),lock+Vector3(0.308,0,0.119),0.027,WARM,Parts.TRIM,12,true)


static func _exchanger(m: Parts, at: Vector3) -> void:
	var mid := at + Vector3(0,1.41,0.28)
	m.box(mid,Vector3(1.04,1.89,0.236),INK,Parts.GRILLE,0.04)
	for row in 21:
		var pos := mid + Vector3(0,0.074*(row-10),0.127)
		m.box(pos,Vector3(0.958,0.026,0.106),EDGE,Parts.STEEL,0,Basis(Vector3.RIGHT,0.46))
	for side: float in [-1.0,1.0]:
		m.box(mid+Vector3(0.309*side,0,0.192),Vector3(0.065,1.704,0.07),FACE,Parts.PAINT,0.01)
		var base := mid + Vector3(0,0.84*side,0.161)
		m.pipe(base-Vector3.RIGHT*0.518,base+Vector3.RIGHT*0.518,0.063,EDGE,Parts.STEEL,14)
		for x: float in [-0.428,-0.106,0.106,0.428]:
			var p := base+Vector3.RIGHT*x
			m.pipe(p-Vector3.RIGHT*0.022,p+Vector3.RIGHT*0.022,0.079,INK,Parts.RUBBER,12)
		var path := PackedVector3Array()
		for j in 19:
			var u := float(j) / 18.0
			path.append(mid + Vector3(side*(0.415 - 0.27*sin(PI*u)),1.68*u-0.84,0.264+0.072*sin(PI*u)))
		_hose(m,path,0.031,Vector3.BACK,Color(Color("955030") if side < 0 else EDGE,Parts.PAINT))
		for j in [0,9,18]:
			m.box(path[j]-Vector3.BACK*0.069,Vector3(0.11,0.069,0.24),FACE,Parts.STEEL,0.014)
		for j in [1,16]:
			var middle := path[j].lerp(path[j+1],0.5)
			var span := (path[j+1]-path[j]).normalized()
			m.pipe(middle-span*0.048,middle+span*0.048,0.039,INK,Parts.RUBBER,12)
			m.pipe(middle-span*0.023,middle+span*0.023,0.042,EDGE,Parts.STEEL,12)
	# A local dial sits between the return loops, on the fin supports.
	var gauge := mid+Vector3(0,0.268,0.278)
	m.box(gauge-Vector3.BACK*0.081,Vector3(0.665,0.084,0.064),FACE,Parts.STEEL,0.009)
	m.pipe(gauge-Vector3.BACK*0.058,gauge+Vector3.BACK*0.011,0.11,INK,Parts.RUBBER,24,true)
	m.pipe(gauge,gauge+Vector3.BACK*0.019,0.099,EDGE,Parts.STEEL,24,true)
	m.pipe(gauge,gauge+Vector3.BACK*0.022,0.088,Color("ccc6af"),Parts.PAINT,24,true)
	for tick in 13:
		var axis := Basis(Vector3.BACK,(tick-6)*0.359)
		m.box(gauge+axis*Vector3(0,0.07,0.024),Vector3(0.006,0.019,0.002),WARM if tick < 3 else INK,Parts.PAINT,0,axis)
	var arm := Basis(Vector3.BACK,-0.354)
	m.box(gauge+arm*Vector3(0,0.019,0.028),Vector3(0.009,0.09,0.007),INK,Parts.PAINT,0,arm)
	m.pipe(gauge,gauge+Vector3.BACK*0.033,0.014,FACE,Parts.STEEL,10,true)


## Flush markings and paper tags lie on the front face. A quad avoids
## hidden back faces and the oversized bevel of a tiny solid part.
static func _decal(m: Parts, p: Vector3, w: float, h: float, ink: Color) -> void:
	var dx := Vector3.RIGHT * (w * 0.5)
	var dy := Vector3.UP * (h * 0.5)
	m.quad(p-dx-dy,p-dx+dy,p+dx+dy,p+dx-dy,Color(ink,Parts.PAINT),Vector3.BACK)


static func _tag(m: Parts, p: Vector3, label: String) -> void:
	_decal(m,p,0.198,0.079,Color("d4cbb4"))
	_legend(m,p+Vector3(-0.035,0.002,0.001),label,0.029,INK)
	var edge := p+Vector3(0.027,0,0.001)
	for line: float in [0.004,0.008,0.003,0.005,0.002,0.006,0.002]:
		_decal(m,edge+Vector3.RIGHT*line*0.5,line,0.047,INK)
		edge.x += line+0.004


# The medical satchel is soft-sided. Loft a stuffed front over a flat
# flange with a piping seam. Stop the pleats before the flat ID patch.
static func _satchel(m: Parts, p: Vector3) -> void:
	const SIDES := 32
	var canvas := Color("c5ad83")
	for j in 7:
		var rim := PackedVector3Array()
		var normals := PackedVector3Array()
		var depth: float = [-0.241,-0.085,-0.078,-0.067,-0.028,-0.003,0.0][j]
		var radius: float = [0.92,1.0,1.024,1.0,0.95,0.83,0.60][j]
		var tone := INK if j in [1,2] else canvas
		for k in SIDES+1:
			var a := k*TAU/SIDES
			var x := cos(a)
			var y := sin(a)
			var dx := signf(x)*pow(absf(x),0.42)
			var dy := signf(y)*pow(absf(y),0.42)
			var crease := (0.012*sin(9*a+depth*35.0)+0.006*cos(5*a)) if j in [3,4,5] else 0.0
			rim.append(p+Vector3(0.445*dx*radius,0.31*dy*radius,depth+crease))
			var n := Vector3(x*absf(x),y*absf(y),0.0).normalized()
			var fold := Vector3(-y,x,0)*0.17*cos(9*a+depth*35.0) if j in [3,4,5] else Vector3.ZERO
			normals.append((n.lerp(Vector3.BACK,smoothstep(2,6,j))+fold).normalized())
		m.row(rim,normals,Color(tone,Parts.RUBBER),j/7.0,j==0)
		if j == 6:
			for i in range(0,SIDES,2):
				m.quad(p,rim[i],rim[i+1],rim[i+2],Color(canvas,Parts.RUBBER),Vector3.BACK)
	var patch := p+Vector3.BACK*0.003
	m.box(patch,Vector3(0.255,0.255,0.014),Color("196a5c"),Parts.RUBBER,0.027)
	_decal(m,patch+Vector3.BACK*0.009,0.177,0.054,Color.WHITE)
	_decal(m,patch+Vector3.BACK*0.010,0.054,0.177,Color.WHITE)
	# The folded extraction loop and two rings lie flat against the bag.
	var loop := p+Vector3(0,0.182,0.023)
	m.box(loop,Vector3(0.245,0.032,0.028),INK,Parts.RUBBER,0.007)
	_legend(m,p+Vector3(0,-0.17,0.011),"MED",0.048,INK)
	for side: float in [-1.0,1.0]:
		var hook := loop+Vector3.RIGHT*side*0.111
		m.box(hook-Vector3.BACK*0.026,Vector3(0.037,0.046,0.066),INK,Parts.RUBBER,0)
		m.box(hook+Vector3.BACK*0.011,Vector3(0.021,0.047,0.01),EDGE,Parts.STEEL,0)
		var band := p+Vector3(side*0.298,0,0.008)
		m.box(band,Vector3(0.056,0.678,0.016),Color("413c32"),Parts.RUBBER,0)
		_decal(m,band+Vector3(side*0.019,0,0.009),0.004,0.657,Color("9d8f74"))
		var buckle := band+Vector3(0,-0.153,0.016)
		m.box(buckle,Vector3(0.078,0.098,0.034),INK,Parts.RUBBER,0.008)
		m.box(buckle+Vector3.BACK*0.018,Vector3(0.046,0.046,0.013),WARM,Parts.TRIM,0)
		for y: float in [-0.332,0.332]:
			m.box(band+Vector3(0,y,-0.071),Vector3(0.056,0.016,0.154),INK,Parts.RUBBER,0)


static func _rescue(m: Parts, at: Vector3) -> void:
	m.box(at+Vector3(0,1.34,0.195),Vector3(1.097,1.955,0.144),SEAL,Parts.GRILLE,0.031)
	for y: float in [0.45,1.32,2.09]:
		m.box(at+Vector3(0,y,0.313),Vector3(1.045,0.09,0.219),FACE,Parts.STEEL,0.009)
	_satchel(m,at+Vector3(0,1.705,0.47))
	var lamp := at+Vector3(0,2.091,0.427)
	m.box(lamp,Vector3(0.644,0.068,0.036),INK,Parts.STEEL,0.009)
	m.box(lamp+Vector3.BACK*0.02,Vector3(0.449,0.017,0.009),Color("a7decf"),Parts.LIGHT,0)
	# Cinches and a cradle retain a folded casualty carrier in free fall.
	var roll := at+Vector3(0,0.959,0.377)
	m.pipe(roll-Vector3.RIGHT*0.463,roll+Vector3.RIGHT*0.463,0.146,Color("a77548"),Parts.RUBBER,16,true)
	m.box(roll+Vector3(0,-0.057,0.136),Vector3(0.901,0.018,0.011),Color("5c3d26"),Parts.RUBBER,0)
	for side: float in [-1.0,1.0]:
		var cap := roll+Vector3.RIGHT*0.463*side
		m.pipe(cap-Vector3.RIGHT*side*0.024,cap+Vector3.RIGHT*side*0.007,0.147,INK,Parts.RUBBER,16,true)
		m.pipe(cap,cap+Vector3.RIGHT*side*0.012,0.091,FACE,Parts.PAINT,16,true)
		var end := roll+Vector3.RIGHT*side*0.26
		m.pipe(end-Vector3.RIGHT*0.036,end+Vector3.RIGHT*0.036,0.152,INK,Parts.RUBBER,16)
		m.box(end+Vector3.BACK*0.151,Vector3(0.098,0.049,0.02),EDGE,Parts.STEEL,0)
		var rail := at+Vector3(0.419*side,0.84,0.355)
		m.pipe(rail-Vector3.UP*0.329,rail+Vector3.UP*0.329,0.027,EDGE)
		m.pipe(rail-Vector3.UP*0.289,rail-Vector3.UP*0.18,0.032,INK,Parts.RUBBER)
		m.box(rail+Vector3(0,-0.059,0.027),Vector3(0.097,0.063,0.218),FACE,Parts.PAINT,0.014)
	m.box(at+Vector3(0,0.619,0.319),Vector3(0.684,0.221,0.122),EDGE,Parts.PAINT,0.018)
	_tag(m,at+Vector3(-0.131,0.623,0.382),"EVA2")
	m.box(at+Vector3(0.171,0.61,0.392),Vector3(0.163,0.071,0.032),INK,Parts.RUBBER,0.009)


## A spring clip holds the seal inspection record on alternate hatches.
## Stand the bottom edge away from the metal, clear of the throw rod.
static func _inspection_card(m: Parts, base: Vector3) -> void:
	var tilt := Basis(Vector3.RIGHT,-0.113)*Basis(Vector3.BACK,0.084)
	var pad := base+Vector3.BACK*0.021
	m.box(pad,Vector3(0.159,0.21,0.011),FACE,Parts.PAINT,0.007,tilt)
	m.box(pad+tilt.z*0.006,Vector3(0.143,0.197,0.003),Color("dcc89e"),Parts.PAINT,0,tilt)
	_legend(m,pad+tilt*Vector3(0,0.052,0.008),"SEAL",0.026,INK,tilt)
	for j in 5:
		var row := pad+tilt*Vector3(-0.048,0.015-j*0.022,0.008)
		m.box(row,Vector3(0.012,0.012,0.0006),INK if j < 3 else EDGE,Parts.PAINT,0,tilt)
		m.box(row+tilt.x*0.057,Vector3(0.077 if j%2 else 0.089,0.004,0.0006),INK,Parts.PAINT,0,tilt)
	var clamp_at := base+Vector3(0,0.087,0.011)
	m.box(clamp_at,Vector3(0.087,0.028,0.026),INK,Parts.RUBBER,0)
	m.pipe(clamp_at+Vector3(-0.051,0,0.015),clamp_at+Vector3(0.051,0,0.015),0.01,EDGE,Parts.STEEL,8,true)


static func _service(m: Parts, base: Vector3) -> void:
	m.box(base+Vector3(0,1.757,0.166),Vector3(1.101,1.095,0.154),INK,Parts.RUBBER,0.027)
	for side: float in [-1.0,1.0]:
		var at := base+Vector3(side*0.267,1.75,0.204)
		m.box(at, Vector3(0.525,1.04,0.221), SKIN, Parts.PAINT, 0.047)
		_legend(m,at+Vector3(0.029*side,0.112,0.114),"03" if side < 0 else "04",0.084,FACE)
		var slot := at + Vector3(0.028*side,-0.038,0.115)
		m.box(slot,Vector3(0.218,0.099,0.012),FACE,Parts.STEEL,0.009)
		_tag(m,slot+Vector3.BACK*0.007,"KIT" if side < 0 else "AIR")
		m.box(at+Vector3(0.04*side,-0.322,0.114),Vector3(0.294,0.109,0.012),FACE,Parts.GRILLE,0)
		m.box(at+Vector3(0,0.313,0.112),Vector3(0.517,0.119,0.005),WARM,Parts.TRIM,0)
		m.box(at+Vector3(-side*0.18,-0.06,0.121),Vector3(0.074,0.31,0.018),INK,Parts.RUBBER)
		var pull := at+Vector3(-side*0.18,-0.06,0.19)
		m.pipe(pull-Vector3.UP*0.103,pull+Vector3.UP*0.103,0.016,EDGE,Parts.STEEL,10)
		for dy: float in [-0.105,0.105]:
			var foot := pull+Vector3.UP*dy
			m.pipe(foot-Vector3.BACK*0.067,foot+Vector3.BACK*0.018,0.024,FACE,Parts.STEEL,10,true)
			m.pipe(foot+Vector3.BACK*0.017,foot+Vector3.BACK*0.023,0.011,EDGE,Parts.STEEL,6,true)
		for y: float in [-0.31,0.29]:
			var hinge := at+Vector3(side*0.243,y,0.105)
			m.pipe(hinge-Vector3.UP*0.066,hinge+Vector3.UP*0.066,0.019,FACE,Parts.STEEL,8)
	for j in 3:
		var p := base+Vector3(0,0.518+0.28*j,0.183)
		_drawer(m,p)
		if j == 1:
			continue
		var lid := p+Vector3(0,0,0.092)
		m.box(lid,Vector3(0.828,0.18,0.027),Color("586573") if j else FACE,Parts.PAINT,0.019)
		_tag(m,lid+Vector3(-0.238,0,0.015),"KIT" if j else "SEAL")
		for side: float in [-1.0,1.0]:
			var latch := lid+Vector3(0.178+0.093*side,0,0.017)
			m.box(latch,Vector3(0.13,0.084,0.018),INK,Parts.RUBBER,0.009)
			m.box(latch+Vector3.BACK*0.011,Vector3(0.087,0.021,0.015),EDGE,Parts.STEEL,0)


static func _drawer(m: Parts, p: Vector3) -> void:
	m.box(p,Vector3(1.076,0.27,0.148),FACE,Parts.PAINT,0.035)
	m.box(p+Vector3.BACK*0.079,Vector3(0.86,0.193,0.019),INK,Parts.GRILLE,0)
	for side: float in [-1.0,1.0]:
		var grip := p+Vector3(side*0.472,0,0.119)
		m.pipe(grip-Vector3.UP*0.08,grip+Vector3.UP*0.08,0.018,EDGE)
		for dy: float in [-0.08,0.08]:
			m.box(grip+Vector3(0,dy,-0.022),Vector3(0.051,0.057,0.083),INK,Parts.RUBBER,0)


## Sealed equipment cases retained by webbing against acceleration.
static func _case(m: Parts, center: Vector3, eva: bool) -> void:
	m.box(center, Vector3(1.081,0.501,0.329), INK, Parts.RUBBER, 0.043)
	var shell := Color("b57335") if eva else Color("425265")
	m.box(center + Vector3.BACK*0.159, Vector3(0.992,0.413,0.106), shell, Parts.PAINT, 0.058)
	_tag(m,center+Vector3(-0.113,0.114,0.214),"EVA" if eva else "KIT")
	for side: float in [-1.0,1.0]:
		# Moulded stiffeners and a tension buckle. Return both
		# ends of the webbing to the rubber shell.
		for rib in 2:
			var fin := center+Vector3(side*(0.377+rib*0.057),0,0.216)
			m.box(fin,Vector3(0.034,0.284,0.022),shell,Parts.PAINT,0.009)
		var strap := center + Vector3(side*0.303,0,0.217)
		m.box(strap, Vector3(0.061,0.516,0.012), INK, Parts.RUBBER, 0)
		for edge: float in [-1.0,1.0]:
			m.box(strap+Vector3(0,edge*0.251,-0.034),Vector3(0.061,0.012,0.079),INK,Parts.RUBBER,0)
		var buckle := strap+Vector3(0,-0.031-0.051*side,0.014)
		m.box(buckle,Vector3(0.084,0.097,0.028),EDGE,Parts.STEEL,0.005)
		m.box(buckle+Vector3.BACK*0.014,Vector3(0.062,0.057,0.021),INK,Parts.RUBBER,0)
		m.box(buckle+Vector3.BACK*0.027,Vector3(0.069,0.021,0.012),FACE,Parts.STEEL,0)
	m.box(center+Vector3.BACK*0.215, Vector3(0.212,0.092,0.021), INK, Parts.RUBBER)
	m.box(center+Vector3.BACK*0.23, Vector3(0.179,0.025,0.023), EDGE, Parts.STEEL)


## Four turns of a suit umbilical between two retaining clips. Both
## ends plug into the stowage block in the middle, behind the catches.
static func _umbilical(m: Parts, p: Vector3) -> void:
	m.box(p-Vector3.BACK*0.038,Vector3(1.075,0.498,0.204),SEAL,Parts.GRILLE,0.046)
	m.box(p+Vector3.BACK*0.11,Vector3(0.468,0.141,0.132),FACE,Parts.PAINT,0.026)
	var path := PackedVector3Array([p+Vector3(-0.147,0,0.178),
		p+Vector3(-0.217,0,0.181), p+Vector3(-0.299,0.009,0.166),
		p+Vector3(-0.337,0.042,0.127), p+Vector3(-0.336,0.088,0.105)])
	# The turns lie one behind the other. Keep the bend radius at
	# the ends large enough for the cable to pass through the guides.
	for i in range(-5,126):
		var a := i*TAU/30.0
		var x := sin(a)
		var y := cos(a)
		var turn := i/30.0
		var z := 0.108+0.043*turn
		var span := 0.421-0.011*turn+0.006*sin(turn*4.0)
		path.append(p+Vector3(span*x,0.172*y*(1.0+0.40*x*x),z))
	path.append_array(PackedVector3Array([p+Vector3(0.352,0.072,0.278),
		p+Vector3(0.332,0.017,0.253), p+Vector3(0.276,0,0.229),
		p+Vector3(0.209,0,0.221), p+Vector3(0.147,0,0.221)]))
	_hose(m,path,0.021,Vector3.BACK,Color(Color("607d9a"),Parts.RUBBER))
	for side: float in [-1.0,1.0]:
		var plug := p+Vector3(0,0,0.221 if side > 0 else 0.178)
		var along := Vector3.RIGHT*side
		m.pipe(plug+along*0.081,plug+along*0.203,0.052,INK,Parts.STEEL,10,true)
		m.pipe(plug+along*0.104,plug+along*0.157,0.054,EDGE,Parts.STEEL)
		m.pipe(plug+along*0.182,plug+along*0.193,0.054,WARM,Parts.TRIM)
		for upper: float in [-1.0,1.0]:
			var clip := p+Vector3(side*0.202,upper*0.172,0.305)
			m.box(clip,Vector3(0.063,0.083,0.017),INK,Parts.RUBBER,0.008)
			m.box(clip+Vector3.BACK*0.011,Vector3(0.054,0.022,0.012),EDGE,Parts.STEEL,0)
			m.box(clip+Vector3(0,upper*0.042,-0.124),Vector3(0.063,0.012,0.256),INK,Parts.RUBBER,0)
	_legend(m,p+Vector3.BACK*0.178,"AIR",0.046,SKIN)


## Vertical services stay inside the jamb. Cover the penetrations beside
## hatches, but leave the power lines and clamp saddles visible at the racks.
static func _riser(m: Parts, at: Vector3, mode: int, holds_lamp := false) -> void:
	if mode in [1,2]:
		m.box(at+Vector3(0,1.39,0.242),Vector3(0.116,2.42,0.345),INK,Parts.PAINT,0.021)
		for y: float in [0.66,1.566,2.244]:
			var p := at+Vector3(0,y,0.419)
			m.box(p,Vector3(0.093,0.349,0.034),FACE,Parts.STEEL,0.023)
			m.box(p+Vector3.BACK*0.019,Vector3(0.049,0.169,0.013),INK,Parts.RUBBER,0)
			for side: float in [-1.0,1.0]:
				var stud := p+Vector3.UP*side*0.123
				m.pipe(stud,stud+Vector3.BACK*0.024,0.019,EDGE,Parts.STEEL,6,true)
		return
	if mode in [3,5]:
		var frame := at+Vector3(0,1.371,0.214)
		m.box(frame,Vector3(0.142,2.364,0.244),FACE,Parts.PAINT,0.027)
		if holds_lamp:
			_inspection_lamp(m)
			return
		# Insulated grab handle on standoffs, in reach of the bins.
		var center := frame+Vector3(0,-0.048,0.249)
		m.pipe(center-Vector3.UP*0.492,center+Vector3.UP*0.492,0.024,EDGE)
		m.pipe(center-Vector3.UP*0.311,center+Vector3.UP*0.311,0.028,Color("c5994e"),Parts.RUBBER)
		for side: float in [-1.0,1.0]:
			var foot := center+Vector3.UP*side*0.48
			m.box(foot-Vector3.BACK*0.056,Vector3(0.097,0.084,0.181),INK,Parts.RUBBER,0.013)
			m.pipe(foot+Vector3.BACK*0.029,foot+Vector3.BACK*0.041,0.019,EDGE,Parts.STEEL,6,true)
		return
	for j in 3:
		var a := at+Vector3(0,0.18,0.17+j*0.105)
		m.pipe(a,a+Vector3.UP*2.36,0.045 if j else 0.061,EDGE if j else INK)
	for j in 5:
		var saddle := at+Vector3(0,0.44+j*0.453,0.255)
		m.box(saddle,Vector3(0.132,0.053,0.431),FACE,Parts.PAINT,0)
		m.box(saddle+Vector3.BACK*0.217,Vector3(0.087,0.027,0.012),EDGE,Parts.STEEL,0)


static func _jambs(m: Parts, x: float, mode: int) -> void:
	var back := -3.43
	for side: float in [-1.0,1.0]:
		if (mode == 0 and side > 0 and x < WALL_BAYS*BAY_WIDTH) or (mode == 1 and side < 0):
			continue
		var jamb := Vector3(x+side*0.614,1.43,back+0.205)
		if mode in [3,5]:
			m.box(jamb,Vector3(0.105,2.05,0.257),INK,Parts.RUBBER,0)
		else:
			m.box(jamb,Vector3(0.096,2.05,0.172),EDGE,Parts.PAINT,0.034)
			m.box(jamb+Vector3(0,0.04,0.086),Vector3(0.064,1.19,0.008),INK,Parts.GRILLE,0)
			m.box(jamb+Vector3(0,0.797,0.096),Vector3(0.064,0.197,0.025),WARM,Parts.TRIM,0)


## The lower equipment locker in the machinery space is a removable
## tool roll. The tools sit in shaped pockets behind two transverse straps.
static func _tool_roll(m: Parts, at: Vector3) -> void:
	var canvas := Color("cb9051")
	var tape := Color("615042")
	var body := at+Vector3(0,0.804,0.27)
	m.box(body-Vector3.BACK*0.076,Vector3(1.111,0.812,0.182),INK,Parts.PAINT,0.029)
	m.box(body,Vector3(0.984,0.745,0.112),canvas,WEBBING,0.061)
	m.box(body+Vector3(0,0.358,0.094),Vector3(0.464,0.014,0.014),Color("cdbb9a"),Parts.LIGHT,0)
	# The top rail captures the bag's folded lip. Spring clips grip the
	# lamp and two screwdrivers, with their working ends in the pockets.
	m.pipe(body+Vector3(-0.534,0.325,0.074),body+Vector3(0.534,0.325,0.074),0.021,EDGE)
	for side: float in [-1.0,1.0]:
		m.box(body+Vector3(side*0.503,0.326,0.036),Vector3(0.067,0.094,0.148),FACE,Parts.PAINT,0.014)
		m.box(body+Vector3(side*0.355,0.304,0.081),Vector3(0.089,0.121,0.039),tape,WEBBING,0.008)
	for i in 4:
		var mid := body+Vector3(-0.327+0.217*i,0,0.114)
		if i==0:
			m.pipe(mid-Vector3.UP*0.16,mid+Vector3.UP*0.176,0.062,INK,Parts.RUBBER,14)
			m.pipe(mid+Vector3.UP*0.134,mid+Vector3.UP*0.196,0.079,EDGE,Parts.STEEL,16,true)
			m.pipe(mid+Vector3.UP*0.169,mid+Vector3.UP*0.224,0.084,INK,Parts.RUBBER,16,true)
			m.pipe(mid+Vector3.UP*0.222,mid+Vector3.UP*0.228,0.069,SKIN,Parts.STEEL,16,true)
			m.box(mid+Vector3(0,0.099,0.063),Vector3(0.027,0.041,0.013),WARM,Parts.TRIM)
		elif i < 3:
			var axis := Vector3(0.087 if i == 1 else -0.041,1,0).normalized()
			var top := mid+axis*(0.245 if i==1 else 0.194)
			m.pipe(mid-axis*0.126,mid+axis*0.10,0.019,EDGE)
			m.pipe(mid+axis*0.064,top,0.041,INK,Parts.RUBBER,12,true)
			m.pipe(top-axis*0.105,top-axis*0.024,0.044,WARM if i==1 else EDGE,Parts.PAINT,12)
			m.pipe(mid+axis*0.043,mid+axis*0.074,0.049,FACE,Parts.STEEL,12,true)
		else:
			# Folds of a pair of short inspection cards under the flap.
			for k in 3:
				m.box(mid+Vector3(0,0.096-k*0.022,0.023*k),Vector3(0.159,0.251,0.029),
					SKIN if k!=1 else WARM,Parts.PAINT,0.013,Basis(Vector3.BACK,0.062*k))
			_tag(m,mid+Vector3(-0.02,0.136,0.063),"LOG")
		m.box(mid+Vector3(0,0.055,0.044),Vector3(0.162,0.048,0.078),tape,WEBBING,0.016)
		# Gather each pocket toward a stitched seam and sag the lip.
		for row in 5:
			var points := PackedVector3Array()
			var normals := PackedVector3Array()
			var t := row*0.25
			for j in 11:
				var u := j/10.0
				var bow := sin(PI*u)
				var v := -0.309+0.326*t-0.022*bow*t
				var seam := 0.008*sin(4*PI*u+i)*sin(t*PI)
				points.append(mid+Vector3(0.219*(u-0.5),v,-0.043+bow*(0.103+0.035*t)+seam))
				normals.append(Vector3(-1.43*cos(PI*u),-0.15,1.0).normalized())
			m.row(points,normals,Color(Color("e3bc7a") if row==4 else canvas,WEBBING),t,row==0)
	for j in 2:
		var strap := body+Vector3(0,-0.224+0.148*j,0.209)
		m.box(strap,Vector3(0.923,0.044,0.014),tape,WEBBING,0.006)
		for side: float in [-1.0,1.0]:
			var anchor := strap+Vector3.RIGHT*side*0.461
			m.box(anchor-Vector3.BACK*0.096,Vector3(0.017,0.044,0.207),tape,WEBBING,0)
			m.box(anchor,Vector3(0.071,0.059,0.036),EDGE,Parts.STEEL,0.009)
			m.box(anchor+Vector3.BACK*0.019,Vector3(0.038,0.032,0.011),INK,Parts.RUBBER,0)
	# The retaining line returns to the panel at its lower edge.
	var cable := PackedVector3Array()
	for j in 19:
		var t := j/18.0
		cable.append(body+Vector3(-0.399-0.133*sin(PI*t),0.15-0.421*t-0.132*sin(PI*t),0.138+0.113*sin(PI*t)))
	_hose(m,cable,0.01,Vector3.BACK,Color(INK,Parts.RUBBER))
	m.box(cable[-1]-Vector3.BACK*0.041,Vector3(0.104,0.063,0.228),FACE,Parts.STEEL,0.009)


## A hinged toe step below the exchanger stays within the footprint of
## the pump rack. Struts take the load, with an open gap behind the lip.
static func _step(m: Parts, x: float) -> void:
	var step := Vector3(x,0.183,-2.832)
	for side: float in [-1.0,1.0]:
		var hinge := step+Vector3(0.458*side,0,-0.137)
		m.box(hinge,Vector3(0.116,0.229,0.22),INK,Parts.PAINT,0.029)
		m.pipe(hinge-Vector3.UP*0.099,hinge+Vector3(0,0,0.195),0.024,EDGE)
		m.pipe(hinge-Vector3.BACK*0.043,hinge+Vector3.BACK*0.217,0.029,FACE,Parts.STEEL,8,true)
		m.box(hinge+Vector3(0,0.011,0.204),Vector3(0.093,0.077,0.053),EDGE,Parts.PAINT,0.009)
	for j in 4:
		var bar := step+Vector3(0,0.032,0.046*(j-1.5))
		m.box(bar,Vector3(0.93,0.037,0.035),EDGE,Parts.STEEL,0)
	m.box(step+Vector3(0,0.009,0.096),Vector3(0.923,0.073,0.039),FACE,Parts.PAINT,0.008)
	m.box(step+Vector3(0,0.01,0.117),Vector3(0.701,0.047,0.004),WARM,Parts.HAZARD,0)


## Bridge reference cards in a sprung pocket under the outboard desk.
## Tilted covers sit behind the foot rail and leave the key bank clear.
static func _log_pocket(m: Parts, x: float) -> void:
	var base := Vector3(x+0.194,0.619,-3.009)
	m.box(base,Vector3(0.681,0.171,0.218),INK,Parts.RUBBER,0.025)
	for i in 4:
		var pos := base+Vector3((i-1.5)*0.149,0.062+0.017*(i%3),0.033)
		var angle := Basis(Vector3.BACK,0.048 if i%2 else -0.033)
		m.box(pos,Vector3(0.141,0.294,0.107),Color("cec5a8") if i%2 else Color("526676"),Parts.PAINT,0.011,angle)
		m.box(pos+angle*Vector3(0,0.133,0.054),Vector3(0.141,0.025,0.009),
			Color("be8042") if i<2 else Color("5a9098"),Parts.PAINT,0,angle)
		_legend(m,pos+angle*Vector3(0,0.081,0.055),"0%d" % (i+1),0.041,INK,angle)
	m.box(base+Vector3(0,0.057,0.117),Vector3(0.686,0.049,0.028),FACE,Parts.STEEL,0.004)
	_tag(m,base+Vector3(0,-0.024,0.11),"LOG")


## Open handholds over the work face, away from the central walking
## route. The grips stop at the hangers and clear the downward lamps.
static func _overhead(m: Parts, x: float, service: bool) -> void:
	var center := Vector3(x,2.449,-2.179)
	var length := 0.62 if service else 0.478
	var path := PackedVector3Array()
	for side: float in [-1.0,1.0]:
		var anchor := center+Vector3(length*side,0.272,0)
		m.box(anchor,Vector3(0.156,0.224,0.148),FACE,Parts.PAINT,0.018)
		m.box(anchor-Vector3.UP*0.118,Vector3(0.091,0.067,0.096),INK,Parts.RUBBER,0.016)
		m.pipe(anchor+Vector3.BACK*0.063,anchor+Vector3.BACK*0.081,0.029,EDGE,Parts.STEEL,6,true)
		if side<0:
			path.append(anchor-Vector3.UP*0.111)
		for j in 8:
			var a := PI*0.5*(j/7.0 if side>0 else 1.0-j/7.0)
			path.append(center+Vector3(side*(length-0.087+0.087*sin(a)),0.087*(1-cos(a)),0))
		if side>0:
			path.append(anchor-Vector3.UP*0.111)
	_hose(m,path,0.021,Vector3.BACK,Color(EDGE,Parts.STEEL))
	m.pipe(center-Vector3.RIGHT*(length-0.131),center+Vector3.RIGHT*(length-0.131),0.028,
		Color("c18a4a") if service else Color("507587"),Parts.RUBBER,12,true)
	for side: float in [-1.0,1.0]:
		var end := center+Vector3.RIGHT*side*(length-0.146)
		m.pipe(end-Vector3.RIGHT*0.013,end+Vector3.RIGHT*0.013,0.032,INK,Parts.RUBBER,10,true)


## Open the two inner jambs for the bridge desk. Only the service and
## machinery compartments need the separate vertical frames and EVA bin.
static func _service_bay(m: Parts, index: int, plant := false) -> void:
	var x := index * BAY_WIDTH
	var back := -3.43
	var mode := posmod(index,WALL_BAYS)
	_jambs(m,x,mode)
	if mode != 1:
		_riser(m,Vector3(x+0.751,0,back),mode,plant and index == -1)
	if mode == 5 and not plant:
		_case(m,Vector3(x,1.995,back+0.236),true)
		_drawer(m,Vector3(x,0.518,back+0.183))
		# Deep pull-out bin below the strapped cases. A lip and twin
		# recessed latches retain it in any direction of acceleration.
		var bin := Vector3(x,0.94,back+0.25)
		m.box(bin,Vector3(1.062,0.541,0.232),FACE,Parts.PAINT,0.043)
		m.box(bin+Vector3.BACK*0.108,Vector3(0.977,0.459,0.061),INK,Parts.RUBBER,0.032)
		m.box(bin+Vector3.BACK*0.14,Vector3(0.942,0.425,0.033),EDGE,Parts.PAINT,0.029)
		_legend(m,bin+Vector3(0,0.042,0.159),"EVA",0.079,INK)
		var pull := bin+Vector3(0,-0.083,0.16)
		m.box(pull,Vector3(0.446,0.109,0.018),INK,Parts.RUBBER,0.017)
		m.pipe(pull+Vector3(-0.17,0,0.063),pull+Vector3(0.17,0,0.063),0.016,EDGE)
		for side: float in [-1.0,1.0]:
			var foot := pull+Vector3.RIGHT*side*0.17
			m.pipe(foot,foot+Vector3.BACK*0.065,0.021,FACE,Parts.STEEL,10,true)
			var latch := bin+Vector3(0.34*side,0.101,0.166)
			m.box(latch,Vector3(0.156,0.113,0.027),INK,Parts.RUBBER,0.012)
			m.box(latch+Vector3.BACK*0.016,Vector3(0.104,0.052,0.036),FACE,Parts.STEEL,0.008)
			m.box(latch+Vector3.BACK*0.036,Vector3(0.065,0.012,0.006),WARM,Parts.TRIM,0)


## Deep frames carry a hoist rail across the equipment row. The columns
## stay behind the cabinet fronts. Only the knees project into the aisle.
static func _frame(m: Parts, x: float) -> void:
	var foot := Vector3(x,0,-2.884)
	m.box(foot+Vector3.UP*1.31,Vector3(0.135,2.62,0.292),FACE,Parts.PAINT,0.019)
	m.box(foot+Vector3.UP*0.081,Vector3(0.224,0.157,0.345),INK,Parts.RUBBER,0.021)
	m.box(foot+Vector3(0,0.143,0.091),Vector3(0.218,0.055,0.168),EDGE,Parts.STEEL,0.009)
	m.box(foot+Vector3(0,1.264,0.145),Vector3(0.102,1.909,0.021),INK,Parts.RUBBER,0.012)
	for h: float in [0.389,1.936]:
		var shoe := foot+Vector3(0,h,0.13)
		m.box(shoe,Vector3(0.162,0.157,0.059),EDGE,Parts.STEEL,0.013)
		m.pipe(shoe,shoe+Vector3.BACK*0.043,0.037,FACE,Parts.STEEL,6,true)
	m.box(foot+Vector3(0,1.203,0.156),Vector3(0.041,1.039,0.006),Color("bb864c"),Parts.PAINT,0)
	var girder := Vector3(x,2.603,1.42)
	m.box(girder,Vector3(0.041,0.199,8.55),FACE,Parts.PAINT,0)
	m.box(girder-Vector3.UP*0.092,Vector3(0.181,0.038,8.55),EDGE,Parts.STEEL,0.009)
	var knee := foot+Vector3(0,2.465,0.538)
	var tilt := Basis(Vector3.RIGHT,-0.259)
	m.box(knee,Vector3(0.141,0.139,1.085),FACE,Parts.PAINT,0.018,tilt)
	m.box(knee-tilt.y*0.063,Vector3(0.152,0.036,1.101),EDGE,Parts.STEEL,0,tilt)
	m.box(foot+Vector3(0,2.281,0.11),Vector3(0.215,0.261,0.187),INK,Parts.PAINT,0.026)
	for z: float in [-1.09,0.071,1.351,2.631,3.911,5.191]:
		m.box(Vector3(x,2.582,z),Vector3(0.132,0.129,0.078),INK,Parts.RUBBER,0)
	var joint := Vector3(x,2.504,-1.09)
	m.box(joint,Vector3(0.332,0.071,0.322),INK,Parts.PAINT,0.009)
	for side: float in [-1.0,1.0]:
		var pin := joint+Vector3(0.117*side,0,0.157)
		m.pipe(pin,pin+Vector3.BACK*0.026,0.022,EDGE,Parts.STEEL,6,true)


## A slotted extrusion with a captive carriage. The take-up drum and
## stowed lifting eye sit under the wheels, above the clear headroom.
static func _hoist(m: Parts, index: int) -> void:
	var p := Vector3(index*BAY_WIDTH,2.424,-1.09)
	m.box(p,Vector3(1.6,0.105,0.142),INK,Parts.PAINT,0)
	m.box(p+Vector3.UP*0.052,Vector3(1.6,0.023,0.217),FACE,Parts.PAINT,0)
	m.box(p-Vector3.UP*0.051,Vector3(1.6,0.022,0.192),EDGE,Parts.STEEL,0)
	m.pipe(p+Vector3(-0.8,0.029,0.087),p+Vector3(0.8,0.029,0.087),0.011,Color("965633"),Parts.RUBBER,6)
	for side: float in [-1.0,1.0]:
		m.box(p+Vector3(side*0.521,0.031,0.079),Vector3(0.042,0.049,0.067),FACE,Parts.STEEL,0.005)
	if posmod(index,WALL_BAYS) != 5:
		return
	var drum := p-Vector3.UP*0.169
	var ochre := Color("c88a3e")
	m.pipe(drum-Vector3.RIGHT*0.305,drum+Vector3.RIGHT*0.305,0.089,INK,Parts.RUBBER,14)
	for j in 9:
		var turn := drum+Vector3.RIGHT*(j-4)*0.029
		m.pipe(turn-Vector3.RIGHT*0.011,turn+Vector3.RIGHT*0.011,0.097,EDGE,Parts.STEEL,12)
	for side: float in [-1.0,1.0]:
		var cheek := p+Vector3.RIGHT*side*0.236
		m.box(cheek-Vector3.UP*0.132,Vector3(0.149,0.234,0.257),ochre,Parts.PAINT,0.032)
		for end: float in [-1.0,1.0]:
			var hub := cheek+Vector3(0,-0.014,0.088*end)
			m.pipe(hub,hub+Vector3.BACK*end*0.043,0.063,INK,Parts.RUBBER,12,true)
			m.pipe(hub,hub+Vector3.BACK*end*0.051,0.036,EDGE,Parts.STEEL,6,true)
		m.box(cheek+Vector3(0,-0.144,0.129),Vector3(0.083,0.053,0.006),INK,Parts.GRILLE,0)
		var end_cap := drum+Vector3.RIGHT*side*0.296
		m.pipe(end_cap,end_cap+Vector3.RIGHT*side*0.041,0.085,FACE,Parts.STEEL,14,true)
		if side < 0:
			m.pipe(end_cap,end_cap+Vector3.RIGHT*side*0.183,0.057,INK,Parts.RUBBER,12,true)
	var clevis := drum+Vector3(0,-0.049,0.12)
	m.box(clevis,Vector3(0.153,0.107,0.083),ochre,Parts.PAINT,0.027)
	m.pipe(clevis,clevis+Vector3.BACK*0.051,0.034,FACE,Parts.STEEL,6,true)
	var loop := PackedVector3Array()
	for j in 13:
		var angle := j*TAU/12.0
		loop.append(clevis+Vector3(0.061*cos(angle),0.059*sin(angle)-0.072,0))
	_hose(m,loop,0.014,Vector3.BACK,Color(EDGE,Parts.STEEL))


## Set the emergency lockers back between the pressure frames so
## there is room to unfold the carrier off the main working deck.
static func _stores_recess(m: Parts, x: float) -> void:
	var p := Vector3(x,0,STORES_BACK)
	m.box(p+Vector3(0,-0.055,0.378),Vector3(1.57,0.106,0.764),FACE,Parts.PAINT,0)
	m.box(p+Vector3(0,2.708,0.437),Vector3(1.57,0.244,0.921),INK,Parts.PAINT,0)
	m.box(p+Vector3(0,2.503,0.915),Vector3(1.448,0.227,0.235),FACE,Parts.PAINT,0.038)
	m.box(p+Vector3(0,2.508,1.033),Vector3(1.285,0.164,0.018),INK,Parts.GRILLE,0)
	m.box(p+Vector3(0,2.389,0.938),Vector3(0.837,0.016,0.056),COOL,Parts.LIGHT,0)
	for side: float in [-1.0,1.0]:
		var cheek := p+Vector3(side*0.712,1.34,0.433)
		m.box(cheek,Vector3(0.171,2.718,0.987),FACE,Parts.PAINT,0.027)
		var rail := cheek+Vector3(-0.136*side,-0.276,0.267)
		m.pipe(rail-Vector3.UP*0.521,rail+Vector3.UP*0.521,0.021,EDGE,Parts.STEEL,8)
		m.pipe(rail-Vector3.UP*0.267,rail+Vector3.UP*0.267,0.025,Color("508e8a"),Parts.RUBBER,8)
		for h: float in [-0.497,0.497]:
			m.box(rail+Vector3(side*0.042,h,0),Vector3(0.151,0.083,0.085),INK,Parts.PAINT,0.011)


static func _bay(m: Parts, air: Parts, glass: Parts, floor_panels: Parts, index: int) -> void:
	var x := index * BAY_WIDTH
	var mode := posmod(index, WALL_BAYS)
	var back := STORES_BACK if mode == 3 else -3.43
	if mode == 3:
		_stores_recess(m,x)
	if mode != 2:
		m.box(Vector3(x,1.5,back-0.1), Vector3(1.6,3.0,0.21), INK, Parts.RUBBER, 0.0)
		# Two service racks share one deep frame. The pressure skin
		# behind them remains on the same pitch as the floor.
		if mode == 0 and index < WALL_BAYS:
			m.box(Vector3(x+0.5*BAY_WIDTH,1.44,back+0.072),Vector3(3.08,2.59,0.14),FACE,Parts.PAINT,0.174)
		elif mode != 1:
			m.box(Vector3(x,1.44,back+0.072),Vector3(1.48,2.59,0.14),FACE,Parts.PAINT,0.174)
	if mode in [5,0,1]:
		_service_bay(air,index)
	elif mode != 2:
		_jambs(m,x,mode)
	if mode == 0:
		_station_floor(air,x,false)
		_console(air,Vector3(x,0,back))
	elif mode == 1:
		_scrubbers(air,Vector3(x,0,back))
		_regulator(air,Vector3(x,0,back))
	elif mode == 2:
		_hatch(m,glass,Vector3(x,0,back))
		_hatch_sign(air,index,"AIR",Color("6abb9b"))
	elif mode == 4:
		_manifold(air,Vector3(x,0,back))
	if mode in [0,1,5]:
		_tray(m,x)
	if mode in [1,4]:
		_frame(m,x+0.744)
	_hoist(m,index)
	if mode in [0,3] and index < WALL_BAYS:
		var lens := _lamp_position(index)
		m.box(lens+Vector3.UP*0.082,Vector3(0.114,0.151,0.084),INK,Parts.RUBBER,0)
		m.box(lens+Vector3.UP*0.033,Vector3(0.534,0.067,0.17),FACE,Parts.PAINT,0.019)
		m.box(lens,Vector3(0.458,0.013,0.111),Color("b6cbd2"),Parts.LIGHT)
		m.box(lens+Vector3.BACK*0.082,Vector3(0.512,0.087,0.009),INK,Parts.PAINT,0)
	# Pressurisation trunk, structure, cold-work strip and kick lights.
	for top in [false, true]:
		if mode == 2 and not top:
			continue
		var y := 2.57 if top else 0.23
		var tilt := Basis(Vector3.RIGHT, 0.72 if top else -0.72)
		m.box(Vector3(x,y,back+0.35), Vector3(1.53,0.532,0.121), FACE, Parts.PAINT, 0.058, tilt)
		m.box(Vector3(x,y,back+0.35)+tilt.z*0.067, Vector3(1.376,0.161,0.038), INK, Parts.RUBBER, 0.041, tilt)
		var light := Vector3(x,y,back+0.35)+tilt.z*0.089
		if top and mode == 2:
			m.box(light, Vector3(1.02,0.074,0.011), WARM, Parts.HAZARD, 0, tilt)
		elif top and mode in [0,1,4]:
			# Shield the instrument glass from the overhead strip. A
			# shorter task light over the handset leaves the cradle dark.
			var length := 0.77 if mode == 0 else (1.03 if mode == 1 else 0.64)
			var mount := light - Vector3.RIGHT * (0.104 if mode == 0 else 0.0)
			m.box(mount, Vector3(length,0.032,0.014),Color("b6cbd2"),Parts.LIGHT,0.009,tilt)
			m.box(mount+tilt.y*0.05+tilt.z*0.028,Vector3(length+0.12,0.021,0.092),FACE,Parts.STEEL,0.008,tilt)
			for side: float in [-1.0,1.0]:
				var cap := mount+Vector3.RIGHT*side*(length*0.5+0.02)
				m.box(cap,Vector3(0.039,0.087,0.063),EDGE,Parts.STEEL,0.006,tilt)
		elif (top and mode == 5) or (not top and mode == 1):
			for side: float in [-1.0,1.0]:
				m.box(light+Vector3.RIGHT*side*0.306, Vector3(0.398,0.034,0.011), COOL if top else WARM, Parts.LIGHT, 0.009, tilt)
		else:
			m.box(light, Vector3(1.23,0.133,0.012), EDGE, Parts.GRILLE, 0, tilt)
	if mode not in [0,5]:
		_riser(m,Vector3(x+0.751,0,-3.43),mode)
	# The backing sheets and beam are continuous below and above the
	# cassettes. Avoid generating coincident end faces at every joint.
	var spine := FIRST_PANEL + 0.5 * (DECK_ROWS-1) * PITCH
	floor_panels.box(Vector3(x,-0.146,spine),Vector3(1.6,0.052,DECK_ROWS*PITCH),INK,Parts.RUBBER,0)
	m.box(Vector3(x,2.88,spine),Vector3(1.6,0.121,DECK_ROWS*PITCH),FACE,Parts.PAINT,0)
	m.box(Vector3(x+0.744,2.776,spine),Vector3(0.117,0.188,DECK_ROWS*PITCH),INK,Parts.PAINT,0.023)
	# Only the inward face should be visible on a wide side orbit. Allow
	# the camera to pull back through it during the cutaway transition.
	var corner := Vector3(x-0.5*BAY_WIDTH,-0.16,NEAR_WALL)
	var top := corner + Vector3.UP*3.1
	var across := Vector3.RIGHT*BAY_WIDTH
	m.quad(corner,corner+across,top+across,top,Color(FACE,Parts.PAINT),Vector3.FORWARD)
	for j in DECK_ROWS:
		var z := FIRST_PANEL+j*PITCH
		_floor_panel(floor_panels,Vector3(x,0,z),mode,j)
		if j%2 == 0 and (j != 0 or mode == 2):
			m.box(Vector3(x,2.783,z), Vector3(1.417,0.088,0.294), INK)
			var lens := Vector3(x,2.734,z)
			if (index+j/2) % 3 == 0:
				for side: float in [-1.0,1.0]:
					m.box(lens+Vector3.RIGHT*0.36*side,Vector3(0.52,0.012,0.092),COOL,Parts.LIGHT,0)
			else:
				m.box(lens,Vector3(1.23,0.012,0.087),Color("bfccd6"),Parts.LIGHT,0)
			for k in 4:
				m.box(lens+Vector3(0.361*(k-1.5),-0.008,0),Vector3(0.021,0.021,0.182),FACE,Parts.STEEL,0)
