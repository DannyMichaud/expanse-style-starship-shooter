extends SceneTree
## Run with --headless --fixed-fps 60 -s tools/check_hud.gd -- --autotest --seed=3 --ship=corvette
## With a display, also check the clickable dock with mouse capture released.

class Radio:
	extends Node
	var time := 0.0
	var lines: Array[String] = []
	func log_event(text: String, _severity: int, _ship, _faction: int) -> void:
		lines.append(text)

var frames := 0
var failed := false


func check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL ", message)
		failed = true


func _process(_dt: float) -> bool:
	frames += 1
	if frames > 120:
		printerr("No active player ship")
		quit(1)
		return false
	if current_scene == null or current_scene.name != "Battle":
		return false
	var battle = current_scene
	var hud = battle.hud
	var pl = battle.player
	if pl == null or hud == null:
		return false
	if frames < 10 and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return false

	check(hud._fleet_radar_scale(60, 45, 45, 45, 45) == 60, "retain normal range in small battles")
	check(hud._fleet_radar_scale(60, 100, 65, 79, 98) == 12, "zoom in for a nearby fleet")
	check(hud._fleet_radar_scale(12, 100, 55, 80, 89) == 12, "hold the scale as formations move")
	check(hud._fleet_radar_scale(60, 100, 55, 80, 89) == 24, "start at the second ring")
	check(hud._fleet_radar_scale(12, 100, 10, 29, 82) == 36, "follow a receding fleet")
	check(hud._fleet_radar_scale(12, 100, 5, 20, 30) == 60, "return to wide range")
	var report := "Battle stations. The MCRN fleet (100 ships) is burning for high orbit while the UNN fleet (100 ships) moves to intercept."
	var lines: PackedStringArray = hud._wrap_report(report)
	check(lines.size() == 2 and " ".join(lines) == report, "wrap long fleet reports at word boundaries")
	for line in lines:
		check(hud._str_width(line, 14) <= hud.REPORT_WIDTH, "fit report in reserved space")
	check(hud._wrap_report(report.repeat(5)).size() == 2, "limit a report to two rows")
	hud._log.clear()
	hud.add_log("Pilot blacked out", 1, pl.faction_id, true)
	hud.add_log("Cabin losing pressure", 2, pl.faction_id, true)
	hud.add_log("Engineer blacked out", 1, pl.faction_id, true)
	check(hud._log.size() == 2, "group related alerts without losing the intervening warning")
	check(hud._log[0][0] == "Cabin losing pressure", "keep unrelated warning")
	check("2 crew blacked out" in hud._log.back()[0], "combine blackout count")
	for i in 41:
		hud.add_log("Pressure report %d" % i, 2, pl.faction_id, true)
	hud.add_log("Officer blacked out", 1, pl.faction_id, true)
	check(hud._log.size() == 40 and hud._log.back()[0] == "Officer blacked out", "expired alert group")
	hud.add_log("Opposing orders", 4, 1 - pl.faction_id, false)
	check(hud._log.back()[0] == "Officer blacked out", "filter opposing chatter")
	var radio := Radio.new()
	var comms = load("res://scripts/crew_comms.gd").new()
	comms._speak(radio, pl, "first", [], "Routine", 10.0, false)
	radio.time = 0.5
	comms._speak(radio, pl, "alert", [], "Urgent", 10.0, true)
	check(radio.lines.size() == 2, "routine call does not silence the next emergency")
	radio.time = 1.0
	comms._speak(radio, pl, "other", [], "Duplicate", 10.0, true)
	check(radio.lines.size() == 2, "space urgent calls")
	radio.time = 4.1
	comms._speak(radio, pl, "second", [], "Another emergency", 10.0, true)
	check(radio.lines.size() == 3, "urgent calls resume")
	radio.free()

	if DisplayServer.get_name() != "headless":
		var actions := []
		var boxes: Array[Rect2] = []
		for pair in hud.dock._hit_rects:
			actions.append(pair[1])
			check(hud.dock.dock_rect(hud).encloses(pair[0]), "dock hit box outside dock")
			for box in boxes:
				check(not box.intersects(pair[0]), "overlapping controls")
			boxes.append(pair[0])
		for action in ["cruise_burn", "evasive_jink", "cycle_preset", "rail_mode", "torpedo_salvo_size",
				"cycle_subsystem", "tactical", "toggle_xray", "help", "juice", "brace_crew", "fleet_autopilot"]:
			check(action in actions, "missing hit area for " + action)
		print("Dock ", hud.dock.dock_rect(hud), " ", actions)

	var early: Rect2 = hud._text_rect(Vector2(749, 375), "x5 0.8s", 10)
	var later: Rect2 = hud._text_rect(Vector2(755, 376), "x2 0.9s", 10)
	var ring_shift: Vector2 = hud.tactical.countdown_offset(later, early, Vector2.UP)
	var edge_shift: Vector2 = hud.tactical.countdown_offset(later, early, Vector2.DOWN)
	check(ring_shift.y < 0 and edge_shift.y > 0, "move overlapping timers away from arrows")
	later.position += ring_shift
	check(not early.grow(2).intersects(later), "separate nearby countdowns")
	check(hud.tactical.countdown_offset(later, early, Vector2.UP) == Vector2.ZERO, "keep clear timers anchored")
	later.position = Vector2(early.end.x - 1.0, early.position.y)
	check(hud.tactical.countdown_offset(later, early, Vector2.DOWN) == Vector2(4, 0), "nudge touching edge timers sideways")

	# Logical canvases expand on one axis when the window is not 16:9.
	for canvas in [Vector2(1600, 900), Vector2(1675, 900), Vector2(1600, 1200), Vector2(2240, 900)]:
		var frame: Rect2 = hud._map_frame(canvas)
		var roster_w: float = hud._map_roster_width(frame)
		check(frame.get_center().is_equal_approx(canvas * 0.5), "center the tactical plot")
		check(frame.size.x == frame.size.y, "retain equal tactical scales")
		check(roster_w >= 320.0 and roster_w <= 432.0, "fit orders and contacts")
		check(frame.position.x >= roster_w + 14.0 and frame.end.x + roster_w + 14.0 <= canvas.x,
				"keep both rosters on screen")
	check(hud._map_identity(pl, pl).begins_with("YOU"), "identify the pilot on the map")
	check(hud._map_roster_width(hud._map_frame(Vector2(1080, 900))) < 320.0, "use inline orders on small canvases")

	# A dense map reserves symbols first, including ships that have no
	# label. A name can neither cover one nor escape into the header.
	var plot := Rect2(12, 35, 500, 440)
	var symbol := Rect2(263, 206, 26, 26)
	hud.tactical.begin_map_labels(plot)
	hud.tactical.reserve_map_rect(symbol)
	var names: Array[Rect2] = []
	for anchor in [Vector2(247, 219), Vector2(250, 219), Vector2(13, 36), Vector2(511, 474)]:
		var label: Rect2 = hud.tactical.map_label_box(anchor, Vector2(108, 18), 16.0, names.is_empty())
		check(label.has_area() and plot.encloses(label), "fit tactical label within plot")
		check(not symbol.intersects(label), "keep tactical symbols visible")
		for prior in names:
			check(not prior.intersects(label), "separate tactical labels")
		names.append(label)
	hud.tactical.begin_map_labels(plot)
	var reset: Rect2 = hud.tactical.map_label_box(Vector2(247, 219), Vector2(108, 18), 16.0)
	check(reset.intersects(symbol), "clear map reservations between frames")

	check(hud._intro_visible(), "show opening orders to an active pilot")
	hud.player_down("REACTOR LOST — SHIP DEAD IN SPACE")
	check(not hud._intro_visible(), "do not cover the loss banner with opening orders")
	check(hud._loss_hint().begins_with("O:"), "offer observer camera while the hull survives")
	pl.alive = false
	check(hud._loss_hint().begins_with("T:"), "offer camera cycling after destruction")
	battle.observer = true
	check(hud._loss_hint().is_empty(), "keep only the observer footer while watching")
	battle.observer = false
	pl.alive = true
	hud._down_text = ""
	check(not hud._intro_visible(), "do not restore stale orders after changing ships")

	if not failed:
		print("PASS HUD notifications, alert grouping and radio priority")
	quit(1 if failed else 0)
	return false
