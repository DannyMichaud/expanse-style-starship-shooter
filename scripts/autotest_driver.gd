class_name AutotestDriver
extends Node
## Test harness attached to a Battle when the game runs with --autotest (see
## Game._parse_args and the README): scripted or fuzzed player input,
## screenshots, periodic status/perf reports, final stats, restarts.

var battle: Node
var _next_report := 10.0
var _shot_times: Array = []
var _done := false
var _prof_acc: Dictionary = {}   # stage -> [sum_us, max_us, n]
var _fuzz_timer := 0.0
var _fuzz_held: Dictionary = {}  # action -> steps left held


func setup(p_battle: Node) -> void:
	battle = p_battle
	# Keeps running while the tree is paused so fuzzed input can unpause it.
	process_mode = Node.PROCESS_MODE_ALWAYS
	battle.player_autopilot = Game.autotest_player_ai
	battle.controller.test_mode = Game.autotest_fuzz
	_shot_times = Game.autotest_shot_times.duplicate()
	if battle.player == null:
		print("[autotest] battle started, observer, %d ships" % battle.ships.size())
	else:
		print("[autotest] battle started, player=%s (%s)" % [battle.player.ship_name, battle.player.class_id])


## Per-stage physics timing: returns the new stage start time.
func prof(stage: String, t0: int) -> int:
	var now := Time.get_ticks_usec()
	var a: Array = _prof_acc.get(stage, [0, 0, 0])
	a[0] += now - t0
	a[1] = maxi(a[1], now - t0)
	a[2] += 1
	_prof_acc[stage] = a
	return now


## Called by Battle at the end of every physics tick.
func tick() -> void:
	var t: float = battle.time
	if battle.player != null and not battle.player_autopilot and not Game.autotest_fuzz:
		_manual_inputs()
	if battle.player != null and Game.autotest_kill_player >= 0.0 and t >= Game.autotest_kill_player and battle.player.alive:
		battle.player.destroy("structure", null)
	if not _shot_times.is_empty() and t >= _shot_times[0]:
		var st: float = _shot_times[0]
		_shots("battle_%04d" % int(st) if is_equal_approx(st, roundf(st)) else "battle_%06.1f" % st)
		_shot_times.pop_front()
	if t >= _next_report:
		_next_report += 10.0
		_report()
	if battle.ended and t > battle.end_time + 5.0:
		finish()
	elif t >= Game.autotest_seconds:
		finish()


func _process(dt: float) -> void:
	if Game.autotest_fuzz:
		_fuzz_step(dt)


func _report() -> void:
	var parts: Array = []
	for s in battle.ships:
		var st := "OUT" if s.is_out() else "%d%%" % int(100.0 * s.structure / s.structure_max)
		parts.append("%s:%s c%d t%d" % [s.ship_name.substr(5, 8), st, s.crew_capable_count(), s.torpedoes_left])
	var cmd: Array = battle.commanders
	var dist: float = cmd[0].own_center.distance_to(cmd[1].own_center)
	var ords: Array = []
	for s in battle.ships:
		if not s.is_out():
			var rv: float = (s.velocity - cmd[s.faction_id].enemy_velocity).length()
			ords.append("%s:%s v%d g%.1f" % [s.ship_name.substr(5, 6), s.ai.order.get("type", "?"), int(rv), s.g_load])
	print("        orders: ", ", ".join(ords))
	print("[%6.1f] dist=%.1fkm torps=%d rounds=%d fps=%d | %s" % [battle.time, dist / 1000.0, battle.torpedoes.size(),
		battle.projectiles.pos.size(), Engine.get_frames_per_second(), " | ".join(parts)])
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


## Scripted "human" inputs exercising the manual control path.
func _manual_inputs() -> void:
	var pl: Ship = battle.player
	var ctl: PlayerController = battle.controller
	var t_now: float = battle.time
	if pl.is_out():
		for a in ["thrust", "fire_railgun", "flip_burn"]:
			Input.action_release(a)
		return
	ctl.test_mode = true
	# 25-45 s: flat-out burn to exercise g-stress, blackout and the g-LOC vignette.
	ctl.throttle_g = pl.def.max_g if t_now > 25.0 and t_now < 45.0 else minf(3.0, pl.def.max_g)
	if int(t_now * 60.0) % 300 == 0:
		ctl._nearest_target()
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
	if ctl.throttle_g > 3.0:
		# High-g phase: burn straight at the target's lead.
		Input.action_release("flip_burn")
		Input.action_press("thrust")
		ctl.aim_basis = Basis.looking_at(dir, ctl.aim_basis.y)
	elif closing > 600.0 and d < 25000.0:
		Input.action_press("flip_burn")
		Input.action_release("thrust")
	else:
		Input.action_release("flip_burn")
		ctl.aim_basis = Basis.looking_at(dir, ctl.aim_basis.y)
		if d > 9000.0 and closing < 400.0 and t_now < 200.0:
			Input.action_press("thrust")
		else:
			Input.action_release("thrust")
	if rg != null and rg.ready_to_fire():
		Input.action_press("fire_railgun")
	else:
		Input.action_release("fire_railgun")
	var frame := int(t_now * 60.0) % 1800
	if d < 40000.0 and frame == 450:
		ctl._launch_salvo()
	elif d < 40000.0 and frame == 1350:
		ctl._launch_torpedo()


## Random player input, delivered as real events so every _input/_unhandled_input
## handler (pause, toggles, targeting, weapons) sees it. Runs while paused too.
func _fuzz_step(dt: float) -> void:
	_fuzz_timer -= dt
	if _fuzz_timer > 0.0:
		return
	_fuzz_timer = randf_range(0.05, 0.4)
	for a in _fuzz_held.keys():
		_fuzz_held[a] -= 1
		if _fuzz_held[a] <= 0:
			_fuzz_held.erase(a)
			_send_action(a, false)
	var actions := ["thrust", "flip_burn", "strafe_left", "strafe_right", "strafe_up", "strafe_down", "roll_left",
		"roll_right", "throttle_up", "throttle_down", "cut_throttle", "fire_railgun", "zoom", "launch_torpedo", "torpedo_salvo",
		"cycle_target", "nearest_target", "aim_target", "pdc_mode", "juice", "toggle_xray", "free_look", "pause",
		"help", "tactical", "fleet_autopilot", "cam_in", "cam_out", "observer_cam"]
	var a: String = actions[randi() % actions.size()]
	if a == "pause" and randf() < 0.7:
		return   # keep pauses rare so the battle still progresses
	if not _fuzz_held.has(a):
		_send_action(a, true)
		_fuzz_held[a] = randi_range(1, 8)
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2(randf_range(-60, 60), randf_range(-40, 40))
	Input.parse_input_event(mm)


func _send_action(a: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = a
	ev.pressed = pressed
	Input.parse_input_event(ev)


## Saves the current frame, then one frame per requested extra view. Overlays
## need a couple of rendered frames before they show in the capture.
func _shots(name: String) -> void:
	var hud: Node = battle.hud
	var ctl: PlayerController = battle.controller
	Game.save_screenshot(name)
	for v in Game.autotest_shot_views:
		# "side" / "side_r" orbit the camera to a three-quarter view of either flank; "pause" and
		# "settings" show those menus; anything else is a HUD overlay flag show_<v>.
		var panel: Control = hud.menus.get("%s_panel" % v) if v in ["pause", "settings"] else null
		if v == "side" or v == "side_r":
			var yaw := 110.0 if v == "side" else -110.0
			ctl.view_offset = Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(-12.0))
		elif panel != null:
			panel.visible = true
		else:
			hud.set(StringName("show_" + v), true)
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		Game.save_screenshot("%s_%s" % [name, v])
		if v == "side" or v == "side_r":
			ctl.view_offset = Basis.IDENTITY
		elif panel != null:
			panel.visible = false
		else:
			hud.set(StringName("show_" + v), false)


func finish() -> void:
	if _done:
		return
	_done = true
	if battle.ended:
		Game.save_screenshot("battle_end")
	print("[autotest] finished at t=%.1f ended=%s winner=%d stats=%s proj=%s" % [battle.time, battle.ended, battle.winner,
		battle.stats, battle.projectiles.stats])
	for s in battle.ships:
		var mods: Array = []
		for m in s.modules:
			if m.state() > 0:
				mods.append("%s:%d" % [m.id, int(m.frac() * 100)])
		print("  %s alive=%s derelict=%s struct=%d/%d kills=%d torps=%d crew=%d/%d th=%d pk=%d rail=%d/%d scars=%d mods=[%s]" % [s.ship_name, s.alive, s.derelict,
			int(s.structure), int(s.structure_max), s.kills, s.torpedoes_left, s.crew_capable_count(), s.crew.size(), s.torp_hits_taken, s.pdc_kills,
			s.rail_hits, s.railguns.reduce(func(acc, r): return acc + r.shots, 0), battle.effects.scar_count(s), ",".join(mods)])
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
