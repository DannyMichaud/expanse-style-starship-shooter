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
var sim_pos := Vector3.ZERO          # thread-safe cached world position
var sim_basis := Basis.IDENTITY      # thread-safe cached world basis
var sim_inv_basis := Basis.IDENTITY  # thread-safe cached inverse basis
var battle_idx := -1                 # index in battle.ships (assigned at spawn)
var _drawn_aabb := AABB()            # conservative bounds for every surviving hull triangle
var _pending_pdc_shots: Array = []   # [p, v, target_torp] queued by parallel PDC step
var _pending_pdc_claims: Array = []  # [PDC, new_uid, new_cl] queued by parallel PDC step
var _pending_rail_arcs: Array = []   # [Railgun] queued by parallel Railgun step
var _rf0 := PackedVector3Array()     # 6 lock-free directional rake caches (+X,-X,+Y,-Y,+Z,-Z)
var _rf1 := PackedVector3Array()
var _rf2 := PackedVector3Array()
var _rf3 := PackedVector3Array()
var _rf4 := PackedVector3Array()
var _rf5 := PackedVector3Array()
var _rake_until := PackedFloat32Array()
var _rake_want_mask := 0
var _ally_pri_scale := 1.45          # cached from pdc_net_node on main thread
var _net_spread_penalty := 1.5       # cached from pdc_net_node on main thread
var _net_active_cached := false      # cached pdc_network_active() for lock-free workers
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
# Multiplayer authoritative identity & squadron metadata (0/"" in single-player).
var net_id: int = 0
var net_remote: bool = false
var owner_peer_id: int = 0
var squadron_idx: int = 0
var squadron_name: String = ""

# --- Class stats
var max_accel: float
var ang_accel: float
var max_ang_vel: float
var rcs_accel: float
var armor: float
var hull_regen := 0.0
var radius: float
var crew_radius: float
var hull_boxes: Array[AABB] = []
var hull_bounds := AABB()   # union of hull_boxes: rejects most hit tests in one slab test
var armor_wear := PackedFloat32Array()   # six independent faces per box, +X, +Y, +Z, -X, -Y, -Z
var armor_mesh: TriangleMesh
var _wear_per_dmg := PackedFloat32Array()  # per hull box: mm worn per unit hit damage
var hull_tri: TriangleMesh  # drawn hull (plating, greebles): our own guns' line of fire (null for a tick after a breakup)
var structure: ShipStructure  # hull sections and the joints holding them together
var _box_sec := PackedInt32Array()   # per hull box: its structural section
var thrust_left := 1.0     # drive thrust left for the mass left, once sections are lost
var _aim_offset := Vector3.ZERO   # ship space: the centre of what is left of the hull, once broken up

# --- Components
var modules: Array[ShipModule] = []
var external_modules: Array[ShipModule] = []
var mod: Dictionary = {}
var _mod_reactor: ShipModule = null
var _mod_drive: ShipModule = null
var _mod_rcs_fore: ShipModule = null
var _mod_rcs_aft: ShipModule = null
var _mod_sensors: ShipModule = null
var _mod_cic: ShipModule = null
var magazines: Array[ShipModule] = []
var crew: Array[CrewMember] = []
var crew_sys: CrewSystem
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
var target_subsystem: String = "auto"
var target_aim_local: Vector3 = Vector3.ZERO
var target_has_custom_aim: bool = false
var target_aim_label: String = ""   # player subsystem priority: "auto", "reactor", "drive", "weapons", "cic"
enum PdcMode { NET_AUTO, FULL_AUTO, DEFENSIVE, MANUAL }
const PDC_MODE_LABEL := ["NET AUTO", "FULL AUTO", "DEFENSIVE", "MANUAL"]
var pdc_mode: int = PdcMode.NET_AUTO
var pdc_offensive := true
var pdc_net_node: PdcNetwork.Cluster = null
var pdc_manual_point := Vector3.ZERO
var pdc_manual_dir := Vector3.FORWARD
var pdc_manual_fire := false
var pdc_manual_override := false
var pdc_manual_snap := false
var pdc_manual_torp: Torpedo = null
var pdc_manual_ship: Ship = null
var pdc_manual_arcs := 0

# --- Status
var alive := true
var derelict := false             # out of the fight for good
var reactor_scrammed := false
var _breach_module: ShipModule
var _breach_load := 1.0         # fraction of the magazine present at ignition
var breach_timer := -1.0         # s until a runaway failure destroys the ship (-1 = none)
var breach_kind: String:
	get: return _breach_module.type if _breach_module != null else ""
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
var _tear_glow: MeshInstance3D      # hot edges where the hull tore (break_away)
var _plumes: Array = []          # [MeshInstance3D plume, Sprite3D glow, float radius, Vector3 nozzle, int section, MeshInstance3D flare, StandardMaterial3D flare_mat, OmniLight3D spill]
var _plume_mat: ShaderMaterial
var _rcs_fx: RcsFx
var _throttle_vis := 0.0
# Cached per-ship render transitions. Start with the high-detail setup state.
var _lod_far := false
var _lod_pdc := true
var _lod_rail := true
var _lod_rcs := true
var _lod_shadow := true
var _lod_plume_lo := false
var _vis_throttle := -1.0         # _throttle_vis the drive visuals last showed
var _vis_drive_dmg := -1.0        # drive damage last shown on the plume shader
var _vis_lit := true              # plumes, glows and drive light shown
var _vis_flare := false           # anamorphic flares currently visible
var _instanced_plumes := false    # true when ShipBuilder provides shared instanced drive shaders
var _plume_seed := 0.0
var _prev_face := Vector3.ZERO
var _ang_accel_local := Vector3.ZERO
var _rcs_idle_sq := 1e-4
var _rcs_tick := 0
var _ortho_tick := 0
var _pdcs_idle := false
var _rails_idle := false
var _pending_tri_mask := -1
var _boxes_ver := 1
var _ecm_base := 0.5
var lod_near := true              # visual LOD flag (managed by RenderLod): skips RCS/turret-pose/flash churn when false
var lod_drive_light := true       # visual LOD flag (managed by RenderLod): keeps OmniLight3D dark when false

static var _flare_mesh: QuadMesh
static var _drive_tint := Color(0.82 * 2.2, 0.92 * 2.2, 1.0 * 2.2, 1.0).srgb_to_linear()


func setup(p_def: Dictionary, p_name: String, p_battle: Node, p_team_id := -1) -> void:
	def = p_def
	class_id = def.id
	faction = def.faction
	if p_team_id >= 0:
		faction_id = p_team_id
	elif p_battle != null and p_battle.has_method("team_of_faction"):
		faction_id = p_battle.team_of_faction(faction)
	else:
		faction_id = 0 if faction == ShipDefs.FACTION_MCRN else 1
	ship_name = p_name
	name = p_name.replace(" ", "_")
	role = def.role
	length = def.length
	battle = p_battle
	# Spread the periodic scans over ticks by fleet slot, so a big battle
	# doesn't run every ship's scan on the same physics tick.
	var slot: int = battle.ships.size()
	var phase: float = fmod(slot * 0.618034, 1.0)
	_threat_timer = THREAT_PERIOD * phase
	_repair_timer = REPAIR_PERIOD * phase
	_rcs_tick = slot % 3
	_ortho_tick = slot & 15
	max_accel = def.max_g * G
	ang_accel = def.ang_accel
	# Exact match to RcsFx.DEADZONE (0.045) / 1.35 (~0.0333) so sub-deadzone jitter skips RcsFx.step().
	var rcs_min_a := maxf(ang_accel, 0.015) * 0.032
	_rcs_idle_sq = rcs_min_a * rcs_min_a
	max_ang_vel = def.max_ang_vel
	rcs_accel = def.rcs_g * G
	armor = def.armor
	hull_regen = float(def.get("hull_regen", 0.0))
	torpedoes_max = def.torpedoes
	stealth_range = def.get("stealth_range", 0.0)
	_ecm_base = float(def.get("ecm", 0.5))
	torpedoes_left = torpedoes_max
	crew_radius = 1.0 + length * 0.004

	var geo := ShipBuilder.get_geometry(def)
	hull_boxes = geo.hull_boxes
	hull_bounds = geo.hull_bounds
	armor_wear.resize(hull_boxes.size() * 6)
	armor_mesh = ShipBuilder.armor_mesh(def, (1 << geo.struct.sections.size()) - 1)
	armor_wear.fill(0.0)
	_wear_per_dmg.resize(hull_boxes.size())
	for i in hull_boxes.size():
		var s := hull_boxes[i].size
		_wear_per_dmg[i] = ARMOR_WEAR / maxf(2.0 * (s.x * s.y + s.y * s.z + s.z * s.x), 1.0)
	radius = geo.radius
	hull_mesh = MeshInstance3D.new()
	hull_mesh.mesh = geo.mesh
	_drawn_aabb = geo.mesh.get_aabb().grow(0.5)
	hull_tri = ShipBuilder.triangle_mesh(def)
	add_child(hull_mesh)
	_box_sec = geo.struct.box_section

	for md in def.modules:
		var m := ShipModule.new(md)
		modules.append(m)
		if m.external:
			external_modules.append(m)
		mod[m.id] = m
		_cond_total += CONDITION_WEIGHT.get(m.type, 0.0)
		if m.type == "magazine":
			magazines.append(m)
	_mod_reactor = mod.get("reactor")
	_mod_drive = mod.get("drive")
	_mod_rcs_fore = mod.get("rcs_fore")
	_mod_rcs_aft = mod.get("rcs_aft")
	_mod_sensors = mod.get("sensors")
	_mod_cic = mod.get("cic")
	_mag_share = int(ceil(float(torpedoes_max) / maxf(1.0, magazines.size())))
	structure = ShipStructure.new(self, geo.struct)

	var names: Array = ShipDefs.surnames_for(faction).duplicate()
	names.shuffle()
	var i := 0
	for cd in def.crew:
		# Keep the ship manifest index stable across losses and network updates.
		var c := CrewMember.new(names[i % names.size()], cd.role, _spread_crew_pos(cd.pos, i), faction)
		c.slot = i
		crew.append(c)
		if stations.has(cd.role) and stations[cd.role] == null:
			stations[cd.role] = c
			station_pos[cd.role] = c.pos
		i += 1
	_crew_total = crew.size()
	crew_sys = CrewSystem.new(self)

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
	_rake_until.resize(6)
	_rake_until.fill(-10.0)
	DamageModel.prepare_rake_geometry(self, _RAKE_FACE_DIRS)
	_build_drive_visuals(geo.drive_cores)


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


func _build_drive_visuals(cores: Dictionary[Vector3, Vector3]) -> void:
	_plume_seed = float(hash(ship_name) & 1023) * 0.017
	var sb: Script = ShipBuilder
	# WebGL2 (gl_compatibility) has known instance-uniform zeroing bugs on dynamic
	# meshes; use standard-uniform plume.gdshader + StandardMaterial3D flares on Web.
	_instanced_plumes = not OS.has_feature("web") and sb.has_method(&"epstein_plume_material")
	var inst_plume_mat: Material = null
	var inst_flare_mat: Material = null
	var inst_quad: Mesh = null
	if _instanced_plumes:
		inst_plume_mat = sb.call(&"epstein_plume_material")
		inst_flare_mat = sb.call(&"drive_flare_material")
		inst_quad = sb.call(&"unit_quad")
	else:
		_plume_mat = ShaderMaterial.new()
		_plume_mat.shader = preload("res://shaders/plume.gdshader")
		_plume_mat.set_shader_parameter(&"seed", _plume_seed)
		if _flare_mesh == null:
			_flare_mesh = QuadMesh.new()
			_flare_mesh.size = Vector2.ONE
	for di in def.drives.size():
		var d: Dictionary = def.drives[di]
		var r: float = d.radius
		var plume := MeshInstance3D.new()
		plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if _instanced_plumes:
			plume.mesh = sb.call(&"plume_mesh", r, false)
			plume.material_override = inst_plume_mat
			ShipBuilder.set_effect_parameter(plume, &"params", Vector4(0.32, 0.0, 0.0, _plume_seed))
		else:
			var cm := CylinderMesh.new()
			cm.top_radius = r * 0.52
			cm.bottom_radius = r * 1.65
			cm.height = 1.0
			cm.radial_segments = 20
			cm.rings = 10
			cm.cap_top = false
			cm.cap_bottom = false
			plume.mesh = cm
			plume.material_override = _plume_mat
		add_child(plume)
		var glow: Node3D
		if _instanced_plumes:
			var gm := MeshInstance3D.new()
			gm.mesh = inst_quad
			gm.material_override = inst_flare_mat
			gm.scale = Vector3(r * 2.6, r * 2.6, 1.0)
			ShipBuilder.set_effect_parameter(gm, &"source_phase", _plume_seed + d.pos.x * 0.091 + d.pos.y * 0.137)
			gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var glin := _drive_tint
			ShipBuilder.set_effect_parameter(gm, &"tint", Vector3(glin.r, glin.g, glin.b))
			glow = gm
		else:
			var gs := Sprite3D.new()
			gs.texture = ShipBuilder.glow_texture()
			gs.material_override = ShipBuilder.glow_sprite_material(Color(0.82, 0.92, 1.0), 2.2)
			gs.pixel_size = r * 2.6 / 128.0
			gs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			glow = gs
		glow.position = cores[d.pos]
		add_child(glow)
		# Long-range horizontal anamorphic blue flare streak at high throttle.
		var flare_mat: StandardMaterial3D = null
		var flare := MeshInstance3D.new()
		flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flare.position = glow.position
		flare.visible = false
		RenderLod.track_parent(flare, false)
		if _instanced_plumes:
			flare.mesh = inst_quad
			flare.material_override = inst_flare_mat
			ShipBuilder.set_effect_parameter(flare, &"tint", Vector3.ZERO)
		else:
			flare_mat = ShipBuilder.glow_sprite_material(Color(0.38, 0.68, 1.0), 1.6)
			flare_mat.billboard_keep_scale = true
			flare.mesh = _flare_mesh
			flare.material_override = flare_mat
		add_child(flare)
		# Illuminate each aperture from the bright column just outside its rim.
		# A source at the cluster centroid lights the empty space between bells.
		var spill := OmniLight3D.new()
		spill.light_color = Color(0.41, 0.68, 1.0)
		spill.omni_attenuation = 2.0
		spill.omni_range = r * 4.4
		spill.position = d.pos + Vector3.BACK * (0.72 * r)
		spill.light_energy = 0.0
		spill.visible = false
		RenderLod.track_parent(spill, false)
		spill.shadow_enabled = false
		add_child(spill)
		_plumes.append([plume, glow, r, d.pos, structure.layout.drive_section[di], flare, flare_mat, spill])
	_rcs_fx = RcsFx.new(self)


# --- Queries ----------------------------------------------------------------

func forward() -> Vector3:
	return -sim_basis.z


## Where to aim at this ship (world): its origin, or once it has broken up,
## the middle of what is left of it.
func aim_point() -> Vector3:
	return sim_pos if _aim_offset == Vector3.ZERO else sim_pos + sim_basis * _aim_offset


## Best functional module matching a subsystem priority category
## ("reactor", "drive", "weapons", "cic"), or null if "auto" or none functional.
func subsystem_module(subsys: String) -> ShipModule:
	if subsys == "auto" or subsys.is_empty():
		return null
	if subsys == "reactor":
		return _mod_reactor if (_mod_reactor != null and _mod_reactor.functional()) else null
	if subsys == "drive":
		return _mod_drive if (_mod_drive != null and _mod_drive.functional()) else null
	var best: ShipModule = null
	var best_score: float = -1.0
	if subsys == "weapons":
		for m: ShipModule in modules:
			if not m.functional():
				continue
			var pri: float = 0.0
			if m.type == "railgun":
				pri = 3.0
			elif m.type == "magazine":
				pri = 2.0 if torpedoes_left > 0 else 0.5
			elif m.type == "pdc":
				pri = 1.0
			else:
				continue
			var score: float = pri + (1.0 - m.frac()) * 0.4
			if score > best_score:
				best_score = score
				best = m
	elif subsys == "cic":
		for m: ShipModule in modules:
			if not m.functional():
				continue
			var pri: float = 0.0
			if m.type == "cic":
				pri = 2.0
			elif m.type == "sensors":
				pri = 1.0
			else:
				continue
			var score: float = pri + (1.0 - m.frac()) * 0.4
			if score > best_score:
				best_score = score
				best = m
	return best


## Ship-local aim point for a subsystem, structural area ("bow", "midship",
## "aft", "joints"), or pinned custom point ("custom"). Returns Vector3.INF
## if "auto" or unavailable.
func area_aim_local(subsys: String, custom_local := Vector3.ZERO, has_custom := false) -> Vector3:
	if subsys == "auto" or subsys.is_empty():
		return Vector3.INF
	if subsys == "custom":
		if not has_custom or hull_boxes.is_empty():
			return Vector3.INF
		return custom_local.clamp(hull_bounds.position, hull_bounds.end)
	if subsys == "bow" or subsys == "aft" or subsys == "midship":
		if hull_boxes.is_empty():
			return Vector3.INF
		var best_b: AABB = hull_boxes[0]
		if subsys == "bow":
			var best_z := INF
			for b in hull_boxes:
				var cz := b.get_center().z
				if cz < best_z:
					best_z = cz
					best_b = b
		elif subsys == "aft":
			var best_z := -INF
			for b in hull_boxes:
				var cz := b.get_center().z
				if cz > best_z:
					best_z = cz
					best_b = b
		else:
			var mid_z := hull_bounds.get_center().z
			var best_d := INF
			for b in hull_boxes:
				var dz := absf(b.get_center().z - mid_z)
				if dz < best_d:
					best_d = dz
					best_b = b
		return best_b.get_center()
	if subsys == "joints":
		if structure == null or structure.joints.is_empty():
			return Vector3.INF
		var best_j: ShipStructure.Joint = null
		var best_f := INF
		for j in structure.joints:
			if j.broken:
				continue
			var f := j.frac()
			if f < best_f:
				best_f = f
				best_j = j
		return best_j.region.get_center() if best_j != null else Vector3.INF
	var m: ShipModule = subsystem_module(subsys)
	return m.aabb.get_center() if m != null else Vector3.INF


## World-space aim point for a targeted subsystem, hull area, or pinned spot.
## Optical hull areas ("bow"/"midship"/"aft"/"custom") only require basic
## tracking; internal subsystems ("reactor"/"drive"/"weapons"/"cic"/"joints")
## require sensor quality > 0.35.
func aim_point_for(subsys: String, sensor_qual: float = 1.0, custom_local := Vector3.ZERO, has_custom := false) -> Vector3:
	if subsys != "auto" and not subsys.is_empty():
		var optical := subsys == "bow" or subsys == "midship" or subsys == "aft" or subsys == "custom"
		if (optical and sensor_qual > 0.05) or (not optical and sensor_qual > 0.35):
			var lp := area_aim_local(subsys, custom_local, has_custom)
			if lp != Vector3.INF:
				return position + global_basis * lp
	return aim_point()


func is_out() -> bool:
	return not alive or derelict


func power() -> float:
	if not alive or reactor_scrammed or _mod_reactor == null:
		return 0.0
	return _mod_reactor.efficiency()


func module_eff(id: String) -> float:
	var m: ShipModule = mod.get(id)
	return m.efficiency() if m != null else 1.0


## 0.0 = unmanned / in transit, ~0.6..1.15 = manned (scaled by skill, condition & command).
func station_factor(station: String) -> float:
	if crew_sys != null:
		return crew_sys.station_factor(station)
	var c: CrewMember = stations.get(station)
	if c == null or not c.capable():
		return 0.0
	var f := 1.0 if c.base_role == station else float(def.tech.stand_in)
	if c.hp < 75.0:
		f *= 0.85
	return f


## Effective weapons-control staffing (0.0 = nobody able to fire).
## Tactical/gunner is primary; captain backs it up at 75%; if both are down or
## in transit, the pilot slaves weapons to the helm at 55% (prevents sole-pilot lock).
func weapons_station_factor() -> float:
	var g := station_factor("gunner")
	if g > 0.0:
		return g
	var c := station_factor("captain")
	if c > 0.0:
		return c * 0.75
	var p := station_factor("pilot")
	if p > 0.0:
		return p * 0.55
	return 0.0


func is_helm_slaved_weapons() -> bool:
	return station_factor("gunner") <= 0.0 and station_factor("captain") <= 0.0 and station_factor("pilot") > 0.0


func thrust_factor() -> float:
	var pilot := crew_sys._pilot_factor if crew_sys != null else station_factor("pilot")
	if pilot <= 0.0:
		return 0.0
	return drive_capability() * clampf(0.75 + 0.25 * pilot, 0.7, 1.05)


## Thrust the hardware could deliver, ignoring whether anyone is at the helm
## (a blacked-out pilot is a temporary problem, a wrecked drive is not).
func drive_capability() -> float:
	if not alive or derelict or reactor_scrammed or _mod_reactor == null:
		return 0.0
	var p := _mod_reactor.efficiency()
	if p <= 0.0:
		return 0.0
	var eng := (0.92 + 0.08 * crew_sys._eng_factor) if crew_sys != null else 1.0
	var deff := _mod_drive.efficiency() if _mod_drive != null else 1.0
	return deff * minf(1.0, p * 1.2) * thrust_left * eng


func max_accel_now() -> float:
	return max_accel * thrust_factor()


func turn_alpha() -> float:
	if not alive or derelict:
		return 0.0
	var rf := _mod_rcs_fore.efficiency() if _mod_rcs_fore != null else 1.0
	var ra := _mod_rcs_aft.efficiency() if _mod_rcs_aft != null else 1.0
	var rcs := (rf + ra) * 0.5
	var pilot := crew_sys._pilot_factor if crew_sys != null else station_factor("pilot")
	var pf := 0.3 if pilot <= 0.0 else clampf(0.65 + 0.35 * pilot, 0.6, 1.08)
	return ang_accel * rcs * pf


func sensor_quality() -> float:
	var gf := crew_sys._gunner_factor if crew_sys != null else station_factor("gunner")
	var gun := 0.92 + 0.08 * clampf(gf, 0.0, 1.2)
	var seff := _mod_sensors.efficiency() if _mod_sensors != null else 1.0
	var ceff := _mod_cic.efficiency() if _mod_cic != null else 1.0
	return maxf(0.25, seff * (0.6 + 0.4 * ceff) * gun)


## Electronic warfare strength against incoming torpedo seekers (0..~1):
## the class's jamming suite, run from the sensor array by the tactical station.
func ecm_strength() -> float:
	if not alive or reactor_scrammed or _mod_reactor == null or _mod_reactor.efficiency() <= 0.0:
		return 0.0
	var seff := _mod_sensors.efficiency() if _mod_sensors != null else 1.0
	var gf := crew_sys._gunner_factor if crew_sys != null else station_factor("gunner")
	return _ecm_base * seff * (0.4 + 0.6 * gf)


func crew_capable_count() -> int:
	if crew_sys != null:
		return crew_sys._capable_count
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


## Plate wear stays on the struck side, even when a section detaches.
static func _plate_index(i: int, n: Vector3) -> int:
	var axis := n.abs().max_axis_index()
	return i * 6 + axis + (3 if n[axis] < 0.0 else 0)


func plate(i: int, n: Vector3) -> float:
	return maxf(0.0, armor - armor_wear[_plate_index(i, n)])


func wear_armor(i: int, n: Vector3, dmg: float) -> void:
	var face := _plate_index(i, n)
	armor_wear[face] = minf(armor, armor_wear[face] + dmg * _wear_per_dmg[i])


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


func pdc_network_active() -> bool:
	return (pdc_mode == PdcMode.NET_AUTO or pdc_mode == PdcMode.DEFENSIVE) and pdc_net_node != null


func set_pdc_mode(mode: int) -> void:
	var next := clampi(mode, PdcMode.NET_AUTO, PdcMode.MANUAL)
	if next == pdc_mode:
		return
	pdc_mode = next
	pdc_offensive = (pdc_mode == PdcMode.NET_AUTO or pdc_mode == PdcMode.FULL_AUTO)
	if pdc_mode == PdcMode.MANUAL or pdc_mode == PdcMode.FULL_AUTO:
		release_pdc_claims()
	pdc_manual_override = false
	if pdc_mode != PdcMode.MANUAL:
		pdc_manual_fire = false
		pdc_manual_snap = false
		pdc_manual_torp = null
		pdc_manual_ship = null
		pdc_manual_arcs = 0
	_pdcs_idle = false
	_threat_timer = 0.0


func release_pdc_claims() -> void:
	for p in pdcs:
		p.release_network_claim()


const _RAKE_FACE_DIRS: Array[Vector3] = [
	Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD
]


static func _rake_face_index(local_from: Vector3) -> int:
	var ax := absf(local_from.x)
	var ay := absf(local_from.y)
	var az := absf(local_from.z)
	if ax >= ay and ax >= az:
		return 0 if local_from.x >= 0.0 else 1
	if ay >= az:
		return 2 if local_from.y >= 0.0 else 3
	return 4 if local_from.z >= 0.0 else 5


func _get_rake_face(fi: int) -> PackedVector3Array:
	match fi:
		0: return _rf0
		1: return _rf1
		2: return _rf2
		3: return _rf3
		4: return _rf4
		_: return _rf5


func _set_rake_face(fi: int, pts: PackedVector3Array) -> void:
	match fi:
		0: _rf0 = pts
		1: _rf1 = pts
		2: _rf2 = pts
		3: _rf3 = pts
		4: _rf4 = pts
		_: _rf5 = pts


## Rebuilds up to `budget` requested 6-face PDC rake caches on the main thread
## (staggered per ship) so worker threads read lock-free PackedVector3Arrays.
## Returns the number of faces rebuilt.
func rebuild_rake_faces(now: float, budget := 6) -> int:
	var mask := _rake_want_mask
	if mask == 0 or not alive or budget <= 0:
		_rake_want_mask = 0
		return 0
	var reach_d := radius * 2.0 + 50.0
	var built := 0
	var jitter := fmod(float(maxi(battle_idx, 0)) * 0.618034, 0.8)
	for fi in 6:
		var bit := 1 << fi
		if (mask & bit) == 0:
			continue
		if now < _rake_until[fi] and not _get_rake_face(fi).is_empty():
			mask &= ~bit
			continue
		if built >= budget:
			break
		var rpts := DamageModel.rake_points(self, _RAKE_FACE_DIRS[fi] * reach_d, PDC.PEN, 10)
		var packed := PackedVector3Array()
		packed.resize(rpts.size() * 2)
		for k in rpts.size():
			var slot: Array = rpts[k]
			packed[k * 2] = slot[0]
			packed[k * 2 + 1] = slot[1]
		_set_rake_face(fi, packed)
		_rake_until[fi] = now + 2.5 + jitter
		mask &= ~bit
		built += 1
	_rake_want_mask = mask
	return built


## Where PDC mount `mount_idx` rakes `target` (world).
func pdc_aim(target: Ship, mount_idx: int = 0, parallel := false) -> Vector3:
	var btime: float = float(battle.time)
	if target_subsystem != "auto":
		var optical := target_subsystem == "bow" or target_subsystem == "midship" or target_subsystem == "aft" or target_subsystem == "custom"
		var sq := sensor_quality()
		if (optical and sq > 0.05) or (not optical and sq > 0.35):
			var lp := target.area_aim_local(target_subsystem, target_aim_local, target_has_custom_aim)
			if lp != Vector3.INF:
				var micro := sin(btime * 2.6 + float(mount_idx) * 1.9) * minf(target.length * 0.04, 3.5)
				var st_lp := (lp + Vector3(0.0, 0.0, micro)).clamp(target.hull_bounds.position, target.hull_bounds.end)
				return target.sim_pos + target.sim_basis * st_lp
	var local_from := target.sim_inv_basis * (sim_pos - target.sim_pos)
	var fi := _rake_face_index(local_from)
	var pts := target._get_rake_face(fi)
	if pts.is_empty():
		if not parallel:
			target._rake_want_mask |= (1 << fi)
			target.rebuild_rake_faces(btime, 1)
			pts = target._get_rake_face(fi)
		if pts.is_empty():
			return target.aim_point()
	var n_pairs := pts.size() >> 1
	var pair_idx := (mount_idx + int(btime * 0.65)) % n_pairs
	var pa := pts[pair_idx << 1]
	var pb := pts[(pair_idx << 1) + 1]
	var sweep_t := 0.5 + 0.5 * sin(btime * 2.4 + float(mount_idx) * 1.7)
	return target.sim_pos + target.sim_basis * pa.lerp(pb, sweep_t)


static func _still_working(what: Variant) -> bool:
	if what is ShipModule:
		return what.functional()
	if what is CrewMember:
		return what.capable()
	return false


func time() -> float:
	return battle.time


# --- Simulation step --------------------------------------------------------

func _exit_tree() -> void:
	if _pending_tri_mask >= 0:
		ShipBuilder.section_tri(def, _pending_tri_mask, true)
		_pending_tri_mask = -1


func step(dt: float) -> void:
	step_body(dt)
	step_weapons_parallel(dt, false)
	commit_weapons_and_visuals(dt, false)


## Phase 1a (main thread): pending breakup tri-mesh, crew & breach timer.
func step_body_serial(dt: float) -> void:
	if hull_tri == null:   # rebuilt on a worker since the breakup
		hull_tri = ShipBuilder.section_tri(def, structure.attached, true)
		_pending_tri_mask = -1
	if not alive:
		if crew_sys._any_breach:
			crew_sys._update_atmosphere(dt)
		return
	if crew_sys.advance(dt, g_load, is_player):
		crew_sys.update_stations(0.0)
	_repair_timer -= dt
	if _repair_timer <= 0.0:
		crew_sys.update_repairs(0.0)
	if breach_timer >= 0.0:
		_update_breach(dt)


## Phase 1b (worker-thread-safe): pure Newtonian rotation & translation math.
## Writes sim_pos / sim_basis / sim_inv_basis without touching Node3D transforms.
func step_kinematics_parallel(dt: float) -> void:
	var cur_pos := sim_pos
	var cur_basis := sim_basis
	prev_position = cur_pos
	if not alive:
		var new_pos_f := cur_pos + velocity * dt
		var w_sq := ang_vel.length_squared()
		if w_sq > 1e-10:
			var w_len := sqrt(w_sq)
			cur_basis = Basis(ang_vel / w_len, w_len * dt) * cur_basis
		accel = Vector3.ZERO
		g_load = 0.0
		sim_pos = new_pos_f
		sim_basis = cur_basis
		sim_inv_basis = cur_basis.transposed()
		return
	if derelict:
		ctl_burn_g = 0.0
		ctl_rcs = Vector3.ZERO
		ctl_steer = false
	var pilot := crew_sys._pilot_factor
	var p := 0.0
	if not derelict and not reactor_scrammed and _mod_reactor != null:
		p = _mod_reactor.efficiency()
	var rf := _mod_rcs_fore.efficiency() if _mod_rcs_fore != null else 1.0
	var ra := _mod_rcs_aft.efficiency() if _mod_rcs_aft != null else 1.0
	var rcs_eff := (rf + ra) * 0.5
	var gb := _update_rotation(dt, cur_basis, pilot, rcs_eff)
	var new_pos := _update_translation(dt, gb, cur_pos, pilot, p, rcs_eff)
	sim_pos = new_pos
	sim_basis = gb
	sim_inv_basis = gb.transposed()


## Combined single-thread Phase 1 (used for small fleets / standalone step).
func step_body(dt: float) -> void:
	step_body_serial(dt)
	step_kinematics_parallel(dt)
	transform = Transform3D(sim_basis, sim_pos)


## Phase 2 (worker-thread-safe when `parallel == true`): threat scans, railgun charge/slew & PDC targeting/ballistics.
func step_weapons_parallel(dt: float, parallel := true) -> void:
	if not alive:
		return
	if parallel:
		if not _pending_pdc_shots.is_empty():
			_pending_pdc_shots.clear()
		if not _pending_pdc_claims.is_empty():
			_pending_pdc_claims.clear()
		if not _pending_rail_arcs.is_empty():
			_pending_rail_arcs.clear()
	_threat_timer -= dt
	if _threat_timer <= 0.0:
		_threat_timer += THREAT_PERIOD
		_compute_threats(sim_pos, velocity)
	if not _rails_idle and not railguns.is_empty():
		Railgun.update_all(railguns, dt, sim_basis, sim_inv_basis, parallel)
	if not pdcs.is_empty():
		if not _pdcs_idle or pdc_mode == PdcMode.MANUAL or pdc_manual_override or not threats.is_empty() or (pdc_offensive and not close_enemies.is_empty()):
			PDC.update_all(pdcs, dt, sim_basis, sim_pos, true, parallel)


## Phase 3 (main thread, deterministic order): commit queued PDC claims/shots, rail arcs, turret poses, torpedoes & drive visuals.
func commit_weapons_and_visuals(dt: float, from_parallel := true) -> void:
	if not alive:
		return
	if from_parallel:
		if not _pending_rail_arcs.is_empty():
			var fx: Effects = battle.effects
			for r: Railgun in _pending_rail_arcs:
				fx.rail_charging(r)
			_pending_rail_arcs.clear()
		if not _pending_pdc_claims.is_empty():
			for cl_req: Array in _pending_pdc_claims:
				(cl_req[0] as PDC).apply_network_claim(int(cl_req[1]), cl_req[2])
			_pending_pdc_claims.clear()
		if not _pending_pdc_shots.is_empty():
			var projs: ProjectileManager = battle.projectiles
			for sh_req: Array in _pending_pdc_shots:
				projs.spawn_pdc(sh_req[0], sh_req[1], self, sh_req[2])
			_pending_pdc_shots.clear()
		if lod_near:
			for r in railguns:
				if r._pose_dirty_vis:
					r.commit_visuals()
			for p in pdcs:
				if p._pose_dirty_vis or p.firing:
					p.commit_visuals()
	# Request 6-face rake caches on main thread for targets our PDCs are engaging/approaching.
	if pdc_offensive and not pdcs.is_empty():
		# Idle means every mount is parked. The ship-level list below
		# still requests caches before any mount has acquired a target.
		if not _pdcs_idle:
			var last_t: Ship = null
			for p in pdcs:
				var ts := p.target_ship
				if ts != null and ts != last_t and ts.alive:
					last_t = ts
					var lf := ts.sim_inv_basis * (sim_pos - ts.sim_pos)
					ts._rake_want_mask |= (1 << _rake_face_index(lf))
		if not close_enemies.is_empty():
			var ce_n := mini(close_enemies.size(), 3)
			for ci in ce_n:
				var ce: Ship = close_enemies[ci]
				if ce.alive:
					var lf := ce.sim_inv_basis * (sim_pos - ce.sim_pos)
					ce._rake_want_mask |= (1 << _rake_face_index(lf))
	for i in tube_cd.size():
		var cd := tube_cd[i]
		if cd > 0.0:
			tube_cd[i] = maxf(0.0, cd - dt)
	if not torp_queue.is_empty():
		var t: float = battle.time
		var i := 0
		# Availability is shared by the queue and can change on launch.
		var available := can_launch_torpedo()
		while i < torp_queue.size():
			var q: Dictionary = torp_queue[i]
			var tgt: Ship = q.target
			# Drop birds that can't go (target gone, magazines out, nobody on the
			# weapons) rather than holding them until conditions change.
			if tgt == null or tgt.is_out() or not available:
				torp_queue.remove_at(i)
				continue
			if t >= q.at and launch_torpedo(tgt):
				torp_queue.remove_at(i)
				if i < torp_queue.size():
					available = can_launch_torpedo()
				continue
			i += 1
	_update_visuals(dt)


func _integrate_free(dt: float, gb: Basis, cur_pos: Vector3) -> void:
	var new_pos := cur_pos + velocity * dt
	var w_sq := ang_vel.length_squared()
	if w_sq > 1e-10:
		var w_len := sqrt(w_sq)
		gb = Basis(ang_vel / w_len, w_len * dt) * gb
	global_transform = Transform3D(gb, new_pos)
	accel = Vector3.ZERO
	g_load = 0.0


func _update_rotation(dt: float, gb: Basis, pilot: float, rcs_eff: float) -> Basis:
	var alpha := 0.0
	if not derelict:
		var pf := 0.3 if pilot <= 0.0 else clampf(0.65 + 0.35 * pilot, 0.6, 1.08)
		alpha = ang_accel * rcs_eff * pf
	var desired_w := ang_vel
	if ctl_steer and alpha > 0.0:
		desired_w = Vector3.ZERO
		var fwd := -gb.z
		var cf_sq := ctl_face.length_squared()
		var tgt := ctl_face if absf(cf_sq - 1.0) < 1e-4 else (ctl_face / sqrt(cf_sq) if cf_sq > 1e-12 else Vector3.FORWARD)
		var axis := fwd.cross(tgt)
		var s := axis.length()
		var c := fwd.dot(tgt)
		var err := Vector3.ZERO
		if s < 1e-6:
			if c < 0.0:
				err = gb.y * PI
		else:
			err = axis * (atan2(s, c) / s)
		var up_des := ctl_up - tgt * ctl_up.dot(tgt)
		var up_sq := up_des.length_squared()
		if up_sq > 1e-6:
			var roll := gb.y.signed_angle_to(up_des / sqrt(up_sq), fwd)
			err += fwd * roll * (1.0 if s < 0.5 else 0.3)
		var e_sq := err.length_squared()
		if e_sq > 1e-10:
			var e := sqrt(e_sq)
			var spd := minf(max_ang_vel, minf(sqrt(2.0 * alpha * e * 0.85), e * 5.0))
			desired_w = err * (spd / e)
		# Feed-forward the commanded direction's own rotation (tracking a
		# moving lead point) so the nose doesn't lag behind it.
		if _prev_face != Vector3.ZERO and dt > 0.0:
			var ff := _prev_face.cross(tgt) / dt
			if ff.length_squared() < max_ang_vel * max_ang_vel:
				desired_w += ff
		_prev_face = tgt
	else:
		_prev_face = Vector3.ZERO
	var dw := desired_w - ang_vel
	var max_dw := alpha * dt
	var dw_sq := dw.length_squared()
	if dw_sq > max_dw * max_dw:
		dw *= max_dw / sqrt(dw_sq)
	ang_vel += dw
	if dw_sq > 1e-14:
		_ang_accel_local = gb.transposed() * (dw / maxf(dt, 1e-4))
	else:
		_ang_accel_local = Vector3.ZERO
	var w_sq := ang_vel.length_squared()
	if w_sq > 1e-12:
		var w_len := sqrt(w_sq)
		gb = Basis(ang_vel / w_len, w_len * dt) * gb
		_ortho_tick = (_ortho_tick + 1) & 15
		if _ortho_tick == 0:
			gb = gb.orthonormalized()
	return gb


func _update_translation(dt: float, gb: Basis, cur_pos: Vector3, pilot: float, p: float, rcs_eff: float) -> Vector3:
	var a := Vector3.ZERO
	var burn := 0.0
	if ctl_burn_g > 0.0 and pilot > 0.0 and p > 0.0:
		var eng := 0.92 + 0.08 * crew_sys._eng_factor
		var deff := _mod_drive.efficiency() if _mod_drive != null else 1.0
		var amax := max_accel * deff * minf(1.0, p * 1.2) * thrust_left * eng * clampf(0.75 + 0.25 * pilot, 0.7, 1.05)
		burn = minf(ctl_burn_g * G, amax)
		if burn > 0.0:
			a = -gb.z * burn
	if ctl_rcs != Vector3.ZERO and p > 0.0 and pilot > 0.0:
		a += gb * ctl_rcs.limit_length(1.0) * (rcs_accel * rcs_eff)
	velocity += a * dt
	var new_pos := cur_pos + velocity * dt
	accel = a
	g_load = a.length() / G if a != Vector3.ZERO else 0.0
	drive_g = burn / G
	var target_thr := burn / maxf(max_accel, 0.01)
	if absf(target_thr - _throttle_vis) < 0.001:
		_throttle_vis = target_thr
	else:
		_throttle_vis = lerpf(_throttle_vis, target_thr, minf(1.0, dt * 6.0))
	return new_pos


func _update_weapons(dt: float, gb: Basis, pos: Vector3) -> void:
	sim_basis = gb
	sim_pos = pos
	sim_inv_basis = gb.transposed()
	step_weapons_parallel(dt, false)
	commit_weapons_and_visuals(dt, false)


static func _cmp_threat(a: Array, b: Array) -> bool:
	return a[0] < b[0]


func _compute_threats(pos := Vector3.ZERO, vel := Vector3.ZERO) -> void:
	if pos == Vector3.ZERO and vel == Vector3.ZERO:
		pos = sim_pos
		vel = velocity
	if not threats.is_empty():
		threats.clear()
	if not pdc_assign.is_empty():
		pdc_assign.clear()
	incoming = 0
	var fid := faction_id
	var tp_pos: PackedVector3Array = battle.tp_pos
	var tn := tp_pos.size()
	if tn > 0:
		var use_net := _net_active_cached
		var self_bi := battle_idx
		var protect_bi := -1
		if ai != null and ai._ord_protect != null:
			protect_bi = ai._ord_protect.battle_idx
		var ally_scale := _ally_pri_scale
		var tp_vel: PackedVector3Array = battle.tp_vel
		var tp_fac: PackedInt32Array = battle.tp_fac
		var tp_tgt: PackedInt32Array = battle.tp_tgt_idx
		var tp_list: Array = battle.tp_list
		var sh_pos: PackedVector3Array = battle.sh_pos
		var sh_vel: PackedVector3Array = battle.sh_vel
		var sh_fac: PackedInt32Array = battle.sh_fac
		var sh_out: PackedByteArray = battle.sh_out
		var sh_vip: PackedFloat32Array = battle.sh_vip_w
		for ti in tn:
			if tp_fac[ti] == fid:
				continue
			var tpos := tp_pos[ti]
			var rel := tpos - pos
			var d2 := rel.length_squared()
			var tgt_i := tp_tgt[ti]
			var aimed := tgt_i == self_bi and self_bi >= 0
			if d2 > 64000000.0:   # 8000^2
				if aimed and d2 < 3600000000.0:   # 60000^2
					incoming += 1
				continue
			var d := sqrt(d2)
			if aimed:
				incoming += 1
			var tvel := tp_vel[ti]
			var pri := INF
			if aimed:
				var closing := -(tvel - vel).dot(rel) / maxf(d, 1.0)
				pri = d / maxf(closing, 100.0)
				if use_net and d < 2500.0:
					pri *= 0.85
			elif tgt_i >= 0 and sh_out[tgt_i] == 0 and sh_fac[tgt_i] == fid:
				var vrel := tpos - sh_pos[tgt_i]
				var vd := vrel.length()
				var vclosing := -(tvel - sh_vel[tgt_i]).dot(vrel) / maxf(vd, 1.0)
				if vclosing <= 0.0:
					var sclosing := -(tvel - vel).dot(rel) / maxf(d, 1.0)
					if sclosing > 0.0:
						pri = (d / maxf(sclosing, 100.0)) * 2.2
				else:
					var tgo_v := vd / maxf(vclosing, 100.0)
					var factor := 1.08 if tgt_i == protect_bi else 1.8
					if use_net:
						var net_factor := ally_scale / sh_vip[tgt_i]
						if vd > 2200.0:
							net_factor *= 0.90
						factor = minf(factor, net_factor)
					pri = tgo_v * factor
			else:
				var sclosing := -(tvel - vel).dot(rel) / maxf(d, 1.0)
				if sclosing > 0.0:
					pri = (d / maxf(sclosing, 100.0)) * 2.0
			if pri < INF:
				threats.append([pri, tp_list[ti], ti])
		if threats.size() > 1:
			threats.sort_custom(_cmp_threat)
	# Offensive PDC candidates until the next scan.
	if not close_enemies.is_empty():
		close_enemies.clear()
	if not pdc_offensive or pdcs.is_empty():
		return
	var reach := PDC.RANGE_SHIP + radius + 50.0
	var index: ShipIndex = battle.index
	var efac := 1 - fid
	var epos: PackedVector3Array = index.seen_pos[efac]
	var evel: PackedVector3Array = index.seen_vel[efac]
	var erad: PackedFloat32Array = index.seen_rad[efac]
	var eships: Array = index.seen[efac]
	var broad_r := reach + index.max_radius * 0.5 + (index.max_speed + velocity.length()) * THREAT_PERIOD * 1.2 + 250.0
	var broad_r2 := broad_r * broad_r
	for ei in epos.size():
		var d2 := epos[ei].distance_squared_to(pos)
		if d2 >= broad_r2:
			continue
		var base_r := reach + erad[ei] * 0.5
		var dv := evel[ei] - vel
		var r_hi := base_r + (absf(dv.x) + absf(dv.y) + absf(dv.z)) * THREAT_PERIOD
		if d2 >= r_hi * r_hi:
			continue
		var r := base_r + dv.length() * THREAT_PERIOD
		if d2 < r * r:
			close_enemies.append(eships[ei])


## Whether this ship can launch at all right now (ignoring tube reload).
func can_launch_torpedo() -> bool:
	if is_out() or torpedoes_left <= 0 or tubes.is_empty():
		return false
	if weapons_station_factor() <= 0.0:
		return false
	for m in magazines:
		if m.functional():
			return true
	return false


## Specific reason torpedoes cannot launch right now ("" if ready to launch).
func torpedo_block_reason() -> String:
	if is_out():
		return "Ship disabled"
	if tubes.is_empty():
		return "No torpedo tubes intact"
	if torpedoes_left <= 0:
		return "Torpedo magazine empty"
	if weapons_station_factor() <= 0.0:
		return "Bridge crew down — no one at helm or tactical"
	for m in magazines:
		if m.functional():
			return ""
	return "Torpedo magazines destroyed"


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
	crew_sys.update_crew(dt)


func _update_stations(dt: float) -> void:
	crew_sys.update_stations(dt)


func _update_repairs(dt: float) -> void:
	crew_sys.update_repairs(dt)
	# Laconian carbon-silicate self-healing hulls actively mend plating & attached modules.
	if hull_regen > 0.0 and alive and not derelict:
		var wear_heal := hull_regen * 3.5 * dt
		for i in armor_wear.size():
			if armor_wear[i] > 0.0:
				armor_wear[i] = maxf(0.0, armor_wear[i] - wear_heal)
		var mod_heal := hull_regen * 5.0 * dt
		for m in modules:
			if not m.detached and m.hp > 0.0 and m.hp < m.max_hp:
				m.hp = minf(m.max_hp, m.hp + mod_heal)
		if structure != null:
			for j in structure.joints:
				if j.hp > 0.0 and j.hp < j.max_hp:
					j.hp = minf(j.max_hp, j.hp + hull_regen * 18.0 * dt)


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
	release_pdc_claims()
	pdc_net_node = null
	pdc_manual_fire = false
	pdc_manual_override = false
	_log(text, 3)
	battle.on_ship_out(self, last_attacker if is_instance_valid(last_attacker) else null, reason)


## Delayed catastrophic system loss. Only failed joints can sever sections.
func _start_breach(m: ShipModule, secs: float, load_fraction := 1.0) -> void:
	if breach_timer < 0.0 or secs < breach_timer:
		breach_timer = secs
		_breach_module = m
		_breach_load = load_fraction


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
	var sp := sim_pos
	var inv_b := sim_inv_basis
	var la := inv_b * (p0 - prev_position)
	var lb := inv_b * (p1 - sp)
	return armor_hit(la, lb)


## Ship-space plating contact, also used to check the exit side from outside.
func armor_hit(la: Vector3, lb: Vector3) -> Dictionary:
	return Ballistics.sweep_plating(la, lb, hull_boxes, hull_bounds, armor_mesh)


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
	if alive:
		last_damage_time = battle.time
		last_attacker = source
		reveal()
	var rep := DamageModel.kinetic(self, hit, pen, dmg, spall, spall_len, spall_dmg, source)
	structure.flush()
	return rep


func take_blast(local_point: Vector3, blast_radius: float, dmg: float, source: Ship) -> Array:
	if alive:
		last_damage_time = battle.time
		last_attacker = source
		reveal()
	var rep := DamageModel.blast(self, local_point, blast_radius, dmg, source)
	structure.flush()
	return rep


func damage_module(m: ShipModule, amount: float, source: Ship, report: Array) -> void:
	if is_player and battle.tutorial != null and battle.tutorial.chapter_idx < 11:
		amount = minf(amount, maxf(0.0, m.hp - m.max_hp * 0.45))
	var was := m.state()
	m.last_hit = battle.time
	if m.take_damage(amount):
		report.append("%s destroyed" % m.display_name)
		# During a terminal blast, record the damage without scheduling
		# another countdown on a dead ship.
		if alive:
			_on_module_destroyed(m, source)
		elif m.type == "magazine":
			_lose_magazine_load()
	elif m.state() > was and m.state() >= 2:
		report.append("%s heavily damaged" % m.display_name)


func damage_crew(c: CrewMember, amount: float, source: Ship, report: Array, is_spall := false) -> void:
	if is_player and battle.tutorial != null and battle.tutorial.chapter_idx < 11:
		amount = minf(amount, maxf(0.0, c.hp - 50.0))
	crew_sys.on_crew_hit(c, amount, source, report, is_spall)


func _on_module_destroyed(m: ShipModule, source: Ship) -> void:
	var sev := 1 if not is_player else 2
	match m.type:
		"reactor":
			var scram_p := crew_sys.reactor_scram_chance() if crew_sys != null else 0.7
			if scram_p > 0.0 and randf() < scram_p:
				reactor_scrammed = true
				_log("%s: reactor SCRAM — emergency shutdown, drive and railguns offline" % ship_name, 2)
			else:
				_start_breach(m, randf_range(3.0, 7.0))
				_log("%s: reactor containment failing!" % ship_name, 3)
		"magazine":
			var lost := _lose_magazine_load()
			if lost > 0 and randf() < COOK_OFF_CHANCE:
				# Torpedo drives lighting off inside the hull: a big enough load
				# takes the ship with it, a small one guts its surroundings.
				_log("%s: torpedo magazine cook-off!" % ship_name, 3)
				var fraction := float(lost) / _mag_share
				if lost >= MAGAZINE_DETONATION:
					_start_breach(m, randf_range(0.5, 2.0), fraction)
				else:
					var reach := DamageModel.internal_blast(self, m, fraction, source)
					battle.effects.explosion(global_transform * m.aabb.get_center(), reach * 2.0, Color(1.0, 0.6, 0.3), true, 1.2, velocity)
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
	release_pdc_claims()
	pdc_net_node = null
	pdc_manual_fire = false
	var origin := Vector3.ZERO
	var reach := 0.0
	var failed := _breach_module
	var fraction := _breach_load
	if failed == null or failed.type != kind:
		# Scripted failures can bypass the countdown.
		failed = _mod_reactor if kind == "reactor" else null
		fraction = 1.0
		if kind == "magazine" and not magazines.is_empty():
			failed = magazines[0]
			fraction = minf(1.0, float(torpedoes_left) / maxi(1, _mag_share))
	breach_timer = -1.0
	_breach_module = null
	if failed != null and not failed.detached:
		origin = failed.aabb.get_center()
		reach = DamageModel.internal_blast(self, failed, fraction, source)
	if crew_sys != null:
		crew_sys.on_destroy()
	torp_queue.clear()
	ang_vel += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * (4.0 / length)
	# Place the scars before separation so they travel with the torn section.
	battle.on_ship_destroyed(self, source, kind, origin, reach)
	structure.flush()
	power_down_wreck()


## A destroyed hull keeps drifting with its surviving geometry and joints.
## Override the running lights on this instance only, including late joins.
func power_down_wreck() -> void:
	hidden = false
	visible = true
	drive_g = 0.0
	_throttle_vis = 0.0
	if _rcs_fx != null:
		_rcs_fx._vis = false
		_rcs_fx._mmi.visible = false
		_rcs_fx._intensity.fill(0.0)
	_update_visuals(0.0)
	darken_hull(hull_mesh)


func darken_hull(mi: MeshInstance3D) -> void:
	var lights := ShipBuilder.material(def.livery, "_nav_light")
	var windows := ShipBuilder.material(def.livery, "windows")
	var dark := ShipBuilder.material(def.livery, "dark")
	for i in mi.mesh.get_surface_count():
		var mat := mi.mesh.surface_get_material(i)
		mi.set_surface_override_material(i, dark if mat == lights or mat == windows else null)


# --- Structure --------------------------------------------------------------

## ShipStructure.flush separated the pieces in `groups` (section masks) at
## the joints in `torn`. Everything on them leaves the ship: components, crew,
## guns, tubes, drive nozzles and hull. Each piece tumbles off as wreckage;
## what stays fights on with the remaining systems.
func break_away(groups: Array[int], torn: Array, motion: Dictionary, flare := {}, release := {}) -> void:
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
	var kept_ext: Array[ShipModule] = []
	for m in modules:
		var group := piece[lay.module_section[m.id]]
		if group < 0:
			kept_mods.append(m)
			if m.external:
				kept_ext.append(m)
			continue
		m.detached = true
		if m == _breach_module:
			# Only a still-running countdown goes with the piece. An actual
			# ship loss already consumed its event before resolving the tear.
			if alive and not net_remote and breach_timer > 0.0 and _breach_load > 0.0:
				flare = {"piece": groups[group], "origin": m.aabb.get_center(),
					"at": battle.time + breach_timer,
					"size": minf(42.0, m.aabb.size.length() * 1.8 * sqrt(_breach_load))}
			breach_timer = -1.0
			_breach_module = null
		if m.type == "magazine" and m.losses == 0:
			_lose_magazine_load()
	modules = kept_mods
	external_modules = kept_ext
	var kept_mags: Array[ShipModule] = []
	for m in magazines:
		if not m.detached:
			kept_mags.append(m)
	magazines = kept_mags
	var crew_lost := crew_sys.on_break_away(piece, groups.size(), torn)
	var kept_rails: Array[Railgun] = []
	for r in railguns:
		var gi := piece[lay.module_section[r.module.id]]
		if gi < 0:
			kept_rails.append(r)
		elif r.rig() != null:
			riders[gi].append(r.rig().release_pose(r.aim_local))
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
			pl[7].hide()
			pl[7].queue_free()
	_plumes = kept_plumes
	_vis_throttle = -1.0
	var hb: Array[AABB] = []
	var aw := PackedFloat32Array()
	var wpd := PackedFloat32Array()
	var bs := PackedInt32Array()
	var piece_boxes: Array = []       # per piece: its hit boxes, which go with it
	for g in groups:
		piece_boxes.append([] as Array[AABB])
	for i in hull_boxes.size():
		var gi := piece[_box_sec[i]]
		if gi >= 0:
			piece_boxes[gi].append(hull_boxes[i])
		else:
			hb.append(hull_boxes[i])
			aw.append_array(armor_wear.slice(i * 6, i * 6 + 6))
			wpd.append(_wear_per_dmg[i])
			bs.append(_box_sec[i])
	hull_boxes = hb
	_boxes_ver += 1
	armor_wear = aw
	armor_mesh = ShipBuilder.armor_mesh(def, structure.attached)
	_wear_per_dmg = wpd
	_box_sec = bs
	hull_bounds = hull_boxes[0]
	radius = 0.0
	for b in hull_boxes:
		hull_bounds = hull_bounds.merge(b)
		for i in 8:
			radius = maxf(radius, b.get_endpoint(i).length())
	var previous := structure.attached
	for group in groups:
		previous |= group
	hull_mesh.mesh = ShipBuilder.section_mesh(def, structure.attached, previous)
	if not alive:
		darken_hull(hull_mesh)
	# Keep the original broad bounds. The collision triangles are a
	# subset of that hull, while the visual mesh may already have a
	# recessed cut depending on when the worker finished.
	if _tear_glow != null:
		_tear_glow.queue_free()
	_tear_glow = ShipBuilder.tear_glow(def, structure.attached, battle.time)
	add_child(_tear_glow)
	if _pending_tri_mask >= 0:
		ShipBuilder.section_tri(def, _pending_tri_mask, true)
	hull_tri = ShipBuilder.section_tri(def, structure.attached, net_remote)   # clients skip step_body_serial
	_pending_tri_mask = structure.attached if hull_tri == null else -1
	_pdcs_idle = false
	_rails_idle = false
	_rake_until.fill(-10.0)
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
	# The pieces fly apart at a few m/s, the ship
	# recoiling from each in proportion to its mass.
	var com_kept := _section_centre(structure.attached)
	_aim_offset = com_kept
	for gi in groups.size():
		var g := groups[gi]
		var com := _section_centre(g)
		if net_remote:
			if motion.has(g):
				var part: ShipFragment = battle.effects.break_off(self, g, com, riders[gi],
					motion[g][0], motion[g][1], torn, piece_boxes[gi], mass_of(g))
				if not release.is_empty():
					part.sync_release(release.pose, release.at, battle.time)
				if flare.get("piece", 0) == g:
					part.carry_flare(flare)
			else:
				# Joining after separation. The old debris has already dispersed.
				for node: Node3D in riders[gi]:
					node.queue_free()
			continue
		var vol_g := 0.0
		for si in lay.sections.size():
			if g & (1 << si) != 0:
				vol_g += lay.volume[si]
		var away := (com - com_kept).normalized()
		if away == Vector3.ZERO:
			away = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
		var speed := randf_range(1.0, 3.0)
		var push := global_basis * away * speed
		var size := _section_extent(g)
		var v := velocity + ang_vel.cross(global_basis * com) + push
		var w := ang_vel + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized() * speed / maxf(size, 10.0) * 0.6
		if net_id > 0:
			motion[g] = PackedVector3Array([v, w])
		var fragment: ShipFragment = battle.effects.break_off(self, g, com, riders[gi], v, w, torn, piece_boxes[gi], mass_of(g))
		if flare.get("piece", 0) == g:
			fragment.carry_flare(flare)
		velocity -= push * minf(vol_g / maxf(vol_kept, 1e-3), 1.0)
		if alive:
			var what := _piece_name(g)
			if vol_g > vol_all * 0.2 or crew_lost[gi] > 0:
				_log("%s breaks apart — %s torn away%s" % [ship_name, what,
					" with %d crew" % crew_lost[gi] if crew_lost[gi] > 0 else ""], 3)
			else:
				_log("%s: %s torn away" % [ship_name, what], 2 if is_player else 1)
	if net_remote and motion.is_empty():
		return
	for j in torn:
		battle.effects.structural_failure(self, j)
	if net_remote:
		return
	if net_id > 0 and battle.net_sync != null:
		battle.net_sync.server_on_breakup(self, motion, flare)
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


## Mass (t) of the sections in `mask`: the class's mass shared out by volume
## (a class without one: 0.1 t per m^3 of hull).
func mass_of(mask: int) -> float:
	var lay := structure.layout
	var vol_all := 0.0
	var vol := 0.0
	for si in lay.sections.size():
		vol_all += lay.volume[si]
		if mask & (1 << si) != 0:
			vol += lay.volume[si]
	return float(def.mass_t) * vol / maxf(vol_all, 1e-3) if def.has("mass_t") else vol * 0.1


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

## Visual LOD hook (called by RenderLod for distant / off-screen ships).
func set_lod(near: bool, drive_light: bool) -> void:
	if lod_near != near:
		lod_near = near
		if not near:
			if _rcs_fx != null and _rcs_fx._vis:
				_rcs_fx._vis = false
				_rcs_fx._mmi.visible = false
				_rcs_fx._intensity.fill(0.0)
			for p in pdcs:
				p.set_lod_near(false)
		else:
			for p in pdcs:
				p.set_lod_near(true)
			for r in railguns:
				if r._rig != null:
					r._last_posed = r.aim_local
					r._rig.pose(r.aim_local)
	if lod_drive_light != drive_light:
		lod_drive_light = drive_light
		_sync_drive_lights()


func _sync_drive_lights() -> void:
	var burning := lod_drive_light and _vis_lit and _vis_throttle > 0.01
	var power := _vis_throttle * 21.0 * (1.0 - _vis_drive_dmg * 0.35)
	for p in _plumes:
		var light: OmniLight3D = p[7]
		if light.visible != burning:
			RenderLod.track_parent(light, burning)
			light.visible = burning
		if burning:
			# Scale flux by aperture area to compensate inverse-square falloff.
			var radius: float = p[2]
			light.light_energy = power * radius * radius


## Drive plumes, glows, anamorphic flare, light and cold-gas RCS plumes.
## Drive nodes are only touched when throttle or drive damage changes.
func _update_visuals(dt: float) -> void:
	if _rcs_fx != null and lod_near:
		var rcs_active := _rcs_fx._vis or (alive and not derelict and (ctl_rcs != Vector3.ZERO or _ang_accel_local.length_squared() > _rcs_idle_sq))
		if rcs_active:
			if is_player:
				_rcs_fx.step(dt, _ang_accel_local, ctl_rcs)
			else:
				_rcs_tick += 1
				if _rcs_tick >= 3:
					_rcs_tick = 0
					_rcs_fx.step(dt * 3.0, _ang_accel_local, ctl_rcs)
	var t := _throttle_vis if alive else 0.0
	var lit := t > 0.01
	# A cold engine has no visible damage response. On the next burn
	# the visibility transition also refreshes the full damage state.
	if not lit and not _vis_lit:
		return
	var drive_dmg := clampf(1.0 - (_mod_drive.efficiency() if _mod_drive != null else 1.0), 0.0, 1.0)
	var t_eps := 0.008 if lod_near else 0.04
	if lit == _vis_lit and absf(t - _vis_throttle) < t_eps and absf(drive_dmg - _vis_drive_dmg) < 0.02:
		return
	# The aperture glow is already saturated during the upper third of a
	# burn. Skip the identical instance uniform when only the jet changes.
	var tint_changed := minf(_vis_throttle, t) < (1.0 - 0.45) / 0.85
	_vis_throttle = t
	_vis_drive_dmg = drive_dmg
	if lit != _vis_lit:
		_vis_lit = lit
		for p in _plumes:
			RenderLod.track_parent(p[0], lit)
			RenderLod.track_parent(p[1], lit)
			p[0].visible = lit
			p[1].visible = lit
			if not lit:
				p[5].visible = false
				RenderLod.track_parent(p[5], false)
		if not lit:
			_vis_flare = false
	if lod_drive_light:
		_sync_drive_lights()
	if not lit:
		return
	var flare_t := clampf((t - 0.16) / 0.84, 0.0, 1.0)
	var show_flare := flare_t > 0.01
	var flare_vis_changed := show_flare != _vis_flare
	_vis_flare = show_flare
	var glow_alpha := clampf(0.45 + t * 0.85, 0.0, 1.0)
	var fe := pow(flare_t, 1.15) * (1.24 - drive_dmg * 0.65) if show_flare else 0.0
	var intensity := clampf(0.32 + t * 0.68, 0.0, 1.05)
	if _instanced_plumes:
		var p_vec := Vector4(intensity, t, drive_dmg, _plume_seed)
		var glin := _drive_tint * glow_alpha
		var g_tint := Vector3(glin.r, glin.g, glin.b)
		var f_tint := Vector3.ZERO
		if show_flare:
			var flin := Color(0.36 * fe, 0.70 * fe, 1.0 * fe, 1.0).srgb_to_linear()
			f_tint = Vector3(flin.r, flin.g, flin.b)
		for p in _plumes:
			var plume: MeshInstance3D = p[0]
			var glow_m: MeshInstance3D = p[1]
			var r: float = p[2]
			var dp := glow_m.position
			var flare: MeshInstance3D = p[5]
			var plen := r * (7.0 + 26.0 * t)
			plume.transform = Transform3D(Basis(Vector3.RIGHT, Vector3(0.0, 0.0, -plen), Vector3.UP), dp + Vector3.BACK * (plen * 0.5))
			# Stable, distinct flow on each bell, including after a section tears off.
			p_vec.w = _plume_seed + dp.x * 0.091 + dp.y * 0.137
			ShipBuilder.set_effect_parameter(plume, &"params", p_vec)
			if tint_changed:
				ShipBuilder.set_effect_parameter(glow_m, &"tint", g_tint)
			if flare_vis_changed:
				RenderLod.track_parent(flare, show_flare)
				flare.visible = show_flare
			if show_flare:
				flare.scale = Vector3(r * (5.0 + 9.0 * flare_t), r * (0.09 + 0.085 * flare_t), 1.0)
				ShipBuilder.set_effect_parameter(flare, &"tint", f_tint)
	else:
		var glow_col := Color(1.0, 1.0, 1.0, glow_alpha)
		var flare_col := Color(0.36 * fe, 0.70 * fe, 1.0 * fe, 1.0)
		for p in _plumes:
			var plume: MeshInstance3D = p[0]
			var glow: Sprite3D = p[1]
			var r: float = p[2]
			var flare: MeshInstance3D = p[5]
			var flare_mat: StandardMaterial3D = p[6]
			var plen := r * (7.0 + 26.0 * t)
			plume.transform = Transform3D(Basis(Vector3.RIGHT, Vector3(0.0, 0.0, -plen), Vector3.UP), glow.position + Vector3.BACK * (plen * 0.5))
			glow.modulate = glow_col
			if flare_vis_changed:
				RenderLod.track_parent(flare, show_flare)
				flare.visible = show_flare
			if show_flare:
				flare.scale = Vector3(r * (5.0 + 9.0 * flare_t), r * (0.09 + 0.085 * flare_t), 1.0)
				flare_mat.albedo_color = flare_col
		_plume_mat.set_shader_parameter(&"intensity", intensity)
		_plume_mat.set_shader_parameter(&"throttle", t)
		_plume_mat.set_shader_parameter(&"damage", drive_dmg)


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
	var seg_r := minf(reach, radius * 2.0)
	var has_x := absf(dir.x) >= 1e-9
	var has_y := absf(dir.y) >= 1e-9
	var has_z := absf(dir.z) >= 1e-9
	var inv_x := (1.0 / dir.x) if has_x else 0.0
	var inv_y := (1.0 / dir.y) if has_y else 0.0
	var inv_z := (1.0 / dir.z) if has_z else 0.0
	var ox := from.x
	var oy := from.y
	var oz := from.z
	# Conservative drawn-mesh AABB reject.
	var dlo := _drawn_aabb.position
	var dhi := _drawn_aabb.end
	var umin := 0.0
	var umax := seg_r
	if not has_x:
		if ox < dlo.x or ox > dhi.x: return true
	else:
		var t1 := (dlo.x - ox) * inv_x; var t2 := (dhi.x - ox) * inv_x
		if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
		if t1 > umin: umin = t1
		if t2 < umax: umax = t2
		if umin > umax: return true
	if not has_y:
		if oy < dlo.y or oy > dhi.y: return true
	else:
		var t1 := (dlo.y - oy) * inv_y; var t2 := (dhi.y - oy) * inv_y
		if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
		if t1 > umin: umin = t1
		if t2 < umax: umax = t2
		if umin > umax: return true
	if not has_z:
		if oz < dlo.z or oz > dhi.z: return true
	else:
		var t1 := (dlo.z - oz) * inv_z; var t2 := (dhi.z - oz) * inv_z
		if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
		if t1 > umin: umin = t1
		if t2 < umax: umax = t2
		if umin > umax: return true
	# Per-box grown-hull pre-reject: avoids shared TriangleMesh refcount contention
	# across worker threads for outward-pointing turrets that clearly miss every hull box.
	var may_hit := false
	const PAD := 1.2
	for b in hull_boxes:
		var lo := b.position
		var hi := b.end
		var bt0 := 0.0
		var bt1 := seg_r
		if not has_x:
			if ox < lo.x - PAD or ox > hi.x + PAD: continue
		else:
			var t1 := (lo.x - PAD - ox) * inv_x; var t2 := (hi.x + PAD - ox) * inv_x
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1: continue
		if not has_y:
			if oy < lo.y - PAD or oy > hi.y + PAD: continue
		else:
			var t1 := (lo.y - PAD - oy) * inv_y; var t2 := (hi.y + PAD - oy) * inv_y
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1: continue
		if not has_z:
			if oz < lo.z - PAD or oz > hi.z + PAD: continue
		else:
			var t1 := (lo.z - PAD - oz) * inv_z; var t2 := (hi.z + PAD - oz) * inv_z
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1: continue
		may_hit = true
		break
	if not may_hit:
		return true
	var tm := hull_tri if hull_tri != null else ShipBuilder.triangle_mesh(def)   # (the hull before it broke up)
	return tm.intersect_segment(from, from + dir * seg_r).is_empty()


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
			var n := Ballistics.aabb_normal(p, b)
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
			bn = Ballistics.aabb_normal(c, b)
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

