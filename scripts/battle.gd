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
var index := ShipIndex.new()     # per-tick proximity snapshot of the fleets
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
var _use_threads: bool = not OS.has_feature("web")
var _ai_list: Array[Ship] = []
var _ai_dt := 0.0
var _ai_chunks := 1
var _ai_ev_nets: Array[NeuralNet] = []
var _ai_tc_nets: Array[NeuralNet] = []
var _body_dt := 0.0
var _body_chunks := 1
var _wpn_list: Array[Ship] = []
var _wpn_dt := 0.0
var _wpn_chunks := 1
# Per-tick lock-free Packed*Array snapshots for parallel threat/PDC workers.
var tp_pos := PackedVector3Array()
var tp_vel := PackedVector3Array()
var tp_fac := PackedInt32Array()
var tp_tgt_idx := PackedInt32Array()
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


func _ready() -> void:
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
	# The fleet benchmark uses the same shader warmup as interactive play.
	if not Net.is_dedicated_server() and (not Game.autotest or "--bench-fleet" in OS.get_cmdline_user_args()):
		_warmup_vp = Warmup.create_battle_shader_burst(self)
		_reveal_frames = 2
		# Let WebGL finish the first scene draw before the machinery
		# and breathing loops fade in. Input and one-shot cues stay live.
		if OS.has_feature("web") and sfx.is_processing():
			_start_ambience_on_reveal = true
			sfx.set_process(false)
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
		s.sim_inv_basis = s.sim_basis.transposed()
		s.ai = ShipAI.new(s)
		s.ai.commander = commanders[s.faction_id]


## Squadron k's slot offset: the fixed layout first, then rings further out
## for very large fleets.
static func squadron_offset(k: int) -> Vector3:
	if k < SQUADRON_OFFSETS.size():
		return SQUADRON_OFFSETS[k]
	var j := k - SQUADRON_OFFSETS.size()
	var a := TAU * (j % 8 + 0.5) / 8.0
	return Vector3(cos(a) * 18000.0, sin(a) * 10000.0, 9000.0 + 3000.0 * (j / 8))


## Compact 3D ring formation for close-quarters frigate/corvette brawls.
static func brawl_squadron_offset(k: int) -> Vector3:
	if k == 0:
		return Vector3.ZERO
	var ring := (k - 1) / 8
	var idx := (k - 1) % 8
	var a := TAU * (float(idx) + (0.5 if ring % 2 == 1 else 0.0)) / 8.0
	var rx := 3400.0 + float(ring) * 2400.0
	var ry := 2100.0 + float(ring) * 1300.0
	return Vector3(cos(a) * rx, sin(a) * ry, -1400.0 - float(ring) * 1800.0)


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
			if _start_ambience_on_reveal:
				sfx.set_process(true)
				_start_ambience_on_reveal = false
	if not _sfx_warm_done:
		_sfx_warm_done = Sfx.warm_step(2500)


func _physics_process(dt: float) -> void:
	if net_sync != null and Net.is_client():
		controller.control(dt)
		net_sync.client_step(dt)
		return
	time += dt
	var t0 := Prof.begin()
	index.rebuild(ships, time, effects.fragments)
	var pt := Prof.end(&"index", t0)
	for c in commanders:
		c.update(dt)
	if tutorial != null:
		tutorial.step(dt)
	controller.control(dt)
	if net_sync != null and Net.is_server():
		net_sync.server_pre_ai_step(dt)
	pt = Prof.end(&"cmd", pt)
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
	if _use_threads and ai_n >= PARALLEL_THRESHOLD:
		_ai_dt = dt
		_ai_chunks = mini(PARALLEL_CHUNKS, (ai_n + 3) >> 2)
		_ensure_ai_nets()
		var ai_gid := WorkerThreadPool.add_group_task(_ai_worker, _ai_chunks, mini(_ai_chunks, SIM_WORKERS), true, "ShipAI")
		WorkerThreadPool.wait_for_group_task_completion(ai_gid)
		for s in _ai_list:
			s.ai.commit_parallel()
	else:
		for s in _ai_list:
			s.ai.update(dt)
	pt = Prof.end(&"ai", pt)
	_wpn_list.clear()
	var t_sh := Prof.begin()
	var sn := ships.size()
	if _use_threads and sn >= PARALLEL_THRESHOLD:
		for s in ships:
			s.step_body_serial(dt)
		_body_dt = dt
		_body_chunks = mini(PARALLEL_CHUNKS, (sn + 3) >> 2)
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
	t_sh = Prof.end(&"sh.body", t_sh)
	_refresh_faces(sn)
	t_sh = Prof.end(&"sh.snap", t_sh)
	var wpn_n := _wpn_list.size()
	if _use_threads and wpn_n >= PARALLEL_THRESHOLD:
		_wpn_dt = dt
		_wpn_chunks = mini(PARALLEL_CHUNKS, (wpn_n + 3) >> 2)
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
	crew_comms.step(self, dt)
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
		t.step(dt)
	if w != tn:
		torpedoes.resize(w)
	var dn := _dead_torp_nodes.size()
	while _dead_torp_head < dn and _dead_torp_times[_dead_torp_head] < time:
		_dead_torp_nodes[_dead_torp_head].queue_free()
		_dead_torp_nodes[_dead_torp_head] = null
		_dead_torp_head += 1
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
	_update_audio(dt)
	if net_sync != null and Net.is_server():
		net_sync.server_post_tick(dt)
	else:
		_check_end()
	Prof.end(&"tick", t0)
	if autotest:
		autotest.tick()


func _ensure_ai_nets() -> void:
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
	var n := _ai_list.size()
	var chunks := _ai_chunks
	var dt := _ai_dt
	var ev_net := _ai_ev_nets[c]
	var tc_net := _ai_tc_nets[c]
	for i in range(n * c / chunks, n * (c + 1) / chunks):
		_ai_list[i].ai.update(dt, ev_net, tc_net, true)


func _body_worker(c: int) -> void:
	var n := ships.size()
	var chunks := _body_chunks
	var dt := _body_dt
	for i in range(n * c / chunks, n * (c + 1) / chunks):
		ships[i].step_kinematics_parallel(dt)


func _snapshot_roster() -> void:
	var sn := ships.size()
	if sh_pos.size() != sn:
		sh_pos.resize(sn)
		sh_vel.resize(sn)
		sh_fac.resize(sn)
		sh_out.resize(sn)
		sh_vip_w.resize(sn)
	for i in sn:
		var s := ships[i]
		if s.alive and not s.is_player and s.owner_peer_id == 0:
			_wpn_list.append(s)
		sh_fac[i] = s.faction_id
		sh_out[i] = 1 if s.is_out() else 0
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
	var tn_max := torpedoes.size()
	tp_list.clear()
	tp_pos.resize(tn_max)
	tp_vel.resize(tn_max)
	tp_fac.resize(tn_max)
	tp_tgt_idx.resize(tn_max)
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
		var tfac := t.faction_id
		tp_fac[tn] = tfac
		tp_tgt_idx[tn] = t.target.battle_idx if (t.target != null and t.target.battle_idx >= 0) else -1
		var uid := t.uid
		tp_net_cnt0[tn] = int(tot0.get(uid, 0)) if (has_t0 and tfac != 0) else 0
		tp_net_cnt1[tn] = int(tot1.get(uid, 0)) if (has_t1 and tfac != 1) else 0
		tn += 1
	tp_pos.resize(tn)
	tp_vel.resize(tn)
	tp_fac.resize(tn)
	tp_tgt_idx.resize(tn)
	tp_net_cnt0.resize(tn)
	tp_net_cnt1.resize(tn)


func _refresh_faces(sn: int) -> void:
	# Budgeted round-robin rake-face rebuilds (1 face every 2 ticks = 30 faces/s, zero spikes).
	_rake_tick += 1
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
		var struct_stress := (1.0 - min_j) + (0.35 if pl.structure.broken_up() else 0.0)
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
			var pr: float = cs.section_pressure[si]
			if b > 0 and pr > 0.02:
				active_vent += float(b) * clampf(pr * 2.0, 0.0, 1.0)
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
func play_sound(kind: String, pos: Vector3, own := false, pitch := 1.0) -> void:
	if own:
		sfx.play(kind, 0.0, pitch)
	elif Game.observer_wide and director != null:
		sfx.play_at(kind, pos, director.wide_focus, 45000.0, camera.global_basis.x, pitch)
	elif camera != null:
		sfx.play_at(kind, pos, camera.global_position, 30000.0, camera.global_basis.x, pitch)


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

