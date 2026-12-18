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
var _rake_want_mask := 0:
	set(v):
		var was_nz := _rake_want_mask != 0
		_rake_want_mask = v
		if (v != 0) != was_nz and battle != null:
			battle._rake_want_cnt += 1 if v != 0 else -1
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
var _hull_sec_tris: Array = []          # per-section TriangleMesh (rebuilds only cut sections on chunk damage)
var _hull_sec_boxes: Array[AABB] = []   # per-section visual AABB for fast segment rejection
var _hull_tri_ver := 0                  # monotonic version bumped whenever visual BVH changes
var structure: ShipStructure  # hull sections and the joints holding them together
var _box_sec := PackedInt32Array()   # per hull box: its structural section
var _box_orig_i := PackedInt32Array() # per hull box: original layout box index
var _chunk_rev := 0                  # monotonic revision for per-instance chunk fracture jobs
var _uploaded_chunk_rev := 0         # highest chunk_rev whose worker mesh has uploaded on current mask
var _uploaded_chunk_stage := 0       # 1 = Stage-1 fast skin, 2 = Stage-2 full interior
var _uploaded_mask := -1             # section mask corresponding to _uploaded_extra / _uploaded_tear
var _uploaded_skin := {}             # latest uploaded cut.skin dictionary (preserves open wounds in ~2-4ms)
var _uploaded_extra := {}            # latest uploaded Stage-2 extra interiors (prevents hollow flashes)
var _uploaded_tear: Array = []       # latest uploaded Stage-2 tear rims
var _sec_frac_cache := {}            # section -> immutable per-section Stage-2 fracture cache entry
var _visible_holes := {}             # chunk_id -> true once that wound has been rendered on hull_mesh
var _prov_skin := {}                 # incremental provisional skin cache for O(1) successive chunk cuts
var _prov_skin_chunks := {}          # chunk IDs already cut into _prov_skin
var _lod_promo_pending := false      # true only when promoted off-screen with unseen pre-promotion wounds


## Pulls authoritative kinematics & Node3D transform from C++ g_fleet_pose when
## this ship was skipped by sparse unpack (O(1) integer check when already current).
func sync_node_pose() -> void:
	if battle != null and battle._batch != null and battle._batch.fleet_pose_valid:
		if _proc_interp_hold or _xf_stale or _prev_stale or _pose_tick != battle._batch._kin_tick:
			battle._batch.sync_ship_pose(self, true)


## Returns exact interpolated world Transform3D even for distant MultiMesh ships,
## without calling reset_physics_interpolation() during _process.
func get_interpolated_pose() -> Transform3D:
	if battle != null and battle._batch != null and battle._batch.fleet_pose_valid:
		return battle._batch.get_ship_interpolated_pose(self)
	return get_global_transform_interpolated() if is_physics_interpolated_and_enabled() else global_transform


## True when this ship is close enough (accounting for telephoto zoom), is the
## player's ship, or is the observer camera's current subject — so it gets
## immediate Frame-0 ragged cuts and priority fracture workers with zero pop-in.
func is_hero_visible(range_m := 4600.0) -> bool:
	if is_player:
		return true
	var p := sim_pos
	if battle != null and battle.observer and battle.director != null:
		var subj: Variant = battle.director.subject
		if subj == self:
			return true
		if subj is Ship and is_instance_valid(subj) and p.distance_squared_to((subj as Ship).sim_pos) < 900.0 * 900.0:
			return true
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return true
	var d2 := cam.global_position.distance_squared_to(p)
	if not cam.is_position_in_frustum(p):
		var near_r := minf(range_m, 1800.0)
		return d2 < near_r * near_r
	var zoom_scale := clampf(45.0 / maxf(cam.fov, 16.0), 1.0, 2.5)
	var eff_r := range_m * zoom_scale
	return d2 < eff_r * eff_r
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
var _tubes_cooling := false
var _kin_cache_tick := -100
var _kin_ang_a := 0.0
var _kin_amax := 0.0
var _kin_rcs_a := 0.0
var _kin_has_pwr := 0.0
var _kin_power := 1.0
var _sim_synced := false
var _pose_tick := -1
var _crew_ray_ver := -1
var _ecm_cached := 0.0
var _sensor_qual_cached := 1.0
var _mod_lo := PackedVector3Array()
var _mod_hi := PackedVector3Array()
var _mod_skip := PackedInt32Array()
var _jnt_lo := PackedVector3Array()
var _jnt_hi := PackedVector3Array()
var _jnt_ver := -1
var _mod_detach_ver := 0
var _surf_sync_ver := -1
var _chunk_sync_ver := -1
var _mesh_sync_ver := -1
var _pre_ready_tick := -1
var _pm_wear_dirty_gen := -1
var _pm_batch_gen := -1
var _pm_batch_u := -1
var _pm_seq_cur := 0
static var _EMPTY_F64 := PackedFloat64Array()
var _drive_light_fade := 0.0
var _surf_batch_id := 0
var _dmg_init_bid := 0
var _dmg_init_ver := -1
var _dmg_dyn_dirty := true
var _dmg_pres_dirty := false
var _ray_sync_jnt_ver := -1
var _ray_sync_crew_ver := -1
var _ray_sync_batch_id := 0
var _pdc_eff_ver := 0
var _wpn_eff_ver := 0
var _cmd_cache_dmg_t := -999.0
var _cmd_cache_pdc_v := -1
var _cmd_cache_wpn_v := -1
var _cmd_jnt_ver := 0
var _cmd_crit_dmg_t := -999.0
var _cmd_crit_jnt_v := -1
var _cmd_crit_jnt := false
var _idx_mz_dmg_t := -999.0
var _idx_mz_ver := -1
var _idx_mz_cached := 0.0
var _cmd_w_base := 0.0
var _cmd_pdc_c := 0
var _cmd_has_gun := false
var _cmd_rail_ranges := PackedFloat32Array()
var _cmd_rail_dps := PackedFloat32Array()
var prev_basis := Basis.IDENTITY
var _crew_pos_buf := PackedVector3Array()
var _crew_dead_buf := PackedInt32Array()
var _tube_sec := PackedInt32Array()   # per tube: its structural section
var _tube_chunk := PackedInt32Array() # per tube: supporting chunk_id (-1 = core)
var _pdc_chunk := PackedInt32Array()  # per pdc: supporting chunk_id (-1 = core)
var _rail_chunk := PackedInt32Array() # per railgun: supporting chunk_id (-1 = core/keel)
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
var _lod_in_view := true
var _lod_mm_active := false
var _has_hull_mod := false
var _xf_stale := false
var _prev_stale := false
var _proc_interp_hold := false
var _last_pdc_scar_t := -10.0
var _max_wear_mm := 0.0
var _ext_bounds := AABB()
var _has_ext_bounds := false
var _vis_throttle := -1.0         # _throttle_vis the drive visuals last showed
var _vis_drive_dmg := -1.0        # drive damage last shown on the plume shader
var _vis_lit := true              # plumes, glows and drive light shown
var _vis_flare := false           # anamorphic flares currently visible
var _instanced_plumes := false    # shared drive shaders, with private uniforms on GLES
var _pooled_drives := false       # GLES / Compatibility: RenderLod batches all drive visuals into MultiMesh pools
var _plume_seed := 0.0
var _prev_face := Vector3.ZERO
var _ang_accel_local := Vector3.ZERO
var _rcs_idle_sq := 1e-4
var _rcs_tick := 0
var _ortho_tick := 0
var _pdcs_idle := false
var _rails_idle := false
var _pending_tri_mask := -1
var _full_mask := 0
static var _any_box_ver := 1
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
	_full_mask = (1 << geo.struct.sections.size()) - 1
	armor_mesh = ShipBuilder.armor_mesh(def, _full_mask)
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
	_box_sec = geo.struct.box_section.duplicate()
	_box_orig_i.resize(hull_boxes.size())
	for bi in hull_boxes.size():
		_box_orig_i[bi] = bi

	for md in def.modules:
		var m := ShipModule.new(md)
		modules.append(m)
		if m.external:
			external_modules.append(m)
			_ext_bounds = m.aabb if not _has_ext_bounds else _ext_bounds.merge(m.aabb)
			_has_ext_bounds = true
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
	_full_mask = structure.attached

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

	for ri in def.railguns.size():
		var r := Railgun.new()
		r.setup(self, def.railguns[ri])
		r.mount_section = int(geo.struct.rail_section[ri]) if ri < geo.struct.rail_section.size() else -1
		railguns.append(r)
	for pi in def.pdcs.size():
		var p := PDC.new()
		p.setup(self, def.pdcs[pi])
		p.mount_section = int(geo.struct.pdc_section[pi]) if pi < geo.struct.pdc_section.size() else -1
		pdcs.append(p)
	tubes = def.tubes.duplicate()
	tube_cd.resize(tubes.size())
	_tube_sec = geo.struct.tube_section.duplicate()
	_tube_chunk = geo.struct.tube_chunk.duplicate()
	_pdc_chunk = geo.struct.pdc_chunk.duplicate()
	_rail_chunk = geo.struct.rail_chunk.duplicate()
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
	# On WebGL 2 the same shaders use ordinary uniforms. ShipBuilder gives
	# each bell its own parameters while sharing the meshes and textures.
	_instanced_plumes = sb.has_method(&"epstein_plume_material")
	_pooled_drives = _instanced_plumes and (ShipBuilder.compatibility_effects or (battle != null and Game.squadrons >= 10))
	var inst_plume_mat: Material = null
	var inst_flare_mat: Material = null
	var inst_quad: Mesh = null
	if _pooled_drives:
		for di in def.drives.size():
			var d: Dictionary = def.drives[di]
			var r: float = d.radius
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
			_plumes.append([null, null, r, d.pos, structure.layout.drive_section[di], null, null, spill, cores[d.pos]])
		return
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
				return sim_pos + sim_basis * lp
	return aim_point()


func is_out() -> bool:
	return not alive or derelict


func power() -> float:
	if not alive or reactor_scrammed or _mod_reactor == null or _mod_reactor.detached:
		return 0.0
	return _mod_reactor.efficiency()


## True when the ship's reactor is generating power AND (if section_idx >= 0)
## that hull section still has an intact structural/power-bus path to the reactor.
func has_reactor_power(section_idx := -1) -> bool:
	if power() <= 0.0:
		return false
	if section_idx >= 0 and structure != null:
		return structure.is_connected_to_core(section_idx)
	return true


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
	if power() <= 0.0:
		return false
	for r in railguns:
		if r.operational():
			return true
	if torpedoes_left > 0 and not tubes.is_empty():
		var has_mag := false
		for m in magazines:
			if m.functional() and has_reactor_power(int(structure.layout.module_section.get(m.id, -1))):
				has_mag = true
				break
		if has_mag:
			for i in tubes.size():
				if i < _tube_sec.size() and has_reactor_power(_tube_sec[i]):
					return true
	for p in pdcs:
		if p.module.functional() and p.ammo > 0 and has_reactor_power(p.mount_section):
			return true
	return false


## Plate wear stays on the struck side, even when a section detaches.
static func _plate_index(i: int, n: Vector3) -> int:
	var axis := n.abs().max_axis_index()
	return i * 6 + axis + (3 if n[axis] < 0.0 else 0)


func get_chunk_rev() -> int:
	return _chunk_rev


func chunk_at_hit(box_i: int, p: Vector3, n: Vector3) -> int:
	if structure == null or box_i < 0 or box_i >= _box_orig_i.size():
		return -1
	var orig_i := _box_orig_i[box_i]
	if p == Vector3.INF:
		var app_c: int = structure.layout.box_appendage_chunk[orig_i]
		if app_c >= 0:
			return app_c
		var b := hull_boxes[box_i]
		p = b.get_center() + n * (b.size * 0.5)
	return structure.chunk_at(orig_i, p, n)


func plate(i: int, n: Vector3, p := Vector3.INF) -> float:
	var base := maxf(0.0, armor - armor_wear[_plate_index(i, n)])
	if structure != null and i >= 0 and i < _box_orig_i.size():
		if p != Vector3.INF:
			if structure.is_point_in_lost_chunk(p, _box_orig_i[i], n):
				return 0.0
			var ci := chunk_at_hit(i, p, n)
			if ci >= 0 and structure.has_chunk(ci):
				return minf(base, maxf(0.0, armor - structure.chunk_wear[ci]))
		else:
			var ci := chunk_at_hit(i, p, n)
			if ci >= 0:
				if not structure.has_chunk(ci):
					return 0.0
				return minf(base, maxf(0.0, armor - structure.chunk_wear[ci]))
	return base


func plate_for_chunk(i: int, n: Vector3, ci: int, p := Vector3.INF) -> float:
	var base := maxf(0.0, armor - armor_wear[_plate_index(i, n)])
	if structure != null and i >= 0 and i < _box_orig_i.size():
		if p != Vector3.INF:
			if structure.is_point_in_lost_chunk(p, _box_orig_i[i], n):
				return 0.0
			if ci >= 0 and structure.has_chunk(ci):
				return minf(base, maxf(0.0, armor - structure.chunk_wear[ci]))
		else:
			if ci >= 0:
				if not structure.has_chunk(ci):
					return 0.0
				return minf(base, maxf(0.0, armor - structure.chunk_wear[ci]))
	return base


func wear_armor_for_chunk(i: int, n: Vector3, dmg: float, ci: int) -> void:
	_dmg_dyn_dirty = true
	var face := _plate_index(i, n)
	var delta := dmg * _wear_per_dmg[i]
	var nw := minf(armor, armor_wear[face] + delta)
	armor_wear[face] = nw
	if nw > _max_wear_mm:
		_max_wear_mm = nw
	if structure != null and ci >= 0:
		structure.wear_chunk(ci, delta * 1.4)
		var cw := structure.chunk_wear[ci]
		if cw > _max_wear_mm:
			_max_wear_mm = cw


## Fused plate_for_chunk + wear_armor_for_chunk computing _plate_index once.
func plate_and_wear_chunk(i: int, n: Vector3, ci: int, p: Vector3, dmg: float) -> float:
	_dmg_dyn_dirty = true
	var face := _plate_index(i, n)
	var cur_w := armor_wear[face]
	var base := maxf(0.0, armor - cur_w)
	var pl := base
	var has_st := structure != null
	if has_st and i >= 0 and i < _box_orig_i.size():
		if p != Vector3.INF:
			if structure.is_point_in_lost_chunk(p, _box_orig_i[i], n):
				pl = 0.0
			elif ci >= 0 and structure.has_chunk(ci):
				pl = minf(base, maxf(0.0, armor - structure.chunk_wear[ci]))
		elif ci >= 0:
			if not structure.has_chunk(ci):
				pl = 0.0
			else:
				pl = minf(base, maxf(0.0, armor - structure.chunk_wear[ci]))
	var delta := dmg * _wear_per_dmg[i]
	var nw := minf(armor, cur_w + delta)
	armor_wear[face] = nw
	if nw > _max_wear_mm:
		_max_wear_mm = nw
	if has_st and ci >= 0:
		structure.wear_chunk(ci, delta * 1.4)
		var cw := structure.chunk_wear[ci]
		if cw > _max_wear_mm:
			_max_wear_mm = cw
	return pl


func wear_armor(i: int, n: Vector3, dmg: float, p := Vector3.INF) -> void:
	_dmg_dyn_dirty = true
	var face := _plate_index(i, n)
	var delta := dmg * _wear_per_dmg[i]
	var nw := minf(armor, armor_wear[face] + delta)
	armor_wear[face] = nw
	if nw > _max_wear_mm:
		_max_wear_mm = nw
	if structure != null and i >= 0 and i < _box_orig_i.size():
		var ci := chunk_at_hit(i, p, n)
		if ci >= 0:
			structure.wear_chunk(ci, delta * 1.4)
			var cw := structure.chunk_wear[ci]
			if cw > _max_wear_mm:
				_max_wear_mm = cw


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


var _pdc_cnt_ver := -1
var _pdc_cnt_cached := 0

func functional_pdc_count() -> int:
	var n := 0
	for p in pdcs:
		if p.module.functional() and p.ammo > 0:
			n += 1
	return n


func cached_pdc_count() -> int:
	var k := _pdc_eff_ver ^ (_mod_detach_ver << 12)
	if _pdc_cnt_ver != k:
		_pdc_cnt_ver = k
		var n := 0
		for p in pdcs:
			if p.module.functional() and p.ammo > 0:
				n += 1
		_pdc_cnt_cached = n
	return _pdc_cnt_cached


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
	_pending_tri_mask = -1


func step(dt: float) -> void:
	step_body(dt)
	step_weapons_parallel(dt, false)
	commit_weapons_and_visuals(dt, false)


## Phase 1a (main thread): pending breakup tri-mesh, crew & breach timer.
func step_body_serial(dt: float) -> void:
	if hull_tri == null and _hull_sec_tris.is_empty():   # collect asynchronously once the worker finishes (never stall!)
		var ready := ShipBuilder.section_tri_ready(def, structure.attached)
		if ready != null:
			hull_tri = ready
			_hull_sec_tris.clear()
			_hull_tri_ver += 1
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
	prev_basis = cur_basis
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
	# Request 6-face rake caches on main thread only for ships using GDScript PDC targeting
	# (C++ pdc_step_fleet uses analytical hull-axis sweep and never reads rake faces).
	var need_rake: bool = pdc_offensive and not pdcs.is_empty() and (
		battle == null or battle._batch == null or not battle._batch.pdc_fleet_ready
		or is_player or owner_peer_id > 0 or pdc_mode == PdcMode.MANUAL or pdc_manual_override)
	if need_rake:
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
	if _tubes_cooling:
		var any_cd := false
		for i in tube_cd.size():
			var cd := tube_cd[i]
			if cd > 0.0:
				cd = maxf(0.0, cd - dt)
				tube_cd[i] = cd
				if cd > 0.0:
					any_cd = true
		_tubes_cooling = any_cd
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
	if is_out() or torpedoes_left <= 0 or tubes.is_empty() or power() <= 0.0:
		return false
	if weapons_station_factor() <= 0.0:
		return false
	var has_mag := false
	for m in magazines:
		if m.functional() and has_reactor_power(int(structure.layout.module_section.get(m.id, -1))):
			has_mag = true
			break
	if not has_mag:
		return false
	for i in tubes.size():
		if i < _tube_sec.size() and has_reactor_power(_tube_sec[i]):
			return true
	return false


## Specific reason torpedoes cannot launch right now ("" if ready to launch).
func torpedo_block_reason() -> String:
	if is_out():
		return "Ship disabled"
	if power() <= 0.0:
		return "Reactor offline — no launch power"
	if tubes.is_empty():
		return "No torpedo tubes intact"
	if torpedoes_left <= 0:
		return "Torpedo magazine empty"
	if weapons_station_factor() <= 0.0:
		return "Bridge crew down — no one at helm or tactical"
	var has_mag := false
	for m in magazines:
		if m.functional() and has_reactor_power(int(structure.layout.module_section.get(m.id, -1))):
			has_mag = true
			break
	if not has_mag:
		return "Torpedo magazines destroyed or cut off from reactor"
	for i in tubes.size():
		if i < _tube_sec.size() and has_reactor_power(_tube_sec[i]):
			return ""
	return "Torpedo tubes cut off from reactor"


func launch_torpedo(tgt: Ship) -> bool:
	if tgt == null or tgt.is_out() or not can_launch_torpedo():
		return false
	for i in tubes.size():
		if tube_cd[i] <= 0.0 and i < _tube_sec.size() and has_reactor_power(_tube_sec[i]):
			tube_cd[i] = 2.5
			_tubes_cooling = true
			if battle != null:
				battle.register_torp_active(self)
			torpedoes_left -= 1
			if battle != null and battle._batch != null and battle._batch.fleet_pose_valid:
				battle._batch.sync_ship_pose(self)
			var tb: Dictionary = tubes[i]
			var wp: Vector3 = sim_pos + sim_basis * (tb.pos as Vector3)
			var wd: Vector3 = sim_basis * (tb.dir as Vector3)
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
			var rel := tp.position - sim_pos
			var rv := tp.velocity - velocity
			tmin = minf(tmin, rel.length() / maxf(-rv.dot(rel.normalized()), 1.0))
	return tmin


func queue_torpedoes(tgt: Ship, count: int, at_time: float) -> int:
	var n := mini(count, torpedoes_left - torp_queue.size())
	for k in n:
		torp_queue.append({"target": tgt, "at": at_time + k * 0.4})
	if n > 0 and battle != null:
		battle.register_torp_active(self)
	return maxi(n, 0)


# --- Crew -------------------------------------------------------------------

func _update_crew(dt: float) -> void:
	crew_sys.update_crew(dt)


func _update_stations(dt: float) -> void:
	crew_sys.update_stations(dt)


func _update_repairs(dt: float) -> void:
	crew_sys.update_repairs(dt)
	if hull_regen > 0.0:
		_apply_hull_regen(dt)


func _apply_hull_regen(dt: float) -> void:
	_dmg_dyn_dirty = true
	# Laconian carbon-silicate self-healing hulls actively mend plating & attached modules.
	if hull_regen <= 0.0 or not alive or derelict or dt <= 0.0:
		return
	var wear_heal := hull_regen * 3.5 * dt
	for i in armor_wear.size():
		if armor_wear[i] > 0.0:
			armor_wear[i] = maxf(0.0, armor_wear[i] - wear_heal)
	var mod_heal := hull_regen * 5.0 * dt
	var any_mod_healed := false
	for m in modules:
		if not m.detached and m.hp > 0.0 and m.hp < m.max_hp:
			m.hp = minf(m.max_hp, m.hp + mod_heal)
			any_mod_healed = true
			if m.type == "pdc":
				_pdc_eff_ver += 1
				_wpn_eff_ver += 1
			elif m.type == "railgun":
				_wpn_eff_ver += 1
				if battle != null and battle._batch != null and battle._batch.rail_fleet_ready:
					for r in railguns:
						if r.module == m:
							r._rg_dirty_mask |= 4
							battle._batch.mark_rail_dirty(r)
	if any_mod_healed:
		_update_condition()
	if structure != null:
		for j in structure.joints:
			var j_cap := j.max_hp * j.structural_cap_frac
			if j.hp > 0.0 and j.hp < j_cap:
				j.hp = minf(j_cap, j.hp + hull_regen * 18.0 * dt)
				_cmd_jnt_ver += 1
		# Carbon-silicate hulls mend attached plating wear/bonds, never regrowing detached chunks.
		for ci in structure.chunk_state.size():
			if structure.chunk_state[ci] == ShipStructure.CHUNK_ATTACHED:
				if structure.chunk_wear[ci] > 0.0:
					structure.chunk_wear[ci] = maxf(0.0, structure.chunk_wear[ci] - wear_heal)
				if structure.chunk_bond[ci] < structure.chunk_bond_max[ci]:
					structure.chunk_bond[ci] = minf(structure.chunk_bond_max[ci], structure.chunk_bond[ci] + hull_regen * 12.0 * dt)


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
		var has_mag := false
		for m in magazines:
			if not m.detached and (m.functional() or (fixers and m.recoverable())):
				if structure == null or structure.is_connected_to_core(int(structure.layout.module_section.get(m.id, -1))):
					has_mag = true
					break
		if has_mag:
			for i in tubes.size():
				if i < _tube_sec.size() and (structure == null or structure.is_connected_to_core(_tube_sec[i])):
					return true
	for r in railguns:
		if r.superweapon and structure != null and (not structure.is_connected_to_core(1) or not structure.is_connected_to_core(2)):
			continue
		if (r.module.functional() or (fixers and r.module.recoverable())) and (structure == null or structure.is_connected_to_core(r.mount_section)):
			return true
	for p in pdcs:
		if p.ammo > 0 and (p.module.functional() or (fixers and p.module.recoverable())) and (structure == null or structure.is_connected_to_core(p.mount_section)):
			return true
	return false


func _put_out_of_action(reason: String, text: String) -> void:
	derelict = true
	if battle != null and battle_idx >= 0 and battle_idx < battle.sh_out.size():
		battle.sh_out[battle_idx] = 1
	RenderLod.mark_ship_dirty(self)
	if battle != null and battle._batch != null:
		battle._batch.sync_ship_pose(self, false)
		battle._batch.push_ship_pose(self)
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
		if m != null and m.type == "reactor" and battle != null and battle.effects != null:
			battle.effects.register_reactor_breach(self)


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
## Two-tier open-breach ballistics: when a CHUNK_PLATING slab is missing, rays
## advance straight into exposed modules/crew/joints with zero outer armor, hit
## the far inner wall, or pass cleanly through empty space.
func armor_hit(la: Vector3, lb: Vector3, raw_envelope := false) -> Dictionary:
	if armor_mesh == null:
		return {}
	var seg := lb - la
	var seg_len := seg.length()
	if seg_len < 1e-6:
		return {}
	var dir := seg / seg_len
	var hit := {}
	if armor_mesh != null:
		var contact := armor_mesh.intersect_segment(la, lb)
		if not contact.is_empty():
			var p: Vector3 = contact.position
			var n: Vector3 = contact.normal
			var best_i := -1
			var used_nat_box := false
			if battle_idx >= 0 and battle != null and battle._batch != null and battle._batch.pdc_fleet_ready \
					and battle_idx < battle._batch._pf_box_ver.size() and _boxes_ver == battle._batch._pf_box_ver[battle_idx] \
					and battle._batch._has_hit_box_idx:
				var hres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"hit_box_index", battle_idx, p, la, lb)
				if hres is PackedInt32Array and (hres as PackedInt32Array).size() == 1:
					best_i = hres[0]
					used_nat_box = true
			if not used_nat_box:
				var px := p.x; var py := p.y; var pz := p.z
				for i in hull_boxes.size():
					var hb := hull_boxes[i]
					var lo := hb.position
					var hi := hb.end
					if px >= lo.x - 0.001 and px <= hi.x + 0.001 \
							and py >= lo.y - 0.001 and py <= hi.y + 0.001 \
							and pz >= lo.z - 0.001 and pz <= hi.z + 0.001:
						best_i = i
						break
				if best_i < 0 and battle_idx >= 0 and hull_boxes.size() > 8 and battle != null and battle._batch.has_sweep_box and battle._batch.pdc_fleet_ready:
					var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"sweep_ship_box", battle_idx, la, lb)
					if res is PackedFloat32Array and res.size() == 2:
						best_i = int(res[0])
				if best_i < 0:
					var best_d2 := INF
					for i in hull_boxes.size():
						var d2 := p.distance_squared_to(p.clamp(hull_boxes[i].position, hull_boxes[i].end))
						if d2 < best_d2:
							best_d2 = d2
							best_i = i
			if best_i >= 0 and best_i < hull_boxes.size():
				hit = {"point": p, "dir": dir, "normal": -n if n.dot(dir) > 0.0 else n,
					"face_normal": n, "frac": la.distance_to(p) / seg_len, "box": hull_boxes[best_i], "box_i": best_i}
	if raw_envelope or structure == null or not structure.has_lost_chunks():
		return hit
	# Independent analytic interior check (never relying on TriangleMesh normal
	# flipping, which Godot always orients against the incoming ray): handles
	# multi-tick projectiles already inside an open breach cavity (even 1 mm past
	# the outer skin) while NEVER bypassing intact armor even when starting directly
	# ON an intact exterior surface (where Godot's intersect_segment skips t=0).
	# Fast O(1) AABB reject: 99.9% of projectiles start well outside hull_bounds
	# and never need the analytic interior / exact-surface boundary checks.
	var la_inside := false
	if hull_bounds.grow(0.05).has_point(la):
		la_inside = ShipBuilder.point_inside_hull(def, structure.attached, la, 0.0005)
		if not la_inside:
			var on_analytic := ShipBuilder.point_inside_hull(def, structure.attached, la, 0.0)
			if on_analytic and structure.is_point_in_lost_chunk(la, -1, -dir):
				la_inside = true
			elif (hit.is_empty() or la.distance_to(hit.point) > 0.005) \
					and (on_analytic or ShipBuilder.point_inside_hull(def, structure.attached, la, -0.02)) \
					and not ShipBuilder.point_inside_hull(def, structure.attached, la - dir * 0.01, 0.0):
				# Starting directly on a flat, sloped, or chamfered outer skin face
				# (where float rounding can place `la` ~1e-6 outside the analytic
				# envelope and Godot's intersect_segment skips t=0 faces): nudge 10 mm
				# backward along `-dir` so the plating sweep catches the exact outer face.
				var nudged := Ballistics.sweep_plating(la - dir * 0.01, lb, hull_boxes, hull_bounds, armor_mesh)
				if not nudged.is_empty() and la.distance_to(nudged.point) < 0.005:
					var n_orig_i := _box_orig_i[nudged.box_i] if nudged.box_i >= 0 and nudged.box_i < _box_orig_i.size() else -1
					if structure.is_point_in_lost_chunk(nudged.point, n_orig_i, nudged.normal):
						la_inside = true
					else:
						nudged.frac = clampf(la.distance_to(nudged.point) / seg_len, 0.0, 1.0)
						return nudged
	if la_inside and not hit.is_empty() and la.distance_to(hit.point) < 0.002:
		var touch_orig_i := _box_orig_i[hit.box_i] if hit.box_i >= 0 and hit.box_i < _box_orig_i.size() else -1
		if not structure.is_point_in_lost_chunk(hit.point, touch_orig_i, hit.normal):
			la_inside = false
	if la_inside:
		var max_d := seg_len if hit.is_empty() else minf(seg_len, la.distance_to(hit.point))
		var d0 := DamageModel.first_path_dist(self, la, dir)
		if d0 >= 0.0 and d0 <= max_d:
			var ip := la + dir * d0
			var bi := 0
			for i in hull_boxes.size():
				if hull_boxes[i].grow(0.05).has_point(ip):
					bi = i
					break
			return {"point": ip, "entry_origin": la, "dir": dir, "normal": -dir,
				"face_normal": -dir, "frac": d0 / seg_len,
				"box": hull_boxes[bi], "box_i": bi, "open_breach": true}
		if hit.is_empty():
			return {}
		# Reached the inner side of the far hull wall: pass out cleanly if that
		# far point is also inside a missing chunk wound, else hit the far wall!
		var far_orig_i := _box_orig_i[hit.box_i] if hit.box_i >= 0 and hit.box_i < _box_orig_i.size() else -1
		if structure.is_point_in_lost_chunk(hit.point, far_orig_i, -hit.normal):
			return {}
		return hit
	if hit.is_empty():
		return {}
	var hit_orig_i := _box_orig_i[hit.box_i] if hit.box_i >= 0 and hit.box_i < _box_orig_i.size() else -1
	if not structure.is_point_in_lost_chunk(hit.point, hit_orig_i, hit.normal):
		return hit
	var orig_p: Vector3 = hit.point
	var rem_len := maxf(orig_p.distance_to(lb), 0.0)
	var d_hit := DamageModel.first_path_dist(self, orig_p, dir)
	if d_hit <= rem_len:
		var ip := orig_p + dir * d_hit
		hit.point = ip
		hit["entry_origin"] = orig_p
		hit["open_breach"] = true
		hit.frac = clampf(la.distance_to(ip) / seg_len, 0.0, 1.0)
		return hit
	# Empty bay behind missing chunk: bound far-wall check strictly to `[orig_p, lb]`!
	if rem_len > 0.02:
		var far_side := armor_hit(lb, orig_p + dir * 0.01, true)
		if not far_side.is_empty():
			var far_orig_i := _box_orig_i[far_side.box_i] if far_side.box_i >= 0 and far_side.box_i < _box_orig_i.size() else -1
			if not structure.is_point_in_lost_chunk(far_side.point, far_orig_i, far_side.normal):
				var far_face_n: Vector3 = far_side.normal
				far_side["face_normal"] = far_face_n
				far_side.normal = -far_face_n if far_face_n.dot(dir) > 0.0 else far_face_n
				far_side.dir = dir
				far_side.frac = clampf(la.distance_to(far_side.point) / seg_len, 0.0, 1.0)
				return far_side
	# Nothing struck within `[la, lb]`: let the projectile continue cleanly next tick!
	return {}


## Closest approach of a world segment to the hull, returns [distance, local_point].
func proximity(p0: Vector3, p1: Vector3) -> Array:
	var a := p0 + (sim_pos - prev_position)
	var la := sim_inv_basis * (a - sim_pos)
	var lb := sim_inv_basis * (p1 - sim_pos)
	var seg := lb - la
	var seg_len2 := seg.length_squared()
	var inv_seg := (1.0 / seg_len2) if seg_len2 > 1e-8 else 0.0
	var best2 := INF
	var best_p := la
	for b in hull_boxes:
		var blo := b.position
		var bhi := b.end
		var t := clampf(((blo + bhi) * 0.5 - la).dot(seg) * inv_seg, 0.0, 1.0) if seg_len2 > 1e-8 else 0.0
		var p := la + seg * t
		for _it in 3:
			var c := p.clamp(blo, bhi)
			if seg_len2 <= 1e-8:
				break
			var nt := clampf((c - la).dot(seg) * inv_seg, 0.0, 1.0)
			if absf(nt - t) < 1e-5:
				break
			t = nt
			p = la + seg * t
		var d2 := p.distance_squared_to(p.clamp(blo, bhi))
		if d2 < best2:
			best2 = d2
			best_p = p
	return [sqrt(best2) if best2 < INF else INF, best_p]


## Nothing for the enemy to aim at: out of the fight or hidden from them.
func gone() -> bool:
	return hidden or is_out()


## Firing or being hit gives a stealth ship's position away for a while.
func reveal(secs := REVEAL_TIME) -> void:
	revealed_until = maxf(revealed_until, battle.time + secs)


func take_kinetic(hit: Dictionary, pen: float, dmg: float, spall: int, spall_len: float, spall_dmg: float, source: Ship, need_report := true, hits := 1) -> Array:
	_dmg_dyn_dirty = true
	if alive:
		last_damage_time = battle.time
		last_attacker = source
		reveal()
	var rep := DamageModel.kinetic(self, hit, pen, dmg, spall, spall_len, spall_dmg, source, need_report, hits)
	if structure != null and (not structure._failed.is_empty() or not structure._detached_chunks.is_empty()):
		structure.flush()
	return rep


## Fused C++17 fast path for 1x AI PDC hits (no report, alive non-player ship).
## Returns 0 on miss, 1 on resolved hit (writing world impact point to pm._hit_wp),
## or -1 to fall back to the full hit_test() + take_kinetic() path (open breach / unsynced).
func pdc_hit_fast(p0: Vector3, p1: Vector3, p_pen: float, p_dmg: float, shooter: Ship,
		pm: ProjectileManager, have_cam: bool, cam_pos: Vector3, n_ships: int) -> int:
	_dmg_dyn_dirty = true
	if armor_mesh == null:
		return 0
	if structure == null or battle_idx < 0 or battle == null:
		return -1
	var batch: FleetBatch = battle._batch
	if batch == null or not batch._has_kinetic_eval or battle_idx >= batch._pf_box_ver.size():
		return -1
	if _boxes_ver != batch._pf_box_ver[battle_idx]:
		batch.sync_ship_boxes(self)
	var bid := batch.get_instance_id()
	if _surf_batch_id != bid or _surf_sync_ver != (_mod_detach_ver ^ (_boxes_ver << 16)):
		if not batch.ensure_ship_surface(self):
			return -1
	var cs_r := crew_sys
	var cver_r := cs_r._crew_ver if cs_r != null else -2
	var rkey_r: int = structure.attached ^ (_mod_detach_ver << 16)
	if _ray_sync_batch_id != bid or _ray_sync_jnt_ver != rkey_r or _jnt_ver != rkey_r \
			or cs_r == null or _ray_sync_crew_ver != cver_r or _crew_ray_ver != cver_r \
			or _mod_lo.size() != modules.size() or _crew_pos_buf.size() != crew.size():
		if not batch.ensure_ship_ray(self):
			return -1
	var sp := sim_pos
	var inv_b := sim_inv_basis
	var la := inv_b * (p0 - prev_position)
	var lb := inv_b * (p1 - sp)
	var seg := lb - la
	var seg_len := seg.length()
	if seg_len < 1e-6:
		return 0
	var has_lost := structure.has_lost_chunks()
	if has_lost and hull_bounds.grow(0.05).has_point(la):
		for hb in hull_boxes:
			if hb.grow(0.025).has_point(la):
				if ShipBuilder.point_inside_hull(def, structure.attached, la, -0.02):
					return -1
				break
	var contact := armor_mesh.intersect_segment(la, lb)
	if contact.is_empty():
		return 0
	var p: Vector3 = contact.position
	var face_n: Vector3 = contact.normal
	var dir := seg / seg_len
	var surf_r_bounce := maxf(2.0, length * 0.02)
	var surf_r_pen := 1.5 + length * 0.005
	var surf_r_max := maxf(surf_r_bounce, surf_r_pen)
	var eres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"kinetic_eval_entry",
		battle_idx, p, la, lb, dir, face_n, structure.chunk_mask, armor_wear, structure.chunk_wear,
		p_pen, p_dmg, surf_r_max, crew_radius, 1, 2 if has_lost else 1)
	if not (eres is PackedFloat32Array) or (eres as PackedFloat32Array).size() < 12:
		return -1
	var arr: PackedFloat32Array = eres
	var orig_bi := int(arr[2])
	var open_breach := false
	var trace_origin := p
	var n_ext := int(arr[10])
	var n_path := int(arr[11])
	if has_lost and structure.is_point_in_lost_chunk(p, orig_bi, face_n):
		var rem_len := maxf(p.distance_to(lb), 0.0)
		if n_path > 0 and arr[12 + n_ext] <= rem_len:
			open_breach = true
			p = p + dir * arr[12 + n_ext]
		else:
			if rem_len > 0.02 and not armor_mesh.intersect_segment(lb, p + dir * 0.01).is_empty():
				return -1
			return 0
	# Commit entry hit & wear (100% parity with Ship.take_kinetic + DamageModel.kinetic).
	var was_alive := alive
	var eff_shooter: Ship = shooter if was_alive else null
	if was_alive:
		last_damage_time = battle.time
		last_attacker = eff_shooter
		reveal()
	else:
		pm.stats.wreck_hits += 1
	var status := 2 if open_breach else int(arr[0])
	var box_i := int(arr[1])
	var hit_box := hull_boxes[box_i] if (box_i >= 0 and box_i < hull_boxes.size()) else hull_bounds
	var ci := int(arr[3])
	var face := int(arr[4])
	var eff_armor := 0.0
	var entry_sec := structure.section_at(p) if open_breach else int(arr[8])
	var need_kchunk := false
	if not open_breach:
		var cur_w := armor_wear[face]
		var base_pl := maxf(0.0, armor - cur_w)
		var ci_up := ci >= 0 and structure.has_chunk(ci)
		var pl := minf(base_pl, maxf(0.0, armor - structure.chunk_wear[ci])) if ci_up else base_pl
		var cos_i_d := absf(dir.dot(face_n))
		eff_armor = pl / maxf(cos_i_d, 0.25)
		if cos_i_d < 0.17 and p_pen < pl * 6.0:
			status = 0
		elif p_pen <= eff_armor:
			status = 1
		else:
			status = 2
		var delta_w := p_dmg * _wear_per_dmg[box_i]
		var new_w := minf(armor, cur_w + delta_w)
		armor_wear[face] = new_w
		if new_w > _max_wear_mm:
			_max_wear_mm = new_w
		if ci_up:
			structure.chunk_wear[ci] = minf(armor, structure.chunk_wear[ci] + delta_w * 1.4)
			var cw_now := structure.chunk_wear[ci]
			if cw_now > _max_wear_mm:
				_max_wear_mm = cw_now
			if status >= 1:
				var ck: int = structure._ch_kind[ci]
				if ck != ShipBuilder.CHUNK_PLATING or p_dmg >= 130.0 or (cw_now / maxf(armor, 1.0)) > 0.65:
					need_kchunk = true
	var n := -face_n if face_n.dot(dir) > 0.0 else face_n
	var bounced := false
	var penetrated := false
	var through := false
	var leak := false
	var exit_leak := false
	var exit_p := Vector3.ZERO
	var exit_n := Vector3.ZERO
	var empty_rep := DamageModel._EMPTY_REPORT
	if status == 0:
		bounced = true
	elif status == 1:
		bounced = true
		if n_ext > 0:
			var r2b := surf_r_bounce * surf_r_bounce
			var exts := external_modules
			var sdmg := p_dmg * 0.5
			for k in n_ext:
				var ei := int(arr[12 + k])
				if ei >= 0 and ei < exts.size():
					var m := exts[ei]
					if not m.detached:
						var ma := m.aabb
						var dx := ma.position.x - p.x if p.x < ma.position.x else (p.x - ma.end.x if p.x > ma.end.x else 0.0)
						var dy := ma.position.y - p.y if p.y < ma.position.y else (p.y - ma.end.y if p.y > ma.end.y else 0.0)
						var dz := ma.position.z - p.z if p.z < ma.position.z else (p.z - ma.end.z if p.z > ma.end.z else 0.0)
						var d2 := dx * dx + dy * dy + dz * dz
						if d2 <= r2b:
							damage_module(m, sdmg, eff_shooter, empty_rep)
		if need_kchunk:
			structure.kinetic_chunk(ci, p_dmg, absf(dir.dot(n)), empty_rep, dir, false, 1)
	else:
		penetrated = true
		if need_kchunk:
			structure.kinetic_chunk(ci, p_dmg, absf(dir.dot(n)), empty_rep, dir, false, 1)
		var remaining := p_pen - eff_armor
		var entered_rem := remaining
		if not open_breach and crew_sys != null and entry_sec >= 0 and entry_sec < crew_sys.section_breaches.size() \
				and crew_sys.section_breaches[entry_sec] < 2 and structure.has_section(entry_sec):
			if crew_sys.on_penetration(p, p_dmg):
				leak = true
		if open_breach:
			DamageModel._surface(self, p, surf_r_pen, p_dmg * 0.4, eff_shooter, empty_rep)
		elif n_ext > 0:
			var r2p := surf_r_pen * surf_r_pen
			var exts := external_modules
			var sdmg := p_dmg * 0.4
			for k in n_ext:
				var ei := int(arr[12 + k])
				if ei >= 0 and ei < exts.size():
					var m := exts[ei]
					if not m.detached:
						var ma := m.aabb
						var dx := ma.position.x - p.x if p.x < ma.position.x else (p.x - ma.end.x if p.x > ma.end.x else 0.0)
						var dy := ma.position.y - p.y if p.y < ma.position.y else (p.y - ma.end.y if p.y > ma.end.y else 0.0)
						var dz := ma.position.z - p.z if p.z < ma.position.z else (p.z - ma.end.z if p.z > ma.end.z else 0.0)
						var d2 := dx * dx + dy * dy + dz * dz
						if d2 <= r2p:
							damage_module(m, sdmg, eff_shooter, empty_rep)
		var sp_buf: PackedVector3Array
		if was_alive:
			sp_buf = DamageModel._spall1_buf
			sp_buf[0] = DamageModel._cone_dir(dir, 0.5)
		else:
			sp_buf = DamageModel._EMPTY_SPALL
		var mods := modules
		var crw := crew
		var jnts := structure.joints
		var off := 12 + n_ext
		for _pi in n_path:
			if remaining <= 0.0:
				break
			var t_ent := arr[off]
			var typ := int(arr[off + 1])
			var idx := int(arr[off + 2])
			var span := arr[off + 3]
			off += 4
			if typ == 0:
				var m: ShipModule = mods[idx]
				if remaining < m.shielding:
					remaining = 0.0
					var sh_amt := p_dmg * ShipModule.SHIELDED_DAMAGE
					if not m._is_wpn and not m.offline and m.hp > sh_amt:
						m.last_hit = battle.time
						m.hp -= sh_amt
					else:
						damage_module(m, sh_amt, eff_shooter, empty_rep)
					break
				remaining -= m.shielding
				var p_amt := p_dmg * DamageModel.PATH_DAMAGE * m._hole_factor * (1.0 + minf(span, 6.0) * 0.08)
				if not m._is_wpn and not m.offline and m.hp > p_amt:
					m.last_hit = battle.time
					m.hp -= p_amt
				else:
					damage_module(m, p_amt, eff_shooter, empty_rep)
				remaining -= m.shielding + m.density * span * (0.25 + 0.75 * m.frac())
			elif typ == 2:
				if idx < jnts.size():
					structure.pierce(jnts[idx], p_dmg, empty_rep, trace_origin + dir * t_ent)
			else:
				if idx < crw.size():
					damage_crew(crw[idx], p_dmg * 0.6 + 45.0, eff_shooter, empty_rep)
				remaining -= DamageModel.CREW_STOP
		var has_far := 0
		var far_p := Vector3.ZERO
		var far_n := Vector3.ZERO
		var far_la := Vector3.ZERO
		var far_lb := Vector3.ZERO
		if remaining > 0.0:
			far_la = trace_origin + dir * (radius * 2.2)
			far_lb = trace_origin + dir * 0.01
			var fc := armor_mesh.intersect_segment(far_la, far_lb)
			if not fc.is_empty():
				has_far = 1
				far_p = fc.position
				var fc_n: Vector3 = fc.normal
				far_n = -fc_n if fc_n.dot(dir) < 0.0 else fc_n
		if has_far != 0 or was_alive:
			if was_alive and crew_sys != null and _ray_sync_crew_ver != crew_sys._crew_ver:
				batch.ensure_ship_ray(self)
			var dmg_far := (p_dmg * remaining / p_pen) if has_far != 0 else 0.0
			var fres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"kinetic_far_and_spall",
				battle_idx, has_far, far_p, far_la, far_lb, far_n,
				structure.chunk_mask, armor_wear, structure.chunk_wear, dmg_far,
				p + dir * 0.3, sp_buf, 4.0, crew_radius)
			if fres is PackedFloat32Array and (fres as PackedFloat32Array).size() >= 8:
				var farr: PackedFloat32Array = fres
				if has_far != 0 and int(farr[0]) >= 0:
					var f_orig := int(farr[1])
					var f_ci := int(farr[2])
					var f_face := int(farr[3])
					var far_open := has_lost and structure.is_point_in_lost_chunk(far_p, f_orig, far_n)
					var incidence := maxf(0.25, absf(dir.dot(far_n)))
					var far_plate := 0.0
					var far_sec := int(farr[7])
					if not far_open:
						var f_box := int(farr[0])
						var f_cur_w := armor_wear[f_face] if f_face >= 0 else 0.0
						var f_base := maxf(0.0, armor - f_cur_w)
						var f_ci_up := f_ci >= 0 and structure.has_chunk(f_ci)
						far_plate = minf(f_base, maxf(0.0, armor - structure.chunk_wear[f_ci])) if f_ci_up else f_base
						var f_delta := dmg_far * _wear_per_dmg[f_box]
						if f_face >= 0:
							var fnw := minf(armor, f_cur_w + f_delta)
							armor_wear[f_face] = fnw
							if fnw > _max_wear_mm:
								_max_wear_mm = fnw
						if f_ci_up:
							structure.chunk_wear[f_ci] = minf(armor, structure.chunk_wear[f_ci] + f_delta * 1.4)
							var fcw_now := structure.chunk_wear[f_ci]
							if fcw_now > _max_wear_mm:
								_max_wear_mm = fcw_now
						var spent_frac := clampf((entered_rem - remaining) / maxf(p_pen, 1.0), 0.0, 1.0)
						if spent_frac >= 0.12:
							var far_pr := crew_sys.section_pressure[far_sec] if crew_sys != null else 0.0
							structure.exit_blowout_chunk(f_ci, p_dmg, spent_frac, far_pr, empty_rep, dir)
					through = far_open or remaining * incidence > far_plate
					if through:
						exit_p = far_p
						exit_n = far_n
						if far_open:
							exit_leak = false
						elif entry_sec == far_sec:
							exit_leak = leak
						elif crew_sys != null and far_sec >= 0 and far_sec < crew_sys.section_breaches.size() \
								and crew_sys.section_breaches[far_sec] < 2 and structure.has_section(far_sec):
							exit_leak = crew_sys.on_penetration(far_p, p_dmg)
				if was_alive and farr.size() >= 10:
					var stype := int(farr[8])
					var sidx := int(farr[9])
					if stype == 1 and sidx >= 0 and sidx < crw.size():
						var cm: CrewMember = crw[sidx]
						if not cm.dead():
							damage_crew(cm, 6.0 * 1.6, eff_shooter, empty_rep, true)
					elif stype == 0 and sidx >= 0 and sidx < mods.size():
						var sm: ShipModule = mods[sidx]
						if not sm._is_wpn and not sm.offline and sm.hp > 6.0:
							sm.last_hit = battle.time
							sm.hp -= 6.0
						else:
							damage_module(sm, 6.0, eff_shooter, empty_rep)
	if not structure._failed.is_empty() or not structure._detached_chunks.is_empty():
		structure.flush()
	var sb := sim_basis
	var wp := sp + sb * p
	pm._hit_wp = wp
	var cam_d2 := wp.distance_squared_to(cam_pos) if have_cam else 0.0
	if not was_alive:
		if not have_cam or cam_d2 < 484000000.0:
			battle.effects.spark(wp)
		return 1
	var spark_lim := 16000000.0 if n_ships >= 600 else (64000000.0 if n_ships >= 120 else 484000000.0)
	if not have_cam or cam_d2 < spark_lim:
		battle.effects.spark(wp)
	if alive and have_cam and cam_d2 < 6250000.0:
		var close_cam := cam_d2 < 810000.0
		var scar_cd := 0.025 if close_cam else 0.06
		if n_ships < 120 or battle.time - _last_pdc_scar_t >= scar_cd:
			_last_pdc_scar_t = battle.time
			var h_vis := {"point": p, "dir": dir, "normal": n, "face_normal": face_n,
				"box": hit_box, "box_i": box_i, "penetrated": penetrated, "bounced": bounced,
				"through": through, "leak": leak, "exit_leak": exit_leak}
			if through:
				h_vis["exit_point"] = exit_p
				h_vis["exit_normal"] = exit_n
			battle.effects.small_impact(self, h_vis, close_cam)
	var ric_lim := 9000000.0 if n_ships >= 600 else (25000000.0 if n_ships >= 120 else 64000000.0)
	if bounced and (not have_cam or cam_d2 <= ric_lim):
		var wn := sb * n
		var refl := (sb * dir).bounce(wn)
		battle.effects.ricochet(wp, refl, wn, velocity, false)
	return 1


## Ultra-fast v2 resolver using resident C++ g_pre_cands[pc_i] + exact float64
## pdc_eval_pre_entry & pdc_eval_pre_far_spall (zero float32 unpacking, exact double parity).
func pdc_hit_prepassed_v2(pc_i: int, p1: Vector3, p_pen: float, p_dmg: float,
		shooter: Ship, pm: ProjectileManager, have_cam: bool, cam_pos: Vector3, n_ships: int,
		batch_e: PackedFloat64Array = _EMPTY_F64, batch_off := -1,
		wp_override := Vector3.INF, g_load_override := -1.0) -> int:
	_dmg_dyn_dirty = true
	if g_load_override >= 0.0:
		g_load = g_load_override
	var st := structure
	var cs := crew_sys
	var has_lost := st.has_lost_chunks()
	var e: PackedFloat64Array
	var bo := 0
	var used_batch := batch_off >= 0 and batch_off + 25 <= batch_e.size()
	if used_batch:
		e = batch_e
		bo = batch_off
	else:
		var eres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_eval_pre_entry",
			pc_i, battle_idx, armor_wear, st.chunk_wear, p_pen, p_dmg, 0)
		if not (eres is PackedFloat64Array) or (eres as PackedFloat64Array).size() < 25:
			return -1
		e = eres
	var status := int(e[bo])
	var ci := int(e[bo + 13])
	var p := Vector3(e[bo + 14], e[bo + 15], e[bo + 16])
	var dir := Vector3(e[bo + 17], e[bo + 18], e[bo + 19])
	var entry_sec := int(e[bo + 9])
	var has_far_bits := int(e[bo + 10])
	var has_far := has_far_bits & 1
	var near_spall := (has_far_bits & 2) != 0
	var n_hext := int(e[bo + 23])
	var n_path := int(e[bo + 24])
	var open_breach := false
	var trace_origin := p
	var far_wore := false
	if used_batch:
		if (has_far_bits & 16) != 0:
			open_breach = true
			status = 2
			p = trace_origin + dir * float(e[bo + 25 + n_hext])
	elif has_lost and st.is_point_in_lost_chunk(p, int(e[bo + 12]), Vector3(e[bo + 20], e[bo + 21], e[bo + 22])):
		if status < 2:
			var eres2: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_eval_pre_entry",
				pc_i, battle_idx, armor_wear, st.chunk_wear, p_pen, p_dmg, 1)
			if not (eres2 is PackedFloat64Array) or (eres2 as PackedFloat64Array).size() < 25:
				return -1
			e = eres2
			bo = 0
			has_far_bits = int(e[10])
			has_far = has_far_bits & 1
			near_spall = (has_far_bits & 2) != 0
			status = 2
			n_hext = int(e[23])
			n_path = int(e[24])
		if wp_override != Vector3.INF and battle._batch != null and (_pose_tick != battle._batch._kin_tick or _prev_stale):
			battle._batch.sync_ship_pose(self)
		var lb := sim_inv_basis * (p1 - sim_pos)
		var rem_len := maxf(p.distance_to(lb), 0.0)
		if n_path > 0 and e[bo + 25 + n_hext] <= rem_len:
			open_breach = true
			status = 2
			p = p + dir * float(e[bo + 25 + n_hext])
			entry_sec = st.section_at(p)
		else:
			if rem_len > 0.02 and not armor_mesh.intersect_segment(lb, p + dir * 0.01).is_empty():
				return -1
			return 0
	var bt: float = battle.time
	var was_alive := alive
	var eff_shooter: Ship = shooter if was_alive else null
	if was_alive:
		last_damage_time = bt
		last_attacker = eff_shooter
		revealed_until = maxf(revealed_until, bt + REVEAL_TIME)
	else:
		pm.stats.wreck_hits += 1
	var eff_armor := 0.0
	var need_kchunk := false
	var cos_i_d: float = e[bo + 8]
	if not open_breach:
		eff_armor = e[bo + 7]
		var face := int(e[bo + 1])
		armor_wear[face] = e[bo + 2]
		var ci_w := int(e[bo + 3])
		if ci_w >= 0:
			st.chunk_wear[ci_w] = e[bo + 4]
		if e[bo + 5] > _max_wear_mm:
			_max_wear_mm = e[bo + 5]
		need_kchunk = int(e[bo + 6]) != 0
	var bounced := false
	var penetrated := false
	var through := false
	var leak := false
	var exit_leak := false
	var exit_p := Vector3.ZERO
	var exit_n := Vector3.ZERO
	var empty_rep := DamageModel._EMPTY_REPORT
	if status == 0:
		bounced = true
	elif status == 1:
		bounced = true
		if n_hext > 0:
			var exts := external_modules
			var sdmg := p_dmg * 0.5
			for k in n_hext:
				var m := exts[int(e[bo + 25 + k])]
				if not m.detached:
					damage_module(m, sdmg, eff_shooter, empty_rep)
		if need_kchunk:
			if p_dmg < ShipStructure.KINETIC_REF * 0.65 and st.has_chunk(ci) and st._ch_kind[ci] == ShipBuilder.CHUNK_PLATING:
				var w_fk1 := st.chunk_wear[ci] / maxf(armor, 1.0)
				if w_fk1 > 0.65:
					var si_k1 := st._ch_sec[ci]
					if st.has_section(si_k1):
						var ov1 := (w_fk1 - 0.65) / 0.35
						var pr1 := cs.section_pressure[si_k1] if cs != null else 0.0
						var nb1 := maxf(0.0, st.chunk_bond[ci] - p_dmg * 2.8 * ov1 * ov1 * (1.0 + 0.8 * pr1 + 0.12 * g_load))
						if nb1 > 0.0:
							st.chunk_bond[ci] = nb1
						else:
							st.kinetic_chunk(ci, p_dmg, cos_i_d, empty_rep, dir, false, 1)
			else:
				st.kinetic_chunk(ci, p_dmg, cos_i_d, empty_rep, dir, false, 1)
	else:
		penetrated = true
		var cver_before := st.chunk_ver
		if need_kchunk:
			if p_dmg < ShipStructure.KINETIC_REF * 0.65 and st.has_chunk(ci) and st._ch_kind[ci] == ShipBuilder.CHUNK_PLATING:
				var w_fk2 := st.chunk_wear[ci] / maxf(armor, 1.0)
				if w_fk2 > 0.65:
					var si_k2 := st._ch_sec[ci]
					if st.has_section(si_k2):
						var ov2 := (w_fk2 - 0.65) / 0.35
						var pr2 := cs.section_pressure[si_k2] if cs != null else 0.0
						var nb2 := maxf(0.0, st.chunk_bond[ci] - p_dmg * 2.8 * ov2 * ov2 * (1.0 + 0.8 * pr2 + 0.12 * g_load))
						if nb2 > 0.0:
							st.chunk_bond[ci] = nb2
						else:
							st.kinetic_chunk(ci, p_dmg, cos_i_d, empty_rep, dir, false, 1)
			else:
				st.kinetic_chunk(ci, p_dmg, cos_i_d, empty_rep, dir, false, 1)
		var remaining := p_pen - eff_armor
		var entered_rem := remaining
		if not open_breach and cs != null and entry_sec >= 0 and entry_sec < cs.section_breaches.size() \
				and cs.section_breaches[entry_sec] < 2 and st.has_section(entry_sec):
			if p_dmg < 30.0:
				if randf() < 0.35:
					leak = cs.apply_pdc_breach(entry_sec, p)
			elif cs.on_penetration(p, p_dmg):
				leak = true
		if open_breach:
			DamageModel._surface(self, p, 1.5 + length * 0.005, p_dmg * 0.4, eff_shooter, empty_rep)
		elif n_hext > 0:
			var exts := external_modules
			var sdmg := p_dmg * 0.4
			for k in n_hext:
				var m := exts[int(e[bo + 25 + k])]
				if not m.detached:
					damage_module(m, sdmg, eff_shooter, empty_rep)
		var sp_dir := Vector3.ZERO
		var do_spall := 0
		var spall_traced := false
		var spall_pk := -1
		if was_alive:
			if near_spall or open_breach:
				sp_dir = DamageModel._cone_dir(dir, 0.5)
				do_spall = 1
				# Trace spall against pre-path crew/module snapshot (matches DamageModel:188,302)
				# so a crew casualty on the main path cannot redirect spall onto a module behind them.
				if battle._batch != null and battle._batch._has_pdc_spall_only:
					if cs != null and _ray_sync_crew_ver != cs._crew_ver:
						battle._batch.ensure_ship_ray(self)
					var sres_pre: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_eval_spall_only",
						battle_idx, p + dir * 0.3, sp_dir)
					if sres_pre is int:
						spall_pk = sres_pre
						spall_traced = true
			else:
				randf()
				randf()
		var mods := modules
		var crw := crew
		var jnts := st.joints
		var p_jamt := p_dmg * minf(1.0, sqrt(p_dmg / ShipStructure.KINETIC_REF)) * ShipStructure.KINETIC
		var poff := bo + 25 + n_hext
		for _pi in n_path:
			if remaining <= 0.0:
				break
			var t_ent: float = e[poff]
			var typ := int(e[poff + 1])
			var idx := int(e[poff + 2])
			var span: float = e[poff + 3]
			poff += 4
			if typ == 0:
				var m: ShipModule = mods[idx]
				if remaining < m.shielding:
					remaining = 0.0
					var sh_amt := p_dmg * ShipModule.SHIELDED_DAMAGE
					if not m._is_wpn and not m.offline and m.hp > sh_amt:
						m.last_hit = bt
						m.hp -= sh_amt
					else:
						damage_module(m, sh_amt, eff_shooter, empty_rep)
					break
				remaining -= m.shielding
				var p_amt := p_dmg * DamageModel.PATH_DAMAGE * m._hole_factor * (1.0 + minf(span, 6.0) * 0.08)
				if not m._is_wpn and not m.offline and m.hp > p_amt:
					m.last_hit = bt
					m.hp -= p_amt
				else:
					damage_module(m, p_amt, eff_shooter, empty_rep)
				remaining -= m.shielding + m.density * span * (0.25 + 0.75 * m.frac())
			elif typ == 2:
				if idx < jnts.size():
					var jj: ShipStructure.Joint = jnts[idx]
					if jj.hp > 0.0:
						var j_nhp := jj.hp - minf(p_jamt, jj.max_hp * ShipStructure.KINETIC_CAP) * jj._kt_cached
						if j_nhp > 0.0 and (jj.prefetched or j_nhp >= jj.max_hp * ShipStructure.PREFETCH_AT):
							jj.last_hit = bt
							var jp := trace_origin + dir * t_ent
							if jp != Vector3.ZERO:
								jj.last_hit_local = jp
							jj.hp = j_nhp
							_cmd_jnt_ver += 1
						else:
							st.pierce(jj, p_dmg, empty_rep, trace_origin + dir * t_ent)
			else:
				if idx < crw.size():
					damage_crew(crw[idx], p_dmg * 0.6 + 45.0, eff_shooter, empty_rep)
				remaining -= DamageModel.CREW_STOP
		var chunk_changed := st.chunk_ver != cver_before
		var far_unc := (has_far_bits & 4) != 0 or (chunk_changed and has_far != 0)
		var do_far := 1 if (remaining > 0.0 and has_far != 0 and not far_unc) else 0
		if remaining > 0.0 and far_unc:
			var far_side := armor_hit(trace_origin + dir * (radius * 2.2), trace_origin + dir * 0.01, true)
			if not far_side.is_empty():
				var far_orig := _box_orig_i[far_side.box_i] if (far_side.box_i >= 0 and far_side.box_i < _box_orig_i.size()) else -1
				var far_ci := chunk_at_hit(far_side.box_i, far_side.point, far_side.normal)
				var far_open := st.has_lost_chunks() and st.is_point_in_lost_chunk(far_side.point, far_orig, far_side.normal)
				var incidence := maxf(0.25, absf(dir.dot(far_side.normal)))
				var far_plate := 0.0
				var far_sec := -1
				if not far_open:
					far_wore = true
					far_plate = plate_and_wear_chunk(far_side.box_i, far_side.normal, far_ci, far_side.point, p_dmg * remaining / p_pen)
					var spent_frac := clampf((entered_rem - remaining) / maxf(p_pen, 1.0), 0.0, 1.0)
					far_sec = st.section_at(far_side.point)
					var far_pr := cs.section_pressure[far_sec] if cs != null else 0.0
					if spent_frac >= 0.12:
						st.exit_blowout_chunk(far_ci, p_dmg, spent_frac, far_pr, empty_rep, dir)
				if far_open or remaining * incidence > far_plate:
					through = true
					exit_p = far_side.point
					exit_n = far_side.normal
					if far_open:
						exit_leak = false
					elif entry_sec == far_sec:
						exit_leak = leak
					elif cs != null and far_sec >= 0 and far_sec < cs.section_breaches.size() \
							and cs.section_breaches[far_sec] < 2 and st.has_section(far_sec):
						exit_leak = cs.on_penetration(far_side.point, p_dmg)
		var far_done := false
		if do_far != 0 and (has_far_bits & 8) != 0:
			far_done = true
			var foff := bo + 25 + n_hext + n_path * 4
			var f_face := int(e[foff])
			var f_ci_w := int(e[foff + 1])
			var f_ci := int(e[foff + 2])
			var far_sec := int(e[foff + 3])
			var f_inc: float = e[foff + 5]
			var f_wpd: float = e[foff + 6]
			var f_arm: float = e[foff + 7]
			var far_open := ((has_far_bits & 32) != 0) if used_batch else (has_lost and st.is_point_in_lost_chunk(Vector3(e[foff + 8], e[foff + 9], e[foff + 10]), int(e[foff + 4]), Vector3(e[foff + 11], e[foff + 12], e[foff + 13])))
			var far_plate := 0.0
			if not far_open:
				far_wore = true
				var f_cur_w := armor_wear[f_face] if (f_face >= 0 and f_face < armor_wear.size()) else 0.0
				var f_base := maxf(0.0, f_arm - f_cur_w)
				far_plate = minf(f_base, maxf(0.0, f_arm - st.chunk_wear[f_ci_w])) if f_ci_w >= 0 else f_base
				var f_delta := (p_dmg * remaining / p_pen) * f_wpd
				if f_face >= 0:
					var fnw := minf(f_arm, f_cur_w + f_delta)
					armor_wear[f_face] = fnw
					if fnw > _max_wear_mm:
						_max_wear_mm = fnw
				if f_ci_w >= 0:
					var fcw := minf(f_arm, st.chunk_wear[f_ci_w] + f_delta * 1.4)
					st.chunk_wear[f_ci_w] = fcw
					var fcw_f := st.chunk_wear[f_ci_w]
					if fcw_f > _max_wear_mm:
						_max_wear_mm = fcw_f
				var spent_frac := clampf((entered_rem - remaining) / maxf(p_pen, 1.0), 0.0, 1.0)
				if spent_frac >= 0.12:
					var far_pr := cs.section_pressure[far_sec] if cs != null else 0.0
					st.exit_blowout_chunk(f_ci, p_dmg, spent_frac, far_pr, empty_rep, dir)
			through = far_open or (remaining * f_inc > far_plate)
			if through:
				exit_p = Vector3(e[foff + 8], e[foff + 9], e[foff + 10])
				exit_n = Vector3(e[foff + 11], e[foff + 12], e[foff + 13])
				if far_open:
					exit_leak = false
				elif entry_sec == far_sec:
					exit_leak = leak
				elif cs != null and far_sec >= 0 and far_sec < cs.section_breaches.size() \
						and cs.section_breaches[far_sec] < 2 and st.has_section(far_sec):
					if p_dmg < 30.0:
						if randf() < 0.35:
							exit_leak = cs.apply_pdc_breach(far_sec, exit_p)
					else:
						exit_leak = cs.on_penetration(exit_p, p_dmg)
		var need_far_ffi := do_far != 0 and not far_done
		var need_spall_ffi := do_spall != 0 and not spall_traced
		if need_far_ffi or need_spall_ffi:
			var fres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_eval_pre_far_spall",
				pc_i, battle_idx, armor_wear, st.chunk_wear, remaining, entered_rem, p_pen, p_dmg,
				1 if need_far_ffi else 0, 0, 1 if need_spall_ffi else 0, p + dir * 0.3, sp_dir)
			if fres is PackedFloat64Array and (fres as PackedFloat64Array).size() >= 18:
				var f: PackedFloat64Array = fres
				if need_far_ffi:
					var far_p := Vector3(f[9], f[10], f[11])
					var far_n := Vector3(f[12], f[13], f[14])
					var far_orig := int(f[17])
					var far_open := st.has_lost_chunks() and st.is_point_in_lost_chunk(far_p, far_orig, far_n)
					var far_sec := int(f[7])
					if not far_open:
						far_wore = true
						var f_face := int(f[1])
						if f_face >= 0 and f[2] >= 0.0:
							armor_wear[f_face] = f[2]
						var f_ci_w := int(f[3])
						if f_ci_w >= 0 and f[4] >= 0.0:
							st.chunk_wear[f_ci_w] = f[4]
						if f[5] > _max_wear_mm:
							_max_wear_mm = f[5]
						if f[6] >= 0.12:
							var far_pr := cs.section_pressure[far_sec] if cs != null else 0.0
							st.exit_blowout_chunk(int(f[8]), p_dmg, f[6], far_pr, empty_rep, dir)
					through = far_open or (int(f[0]) != 0)
					if through:
						exit_p = far_p
						exit_n = far_n
						if far_open:
							exit_leak = false
						elif entry_sec == far_sec:
							exit_leak = leak
						elif cs != null and far_sec >= 0 and far_sec < cs.section_breaches.size() \
								and cs.section_breaches[far_sec] < 2 and st.has_section(far_sec):
							exit_leak = cs.on_penetration(far_p, p_dmg)
				if need_spall_ffi:
					var stype_f := int(f[15])
					var sidx_f := int(f[16])
					if stype_f >= 0 and sidx_f >= 0:
						spall_pk = (stype_f << 32) | sidx_f
						spall_traced = true
		if spall_traced and spall_pk >= 0:
			var stype := spall_pk >> 32
			var sidx := spall_pk & 0xffffffff
			if stype == 1 and sidx < crw.size():
				var cm: CrewMember = crw[sidx]
				if not cm.dead():
					damage_crew(cm, 6.0 * 1.6, eff_shooter, empty_rep, true)
			elif stype == 0 and sidx < mods.size():
				var sm: ShipModule = mods[sidx]
				if not sm._is_wpn and not sm.offline and sm.hp > 6.0:
					sm.last_hit = bt
					sm.hp -= 6.0
				else:
					damage_module(sm, 6.0, eff_shooter, empty_rep)
	if not st._failed.is_empty() or not st._detached_chunks.is_empty():
		if battle._batch != null and (_pose_tick != battle._batch._kin_tick or _prev_stale):
			battle._batch.sync_ship_pose(self)
		st.flush()
	var wp := wp_override if wp_override != Vector3.INF else (sim_pos + sim_basis * p)
	pm._hit_wp = wp
	var cam_d2 := wp.distance_squared_to(cam_pos) if have_cam else 0.0
	if not was_alive:
		if not have_cam or cam_d2 < 484000000.0:
			battle.effects.spark(wp)
		return 2 if far_wore else 1
	var spark_lim := 16000000.0 if n_ships >= 600 else (64000000.0 if n_ships >= 120 else 484000000.0)
	if not have_cam or cam_d2 < spark_lim:
		battle.effects.spark(wp)
	var ric_lim := 9000000.0 if n_ships >= 600 else (25000000.0 if n_ships >= 120 else 64000000.0)
	var do_scar := alive and have_cam and cam_d2 < 6250000.0
	var do_ric := bounced and (not have_cam or cam_d2 <= ric_lim)
	if (do_scar or do_ric) and wp_override != Vector3.INF and battle._batch != null and (_pose_tick != battle._batch._kin_tick or _prev_stale):
		battle._batch.sync_ship_pose(self)
	if do_scar:
		var close_cam := cam_d2 < 810000.0
		var scar_cd := 0.025 if close_cam else 0.06
		if n_ships < 120 or bt - _last_pdc_scar_t >= scar_cd:
			_last_pdc_scar_t = bt
			var box_i := int(e[bo + 11])
			var hit_box := hull_boxes[box_i] if (box_i >= 0 and box_i < hull_boxes.size()) else hull_bounds
			var face_n := Vector3(e[bo + 20], e[bo + 21], e[bo + 22])
			var n := -face_n if face_n.dot(dir) > 0.0 else face_n
			var h_vis := {"point": p, "dir": dir, "normal": n, "face_normal": face_n,
				"box": hit_box, "box_i": box_i, "penetrated": penetrated, "bounced": bounced,
				"through": through, "leak": leak, "exit_leak": exit_leak}
			if through:
				h_vis["exit_point"] = exit_p
				h_vis["exit_normal"] = exit_n
			battle.effects.small_impact(self, h_vis, close_cam)
	if do_ric:
		var sb := sim_basis
		var face_n_r := Vector3(e[bo + 20], e[bo + 21], e[bo + 22])
		var n_r := -face_n_r if face_n_r.dot(dir) > 0.0 else face_n_r
		var wn := sb * n_r
		var refl := (sb * dir).bounce(wn)
		battle.effects.ricochet(wp, refl, wn, velocity, false)
	return 2 if far_wore else 1


## Resolves a 1x AI PDC hit whose entry/far BVH raycasts, box/chunk/section,
## external-module candidates, and path hits were pre-computed in batch_pdc_prepass().
## Uses exact GDScript float64 wear/plate math (zero precision drift).
func pdc_hit_prepassed(pre: PackedFloat32Array, off: int, p1: Vector3, p_pen: float, p_dmg: float,
		shooter: Ship, pm: ProjectileManager, have_cam: bool, cam_pos: Vector3, n_ships: int) -> int:
	var p := Vector3(pre[off], pre[off + 1], pre[off + 2])
	var dir := Vector3(pre[off + 3], pre[off + 4], pre[off + 5])
	var face_n := Vector3(pre[off + 6], pre[off + 7], pre[off + 8])
	var box_i := int(pre[off + 9])
	var orig_bi := int(pre[off + 10])
	var ci := int(pre[off + 11])
	var face := int(pre[off + 12])
	var entry_sec := int(pre[off + 13])
	var has_far_bits := int(pre[off + 14])
	var has_far := has_far_bits & 1
	var near_spall := (has_far_bits & 2) != 0
	var n_ext := int(pre[off + 26])
	var n_path := int(pre[off + 27])
	var has_lost := structure.has_lost_chunks()
	var open_breach := false
	var trace_origin := p
	if has_lost and structure.is_point_in_lost_chunk(p, orig_bi, face_n):
		var lb := sim_inv_basis * (p1 - sim_pos)
		var rem_len := maxf(p.distance_to(lb), 0.0)
		if n_path > 0 and pre[off + 28 + n_ext] <= rem_len:
			open_breach = true
			p = p + dir * pre[off + 28 + n_ext]
			entry_sec = structure.section_at(p)
		else:
			if rem_len > 0.02 and not armor_mesh.intersect_segment(lb, p + dir * 0.01).is_empty():
				return -1
			return 0
	var was_alive := alive
	var eff_shooter: Ship = shooter if was_alive else null
	if was_alive:
		last_damage_time = battle.time
		last_attacker = eff_shooter
		reveal()
	else:
		pm.stats.wreck_hits += 1
	var hit_box := hull_boxes[box_i] if (box_i >= 0 and box_i < hull_boxes.size()) else hull_bounds
	var status := 2
	var eff_armor := 0.0
	var need_kchunk := false
	var cos_i_d := absf(dir.dot(face_n))
	if not open_breach:
		var cur_w := armor_wear[face]
		var base_pl := maxf(0.0, armor - cur_w)
		var ci_up := ci >= 0 and structure.has_chunk(ci)
		var pl := minf(base_pl, maxf(0.0, armor - structure.chunk_wear[ci])) if ci_up else base_pl
		eff_armor = pl / maxf(cos_i_d, 0.25)
		if cos_i_d < 0.17 and p_pen < pl * 6.0:
			status = 0
		elif p_pen <= eff_armor:
			status = 1
		else:
			status = 2
		var delta_w := p_dmg * _wear_per_dmg[box_i]
		var new_w := minf(armor, cur_w + delta_w)
		armor_wear[face] = new_w
		if new_w > _max_wear_mm:
			_max_wear_mm = new_w
		if ci_up:
			structure.chunk_wear[ci] = minf(armor, structure.chunk_wear[ci] + delta_w * 1.4)
			var cw_now := structure.chunk_wear[ci]
			if cw_now > _max_wear_mm:
				_max_wear_mm = cw_now
			if status >= 1:
				var ck: int = structure._ch_kind[ci]
				if ck != ShipBuilder.CHUNK_PLATING or p_dmg >= 130.0 or (cw_now / maxf(armor, 1.0)) > 0.65:
					need_kchunk = true
	var n := -face_n if face_n.dot(dir) > 0.0 else face_n
	var bounced := false
	var penetrated := false
	var through := false
	var leak := false
	var exit_leak := false
	var exit_p := Vector3.ZERO
	var exit_n := Vector3.ZERO
	var empty_rep := DamageModel._EMPTY_REPORT
	if status == 0:
		bounced = true
	elif status == 1:
		bounced = true
		if n_ext > 0:
			var surf_r_bounce := maxf(2.0, length * 0.02)
			var r2b := surf_r_bounce * surf_r_bounce
			var exts := external_modules
			var sdmg := p_dmg * 0.5
			var eoff := off + 28
			for k in n_ext:
				var ei := int(pre[eoff + k])
				if ei >= 0 and ei < exts.size():
					var m := exts[ei]
					if not m.detached:
						var ma := m.aabb
						var dx := ma.position.x - p.x if p.x < ma.position.x else (p.x - ma.end.x if p.x > ma.end.x else 0.0)
						var dy := ma.position.y - p.y if p.y < ma.position.y else (p.y - ma.end.y if p.y > ma.end.y else 0.0)
						var dz := ma.position.z - p.z if p.z < ma.position.z else (p.z - ma.end.z if p.z > ma.end.z else 0.0)
						if dx * dx + dy * dy + dz * dz <= r2b:
							damage_module(m, sdmg, eff_shooter, empty_rep)
		if need_kchunk:
			structure.kinetic_chunk(ci, p_dmg, cos_i_d, empty_rep, dir, false, 1)
	else:
		penetrated = true
		if need_kchunk:
			structure.kinetic_chunk(ci, p_dmg, cos_i_d, empty_rep, dir, false, 1)
		var remaining := p_pen - eff_armor
		var entered_rem := remaining
		if not open_breach and crew_sys != null and entry_sec >= 0 and entry_sec < crew_sys.section_breaches.size() \
				and crew_sys.section_breaches[entry_sec] < 2 and structure.has_section(entry_sec):
			if crew_sys.on_penetration(p, p_dmg):
				leak = true
		var surf_r_pen := 1.5 + length * 0.005
		if open_breach:
			DamageModel._surface(self, p, surf_r_pen, p_dmg * 0.4, eff_shooter, empty_rep)
		elif n_ext > 0:
			var r2p := surf_r_pen * surf_r_pen
			var exts := external_modules
			var sdmg := p_dmg * 0.4
			var eoff := off + 28
			for k in n_ext:
				var ei := int(pre[eoff + k])
				if ei >= 0 and ei < exts.size():
					var m := exts[ei]
					if not m.detached:
						var ma := m.aabb
						var dx := ma.position.x - p.x if p.x < ma.position.x else (p.x - ma.end.x if p.x > ma.end.x else 0.0)
						var dy := ma.position.y - p.y if p.y < ma.position.y else (p.y - ma.end.y if p.y > ma.end.y else 0.0)
						var dz := ma.position.z - p.z if p.z < ma.position.z else (p.z - ma.end.z if p.z > ma.end.z else 0.0)
						if dx * dx + dy * dy + dz * dz <= r2p:
							damage_module(m, sdmg, eff_shooter, empty_rep)
		var sp_dir := DamageModel._cone_dir(dir, 0.5) if was_alive else Vector3.ZERO
		var mods := modules
		var crw := crew
		var jnts := structure.joints
		var poff := off + 28 + n_ext
		for _pi in n_path:
			if remaining <= 0.0:
				break
			var t_ent := pre[poff]
			var typ := int(pre[poff + 1])
			var idx := int(pre[poff + 2])
			var span := pre[poff + 3]
			poff += 4
			if typ == 0:
				var m: ShipModule = mods[idx]
				if remaining < m.shielding:
					remaining = 0.0
					var sh_amt := p_dmg * ShipModule.SHIELDED_DAMAGE
					if not m._is_wpn and not m.offline and m.hp > sh_amt:
						m.last_hit = battle.time
						m.hp -= sh_amt
					else:
						damage_module(m, sh_amt, eff_shooter, empty_rep)
					break
				remaining -= m.shielding
				var p_amt := p_dmg * DamageModel.PATH_DAMAGE * m._hole_factor * (1.0 + minf(span, 6.0) * 0.08)
				if not m._is_wpn and not m.offline and m.hp > p_amt:
					m.last_hit = battle.time
					m.hp -= p_amt
				else:
					damage_module(m, p_amt, eff_shooter, empty_rep)
				remaining -= m.shielding + m.density * span * (0.25 + 0.75 * m.frac())
			elif typ == 2:
				if idx < jnts.size():
					structure.pierce(jnts[idx], p_dmg, empty_rep, trace_origin + dir * t_ent)
			else:
				if idx < crw.size():
					damage_crew(crw[idx], p_dmg * 0.6 + 45.0, eff_shooter, empty_rep)
				remaining -= DamageModel.CREW_STOP
		if remaining > 0.0 and has_far != 0:
			var far_p := Vector3(pre[off + 15], pre[off + 16], pre[off + 17])
			var far_n := Vector3(pre[off + 18], pre[off + 19], pre[off + 20])
			var f_box := int(pre[off + 21])
			var f_orig := int(pre[off + 22])
			var f_ci := int(pre[off + 23])
			var f_face := int(pre[off + 24])
			var far_sec := int(pre[off + 25])
			var far_open := has_lost and structure.is_point_in_lost_chunk(far_p, f_orig, far_n)
			var incidence := maxf(0.25, absf(dir.dot(far_n)))
			var far_plate := 0.0
			if not far_open:
				var f_cur_w := armor_wear[f_face] if f_face >= 0 else 0.0
				var f_base := maxf(0.0, armor - f_cur_w)
				var f_ci_up := f_ci >= 0 and structure.has_chunk(f_ci)
				far_plate = minf(f_base, maxf(0.0, armor - structure.chunk_wear[f_ci])) if f_ci_up else f_base
				var f_delta := (p_dmg * remaining / p_pen) * _wear_per_dmg[f_box]
				if f_face >= 0:
					var fnw := minf(armor, f_cur_w + f_delta)
					armor_wear[f_face] = fnw
					if fnw > _max_wear_mm:
						_max_wear_mm = fnw
				if f_ci_up:
					structure.chunk_wear[f_ci] = minf(armor, structure.chunk_wear[f_ci] + f_delta * 1.4)
					var fcw_now := structure.chunk_wear[f_ci]
					if fcw_now > _max_wear_mm:
						_max_wear_mm = fcw_now
				var spent_frac := clampf((entered_rem - remaining) / maxf(p_pen, 1.0), 0.0, 1.0)
				if spent_frac >= 0.12:
					var far_pr := crew_sys.section_pressure[far_sec] if crew_sys != null else 0.0
					structure.exit_blowout_chunk(f_ci, p_dmg, spent_frac, far_pr, empty_rep, dir)
			through = far_open or remaining * incidence > far_plate
			if through:
				exit_p = far_p
				exit_n = far_n
				if far_open:
					exit_leak = false
				elif entry_sec == far_sec:
					exit_leak = leak
				elif crew_sys != null and far_sec >= 0 and far_sec < crew_sys.section_breaches.size() \
						and crew_sys.section_breaches[far_sec] < 2 and structure.has_section(far_sec):
					if p_dmg < 30.0:
						if randf() < 0.35:
							exit_leak = crew_sys.apply_pdc_breach(far_sec, far_p)
					else:
						exit_leak = crew_sys.on_penetration(far_p, p_dmg)
		if was_alive and (near_spall or open_breach):
			if crew_sys != null and _ray_sync_crew_ver != crew_sys._crew_ver:
				battle._batch.ensure_ship_ray(self)
			var sres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"kinetic_spall_one",
				battle_idx, p + dir * 0.3, sp_dir, 4.0, crew_radius)
			if sres is PackedInt32Array and (sres as PackedInt32Array).size() >= 2:
				var sarr: PackedInt32Array = sres
				var stype := sarr[0]
				var sidx := sarr[1]
				if stype == 1 and sidx >= 0 and sidx < crw.size():
					var cm: CrewMember = crw[sidx]
					if not cm.dead():
						damage_crew(cm, 6.0 * 1.6, eff_shooter, empty_rep, true)
				elif stype == 0 and sidx >= 0 and sidx < mods.size():
					var sm: ShipModule = mods[sidx]
					if not sm._is_wpn and not sm.offline and sm.hp > 6.0:
						sm.last_hit = battle.time
						sm.hp -= 6.0
					else:
						damage_module(sm, 6.0, eff_shooter, empty_rep)
	if not structure._failed.is_empty() or not structure._detached_chunks.is_empty():
		structure.flush()
	var sb := sim_basis
	var wp := sim_pos + sb * p
	pm._hit_wp = wp
	var cam_d2 := wp.distance_squared_to(cam_pos) if have_cam else 0.0
	if not was_alive:
		if not have_cam or cam_d2 < 484000000.0:
			battle.effects.spark(wp)
		return 1
	var spark_lim := 16000000.0 if n_ships >= 600 else (64000000.0 if n_ships >= 120 else 484000000.0)
	if not have_cam or cam_d2 < spark_lim:
		battle.effects.spark(wp)
	if alive and have_cam and cam_d2 < 6250000.0:
		var close_cam := cam_d2 < 810000.0
		var scar_cd := 0.025 if close_cam else 0.06
		if n_ships < 120 or battle.time - _last_pdc_scar_t >= scar_cd:
			_last_pdc_scar_t = battle.time
			var h_vis := {"point": p, "dir": dir, "normal": n, "face_normal": face_n,
				"box": hit_box, "box_i": box_i, "penetrated": penetrated, "bounced": bounced,
				"through": through, "leak": leak, "exit_leak": exit_leak}
			if through:
				h_vis["exit_point"] = exit_p
				h_vis["exit_normal"] = exit_n
			battle.effects.small_impact(self, h_vis, close_cam)
	var ric_lim := 9000000.0 if n_ships >= 600 else (25000000.0 if n_ships >= 120 else 64000000.0)
	if bounced and (not have_cam or cam_d2 <= ric_lim):
		var wn := sb * n
		var refl := (sb * dir).bounce(wn)
		battle.effects.ricochet(wp, refl, wn, velocity, false)
	return 1


func take_blast(local_point: Vector3, blast_radius: float, dmg: float, source: Ship, open_breach := false) -> Array:
	_dmg_dyn_dirty = true
	if alive:
		last_damage_time = battle.time
		last_attacker = source
		reveal()
	var rep := DamageModel.blast(self, local_point, blast_radius, dmg, source, open_breach)
	structure.flush()
	return rep


func damage_module(m: ShipModule, amount: float, source: Ship, report: Array) -> void:
	_dmg_dyn_dirty = true
	if is_player and battle.tutorial != null and battle.tutorial.chapter_idx < 11:
		amount = minf(amount, maxf(0.0, m.hp - m.max_hp * 0.45))
	var want_rep := not is_same(report, DamageModel._EMPTY_REPORT)
	var was := m.state() if want_rep else 0
	m.last_hit = battle.time
	if m.type == "pdc":
		_pdc_eff_ver += 1
		_wpn_eff_ver += 1
	elif m.type == "railgun":
		_wpn_eff_ver += 1
		if battle != null and battle._batch != null and battle._batch.rail_fleet_ready:
			for r in railguns:
				if r.module == m:
					r._rg_dirty_mask |= 4
					battle._batch.mark_rail_dirty(r)
	if m.take_damage(amount):
		if want_rep:
			report.append("%s destroyed" % m.display_name)
		# During a terminal blast, record the damage without scheduling
		# another countdown on a dead ship.
		if alive:
			_on_module_destroyed(m, source)
		elif m.type == "magazine":
			_lose_magazine_load()
	elif want_rep and m.state() > was and m.state() >= 2:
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
					if battle != null and battle._batch != null and (_pose_tick != battle._batch._kin_tick or _prev_stale):
						battle._batch.sync_ship_pose(self)
					sync_node_pose()
					var cook_pos := global_transform * m.aabb.get_center()
					battle.effects.cook_off(self, cook_pos, reach)
					battle.effects.debris(cook_pos, velocity, 14, clampf(reach * 0.08, 0.8, 2.8), def.livery)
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
	if battle != null and battle_idx >= 0 and battle_idx < battle.sh_out.size():
		battle.sh_out[battle_idx] = 1
	if battle != null:
		battle._alive_ver += 1
		if battle._batch != null:
			battle._batch.mark_torp_ship_dirty(self)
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
	if battle != null and battle._batch != null:
		battle._batch.sync_ship_pose(self, true)
	ang_vel += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * (4.0 / length)
	if battle != null and battle._batch != null:
		battle._batch.push_ship_pose(self)
	_has_hull_mod = true
	RenderLod.mark_ship_dirty(self)
	# Place the scars before separation so they travel with the torn section.
	battle.on_ship_destroyed(self, source, kind, origin, reach)
	structure.flush()
	power_down_wreck()


## Farthest corner distance of an AABB from `origin_local` (guarantees a section
## or chunk never vanishes while part of its mesh still protrudes outside the fireball).
static func _aabb_far_dist(box: AABB, origin: Vector3) -> float:
	var best2 := 0.0
	for k in 8:
		var d2 := box.get_endpoint(k).distance_squared_to(origin)
		if d2 > best2:
			best2 = d2
	return sqrt(best2)


## Sweeping wavefront obliteration for fusion reactor breaches:
## - Sections whose ENTIRE bounding volume (`d_far <= min(vap_core_r, wave_r)`)
##   lies inside the blinding plasma core vaporize cleanly (0 m protrusion!).
## - Sections whose ENTIRE bounding volume (`d_far <= min(shatter_r, wave_r)`)
##   lies inside the outer fireball shatter into compact charred 3D plates.
## - Partially engulfed sections (`d_near < wave_r < d_far`) NEVER disappear in
##   empty space: only their individual chunks engulfed inside `wave_r` strip/vaporize!
func vaporize_hull_sections(origin_local: Vector3, vap_core_r: float, shatter_r: float,
		wave_r: float) -> Dictionary:
	_dmg_dyn_dirty = true
	var out := {
		"vap_centers": PackedVector3Array(),
		"shatter_chunks": [] as Array[Dictionary],
		"partial_chunks": PackedInt32Array(),
		"oblit_mask": 0,
		"surviving": structure.attached if structure != null else 0,
	}
	if structure == null or wave_r <= 0.0:
		return out
	var lay := structure.layout
	var sec_boxes: Array = lay.sec_boxes
	var prev_mask := structure.attached
	var vap_limit := minf(vap_core_r, wave_r)
	var shat_limit := minf(shatter_r, wave_r)
	var oblit_mask := 0
	var shatter_mask := 0
	var partial_mask := 0
	for si in sec_boxes.size():
		if (prev_mask & (1 << si)) == 0:
			continue
		var sb: AABB = sec_boxes[si]
		var d_far := _aabb_far_dist(sb, origin_local)
		var d_near := Ship.aabb_distance(sb, origin_local)
		if d_far <= vap_limit:
			oblit_mask |= 1 << si
			(out.vap_centers as PackedVector3Array).append(global_transform * sb.get_center())
		elif d_far <= shat_limit:
			oblit_mask |= 1 << si
			shatter_mask |= 1 << si
			(out.vap_centers as PackedVector3Array).append(global_transform * sb.get_center())
		elif d_near < wave_r and d_far > shatter_r:
			partial_mask |= 1 << si
	var chunks: Array = lay.get("chunks", [])
	# On partially engulfed sections, strip/vaporize ONLY individual chunks whose
	# own farthest extent is inside the expanding plasma front (never popping an
	# entire forward hull section out of existence in clear dark space!).
	if partial_mask != 0:
		var part_ids := PackedInt32Array()
		var part_shat := 0
		for ci in chunks.size():
			if not structure.has_chunk(ci):
				continue
			var ch: Dictionary = chunks[ci]
			var csec: int = int(ch.section)
			if (partial_mask & (1 << csec)) == 0:
				continue
			var cb: AABB = ch.aabb
			var c_far := _aabb_far_dist(cb, origin_local)
			if c_far > wave_r:
				continue
			var c_near := Ship.aabb_distance(cb, origin_local)
			var is_vap := c_far <= vap_limit
			if is_vap or (c_near <= shat_limit and cb.size.length() <= 32.0 and part_shat < 4):
				structure.chunk_state[ci] = ShipStructure.CHUNK_DISINTEGRATED if is_vap else ShipStructure.CHUNK_DETACHED
				structure.chunk_bond[ci] = 0.0
				structure.chunk_mask[ci >> 3] = structure.chunk_mask[ci >> 3] & ~(1 << (ci & 7))
				structure.chunk_ver += 1
				structure._apply_chunk_joint_weakening(ci, [], not net_remote)
				part_ids.append(ci)
				if not is_vap:
					part_shat += 1
		if not part_ids.is_empty():
			out.partial_chunks = part_ids
	if oblit_mask == 0:
		if not net_remote and not structure._failed.is_empty():
			structure.flush()
		out.surviving = structure.attached
		return out
	# Select compact charred surviving hull plates (`span <= 26 m`) from shattered
	# sections — never giant 120 m full-length hull strips!
	if shatter_mask != 0:
		var shat_cands: Array[int] = []
		var max_span := 38.0 if length >= 300.0 else 28.0
		var fb_span := 65.0 if length >= 300.0 else 44.0
		for ci in chunks.size():
			var csec: int = int(chunks[ci].section)
			if (shatter_mask & (1 << csec)) != 0 and structure.has_chunk(ci):
				var span := (chunks[ci].aabb as AABB).size.length()
				if span <= max_span and span >= 2.2:
					shat_cands.append(ci)
		if shat_cands.is_empty():
			for ci in chunks.size():
				var csec: int = int(chunks[ci].section)
				if (shatter_mask & (1 << csec)) != 0 and structure.has_chunk(ci):
					if (chunks[ci].aabb as AABB).size.length() <= fb_span:
						shat_cands.append(ci)
		# Prefer compact medium-area plates (~20-55 m²) over huge strips or tiny slivers.
		shat_cands.sort_custom(func(a: int, b: int) -> bool:
			return absf(float(chunks[a].area) - 32.0) < absf(float(chunks[b].area) - 32.0))
		var max_rem := mini(shat_cands.size(), 6 if length >= 150.0 else 4)
		for k in max_rem:
			var ci := shat_cands[k]
			var ch: Dictionary = chunks[ci]
			var out_local := ((ch.center as Vector3) - origin_local)
			var out_n := out_local.normalized() if out_local.length_squared() > 1e-4 else (ch.normal as Vector3)
			(out.shatter_chunks as Array[Dictionary]).append({
				"ci": ci, "ch": ch, "csec": int(ch.section), "out_w": (global_basis * out_n).normalized(),
			})
	var surviving_mask := prev_mask & ~oblit_mask
	_apply_vaporized_mask_state(surviving_mask, oblit_mask, prev_mask, origin_local, false)
	if surviving_mask != 0 and not net_remote:
		var parts := structure.connected_components(surviving_mask)
		if parts.size() > 1:
			var keep := parts[0]
			var groups: Array[int] = parts.slice(1)
			var prior_lost := structure.all_lost_chunks()
			structure.attached = keep
			structure._powered_dirty = true
			var left_j: Array[ShipStructure.Joint] = []
			for j in structure.joints:
				if structure.has_section(j.a) and structure.has_section(j.b):
					left_j.append(j)
			structure.joints = left_j
			var kept_failed: Array[ShipStructure.Joint] = []
			for fj in structure._failed:
				if structure.has_section(fj.a) and structure.has_section(fj.b):
					kept_failed.append(fj)
			structure._failed = kept_failed
			break_away(groups, [], {}, {}, {}, PackedInt32Array(),
				hash([ship_name, keep, oblit_mask]) & 0xFFFF, prior_lost, {})
			surviving_mask = keep
			if not structure._failed.is_empty():
				structure.flush()
				surviving_mask = structure.attached
		elif not structure._failed.is_empty():
			structure.flush()
			surviving_mask = structure.attached
	out.oblit_mask = oblit_mask
	out.surviving = surviving_mask
	return out


## Applies the final deterministic blast recoil & tumble to surviving outer hull
## sections once the expanding reactor plasma wave finishes (keeping the hull and
## fireball co-located during consumption so nothing ever vanishes in clear space).
func apply_vaporize_recoil(origin_local: Vector3, prev_oblit: int) -> void:
	if net_remote or structure == null or structure.attached == 0 or prev_oblit == 0:
		return
	if battle != null and battle._batch != null:
		battle._batch.sync_ship_pose(self)
	var rem_c := hull_bounds.get_center()
	var kick_d := sim_basis * (rem_c - origin_local)
	kick_d = kick_d.normalized() if kick_d.length_squared() > 1e-4 else sim_basis.z
	velocity += kick_d * (14.0 if length < 100.0 else 32.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([ship_name, structure.attached, prev_oblit])
	var ax := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
	if ax.length_squared() > 1e-4:
		ang_vel += ax.normalized() * clampf(12.0 / maxf(length, 40.0), 0.08, 0.45)
	if battle != null and battle._batch != null:
		battle._batch.push_ship_pose(self)


## Shared authoritative & remote cleanup when sections are vaporized by a reactor breach.
func apply_remote_vaporized_mask(keep: int) -> void:
	if structure == null:
		return
	var prev_mask := structure.attached
	var oblit_mask := prev_mask & ~keep
	if oblit_mask == 0:
		return
	_apply_vaporized_mask_state(keep, oblit_mask, prev_mask, Vector3.ZERO, false)


func _apply_vaporized_mask_state(surviving_mask: int, oblit_mask: int, prev_mask: int,
		origin_local: Vector3, apply_impulse: bool) -> void:
	var lay := structure.layout
	var chunks: Array = lay.get("chunks", [])
	structure.attached = surviving_mask
	structure._powered_dirty = true
	for ci in chunks.size():
		if (oblit_mask & (1 << int(chunks[ci].section))) != 0 and structure.has_chunk(ci):
			structure.chunk_state[ci] = ShipStructure.CHUNK_DISINTEGRATED
			structure.chunk_bond[ci] = 0.0
			structure.chunk_mask[ci >> 3] = structure.chunk_mask[ci >> 3] & ~(1 << (ci & 7))
			structure.chunk_ver += 1
	# Prune joints touching obliterated sections (and any stale pending failures).
	var kept_joints: Array[ShipStructure.Joint] = []
	for j in structure.joints:
		if (surviving_mask & (1 << j.a)) != 0 and (surviving_mask & (1 << j.b)) != 0:
			kept_joints.append(j)
	structure.joints = kept_joints
	var kept_f: Array[ShipStructure.Joint] = []
	for fj in structure._failed:
		if (surviving_mask & (1 << fj.a)) != 0 and (surviving_mask & (1 << fj.b)) != 0:
			kept_f.append(fj)
	structure._failed = kept_f
	# Kill crew inside vaporized sections (keep roster slots intact for MP sync!).
	for c in crew:
		var csec := structure.section_at(c.pos)
		if (oblit_mask & (1 << csec)) != 0:
			c.hp = 0.0
	# Detach and disable all modules inside vaporized sections.
	var kept_ext: Array[ShipModule] = []
	var kept_mags: Array[ShipModule] = []
	for m in modules:
		var msi: int = int(lay.module_section.get(m.id, 0))
		if (oblit_mask & (1 << msi)) != 0:
			m.detached = true
			m.hp = 0.0
			m.offline = true
		else:
			if m.external and not m.detached:
				kept_ext.append(m)
			if m.type == "magazine" and not m.detached:
				kept_mags.append(m)
	external_modules = kept_ext
	_mod_detach_ver += 1
	magazines = kept_mags
	# Prune torpedo tubes on vaporized sections.
	var kept_tubes: Array = []
	var kept_tcd := PackedFloat32Array()
	var kept_tsec := PackedInt32Array()
	var kept_tchk := PackedInt32Array()
	for i in tubes.size():
		var tsi: int = _tube_sec[i] if i < _tube_sec.size() else 0
		if (oblit_mask & (1 << tsi)) == 0:
			kept_tubes.append(tubes[i])
			kept_tcd.append(tube_cd[i])
			kept_tsec.append(tsi)
			kept_tchk.append(_tube_chunk[i] if i < _tube_chunk.size() else -1)
	tubes = kept_tubes
	tube_cd = kept_tcd
	_tube_sec = kept_tsec
	_tube_chunk = kept_tchk
	# Remove mounts and drive plumes sitting on vaporized sections.
	var kept_pdcs: Array[PDC] = []
	var kept_pdc_ch := PackedInt32Array()
	for i in pdcs.size():
		var p := pdcs[i]
		var psi: int = p.mount_section if p.mount_section >= 0 else int(lay.module_section.get(p.module.id, 0))
		if (oblit_mask & (1 << psi)) != 0:
			p.module.detached = true
			p.module.hp = 0.0
			p.module.offline = true
			var pn := p.detach()
			if is_instance_valid(pn):
				pn.queue_free()
		else:
			kept_pdcs.append(p)
			kept_pdc_ch.append(_pdc_chunk[i] if i < _pdc_chunk.size() else -1)
	pdcs = kept_pdcs
	_pdc_chunk = kept_pdc_ch
	var kept_rails: Array[Railgun] = []
	var kept_rail_ch := PackedInt32Array()
	for i in railguns.size():
		var r := railguns[i]
		var rsi: int = r.mount_section if r.mount_section >= 0 else int(lay.module_section.get(r.module.id, 0))
		if (oblit_mask & (1 << rsi)) != 0:
			r.module.detached = true
			r.module.hp = 0.0
			r.module.offline = true
			r.charge = 0.0
			if r.rig() != null:
				var rn := r.rig().release_pose(r.aim_local)
				if is_instance_valid(rn):
					rn.queue_free()
		else:
			kept_rails.append(r)
			kept_rail_ch.append(_rail_chunk[i] if i < _rail_chunk.size() else -1)
	railguns = kept_rails
	_rail_chunk = kept_rail_ch
	var kept_plumes: Array = []
	for pl in _plumes:
		if (oblit_mask & (1 << int(pl[4]))) != 0:
			for idx in [0, 1, 5, 7]:
				if pl[idx] != null and is_instance_valid(pl[idx]):
					pl[idx].queue_free()
		else:
			kept_plumes.append(pl)
	_plumes = kept_plumes
	RenderLod.update_ship_plumes(self)
	sync_node_pose()
	_chunk_rev += 1
	_uploaded_chunk_stage = 0
	var saved_vap_skin: Dictionary = _uploaded_skin if not _uploaded_skin.is_empty() else _prov_skin
	_prov_skin = {}
	_prov_skin_chunks = {}
	if surviving_mask == 0:
		_uploaded_chunk_rev = _chunk_rev
		_uploaded_chunk_stage = 2
		_uploaded_mask = -1
		_uploaded_skin = {}
		_uploaded_extra = {}
		_uploaded_tear = []
		_sec_frac_cache.clear()
		hull_boxes.clear()
		_boxes_ver += 1
		_any_box_ver += 1
		WreckCollisions.mark_ship_boxes_dirty(self)
		if battle != null and battle._batch != null:
			battle._batch.mark_torp_ship_dirty(self)
		armor_wear.clear()
		_wear_per_dmg.clear()
		_box_sec.clear()
		_box_orig_i.clear()
		armor_mesh = null
		hull_tri = null
		_hull_sec_tris.clear()
		_hull_tri_ver += 1
		radius = 0.0
		if is_instance_valid(hull_mesh):
			hull_mesh.hide()
		if _tear_glow != null and is_instance_valid(_tear_glow):
			_tear_glow.queue_free()
			_tear_glow = null
	else:
		var hb: Array[AABB] = []
		var aw := PackedFloat32Array()
		var wpd := PackedFloat32Array()
		var bs := PackedInt32Array()
		var bo := PackedInt32Array()
		for i in hull_boxes.size():
			if (oblit_mask & (1 << _box_sec[i])) == 0:
				hb.append(hull_boxes[i])
				aw.append_array(armor_wear.slice(i * 6, i * 6 + 6))
				wpd.append(_wear_per_dmg[i])
				bs.append(_box_sec[i])
				bo.append(_box_orig_i[i])
		hull_boxes = hb
		_boxes_ver += 1
		_any_box_ver += 1
		WreckCollisions.mark_ship_boxes_dirty(self)
		if battle != null and battle._batch != null:
			battle._batch.mark_torp_ship_dirty(self)
		armor_wear = aw
		_wear_per_dmg = wpd
		_box_sec = bs
		_box_orig_i = bo
		armor_mesh = ShipBuilder.armor_mesh_filtered(def, surviving_mask, _excluded_appendage_boxes(surviving_mask))
		hull_tri = ShipBuilder.section_tri(def, surviving_mask, false)
		_hull_sec_tris.clear()
		_hull_tri_ver += 1
		_pending_tri_mask = surviving_mask if hull_tri == null else -1
		hull_bounds = hull_boxes[0] if not hull_boxes.is_empty() else AABB()
		radius = 0.0
		for b in hull_boxes:
			hull_bounds = hull_bounds.merge(b)
			for k in 8:
				radius = maxf(radius, b.get_endpoint(k).length())
		if is_instance_valid(hull_mesh):
			var kept_lost := structure.attached_lost_chunks()
			if kept_lost.is_empty():
				hull_mesh.mesh = ShipBuilder.section_mesh(def, surviving_mask, prev_mask, false, true, self)
				ShipBuilder._ORBITAL_LENS.suppress_shutter()
				ShipBuilder.darken_hull(def, surviving_mask, hull_mesh)
				if _tear_glow != null and is_instance_valid(_tear_glow):
					_tear_glow.queue_free()
				# Start seam glow cooled down (-4.5s) and skip sync first_folds
				# so reactor waves never stall the main thread.
				_tear_glow = ShipBuilder.tear_glow(def, surviving_mask, battle.time - 4.5, false)
				_tear_glow.visible = not _lod_mm_active
				add_child(_tear_glow)
				_uploaded_chunk_rev = _chunk_rev
				_uploaded_chunk_stage = 2
				_uploaded_mask = surviving_mask
				_uploaded_extra = {}
				_uploaded_tear = []
				_uploaded_skin = {}
			else:
				if not saved_vap_skin.is_empty():
					var kept_vap_extra := ShipBuilder.merge_sec_cache_extra(_sec_frac_cache, surviving_mask)
					ShipBuilder.publish_existing_skin(def, surviving_mask, saved_vap_skin, hull_mesh, true, kept_vap_extra)
				else:
					hull_mesh.mesh = ShipBuilder.section_mesh(def, surviving_mask, prev_mask, false, false)
					ShipBuilder._ORBITAL_LENS.suppress_shutter()
					ShipBuilder.darken_hull(def, surviving_mask, hull_mesh)
				if _tear_glow != null and is_instance_valid(_tear_glow):
					_tear_glow.queue_free()
				_tear_glow = ShipBuilder.HullLayer.new()
				_tear_glow.mesh = ArrayMesh.new()
				var tm := ShaderMaterial.new()
				tm.shader = ShipBuilder.TEAR_SHADER
				tm.set_shader_parameter(&"break_time", battle.time - 2.5)
				_tear_glow.material_override = tm
				_tear_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_tear_glow.visibility_range_end = 22000.0
				_tear_glow.visible = not _lod_mm_active
				add_child(_tear_glow)
				ShipBuilder.request_instance_fracture(def, surviving_mask, kept_lost,
					hull_mesh, _tear_glow, self, _chunk_rev, true)
		if apply_impulse and not net_remote:
			if battle != null and battle._batch != null:
				battle._batch.sync_ship_pose(self)
			var rem_c := hull_bounds.get_center()
			var kick_d := (sim_basis * (rem_c - origin_local))
			kick_d = kick_d.normalized() if kick_d.length_squared() > 1e-4 else sim_basis.z
			velocity += kick_d * (10.0 if length < 100.0 else 28.0)
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([ship_name, surviving_mask, oblit_mask])
			var ax := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
			if ax.length_squared() > 1e-4:
				ang_vel += ax.normalized() * clampf(12.0 / maxf(length, 40.0), 0.08, 0.45)
	if battle != null and battle._batch != null:
		battle._batch.push_ship_pose(self)
		battle._batch.sync_ship_boxes(self)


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
	ShipBuilder.darken_hull(def, structure.attached, hull_mesh)


# --- Structure --------------------------------------------------------------

## Single authoritative path for chunk loss consequences (mounts, tubes,
## modules, appendage hitboxes, crew open-vacuum blowdown). Shared by standalone
## break_chunks(), simultaneous break_away() seam cascades, remote and late-join.
func _apply_chunk_consequences(detached: PackedInt32Array, hit_dirs := {}, silent := false) -> Dictionary:
	var lay := structure.layout
	var chunks: Array = lay.chunks
	var det_set := {}
	var riders_by_chunk := {}
	var removed_app_boxes: Array[AABB] = []
	for ci in detached:
		if ci < 0 or ci >= chunks.size():
			continue
		var ch: Dictionary = chunks[ci]
		if not structure.has_section(int(ch.section)):
			continue
		det_set[ci] = true
		riders_by_chunk[ci] = [] as Array[Node3D]
		if int(ch.kind) == ShipBuilder.CHUNK_APPENDAGE:
			for ab: AABB in ch.appendage_boxes:
				removed_app_boxes.append(ab)
	if det_set.is_empty():
		return {}
	# Detach external PDCs, turret railguns, and torpedo tubes sitting on lost chunks.
	var kept_pdcs: Array[PDC] = []
	var kept_pdc_ch := PackedInt32Array()
	for i in pdcs.size():
		var p := pdcs[i]
		var pci: int = _pdc_chunk[i] if i < _pdc_chunk.size() else -1
		if det_set.has(pci):
			_mod_detach_ver += 1
			_pdc_eff_ver += 1
			p.module.detached = true
			p.module.hp = 0.0
			p.module.offline = true
			var detached_node := p.detach()
			if silent or structure.is_chunk_disintegrated(pci):
				if is_instance_valid(detached_node):
					detached_node.queue_free()
			else:
				(riders_by_chunk[pci] as Array[Node3D]).append(detached_node)
		else:
			kept_pdcs.append(p)
			kept_pdc_ch.append(pci)
	pdcs = kept_pdcs
	_pdc_chunk = kept_pdc_ch
	var kept_rails: Array[Railgun] = []
	var kept_rail_ch := PackedInt32Array()
	for i in railguns.size():
		var r := railguns[i]
		var rci: int = _rail_chunk[i] if i < _rail_chunk.size() else -1
		if det_set.has(rci):
			_mod_detach_ver += 1
			r.module.detached = true
			r.module.hp = 0.0
			r.module.offline = true
			r.charge = 0.0
			if battle != null and battle._batch != null and battle._batch.rail_fleet_ready:
				r._rg_dirty_mask |= 6
				battle._batch.mark_rail_dirty(r)
			if r.rig() != null:
				var rnode := r.rig().release_pose(r.aim_local)
				if silent or structure.is_chunk_disintegrated(rci):
					if is_instance_valid(rnode):
						rnode.queue_free()
				else:
					(riders_by_chunk[rci] as Array[Node3D]).append(rnode)
		else:
			kept_rails.append(r)
			kept_rail_ch.append(rci)
	railguns = kept_rails
	_rail_chunk = kept_rail_ch
	var kept_tubes: Array = []
	var kept_cd := PackedFloat32Array()
	var kept_tsec := PackedInt32Array()
	var kept_tch := PackedInt32Array()
	for i in tubes.size():
		var tci: int = _tube_chunk[i] if i < _tube_chunk.size() else -1
		if not det_set.has(tci):
			kept_tubes.append(tubes[i])
			kept_cd.append(tube_cd[i])
			kept_tsec.append(_tube_sec[i])
			kept_tch.append(tci)
	tubes = kept_tubes
	tube_cd = kept_cd
	_tube_sec = kept_tsec
	_tube_chunk = kept_tch
	# Check modules whose volume is largely removed or external mounts on detached chunks.
	for m in modules:
		if m.detached:
			continue
		var m_vol := maxf(m.aabb.get_volume(), 1e-3)
		for ci: int in det_set:
			var ch: Dictionary = chunks[ci]
			var inter: AABB = m.aabb.intersection(ch.aabb)
			if not inter.has_volume():
				continue
			var overlap := inter.get_volume() / m_vol
			if (m.external and overlap > 0.35) or (overlap > 0.55 and m.type not in ["reactor", "drive", "cic"]):
				m.detached = true
				_mod_detach_ver += 1
				if m.type == "pdc":
					_pdc_eff_ver += 1
					_wpn_eff_ver += 1
				elif m.type == "railgun":
					_wpn_eff_ver += 1
					if battle != null and battle._batch != null and battle._batch.rail_fleet_ready:
						for r in railguns:
							if r.module == m:
								r._rg_dirty_mask |= 4
								battle._batch.mark_rail_dirty(r)
				m.hp = 0.0
				m.offline = true
				if m.type == "magazine" and m.losses == 0:
					_lose_magazine_load()
				break
			elif int(ch.kind) == ShipBuilder.CHUNK_STRUCTURE and overlap > 0.25 and m.hp > 0.0 and not silent:
				m.hp = maxf(0.0, m.hp - m.max_hp * 0.48)
				if m.type == "pdc":
					_pdc_eff_ver += 1
					_wpn_eff_ver += 1
				elif m.type == "railgun":
					_wpn_eff_ver += 1
					if battle != null and battle._batch != null and battle._batch.rail_fleet_ready:
						for r in railguns:
							if r.module == m:
								r._rg_dirty_mask |= 4
								battle._batch.mark_rail_dirty(r)
				if m.hp <= 0.0:
					m.offline = true
					if alive:
						_on_module_destroyed(m, last_attacker)
			elif m.hp > 0.0 and m.aabb.grow(0.4).intersects(ch.aabb) and not silent:
				m.hp = maxf(1.0, m.hp - m.max_hp * 0.12)
				if m.type == "pdc":
					_pdc_eff_ver += 1
					_wpn_eff_ver += 1
				elif m.type == "railgun":
					_wpn_eff_ver += 1
					if battle != null and battle._batch != null and battle._batch.rail_fleet_ready:
						for r in railguns:
							if r.module == m:
								r._rg_dirty_mask |= 4
								battle._batch.mark_rail_dirty(r)
	# Tier-1 hitbox removal for detached CHUNK_APPENDAGE boxes.
	if not removed_app_boxes.is_empty():
		var hb: Array[AABB] = []
		var aw := PackedFloat32Array()
		var wpd := PackedFloat32Array()
		var bs := PackedInt32Array()
		var bo := PackedInt32Array()
		for i in hull_boxes.size():
			var orig_i := _box_orig_i[i]
			var app_c: int = lay.box_appendage_chunk[orig_i]
			if app_c >= 0 and not structure.has_chunk(app_c):
				continue
			hb.append(hull_boxes[i])
			aw.append_array(armor_wear.slice(i * 6, i * 6 + 6))
			wpd.append(_wear_per_dmg[i])
			bs.append(_box_sec[i])
			bo.append(orig_i)
		if not hb.is_empty():
			hull_boxes = hb
			armor_wear = aw
			_wear_per_dmg = wpd
			_box_sec = bs
			_box_orig_i = bo
			hull_bounds = hull_boxes[0]
			radius = 0.0
			for b in hull_boxes:
				hull_bounds = hull_bounds.merge(b)
				for k in 8:
					radius = maxf(radius, b.get_endpoint(k).length())
		armor_mesh = ShipBuilder.armor_mesh_filtered(def, structure.attached, _excluded_appendage_boxes())
	_boxes_ver += 1
	_any_box_ver += 1
	WreckCollisions.mark_ship_boxes_dirty(self)
	if battle != null and battle._batch != null:
		battle._batch.mark_torp_ship_dirty(self)
	_rake_until.fill(-10.0)
	_pdcs_idle = false
	_rails_idle = false
	if battle != null and battle._batch != null:
		battle._batch.sync_ship_pose(self)
		battle._batch.push_ship_pose(self)
		battle._batch.sync_ship_boxes(self)
	_has_hull_mod = true
	RenderLod.mark_ship_dirty(self)
	if crew_sys != null:
		var surviving_det := PackedInt32Array()
		for ci: int in det_set:
			surviving_det.append(ci)
		crew_sys.on_chunks_torn(surviving_det, hit_dirs, silent)
	return riders_by_chunk


## Emergent jointless structural breakup: detaches one or more cohesive
## multi-chunk clusters (severed anywhere along the 3D structural chunk graph,
## including mid-section splits) as solid tumbling ShipFragments with matching
## complementary HullFracture geometry, transferred turrets, modules & crew!
func break_clusters(clusters: Array, hit_dirs := {}, break_seed := 0) -> void:
	if clusters.is_empty():
		return
	var lay := structure.layout
	var chunks: Array = lay.chunks
	if break_seed == 0:
		break_seed = hash([ship_name, structure.chunk_ver, int(battle.time * 60.0)]) & 0xFFFF
	var mod_struct: Dictionary = lay.get("module_struct", {})
	var c_struct: PackedInt32Array = lay.get("chunk_struct", PackedInt32Array())
	var pdc_struct: PackedInt32Array = lay.get("pdc_struct", PackedInt32Array())
	var rng := RandomNumberGenerator.new()
	rng.seed = break_seed
	var cur_mass := maxf(mass_of(structure.attached) - structure.lost_chunk_mass_attached(), 1.0)
	var cur_i := maxf(cur_mass * length * length / 12.0, 100.0)
	var ship_cen := hull_bounds.get_center()
	var total_whole_lost := 0
	var lost_struct_boxes: Array[AABB] = []
	for cl_v in clusters:
		var cl: Dictionary = cl_v
		var s_ids: PackedInt32Array = cl.struct_ids
		var s_set := {}
		for scid in s_ids:
			s_set[scid] = true
			lost_struct_boxes.append(chunks[scid].aabb)
		var whole_lost: int = int(cl.whole_lost_secs)
		total_whole_lost |= whole_lost
		var cl_bb: AABB = (cl.bounds as AABB).grow(1.5)
		var riders: Array[Node3D] = []
		# 1. Detach modules inside the severed cluster.
		var mod_sec: Dictionary = lay.get("module_section", {})
		var kept_ext: Array[ShipModule] = []
		for m in modules:
			if m.detached:
				continue
			var m_sc: int = int(mod_struct.get(m.id, -1))
			var m_si: int = int(mod_sec.get(m.id, -1))
			if s_set.has(m_sc) or (m_si >= 0 and (whole_lost & (1 << m_si)) != 0):
				m.detached = true
				_mod_detach_ver += 1
				m.hp = 0.0
				m.offline = true
				if m == _breach_module:
					breach_timer = -1.0
					_breach_module = null
				if m.type == "magazine" and m.losses == 0:
					_lose_magazine_load()
			elif m.external:
				kept_ext.append(m)
		external_modules = kept_ext
		_mod_detach_ver += 1
		var kept_mags: Array[ShipModule] = []
		for m in magazines:
			if not m.detached:
				kept_mags.append(m)
		magazines = kept_mags
		# 2. Detach railguns inside the severed cluster -> ride away on the ShipFragment.
		var kept_rails: Array[Railgun] = []
		var kept_rail_ch := PackedInt32Array()
		for i in railguns.size():
			var r := railguns[i]
			var rch := _rail_chunk[i] if i < _rail_chunk.size() else -1
			var r_sc := c_struct[rch] if (rch >= 0 and rch < c_struct.size()) else -1
			var r_mod_sc := int(mod_struct.get(r.module.id, -1))
			var in_r := s_set.has(r_sc) or s_set.has(r_mod_sc) \
				or (r.mount_section >= 0 and (whole_lost & (1 << r.mount_section)) != 0) \
				or cl_bb.has_point(r.mount_pos)
			if in_r:
				r.module.detached = true
				r.module.hp = 0.0
				r.module.offline = true
				r.charge = 0.0
				if battle != null and battle._batch != null and battle._batch.rail_fleet_ready:
					r._rg_dirty_mask |= 6
					battle._batch.mark_rail_dirty(r)
				if r.rig() != null:
					var rn := r.rig().release_pose(r.aim_local)
					if is_instance_valid(rn):
						riders.append(rn)
			else:
				kept_rails.append(r)
				kept_rail_ch.append(rch)
		railguns = kept_rails
		_rail_chunk = kept_rail_ch
		# 3. Detach PDCs inside the severed cluster -> ride away on the ShipFragment.
		var kept_pdcs: Array[PDC] = []
		var kept_pdc_ch := PackedInt32Array()
		for i in pdcs.size():
			var p := pdcs[i]
			var pch := _pdc_chunk[i] if i < _pdc_chunk.size() else -1
			var p_sc := c_struct[pch] if (pch >= 0 and pch < c_struct.size()) else -1
			var p_idx_sc := pdc_struct[p.mount_idx] if (p.mount_idx >= 0 and p.mount_idx < pdc_struct.size()) else -1
			var p_mod_sc := int(mod_struct.get(p.module.id, -1))
			var in_p := s_set.has(p_sc) or s_set.has(p_idx_sc) or s_set.has(p_mod_sc) \
				or (p.mount_section >= 0 and (whole_lost & (1 << p.mount_section)) != 0) \
				or cl_bb.has_point(p.mount_pos)
			if in_p:
				p.module.detached = true
				p.module.hp = 0.0
				p.module.offline = true
				var pn := p.detach()
				if is_instance_valid(pn):
					riders.append(pn)
			else:
				kept_pdcs.append(p)
				kept_pdc_ch.append(pch)
		pdcs = kept_pdcs
		_pdc_chunk = kept_pdc_ch
		# 4. Detach torpedo tubes inside the severed cluster.
		var kept_tubes: Array = []
		var kept_cd := PackedFloat32Array()
		var kept_tsec := PackedInt32Array()
		var kept_tch := PackedInt32Array()
		for i in tubes.size():
			var tch := _tube_chunk[i] if i < _tube_chunk.size() else -1
			var t_sc := c_struct[tch] if (tch >= 0 and tch < c_struct.size()) else -1
			var in_t := s_set.has(t_sc) or (whole_lost & (1 << _tube_sec[i])) != 0 \
				or cl_bb.has_point(tubes[i].pos)
			if not in_t:
				kept_tubes.append(tubes[i])
				kept_cd.append(tube_cd[i])
				kept_tsec.append(_tube_sec[i])
				kept_tch.append(tch)
		tubes = kept_tubes
		tube_cd = kept_cd
		_tube_sec = kept_tsec
		_tube_chunk = kept_tch
		# 5. Remove drive plumes on wholly lost sections or inside cluster bounds.
		var kept_plumes: Array = []
		for pl in _plumes:
			var pl_sec: int = pl[4]
			var pl_pos: Vector3 = (pl[1] as Node3D).position if is_instance_valid(pl[1]) else (pl[3] as Vector3)
			if (whole_lost & (1 << pl_sec)) != 0 or cl_bb.has_point(pl_pos):
				if pl[0] != null: pl[0].queue_free()
				if pl[1] != null: pl[1].queue_free()
				if pl[5] != null: pl[5].queue_free()
				if pl[7] != null:
					pl[7].hide()
					pl[7].queue_free()
			else:
				kept_plumes.append(pl)
		_plumes = kept_plumes
		RenderLod.update_ship_plumes(self)
		_vis_throttle = -1.0
		# 6. Crew physically inside the severed cluster are carried away with the torn hull.
		var lost_crew := 0
		if crew_sys != null:
			if battle != null and battle._batch != null and battle._batch.crew_fleet_ready:
				battle._batch.pull_crew_ship(self)
			for c in crew:
				if c.dead():
					continue
				var in_cl := false
				for scid in s_ids:
					if (chunks[scid].aabb as AABB).grow(0.45).has_point(c.pos):
						in_cl = true
						break
				if in_cl:
					c.hp = 0.0
					c.task = "kia"
					c.task_label = "LOST"
					c.buckled = false
					lost_crew += 1
			if lost_crew > 0:
				crew_sys._c_dirty = true
				crew_sys._crew_ver += 1
				crew_sys._refresh_cache()
		# 7. Compute realistic separation velocity & tumble + opposite recoil on surviving ship.
		var com: Vector3 = cl.com
		var out_loc := com - ship_cen
		if out_loc.length_squared() < 0.25:
			out_loc = Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		var sep_dir := (global_basis * out_loc).normalized()
		var sep_spd := clampf(9.0 + sqrt(float(cl.mass_t)) * 0.14, 9.0, 26.0)
		var r_w := global_basis * com
		var vel_f := velocity + ang_vel.cross(r_w) + sep_dir * sep_spd
		var w_ax := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		if w_ax.length_squared() < 1e-4:
			w_ax = Vector3.UP
		var w_f := ang_vel + w_ax.normalized() * clampf(14.0 / maxf((cl.bounds as AABB).size.length(), 10.0), 0.08, 0.55)
		if not net_remote:
			var imp := sep_dir * (float(cl.mass_t) * sep_spd * 0.45)
			velocity -= imp / cur_mass
			ang_vel -= r_w.cross(imp) / cur_i
		var crew_note := " with %d crew" % lost_crew if lost_crew > 0 else ""
		_log("%s hull shears apart — structural section torn away%s" % [ship_name, crew_note], 2 if is_player else 1)
		battle.effects.break_off_cluster(self, cl, riders, vel_f, w_f, break_seed)
	# Update section mask for any wholly severed non-core sections & prune hull_boxes.
	if total_whole_lost != 0:
		structure.attached &= ~total_whole_lost
		structure._powered_dirty = true
		var left_j: Array[ShipStructure.Joint] = []
		for j in structure.joints:
			if structure.has_section(j.a) and structure.has_section(j.b):
				left_j.append(j)
		structure.joints = left_j
	var hb: Array[AABB] = []
	var aw := PackedFloat32Array()
	var wpd := PackedFloat32Array()
	var bs := PackedInt32Array()
	var bo := PackedInt32Array()
	for i in hull_boxes.size():
		if (total_whole_lost & (1 << _box_sec[i])) != 0:
			continue
		var bcen := hull_boxes[i].get_center()
		var swallowed := false
		for lsb in lost_struct_boxes:
			if lsb.grow(0.35).encloses(hull_boxes[i]) or (lsb.has_point(bcen) and hull_boxes[i].size.length() <= lsb.size.length() * 1.1):
				swallowed = true
				break
		if swallowed:
			continue
		hb.append(hull_boxes[i])
		aw.append_array(armor_wear.slice(i * 6, i * 6 + 6))
		wpd.append(_wear_per_dmg[i])
		bs.append(_box_sec[i])
		bo.append(_box_orig_i[i])
	if not hb.is_empty():
		hull_boxes = hb
		armor_wear = aw
		_wear_per_dmg = wpd
		_box_sec = bs
		_box_orig_i = bo
		hull_bounds = hull_boxes[0]
		radius = 0.0
		for b in hull_boxes:
			hull_bounds = hull_bounds.merge(b)
			for k in 8:
				radius = maxf(radius, b.get_endpoint(k).length())
	armor_mesh = ShipBuilder.armor_mesh_filtered(def, structure.attached, _excluded_appendage_boxes(structure.attached))
	_boxes_ver += 1
	_any_box_ver += 1
	WreckCollisions.mark_ship_boxes_dirty(self)
	if battle != null and battle._batch != null:
		battle._batch.mark_torp_ship_dirty(self)
	_rake_until.fill(-10.0)
	_pdcs_idle = false
	_rails_idle = false
	sync_node_pose()
	_chunk_rev += 1
	_uploaded_chunk_stage = 0
	if _tear_glow == null:
		_tear_glow = ShipBuilder.HullLayer.new()
		_tear_glow.mesh = ArrayMesh.new()
		var tm := ShaderMaterial.new()
		tm.shader = ShipBuilder.TEAR_SHADER
		tm.set_shader_parameter(&"break_time", battle.time)
		_tear_glow.material_override = tm
		_tear_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tear_glow.visibility_range_end = 22000.0
		_tear_glow.visible = not _lod_mm_active
		add_child(_tear_glow)
	elif _tear_glow.material_override is ShaderMaterial:
		(_tear_glow.material_override as ShaderMaterial).set_shader_parameter(&"break_time", battle.time)
	var lost_now := structure.attached_lost_chunks()
	if lost_now.is_empty():
		_prov_skin = {}
		_prov_skin_chunks = {}
		if is_instance_valid(hull_mesh):
			hull_mesh.mesh = ShipBuilder.section_mesh(def, structure.attached, structure.attached | total_whole_lost, false, true, self)
			ShipBuilder._ORBITAL_LENS.suppress_shutter()
			if not alive:
				ShipBuilder.darken_hull(def, structure.attached, hull_mesh)
		_uploaded_chunk_rev = _chunk_rev
		_uploaded_chunk_stage = 2
		_uploaded_mask = structure.attached
		_uploaded_extra = {}
		_uploaded_tear = []
		_uploaded_skin = {}
	elif not _lod_mm_active or is_hero_visible(16000.0) or battle == null or battle.ships.size() < 600:
		ShipBuilder.request_instance_fracture(def, structure.attached, lost_now,
			hull_mesh, _tear_glow, self, _chunk_rev, not alive)
	if battle != null and battle._batch != null:
		battle._batch.sync_ship_pose(self)
		battle._batch.push_ship_pose(self)
		battle._batch.sync_ship_boxes(self)
	_has_hull_mod = true
	RenderLod.mark_ship_dirty(self)
	if alive and not net_remote:
		_update_condition()
		_check_out_of_action()


## Standalone hull chunk breakoffs (without a full structural section failing).
func break_chunks(detached: PackedInt32Array, hit_dirs := {}, release := {}, break_seed := 0, silent := false) -> void:
	if detached.is_empty():
		return
	var chunks: Array = structure.layout.chunks
	if break_seed == 0:
		break_seed = hash([ship_name, structure.chunk_ver, int(battle.time * 60.0)]) & 0xFFFF
	var riders_by_chunk := _apply_chunk_consequences(detached, hit_dirs, silent)
	if riders_by_chunk.is_empty():
		return
	# Unconditionally increment revision, publish an immediate Frame-0 provisional
	# skin cut (eliminating duplicated plating while flying chunks leave), and
	# enqueue the full interior HullFracture worker upgrade.
	sync_node_pose()
	_chunk_rev += 1
	_uploaded_chunk_stage = 0
	if _tear_glow == null:
		_tear_glow = ShipBuilder.HullLayer.new()
		_tear_glow.mesh = ArrayMesh.new()
		var tm := ShaderMaterial.new()
		tm.shader = ShipBuilder.TEAR_SHADER
		tm.set_shader_parameter(&"break_time", battle.time)
		_tear_glow.material_override = tm
		_tear_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tear_glow.visibility_range_end = 22000.0
		_tear_glow.visible = not _lod_mm_active
		add_child(_tear_glow)
	elif _tear_glow.material_override is ShaderMaterial:
		(_tear_glow.material_override as ShaderMaterial).set_shader_parameter(&"break_time", battle.time)
	var lost_now := structure.attached_lost_chunks()
	# Distance-aware & incremental Frame-0 provisional skin cut:
	# - Distant ships (> 4.6 km from camera) or massive capital-ship multi-chunk
	#   salvos defer to WorkerThreadPool (zero main-thread freeze; Effects gates
	#   detached visuals until the worker uploads).
	# - Close-up hits incrementally cut ONLY newly detached chunks onto `_prov_skin`
	#   (O(1) per hit instead of re-cutting all N accumulated wounds!).
	var close_vis := is_hero_visible(7500.0)
	# Zero-stall, zero-gap lockstep:
	# - Only run a synchronous Frame-0 provisional cut for a single small-ship,
	#   non-rider chunk whose plate is ALREADY cached (or disintegrated) and when
	#   no fracture worker is in flight (< 3 ms, instant response with 0 gap).
	# - All multi-chunk salvos, capital ships, cold uncached plates, and rider-bearing
	#   chunks keep their panels cleanly attached on `hull_mesh` while both the full
	#   interior fracture AND async plate extractions finish in parallel (~2-5 frames),
	#   then publish hole + interior + detached 3D plates ATOMICALLY in one frame!
	var can_instant_single := false
	if close_vis and detached.size() == 1 and float(def.length) < 100.0 and not ShipBuilder.has_pending_instance_fracture(self):
		var ci0_chk := detached[0]
		if ci0_chk >= 0 and ci0_chk < chunks.size():
			var prior_for_chk := PackedInt32Array()
			for lci in lost_now:
				if lci != ci0_chk:
					prior_for_chk.append(lci)
			can_instant_single = ShipBuilder.has_cached_chunk(def, ci0_chk, prior_for_chk) or float(chunks[ci0_chk].area) <= 40.0
	if can_instant_single:
		var use_inc := not _prov_skin.is_empty()
		var ci0 := detached[0]
		var cut_list := PackedInt32Array()
		if use_inc:
			if not _prov_skin_chunks.has(ci0):
				cut_list.append(ci0)
		else:
			for ci in lost_now:
				if _visible_holes.has(ci) or ci == ci0:
					cut_list.append(ci)
		if not cut_list.is_empty():
			var base_ex: Dictionary = _uploaded_extra if _uploaded_mask == structure.attached else ShipBuilder.merge_sec_cache_extra(_sec_frac_cache, structure.attached)
			var base_tr: Array = _uploaded_tear if _uploaded_mask == structure.attached else ShipBuilder.merge_sec_cache_tear(_sec_frac_cache, structure.attached)
			var res_skin := ShipBuilder.apply_provisional_chunk_cut(def, structure.attached, cut_list,
				hull_mesh, _tear_glow, not alive, {}, _prov_skin if use_inc else {},
				PackedInt32Array(), base_ex, base_tr)
			if not res_skin.is_empty():
				_prov_skin = res_skin
			for ci in cut_list:
				_prov_skin_chunks[ci] = true
				_visible_holes[ci] = true
	elif not close_vis:
		_prov_skin.clear()
		_prov_skin_chunks.clear()
	# Build async Stage-2 fracture immediately for visible/Node3D ships; in 1000v1000
	# battles, distant MultiMesh ships cut synchronously on Frame 0 of MM->Node promotion
	# in RenderLod.update() and stream Stage-2 interiors immediately on promotion.
	if not _lod_mm_active or close_vis or is_hero_visible(16000.0) or battle == null or battle.ships.size() < 600:
		ShipBuilder.request_instance_fracture(def, structure.attached, lost_now,
			hull_mesh, _tear_glow, self, _chunk_rev, not alive)
	if not silent:
		var cur_mass := maxf(mass_of(structure.attached) - structure.lost_chunk_mass_attached(), 1.0)
		var cur_i := maxf(cur_mass * length * length / 12.0, 100.0)
		if not net_remote:
			for ci in detached:
				if ci < 0 or ci >= chunks.size():
					continue
				var ch: Dictionary = chunks[ci]
				var cmass: float = float(ch.mass_t)
				var kick_dir: Vector3 = global_basis * (ch.normal as Vector3)
				var impulse_vec := kick_dir * (cmass * 7.5)
				velocity -= impulse_vec / cur_mass
				ang_vel -= (global_basis * (ch.center as Vector3)).cross(impulse_vec) / cur_i
		battle.effects.break_off_chunks(self, detached, riders_by_chunk, hit_dirs, release, break_seed)
		if not net_remote and net_id > 0 and battle.net_sync != null:
			battle.net_sync.server_on_chunk_break(self, detached, break_seed, hit_dirs)
	if alive and not net_remote:
		_update_condition()
		_check_out_of_action()


## Upgrades a previously distant Stage-1 damaged hull to full Stage-2 furnished
## interior + exact hull_tri BVH when it enters close-up view or becomes subject.
func request_stage2_upgrade() -> void:
	if structure == null or not is_instance_valid(hull_mesh):
		return
	var lost_now := structure.attached_lost_chunks()
	if lost_now.is_empty():
		return
	ShipBuilder.request_stage2_upgrade(def, structure.attached, lost_now,
		hull_mesh, _tear_glow, self, _chunk_rev, not alive)


func _excluded_appendage_boxes(sec_mask := -1) -> Array[AABB]:
	var out: Array[AABB] = []
	var chunks: Array = structure.layout.get("chunks", [])
	for ci in structure.chunk_state.size():
		if structure.chunk_state[ci] != ShipStructure.CHUNK_ATTACHED:
			var ch: Dictionary = chunks[ci]
			if sec_mask >= 0 and (sec_mask & (1 << int(ch.section))) == 0:
				continue
			if int(ch.kind) == ShipBuilder.CHUNK_APPENDAGE:
				for ab: AABB in ch.appendage_boxes:
					out.append(ab)
	return out


## ShipStructure.flush separated the pieces in `groups` (section masks) at
## the joints in `torn`. Everything on them leaves the ship: components, crew,
## guns, tubes, drive nozzles and hull. Each piece tumbles off as wreckage;
## what stays fights on with the remaining systems.
func break_away(groups: Array[int], torn: Array, motion: Dictionary, flare := {}, release := {},
		seam_chunks := PackedInt32Array(), break_seed := 0,
		prior_lost: PackedInt32Array = PackedInt32Array(), hit_dirs := {}) -> void:
	sync_node_pose()
	var lay := structure.layout
	if break_seed == 0:
		break_seed = hash([ship_name, structure.attached, structure.chunk_ver, int(battle.time * 60.0)]) & 0xFFFF
	# Unconditionally invalidate ANY in-flight instance fracture job from the old mask!
	_chunk_rev += 1
	_uploaded_chunk_rev = _chunk_rev - 1
	_uploaded_chunk_stage = 0
	var saved_prov_skin: Dictionary = _uploaded_skin if not _uploaded_skin.is_empty() else _prov_skin
	var saved_prov_chunks: Dictionary = _visible_holes.duplicate() if not _uploaded_skin.is_empty() else _prov_skin_chunks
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
	var kept_ext: Array[ShipModule] = []
	# Keep `modules` fixed-length for the ship's lifetime so UDP telemetry indices never shift!
	for m in modules:
		if m.detached:
			continue
		var group := piece[lay.module_section[m.id]]
		if group < 0:
			if m.external:
				kept_ext.append(m)
			continue
		m.detached = true
		m.hp = 0.0
		m.offline = true
		if m == _breach_module:
			if alive and not net_remote and breach_timer > 0.0 and _breach_load > 0.0:
				flare = {"piece": groups[group], "origin": m.aabb.get_center(),
					"at": battle.time + breach_timer,
					"size": minf(42.0, m.aabb.size.length() * 1.8 * sqrt(_breach_load))}
			breach_timer = -1.0
			_breach_module = null
		if m.type == "magazine" and m.losses == 0:
			_lose_magazine_load()
	external_modules = kept_ext
	_mod_detach_ver += 1
	var kept_mags: Array[ShipModule] = []
	for m in magazines:
		if not m.detached:
			kept_mags.append(m)
	magazines = kept_mags
	var crew_lost := crew_sys.on_break_away(piece, groups.size(), torn)
	var silent_seam := net_remote and motion.is_empty()
	var dep_seam_riders := {}
	var dep_seam_set := {}
	var lay_chunks: Array = lay.get("chunks", [])
	for ci in seam_chunks:
		if ci >= 0 and ci < lay_chunks.size() and piece[int(lay_chunks[ci].section)] >= 0:
			dep_seam_set[ci] = true
			dep_seam_riders[ci] = [] as Array[Node3D]
	var kept_rails: Array[Railgun] = []
	var kept_rail_ch := PackedInt32Array()
	for i in railguns.size():
		var r := railguns[i]
		var rci: int = _rail_chunk[i] if i < _rail_chunk.size() else -1
		var gi_mod := piece[lay.module_section[r.module.id]]
		var gi_pos := piece[r.mount_section] if (r.mount_section >= 0 and r.mount_section < piece.size()) else -1
		var gi := gi_pos if gi_pos >= 0 else gi_mod
		if gi < 0:
			kept_rails.append(r)
			kept_rail_ch.append(rci)
		else:
			# Either the weapon's module or its barrel/mount section tore away from the reactor core.
			r.module.detached = true
			r.module.hp = 0.0
			r.module.offline = true
			r.charge = 0.0
			if battle != null and battle._batch != null and battle._batch.rail_fleet_ready:
				r._rg_dirty_mask |= 6
				battle._batch.mark_rail_dirty(r)
			if r.rig() != null:
				var rnode := r.rig().release_pose(r.aim_local)
				if dep_seam_set.has(rci):
					if silent_seam:
						if is_instance_valid(rnode):
							rnode.queue_free()
					else:
						(dep_seam_riders[rci] as Array[Node3D]).append(rnode)
				else:
					riders[gi].append(rnode)
	railguns = kept_rails
	_rail_chunk = kept_rail_ch
	var kept_pdcs: Array[PDC] = []
	var kept_pdc_ch := PackedInt32Array()
	for i in pdcs.size():
		var p := pdcs[i]
		var pci: int = _pdc_chunk[i] if i < _pdc_chunk.size() else -1
		var gi_mod := piece[lay.module_section[p.module.id]]
		var gi_pos := piece[p.mount_section] if (p.mount_section >= 0 and p.mount_section < piece.size()) else -1
		var gi := gi_pos if gi_pos >= 0 else gi_mod
		if gi < 0:
			kept_pdcs.append(p)
			kept_pdc_ch.append(pci)
		else:
			p.module.detached = true
			p.module.hp = 0.0
			p.module.offline = true
			var pnode := p.detach()
			if dep_seam_set.has(pci):
				if silent_seam:
					if is_instance_valid(pnode):
						pnode.queue_free()
				else:
					(dep_seam_riders[pci] as Array[Node3D]).append(pnode)
			else:
				riders[gi].append(pnode)
	pdcs = kept_pdcs
	_pdc_chunk = kept_pdc_ch
	var kept_tubes: Array = []
	var kept_cd := PackedFloat32Array()
	var kept_tsec := PackedInt32Array()
	var kept_tch := PackedInt32Array()
	for i in tubes.size():
		if piece[_tube_sec[i]] < 0:
			kept_tubes.append(tubes[i])
			kept_cd.append(tube_cd[i])
			kept_tsec.append(_tube_sec[i])
			kept_tch.append(_tube_chunk[i] if i < _tube_chunk.size() else -1)
	tubes = kept_tubes
	tube_cd = kept_cd
	_tube_sec = kept_tsec
	_tube_chunk = kept_tch
	var kept_plumes: Array = []
	for pl in _plumes:
		if piece[pl[4]] < 0:
			kept_plumes.append(pl)
		else:
			if pl[0] != null:
				pl[0].queue_free()
			if pl[1] != null:
				pl[1].queue_free()
			if pl[5] != null:
				pl[5].queue_free()
			pl[7].hide()
			pl[7].queue_free()
	_plumes = kept_plumes
	RenderLod.update_ship_plumes(self)
	_vis_throttle = -1.0
	var hb: Array[AABB] = []
	var aw := PackedFloat32Array()
	var wpd := PackedFloat32Array()
	var bs := PackedInt32Array()
	var bo := PackedInt32Array()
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
			bo.append(_box_orig_i[i])
	hull_boxes = hb
	_boxes_ver += 1
	_any_box_ver += 1
	WreckCollisions.mark_ship_boxes_dirty(self)
	if battle != null and battle._batch != null:
		battle._batch.mark_torp_ship_dirty(self)
	armor_wear = aw
	armor_mesh = ShipBuilder.armor_mesh_filtered(def, structure.attached, _excluded_appendage_boxes(structure.attached))
	_wear_per_dmg = wpd
	_box_sec = bs
	_box_orig_i = bo
	hull_bounds = hull_boxes[0]
	radius = 0.0
	for b in hull_boxes:
		hull_bounds = hull_bounds.merge(b)
		for i in 8:
			radius = maxf(radius, b.get_endpoint(i).length())
	if battle != null and battle._batch != null:
		battle._batch.sync_ship_pose(self)
		battle._batch.push_ship_pose(self)
		battle._batch.sync_ship_boxes(self)
	_has_hull_mod = true
	RenderLod.mark_ship_dirty(self)
	# Apply authoritative consequences (PDCs, tubes, modules, open-vacuum blowdown)
	# for any surviving-section chunks that detached simultaneously with this joint break!
	var seam_riders := {}
	if not seam_chunks.is_empty():
		seam_riders = _apply_chunk_consequences(seam_chunks, hit_dirs, silent_seam)
		for ci: int in dep_seam_riders:
			seam_riders[ci] = dep_seam_riders[ci]
	var previous := structure.attached
	for group in groups:
		previous |= group
	battle.effects.release_skin(hull_mesh)
	if _tear_glow != null:
		_tear_glow.queue_free()
	var all_lost := structure.all_lost_chunks()
	var prior_set := {}
	for ci in prior_lost:
		if _visible_holes.has(ci):
			prior_set[ci] = true
	var chunks_arr: Array = lay.get("chunks", [])
	var group_losts: Array[PackedInt32Array] = []
	var group_priors: Array[PackedInt32Array] = []
	var group_excls: Array = []
	for gi in groups.size():
		var g := groups[gi]
		var gl := PackedInt32Array()
		var gp := PackedInt32Array()
		for ci in all_lost:
			if ci >= 0 and ci < chunks_arr.size() and (g & (1 << int(chunks_arr[ci].section))) != 0:
				gl.append(ci)
				if prior_set.has(ci):
					gp.append(ci)
		group_losts.append(gl)
		group_priors.append(gp)
		group_excls.append(_excluded_appendage_boxes(g))
	# Never block the main thread on WorkerThreadPool.wait_for_group_task_completion()!
	# Newly detached chunks on this tick are gated in Effects._pending_chunks until
	# request_instance_fracture() finishes, so deferring provisional cuts is safe when
	# no prior holes exist; if previously opened wounds exist on a piece, preserve them
	# immediately via apply_provisional_chunk_cut() so old holes never temporarily close.
	var kept_lost := structure.attached_lost_chunks()
	var kept_prior := PackedInt32Array()
	for ci in kept_lost:
		if prior_set.has(ci):
			kept_prior.append(ci)
	var close_vis := is_hero_visible(4600.0)
	var torn_jis := PackedInt32Array()
	for j: ShipStructure.Joint in torn:
		torn_jis.append(j.index)
	var fast_cut := alive and close_vis and float(def.length) < 150.0 and groups.size() <= 2
	if kept_lost.is_empty():
		_prov_skin = {}
		_prov_skin_chunks = {}
		hull_mesh.mesh = ShipBuilder.section_mesh(def, structure.attached, previous, fast_cut, true, self)
		ShipBuilder._ORBITAL_LENS.suppress_shutter()
		if not alive:
			ShipBuilder.darken_hull(def, structure.attached, hull_mesh)
		_tear_glow = ShipBuilder.tear_glow(def, structure.attached, battle.time, fast_cut)
		add_child(_tear_glow)
		_uploaded_chunk_rev = _chunk_rev
		_uploaded_chunk_stage = 2
		_uploaded_mask = structure.attached
		_uploaded_extra = {}
		_uploaded_tear = []
		_uploaded_skin = {}
	else:
		_tear_glow = ShipBuilder.HullLayer.new()
		_tear_glow.mesh = ArrayMesh.new()
		var tm := ShaderMaterial.new()
		tm.shader = ShipBuilder.TEAR_SHADER
		tm.set_shader_parameter(&"break_time", battle.time)
		_tear_glow.material_override = tm
		_tear_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tear_glow.visibility_range_end = 22000.0
		add_child(_tear_glow)
		if kept_prior.is_empty() or not close_vis:
			_prov_skin = {}
			_prov_skin_chunks = {}
			hull_mesh.mesh = ShipBuilder.section_mesh(def, structure.attached, previous, fast_cut, false)
			ShipBuilder._ORBITAL_LENS.suppress_shutter()
			if not alive:
				ShipBuilder.darken_hull(def, structure.attached, hull_mesh)
		else:
			var use_inc := not saved_prov_skin.is_empty()
			var cut_list := kept_prior
			if use_inc:
				var missing := PackedInt32Array()
				for ci in kept_prior:
					if not saved_prov_chunks.has(ci):
						missing.append(ci)
				cut_list = missing
			var kept_br_extra := ShipBuilder.merge_sec_cache_extra(_sec_frac_cache, structure.attached)
			if use_inc and cut_list.is_empty() and (float(def.length) >= 100.0 or not fast_cut):
				ShipBuilder.publish_existing_skin(def, structure.attached, saved_prov_skin, hull_mesh, not alive, kept_br_extra)
				_prov_skin = saved_prov_skin
				_prov_skin_chunks = {}
				for ci in kept_prior:
					_prov_skin_chunks[ci] = true
			else:
				var new_skin := ShipBuilder.apply_provisional_chunk_cut(def, structure.attached, cut_list,
					hull_mesh, _tear_glow, not alive, {}, saved_prov_skin if use_inc else {},
					torn_jis if use_inc else PackedInt32Array(), kept_br_extra)
				_prov_skin = new_skin
				_prov_skin_chunks = {}
				for ci in kept_prior:
					_prov_skin_chunks[ci] = true
		if not _lod_mm_active or close_vis or is_hero_visible(16000.0) or battle == null or battle.ships.size() < 600:
			ShipBuilder.request_instance_fracture(def, structure.attached, kept_lost,
				hull_mesh, _tear_glow, self, _chunk_rev, not alive)
	hull_tri = ShipBuilder.section_tri(def, structure.attached, net_remote)   # clients skip step_body_serial
	_hull_sec_tris.clear()
	_hull_tri_ver += 1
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
	var com_kept := _section_centre(structure.attached)
	_aim_offset = com_kept
	var spawned_frags: Array[ShipFragment] = []
	spawned_frags.resize(groups.size())
	for gi in groups.size():
		var g := groups[gi]
		var com := _section_centre(g)
		var group_lost: PackedInt32Array = group_losts[gi]
		var group_prior: PackedInt32Array = group_priors[gi]
		var group_defer := group_prior.is_empty() or not close_vis
		var g_base_skin := {}
		var g_inc_joints := PackedInt32Array()
		var g_prov_chunks := group_prior
		if not group_defer and not saved_prov_skin.is_empty():
			g_base_skin = saved_prov_skin
			g_inc_joints = torn_jis
			var g_missing := PackedInt32Array()
			for ci in group_prior:
				if not saved_prov_chunks.has(ci):
					g_missing.append(ci)
			g_prov_chunks = g_missing
		var group_excl: Array[AABB] = group_excls[gi]
		if net_remote:
			if motion.has(g):
				var part: ShipFragment = battle.effects.break_off(self, g, com, riders[gi],
					motion[g][0], motion[g][1], torn, piece_boxes[gi], mass_of(g), previous,
					group_lost, group_excl, {}, null, group_defer, fast_cut, g_prov_chunks, g_base_skin, g_inc_joints)
				spawned_frags[gi] = part
				if not release.is_empty():
					part.sync_release(release.pose, release.at, battle.time)
				if flare.get("piece", 0) == g:
					part.carry_flare(flare)
			else:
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
		var fragment: ShipFragment = battle.effects.break_off(self, g, com, riders[gi], v, w, torn,
			piece_boxes[gi], mass_of(g), previous, group_lost, group_excl, {}, null, group_defer, fast_cut, g_prov_chunks, g_base_skin, g_inc_joints)
		spawned_frags[gi] = fragment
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
	# Build exact per-section owner table so simultaneous multi-joint breaks
	# attach every seam chunk to its true owning ship or ShipFragment.body!
	var section_owners := {}
	var ship_rel_v: Vector3 = release.get("vel", velocity)
	var ship_rel_w: Vector3 = release.get("ang_vel", ang_vel)
	for si in lay.sections.size():
		if structure.has_section(si):
			section_owners[si] = {"node": self, "frag": null, "vel": ship_rel_v, "ang_vel": ship_rel_w, "com": Vector3.ZERO}
		else:
			var gi := piece[si]
			if gi >= 0 and gi < spawned_frags.size() and is_instance_valid(spawned_frags[gi]):
				var sf := spawned_frags[gi]
				section_owners[si] = {"node": sf.body, "frag": sf, "vel": sf.velocity, "ang_vel": sf.ang_vel, "com": sf._hull_origin}
	var hit_locals := {}
	var async_seams := groups.size() >= 2 or not alive
	for j in torn:
		if j.last_hit_local != Vector3.ZERO:
			hit_locals[j.index] = j.last_hit_local
		battle.effects.structural_failure(self, j, section_owners, prior_lost, release, break_seed, async_seams)
	if not seam_chunks.is_empty():
		battle.effects.break_off_chunks(self, seam_chunks, seam_riders, hit_dirs, release, break_seed, Effects.MAX_CHUNK_EXTRACTS, section_owners)
	if net_remote:
		return
	if net_id > 0 and battle.net_sync != null:
		battle.net_sync.server_on_breakup(self, motion, flare, seam_chunks, break_seed, hit_locals, hit_dirs)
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
func set_lod(near: bool, drive_light: bool, light_target := 1.0, fade_dt := 0.0) -> void:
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
	var tgt := clampf(light_target, 0.0, 1.0) if drive_light else 0.0
	var next_fade := tgt if fade_dt <= 0.0 else move_toward(_drive_light_fade, tgt, fade_dt * 6.0)
	var eff_lit := next_fade > 0.005
	if lod_drive_light != eff_lit or absf(next_fade - _drive_light_fade) > 0.004:
		lod_drive_light = eff_lit
		_drive_light_fade = next_fade
		_sync_drive_lights()


func _sync_drive_lights() -> void:
	var burning := lod_drive_light and _drive_light_fade > 0.005 and _vis_lit and _vis_throttle > 0.01
	var power := _vis_throttle * 21.0 * (1.0 - _vis_drive_dmg * 0.35) * _drive_light_fade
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
	if _pooled_drives:
		_vis_throttle = t
		_vis_drive_dmg = drive_dmg
		_vis_lit = lit
		if not lit:
			_vis_flare = false
		else:
			_vis_flare = clampf((t - 0.16) / 0.84, 0.0, 1.0) > 0.01
		if lod_drive_light:
			_sync_drive_lights()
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
	# Keep weapon line-of-fire strictly deterministic across headless servers,
	# Web, and desktop clients: never depend on async visual fracture timing.
	var tm := hull_tri if (structure.attached == _full_mask and hull_tri != null) else armor_mesh
	return tm.intersect_segment(from, from + dir * seg_r).is_empty()


## Applies worker-rebuilt per-section TriangleMeshes for cut sections while
## reusing cached intact per-section BVHs for all untouched sections.
func apply_cut_sec_tris(g: Dictionary, mask: int, cut_sec_tris: Dictionary) -> void:
	var pair := ShipBuilder.get_intact_sec_tris(g, mask, "", cut_sec_tris)
	var intact_t: Array = pair[0]
	var intact_b: Array = pair[1]
	var nsec := intact_t.size()
	if _hull_sec_tris.size() != nsec:
		_hull_sec_tris.resize(nsec)
		_hull_sec_boxes.resize(nsec)
	for si in nsec:
		if (mask & (1 << si)) == 0:
			_hull_sec_tris[si] = null
			_hull_sec_boxes[si] = AABB()
		elif cut_sec_tris.has(si):
			var entry: Array = cut_sec_tris[si]
			_hull_sec_tris[si] = entry[0]
			_hull_sec_boxes[si] = entry[1]
		else:
			_hull_sec_tris[si] = intact_t[si]
			_hull_sec_boxes[si] = intact_b[si]
	_pending_tri_mask = -1
	_hull_tri_ver += 1


func has_hull_tri() -> bool:
	return not _hull_sec_tris.is_empty() or hull_tri != null


## Exact nearest intersection against the ship's current visual hull BVH
## (per-section when chunk-damaged, else monolithic hull_tri / armor_mesh).
func intersect_hull(from: Vector3, to: Vector3) -> Dictionary:
	if not _hull_sec_tris.is_empty():
		var best := {}
		var best_d2 := INF
		var att := structure.attached
		for si in _hull_sec_tris.size():
			if (att & (1 << si)) == 0:
				continue
			var tm: TriangleMesh = _hull_sec_tris[si]
			if tm == null:
				continue
			var bb: AABB = _hull_sec_boxes[si]
			if not bb.has_point(from) and not bb.has_point(to) and bb.intersects_segment(from, to) == null:
				continue
			var h := tm.intersect_segment(from, to)
			if not h.is_empty():
				var d2 := (h.position as Vector3).distance_squared_to(from)
				if d2 < best_d2:
					best_d2 = d2
					best = h
		return best
	var tm := hull_tri if hull_tri != null else armor_mesh
	if tm == null:
		return {}
	return tm.intersect_segment(from, to)


## Fast boolean segment occlusion check (short-circuits on first section hit).
func hull_blocks_segment(from: Vector3, to: Vector3) -> bool:
	if not _hull_sec_tris.is_empty():
		var att := structure.attached
		for si in _hull_sec_tris.size():
			if (att & (1 << si)) == 0:
				continue
			var tm: TriangleMesh = _hull_sec_tris[si]
			if tm == null:
				continue
			var bb: AABB = _hull_sec_boxes[si]
			if not bb.has_point(from) and not bb.has_point(to) and bb.intersects_segment(from, to) == null:
				continue
			if not tm.intersect_segment(from, to).is_empty():
				return true
		return false
	var tm := hull_tri if hull_tri != null else armor_mesh
	return tm != null and not tm.intersect_segment(from, to).is_empty()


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
	if not has_hull_tri() and armor_mesh == null:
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
		var hit := intersect_hull(q + n * reach, q - n * reach)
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

