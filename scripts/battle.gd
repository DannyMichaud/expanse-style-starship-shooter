extends Node3D
## Battle scene root: builds the environment above Earth, spawns both fleets,
## steps the whole simulation in a fixed order, and tracks the outcome.

const SUN_DIR := Vector3(0.62, 0.32, -0.72)
const MARS_START := Vector3(0, 3000, -62000)
const TIME_LIMIT := 1200.0

## Fleet rosters: [class id, fleet slot offset (x right, y up, z toward own rear)]
const ROSTER := {
	"MCRN": [
		["donnager", Vector3(0, 0, 0)],
		["morrigan", Vector3(-1800, 400, -2600)],
		["morrigan", Vector3(1800, -400, -2600)],
		["corvette", Vector3(4500, 800, -1500)],
		["corvette", Vector3(-4500, 1600, -1500)],
	],
	"UNN": [
		["truman", Vector3(0, 0, 0)],
		["munroe", Vector3(-1800, 400, -2600)],
		["munroe", Vector3(1800, -400, -2600)],
		["munroe", Vector3(0, 1500, -3200)],
		["munroe", Vector3(0, -1500, -3200)],
	],
}

var ships: Array[Ship] = []
var torpedoes: Array[Torpedo] = []
var projectiles: ProjectileManager
var effects: Effects
var sfx: Sfx
var commanders: Array[FleetCommander] = []
var player: Ship = null
var player_autopilot := false
var controller: PlayerController
var camera: Camera3D
var hud: Hud
var time := 0.0
var ended := false
var end_time := -1.0
var winner := -1
var stats := {"torps_launched": [0, 0], "torps_hit": [0, 0], "torps_intercepted": [0, 0], "player_kills": 0, "player_rail_hits": 0}

var _dead_torps: Array = []  # [Torpedo, free_at] — freed late so stale refs stay valid
var _next_report := 10.0
var _separated_time := 0.0
var _shot_times: Array = []
var _autotest_done := false
var _prof_acc: Dictionary = {}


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
	if Game.autotest:
		player_autopilot = Game.autotest_player_ai
		_shot_times = Game.autotest_shot_times.duplicate()
		controller.test_mode = Game.autotest_fuzz
		print("[autotest] battle started, player=%s (%s)" % [player.ship_name, player.class_id])
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	log_event("Battle stations. The MCRN fleet is burning for Earth; the UNN home fleet moves to intercept.", 4, null)


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/space_sky.gdshader")
	sm.set_shader_parameter("sun_dir", SUN_DIR.normalized())
	sm.set_shader_parameter("earth_dir", Vector3(0, -1, 0))
	sm.set_shader_parameter("earth_ang_radius", 0.94)
	sky.sky_material = sm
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
	earthshine.light_energy = 0.25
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
		for entry in ROSTER[fac]:
			var def := ShipDefs.get_def(entry[0])
			var k: int = used_names.get(def.id, 0)
			used_names[def.id] = k + 1
			var s := Ship.new()
			s.setup(def, def.names[k % def.names.size()], self)
			add_child(s)
			var off: Vector3 = entry[1]
			s.position = origin + fb * Vector3(off.x, off.y, -off.z)
			s.prev_position = s.position
			s.global_basis = fb
			s.velocity = vel
			s.ctl_face = facing
			s.reset_physics_interpolation()
			ships.append(s)
			if player == null and fac == sel_faction and def.id == sel:
				player = s
	if player == null:
		player = ships[0]
	player.is_player = true
	player.juice = true
	for s in ships:
		s.ai = ShipAI.new(s)
		s.ai.commander = commanders[s.faction_id]


func _physics_process(dt: float) -> void:
	time += dt
	var pt := Time.get_ticks_usec() if Game.autotest else 0
	for c in commanders:
		c.update(dt)
	controller.control(dt)
	for s in ships:
		if s.is_player and not player_autopilot:
			continue
		if not s.is_out():
			s.ai.update(dt)
	pt = _prof("ai", pt)
	for s in ships:
		s.step(dt)
	pt = _prof("ships", pt)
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
	pt = _prof("torps", pt)
	projectiles.step(dt)
	pt = _prof("proj", pt)
	effects.step(dt)
	pt = _prof("fx", pt)
	_update_audio()
	_check_end()
	if Game.autotest:
		_autotest_tick()


## Continuous sounds follow the player's ship state.
func _update_audio() -> void:
	var pl := player
	if not pl.alive:
		sfx.set_pdc_firing(false)
		sfx.set_alarm(false)
		sfx.set_drive(0.0)
		return
	var firing := 0
	for p in pl.pdcs:
		if p.firing:
			firing += 1
	sfx.set_pdc_firing(firing > 0, clampf(firing / 3.0, 0.4, 1.0))
	sfx.set_alarm(pl.incoming > 0 and not pl.derelict)
	if pl.incoming > 0 and pl.min_impact_eta() < 4.0:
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


func on_ship_destroyed(s: Ship, source: Ship, kind: String) -> void:
	var by := " by %s" % source.ship_name if source != null else ""
	if kind == "reactor":
		effects.explosion(s.global_position, s.length * 1.4, Color(1.0, 0.95, 0.85), true, 3.0)
		effects.wreck_chunks(s, 5)
		s.visible = false
		log_event("%s destroyed — reactor breach%s" % [s.ship_name, by], 3, s)
	else:
		effects.explosion(s.global_position, s.length * 0.7, Color(1.0, 0.65, 0.35), true, 2.2)
		effects.wreck_chunks(s, 3)
		effects.debris(s.global_position, s.velocity, 20, s.length * 0.03, s.faction)
		s.hull_mesh.transparency = 0.0
		log_event("%s destroyed%s" % [s.ship_name, by], 3, s)
	_credit(s, source)
	if s.is_player:
		hud.player_down("YOUR SHIP HAS BEEN DESTROYED")


func on_ship_out(s: Ship, source: Ship, _reason: String) -> void:
	_credit(s, source)
	s.set_meta("fleet_order", "")
	if s.is_player:
		hud.player_down("YOUR CREW IS DOWN — SHIP DEAD IN SPACE")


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
		if Game.autotest and time > end_time + 5.0:
			_autotest_finish()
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
	var pf := player.faction_id
	var title := "VICTORY" if winner == pf else ("DEFEAT" if winner >= 0 else "MUTUAL DESTRUCTION")
	var fname: String = ["MCRN", "UNN"][winner] if winner >= 0 else "Nobody"
	var summary := "%s holds the field after %s. Your kills: %d. Railgun hits: %d. Your fleet's torpedoes: %d launched, %d hits. Enemy torpedoes shot down by %s PDCs: %d." % [
		fname, _fmt_time(time), stats.player_kills, stats.player_rail_hits,
		stats.torps_launched[pf], stats.torps_hit[pf], player.faction, stats.torps_intercepted[pf]]
	Game.last_result = {"title": title, "summary": summary}
	hud.show_end(title, summary)
	log_event("Battle over: %s" % title, 4, null)


func _fmt_time(t: float) -> String:
	return "%d:%02d" % [int(t) / 60, int(t) % 60]


func toggle_pause() -> void:
	get_tree().paused = not get_tree().paused


# --- Autotest -----------------------------------------------------------------

## Scripted "human" inputs exercising the manual control path.
func _autotest_manual_inputs() -> void:
	var pl := player
	if pl.is_out():
		for a in ["thrust", "fire_railgun", "flip_burn"]:
			Input.action_release(a)
		return
	controller.test_mode = true
	# 25-45 s: flat-out burn to exercise g-stress, blackout and the g-LOC vignette.
	controller.throttle_g = pl.def.max_g if time > 25.0 and time < 45.0 else minf(3.0, pl.def.max_g)
	if int(time * 60.0) % 300 == 0:
		controller._nearest_target()
	var t := pl.target
	if t == null:
		return
	var rg: Railgun = pl.railguns[0] if not pl.railguns.is_empty() else null
	var dir := (t.position - pl.position).normalized()
	if rg != null:
		var lead := Ballistics.lead_dir(rg.muzzle_world(), pl.velocity, t.position, t.velocity, t.accel, rg.muzzle_speed)
		if lead != Vector3.ZERO:
			dir = lead
	var d := pl.position.distance_to(t.position)
	var closing := -(t.velocity - pl.velocity).dot((t.position - pl.position).normalized())
	if controller.throttle_g > 3.0:
		# High-g phase: burn straight at the target's lead.
		Input.action_release("flip_burn")
		Input.action_press("thrust")
		controller.aim_basis = Basis.looking_at(dir, controller.aim_basis.y)
	elif closing > 600.0 and d < 25000.0:
		Input.action_press("flip_burn")
		Input.action_release("thrust")
	else:
		Input.action_release("flip_burn")
		controller.aim_basis = Basis.looking_at(dir, controller.aim_basis.y)
		if d > 9000.0 and closing < 400.0 and time < 200.0:
			Input.action_press("thrust")
		else:
			Input.action_release("thrust")
	if rg != null and rg.ready_to_fire():
		Input.action_press("fire_railgun")
	else:
		Input.action_release("fire_railgun")
	if int(time * 60.0) % 900 == 450 and d < 40000.0:
		controller._launch_torpedo()


## Autotest-only per-stage physics timing: accumulates [sum_us, max_us, n].
func _prof(stage: String, t0: int) -> int:
	if not Game.autotest:
		return 0
	var now := Time.get_ticks_usec()
	var a: Array = _prof_acc.get(stage, [0, 0, 0])
	a[0] += now - t0
	a[1] = maxi(a[1], now - t0)
	a[2] += 1
	_prof_acc[stage] = a
	return now


func _autotest_tick() -> void:
	if not player_autopilot and not Game.autotest_fuzz:
		_autotest_manual_inputs()
	if not _shot_times.is_empty() and time >= _shot_times[0]:
		var st: float = _shot_times[0]
		_autotest_shots("battle_%04d" % int(st) if is_equal_approx(st, roundf(st)) else "battle_%06.1f" % st)
		_shot_times.pop_front()
	if time >= _next_report:
		_next_report += 10.0
		var parts: Array = []
		for s in ships:
			var st := "OUT" if s.is_out() else "%d%%" % int(100.0 * s.structure / s.structure_max)
			parts.append("%s:%s c%d t%d" % [s.ship_name.substr(5, 8), st, s.crew_capable_count(), s.torpedoes_left])
		var dist := commanders[0].own_center.distance_to(commanders[1].own_center)
		var ords: Array = []
		for s in ships:
			if not s.is_out():
				var rv: float = (s.velocity - commanders[s.faction_id].enemy_velocity).length()
				ords.append("%s:%s v%d g%.1f" % [s.ship_name.substr(5, 6), s.ai.order.get("type", "?"), int(rv), s.g_load])
		print("        orders: ", ", ".join(ords))
		print("[%6.1f] dist=%.1fkm torps=%d rounds=%d fps=%d | %s" % [time, dist / 1000.0, torpedoes.size(), projectiles.pos.size(),
			Engine.get_frames_per_second(), " | ".join(parts)])
		print("        perf: process=%.1fms physics=%.1fms objs=%d nodes=%d orphans=%d draws=%d objects=%d prims=%dk" % [
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
		var stages: Array = []
		for k in _prof_acc:
			var a: Array = _prof_acc[k]
			stages.append("%s=%.2f/%.1fms" % [k, a[0] / maxf(a[2], 1) / 1000.0, a[1] / 1000.0])
		print("        tick avg/max: ", " ".join(stages))
		_prof_acc.clear()
	if time >= Game.autotest_seconds:
		_autotest_finish()


## Saves the current frame, then one frame per requested HUD overlay. The
## overlay needs a couple of rendered frames before it shows in the capture.
func _autotest_shots(name: String) -> void:
	Game.save_screenshot(name)
	for v in Game.autotest_shot_views:
		# "side" orbits the camera to a three-quarter side view; others are HUD overlays.
		if v == "side":
			controller.view_offset = Basis(Vector3.UP, deg_to_rad(110.0)) * Basis(Vector3.RIGHT, deg_to_rad(-12.0))
		elif v == "pause":
			hud._pause_panel.visible = true
		else:
			hud.set(StringName("show_" + v), true)
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		Game.save_screenshot("%s_%s" % [name, v])
		if v == "side":
			controller.view_offset = Basis.IDENTITY
		elif v == "pause":
			hud._pause_panel.visible = false
		else:
			hud.set(StringName("show_" + v), false)


func _autotest_finish() -> void:
	if _autotest_done:
		return
	_autotest_done = true
	if ended:
		Game.save_screenshot("battle_end")
	print("[autotest] finished at t=%.1f ended=%s winner=%d stats=%s proj=%s" % [time, ended, winner, stats, projectiles.stats])
	for s in ships:
		var mods: Array = []
		for m in s.modules:
			if m.state() > 0:
				mods.append("%s:%d" % [m.id, int(m.frac() * 100)])
		print("  %s alive=%s derelict=%s struct=%d/%d kills=%d torps=%d crew=%d/%d th=%d pk=%d rail=%d/%d mods=[%s]" % [s.ship_name, s.alive, s.derelict,
			int(s.structure), int(s.structure_max), s.kills, s.torpedoes_left, s.crew_capable_count(), s.crew.size(), s.torp_hits_taken, s.pdc_kills,
			s.rail_hits, s.railguns.reduce(func(acc, r): return acc + r.shots, 0), ",".join(mods)])
		print("     ai-dbg: ", s.ai.dbg)
	if Game.autotest_restarts > 0:
		# Round-trip through the menu to exercise scene teardown and reload.
		Game.autotest_restarts -= 1
		Game.autotest_restart_pending = true
		print("[autotest] restarting (%d left) objs=%d nodes=%d" % [Game.autotest_restarts,
			Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
		Game.return_to_menu()
		return
	get_tree().quit()
