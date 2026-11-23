class_name Ship
extends Node3D
## A warship: Newtonian flight model, modules, crew stations, weapons and
## damage state. Stepped explicitly by Battle in a fixed order (no
## _physics_process) so projectile sweeps see consistent positions.

const G := 9.81
const STATIONS := ["pilot", "gunner", "captain"]
const REPLACE_DELAY := 6.0
const THREAT_PERIOD := 0.2   # s between torpedo threat scans
const REVEAL_TIME := 10.0    # s a stealth ship stays tracked after firing or being hit
const REVEAL_PDC := 3.0      # s after a PDC burst (short, low-signature fire)
const PDC_AIM_HOLD := 1.5    # s the PDCs hold one aim point on a hull before re-picking
const REPAIR_PERIOD := 0.5   # s between damage-control ticks
const RAY_MISS := Vector2(-1, -1)
## Plating shot away per unit of hit damage, spread over the hit hull box's
## surface (m²): sustained PDC fire strips a small hull's armor off one side
## in a few hundred hits, a battleship's broad plates hardly notice.
const ARMOR_WEAR := 160.0
const COOK_OFF_CHANCE := 0.25     # a destroyed magazine's torpedoes lighting off
const MAGAZINE_DETONATION := 4   # torpedoes cooking off at once that destroy the ship
## How much each kind of component counts toward condition().
const CONDITION_WEIGHT := {"reactor": 3.0, "drive": 2.0, "cic": 1.0, "sensors": 1.0, "rcs": 0.5, "railgun": 1.5, "pdc": 0.3, "magazine": 0.5}
const REPAIR_PRIORITY := {"reactor": 0, "drive": 1, "rcs": 2, "cic": 3, "railgun": 4, "sensors": 5, "pdc": 6, "magazine": 7, "compartment": 9}
## Repair priority of a structural joint badly weakened (under a quarter of
## its strength: bracing it comes before most repairs) and of one less so.
const BRACE_PRIORITY := [2.5, 8.5]

var def: Dictionary
var class_id: String
var faction: String
var faction_id: int
var ship_name: String
var role: String
var length: float
var battle: Node
var is_player := false
var ai: ShipAI = null

# --- Physics state
var velocity := Vector3.ZERO
var ang_vel := Vector3.ZERO
var prev_position := Vector3.ZERO
var accel := Vector3.ZERO
var g_load := 0.0
var drive_g := 0.0               # main-drive thrust this tick

# --- Control inputs (set by ShipAI / PlayerController before step)
var ctl_burn_g := 0.0
var ctl_rcs := Vector3.ZERO       # ship-local translation command, each axis -1..1
var ctl_steer := false
var ctl_face := Vector3.FORWARD   # desired world forward
var ctl_up := Vector3.UP          # desired world up
var juice := false

# --- Class stats
var max_accel: float
var ang_accel: float
var max_ang_vel: float
var rcs_accel: float
var armor: float
var radius: float
var crew_radius: float
var hull_boxes: Array[AABB] = []
var hull_bounds := AABB()   # union of hull_boxes: rejects most hit tests in one slab test
var armor_wear := PackedFloat32Array()   # per hull box: mm of plating shot away
var _wear_per_dmg := PackedFloat32Array()  # per hull box: mm worn per unit hit damage
var hull_tri: TriangleMesh  # drawn hull (plating, greebles): our own guns' line of fire (null for a tick after a breakup)
var structure: ShipStructure  # hull sections and the joints holding them together
var _box_sec := PackedInt32Array()   # per hull box: its structural section
var thrust_left := 1.0     # drive thrust left for the mass left, once sections are lost
var _aim_offset := Vector3.ZERO   # ship space: the centre of what is left of the hull, once broken up

# --- Components
var modules: Array[ShipModule] = []
var mod: Dictionary = {}
var magazines: Array[ShipModule] = []
var crew: Array[CrewMember] = []
var stations: Dictionary = {"pilot": null, "gunner": null, "captain": null}
var station_pos: Dictionary = {}
var _replace_timers: Dictionary = {}
var railguns: Array[Railgun] = []
var pdcs: Array[PDC] = []
var tubes: Array = []
var tube_cd: PackedFloat32Array = PackedFloat32Array()
var _tube_sec := PackedInt32Array()   # per tube: its structural section
var _mag_share := 0                   # torpedoes each magazine holds
var torpedoes_max := 0
var torpedoes_left := 0
var torp_queue: Array = []       # [{"target": Ship, "at": float}]
var target: Ship = null
var pdc_offensive := true

# --- Status
var alive := true
var derelict := false             # out of the fight for good, but not blown apart
var reactor_scrammed := false
var breach_timer := -1.0         # s until a runaway failure destroys the ship (-1 = none)
var breach_kind := ""             # what goes: "reactor" (containment) or "magazine" (detonation)
var kills := 0
var torp_hits_taken := 0
var pdc_kills := 0
var rail_hits := 0
var threats: Array = []          # [[priority, Torpedo], ...] sorted
var pdc_assign: Dictionary = {}
var incoming := 0
var close_enemies: Array = []    # enemies near PDC range as of the last threat scan
var _pdc_aims: Dictionary = {}   # target Ship -> [local point, what's there, whether it worked, re-pick time]
var max_g_stress := 0.0          # worst g-stress among living crew, as of the last crew update
var _threat_timer := 0.0
var _repair_timer := 0.0
var last_damage_time := -100.0
var last_attacker: Ship = null    # credited if the damage puts us out of the fight
var _condition := 1.0
var _cond_total := 0.0            # condition weight of every component the class has
var _crew_total := 0              # crew the ship started with
var stealth_range := 0.0          # enemies farther than this can't see us (0 = always seen)
var revealed_until := -100.0      # battle time until which firing or hits give us away
var hidden := false               # set by ShipIndex each tick: no enemy can see us

# --- Visuals
var hull_mesh: MeshInstance3D
var _plumes: Array = []          # [MeshInstance3D plume, Sprite3D glow, float radius, Vector3 nozzle, int section, MeshInstance3D flare, StandardMaterial3D flare_mat]
var _drive_light: OmniLight3D
var _plume_mat: ShaderMaterial
var _rcs_fx: RcsFx
var _throttle_vis := 0.0
var _vis_throttle := -1.0         # _throttle_vis the drive visuals last showed
var _vis_drive_dmg := -1.0        # drive damage last shown on the plume shader
var _vis_lit := true              # plumes, glows and drive light shown
var _prev_face := Vector3.ZERO
var _ang_accel_local := Vector3.ZERO

static var _flare_mesh: QuadMesh


func setup(p_def: Dictionary, p_name: String, p_battle: Node) -> void:
	def = p_def
	class_id = def.id
	faction = def.faction
	faction_id = 0 if faction == ShipDefs.FACTION_MCRN else 1
	ship_name = p_name
	name = p_name.replace(" ", "_")
	role = def.role
	length = def.length
	battle = p_battle
	# Spread the periodic scans over ticks by fleet slot, so a big battle
	# doesn't run every ship's scan on the same physics tick.
	var phase: float = fmod(battle.ships.size() * 0.618034, 1.0)
	_threat_timer = THREAT_PERIOD * phase
	_repair_timer = REPAIR_PERIOD * phase
	max_accel = def.max_g * G
	ang_accel = def.ang_accel
	max_ang_vel = def.max_ang_vel
	rcs_accel = def.rcs_g * G
	armor = def.armor
	torpedoes_max = def.torpedoes
	stealth_range = def.get("stealth_range", 0.0)
	torpedoes_left = torpedoes_max
	crew_radius = 1.0 + length * 0.004

	var geo := ShipBuilder.get_geometry(def)
	hull_boxes = geo.hull_boxes
	hull_bounds = geo.hull_bounds
	armor_wear.resize(hull_boxes.size())
	armor_wear.fill(0.0)
	_wear_per_dmg.resize(hull_boxes.size())
	for i in hull_boxes.size():
		var s := hull_boxes[i].size
		_wear_per_dmg[i] = ARMOR_WEAR / maxf(2.0 * (s.x * s.y + s.y * s.z + s.z * s.x), 1.0)
	radius = geo.radius
	hull_mesh = MeshInstance3D.new()
	hull_mesh.mesh = geo.mesh
	hull_tri = ShipBuilder.triangle_mesh(def)
	add_child(hull_mesh)
	_box_sec = geo.struct.box_section

	for md in def.modules:
		var m := ShipModule.new(md)
		modules.append(m)
		mod[m.id] = m
		_cond_total += CONDITION_WEIGHT.get(m.type, 0.0)
		if m.type == "magazine":
			magazines.append(m)
	_mag_share = int(ceil(float(torpedoes_max) / maxf(1.0, magazines.size())))
	structure = ShipStructure.new(self, geo.struct)

	var names: Array = (ShipDefs.SURNAMES_MCRN if faction == ShipDefs.FACTION_MCRN else ShipDefs.SURNAMES_UNN).duplicate()
	names.shuffle()
	var i := 0
	for cd in def.crew:
		var c := CrewMember.new(names[i % names.size()], cd.role, _spread_crew_pos(cd.pos, i))
		crew.append(c)
		if stations.has(cd.role) and stations[cd.role] == null:
			stations[cd.role] = c
			station_pos[cd.role] = c.pos
		i += 1
	_crew_total = crew.size()

	for rd in def.railguns:
		var r := Railgun.new()
		r.setup(self, rd)
		railguns.append(r)
	for pd in def.pdcs:
		var p := PDC.new()
		p.setup(self, pd)
		pdcs.append(p)
	tubes = def.tubes
	tube_cd.resize(tubes.size())
	_tube_sec = geo.struct.tube_section
	_build_drive_visuals()


## Stations are laid out along the keel in the class data; push crew off the
## centerline (alternating sides) so one raking hit can't line them all up.
func _spread_crew_pos(p: Vector3, i: int) -> Vector3:
	for b in hull_boxes:
		if b.has_point(p):
			var sx := 1.0 if i % 2 == 0 else -1.0
			var sy := 1.0 if (i / 2) % 2 == 0 else -1.0
			var q := p + Vector3(sx * b.size.x * 0.22, sy * b.size.y * 0.12, 0)
			return q if b.has_point(q) else p
	return p


func _build_drive_visuals() -> void:
	_plume_mat = ShaderMaterial.new()
	_plume_mat.shader = preload("res://shaders/plume.gdshader")
	_plume_mat.set_shader_parameter(&"seed", float(hash(ship_name) & 1023) * 0.017)
	if _flare_mesh == null:
		_flare_mesh = QuadMesh.new()
		_flare_mesh.size = Vector2.ONE
	var total_r := 0.0
	for di in def.drives.size():
		var d: Dictionary = def.drives[di]
		var r: float = d.radius
		total_r = maxf(total_r, r)
		var cm := CylinderMesh.new()
		cm.top_radius = r * 0.52
		cm.bottom_radius = r * 1.65
		cm.height = 1.0
		cm.radial_segments = 20
		cm.rings = 10
		cm.cap_top = false
		cm.cap_bottom = false
		var plume := MeshInstance3D.new()
		plume.mesh = cm
		plume.material_override = _plume_mat
		plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(plume)
		var glow := Sprite3D.new()
		glow.texture = ShipBuilder.glow_texture()
		glow.material_override = ShipBuilder.glow_sprite_material(Color(0.82, 0.92, 1.0), 2.2)
		glow.position = d.pos + Vector3(0, 0, r * 0.16)
		glow.pixel_size = r * 2.6 / 128.0
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(glow)
		# Long-range horizontal anamorphic blue flare streak at high throttle.
		var flare_mat := ShipBuilder.glow_sprite_material(Color(0.38, 0.68, 1.0), 1.6)
		flare_mat.billboard_keep_scale = true
		var flare := MeshInstance3D.new()
		flare.mesh = _flare_mesh
		flare.material_override = flare_mat
		flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flare.position = d.pos + Vector3(0, 0, r * 0.25)
		flare.visible = false
		add_child(flare)
		_plumes.append([plume, glow, r, d.pos, structure.layout.drive_section[di], flare, flare_mat])
	_drive_light = OmniLight3D.new()
	_drive_light.light_color = Color(0.68, 0.84, 1.0)
	_drive_light.omni_range = length * 1.8
	_drive_light.omni_attenuation = 1.4
	_drive_light.light_energy = 0.0
	_drive_light.shadow_enabled = false
	if def.drives.size() > 0:
		_drive_light.position = def.drives[0].pos + Vector3(0, 0, total_r * 3.0)
	add_child(_drive_light)
	_rcs_fx = RcsFx.new(self)


# --- Queries ----------------------------------------------------------------

func forward() -> Vector3:
	return -global_basis.z


## Where to aim at this ship (world): its origin, or once it has broken up,
## the middle of what is left of it.
func aim_point() -> Vector3:
	return position if _aim_offset == Vector3.ZERO else position + global_basis * _aim_offset


func is_out() -> bool:
	return not alive or derelict


func power() -> float:
	if not alive or reactor_scrammed or not mod.has("reactor"):
		return 0.0
	return mod.reactor.efficiency()


func module_eff(id: String) -> float:
	return mod[id].efficiency() if mod.has(id) else 1.0


## 1.0 = qualified crew, 0.65 = substitute, 0.0 = unmanned.
func station_factor(station: String) -> float:
	var c: CrewMember = stations.get(station)
	if c == null or not c.capable():
		return 0.0
	var f := 1.0 if c.base_role == station else float(def.tech.stand_in)
	if c.hp < 75.0:
		f *= 0.85
	return f


func thrust_factor() -> float:
	var pilot := station_factor("pilot")
	if pilot <= 0.0:
		return 0.0
	return drive_capability() * (1.0 if pilot >= 1.0 else 0.8)


## Thrust the hardware could deliver, ignoring whether anyone is at the helm
## (a blacked-out pilot is a temporary problem, a wrecked drive is not).
func drive_capability() -> float:
	if is_out():
		return 0.0
	var p := power()
	if p <= 0.0:
		return 0.0
	return module_eff("drive") * minf(1.0, p * 1.2) * thrust_left


func max_accel_now() -> float:
	return max_accel * thrust_factor()


func turn_alpha() -> float:
	if is_out():
		return 0.0
	var rcs := (module_eff("rcs_fore") + module_eff("rcs_aft")) * 0.5
	var pilot := station_factor("pilot")
	var pf := 0.3 if pilot <= 0.0 else (1.0 if pilot >= 1.0 else 0.75)
	return ang_accel * rcs * pf


func sensor_quality() -> float:
	return maxf(0.25, module_eff("sensors") * (0.6 + 0.4 * module_eff("cic")))


## Electronic warfare strength against incoming torpedo seekers (0..~1):
## the class's jamming suite, run from the sensor array by the tactical station.
func ecm_strength() -> float:
	if power() <= 0.0:
		return 0.0
	return float(def.get("ecm", 0.5)) * module_eff("sensors") * (0.4 + 0.6 * station_factor("gunner"))


func crew_capable_count() -> int:
	var n := 0
	for c in crew:
		if c.capable():
			n += 1
	return n


func has_weapons() -> bool:
	for r in railguns:
		if r.module.functional():
			return true
	if torpedoes_left > 0 and not tubes.is_empty():
		return true
	for p in pdcs:
		if p.module.functional() and p.ammo > 0:
			return true
	return false


## Armor left on hull box `i` (mm).
func plate(i: int) -> float:
	return maxf(0.0, armor - armor_wear[i])


## A hit on hull box `i` shoots away some of its plating.
func wear_armor(i: int, dmg: float) -> void:
	armor_wear[i] = minf(armor, armor_wear[i] + dmg * _wear_per_dmg[i])


## Fleet strength / threat estimate used by the AI.
func combat_value() -> float:
	if is_out():
		return 0.0
	var v := condition() * 0.5 + 0.5
	var w := 0.0
	for r in railguns:
		w += 2.0 * r.module.efficiency()
	for p in pdcs:
		w += 0.3 * p.module.efficiency()
	w += minf(torpedoes_left, 12) * 0.25
	return v * w * (length / 100.0 + 0.5)


## Fighting condition 0..1: working power, drive, sensors and weapons (weighted
## by CONDITION_WEIGHT) and the crew left to run them. Refreshed with
## damage control.
func condition() -> float:
	return 0.0 if is_out() else _condition


func _update_condition() -> void:
	# Against everything the class has: what broke away counts as lost.
	var sum := 0.0
	for m in modules:
		if m.functional():
			sum += CONDITION_WEIGHT.get(m.type, 0.0) * m.frac()
	var cf := float(crew_capable_count()) / maxf(1.0, _crew_total)
	_condition = (sum / maxf(_cond_total, 1e-3)) * sqrt(cf)


func functional_pdc_count() -> int:
	var n := 0
	for p in pdcs:
		if p.module.functional() and p.ammo > 0:
			n += 1
	return n


## Where this ship's PDCs rake `target` (world): one weak point for every
## mount, so their fire concentrates, re-picked every PDC_AIM_HOLD s or as
## soon as what's there is knocked out.
func pdc_aim(target: Ship) -> Vector3:
	var e: Array = _pdc_aims.get(target, [])
	if e.is_empty() or battle.time >= e[3] or _still_working(e[1]) != e[2]:
		if _pdc_aims.size() >= 8:
			_pdc_aims.clear()   # drop stale targets
		var wp := DamageModel.weak_point(target, target.global_transform.affine_inverse() * position, PDC.PEN)
		e = [wp[0], wp[1], _still_working(wp[1]), battle.time + PDC_AIM_HOLD]
		_pdc_aims[target] = e
	return target.global_transform * e[0]


static func _still_working(what: Variant) -> bool:
	if what is ShipModule:
		return what.functional()
	if what is CrewMember:
		return what.capable()
	return false


func time() -> float:
	return battle.time


# --- Simulation step --------------------------------------------------------

func step(dt: float) -> void:
	prev_position = position
	if hull_tri == null:   # rebuilt on a worker since the breakup
		hull_tri = ShipBuilder.section_tri(def, structure.attached, true)
	if not alive:
		_integrate_free(dt)
		return
	_update_crew(dt)
	_update_stations(dt)
	_update_repairs(dt)
	_update_breach(dt)
	if derelict:
		ctl_burn_g = 0.0
		ctl_rcs = Vector3.ZERO
		ctl_steer = false
	_update_rotation(dt)
	_update_translation(dt)
	_update_weapons(dt)
	_update_visuals(dt)


func _integrate_free(dt: float) -> void:
	position += velocity * dt
	if ang_vel.length_squared() > 1e-10:
		global_basis = Basis(ang_vel.normalized(), ang_vel.length() * dt) * global_basis
	accel = Vector3.ZERO
	g_load = 0.0


func _update_rotation(dt: float) -> void:
	var alpha := turn_alpha()
	var desired_w := Vector3.ZERO
	var fwd := forward()
	if ctl_steer and alpha > 0.0:
		var tgt := ctl_face.normalized()
		var axis := fwd.cross(tgt)
		var s := axis.length()
		var c := fwd.dot(tgt)
		var err := Vector3.ZERO
		if s < 1e-6:
			if c < 0.0:
				err = global_basis.y * PI
		else:
			err = axis / s * atan2(s, c)
		var up_des := ctl_up - tgt * ctl_up.dot(tgt)
		if up_des.length_squared() > 1e-6:
			var roll := global_basis.y.signed_angle_to(up_des.normalized(), fwd)
			err += fwd * roll * (1.0 if s < 0.5 else 0.3)
		var e := err.length()
		if e > 1e-5:
			var spd := minf(max_ang_vel, minf(sqrt(2.0 * alpha * e * 0.85), e * 5.0))
			desired_w = err / e * spd
		# Feed-forward the commanded direction's own rotation (tracking a
		# moving lead point) so the nose doesn't lag behind it.
		if _prev_face != Vector3.ZERO and dt > 0.0:
			var ff := _prev_face.cross(tgt) / dt
			if ff.length() < max_ang_vel:
				desired_w += ff
		_prev_face = tgt
	else:
		_prev_face = Vector3.ZERO
	if not ctl_steer or alpha <= 0.0:
		# Nobody steering (or no RCS): hold current rates.
		desired_w = ang_vel
	var dw := desired_w - ang_vel
	var max_dw := alpha * dt
	if dw.length() > max_dw:
		dw = dw.normalized() * max_dw
	ang_vel += dw
	_ang_accel_local = global_basis.inverse() * (dw / maxf(dt, 1e-4))
	if ang_vel.length_squared() > 1e-12:
		global_basis = (Basis(ang_vel.normalized(), ang_vel.length() * dt) * global_basis).orthonormalized()


func _update_translation(dt: float) -> void:
	var a := Vector3.ZERO
	var amax := max_accel_now()
	var burn := clampf(ctl_burn_g * G, 0.0, amax)
	a += forward() * burn
	if ctl_rcs != Vector3.ZERO and power() > 0.0 and station_factor("pilot") > 0.0:
		var rcs_eff := (module_eff("rcs_fore") + module_eff("rcs_aft")) * 0.5
		a += global_basis * ctl_rcs.limit_length(1.0) * rcs_accel * rcs_eff
	velocity += a * dt
	position += velocity * dt
	accel = a
	g_load = a.length() / G
	drive_g = burn / G
	_throttle_vis = lerpf(_throttle_vis, burn / maxf(max_accel, 0.01), minf(1.0, dt * 6.0))


func _update_weapons(dt: float) -> void:
	_threat_timer -= dt
	if _threat_timer <= 0.0:
		_threat_timer += THREAT_PERIOD
		_compute_threats()
	for r in railguns:
		r.update(dt)
	PDC.update_all(pdcs, dt)
	for i in tube_cd.size():
		tube_cd[i] = maxf(0.0, tube_cd[i] - dt)
	var t: float = battle.time
	var i := 0
	while i < torp_queue.size():
		var q: Dictionary = torp_queue[i]
		var tgt: Ship = q.target
		# Drop birds that can't go (target gone, magazines out, nobody on the
		# weapons) rather than holding them until conditions change.
		if tgt == null or tgt.is_out() or not can_launch_torpedo():
			torp_queue.remove_at(i)
			continue
		if t >= q.at and launch_torpedo(tgt):
			torp_queue.remove_at(i)
			continue
		i += 1


func _compute_threats() -> void:
	threats.clear()
	pdc_assign.clear()
	incoming = 0
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if not tp.alive or tp.faction_id == faction_id:
			continue
		var rel := tp.position - position
		var d := rel.length()
		if tp.target == self and d < 60000.0:
			incoming += 1
		if d > 8000.0:
			continue
		var rv := tp.velocity - velocity
		var closing := -rv.dot(rel) / maxf(d, 1.0)
		if closing < 0.0 and tp.target != self:
			continue
		var tgo := d / maxf(closing, 100.0)
		var pri := tgo * (1.0 if tp.target == self else 1.8)
		threats.append([pri, tp])
	threats.sort_custom(func(a, b): return a[0] < b[0])
	# Offensive PDC candidates until the next scan: the PDCs' own range test
	# (from a mount, up to `radius` off the hull centre) plus the closing a
	# pair can do in THREAT_PERIOD, and a margin for acceleration.
	close_enemies.clear()
	var reach := PDC.RANGE_SHIP + radius + 50.0
	for o in battle.index.enemies_of(faction_id):
		var e: Ship = o
		var r := reach + e.radius * 0.5 + (e.velocity - velocity).length() * THREAT_PERIOD
		if e.position.distance_squared_to(position) < r * r:
			close_enemies.append(e)


## Whether this ship can launch at all right now (ignoring tube reload).
func can_launch_torpedo() -> bool:
	if is_out() or torpedoes_left <= 0 or tubes.is_empty():
		return false
	if station_factor("gunner") <= 0.0 and station_factor("captain") <= 0.0:
		return false
	for m in magazines:
		if m.functional():
			return true
	return false


func launch_torpedo(tgt: Ship) -> bool:
	if tgt == null or tgt.is_out() or not can_launch_torpedo():
		return false
	for i in tubes.size():
		if tube_cd[i] <= 0.0:
			tube_cd[i] = 2.5
			torpedoes_left -= 1
			var tb: Dictionary = tubes[i]
			var wp: Vector3 = global_transform * tb.pos
			var wd: Vector3 = global_basis * tb.dir
			battle.spawn_torpedo(self, tgt, wp, velocity + wd * 60.0)
			reveal()
			return true
	return false


## Seconds until the nearest torpedo aimed at this ship arrives (INF if none).
func min_impact_eta() -> float:
	var tmin := INF
	for th in threats:
		var tp: Torpedo = th[1]
		if tp.target == self and tp.alive:
			var rel := tp.position - position
			var rv := tp.velocity - velocity
			tmin = minf(tmin, rel.length() / maxf(-rv.dot(rel.normalized()), 1.0))
	return tmin


func queue_torpedoes(tgt: Ship, count: int, at_time: float) -> int:
	var n := mini(count, torpedoes_left - torp_queue.size())
	for k in n:
		torp_queue.append({"target": tgt, "at": at_time + k * 0.4})
	return maxi(n, 0)


# --- Crew -------------------------------------------------------------------

func _update_crew(dt: float) -> void:
	var any_capable := false
	max_g_stress = 0.0
	for c in crew:
		if c.dead():
			continue
		var ev := c.update_g(g_load, juice, dt)
		max_g_stress = maxf(max_g_stress, c.g_stress)
		if ev == "blackout" and (is_player or c.role == "pilot"):
			_log("%s: %s blacked out (%.1f g)" % [ship_name, c.title(), g_load], 1)
		elif ev == "g_killed":
			_log("%s: %s killed by g-force trauma" % [ship_name, c.title()], 2)
		elif ev == "g_incapacitated":
			_log("%s: %s suffered a g-induced stroke" % [ship_name, c.title()], 2)
		if c.hp > CrewMember.INCAP_HP:
			any_capable = true
	if not any_capable and not derelict:
		_put_out_of_action("crew", "%s is dead in space — no crew left standing" % ship_name)


func _update_stations(dt: float) -> void:
	for st in STATIONS:
		var c: CrewMember = stations[st]
		if c != null and c.capable():
			_replace_timers.erase(st)
			continue
		var orig: CrewMember = null
		for m in crew:
			if m.base_role == st and m.capable() and (m.role == st or not stations.has(m.role)):
				orig = m
				break
		if orig != null:
			_assign(st, orig)
			_replace_timers.erase(st)
			continue
		if not _replace_timers.has(st):
			_replace_timers[st] = REPLACE_DELAY
			continue
		_replace_timers[st] -= dt
		if _replace_timers[st] <= 0.0:
			var sub := _find_substitute(st)
			if sub != null:
				_assign(st, sub)
				_log("%s: %s takes over as %s" % [ship_name, sub.title(), ShipDefs.ROLE_TITLE[st]], 0)
				_replace_timers.erase(st)
			else:
				_replace_timers[st] = REPLACE_DELAY


func _find_substitute(st: String) -> CrewMember:
	var best: CrewMember = null
	var best_score := -1
	for m in crew:
		if not m.capable():
			continue
		if stations.has(m.role) and stations[m.role] == m:
			# Only pull from a less important station.
			if STATIONS.find(m.role) <= STATIONS.find(st):
				continue
		var score := 1
		if m.base_role == "crew":
			score = 4
		elif m.base_role == "engineer":
			score = 3 if _count_role("engineer") > 1 else 2
		if score > best_score:
			best = m
			best_score = score
	return best


func _count_role(r: String) -> int:
	var n := 0
	for m in crew:
		if m.base_role == r and m.capable():
			n += 1
	return n


func _assign(st: String, c: CrewMember) -> void:
	if stations.has(c.role) and stations[c.role] == c and c.role != st:
		stations[c.role] = null
	c.role = st
	stations[st] = c
	c.pos = station_pos.get(st, c.home_pos)


func _update_repairs(dt: float) -> void:
	_repair_timer -= dt
	if _repair_timer > 0.0:
		return
	var step_t := REPAIR_PERIOD
	_repair_timer += step_t
	_update_condition()
	_check_out_of_action()
	if g_load > 3.5 or derelict:
		return
	var crews: Array[CrewMember] = []
	for c in crew:
		if c.capable() and (c.base_role == "engineer" or c.base_role == "crew") and not (stations.has(c.role) and stations[c.role] == c):
			crews.append(c)
	if crews.is_empty():
		return
	# Damage-control jobs, most urgent first: components, and joints the hull
	# is coming apart at (ShipStructure: slow work, and never made whole).
	var jobs: Array = []   # [priority, ShipModule or ShipStructure.Joint]
	for m in modules:
		if m.hp < m.repair_limit() - 0.01:
			jobs.append([REPAIR_PRIORITY.get(m.type, 8), m])
	for j in structure.joints:
		if j.needs_repair():
			jobs.append([BRACE_PRIORITY[0 if j.frac() < 0.25 else 1], j])
	if jobs.is_empty():
		return
	jobs.sort_custom(func(a, b): return a[0] < b[0])
	for i in crews.size():
		var job: Variant = jobs[i % jobs.size()][1]
		var skill := (1.0 if crews[i].base_role == "engineer" else 0.7) * float(def.tech.repair)
		if job is ShipStructure.Joint:
			job.brace(skill * job.max_hp * ShipStructure.REPAIR_RATE * step_t)
			continue
		var m: ShipModule = job
		var rate := skill * (m.max_hp * 0.012 + 1.5) * m.repair_speed()
		var restored := m.repair(rate * step_t)
		if m.type == "reactor" and reactor_scrammed and m.functional():
			reactor_scrammed = false
			_log("%s: reactor restarted — power restored" % ship_name, 1)
		if restored and m.type in ["drive", "reactor", "railgun", "rcs", "sensors", "cic"] \
				and (is_player or m.type == "drive"):
			_log("%s: %s back online (field repair)" % [ship_name, m.display_name], 0)


## A ship with crew aboard is out of the fight for good once it has no power
## it can get back, or no weapon that works or could be repaired.
func _check_out_of_action() -> void:
	if derelict or not alive:
		return
	var fixers := false
	for c in crew:
		if c.capable() and (c.base_role == "engineer" or c.base_role == "crew"):
			fixers = true
			break
	if power() <= 0.0 and (not fixers or not mod.has("reactor") or not mod.reactor.recoverable()):
		_put_out_of_action("power", "%s is dead in space — reactor lost" % ship_name)
	elif not _can_fight(fixers):
		_put_out_of_action("disabled", "%s is out of the fight — weapons wrecked" % ship_name)


func _can_fight(fixers: bool) -> bool:
	if torpedoes_left > 0 and not tubes.is_empty():
		return true
	for r in railguns:
		if r.module.functional() or fixers and r.module.recoverable():
			return true
	for p in pdcs:
		if p.ammo > 0 and (p.module.functional() or fixers and p.module.recoverable()):
			return true
	return false


func _put_out_of_action(reason: String, text: String) -> void:
	derelict = true
	_log(text, 3)
	battle.on_ship_out(self, last_attacker if is_instance_valid(last_attacker) else null, reason)


## The only ways a ship is blown apart: its reactor losing containment or its
## torpedo magazine going up, a few seconds after the damage that starts it.
func _start_breach(kind: String, secs: float) -> void:
	if breach_timer < 0.0 or secs < breach_timer:
		breach_timer = secs
		breach_kind = kind


func _update_breach(dt: float) -> void:
	if breach_timer < 0.0:
		return
	breach_timer -= dt
	if breach_timer <= 0.0:
		breach_timer = -1.0
		_log("%s: %s" % [ship_name, "REACTOR CONTAINMENT FAILURE" if breach_kind == "reactor" else "MAGAZINE DETONATION"], 3)
		destroy(breach_kind, last_attacker if is_instance_valid(last_attacker) else null)


# --- Damage -----------------------------------------------------------------

## Sweeps a world-space segment (projectile motion over the last step) against
## the hull, compensating for this ship's own motion. Returns {} on miss.
func hit_test(p0: Vector3, p1: Vector3) -> Dictionary:
	var a := p0 + (position - prev_position)
	var inv := global_transform.affine_inverse()
	var la := inv * a
	var lb := inv * p1
	var seg := lb - la
	var seg_len := seg.length()
	if seg_len < 1e-6:
		return {}
	var dir := seg / seg_len
	# A box's slab interval lies inside the union's, so missing the union
	# misses every box.
	var u := ray_aabb(la, dir, hull_bounds)
	if u.x < 0.0 or u.x > seg_len:
		return {}
	var best_t := INF
	var best_i := -1
	for i in hull_boxes.size():
		var r := ray_aabb(la, dir, hull_boxes[i])
		if r.x >= 0.0 and r.x <= seg_len and r.x < best_t:
			best_t = r.x
			best_i = i
	if best_i < 0:
		return {}
	var best_b := hull_boxes[best_i]
	var point := la + dir * best_t
	return {"point": point, "dir": dir, "normal": _aabb_normal(point, best_b), "frac": best_t / seg_len, "box": best_b, "box_i": best_i}


## Closest approach of a world segment to the hull, returns [distance, local_point].
func proximity(p0: Vector3, p1: Vector3) -> Array:
	var a := p0 + (position - prev_position)
	var inv := global_transform.affine_inverse()
	var la := inv * a
	var lb := inv * p1
	var best := INF
	var best_p := Vector3.ZERO
	for k in 5:
		var p := la.lerp(lb, k / 4.0)
		for b in hull_boxes:
			var d := aabb_distance(b, p)
			if d < best:
				best = d
				best_p = p
	return [best, best_p]


## Nothing for the enemy to aim at: out of the fight or hidden from them.
func gone() -> bool:
	return hidden or is_out()


## Firing or being hit gives a stealth ship's position away for a while.
func reveal(secs := REVEAL_TIME) -> void:
	revealed_until = maxf(revealed_until, battle.time + secs)


func take_kinetic(hit: Dictionary, pen: float, dmg: float, spall: int, spall_len: float, spall_dmg: float, source: Ship) -> Array:
	if not alive:
		return []
	last_damage_time = battle.time
	last_attacker = source
	reveal()
	var rep := DamageModel.kinetic(self, hit, pen, dmg, spall, spall_len, spall_dmg, source)
	structure.flush()
	return rep


func take_blast(local_point: Vector3, blast_radius: float, dmg: float, source: Ship) -> Array:
	if not alive:
		return []
	last_damage_time = battle.time
	last_attacker = source
	reveal()
	var rep := DamageModel.blast(self, local_point, blast_radius, dmg, source)
	structure.flush()
	return rep


func damage_module(m: ShipModule, amount: float, source: Ship, report: Array) -> void:
	var was := m.state()
	m.last_hit = battle.time
	if m.take_damage(amount):
		report.append("%s destroyed" % m.display_name)
		_on_module_destroyed(m, source)
	elif m.state() > was and m.state() >= 2:
		report.append("%s heavily damaged" % m.display_name)


func damage_crew(c: CrewMember, amount: float, source: Ship, report: Array) -> void:
	if not c.dead():
		c.last_hit = battle.time
	var r := c.wound(amount)
	if r == "killed":
		report.append("%s KIA" % c.title())
		if is_player or (source != null and source.is_player):
			_log("%s: %s (%s) killed" % [ship_name, c.title(), ShipDefs.ROLE_TITLE[c.base_role]], 2)
	elif r == "incapacitated":
		report.append("%s incapacitated" % c.title())
		if is_player:
			_log("%s: %s (%s) incapacitated" % [ship_name, c.title(), ShipDefs.ROLE_TITLE[c.base_role]], 2)


func _on_module_destroyed(m: ShipModule, source: Ship) -> void:
	var sev := 1 if not is_player else 2
	match m.type:
		"reactor":
			var eng := false
			for c in crew:
				if c.base_role == "engineer" and c.capable():
					eng = true
			if eng and randf() < 0.7:
				reactor_scrammed = true
				_log("%s: reactor SCRAM — emergency shutdown, drive and railguns offline" % ship_name, 2)
			else:
				_start_breach("reactor", randf_range(3.0, 7.0))
				_log("%s: reactor containment failing!" % ship_name, 3)
		"magazine":
			var lost := _lose_magazine_load()
			if lost > 0 and randf() < COOK_OFF_CHANCE:
				# Torpedo drives lighting off inside the hull: a big enough load
				# takes the ship with it, a small one guts its surroundings.
				_log("%s: torpedo magazine cook-off!" % ship_name, 3)
				battle.effects.explosion(global_transform * m.aabb.get_center(), length * 0.25, Color(1.0, 0.6, 0.3))
				if lost >= MAGAZINE_DETONATION:
					_start_breach("magazine", randf_range(0.5, 2.0))
				else:
					DamageModel.blast(self, m.aabb.get_center(), maxf(m.aabb.size.length() * 1.2, 20.0), 700.0 + lost * 40.0, source)
			else:
				_log("%s: %s destroyed" % [ship_name, m.display_name], sev)
		"drive":
			_log("%s: drive destroyed" % ship_name, sev)
		_:
			if is_player:
				_log("%s: %s destroyed" % [ship_name, m.display_name], 1)


## Torpedoes lost with a magazine (destroyed, or torn away with its section).
func _lose_magazine_load() -> int:
	var lost := mini(_mag_share, torpedoes_left)
	torpedoes_left -= lost
	return lost


func destroy(kind: String, source: Ship) -> void:
	if not alive:
		return
	alive = false
	for c in crew:
		if kind == "reactor":
			c.hp = 0.0
		else:
			c.wound(randf_range(30.0, 120.0))
	torp_queue.clear()
	ang_vel += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * (4.0 / length)
	_throttle_vis = 0.0
	_update_visuals(0.0)
	battle.on_ship_destroyed(self, source, kind)


# --- Structure --------------------------------------------------------------

## The sections in bitmask `lost` have been torn away (ShipStructure.flush), as
## the pieces in `groups` (bitmasks of sections that came off together), at
## the joints in `torn`. Everything on them leaves the ship: components, crew,
## guns, tubes, drive nozzles and hull. Each piece tumbles off as wreckage;
## what stays fights on as well as it can without them. `violent`: blown
## apart (magazine detonation) rather than torn off.
func break_away(lost: int, groups: Array[int], torn: Array, violent: bool) -> void:
	var lay := structure.layout
	var piece := PackedInt32Array()   # per section: index into groups, -1 = still attached
	piece.resize(lay.sections.size())
	piece.fill(-1)
	for gi in groups.size():
		for si in lay.sections.size():
			if groups[gi] & (1 << si) != 0:
				piece[si] = gi
	var riders: Array = []            # per piece: nodes of ours that go with it
	for g in groups:
		riders.append([] as Array[Node3D])
	var kept_mods: Array[ShipModule] = []
	for m in modules:
		if piece[lay.module_section[m.id]] < 0:
			kept_mods.append(m)
			continue
		m.detached = true
		if m.type == "magazine" and m.losses == 0:
			_lose_magazine_load()
	modules = kept_mods
	var kept_mags: Array[ShipModule] = []
	for m in magazines:
		if not m.detached:
			kept_mags.append(m)
	magazines = kept_mags
	var kept_crew: Array[CrewMember] = []
	var crew_lost := PackedInt32Array()   # per piece
	crew_lost.resize(groups.size())
	for c in crew:
		var gi := piece[structure.section_at(c.pos)]
		if gi < 0:
			kept_crew.append(c)
		else:
			crew_lost[gi] += 1
	crew = kept_crew
	for st in STATIONS:
		if stations[st] != null and not crew.has(stations[st]):
			stations[st] = null
		if station_pos.has(st) and piece[structure.section_at(station_pos[st])] >= 0:
			station_pos.erase(st)   # whoever takes over runs it from where they are
	var kept_rails: Array[Railgun] = []
	for r in railguns:
		var gi := piece[lay.module_section[r.module.id]]
		if gi < 0:
			kept_rails.append(r)
		elif r.rig() != null:
			riders[gi].append(r.rig().yaw)
	railguns = kept_rails
	var kept_pdcs: Array[PDC] = []
	for p in pdcs:
		var gi := piece[lay.module_section[p.module.id]]
		if gi < 0:
			kept_pdcs.append(p)
		else:
			riders[gi].append(p.detach())
	pdcs = kept_pdcs
	var kept_tubes: Array = []
	var kept_cd := PackedFloat32Array()
	var kept_tsec := PackedInt32Array()
	for i in tubes.size():
		if piece[_tube_sec[i]] < 0:
			kept_tubes.append(tubes[i])
			kept_cd.append(tube_cd[i])
			kept_tsec.append(_tube_sec[i])
	tubes = kept_tubes
	tube_cd = kept_cd
	_tube_sec = kept_tsec
	var kept_plumes: Array = []
	for pl in _plumes:
		if piece[pl[4]] < 0:
			kept_plumes.append(pl)
		else:
			pl[0].queue_free()
			pl[1].queue_free()
			pl[5].queue_free()
	_plumes = kept_plumes
	if not _plumes.is_empty():
		_drive_light.position.x = _plumes[0][3].x
		_drive_light.position.y = _plumes[0][3].y
	_vis_throttle = -1.0
	var hb: Array[AABB] = []
	var aw := PackedFloat32Array()
	var wpd := PackedFloat32Array()
	var bs := PackedInt32Array()
	for i in hull_boxes.size():
		if piece[_box_sec[i]] < 0:
			hb.append(hull_boxes[i])
			aw.append(armor_wear[i])
			wpd.append(_wear_per_dmg[i])
			bs.append(_box_sec[i])
	hull_boxes = hb
	armor_wear = aw
	_wear_per_dmg = wpd
	_box_sec = bs
	hull_bounds = hull_boxes[0]
	radius = 0.0
	for b in hull_boxes:
		hull_bounds = hull_bounds.merge(b)
		for i in 8:
			radius = maxf(radius, b.get_endpoint(i).length())
	hull_mesh.mesh = ShipBuilder.section_mesh(def, structure.attached)
	hull_tri = ShipBuilder.section_tri(def, structure.attached)   # null until the next step()
	# Thrust: the nozzles left push the mass left, never harder than the drive could.
	var noz := [0.0, 0.0]
	for i in def.drives.size():
		var a: float = def.drives[i].radius * def.drives[i].radius
		noz[1] += a
		if structure.has_section(lay.drive_section[i]):
			noz[0] += a
	var vol_all := 0.0
	var vol_kept := 0.0
	for si in lay.sections.size():
		vol_all += lay.volume[si]
		if structure.has_section(si):
			vol_kept += lay.volume[si]
	var mass_frac := vol_kept / maxf(vol_all, 1e-3)
	thrust_left = minf(1.0, noz[0] / maxf(noz[1], 1e-3) / maxf(mass_frac, 1e-3)) if noz[1] > 0.0 else 1.0
	# The pieces fly apart at a few m/s (blown apart: much faster), the ship
	# recoiling from each in proportion to its mass.
	var com_kept := _section_centre(structure.attached)
	_aim_offset = com_kept
	for gi in groups.size():
		var g := groups[gi]
		var com := _section_centre(g)
		var vol_g := 0.0
		for si in lay.sections.size():
			if g & (1 << si) != 0:
				vol_g += lay.volume[si]
		var away := (com - com_kept).normalized()
		if away == Vector3.ZERO:
			away = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
		var speed := randf_range(6.0, 18.0) if violent else randf_range(1.0, 3.0)
		var push := global_basis * away * speed
		var size := _section_extent(g)
		var v := velocity + ang_vel.cross(global_basis * com) + push
		var w := ang_vel + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized() * speed / maxf(size, 10.0) * 0.6
		battle.effects.break_off(self, g, com, riders[gi], v, w)
		velocity -= push * minf(vol_g / maxf(vol_kept, 1e-3), 1.0)
		if not violent:
			var what := _piece_name(g)
			if vol_g > vol_all * 0.2 or crew_lost[gi] > 0:
				_log("%s breaks apart — %s torn away%s" % [ship_name, what,
					" with %d crew" % crew_lost[gi] if crew_lost[gi] > 0 else ""], 3)
			else:
				_log("%s: %s torn away" % [ship_name, what], 2 if is_player else 1)
	for j in torn:
		battle.effects.structural_failure(self, j)
	if alive:
		_update_condition()
		_check_out_of_action()


## What to call the sections in `mask` torn away together: the biggest,
## and how many more came with it.
func _piece_name(mask: int) -> String:
	var lay := structure.layout
	var best := -1
	var n := 0
	for si in lay.sections.size():
		if mask & (1 << si) != 0:
			n += 1
			if best < 0 or lay.volume[si] > lay.volume[best]:
				best = si
	var nm: String = lay.sections[best].name
	return nm if n == 1 else "%s and %d more section%s" % [nm, n - 1, "s" if n > 2 else ""]


## Volume-weighted centre of the hull boxes of the sections in `mask` (ship space).
func _section_centre(mask: int) -> Vector3:
	var lay := structure.layout
	var c := Vector3.ZERO
	var v := 0.0
	for i in lay.boxes.size():
		if mask & (1 << lay.box_section[i]) != 0:
			var b: AABB = lay.boxes[i]
			c += b.get_center() * b.get_volume()
			v += b.get_volume()
	return c / v if v > 0.0 else Vector3.ZERO


## Longest extent of the hull of the sections in `mask`.
func _section_extent(mask: int) -> float:
	var lay := structure.layout
	var bb := AABB()
	var first := true
	for i in lay.boxes.size():
		if mask & (1 << lay.box_section[i]) != 0:
			bb = lay.boxes[i] if first else bb.merge(lay.boxes[i])
			first = false
	return bb.get_longest_axis_size()


# --- Visuals ----------------------------------------------------------------

## Drive plumes, glows, anamorphic flare, light and cold-gas RCS plumes.
## Drive nodes are only touched when throttle or drive damage changes.
func _update_visuals(dt: float) -> void:
	if _rcs_fx != null:
		_rcs_fx.step(dt, _ang_accel_local, ctl_rcs)
	var t := _throttle_vis
	var drive_dmg := clampf(1.0 - module_eff("drive"), 0.0, 1.0)
	if t == _vis_throttle and absf(drive_dmg - _vis_drive_dmg) < 0.01:
		return
	_vis_throttle = t
	_vis_drive_dmg = drive_dmg
	var lit := t > 0.01
	if lit != _vis_lit:
		_vis_lit = lit
		for p in _plumes:
			p[0].visible = lit
			p[1].visible = lit
			if not lit:
				p[5].visible = false
		_drive_light.visible = lit
	if not lit:
		return
	var flare_t := clampf((t - 0.16) / 0.84, 0.0, 1.0)
	var show_flare := flare_t > 0.01
	for p in _plumes:
		var plume: MeshInstance3D = p[0]
		var glow: Sprite3D = p[1]
		var r: float = p[2]
		var dp: Vector3 = p[3]
		var flare: MeshInstance3D = p[5]
		var flare_mat: StandardMaterial3D = p[6]
		var plen := r * (7.0 + 26.0 * t)
		plume.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5) * Basis.from_scale(Vector3(1.0, plen, 1.0)), dp + Vector3(0, 0, plen * 0.5 + r * 0.1))
		glow.modulate = Color(1.0, 1.0, 1.0, clampf(0.45 + t * 0.85, 0.0, 1.0))
		flare.visible = show_flare
		if show_flare:
			var fw := r * (14.0 + 24.0 * flare_t)
			var fh := r * (0.24 + 0.26 * flare_t)
			flare.scale = Vector3(fw, fh, 1.0)
			var fe := pow(flare_t, 1.15) * (4.6 - drive_dmg * 1.5)
			flare_mat.albedo_color = Color(0.36 * fe, 0.70 * fe, 1.0 * fe, 1.0)
	_plume_mat.set_shader_parameter(&"intensity", clampf(0.32 + t * 0.68, 0.0, 1.05))
	_plume_mat.set_shader_parameter(&"throttle", t)
	_plume_mat.set_shader_parameter(&"damage", drive_dmg)
	_drive_light.light_energy = t * 7.5 * (1.0 - drive_dmg * 0.35)


func _log(text: String, severity: int) -> void:
	battle.log_event(text, severity, self)


# --- Geometry helpers --------------------------------------------------------

## Ray vs AABB. Returns Vector2(t_enter, t_exit); (-1,-1) if no hit.
static func ray_aabb(o: Vector3, d: Vector3, b: AABB) -> Vector2:
	# Slab test, unrolled per axis (hot: every round inside a hull's sphere).
	var lo := b.position
	var hi := b.end
	var tmin := -INF
	var tmax := INF
	if absf(d.x) < 1e-9:
		if o.x < lo.x or o.x > hi.x:
			return RAY_MISS
	else:
		var inv := 1.0 / d.x
		var t1 := (lo.x - o.x) * inv
		var t2 := (hi.x - o.x) * inv
		tmin = minf(t1, t2)
		tmax = maxf(t1, t2)
	if absf(d.y) < 1e-9:
		if o.y < lo.y or o.y > hi.y:
			return RAY_MISS
	else:
		var inv := 1.0 / d.y
		var t1 := (lo.y - o.y) * inv
		var t2 := (hi.y - o.y) * inv
		tmin = maxf(tmin, minf(t1, t2))
		tmax = minf(tmax, maxf(t1, t2))
		if tmin > tmax:
			return RAY_MISS
	if absf(d.z) < 1e-9:
		if o.z < lo.z or o.z > hi.z:
			return RAY_MISS
	else:
		var inv := 1.0 / d.z
		var t1 := (lo.z - o.z) * inv
		var t2 := (hi.z - o.z) * inv
		tmin = maxf(tmin, minf(t1, t2))
		tmax = minf(tmax, maxf(t1, t2))
		if tmin > tmax:
			return RAY_MISS
	if tmax < 0.0:
		return RAY_MISS
	return Vector2(maxf(tmin, 0.0), tmax)


static func ray_sphere(o: Vector3, d: Vector3, c: Vector3, r: float) -> float:
	var oc := o - c
	var b := oc.dot(d)
	var cc := oc.dot(oc) - r * r
	var h := b * b - cc
	if h < 0.0:
		return -1.0
	var t := -b - sqrt(h)
	if t < 0.0:
		t = -b + sqrt(h)
	return t


static func aabb_distance(b: AABB, p: Vector3) -> float:
	var q := p.clamp(b.position, b.end)
	return q.distance_to(p)


## Whether a shot from ship-space point `from` (outside the hull, e.g. a
## muzzle) along unit ship-space `dir` misses this ship's own drawn hull
## before reaching a target `reach` away (hull beyond the target doesn't
## matter: a torpedo closing on a flank has more hull behind it).
func hull_clear(from: Vector3, dir: Vector3, reach: float) -> bool:
	var tm := hull_tri if hull_tri != null else ShipBuilder.triangle_mesh(def)   # (the hull before it broke up)
	return tm.intersect_segment(from, from + dir * minf(reach, radius * 2.0)).is_empty()


## Nearest hull-box surface point to a ship-local point: [point, outward normal, box].
func surface_point(p: Vector3) -> Array:
	var best := INF
	var bp := p
	var bn := Vector3.UP
	var bb := AABB()
	for b in hull_boxes:
		var c := p.clamp(b.position, b.end)
		var d := c.distance_squared_to(p)
		if c == p:
			# Inside this box: push out through the nearest face.
			var n := _aabb_normal(p, b)
			var q := p
			for ax in 3:
				if n[ax] > 0.0:
					q[ax] = b.end[ax]
				elif n[ax] < 0.0:
					q[ax] = b.position[ax]
			c = q
			d = q.distance_squared_to(p)
		if d < best:
			best = d
			bp = c
			bn = _aabb_normal(c, b)
			bb = b
	return [bp, bn, bb]


## Seat for a flat surface mark of diameter `size` centred on ship-local `p`
## with outward normal `n`. Plating and greebles stand proud of the hull boxes,
## so the drawn mesh is sampled at the centre and around the rim and the mark
## is lifted to the highest sample. Returns [point, normal].
func visual_surface(p: Vector3, n: Vector3, size: float) -> Array:
	var tm := hull_tri
	if tm == null:
		return [p, n]
	var reach := maxf(4.0, length * 0.03)
	var ref := Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
	var u := ref.cross(n).normalized()
	var v := n.cross(u)
	var top := -INF
	var normal := n
	var r := size * 0.4
	for off in [Vector3.ZERO, u * r, -u * r, v * r, -v * r]:
		var q: Vector3 = p + off
		var hit := tm.intersect_segment(q + n * reach, q - n * reach)
		if hit.is_empty():
			continue
		var h: float = (hit.position - p).dot(n)
		if off == Vector3.ZERO:
			var hn: Vector3 = hit.normal
			normal = hn if hn.dot(n) >= 0.0 else -hn
		top = maxf(top, h)
	if top == -INF:
		return [p, n]
	return [p + n * top, normal]


## Shrinks and slides a round mark of diameter `size` centred at `p` so it stays
## on the box face with outward normal `n`. Returns [point, size].
static func fit_to_face(p: Vector3, n: Vector3, box: AABB, size: float) -> Array:
	if box.size == Vector3.ZERO:
		return [p, size]
	var s := size
	for ax in 3:
		if absf(n[ax]) < 0.5:
			s = minf(s, box.size[ax] * 0.9)
	var r := s * 0.5
	var q := p
	for ax in 3:
		if absf(n[ax]) < 0.5:
			q[ax] = clampf(p[ax], box.position[ax] + r, box.end[ax] - r)
	return [q, s]


## Outward normal of the face of `b` nearest `p` (first in -x,+x,-y,+y,-z,+z on ties).
static func _aabb_normal(p: Vector3, b: AABB) -> Vector3:
	var lo := p - b.position
	var hi := b.end - p
	var best := absf(lo.x)
	var n := Vector3.LEFT
	if absf(hi.x) < best:
		best = absf(hi.x)
		n = Vector3.RIGHT
	if absf(lo.y) < best:
		best = absf(lo.y)
		n = Vector3.DOWN
	if absf(hi.y) < best:
		best = absf(hi.y)
		n = Vector3.UP
	if absf(lo.z) < best:
		best = absf(lo.z)
		n = Vector3.FORWARD
	if absf(hi.z) < best:
		n = Vector3.BACK
	return n
