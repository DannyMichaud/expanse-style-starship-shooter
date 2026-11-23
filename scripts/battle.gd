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
var player: Ship = null          # null in an observer-only battle
var player_autopilot := false
var controller: PlayerController
var camera: Camera3D
var director: ObserverCamera
var index := ShipIndex.new()     # per-tick proximity snapshot of the fleets
var observer := false            # camera follows the action instead of one ship
var _autopilot_before_observer := false
var hud: Hud
var crew_comms: CrewComms
var time := 0.0
var ended := false
var end_time := -1.0
var winner := -1
var stats := {"torps_launched": [0, 0], "torps_hit": [0, 0], "torps_intercepted": [0, 0], "torps_spoofed": [0, 0], "player_kills": 0, "player_rail_hits": 0}

var _dead_torps: Array = []  # [Torpedo, free_at] — freed late so stale refs stay valid
var _separated_time := 0.0
var autotest: AutotestDriver = null   # test harness, only with --autotest


func _ready() -> void:
	if Game.autotest and Game.autotest_seed >= 0:
		seed(Game.autotest_seed)
	_build_environment()
	effects = Effects.new()
	effects.name = "Effects"
	effects.battle = self
	add_child(effects)
	projectiles = ProjectileManager.new()
	projectiles.name = "Projectiles"
	add_child(projectiles)
	projectiles.setup(self)
	sfx = Sfx.new()
	sfx.name = "Sfx"
	add_child(sfx)
	commanders = [FleetCommander.new(self, "MCRN"), FleetCommander.new(self, "UNN")]
	_spawn_fleets()
	camera = Camera3D.new()
	camera.near = 0.5
	camera.far = 400000.0
	camera.fov = 70.0
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	camera.current = true
	# Faint key light riding with the camera so hulls on the night side of the
	# sun still read as shapes instead of silhouettes. Kept well under the sun.
	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.4
	fill.light_color = Color(0.75, 0.82, 1.0)
	fill.light_specular = 0.15
	fill.shadow_enabled = false
	fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	fill.basis = Basis(Vector3.UP, deg_to_rad(-20.0)) * Basis(Vector3.RIGHT, deg_to_rad(-25.0))
	camera.add_child(fill)
	director = ObserverCamera.new(self)
	observer = player == null
	controller = PlayerController.new()
	controller.name = "PlayerController"
	add_child(controller)
	controller.setup(self, player, camera)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.name = "Hud"
	layer.add_child(hud)
	hud.setup(self)
	crew_comms = CrewComms.new()
	if Game.autotest:
		autotest = AutotestDriver.new()
		autotest.name = "Autotest"
		add_child(autotest)
		autotest.setup(self)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var n := ships.size() / 2
	log_event("Battle stations. The MCRN fleet (%d ships) is burning for Earth; the UNN home fleet (%d ships) moves to intercept." % [n, n], 4, null)


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := SpaceSky.create(self, SUN_DIR, Vector3(0, -1, 0), 0.94)
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 2.4
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 3000.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)
	sun.global_basis = Basis.looking_at(-SUN_DIR.normalized(), Vector3.UP)
	var earthshine := DirectionalLight3D.new()
	earthshine.light_energy = 0.4
	earthshine.light_color = Color(0.45, 0.6, 1.0)
	earthshine.shadow_enabled = false
	earthshine.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(earthshine)
	earthshine.global_basis = Basis.looking_at(Vector3(0.1, 1.0, 0.05).normalized(), Vector3.FORWARD)


func _spawn_fleets() -> void:
	var sel: String = Game.selected_class
	var sel_faction: String = ShipDefs.get_def(sel).faction
	for fac in ["MCRN", "UNN"]:
		var origin := MARS_START if fac == "MCRN" else Vector3.ZERO
		var facing := Vector3.BACK if fac == "MCRN" else Vector3.FORWARD
		var fb := Basis.looking_at(facing, Vector3.UP)
		var vel := facing * (650.0 if fac == "MCRN" else 150.0)
		var used_names := {}
		var templates: Array = SQUADRONS[fac]
		var slots: Array = MCRN_SLOTS if fac == "MCRN" else UNN_SLOTS
		var start := randi() % templates.size()
		var forced: int = Game.squadron_start[0 if fac == "MCRN" else 1]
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
				s.setup(def, ShipDefs.ship_name(def, k), self)
				add_child(s)
				var off: Vector3 = slots[slot_i] + squadron_offset(sq)
				s.position = origin + fb * Vector3(off.x, off.y, -off.z)
				s.prev_position = s.position
				s.global_basis = fb
				s.velocity = vel
				s.ctl_face = facing
				s.reset_physics_interpolation()
				ships.append(s)
				if player == null and not Game.observer and fac == sel_faction and def.id == sel:
					player = s
	if player == null and not Game.observer:
		player = ships[0]
	if player != null:
		player.is_player = true
		player.juice = true
	for s in ships:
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


## GPU-animated effects (GpuPool) are drawn at the battle time of the rendered
## frame: physics interpolation shows everything else between the last two ticks.
func _process(_dt: float) -> void:
	var dt := 1.0 / Engine.physics_ticks_per_second
	RenderingServer.global_shader_parameter_set(&"battle_now", time - dt * (1.0 - Engine.get_physics_interpolation_fraction()))


func _physics_process(dt: float) -> void:
	time += dt
	var t0 := Prof.begin()
	index.rebuild(ships, time)
	var pt := Prof.end(&"index", t0)
	for c in commanders:
		c.update(dt)
	controller.control(dt)
	pt = Prof.end(&"cmd", pt)
	for s in ships:
		if s.is_player and not player_autopilot:
			continue
		if not s.is_out():
			s.ai.update(dt)
	pt = Prof.end(&"ai", pt)
	for s in ships:
		s.step(dt)
	crew_comms.step(self, dt)
	pt = Prof.end(&"ships", pt)
	var i := 0
	while i < torpedoes.size():
		var t := torpedoes[i]
		if not t.alive:
			torpedoes.remove_at(i)
			_dead_torps.append([t, time + 2.0])
			continue
		t.step(dt)
		i += 1
	while not _dead_torps.is_empty() and _dead_torps[0][1] < time:
		_dead_torps.pop_front()[0].queue_free()
	pt = Prof.end(&"torps", pt)
	projectiles.step(dt)
	pt = Prof.end(&"proj", pt)
	effects.step(dt)
	pt = Prof.end(&"fx", pt)
	_update_audio()
	_check_end()
	Prof.end(&"tick", t0)
	if autotest:
		autotest.tick()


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
## observing, minus the alarm).
func _update_audio() -> void:
	var pl: Ship = controller.view_ship() if observer else player
	if pl == null or not pl.alive:
		sfx.set_pdc_firing(false)
		sfx.set_alarm(false)
		sfx.set_drive(0.0)
		return
	var firing := 0
	for p in pl.pdcs:
		if p.firing:
			firing += 1
	sfx.set_pdc_firing(firing > 0, clampf(firing / 3.0, 0.4, 1.0))
	sfx.set_alarm(not observer and pl.incoming > 0 and not pl.derelict)
	if not observer and pl.incoming > 0 and pl.min_impact_eta() < 4.0:
		callout("brace", "captain", "Brace for impact!", 12.0)
	sfx.set_drive(pl.g_load / maxf(pl.def.max_g, 1.0))


## Positional one-shot relative to the camera; the player's own ship plays at full volume.
func play_sound(kind: String, pos: Vector3, own := false) -> void:
	if own:
		sfx.play(kind)
	elif camera != null:
		sfx.play_at(kind, pos, camera.global_position)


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
	if Game.autotest:
		print("[%6.1f] %s" % [time, text])


func on_kinetic_hit(target: Ship, shooter: Ship, report: Array, is_rail: bool) -> void:
	if shooter != null and shooter.is_player and is_rail:
		stats.player_rail_hits += 1
		callout("hit", "gunner", HIT_LINES[randi() % HIT_LINES.size()] % target.ship_name, 12.0)
		sfx.play("hit_confirm")
		hud.hit_report("HIT %s: %s" % [target.ship_name, _rep(report)], Color(1.0, 0.85, 0.4))
	if target.is_player:
		controller.add_shake(0.6 if is_rail else 0.06)
		hud.damage_flash(0.45 if is_rail else 0.02)
		if is_rail:
			sfx.play("hull_hit")
		if is_rail:
			hud.hit_report("RAILGUN HIT FROM %s: %s" % [shooter.ship_name if shooter else "?", _rep(report)], Color(1.0, 0.35, 0.3))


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


func on_torpedo_hit(t: Torpedo, target: Ship, report: Array) -> void:
	stats.torps_hit[t.faction_id] += 1
	target.torp_hits_taken += 1
	if t.shooter != null and is_instance_valid(t.shooter) and t.shooter.is_player:
		hud.hit_report("TORPEDO HIT %s: %s" % [target.ship_name, _rep(report)], Color(1.0, 0.85, 0.4))
	if target.is_player:
		controller.add_shake(1.2)
		hud.damage_flash(0.9)
		sfx.play("hull_hit", 2.0, 0.8)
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


func on_ship_destroyed(s: Ship, source: Ship, kind: String) -> void:
	var by := " by %s" % source.ship_name if source != null else ""
	if kind == "reactor":
		effects.explosion(s.global_position, s.length * 1.4, Color(1.0, 0.95, 0.85), true, 3.0)
		effects.wreck_chunks(s, 5)
		s.visible = false
		log_event("%s destroyed — reactor breach%s" % [s.ship_name, by], 3, s)
	elif kind == "magazine":
		effects.explosion(s.global_position, s.length * 1.0, Color(1.0, 0.7, 0.4), true, 2.6)
		effects.wreck_chunks(s, 5)
		effects.debris(s.global_position, s.velocity, 24, s.length * 0.03, s.def.livery)
		# Blown apart into its sections; a ship built in one piece is gone.
		if not s.structure.shatter():
			s.visible = false
		log_event("%s destroyed — magazine detonation%s" % [s.ship_name, by], 3, s)
	else:
		effects.explosion(s.global_position, s.length * 0.7, Color(1.0, 0.65, 0.35), true, 2.2)
		effects.wreck_chunks(s, 3)
		effects.debris(s.global_position, s.velocity, 20, s.length * 0.03, s.def.livery)
		s.hull_mesh.transparency = 0.0
		log_event("%s destroyed%s" % [s.ship_name, by], 3, s)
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
	var alive := [0, 0]
	var value := [0.0, 0.0]
	for s in ships:
		if not s.is_out() and s.has_weapons():
			alive[s.faction_id] += 1
			value[s.faction_id] += s.combat_value()
	# Fleets that drift out of range have effectively broken contact.
	var sep := commanders[0].own_center.distance_to(commanders[1].own_center)
	_separated_time = _separated_time + get_physics_process_delta_time() if sep > 90000.0 and time > 120.0 else 0.0
	var timeout := time > TIME_LIMIT or _separated_time > 20.0
	if alive[0] > 0 and alive[1] > 0 and not timeout:
		return
	ended = true
	end_time = time
	winner = 0 if alive[0] > 0 else (1 if alive[1] > 0 else -1)
	if timeout and alive[0] > 0 and alive[1] > 0:
		winner = 0 if value[0] > value[1] else 1
		log_event("The fleets break contact — %s holds the stronger position" % ["MCRN", "UNN"][winner], 4, null)
	var fname: String = ["MCRN", "UNN"][winner] if winner >= 0 else "Nobody"
	var title: String
	var summary: String
	if player == null:
		title = "%s VICTORY" % fname if winner >= 0 else "MUTUAL DESTRUCTION"
		summary = "%s holds the field after %s. Ships left: MCRN %d, UNN %d. Torpedoes launched / hit: MCRN %d / %d, UNN %d / %d. Shot down by PDCs: MCRN %d, UNN %d." % [
			fname, _fmt_time(time), alive[0], alive[1], stats.torps_launched[0], stats.torps_hit[0],
			stats.torps_launched[1], stats.torps_hit[1], stats.torps_intercepted[0], stats.torps_intercepted[1]]
	else:
		var pf := player.faction_id
		title = "VICTORY" if winner == pf else ("DEFEAT" if winner >= 0 else "MUTUAL DESTRUCTION")
		summary = "%s holds the field after %s. Your kills: %d. Railgun hits: %d. Your fleet's torpedoes: %d launched, %d hits. Enemy torpedoes shot down by %s PDCs: %d, lured off by ECM: %d." % [
			fname, _fmt_time(time), stats.player_kills, stats.player_rail_hits,
			stats.torps_launched[pf], stats.torps_hit[pf], player.faction, stats.torps_intercepted[pf], stats.torps_spoofed[pf]]
	Game.last_result = {"title": title, "summary": summary}
	hud.show_end(title, summary)
	log_event("Battle over: %s" % title, 4, null)


func _fmt_time(t: float) -> String:
	return "%d:%02d" % [int(t) / 60, int(t) % 60]

