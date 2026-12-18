extends Node3D
## Battle scene root: builds the environment above Earth, spawns both fleets,
## steps the whole simulation in a fixed order, and tracks the outcome.

const SUN_DIR := Vector3(0.62, 0.32, -0.72)
const MARS_START := Vector3(0, 3000, -62000)
const TIME_LIMIT := 1200.0

## Squadron templates of each fleet: [class id, slot] lists, slots given as
## (x right, y up, z toward own rear) from the squadron's flagship. Squadron k
## of a fleet flies template (start + k) % count: the player's fleet starts at
## a template carrying their class, the other fleet at a random one.
const MCRN_SLOTS := [Vector3(0, 0, 0), Vector3(-1800, 400, -2600), Vector3(1800, -400, -2600),
	Vector3(4500, 800, -1500), Vector3(-4500, 1600, -1500)]
const UNN_SLOTS := [Vector3(0, 0, 0), Vector3(-1800, 400, -2600), Vector3(1800, -400, -2600),
	Vector3(0, 1500, -3200), Vector3(0, -1500, -3200)]
const SQUADRONS := {
	"MCRN": [
		["donnager", "morrigan", "morrigan", "corvette", "corvette"],
		["scirocco", "morrigan", "light_cruiser", "heavy_frigate", "heavy_frigate"],
		["scirocco", "light_cruiser", "light_cruiser", "morrigan", "heavy_frigate"],
	],
	"UNN": [
		["truman", "munroe", "munroe", "munroe", "munroe"],
		["leonidas", "munroe", "munroe", "amun_ra", "amun_ra"],
		["nathan_hale", "munroe", "munroe", "munroe", "amun_ra"],
	],
	"LACONIA": [
		["magnetar", "pulsar", "pulsar", "pulsar", "pulsar"],
		["proteus", "proteus", "pulsar", "pulsar", "pulsar"],
		["proteus", "pulsar", "pulsar", "pulsar", "pulsar"],
	],
	"JOVIAN": [
		["borealis", "crucible", "crucible", "anvil", "anvil"],
		["crucible", "crucible", "anvil", "anvil", "anvil"],
		["borealis", "crucible", "anvil", "anvil", "anvil"],
	],
	"CHORUS": [
		["helios", "calyx", "calyx", "vesper", "vesper"],
		["calyx", "calyx", "vesper", "vesper", "vesper"],
		["helios", "calyx", "vesper", "vesper", "vesper"],
	],
	"OUTER": [
		["magnetar", "pulsar", "pulsar", "pulsar", "pulsar"],
		["borealis", "crucible", "crucible", "anvil", "anvil"],
		["helios", "calyx", "calyx", "vesper", "vesper"],
		["proteus", "proteus", "pulsar", "pulsar", "pulsar"],
		["crucible", "crucible", "anvil", "anvil", "anvil"],
		["calyx", "calyx", "vesper", "vesper", "vesper"],
	],
	"SOL": [
		["donnager", "morrigan", "morrigan", "corvette", "corvette"],
		["truman", "munroe", "munroe", "munroe", "munroe"],
		["scirocco", "morrigan", "light_cruiser", "heavy_frigate", "heavy_frigate"],
		["leonidas", "munroe", "munroe", "amun_ra", "amun_ra"],
		["scirocco", "light_cruiser", "light_cruiser", "morrigan", "heavy_frigate"],
		["nathan_hale", "munroe", "munroe", "munroe", "amun_ra"],
	],
}
const BRAWL_SQUADRONS := {
	"MCRN": [
		["corvette", "corvette", "morrigan", "morrigan", "heavy_frigate"],
		["corvette", "morrigan", "heavy_frigate", "heavy_frigate", "light_cruiser"],
	],
	"UNN": [
		["munroe", "munroe", "munroe", "amun_ra", "amun_ra"],
		["munroe", "munroe", "amun_ra", "amun_ra", "amun_ra"],
	],
	"LACONIA": [
		["proteus", "pulsar", "pulsar", "pulsar", "pulsar"],
		["pulsar", "pulsar", "pulsar", "pulsar", "pulsar"],
	],
	"JOVIAN": [
		["crucible", "anvil", "anvil", "anvil", "anvil"],
		["crucible", "crucible", "anvil", "anvil", "anvil"],
	],
	"CHORUS": [
		["calyx", "calyx", "vesper", "vesper", "vesper"],
		["calyx", "vesper", "vesper", "vesper", "vesper"],
	],
	"OUTER": [
		["proteus", "pulsar", "pulsar", "anvil", "vesper"],
		["crucible", "calyx", "pulsar", "anvil", "vesper"],
	],
	"SOL": [
		["corvette", "morrigan", "munroe", "heavy_frigate", "amun_ra"],
		["light_cruiser", "morrigan", "munroe", "corvette", "amun_ra"],
	],
}
## Squadron k's offset from the fleet origin (same axes as the roster slots).
const SQUADRON_OFFSETS := [Vector3(0, 0, 0), Vector3(-9000, 1500, 2500), Vector3(9000, -1500, 2500),
	Vector3(0, 6000, 5000), Vector3(0, -6000, 5000), Vector3(-9000, -4500, 7500)]

var ships: Array[Ship] = []
var torpedoes: Array[Torpedo] = []
var projectiles: ProjectileManager
var effects: Effects
var sfx: Sfx
var commanders: Array[FleetCommander] = []
var team_factions: Array[String] = ["MCRN", "UNN"]
var player: Ship = null          # null in an observer-only battle
var player_autopilot := false
var controller: PlayerController
var camera: Camera3D
var detail_sun: DirectionalLight3D
var director: ObserverCamera
const _FleetBatch := preload("res://scripts/fleet_batch.gd")
var index := ShipIndex.new()     # per-tick proximity snapshot of the fleets
var _batch := _FleetBatch.new()  # native C++/WASM batch simulation kernels
var observer := false            # camera follows the action instead of one ship
var _autopilot_before_observer := false
var hud: Hud
var _clean_view := false
var _hud_layer: CanvasLayer
var _crew_camera: Control
var crew_comms: CrewComms
var time := 0.0
var fragment_time := 0.0  # time represented by the current wreck poses
var ended := false
var end_time := -1.0
var winner := -1
var stats := {"torps_launched": [0, 0], "torps_hit": [0, 0], "torps_intercepted": [0, 0], "torps_spoofed": [0, 0], "player_kills": 0, "player_rail_hits": 0}

var _dead_torp_nodes: Array[Torpedo] = []   # freed late so stale refs stay valid
var _dead_torp_times := PackedFloat32Array()
var _dead_torp_head := 0
var _torp_active_ships: Array[Ship] = []    # ships with cooling tubes or queued salvos (O(active) commit in 1000v1000)
var _torp_active_set: Dictionary = {}

func register_torp_active(s: Ship) -> void:
	if not _torp_active_set.has(s):
		_torp_active_set[s] = true
		_torp_active_ships.append(s)
var _render_lod: Script = null
var _separated_time := 0.0
var autotest: AutotestDriver = null   # test harness, only with --autotest
var tutorial: TutorialDirector = null   # live Demo AI walkthrough, only when Game.tutorial
var net_sync: NetBattleSync = null      # authoritative multiplayer sync, only when Net.is_multiplayer()
# Hull-conducted audio state (RCS bursts, bulkhead groans, CIC pings, breach vents).
# Changing the listener changes which sounds play, independently of combat.
var _audio_rng := RandomNumberGenerator.new()
var _audio_ship: Ship = null
var _audio_prev_w := Vector3.ZERO
var _audio_rcs_was := false
var _audio_rcs_burst_cd := 0.0
var _audio_groan_cd := 0.0
var _audio_ping_cd := 0.0
var _ship_breach_until: Dictionary = {}   # Ship -> battle time venting subsides
var _ship_breach_count: Dictionary = {}   # Ship -> active breach intensity count
# Parallel physics worker state (used when fleet size >= PARALLEL_THRESHOLD).
const PARALLEL_THRESHOLD := 16
# Each group has more chunks than workers. Workers that finish a
# cheap batch can pick up another while a busy ship is still running.
# The short integration pass benefits from fewer thread wakeups.
const PARALLEL_CHUNKS := 32
const SIM_WORKERS := 7
const BODY_WORKERS := 3
var _use_threads: bool = not OS.has_feature("web") and OS.get_environment("FLIP_SINGLE_THREAD") != "1"
var _ai_list: Array[Ship] = []
var _ai_step_list: Array[Ship] = []
var _ai_pilot_list: Array[Ship] = []
var _ai_parity := 0
var _ai_init_done := false
var _ai_nb_bidx := PackedInt32Array()
var _ai_nb_efac := PackedInt32Array()
var _crew_phase := 0
var _ai_dt := 0.0
var _ai_dt_single := 0.0
var _ai_chunks := 1
var _ai_ev_nets: Array[NeuralNet] = []
var _ai_tc_nets: Array[NeuralNet] = []
var _body_dt := 0.0
var _body_chunks := 1
var _kin_pframe := -1
var _wpn_list: Array[Ship] = []
var _wpn_dt := 0.0
var _wpn_chunks := 1
# Per-tick lock-free Packed*Array snapshots for parallel threat/PDC workers.
var tp_pos := PackedVector3Array()
var tp_vel := PackedVector3Array()
var tp_acc := PackedVector3Array()
var tp_fac := PackedInt32Array()
var tp_tgt_idx := PackedInt32Array()
var tp_uid := PackedInt32Array()
var tp_net_cnt0 := PackedInt32Array()
var tp_net_cnt1 := PackedInt32Array()
var tp_list: Array[Torpedo] = []
var sh_pos := PackedVector3Array()
var sh_vel := PackedVector3Array()
var sh_fac := PackedInt32Array()
var sh_out := PackedByteArray()
var sh_vip_w := PackedFloat32Array()
var _rake_rr := 0
var _rake_tick := 0
var _warmup_vp: SubViewport = null
var _reveal_frames := 0
var _start_ambience_on_reveal := false
var _sfx_warm_done := false


static var _vm_ai_warmed := false
static var _vm_body_warmed := false
static var _vm_wpn_warmed := false


func _ready() -> void:
	Engine.physics_ticks_per_second = 60
	_audio_rng.seed = 0xA0D10
	if Game.autotest:
		if Game.autotest_seed >= 0:
			seed(Game.autotest_seed)
		Sfx._ensure_streams()
		_sfx_warm_done = true
	_build_environment()
	effects = Effects.new()
	effects.name = "Effects"
	effects.battle = self
	add_child(effects)
	projectiles = ProjectileManager.new()
	projectiles.name = "Projectiles"
	add_child(projectiles)
	projectiles.setup(self)
	_batch.refresh_caps()
	if DisplayServer.get_name() != "headless":
		Torpedo.prepare_meshes()
	sfx = Sfx.new()
	sfx.name = "Sfx"
	add_child(sfx)
	_resolve_team_factions()
	commanders = [FleetCommander.new(self, team_factions[0], 0), FleetCommander.new(self, team_factions[1], 1)]
	if Net.is_multiplayer():
		net_sync = NetBattleSync.new()
		net_sync.name = "NetSync"
		add_child(net_sync)
		net_sync.setup(self)
		if Net.is_server():
			net_sync.server_spawn_fleets()
	else:
		_spawn_fleets()
	_batch.init_pdc_fleet(ships)
	_batch.init_rail_fleet(ships)
	if not Net.is_multiplayer():
		_batch.init_crew_fleet(ships)
	camera = Camera3D.new()
	camera.near = 0.5
	camera.far = 400000.0
	camera.fov = 70.0
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	camera.current = true
	director = ObserverCamera.new(self)
	observer = (player == null) and not Net.is_client()
	controller = PlayerController.new()
	controller.name = "PlayerController"
	add_child(controller)
	controller.setup(self, player, camera)
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud_layer = layer
	hud = Hud.new()
	hud.name = "Hud"
	layer.add_child(hud)
	hud.setup(self)
	if not Net.is_dedicated_server():
		var crew_view := preload("res://scripts/crew_view.gd").new()
		crew_view.name = "CrewView"
		hud.add_child(crew_view)
		_crew_camera = crew_view
		if OS.get_cmdline_user_args().has("--cinematic"):
			_set_clean_view(true)
	crew_comms = CrewComms.new()
	if ResourceLoader.exists("res://scripts/render_lod.gd"):
		_render_lod = load("res://scripts/render_lod.gd")
	if Game.tutorial:
		tutorial = TutorialDirector.new()
		tutorial.name = "Tutorial"
		add_child(tutorial)
		tutorial.setup(self)
	if Game.autotest:
		autotest = AutotestDriver.new()
		autotest.name = "Autotest"
		add_child(autotest)
		autotest.setup(self)
	elif not Game.tutorial and not Net.is_dedicated_server():
		capture_flight_input()
	if not OS.has_feature("web") and ShipBuilder.fracture_enabled():
		ShipBuilder.warm_fracture_vm()
	# The fleet benchmark uses the same shader warmup as interactive play.
	if not Net.is_dedicated_server() and (not Game.autotest or "--bench-fleet" in OS.get_cmdline_user_args()):
		_warmup_vp = Warmup.create_battle_shader_burst(self)
		_reveal_frames = 2
		# Let WebGL finish the first scene draw before the machinery
		# and breathing loops fade in. Input and one-shot cues stay live.
		if OS.has_feature("web") and sfx.is_processing():
			_start_ambience_on_reveal = true
			sfx.set_process(false)
	# For 500v500 super-fleets (600+ ships, non-MP, non-autotest), run physics at 30 Hz
	# with full Godot 4.7 3D physics interpolation & GPU battle_now smoothing at 60-144+ FPS.
	Engine.physics_ticks_per_second = 30 if (ships.size() >= 600 and not Net.is_multiplayer() and not Game.autotest) else 60
	var n := ships.size() / 2
	if Game.tutorial:
		log_event("CIC Training Theatre active — Demo AI walking through all flight, weapon, crew, and PDC systems (F2 to take control).", 4, null)
	elif not Net.is_multiplayer():
		log_event("Battle stations. The %s fleet (%d ships) is burning for high orbit; the %s fleet (%d ships) moves to intercept." % [team_factions[0], n, team_factions[1], n], 4, null)


## A server can start a match or hand over a ship long after the last
## user gesture. Browsers only allow pointer lock with recent input.
func capture_flight_input() -> void:
	if OS.has_feature("web"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			return
		if JavaScriptBridge.eval("navigator.userActivation?.isActive === false", true):
			# PlayerController captures the mouse on the next flight click.
			if hud != null:
				hud.flash("Click to capture the mouse")
			return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func team_of_faction(fac: String) -> int:
	if fac == team_factions[0]:
		return 0
	if fac == team_factions[1]:
		return 1
	return 0 if fac == ShipDefs.FACTION_MCRN else 1


func _resolve_team_factions() -> void:
	if Net.is_multiplayer() or Game.tutorial:
		team_factions = ["MCRN", "UNN"]
		return
	if Game.forced_factions.size() >= 2 and SQUADRONS.has(Game.forced_factions[0]) and SQUADRONS.has(Game.forced_factions[1]):
		team_factions = [Game.forced_factions[0], Game.forced_factions[1]]
		return
	var sel_fac: String = String(ShipDefs.get_def(Game.selected_class).faction)
	var en_fac: String = Game.enemy_faction if SQUADRONS.has(Game.enemy_faction) else Game.default_enemy_for(sel_fac)
	if sel_fac == ShipDefs.FACTION_UNN and en_fac == ShipDefs.FACTION_MCRN:
		team_factions = ["MCRN", "UNN"]
	else:
		team_factions = [sel_fac, en_fac]


func _build_environment() -> void:
	var is_web := OS.has_feature("web")
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := SpaceSky.create(self, SUN_DIR, Vector3(0, -1, 0), 0.94, true, is_web)
	sky.radiance_size = Sky.RADIANCE_SIZE_64 if is_web else Sky.RADIANCE_SIZE_128
	env.sky = sky
	SpaceSky.apply_lighting(env)
	var we := WorldEnvironment.new()
	we.environment = env
	if RenderingServer.get_current_rendering_method() == "forward_plus" and RenderingServer.get_rendering_device() != null:
		# Resolve the high-contrast edges of gratings and sunlit fittings
		# after shading, without dragging history across spectator cuts.
		get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
		we.compositor = Compositor.new()
		we.compositor.compositor_effects = [preload("res://scripts/orbital_lens.gd").new(SUN_DIR)]
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 8.95
	sun.light_specular = 0.85
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.shadow_enabled = true
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		# Use the filtered directional map. Contact-hardening shadows
		# leave single-texel steps under narrow lips on grazing passes.
		detail_sun = sun
	sun.shadow_bias = 0.045
	sun.shadow_normal_bias = 0.51
	sun.directional_shadow_max_distance = 3000.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if is_web else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_split_1 = 0.025
	sun.directional_shadow_split_2 = 0.11
	sun.directional_shadow_split_3 = 0.42
	sun.directional_shadow_blend_splits = true
	add_child(sun)
	sun.global_basis = Basis.looking_at(-SUN_DIR.normalized(), Vector3.UP)
	# The sunlit crescent fills a broad patch of sky. A wide, low energy
	# return catches curved trim even when it faces away from the sun.
	var earthshine := DirectionalLight3D.new()
	earthshine.light_energy = 1.17
	earthshine.light_specular = 0.31
	earthshine.light_angular_distance = 41.0
	earthshine.light_color = Color(0.70, 0.84, 1.0)
	earthshine.shadow_enabled = false
	earthshine.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(earthshine)
	# The sunward limb returns more light than the planet's night side.
	earthshine.global_basis = Basis.looking_at(Vector3(-SUN_DIR.x * 0.4, 1.0, -SUN_DIR.z * 0.4).normalized(), Vector3.FORWARD)


func _spawn_fleets() -> void:
	if Game.tutorial:
		_spawn_tutorial_theatre()
		return
	var sel: String = Game.selected_class
	var sel_faction: String = ShipDefs.get_def(sel).faction
	var is_brawl: bool = Game.brawl
	for ti in 2:
		var fac: String = team_factions[ti]
		var origin := (Vector3(0, 2000, -12500) if ti == 0 else Vector3(0, 2000, 0)) if is_brawl else (MARS_START if ti == 0 else Vector3.ZERO)
		var facing := Vector3.BACK if ti == 0 else Vector3.FORWARD
		var fb := Basis.looking_at(facing, Vector3.UP)
		var vel := facing * ((380.0 if ti == 0 else 220.0) if is_brawl else (650.0 if ti == 0 else 150.0))
		var used_names := {}
		var templates: Array = BRAWL_SQUADRONS[fac] if is_brawl else SQUADRONS[fac]
		var slots: Array = MCRN_SLOTS if ti == 0 else UNN_SLOTS
		var start := randi() % templates.size()
		var forced: int = Game.squadron_start[ti]
		if forced >= 0:
			start = forced % templates.size()
		elif fac == sel_faction and not Game.observer:
			for i in templates.size():
				if templates[i].has(sel):
					start = i
					break
		for sq in Game.squadrons:
			var tmpl: Array = templates[(start + sq) % templates.size()]
			for slot_i in tmpl.size():
				var def := ShipDefs.get_def(tmpl[slot_i])
				var k: int = used_names.get(def.id, 0)
				used_names[def.id] = k + 1
				ShipBuilder.triangle_mesh(def)   # prewarm: hull-scar placement needs it mid-battle
				var s := Ship.new()
				s.setup(def, ShipDefs.ship_name(def, k), self, ti)
				add_child(s)
				var off: Vector3 = (slots[slot_i] * 0.42 + brawl_squadron_offset(sq)) if is_brawl else (slots[slot_i] + squadron_offset(sq))
				s.position = origin + fb * Vector3(off.x, off.y, -off.z)
				s.prev_position = s.position
				s.global_basis = fb
				s.velocity = vel
				s.ctl_face = facing
				s.reset_physics_interpolation()
				ships.append(s)
				if player == null and not Game.observer and (fac == sel_faction or fac == ShipDefs.FACTION_OUTER or fac == ShipDefs.FACTION_SOL) and def.id == sel:
					player = s
	if player == null and not Game.observer:
		player = ships[0]
	if player != null:
		player.is_player = true
		player.juice = true
	for i in ships.size():
		var s := ships[i]
		s.battle_idx = i
		s.sim_pos = s.position
		s.sim_basis = s.global_basis
		s.prev_basis = s.sim_basis
		s.sim_inv_basis = s.sim_basis.transposed()
		s.ai = ShipAI.new(s)
		s.ai.commander = commanders[s.faction_id]


## Curated high-orbit Expanse training theatre for the interactive Demo AI tutorial:
## MCRN Tachi (player) + Donnager (local PDC command hub) + Hyperion escort vs
## three UNN destroyers starting ~24 km ahead in crisp railgun/torpedo geometry.
func _spawn_tutorial_theatre() -> void:
	var mcrn_origin := Vector3(0, 2000, -24000)
	var mcrn_fb := Basis.looking_at(Vector3.BACK, Vector3.UP)
	var mcrn_vel := Vector3.BACK * 320.0
	var mcrn_roster := [
		["corvette", Vector3(0, 0, 0)],
		["donnager", Vector3(-2000, 350, -1400)],
		["morrigan", Vector3(1900, -250, -1200)],
	]
	for i in mcrn_roster.size():
		var cid: String = mcrn_roster[i][0]
		var off: Vector3 = mcrn_roster[i][1]
		var def := ShipDefs.get_def(cid)
		ShipBuilder.triangle_mesh(def)
		var s := Ship.new()
		s.setup(def, ShipDefs.ship_name(def, 0), self)
		add_child(s)
		s.position = mcrn_origin + mcrn_fb * Vector3(off.x, off.y, -off.z)
		s.prev_position = s.position
		s.global_basis = mcrn_fb
		s.velocity = mcrn_vel
		s.ctl_face = Vector3.BACK
		s.reset_physics_interpolation()
		ships.append(s)
		if i == 0:
			player = s
	var unn_origin := Vector3(0, 2000, 0)
	var unn_fb := Basis.looking_at(Vector3.FORWARD, Vector3.UP)
	var unn_vel := Vector3.FORWARD * 140.0
	var unn_roster := [
		["truman", Vector3(400, 120, 0), 0],
		["munroe", Vector3(-3200, -500, -2200), 0],
		["munroe", Vector3(3400, 650, -3500), 1],
	]
	for entry in unn_roster:
		var cid: String = entry[0]
		var off: Vector3 = entry[1]
		var name_i: int = entry[2]
		var def := ShipDefs.get_def(cid)
		ShipBuilder.triangle_mesh(def)
		var s := Ship.new()
		s.setup(def, ShipDefs.ship_name(def, name_i), self)
		add_child(s)
		s.position = unn_origin + unn_fb * Vector3(off.x, off.y, -off.z)
		s.prev_position = s.position
		s.global_basis = unn_fb
		s.velocity = unn_vel
		s.ctl_face = Vector3.FORWARD
		s.reset_physics_interpolation()
		ships.append(s)
	player.is_player = true
	player.juice = true
	player.target = ships[3]
	for i in ships.size():
		var s := ships[i]
		s.battle_idx = i
		s.sim_pos = s.position
		s.sim_basis = s.global_basis
		s.prev_basis = s.sim_basis
		s.sim_inv_basis = s.sim_basis.transposed()
		s.ai = ShipAI.new(s)
		s.ai.commander = commanders[s.faction_id]


## Squadron k's slot offset: the fixed layout first, then expanding concentric
## 3D battle-line echelons so 200v200..1000v1000 fleets spread cleanly with
## wide separation and clear firing lanes instead of stacking in a narrow tube.
static func squadron_offset(k: int) -> Vector3:
	if k < SQUADRON_OFFSETS.size():
		return SQUADRON_OFFSETS[k]
	var j := k - SQUADRON_OFFSETS.size()
	if j < 8:
		var a0 := TAU * (j + 0.5) / 8.0
		return Vector3(cos(a0) * 18000.0, sin(a0) * 10000.0, 9000.0)
	var rem := j - 8
	var ring := 1
	var cap := 14
	while rem >= cap:
		rem -= cap
		ring += 1
		cap += 4
	var a := TAU * (float(rem) + (0.5 if (ring & 1) == 1 else 0.0)) / float(cap)
	var rx := 28000.0 + float(ring - 1) * 13000.0
	var ry := 16500.0 + float(ring - 1) * 7500.0
	var z_wave := 1400.0 if (rem & 1) == 0 else -1400.0
	var z := -12000.0 - float(ring - 1) * 6500.0 + z_wave
	return Vector3(cos(a) * rx, sin(a) * ry, z)


## Compact 3D ring formation for close-quarters frigate/corvette brawls.
static func brawl_squadron_offset(k: int) -> Vector3:
	if k == 0:
		return Vector3.ZERO
	var rem := k - 1
	var ring := 0
	var cap := 8
	while rem >= cap:
		rem -= cap
		ring += 1
		cap += 4
	var a := TAU * (float(rem) + (0.5 if (ring & 1) == 1 else 0.0)) / float(cap)
	var rx := 3400.0 + float(ring) * 3200.0
	var ry := 2100.0 + float(ring) * 1900.0
	return Vector3(cos(a) * rx, sin(a) * ry, -1400.0 - float(ring) * 2600.0)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F7:
		if observer and _crew_camera != null and not hud.menus.is_any_open():
			_set_clean_view(not _clean_view)
			get_viewport().set_input_as_handled()


func _set_clean_view(enabled: bool) -> void:
	if enabled == _clean_view:
		return
	_clean_view = enabled
	# The tree signal still runs while paused, so the pause menu can always
	# bring back a hidden layer. Leave normal HUD ownership alone otherwise.
	if enabled:
		get_tree().process_frame.connect(_refresh_hud)
		_refresh_hud()
	else:
		get_tree().process_frame.disconnect(_refresh_hud)
		_hud_layer.visible = true


func _refresh_hud() -> void:
	if not is_inside_tree():
		return
	_hud_layer.visible = not observer or ended or get_tree().paused or hud.menus.is_any_open() \
		or hud.show_help or hud.show_xray or hud.show_tactical or _crew_camera.visible


func _exit_tree() -> void:
	Engine.physics_ticks_per_second = 60


## GPU-animated effects (GpuPool) are drawn at the battle time of the rendered
## frame: physics interpolation shows everything else between the last two ticks.
func _process(_dt: float) -> void:
	var dt := 1.0 / Engine.physics_ticks_per_second
	RenderingServer.global_shader_parameter_set(&"battle_now", time - dt * (1.0 - Engine.get_physics_interpolation_fraction()))
	if _render_lod != null:
		_render_lod.update(self, _dt)
	if _reveal_frames > 0:
		_reveal_frames -= 1
		if _reveal_frames <= 0:
			if _warmup_vp != null and is_instance_valid(_warmup_vp):
				_warmup_vp.queue_free()
				_warmup_vp = null
			Game.hide_loading_curtain()
			ShipBuilder._ORBITAL_LENS.suppress_shutter(2)
			if _start_ambience_on_reveal:
				sfx.set_process(true)
				_start_ambience_on_reveal = false
	if not _sfx_warm_done:
		_sfx_warm_done = Sfx.warm_step(2500)


var _mega_phase := -1
var _pilot_init_done := false
var _alive_ver := 0
var _regen_ships: Array[Ship] = []
var _regen_ships_n := -1


func _physics_process(dt: float) -> void:
	if camera != null:
		var hero: Node = director.active_subject() if (observer and director != null) else player
		ShipBuilder.set_view_focus(camera.global_position, hero)
	if net_sync != null and Net.is_client():
		controller.control(dt)
		net_sync.client_step(dt)
		return
	time += dt
	var t0 := Prof.begin()
	var sn := ships.size()
	# Pipelined simulation for mega-battles (250+ ships = 3-phase @ 20 Hz,
	# 600+ ships = 6-phase @ 10 Hz weapons/pilot, 5 Hz index/commander, 1.67-3 Hz AI):
	# Kinematics, torpedoes, projectiles, fragments, wreck collisions, AND visual
	# effects (tear chunks, debris, trails, lights, vents) run EVERY physics tick
	# so physics interpolation is 100% locked with ZERO jitter or lag!
	var mega_pipe := sn >= 250 and _batch.has_kinematics and _batch.has_pdc_fleet and _batch.pdc_fleet_ready and not Net.is_multiplayer() and not Game.autotest
	var super_pipe := mega_pipe and sn >= 600
	var mega_1k := super_pipe and sn >= 1200
	var pipe_n := 6 if super_pipe else (3 if mega_pipe else 1)
	var run_idx := true
	var run_ai_work := true
	var run_ai_pilot := true
	var pilot_parity := -1
	var pilot_stride := 1
	var run_pdc := true
	var pdc_parity := -1
	var pdc_stride := 2
	var run_rail := true
	var rail_parity := -1
	var rail_stride := 1
	var run_cmd0 := true
	var run_cmd1 := true
	var dt_p := dt
	var dt_wpn := dt
	if super_pipe:
		_mega_phase = (_mega_phase + 1) % 6
		run_idx = (_mega_phase == 0)
		run_ai_work = true # Smooth rotating AI slice every tick (1.67-3 Hz per ship, zero burst!)
		run_ai_pilot = true
		pilot_stride = 3
		pilot_parity = (_mega_phase % 3) if _pilot_init_done else -1
		run_pdc = true
		pdc_parity = (_mega_phase + 1) % 3
		pdc_stride = 3
		run_rail = true
		rail_parity = (_mega_phase + 2) % 3
		rail_stride = 3
		run_cmd0 = (_mega_phase == 2)
		run_cmd1 = (_mega_phase == 5)
		dt_p = dt * 6.0
		dt_wpn = dt * 3.0
	elif mega_pipe:
		_mega_phase = (_mega_phase + 1) % 3
		run_idx = (_mega_phase == 0)
		run_ai_work = (_mega_phase == 0)
		run_ai_pilot = (_mega_phase == 0)
		run_pdc = (_mega_phase == 1)
		run_rail = (_mega_phase == 1)
		run_cmd0 = (_mega_phase == 0)
		run_cmd1 = (_mega_phase == 2)
		dt_p = dt * 3.0
		dt_wpn = dt * 3.0
	var pt := t0
	if run_idx:
		index.rebuild(ships, time, effects.fragments)
		if _batch.ai_fleet_ready and not index._ai_sync_fused:
			_batch.sync_ai_state(self)
		pt = Prof.end(&"index", pt)
		if tutorial != null:
			tutorial.step(dt_p)
	if mega_pipe and commanders.size() == 2:
		if run_cmd0:
			commanders[0].update(dt_p)
		if run_cmd1:
			commanders[1].update(dt_p)
	elif run_idx:
		for c in commanders:
			c.update(dt_p)
	controller.control(dt)
	if net_sync != null and Net.is_server():
		net_sync.server_pre_ai_step(dt)
	pt = Prof.end(&"cmd", pt)
	var batch_pilot := _batch.has_pilot_evade
	var batch_evade := not batch_pilot and _batch.has_evade_rail
	if run_ai_work:
		var rebuild_ai_list := not super_pipe or run_idx or _ai_list.is_empty()
		if rebuild_ai_list:
			_ai_list.clear()
			for s in ships:
				if net_sync != null and Net.is_server():
					if net_sync.is_ship_human_controlled(s):
						continue
				elif s.is_player and not player_autopilot:
					continue
				if not s.is_out():
					_ai_list.append(s)
		var ai_n := _ai_list.size()
		var t_ai := Prof.begin()
		if run_ai_pilot and not super_pipe:
			index.batch_avoidance_push(_ai_list, dt_wpn)
			t_ai = Prof.end(&"ai.avoid", t_ai)
		if rebuild_ai_list:
			if batch_pilot:
				for s in _ai_list:
					s.ai._defer_pilot = true
			elif batch_evade:
				for s in _ai_list:
					s.ai._defer_rail_evade = true
		if _use_threads and ai_n >= PARALLEL_THRESHOLD:
			if batch_pilot and ai_n >= 40:
				# In large fleets (40+ ships), stagger GDScript AI decision bookkeeping
				# while C++ Pilot + collision avoidance + railgun evasion run at 15-30 Hz!
				var ai_stride := 30 if mega_1k else (10 if super_pipe else ((4 if mega_pipe else 6) if ai_n >= 240 else ((2 if mega_pipe else 4) if ai_n >= 160 else 2)))
				_ai_parity = (_ai_parity + 1) % ai_stride
				var p_bit := _ai_parity
				var dt_slice := (dt if super_pipe else dt_p) * float(ai_stride)
				var dt_single := dt if super_pipe else dt_p
				_ai_step_list.clear()
				if super_pipe:
					var skip_gd_avoid := batch_pilot and _batch.has_pilot_sync and _batch.fleet_pose_valid
					if not _ai_init_done:
						_ai_init_done = true
						for s in _ai_list:
							if not s.is_out():
								s.ai._defer_pilot = true
								if skip_gd_avoid:
									s.ai._avoid_batch_done = true
								_ai_step_list.append(s)
					else:
						for idx_a in range(p_bit, ai_n, ai_stride):
							var s := _ai_list[idx_a]
							if not s.is_out():
								s.ai._defer_pilot = true
								if skip_gd_avoid:
									s.ai._avoid_batch_done = true
								_ai_step_list.append(s)
						if player != null and not player.is_out() and player_autopilot and not _ai_step_list.has(player):
							player.ai._defer_pilot = true
							if skip_gd_avoid:
								player.ai._avoid_batch_done = true
							_ai_step_list.append(player)
				else:
					for s in _ai_list:
						var ai: ShipAI = s.ai
						if s.is_player or not ai._move_inited or (s.battle_idx % ai_stride) == p_bit:
							_ai_step_list.append(s)
						else:
							ai._move_pos += ai._move_vel * dt_p
							ai._plt_ready = true
				var step_n := _ai_step_list.size()
				var ai_native_ran := false
				if step_n > 0:
					if super_pipe and _batch.has_ai_fleet and _batch.fleet_pose_valid and _pilot_init_done and _batch.rail_fleet_ready and _batch.pdc_fleet_ready and not Net.is_multiplayer() and not Game.autotest:
						if not _batch.ai_fleet_ready:
							_batch.init_ai_fleet(self)
						if _batch.ai_fleet_ready:
							ai_native_ran = _batch.run_ai_tactical_batch(self, _ai_step_list, dt_slice, dt_single)
							t_ai = Prof.end(&"ai.work", t_ai)
					if not ai_native_ran:
						_ai_dt = dt_slice
						_ai_dt_single = dt_single
						_ai_chunks = mini(PARALLEL_CHUNKS, maxi(1, (step_n + 3) >> 2))
						_ensure_ai_nets()
						# Sync exact sim_basis/sim_pos/velocity for the ~110 stepping AI ships (0.0 deg error!).
						_batch.sync_ship_poses_batch(_ai_step_list)
						# Pre-batch nearest-shooter & 35 km force-ratio scans on main thread (0 worker lock contention).
						if _batch.fleet_pose_valid and ShipAI._has_native_ai() and ClassDB.class_has_method(&"FleetBroadphase", &"ai_nearest_pos_batch"):
							_ai_nb_bidx.resize(step_n)
							_ai_nb_efac.resize(step_n)
							for bi in step_n:
								var sb := _ai_step_list[bi]
								_ai_nb_bidx[bi] = sb.battle_idx
								_ai_nb_efac[bi] = 1 - sb.faction_id
							var res_nb: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"ai_nearest_pos_batch",
								_ai_nb_bidx, index.rail_pos[0], index.rail_pos[1], _ai_nb_efac)
							if res_nb is PackedInt32Array and (res_nb as PackedInt32Array).size() == step_n:
								var nbs: PackedInt32Array = res_nb
								for bi in step_n:
									_ai_step_list[bi].ai._batched_shooter_i = nbs[bi]
							if ClassDB.class_has_method(&"FleetBroadphase", &"ai_force_ratio_batch"):
								for bi in step_n:
									_ai_nb_efac[bi] = _ai_step_list[bi].faction_id
								var res_fr: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"ai_force_ratio_batch",
									_ai_nb_bidx, _ai_nb_efac, index.live_pos[0], index.live_pos[1],
									index.seen_pos[0], index.seen_pos[1], 35000.0 * 35000.0, 90000.0 * 90000.0)
								if res_fr is PackedFloat32Array and (res_fr as PackedFloat32Array).size() == step_n * 2:
									var frs: PackedFloat32Array = res_fr
									for bi in step_n:
										var bai: ShipAI = _ai_step_list[bi].ai
										bai._batched_force_ratio = frs[bi * 2]
										bai._batched_enemy_near = 1 if frs[bi * 2 + 1] > 0.5 else 0
							# Pre-resolve fallback targets in ONE batched C++ call (eliminates up to 67x 1000-ship scans!).
							var fb_bidx := PackedInt32Array()
							var fb_efac := PackedInt32Array()
							var fb_bi := PackedInt32Array()
							for bi in step_n:
								var sb := _ai_step_list[bi]
								var bai: ShipAI = sb.ai
								var fac_b := sb.faction_id
								var efac_b := 1 - fac_b
								if not is_same(bai.order, bai._cached_order):
									bai._unpack_order()
								var otgt: Ship = bai._ord_target
								if otgt == null or otgt.gone():
									otgt = bai.commander.priority_target if bai.commander else null
									if (otgt == null or otgt.gone()) and not index.seen_pos[efac_b].is_empty():
										fb_bidx.append(sb.battle_idx)
										fb_efac.append(efac_b)
										fb_bi.append(bi)
									else:
										bai._batched_fallback_tgt = otgt
							if not fb_bidx.is_empty():
								var nres_b: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"ai_nearest_pos_batch",
									fb_bidx, index.seen_pos[0], index.seen_pos[1], fb_efac)
								if nres_b is PackedInt32Array and (nres_b as PackedInt32Array).size() == fb_bidx.size():
									var nbs_fb: PackedInt32Array = nres_b
									for fk in fb_bidx.size():
										var idx_e := nbs_fb[fk]
										var s_fb := _ai_step_list[fb_bi[fk]]
										s_fb.ai._batched_fallback_tgt = index.seen[fb_efac[fk]][idx_e] if idx_e >= 0 else null
							for bi in step_n:
								var sb := _ai_step_list[bi]
								var bai: ShipAI = sb.ai
								if bai._has_turrets and not sb.railguns.is_empty():
									var fac_b := sb.faction_id
									var otgt: Ship = bai._ord_target
									if otgt == null or otgt.gone():
										otgt = bai._batched_fallback_tgt
									var dt_s := _ai_dt_single if (sb.is_player or not bai._move_inited) else _ai_dt
									var prev_tgt := sb.target
									sb.target = otgt
									for ri in sb.railguns.size():
										var r: Railgun = sb.railguns[ri]
										if r.kind == "keel" or not r.module.functional():
											continue
										var tt: Ship = bai._turret_tgts[ri]
										if tt == null or tt.gone() or bai._turret_tgt_t[ri] <= dt_s:
											bai._turret_tgts[ri] = bai._turret_target(r, sb.sim_pos, sb.sim_inv_basis, index, fac_b, true)
											bai._turret_tgt_t[ri] = ShipAI.TURRET_TGT_PERIOD + dt_s
									sb.target = prev_tgt
						t_ai = Prof.end(&"ai.prep", t_ai)
						if not _vm_ai_warmed:
							_vm_ai_warmed = true
							for c in _ai_chunks:
								_ai_worker(c)
						else:
							var max_ai_w := 4 if mega_pipe else SIM_WORKERS
							var ai_gid := WorkerThreadPool.add_group_task(_ai_worker, _ai_chunks, mini(_ai_chunks, max_ai_w), true, "ShipAI")
							WorkerThreadPool.wait_for_group_task_completion(ai_gid)
						t_ai = Prof.end(&"ai.work", t_ai)
						for s in _ai_step_list:
							s.ai.commit_parallel()
						t_ai = Prof.end(&"ai.commit", t_ai)
				if ai_native_ran:
					_ai_step_list.clear()
			else:
				_ai_step_list.clear()
				_ai_step_list.append_array(_ai_list)
				_ai_dt = dt_p
				_ai_dt_single = dt_p
				_ai_chunks = mini(PARALLEL_CHUNKS, (ai_n + 3) >> 2)
				_ensure_ai_nets()
				if not _vm_ai_warmed:
					_vm_ai_warmed = true
					for c in _ai_chunks:
						_ai_worker(c)
				else:
					var ai_gid := WorkerThreadPool.add_group_task(_ai_worker, _ai_chunks, mini(_ai_chunks, SIM_WORKERS), true, "ShipAI")
					WorkerThreadPool.wait_for_group_task_completion(ai_gid)
				for s in _ai_list:
					s.ai.commit_parallel()
		elif batch_pilot and OS.has_feature("web") and ai_n >= 40:
			_ai_parity ^= 1
			var p_bit := _ai_parity
			var dt2 := dt_p * 2.0
			_ai_step_list.clear()
			for s in _ai_list:
				var ai: ShipAI = s.ai
				if s.is_player or not ai._move_inited or (s.battle_idx & 1) == p_bit:
					_ai_step_list.append(s)
				else:
					ai._move_pos += ai._move_vel * dt_p
					ai._plt_ready = true
			_batch.sync_ship_poses_batch(_ai_step_list)
			for s in _ai_step_list:
				var ai: ShipAI = s.ai
				ai.update(dt_p if (s.is_player or not ai._move_inited) else dt2)
		else:
			_ai_step_list.clear()
			_ai_step_list.append_array(_ai_list)
			_batch.sync_ship_poses_batch(_ai_step_list)
			for s in _ai_list:
				s.ai.update(dt_p)
		if run_ai_pilot:
			if super_pipe and batch_pilot and _batch.has_pilot_sync and _batch.fleet_pose_valid:
				var p_par := pilot_parity if _pilot_init_done else -1
				_pilot_init_done = true
				index.batch_avoidance_stride(p_par, pilot_stride, dt_wpn)
				t_ai = Prof.end(&"ai.avoid", t_ai)
				_batch.run_pilot_stride(self, _ai_step_list, dt_wpn, p_par, pilot_stride)
				Prof.end(&"ai.pilot", t_ai)
			else:
				var p_list: Array[Ship] = _ai_list
				if super_pipe:
					_pilot_init_done = true
					if pilot_parity >= 0:
						_ai_pilot_list.clear()
						for s in _ai_list:
							if not s.is_out() and (s.battle_idx % pilot_stride) == pilot_parity:
								s.ai._plt_ready = true
								_ai_pilot_list.append(s)
						p_list = _ai_pilot_list
					else:
						for s in _ai_list:
							if not s.is_out():
								s.ai._plt_ready = true
					index.batch_avoidance_push(p_list, dt_wpn)
					t_ai = Prof.end(&"ai.avoid", t_ai)
				if batch_pilot:
					_batch.run_pilot_and_evade(self, p_list, dt_wpn)
					Prof.end(&"ai.pilot", t_ai)
					if not super_pipe:
						for s in p_list:
							s.ai._defer_pilot = false
				elif batch_evade:
					_batch.run_evade_rail(self, p_list)
					for s in p_list:
						s.ai._defer_rail_evade = false
		pt = Prof.end(&"ai", pt)
	elif run_ai_pilot:
		var t_ap := Prof.begin()
		index.batch_avoidance_push(_ai_list, dt_p)
		t_ap = Prof.end(&"ai.avoid", t_ap)
		if batch_pilot:
			_batch.run_pilot_and_evade(self, _ai_list, dt_p)
			Prof.end(&"ai.pilot", t_ap)
			for s in _ai_list:
				s.ai._defer_pilot = false
		elif batch_evade:
			_batch.run_evade_rail(self, _ai_list)
			for s in _ai_list:
				s.ai._defer_rail_evade = false
		pt = Prof.end(&"ai", pt)
	_wpn_list.clear()
	if _regen_ships_n != sn:
		_regen_ships_n = sn
		_regen_ships.clear()
		for rs in ships:
			if rs.hull_regen > 0.0:
				_regen_ships.append(rs)
	for rs in _regen_ships:
		if rs.alive and not rs.net_remote:
			rs._apply_hull_regen(dt)
	var t_sh := Prof.begin()
	if _batch.has_kinematics:
		var t_b := Prof.begin()
		if _batch.crew_fleet_ready:
			if super_pipe:
				var c_stride := 40 if mega_1k else 24
				_crew_phase = (_crew_phase + 1) % c_stride
				_batch.run_crew_fleet(ships, dt * float(c_stride), _crew_phase, c_stride)
			else:
				_batch.run_crew_fleet(ships, dt_p, _mega_phase if mega_pipe else -1, pipe_n)
		elif run_idx:
			for s in ships:
				if s.alive and not s.is_player and (s.hull_tri != null or not s._hull_sec_tris.is_empty()) and s.breach_timer < 0.0:
					var cs := s.crew_sys
					if cs._tick_cd > 1 and s._repair_timer > dt_p:
						cs._stat_accum_dt += dt_p
						cs._accum_dt += dt_p
						cs._accum_g_dt += s.g_load * dt_p
						cs._tick_cd -= 1
						cs._did_step = false
						s._repair_timer -= dt_p
						continue
				s.step_body_serial(dt_p)
		t_b = Prof.end(&"sh.crew", t_b)
		if sh_pos.size() != sn:
			sh_pos.resize(sn)
			sh_vel.resize(sn)
			sh_fac.resize(sn)
			sh_out.resize(sn)
			sh_vip_w.resize(sn)
		var hold_ctl := mega_pipe and (not run_idx if super_pipe else (_mega_phase != 2))
		_batch.run_kinematics(ships, dt, sh_pos, sh_vel, hold_ctl)
		t_b = Prof.end(&"sh.kin", t_b)
		if run_idx:
			_snapshot_roster()
		elif run_pdc:
			_snapshot_torp_roster()
		Prof.end(&"sh.rost", t_b)
		if run_idx and _batch.crew_fleet_ready and controller != null:
			var vs: Ship = controller.view_ship()
			if vs != null:
				_batch.pull_crew_ship(vs)
	elif _use_threads and sn >= PARALLEL_THRESHOLD:
		for s in ships:
			s.step_body_serial(dt)
		_body_dt = dt
		_body_chunks = mini(PARALLEL_CHUNKS, (sn + 3) >> 2)
		if not _vm_body_warmed:
			_vm_body_warmed = true
			for c in _body_chunks:
				_body_worker(c)
			_snapshot_roster()
		else:
			var body_gid := WorkerThreadPool.add_group_task(_body_worker, _body_chunks, mini(_body_chunks, BODY_WORKERS), true, "ShipBody")
			# The roster, network weights and in-flight objects are fixed for
			# the kinematics pass. Capture them while the workers integrate motion.
			_snapshot_roster()
			WorkerThreadPool.wait_for_group_task_completion(body_gid)
		for i in sn:
			var s := ships[i]
			sh_pos[i] = s.sim_pos
			sh_vel[i] = s.velocity
			s.transform = Transform3D(s.sim_basis, s.sim_pos)
	else:
		for s in ships:
			s.step_body(dt)
		_snapshot_roster()
		for i in sn:
			sh_pos[i] = ships[i].sim_pos
			sh_vel[i] = ships[i].velocity
	_kin_pframe = Engine.get_physics_frames()
	t_sh = Prof.end(&"sh.body", t_sh)
	if run_rail:
		_refresh_faces(sn)
	t_sh = Prof.end(&"sh.snap", t_sh)
	var wpn_n := _wpn_list.size()
	if _batch.has_pdc_fleet and _batch.pdc_fleet_ready:
		if run_rail or run_pdc:
			var t_w := Prof.begin()
			if run_rail:
				if not _batch.run_railguns(ships, dt_wpn, rail_parity, rail_stride):
					var ri_s := rail_parity if (rail_parity >= 0 and rail_stride > 1) else 0
					var ri_st := rail_stride if (rail_parity >= 0 and rail_stride > 1) else 1
					for si in range(ri_s, sn, ri_st):
						var s := ships[si]
						if s.alive and not s._rails_idle and not s.railguns.is_empty():
							Railgun.update_all(s.railguns, dt_wpn, s.sim_basis, s.sim_inv_basis, false)
				t_w = Prof.end(&"sh.rail", t_w)
			if run_pdc:
				if not _batch.run_pdc_fleet(self, ships, dt_wpn, pdc_parity, pdc_stride):
					# Functioning GDScript fallback if native PDC step ever returns false.
					var si_s := pdc_parity if (pdc_parity >= 0 and pdc_stride > 1) else 0
					var si_st := pdc_stride if (pdc_parity >= 0 and pdc_stride > 1) else 1
					for si in range(si_s, sn, si_st):
						var s := ships[si]
						if s.alive and not s.pdcs.is_empty():
							s.step_weapons_parallel(dt_wpn, false)
				t_w = Prof.end(&"sh.pdc", t_w)
			if run_rail:
				var ci_s := rail_parity if (rail_parity >= 0 and rail_stride > 1) else 0
				var ci_st := rail_stride if (rail_parity >= 0 and rail_stride > 1) else 1
				if super_pipe and RenderLod._lod_inited_bid == get_instance_id():
					# O(active) commit: only visit near Node3D ships, player, and ships with cooling/queued torpedoes.
					var seen_com := {}
					var ti := _torp_active_ships.size() - 1
					while ti >= 0:
						var ts := _torp_active_ships[ti]
						if not is_instance_valid(ts) or not ts.alive or (not ts._tubes_cooling and ts.torp_queue.is_empty()):
							_torp_active_set.erase(ts)
							_torp_active_ships.remove_at(ti)
						elif (ts.battle_idx % ci_st) == ci_s:
							seen_com[ts.battle_idx] = true
							ts.commit_weapons_and_visuals(dt_wpn, false)
						ti -= 1
					for nsi in RenderLod.near_node_ships:
						if (nsi % ci_st) == ci_s and not seen_com.has(nsi):
							var s := ships[nsi]
							if s.alive:
								seen_com[nsi] = true
								s.commit_weapons_and_visuals(dt_wpn, false)
					if player != null and player.alive and (player.battle_idx % ci_st) == ci_s and not seen_com.has(player.battle_idx):
						player.commit_weapons_and_visuals(dt_wpn, false)
				else:
					for si in range(ci_s, sn, ci_st):
						var s := ships[si]
						if s.alive and (s._tubes_cooling or not s.torp_queue.is_empty() or (not s._lod_mm_active and (s.lod_near or s.is_player or (s._throttle_vis > 0.01) != s._vis_lit or absf(s._throttle_vis - s._vis_throttle) >= 0.04))):
							s.commit_weapons_and_visuals(dt_wpn, false)
				Prof.end(&"sh.com", t_w)
	elif _batch.has_threats and _batch.has_pdc_step and (not _use_threads or wpn_n < PARALLEL_THRESHOLD):
		_batch.run_threats(self, ships, dt)
		for s in ships:
			if s.alive and not s._rails_idle and not s.railguns.is_empty():
				Railgun.update_all(s.railguns, dt, s.sim_basis, s.sim_inv_basis, false)
		_batch.run_pdc_step(self, ships, dt)
		for s in ships:
			s.commit_weapons_and_visuals(dt, false)
	elif _use_threads and wpn_n >= PARALLEL_THRESHOLD:
		_wpn_dt = dt
		_wpn_chunks = mini(PARALLEL_CHUNKS, (wpn_n + 3) >> 2)
		if not _vm_wpn_warmed:
			_vm_wpn_warmed = true
			for c in _wpn_chunks:
				_wpn_worker(c)
			for s in ships:
				if s.alive and (s.is_player or s.owner_peer_id > 0):
					s.step_weapons_parallel(dt, false)
		else:
			var wpn_gid := WorkerThreadPool.add_group_task(_wpn_worker, _wpn_chunks, mini(_wpn_chunks, SIM_WORKERS), true, "ShipWeapons")
			for s in ships:
				if s.alive and (s.is_player or s.owner_peer_id > 0):
					s.step_weapons_parallel(dt, false)
			WorkerThreadPool.wait_for_group_task_completion(wpn_gid)
		t_sh = Prof.end(&"sh.wpn_par", t_sh)
		for s in ships:
			s.commit_weapons_and_visuals(dt, not s.is_player and s.owner_peer_id == 0)
		Prof.end(&"sh.commit", t_sh)
	else:
		for s in ships:
			s.step_weapons_parallel(dt, false)
			s.commit_weapons_and_visuals(dt, false)
	if run_idx:
		crew_comms.step(self, dt_p)
	pt = Prof.end(&"ships", pt)
	effects.step_fragments(dt)
	fragment_time = time
	WreckCollisions.resolve(self, dt)
	pt = Prof.end(&"wreck", pt)
	var w := 0
	var tn := torpedoes.size()
	for i in tn:
		var t := torpedoes[i]
		if not t.alive:
			_dead_torp_nodes.append(t)
			_dead_torp_times.append(time + 2.0)
			continue
		if w != i:
			torpedoes[w] = t
		w += 1
	if w != tn:
		torpedoes.resize(w)
	if not _batch.run_torpedoes(self, torpedoes, dt):
		for t in torpedoes:
			t.step(dt)
	var dn := _dead_torp_nodes.size()
	var freed_t := 0
	while _dead_torp_head < dn and _dead_torp_times[_dead_torp_head] < time and freed_t < 8:
		_dead_torp_nodes[_dead_torp_head].queue_free()
		_dead_torp_nodes[_dead_torp_head] = null
		_dead_torp_head += 1
		freed_t += 1
	if _dead_torp_head >= dn:
		if dn > 0:
			_dead_torp_nodes.clear()
			_dead_torp_times.clear()
			_dead_torp_head = 0
	elif _dead_torp_head >= 64:
		_dead_torp_nodes = _dead_torp_nodes.slice(_dead_torp_head)
		_dead_torp_times = _dead_torp_times.slice(_dead_torp_head)
		_dead_torp_head = 0
	pt = Prof.end(&"torps", pt)
	projectiles.step(dt)
	pt = Prof.end(&"proj", pt)
	effects.step(dt)
	pt = Prof.end(&"fx", pt)
	RenderLod.flush_pending_turrets()
	_update_audio(dt)
	if net_sync != null and Net.is_server():
		net_sync.server_post_tick(dt)
	else:
		_check_end()
	Prof.end(&"tick", t0)
	if autotest:
		autotest.tick()


func _ensure_ai_nets() -> void:
	ShipAI.warm_native()
	if _ai_ev_nets.size() >= _ai_chunks:
		return
	var base_ev := ShipAI._shared_evasion_net
	var base_tc := ShipAI._shared_tactical_net
	if base_ev == null:
		base_ev = AIWeights.build_evasion_net()
		ShipAI._shared_evasion_net = base_ev
	if base_tc == null:
		base_tc = AIWeights.build_tactical_net()
		ShipAI._shared_tactical_net = base_tc
	while _ai_ev_nets.size() < _ai_chunks:
		_ai_ev_nets.append(base_ev.clone_buffers())
		_ai_tc_nets.append(base_tc.clone_buffers())


func _ai_worker(c: int) -> void:
	var n := _ai_step_list.size()
	var chunks := _ai_chunks
	var dt := _ai_dt
	var dt_single := _ai_dt_single
	var ev_net := _ai_ev_nets[c]
	var tc_net := _ai_tc_nets[c]
	for i in range(n * c / chunks, n * (c + 1) / chunks):
		var s := _ai_step_list[i]
		var ai: ShipAI = s.ai
		var sdt := dt_single if (s.is_player or not ai._move_inited) else dt
		ai.update(sdt, ev_net, tc_net, true)


func _body_worker(c: int) -> void:
	var n := ships.size()
	var chunks := _body_chunks
	var dt := _body_dt
	for i in range(n * c / chunks, n * (c + 1) / chunks):
		ships[i].step_kinematics_parallel(dt)


var _roster_tick := 0
var _rake_want_cnt := 0

func _snapshot_roster() -> void:
	var sn := ships.size()
	var init_r := sh_pos.size() != sn
	if init_r:
		sh_pos.resize(sn)
		sh_vel.resize(sn)
		sh_fac.resize(sn)
		sh_out.resize(sn)
		sh_vip_w.resize(sn)
	_roster_tick += 1
	var rt := _roster_tick & 3
	var need_wpn := not (_batch.has_pdc_fleet and _batch.pdc_fleet_ready)
	if not init_r and _roster_tick > 1 and not need_wpn:
		# Fast quarter-slice refresh: sh_fac is immutable, sh_out updates immediately on
		# destroy/derelict transitions; refresh 1/4th network/VIP/sh_out cache per tick!
		for i in range(rt, sn, 4):
			var s := ships[i]
			sh_out[i] = 1 if (not s.alive or s.derelict) else 0
			var cl := s.pdc_net_node
			s._net_active_cached = s.pdc_network_active()
			if cl != null:
				sh_vip_w[i] = cl.vip_weight(s) if not cl.vip_weights.is_empty() else 1.0
				s._ally_pri_scale = cl.ally_pri_scale
				s._net_spread_penalty = cl.spread_penalty
			else:
				sh_vip_w[i] = 1.0
				s._ally_pri_scale = 1.45
				s._net_spread_penalty = 1.5
		_snapshot_torp_roster()
		return
	for i in sn:
		var s := ships[i]
		if need_wpn and s.alive and not s.is_player and s.owner_peer_id == 0:
			_wpn_list.append(s)
		sh_fac[i] = s.faction_id
		sh_out[i] = 1 if (not s.alive or s.derelict) else 0
		if init_r or _roster_tick == 1 or (i & 3) == rt:
			var cl := s.pdc_net_node
			s._net_active_cached = s.pdc_network_active()
			if cl != null:
				sh_vip_w[i] = cl.vip_weight(s) if not cl.vip_weights.is_empty() else 1.0
				s._ally_pri_scale = cl.ally_pri_scale
				s._net_spread_penalty = cl.spread_penalty
			else:
				sh_vip_w[i] = 1.0
				s._ally_pri_scale = 1.45
				s._net_spread_penalty = 1.5
	_snapshot_torp_roster()


func _snapshot_torp_roster() -> void:
	var tn_max := torpedoes.size()
	tp_list.clear()
	tp_pos.resize(tn_max)
	tp_vel.resize(tn_max)
	tp_acc.resize(tn_max)
	tp_fac.resize(tn_max)
	tp_tgt_idx.resize(tn_max)
	tp_uid.resize(tn_max)
	tp_net_cnt0.resize(tn_max)
	tp_net_cnt1.resize(tn_max)
	var tot0: Dictionary = commanders[0].pdc_net.torp_totals
	var tot1: Dictionary = commanders[1].pdc_net.torp_totals
	var has_t0 := not tot0.is_empty()
	var has_t1 := not tot1.is_empty()
	var tn := 0
	for t in torpedoes:
		if not t.alive:
			continue
		tp_list.append(t)
		tp_pos[tn] = t.sim_pos
		tp_vel[tn] = t.velocity
		tp_acc[tn] = t.accel_vec
		var tfac := t.faction_id
		tp_fac[tn] = tfac
		tp_tgt_idx[tn] = t.target.battle_idx if (t.target != null and t.target.battle_idx >= 0) else -1
		var uid := t.uid
		tp_uid[tn] = uid
		tp_net_cnt0[tn] = int(tot0.get(uid, 0)) if (has_t0 and tfac != 0) else 0
		tp_net_cnt1[tn] = int(tot1.get(uid, 0)) if (has_t1 and tfac != 1) else 0
		tn += 1
	tp_pos.resize(tn)
	tp_vel.resize(tn)
	tp_acc.resize(tn)
	tp_fac.resize(tn)
	tp_tgt_idx.resize(tn)
	tp_uid.resize(tn)
	tp_net_cnt0.resize(tn)
	tp_net_cnt1.resize(tn)


func _refresh_faces(sn: int) -> void:
	# Budgeted round-robin rake-face rebuilds (1 face every 2 ticks = 30 faces/s, zero spikes).
	_rake_tick += 1
	if _rake_want_cnt <= 0:
		return
	if sn > 0 and (_rake_tick & 1) == 0:
		var rake_budget := 1
		for step_k in sn:
			var idx := (_rake_rr + step_k) % sn
			var s := ships[idx]
			if s._rake_want_mask != 0:
				var built := s.rebuild_rake_faces(time, rake_budget)
				rake_budget -= built
				if rake_budget <= 0:
					_rake_rr = (idx + 1) % sn
					break


func _wpn_worker(c: int) -> void:
	var n := _wpn_list.size()
	var chunks := _wpn_chunks
	var dt := _wpn_dt
	for i in range(n * c / chunks, n * (c + 1) / chunks):
		_wpn_list[i].step_weapons_parallel(dt, true)


## Switches the camera between the director and your own ship. Your ship
## flies on fleet autopilot while you watch.
func set_observer(on: bool) -> void:
	if player == null or on == observer:
		return
	if on:
		director.reset(controller.view_ship())
		_autopilot_before_observer = player_autopilot
		player_autopilot = true
		hud.flash("Observer camera — your ship is on fleet autopilot (O to return)")
	observer = on
	if not on:
		player_autopilot = _autopilot_before_observer
		hud.flash("Back aboard the %s" % player.ship_name)


## Continuous sounds follow the player's ship state (the watched ship's when
## observing, minus alarms/heartbeat).
func _update_audio(dt: float) -> void:
	var pl: Ship = controller.view_ship() if observer and not Game.observer_wide else player
	if observer and not Game.observer_wide and pl != null and pl.alive:
		sfx.set_observer_focus(camera.global_transform, pl.global_transform, pl.length)
	else:
		sfx.set_observer_focus()
	if Game.observer_wide:
		var firing_all := 0
		for s in ships:
			if s.alive and not s.derelict:
				for p in s.pdcs:
					if p.firing:
						firing_all += 1
		sfx.set_pdc_firing(firing_all >= 6, clampf(float(firing_all) / 45.0, 0.15, 0.6))
		sfx.set_alarm(false)
		sfx.set_drive(0.0)
		sfx.set_rcs(0.0)
		sfx.set_rail_charge(0.0)
		sfx.set_vent(0.0)
		sfx.set_heartbeat(0.0)
		return
	if pl == null or not pl.alive:
		sfx.set_pdc_firing(false)
		sfx.set_alarm(false)
		sfx.set_drive(0.0)
		sfx.set_rcs(0.0)
		sfx.set_rail_charge(0.0)
		sfx.set_vent(0.0)
		sfx.set_heartbeat(0.0)
		_audio_ship = null
		return
	if pl != _audio_ship:
		_audio_ship = pl
		_audio_prev_w = pl.ang_vel
		_audio_rcs_was = false
	var firing := 0
	for p in pl.pdcs:
		if p.firing:
			firing += 1
	sfx.set_pdc_firing(firing > 0, clampf(firing / 3.0, 0.4, 1.0))
	sfx.set_alarm(not observer and pl.incoming > 0 and not pl.derelict)
	if not observer and pl.incoming > 0 and pl.min_impact_eta() < 4.0:
		callout("brace", "captain", "Brace for impact!", 12.0)
	sfx.set_drive(pl.drive_g / maxf(pl.def.max_g, 1.0), pl.length)

	# Subtle hull-muffled cold-gas RCS thruster flow (quiet vs main Epstein drive).
	var dw := (pl.ang_vel - _audio_prev_w).length() / maxf(dt, 1e-4)
	_audio_prev_w = pl.ang_vel
	_audio_rcs_burst_cd = maxf(0.0, _audio_rcs_burst_cd - dt)
	var rcs_ok := not pl.derelict and pl.power() > 0.0 and (pl.module_eff("rcs_fore") + pl.module_eff("rcs_aft")) > 0.05
	var rcs_rot := clampf((dw - 0.38) / maxf(pl.ang_accel * 1.1, 0.25), 0.0, 1.0) * 0.7
	var rcs_lat := pl.ctl_rcs.length()
	var rcs_lvl := clampf(maxf(rcs_rot, rcs_lat), 0.0, 1.0) if rcs_ok else 0.0
	sfx.set_rcs(rcs_lvl * (0.45 if observer else 1.0))
	if rcs_lvl > 0.55 and not _audio_rcs_was and _audio_rcs_burst_cd <= 0.0:
		sfx.play("rcs_burst", -5.0 if observer else 0.0, _audio_rng.randf_range(0.92, 1.08))
		_audio_rcs_burst_cd = 0.45
	_audio_rcs_was = rcs_lvl > 0.28

	# Railgun capacitor charge whine climbing subtly past 70% charge.
	var best_charge := 0.0
	if not pl.derelict and pl.power() > 0.0 and pl.weapons_station_factor() > 0.0:
		for r in pl.railguns:
			if r.operational() and r.charge >= 0.70 and r.charge < 0.999:
				best_charge = maxf(best_charge, r.charge)
	sfx.set_rail_charge(best_charge, observer)

	# Metallic hull groans / bulkhead creaks under high-g burns or weakened joints.
	_audio_groan_cd = maxf(0.0, _audio_groan_cd - dt)
	if _audio_groan_cd <= 0.0:
		var min_j := 1.0
		for j in pl.structure.joints:
			min_j = minf(min_j, j.frac())
		var struct_stress := (1.0 - min_j) + (0.35 if pl.structure.broken_up() else 0.0) + 0.45 * pl.structure.lost_chunk_frac()
		var g_stress_hull := clampf((pl.g_load - 4.2) / 5.5, 0.0, 1.0)
		var maneuver_load := clampf(pl.g_load * 0.3 + pl.ang_vel.length() * 1.4, 0.0, 1.0)
		var groan_drive := maxf(g_stress_hull, struct_stress * maneuver_load)
		if groan_drive > 0.12:
			sfx.play("hull_groan", lerpf(-7.0, 0.0, clampf(groan_drive, 0.0, 1.0)) + (-4.0 if observer else 0.0), _audio_rng.randf_range(0.84, 1.14))
			_audio_groan_cd = lerpf(4.8, 1.7, clampf(groan_drive, 0.0, 1.0)) * _audio_rng.randf_range(0.8, 1.25)

	# Pressurized air-venting hiss when ship has active hull breaches.
	var vent_lvl := 0.0
	var until: float = _ship_breach_until.get(pl, -1.0)
	if until > time:
		var cnt: int = _ship_breach_count.get(pl, 1)
		vent_lvl = clampf((until - time) / 3.0, 0.0, 1.0) * clampf(0.45 + 0.18 * cnt, 0.0, 1.0)
	var cs: CrewSystem = pl.crew_sys
	if cs != null:
		var active_vent := 0.0
		for si in mini(cs.section_breaches.size(), cs.section_pressure.size()):
			var b: int = cs.section_breaches[si]
			var open_a: float = cs.section_open_area[si] if si < cs.section_open_area.size() else 0.0
			var pr: float = cs.section_pressure[si]
			if (b > 0 or open_a > 0.0) and pr > 0.02:
				active_vent += (float(b) + open_a * 0.35) * clampf(pr * 2.0, 0.0, 1.0)
		if active_vent > 0.01:
			vent_lvl = maxf(vent_lvl, clampf(0.35 + 0.16 * active_vent, 0.0, 1.0))
	sfx.set_vent(vent_lvl * (0.45 if observer else 1.0))

	# Subtle CIC torpedo-threat warning ping accelerating as ETA shrinks.
	_audio_ping_cd = maxf(0.0, _audio_ping_cd - dt)
	if not observer and pl.incoming > 0 and not pl.derelict and _audio_ping_cd <= 0.0:
		var eta := pl.min_impact_eta()
		var urg := clampf(1.0 - (eta - 2.5) / 18.0, 0.0, 1.0)
		sfx.play("torp_ping", lerpf(-4.0, 1.5, urg), lerpf(0.95, 1.22, urg))
		_audio_ping_cd = lerpf(1.45, 0.32, urg)

	# Pilot g-stress heartbeat thump approaching blackout.
	var hb := 0.0
	if not observer and pl == player and not pl.derelict and not player_autopilot:
		var pc: CrewMember = pl.stations.get("pilot")
		if pc != null and not pc.dead():
			hb = 1.0 if pc.unconscious else clampf((pc.g_stress - 3.2) / (CrewMember.BLACKOUT_STRESS - 3.2), 0.0, 1.0)
	sfx.set_heartbeat(hb)


func _mark_breach(s: Ship, duration: float) -> void:
	if s == null or not s.alive:
		return
	var prev_t: float = _ship_breach_until.get(s, -1.0)
	_ship_breach_until[s] = maxf(prev_t, time + duration)
	var prev_c: int = _ship_breach_count.get(s, 0) if prev_t > time else 0
	_ship_breach_count[s] = mini(prev_c + 1, 5)


## Positional one-shot relative to the camera; the player's own ship plays at full volume.
func play_sound(kind: String, pos: Vector3, own := false, pitch := 1.0, volume_db := 0.0) -> void:
	if own:
		sfx.play(kind, volume_db, pitch)
	elif Game.observer_wide and director != null:
		sfx.play_at(kind, pos, director.wide_focus, 45000.0, camera.global_basis.x, pitch, volume_db)
	elif camera != null:
		sfx.play_at(kind, pos, camera.global_position, 30000.0, camera.global_basis.x, pitch, volume_db)


func spawn_torpedo(shooter: Ship, target: Ship, pos: Vector3, vel: Vector3) -> void:
	play_sound("torpedo_launch", pos, shooter.is_player)
	var t := Torpedo.new()
	add_child(t)
	t.setup(self, shooter, target, pos, vel)
	t.reset_physics_interpolation()
	torpedoes.append(t)
	stats.torps_launched[shooter.faction_id] += 1
	if shooter.is_player:
		callout("birds", "gunner", "Birds away.", 6.0)


# --- Crew callouts ---------------------------------------------------------------

const SPLASH_LINES := ["Splash one.", "Scratch one bird.", "Got it — splash.", "Bird down."]
const ECM_LINES := ["Bird's lost lock — jamming's holding.", "Spoofed one, it's drifting.", "ECM broke a lock."]
const HIT_LINES := ["Good hit on %s!", "Slug on target — %s.", "Direct hit, %s."]
var _callout_t: Dictionary = {}


## Radio call from a crew member aboard the player's ship, rate-limited per kind.
func callout(kind: String, station: String, text: String, cooldown: float) -> void:
	if player == null or player.is_out() or time - _callout_t.get(kind, -1e9) < cooldown:
		return
	var c: CrewMember = player.stations.get(station)
	if c == null or not c.capable():
		return
	_callout_t[kind] = time
	log_event("%s: \"%s\"" % [c.title(), text], 5, null, player.faction_id)


# --- Event callbacks ----------------------------------------------------------

func log_event(text: String, severity: int, ship: Ship, fac := -1) -> void:
	if ship != null:
		fac = ship.faction_id
	if hud:
		hud.add_log(text, severity, fac, ship != null and ship.is_player)
	if net_sync != null and Net.is_server():
		net_sync.server_on_log(text, severity, ship, fac)
	if Game.autotest:
		print("[%6.1f] %s" % [time, text])


func on_kinetic_hit(target: Ship, shooter: Ship, report: Array, is_rail: bool, hit: Dictionary) -> void:
	if net_sync != null and Net.is_server():
		net_sync.server_on_kinetic_hit(target, shooter, report, is_rail, hit)
	var bounced := report.has("Ricochet") or report.has("Non-penetration")
	if shooter != null and shooter.is_player and is_rail:
		stats.player_rail_hits += 1
		callout("hit", "gunner", HIT_LINES[randi() % HIT_LINES.size()] % target.ship_name, 12.0)
		sfx.play("hit_confirm", -4.5 if bounced else 0.5, 0.72 if bounced else 1.08)
		hud.hit_report("HIT %s: %s" % [target.ship_name, _rep(report)], Color(0.75, 0.8, 0.85) if bounced else Color(1.0, 0.85, 0.4))
	if hit.leak or hit.exit_leak:
		_mark_breach(target, 18.0 if is_rail else 5.0)
	if target.is_player:
		var push_dir := (target.position - shooter.position).normalized() if shooter != null and is_instance_valid(shooter) else -target.forward()
		if is_rail:
			controller.add_impact_jolt(push_dir, 0.34 if bounced else 0.85)
			hud.damage_flash(0.20 if bounced else 0.52, push_dir)
			sfx.play("rail_ricochet" if bounced else "rail_pen")
			hud.hit_report("RAILGUN HIT FROM %s: %s" % [shooter.ship_name if shooter else "?", _rep(report)], Color(1.0, 0.35, 0.3))
		else:
			controller.add_impact_jolt(push_dir, 0.05)
			hud.damage_flash(0.03, push_dir)
			sfx.play("pdc_hull_hit", -3.0 if bounced else 0.0, _audio_rng.randf_range(0.88, 1.15))
	elif is_rail:
		play_sound("rail_ricochet" if bounced else "rail_pen", target.global_position, false)


## Hit-report text: most severe items first, capped for readability.
func _rep(report: Array) -> String:
	if report.is_empty():
		return "hull damage"
	var r := report.duplicate()
	r.sort_custom(func(a, b): return _sev(a) > _sev(b))
	var s := ", ".join(r.slice(0, 4))
	if r.size() > 4:
		s += " (+%d)" % (r.size() - 4)
	return s


func _sev(t: String) -> int:
	if t.ends_with("KIA"):
		return 4
	if t.ends_with("destroyed"):
		return 3
	if t.ends_with("incapacitated"):
		return 2
	if t.ends_with("damaged"):
		return 1
	return 0


func on_torpedo_hit(t: Torpedo, target: Ship, report: Array, local_point: Vector3) -> void:
	if net_sync != null and Net.is_server():
		net_sync.server_on_torpedo_hit(t, target, report, local_point)
	stats.torps_hit[t.faction_id] += 1
	target.torp_hits_taken += 1
	_mark_breach(target, 25.0)
	if t.shooter != null and is_instance_valid(t.shooter) and t.shooter.is_player:
		hud.hit_report("TORPEDO HIT %s: %s" % [target.ship_name, _rep(report)], Color(1.0, 0.85, 0.4))
	if target.is_player:
		var push_dir := (target.position - t.position).normalized() if is_instance_valid(t) else -target.forward()
		controller.add_impact_jolt(push_dir, 1.35)
		hud.damage_flash(0.95, push_dir)
		sfx.play("hull_hit", 2.0, 0.78)
		hud.hit_report("TORPEDO IMPACT: %s" % _rep(report), Color(1.0, 0.35, 0.3))


func on_torpedo_intercepted(t: Torpedo, by: Ship) -> void:
	stats.torps_intercepted[1 - t.faction_id] += 1
	if by != null and is_instance_valid(by):
		by.pdc_kills += 1
		if by.is_player:
			callout("splash", "gunner", SPLASH_LINES[randi() % SPLASH_LINES.size()], 9.0)


## A torpedo's lock was first broken by its target's ECM (counted once per
## torpedo, for the defender; the bird may still reacquire).
func on_torpedo_spoofed(t: Torpedo) -> void:
	stats.torps_spoofed[1 - t.faction_id] += 1
	if t.target.is_player:
		callout("ecm", "gunner", ECM_LINES[randi() % ECM_LINES.size()], 25.0)


func on_ship_destroyed(s: Ship, source: Ship, kind: String, origin: Vector3, reach: float) -> void:
	var by := " by %s" % source.ship_name if source != null else ""
	if net_sync != null and Net.is_server():
		net_sync.server_on_ship_destroyed(s, source, kind, origin, reach)
	effects.ship_loss(s, kind, origin, reach)
	if kind == "reactor":
		log_event("%s destroyed — reactor breach%s" % [s.ship_name, by], 3, s)
	elif kind == "magazine":
		log_event("%s destroyed — magazine detonation%s" % [s.ship_name, by], 3, s)
	else:
		log_event("%s destroyed%s" % [s.ship_name, by], 3, s)
	_ship_breach_until.erase(s)
	_ship_breach_count.erase(s)
	_credit(s, source)
	director.on_ship_lost(s)
	if s.is_player:
		hud.player_down("YOUR SHIP HAS BEEN DESTROYED")


func on_ship_out(s: Ship, source: Ship, reason: String) -> void:
	_credit(s, source)
	s.set_meta("fleet_order", "")
	if s.is_player:
		hud.player_down({"crew": "YOUR CREW IS DOWN — SHIP DEAD IN SPACE", "power": "REACTOR LOST — SHIP DEAD IN SPACE"}.get(
			reason, "WEAPONS WRECKED — SHIP OUT OF THE FIGHT"))


func _credit(s: Ship, source: Ship) -> void:
	if s.has_meta("credited"):
		return
	s.set_meta("credited", true)
	if source != null and is_instance_valid(source):
		source.kills += 1
		if source.is_player:
			stats.player_kills += 1
			callout("kill", "captain", "%s is out of the fight. Good shooting." % s.ship_name, 0.0)


func _check_end() -> void:
	if ended:
		return
	if tutorial != null and tutorial.demo_ai_active and not tutorial.completed:
		return
	# Fleets that drift out of range have effectively broken contact.
	var sep_sq := commanders[0].own_center.distance_squared_to(commanders[1].own_center)
	_separated_time = _separated_time + get_physics_process_delta_time() if sep_sq > 90000.0 * 90000.0 and time > 120.0 else 0.0
	var timeout := time > TIME_LIMIT or _separated_time > 20.0
	if not timeout:
		# Fast-path: exit as soon as both sides have at least one armed ship.
		var has0 := false
		for s: Ship in index.live[0]:
			if s.has_weapons():
				has0 = true
				break
		if has0:
			for s: Ship in index.live[1]:
				if s.has_weapons():
					return
	var alive := [0, 0]
	var value := [0.0, 0.0]
	for f in 2:
		for s: Ship in index.live[f]:
			if s.has_weapons():
				alive[f] += 1
				if timeout:
					value[f] += s.combat_value()
	if alive[0] > 0 and alive[1] > 0 and not timeout:
		return
	ended = true
	end_time = time
	winner = 0 if alive[0] > 0 else (1 if alive[1] > 0 else -1)
	if timeout and alive[0] > 0 and alive[1] > 0:
		winner = 0 if value[0] > value[1] else 1
		log_event("The fleets break contact — %s holds the stronger position" % team_factions[winner], 4, null)
	var fname: String = team_factions[winner] if winner >= 0 else "Nobody"
	var title: String
	var summary: String
	if player == null:
		title = "%s VICTORY" % fname if winner >= 0 else "MUTUAL DESTRUCTION"
		summary = "%s holds the field after %s. Ships left: %s %d, %s %d. Torpedoes launched / hit: %s %d / %d, %s %d / %d. Shot down by PDCs: %s %d, %s %d." % [
			fname, _fmt_time(time), team_factions[0], alive[0], team_factions[1], alive[1],
			team_factions[0], stats.torps_launched[0], stats.torps_hit[0],
			team_factions[1], stats.torps_launched[1], stats.torps_hit[1],
			team_factions[0], stats.torps_intercepted[0], team_factions[1], stats.torps_intercepted[1]]
	else:
		var pf := player.faction_id
		title = "VICTORY" if winner == pf else ("DEFEAT" if winner >= 0 else "MUTUAL DESTRUCTION")
		summary = "%s holds the field after %s. Your kills: %d. Railgun hits: %d. Your fleet's torpedoes: %d launched, %d hits. Enemy torpedoes shot down by %s PDCs: %d, lured off by ECM: %d." % [
			fname, _fmt_time(time), stats.player_kills, stats.player_rail_hits,
			stats.torps_launched[pf], stats.torps_hit[pf], player.faction, stats.torps_intercepted[pf], stats.torps_spoofed[pf]]
	Game.last_result = {"title": title, "summary": summary}
	hud.show_end(title, summary)
	log_event("Battle over: %s" % title, 4, null)


## Single-player and network harnesses can end with streaming voices
## still active. Give the mixer time to detach them before engine shutdown.
func finish_test() -> void:
	if OS.has_feature("web") or not Engine.get_write_movie_path().is_empty():
		set_physics_process(false)
		sfx.set_process(false)
		sfx.stop_all()
		for i in 6:
			await get_tree().process_frame
	get_tree().quit()


func _fmt_time(t: float) -> String:
	return "%d:%02d" % [int(t) / 60, int(t) % 60]

