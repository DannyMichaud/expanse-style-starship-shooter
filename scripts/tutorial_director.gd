class_name TutorialDirector
extends Node
## Interactive Expanse CIC Tutorial & Live Demo AI Walkthrough.
##
## Drives the player's ship through 12 hands-free chapters covering every core
## flight, crew, targeting, railgun, torpedo, networked/manual PDC, and CIC
## overlay mechanic using real input actions so the HUD Dock, keycaps, audio
## cues, and physics respond identically to a live human pilot. Watchers can
## skip/replay chapters with Left/Right arrows or press F2 anytime to take over
## manual control (and F2 again to hand back to the Demo AI).

const CHAPTERS: Array[Dictionary] = [
	{
		"id": "aim_rcs",
		"title": "MOUSE AIM, ROLL & FREE LOOK",
		"duration": 11.5,
		"keys": ["MOUSE", "Q/E", "C", "WHEEL"],
		"desc1": "Move mouse to steer — cold-gas RCS slews your nose onto the reticle.",
		"desc2": "Roll with Q/E, hold C to Free Look (smooth return), Wheel zooms cam.",
	},
	{
		"id": "throttle_cruise",
		"title": "EPSTEIN DRIVE, G-PRESETS & CRUISE",
		"duration": 12.5,
		"keys": ["1-4", "W", "` / 5", "SHIFT", "X"],
		"desc1": "Tap 1-4 for instant G-presets (1g / 3g / Safe Max / Full Burn).",
		"desc2": "Hold W or toggle ` Cruise Burn for hands-free thrust; X cuts burn.",
	},
	{
		"id": "strafe_jink",
		"title": "RCS TRANSLATION & EVASIVE JINK",
		"duration": 11.0,
		"keys": ["A/D", "R/F", "N"],
		"desc1": "Strafe laterally with A/D & R/F while keeping weapons pointed forward.",
		"desc2": "Toggle N for automatic RCS Evasive Jink to spoil enemy railgun lead.",
	},
	{
		"id": "flip_burn",
		"title": "FLIP & BURN: MATCH VELOCITY",
		"duration": 14.0,
		"keys": ["W", "S (HOLD)"],
		"desc1": "Space is Newtonian — you keep drifting until you flip and burn retro.",
		"desc2": "Hold S to flip tail-first, brake to match target, then fine RCS null.",
	},
	{
		"id": "high_g_crew",
		"title": "HIGH-G STRESS, JUICE & CREW BRACE",
		"duration": 12.5,
		"keys": ["4", "W", "J", "B", "X"],
		"desc1": "Hard burns (4: Full Burn) build crew G-stress toward G-LOC blackout.",
		"desc2": "Toggle J (Juice combat drugs) and B (Brace in couches) to survive.",
	},
	{
		"id": "targeting",
		"title": "TARGET LOCKING & THREAT INTEL",
		"duration": 10.5,
		"keys": ["T", "Y", "I", "MMB"],
		"desc1": "T/Y/I/MMB cycle enemies, nearest, highest threat, or under crosshair.",
		"desc2": "Check the Target Intel panel (top-right) for closing speed & weapons.",
	},
	{
		"id": "subsys_zoom",
		"title": "HULL AREA PINNING & 5x OPTIC ZOOM",
		"duration": 13.0,
		"keys": ["U", "MMB", "RMB (HOLD)"],
		"desc1": "Tap U to target Reactor, Drive, Wpns, CIC, Bow, Mid, Aft, or Joints.",
		"desc2": "Hold RMB (5x Zoom) & click MMB on a locked ship to pin ANY hull spot!",
	},
	{
		"id": "railgun",
		"title": "RAILGUN MODES, LEAD PIP & TRIGGER",
		"duration": 15.0,
		"keys": ["L", "MOUSE", "LMB (HOLD)"],
		"desc1": "Tap L for Assist (snap), Auto-Track (turret lock), or pure Manual aim.",
		"desc2": "Hold LMB to arm — fires the instant charged, aligned, and clear!",
	},
	{
		"id": "torpedoes",
		"title": "TORPEDOES, TUBE PIPS & SALVOS",
		"duration": 13.0,
		"keys": ["K", "SPACE", "G"],
		"desc1": "Watch individual tube pips on the Dock. Tap K to set salvo size.",
		"desc2": "Space fires a single bird; G ripples a salvo to saturate enemy PDCs.",
	},
	{
		"id": "pdc_net",
		"title": "NETWORKED PDCs, VIP COVER & MANUAL",
		"duration": 16.0,
		"keys": ["V", "H", "Z"],
		"desc1": "V cycles Net Auto / Full Auto (hull-shredding) / Defensive / Manual; Z fires.",
		"desc2": "H sets a friendly VIP or cycles command cover — watch the fleet screen!",
	},
	{
		"id": "overlays",
		"title": "TACTICAL MAP, X-RAY & F1 HELP",
		"duration": 13.5,
		"keys": ["M", "TAB", "F1"],
		"desc1": "M opens Tactical Fleet Map (velocity vectors & cyan PDC datalinks).",
		"desc2": "Tab opens live Crew & Pressure X-Ray; F1 shows full key reference.",
	},
	{
		"id": "autopilot_live",
		"title": "FLEET AUTOPILOT, OBSERVER & FREE FLIGHT",
		"duration": 16.0,
		"keys": ["P", "O", "F2"],
		"desc1": "P engages Fleet Autopilot; O switches to cinematic Observer Camera.",
		"desc2": "Tutorial complete! Press F2 anytime to take the stick, or keep watching.",
	},
]

const HOLD_ACTIONS := [
	"thrust", "flip_burn", "strafe_left", "strafe_right", "strafe_up", "strafe_down",
	"roll_left", "roll_right", "throttle_up", "throttle_down", "fire_railgun",
	"fire_pdc", "zoom", "free_look",
]

var battle: Node
var demo_ai_active: bool = true
var demo_paused: bool = false
var card_collapsed: bool = false
var chapter_idx: int = 0
var chapter_t: float = 0.0
var completed: bool = false
var action_status: String = "Initializing CIC flight computer..."
var _active_keys: Dictionary = {}          # String key label -> float highlight expire time (sec)
var _held_actions: Dictionary = {}         # String action -> bool
var _flags: Dictionary = {}                # per-chapter one-shot event flags
var _aim_ref_dir: Vector3 = Vector3.BACK
var _demo_wave_torps: Array[Torpedo] = []
var _panel_font: Font
# Interactive clickable tutorial card geometry & hover tracking.
var _hover_pos := Vector2(-9999.0, -9999.0)
var _card_rect := Rect2()
var _btn_collapse := Rect2()
var _btn_prev := Rect2()
var _btn_pause := Rect2()
var _btn_next := Rect2()
var _btn_mode := Rect2()
var _seg_rects: Array[Rect2] = []


func setup(p_battle: Node) -> void:
	battle = p_battle
	process_mode = Node.PROCESS_MODE_ALWAYS
	_panel_font = ThemeDB.fallback_font
	if battle != null and battle.controller != null:
		battle.controller.test_mode = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var start_ch := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tutorial-chapter="):
			start_ch = clampi(int(a.substr(19)), 0, CHAPTERS.size() - 1)
	_enter_chapter(start_ch)


func _exit_tree() -> void:
	_release_all_holds()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _input(ev: InputEvent) -> void:
	if battle == null or get_tree().paused:
		return
	if ev is InputEventMouseMotion:
		_hover_pos = (ev as InputEventMouseMotion).position
		return
	if ev is InputEventMouseButton:
		var mb: InputEventMouseButton = ev
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			var mp: Vector2 = mb.position
			if _handle_card_click(mp):
				get_viewport().set_input_as_handled()
				return
	if not demo_ai_active:
		_highlight_manual_key(ev)


func _handle_card_click(mp: Vector2) -> bool:
	if not _card_rect.has_point(mp):
		return false
	if _btn_collapse.has_point(mp):
		card_collapsed = not card_collapsed
		if battle.sfx != null:
			battle.sfx.play("ui_toggle", -3.0, 1.05 if not card_collapsed else 0.92)
		return true
	if card_collapsed:
		card_collapsed = false
		if battle.sfx != null:
			battle.sfx.play("ui_toggle", -3.0, 1.05)
		return true
	if _btn_prev.has_point(mp):
		_enter_chapter((chapter_idx - 1 + CHAPTERS.size()) % CHAPTERS.size())
		return true
	if _btn_next.has_point(mp):
		_enter_chapter((chapter_idx + 1) % CHAPTERS.size())
		return true
	if _btn_pause.has_point(mp):
		_toggle_demo_pause()
		return true
	if _btn_mode.has_point(mp):
		toggle_demo_ai()
		return true
	for i in _seg_rects.size():
		if _seg_rects[i].has_point(mp):
			_enter_chapter(i)
			return true
	return true   # consume stray clicks inside the card so they don't pass through


func _highlight_manual_key(ev: InputEvent) -> void:
	if not ev.is_pressed():
		return
	var map: Dictionary = {
		"thrust": "W", "flip_burn": "S (HOLD)", "strafe_left": "A/D", "strafe_right": "A/D",
		"strafe_up": "R/F", "strafe_down": "R/F", "roll_left": "Q/E", "roll_right": "Q/E",
		"free_look": "C", "cam_in": "WHEEL", "cam_out": "WHEEL",
		"throttle_preset_1": "1-4", "throttle_preset_2": "1-4", "throttle_preset_3": "1-4",
		"throttle_preset_4": "4", "cruise_burn": "` / 5", "throttle_up": "SHIFT", "cut_throttle": "X",
		"evasive_jink": "N", "juice": "J", "brace_crew": "B",
		"cycle_target": "T", "nearest_target": "Y", "threat_target": "I", "aim_target": "MMB",
		"cycle_subsystem": "U", "zoom": "RMB (HOLD)", "rail_mode": "L", "fire_railgun": "LMB (HOLD)",
		"torpedo_salvo_size": "K", "launch_torpedo": "SPACE", "torpedo_salvo": "G",
		"pdc_mode": "V", "pdc_vip": "H", "fire_pdc": "Z",
		"tactical": "M", "toggle_xray": "TAB", "help": "F1",
		"fleet_autopilot": "P", "observer_cam": "O",
	}
	for act in map:
		if ev.is_action_pressed(act):
			_pulse_key(String(map[act]), 0.9)
			if act == "throttle_preset_4":
				_pulse_key("1-4", 0.9)
			return


func _unhandled_input(ev: InputEvent) -> void:
	if battle == null or get_tree().paused:
		return
	if ev is InputEventKey and ev.pressed and not ev.echo:
		var kev: InputEventKey = ev
		if kev.physical_keycode == KEY_F2:
			toggle_demo_ai()
			get_viewport().set_input_as_handled()
		elif kev.physical_keycode == KEY_F3:
			_toggle_demo_pause()
			get_viewport().set_input_as_handled()
		elif kev.physical_keycode == KEY_RIGHT or kev.physical_keycode == KEY_PAGEDOWN:
			_enter_chapter((chapter_idx + 1) % CHAPTERS.size())
			get_viewport().set_input_as_handled()
		elif kev.physical_keycode == KEY_LEFT or kev.physical_keycode == KEY_PAGEUP:
			_enter_chapter((chapter_idx - 1 + CHAPTERS.size()) % CHAPTERS.size())
			get_viewport().set_input_as_handled()


func _toggle_demo_pause() -> void:
	if not demo_ai_active:
		toggle_demo_ai()
		return
	demo_paused = not demo_paused
	if demo_paused:
		_release_all_holds()
		action_status = "DEMO PAUSED — read at your own pace or click [PLAY] / [TAKE CONTROL]"
	else:
		action_status = "DEMO RESUMED — continuing: %s" % String(CHAPTERS[chapter_idx].title)
	if battle.sfx != null:
		battle.sfx.play("ui_toggle", -2.5, 0.92 if demo_paused else 1.06)


func restart_tutorial() -> void:
	demo_paused = false
	card_collapsed = false
	if not demo_ai_active:
		demo_ai_active = true
		battle.controller.test_mode = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_enter_chapter(0)


func toggle_demo_ai() -> void:
	demo_ai_active = not demo_ai_active
	demo_paused = false
	_release_all_holds()
	if battle.sfx != null:
		battle.sfx.play("ui_toggle", -1.5, 1.08 if not demo_ai_active else 0.94)
	if demo_ai_active:
		battle.controller.test_mode = true
		battle.player_autopilot = false
		if battle.observer:
			battle.set_observer(false)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		action_status = "Demo AI resumed — sit back and watch!"
		battle.hud.flash("DEMO AI RESUMED — press F2 anytime to take manual control")
		_enter_chapter(chapter_idx)
	else:
		battle.controller.test_mode = false
		battle.player_autopilot = false
		if battle.observer:
			battle.set_observer(false)
		battle.hud.show_tactical = false
		battle.hud.show_xray = false
		battle.hud.show_help = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		action_status = "MANUAL CONTROL — [</>] Lessons · [F2] Demo AI · [Esc] Menu"
		battle.hud.flash("YOU HAVE THE CONN — full manual control (F2 to resume Demo AI)")


func _enter_chapter(idx: int) -> void:
	_release_all_holds()
	chapter_idx = clampi(idx, 0, CHAPTERS.size() - 1)
	chapter_t = 0.0
	_flags.clear()
	_active_keys.clear()
	if battle == null:
		return
	# Clean overlays & mode defaults between chapters.
	if battle.hud != null:
		battle.hud.show_tactical = false
		battle.hud.show_xray = false
		battle.hud.show_help = false
	if battle.observer:
		battle.set_observer(false)
	battle.player_autopilot = false
	var pl: Ship = battle.player
	if pl != null and not pl.is_out():
		_aim_ref_dir = _dir_to_enemy(pl)
		var fa: FlightAssist = battle.controller.flight_assist
		if chapter_idx != 3:
			fa.cruise_burn = false
		if chapter_idx != 2:
			fa.evasive_jink = false
		if chapter_idx != 9 and pl.pdc_mode == Ship.PdcMode.MANUAL:
			pl.set_pdc_mode(Ship.PdcMode.NET_AUTO)
	if battle.sfx != null and battle.time > 0.3:
		battle.sfx.play("ui_lock", -4.0, 1.0)
	var ch: Dictionary = CHAPTERS[chapter_idx]
	action_status = "Starting: %s" % String(ch.title)


## Called by Battle every physics tick before PlayerController.control().
func step(dt: float) -> void:
	if battle == null or battle.player == null:
		return
	var pl: Ship = battle.player
	if not demo_ai_active or demo_paused:
		return
	if pl.is_out():
		_release_all_holds()
		return
	# Keep tutorial ship & flagship healthy during guided walkthrough (chapters 0-10)
	# so stray hits never interrupt a lesson.
	if chapter_idx < 11:
		_tutorial_grace_heal(pl)
	chapter_t += dt
	var ch: Dictionary = CHAPTERS[chapter_idx]
	var cid: String = String(ch.id)
	match cid:
		"aim_rcs": _step_aim_rcs(dt, pl)
		"throttle_cruise": _step_throttle_cruise(dt, pl)
		"strafe_jink": _step_strafe_jink(dt, pl)
		"flip_burn": _step_flip_burn(dt, pl)
		"high_g_crew": _step_high_g_crew(dt, pl)
		"targeting": _step_targeting(dt, pl)
		"subsys_zoom": _step_subsys_zoom(dt, pl)
		"railgun": _step_railgun(dt, pl)
		"torpedoes": _step_torpedoes(dt, pl)
		"pdc_net": _step_pdc_net(dt, pl)
		"overlays": _step_overlays(dt, pl)
		"autopilot_live": _step_autopilot_live(dt, pl)

	if chapter_t >= float(ch.duration):
		if chapter_idx + 1 < CHAPTERS.size():
			_enter_chapter(chapter_idx + 1)
		else:
			completed = true
			# Loop smoothly back to Chapter 1 if still watching in live demo mode!
			if not Game.autotest:
				_enter_chapter(0)


# --- Chapter Demo AI Scripts -------------------------------------------------

func _step_aim_rcs(dt: float, pl: Ship) -> void:
	var base_dir := _aim_ref_dir
	var right := base_dir.cross(Vector3.UP).normalized()
	if right.length_squared() < 0.01:
		right = Vector3.RIGHT
	var up := right.cross(base_dir).normalized()
	if chapter_t < 4.5:
		var yaw := sin(chapter_t * 1.45) * 0.42
		var pitch := sin(chapter_t * 2.1) * 0.18
		var target_dir := (base_dir + right * yaw + up * pitch).normalized()
		_slew_aim(dt, target_dir, 4.5)
		_pulse_key("MOUSE", 0.25)
		action_status = "DEMO AI: Sweeping cursor — RCS slews bow onto reticle"
	elif chapter_t < 6.8:
		_slew_aim(dt, base_dir, 5.0)
		_set_hold("roll_right", chapter_t < 5.7, "Q/E")
		_set_hold("roll_left", chapter_t >= 5.7, "Q/E")
		action_status = "DEMO AI: Rolling airframe with [Q] / [E]"
	elif chapter_t < 9.5:
		_set_hold("roll_right", false)
		_set_hold("roll_left", false)
		_set_hold("free_look", true, "C")
		var pan := sin((chapter_t - 6.8) * 1.6) * 0.75
		_slew_aim(dt, (base_dir + right * pan + up * 0.15).normalized(), 5.5)
		action_status = "DEMO AI: Holding [C] Free Look — nose stays locked!"
	else:
		if _held_actions.get("free_look", false):
			_set_hold("free_look", false)
			_tap_action("cam_in", "WHEEL")
		if _once("cam_out_demo", chapter_t >= 10.5):
			_tap_action("cam_out", "WHEEL")
		action_status = "DEMO AI: Released [C] (silky 0.18s return) + [Wheel] zoom"


func _step_throttle_cruise(dt: float, pl: Ship) -> void:
	_slew_aim(dt, _dir_to_enemy(pl), 4.0)
	if _once("p1", chapter_t >= 0.4):
		_tap_action("throttle_preset_1", "1-4")
		action_status = "DEMO AI: [1] 1.0 g Cruise preset"
	if _once("p2", chapter_t >= 2.0):
		_tap_action("throttle_preset_2", "1-4")
		action_status = "DEMO AI: [2] 3.0 g Combat preset (zero crew stress)"
	if _once("p3", chapter_t >= 3.6):
		_tap_action("throttle_preset_3", "1-4")
		action_status = "DEMO AI: [3] Safe Max preset (auto crew-aware G ceiling)"
	if _once("cruise_on", chapter_t >= 5.2):
		_tap_action("cruise_burn", "` / 5")
		action_status = "DEMO AI: Toggled [`] Cruise Burn — hands-free Epstein thrust!"
	if chapter_t >= 7.8 and chapter_t < 9.3:
		_set_hold("throttle_up", true, "SHIFT")
		action_status = "DEMO AI: Holding [Shift] smooth throttle ramp..."
	else:
		_set_hold("throttle_up", false)
	if _once("cut_x", chapter_t >= 10.2):
		_tap_action("cut_throttle", "X")
		action_status = "DEMO AI: [X] All-Stop — Cruise cut, back to zero-g float"


func _step_strafe_jink(dt: float, pl: Ship) -> void:
	_slew_aim(dt, _dir_to_enemy(pl), 5.0)
	if chapter_t < 2.2:
		_set_hold("strafe_right", true, "A/D")
		_set_hold("strafe_up", true, "R/F")
		action_status = "DEMO AI: Manual RCS translation [D] + [R]"
	elif chapter_t < 4.4:
		_set_hold("strafe_right", false)
		_set_hold("strafe_up", false)
		_set_hold("strafe_left", true, "A/D")
		_set_hold("strafe_down", true, "R/F")
		action_status = "DEMO AI: Counter-strafe [A] + [F] — nose stays on target"
	else:
		_set_hold("strafe_left", false)
		_set_hold("strafe_down", false)
		if _once("jink_on", true):
			_tap_action("evasive_jink", "N")
		_pulse_key("N", 0.25)
		action_status = "DEMO AI: [N] RCS Evasive Jink active — weaving off enemy lead!"
		if _once("jink_off", chapter_t >= 10.2):
			_tap_action("evasive_jink", "N")
			action_status = "DEMO AI: [N] Evasive Jink disengaged"


func _step_flip_burn(dt: float, pl: Ship) -> void:
	_ensure_enemy_target(pl)
	if _once("fb_p3", chapter_t >= 0.2):
		_tap_action("throttle_preset_3", "1-4")
	if chapter_t < 3.6:
		_slew_aim(dt, _dir_to_enemy(pl), 5.0)
		_set_hold("thrust", true, "W")
		action_status = "DEMO AI: Holding [W] — building closing speed toward target..."
	else:
		_set_hold("thrust", false)
		_set_hold("flip_burn", true, "S (HOLD)")
		var fa: FlightAssist = battle.controller.flight_assist
		if fa.match_state == "FLIPPING":
			action_status = "DEMO AI: [S] FLIPPING tail-first toward retrograde vector..."
		elif fa.match_state == "BRAKING":
			action_status = "DEMO AI: [S] BRAKING %.0f m/s (ETA %.1fs) — main drive retro!" % [fa.match_dv, fa.match_eta]
		elif fa.match_state == "RCS NULL":
			action_status = "DEMO AI: [S] RCS NULLING %.1f m/s — nose freed to aim!" % fa.match_dv
		elif fa.match_state == "MATCHED":
			action_status = "DEMO AI: [S] VELOCITY MATCHED! Relative drift neutralized."
		else:
			action_status = "DEMO AI: Holding [S] Flip & Match Velocity..."
	if chapter_t >= 13.3:
		_set_hold("flip_burn", false)


func _step_high_g_crew(dt: float, pl: Ship) -> void:
	_slew_aim(dt, _dir_to_enemy(pl), 4.5)
	if _once("hg_p4", chapter_t >= 0.3):
		_tap_action("throttle_preset_4", "4")
		action_status = "DEMO AI: [4] FULL BURN (12g Overdrive!) — watch G-stress!"
	if chapter_t >= 0.8 and chapter_t < 9.8:
		_set_hold("thrust", true, "W")
	else:
		_set_hold("thrust", false)
	if _once("juice_off_demo", chapter_t >= 2.2 and pl.juice):
		_tap_action("juice", "J")
		action_status = "DEMO AI: [J] Juice OFF — see G-LOC risk climb rapidly!"
	if _once("brace_on", chapter_t >= 4.2):
		_tap_action("brace_crew", "B")
		action_status = "DEMO AI: [B] BRACE CREW — all hands strapped to crash couches!"
	if _once("juice_on_demo", chapter_t >= 5.6 and not pl.juice):
		_tap_action("juice", "J")
		action_status = "DEMO AI: [J] JUICE ON — extending crew G-tolerance!"
	if _once("brace_off", chapter_t >= 9.0):
		_tap_action("brace_crew", "B")
	if _once("hg_cut", chapter_t >= 10.0):
		_tap_action("cut_throttle", "X")
		_tap_action("throttle_preset_2", "1-4")
		action_status = "DEMO AI: [X] Cut overdrive — crew recovering at 0g float"


func _step_targeting(dt: float, pl: Ship) -> void:
	if _once("t_cyc1", chapter_t >= 0.8):
		_tap_action("cycle_target", "T")
		action_status = "DEMO AI: [T] Cycling enemy contacts..."
	if _once("t_cyc2", chapter_t >= 2.8):
		_tap_action("cycle_target", "T")
		action_status = "DEMO AI: [T] Locked %s — inspect Target Intel (top-right)" % (pl.target.ship_name if pl.target else "contact")
	if _once("t_near", chapter_t >= 5.0):
		_tap_action("nearest_target", "Y")
		action_status = "DEMO AI: [Y] Locked nearest enemy warship"
	if _once("t_threat", chapter_t >= 7.0):
		_tap_action("threat_target", "I")
		action_status = "DEMO AI: [I / Backspace] Locked highest-threat attacker!"
	_slew_aim(dt, _dir_to_enemy(pl), 5.0)
	if _once("t_mmb", chapter_t >= 9.0):
		_tap_action("aim_target", "MMB")
		action_status = "DEMO AI: [MMB] Locked target directly under crosshair!"


func _step_subsys_zoom(dt: float, pl: Ship) -> void:
	_ensure_enemy_target(pl)
	_slew_aim(dt, _dir_to_enemy(pl), 6.0)
	if chapter_t >= 1.2 and chapter_t < 11.2:
		_set_hold("zoom", true, "RMB (HOLD)")
	else:
		_set_hold("zoom", false)
	if _once("sub1", chapter_t >= 1.6):
		_tap_action("cycle_subsystem", "U")
		action_status = "DEMO AI: [U] Target -> REACTOR (pulsing box in Target Intel!)"
	if _once("sub2", chapter_t >= 3.6):
		_tap_action("cycle_subsystem", "U")
		action_status = "DEMO AI: [U] Target -> DRIVE (cripple enemy propulsion)"
	if _once("sub_bow", chapter_t >= 5.6):
		for _i in 3:
			_tap_action("cycle_subsystem", "U")   # BOW
		action_status = "DEMO AI: [U] Target -> BOW structural section!"
	if _once("sub_jnt", chapter_t >= 7.6):
		for _i in 3:
			_tap_action("cycle_subsystem", "U")   # JOINTS
		action_status = "DEMO AI: [U] Target -> JOINTS (saw hull sections apart!)"
	if _once("sub_pin", chapter_t >= 9.6):
		_tap_action("aim_target", "MMB")
		action_status = "DEMO AI: [MMB] PINNED exact 3D hull spot under crosshair!"
	if _once("sub_reac", chapter_t >= 11.4):
		_tap_action("cycle_subsystem", "U")   # AUTO
		_tap_action("cycle_subsystem", "U")   # REACTOR for railgun strike
		action_status = "DEMO AI: [U] Locked REACTOR — ready for railgun strike!"


func _step_railgun(dt: float, pl: Ship) -> void:
	var tgt := _ensure_enemy_target(pl)
	if tgt == null:
		return
	var rg: Railgun = pl.railguns[0] if not pl.railguns.is_empty() else null
	var d := pl.position.distance_to(tgt.position)
	# Gently close if outside railgun reach.
	if rg != null and d > rg.max_range * 0.88:
		_slew_aim(dt, (tgt.position - pl.position).normalized(), 5.0)
		_set_hold("thrust", true, "W")
		action_status = "DEMO AI: Closing into railgun reach (%.1f / %.0f km)..." % [d * 0.001, rg.max_range * 0.001]
		return
	_set_hold("thrust", false)
	var lead_dir := _dir_to_enemy(pl)
	if rg != null:
		var lp: Vector3 = battle.controller.lead_point(rg)
		if lp != Vector3.INF:
			lead_dir = (lp - rg.muzzle_world()).normalized()
	_slew_aim(dt, lead_dir, 6.5)
	_pulse_key("MOUSE", 0.2)
	if _once("rg_m_trk", chapter_t >= 1.2):
		_tap_action("rail_mode", "L")   # AUTO-TRACK
		action_status = "DEMO AI: [L] Railguns -> AUTO-TRACK (turrets track target area!)"
	if _once("rg_m_man", chapter_t >= 3.4):
		_tap_action("rail_mode", "L")   # MANUAL
		action_status = "DEMO AI: [L] Railguns -> MANUAL (zero snap — pure free-aim!)"
	if _once("rg_m_ast", chapter_t >= 5.6):
		_tap_action("rail_mode", "L")   # ASSIST
		action_status = "DEMO AI: [L] Railguns -> ASSIST (lead-pip snap + smart trigger!)"
	if chapter_t >= 6.0 and chapter_t < 14.2:
		_set_hold("fire_railgun", true, "LMB (HOLD)")
		var fc: FireControl = battle.controller.fire_control
		var rstat: String = String(fc.status.get("rail_status", "READY"))
		action_status = "DEMO AI: Holding [LMB] Smart Trigger — %s!" % rstat
	else:
		_set_hold("fire_railgun", false)


func _step_torpedoes(dt: float, pl: Ship) -> void:
	_ensure_enemy_target(pl)
	_slew_aim(dt, _dir_to_enemy(pl), 4.5)
	if _once("k1", chapter_t >= 1.2):
		_tap_action("torpedo_salvo_size", "K")
		action_status = "DEMO AI: [K] Cycled salvo size — check Dock [SPC/G] badge"
	if _once("k2", chapter_t >= 3.0):
		_tap_action("torpedo_salvo_size", "K")
	if _once("k3", chapter_t >= 4.4):
		_tap_action("torpedo_salvo_size", "K")
		action_status = "DEMO AI: [K] Salvo size set to MAX tubes"
	if _once("trp_single", chapter_t >= 5.6):
		_tap_action("launch_torpedo", "SPACE")
		action_status = "DEMO AI: [Space] Single probe bird away — watch tube reload pip!"
	if _once("trp_salvo", chapter_t >= 8.5):
		_tap_action("torpedo_salvo", "G")
		action_status = "DEMO AI: [G] Multi-bird SALVO away — saturating enemy PDCs!"


func _step_pdc_net(dt: float, pl: Ship) -> void:
	# Re-form MCRN Donnager & Hyperion nearby if high-G chapters opened the gap,
	# then spawn a dramatic incoming torpedo salvo so all 3 ships weave a live
	# multi-ship networked PDC tracer curtain right in front of the camera!
	if _once("spawn_wave", chapter_t >= 0.4):
		_rejoin_friendly_umbrella(pl)
		_spawn_demo_torpedo_wave(pl)
		action_status = "INCOMING SALVO! Watch Donnager + Hyperion + Tachi PDC Net!"
	# Aim toward nearest live incoming torpedo so Manual PDC mode tracks it cleanly!
	var threat_tp := _nearest_enemy_torp(pl)
	if threat_tp != null:
		var ldir := Ballistics.lead_dir(pl.position, pl.velocity, threat_tp.position, threat_tp.velocity, threat_tp.accel_vec, PDC.MUZZLE)
		if ldir == Vector3.ZERO:
			ldir = (threat_tp.position - pl.position).normalized()
		_slew_aim(dt, ldir, 7.0)
	else:
		_slew_aim(dt, _dir_to_enemy(pl), 4.0)

	if _once("vip_cycle", chapter_t >= 2.2):
		_tap_action("pdc_vip", "H")
		action_status = "DEMO AI: [H] Set command network cover -> PROTECT FLAGSHIP!"
	if _once("v_full", chapter_t >= 5.0):
		_tap_action("pdc_mode", "V")   # FULL AUTO
		action_status = "DEMO AI: [V] PDC -> FULL AUTO (local ship defense)"
	if _once("v_def", chapter_t >= 6.8):
		_tap_action("pdc_mode", "V")   # DEFENSIVE
		action_status = "DEMO AI: [V] PDC -> DEFENSIVE ONLY (anti-missile only)"
	if _once("v_man", chapter_t >= 8.4):
		_tap_action("pdc_mode", "V")   # MANUAL
		action_status = "DEMO AI: [V] PDC -> MANUAL! Cyan PDC lead diamond + [Z] fire!"
	if chapter_t >= 9.0 and chapter_t < 12.2:
		_set_hold("fire_pdc", true, "Z")
		action_status = "DEMO AI: Holding [Z] Manual PDC-only fire (%d/%d arcs clear)!" % [pl.pdc_manual_arcs, pl.functional_pdc_count()]
	else:
		_set_hold("fire_pdc", false)
	if _once("v_net_back", chapter_t >= 12.4):
		_tap_action("pdc_mode", "V")   # back to NET AUTO
		action_status = "DEMO AI: [V] Back to NETWORKED AUTO — fleet umbrella active!"


func _step_overlays(dt: float, pl: Ship) -> void:
	_slew_aim(dt, _dir_to_enemy(pl), 3.0)
	if _once("open_map", chapter_t >= 0.6):
		_tap_action("tactical", "M")
		action_status = "DEMO AI: [M] Tactical Fleet Map — cyan dashed PDC datalinks & CMD ring"
	if _once("close_map_open_xray", chapter_t >= 5.6):
		_tap_action("tactical", "M")
		_tap_action("toggle_xray", "TAB")
		action_status = "DEMO AI: [Tab] Internal X-Ray — live crew, pressure & module health"
	if _once("close_xray_open_help", chapter_t >= 9.6):
		_tap_action("toggle_xray", "TAB")
		_tap_action("help", "F1")
		action_status = "DEMO AI: [F1] CIC Controls Reference — full keycap matrix anytime"
	if _once("close_help", chapter_t >= 12.8):
		_tap_action("help", "F1")
		action_status = "DEMO AI: Closing overlays — back to combat view"


func _step_autopilot_live(_dt: float, _pl: Ship) -> void:
	if _once("ap_on", chapter_t >= 0.8):
		_tap_action("fleet_autopilot", "P")
		action_status = "DEMO AI: [P] Fleet Autopilot engaged — AI flying formation!"
	if _once("obs_on", chapter_t >= 6.0):
		_tap_action("observer_cam", "O")
		action_status = "DEMO AI: [O] Observer Camera — cinematic view of the fleet battle!"
	if _once("obs_off", chapter_t >= 12.2):
		if battle.observer:
			_tap_action("observer_cam", "O")
		action_status = "ALL 12 LESSONS COMPLETE! [F2] Fly Free · [Esc] Fleet Terminal"


# --- Helpers -----------------------------------------------------------------

func _once(key: String, cond: bool) -> bool:
	if not cond or _flags.has(key):
		return false
	_flags[key] = true
	return true


func _pulse_key(label: String, dur := 0.7) -> void:
	_active_keys[label] = maxf(float(_active_keys.get(label, 0.0)), _now() + dur)


func _set_hold(action: String, down: bool, key_label := "") -> void:
	var was: bool = bool(_held_actions.get(action, false))
	if down:
		if not was:
			Input.action_press(action)
			_held_actions[action] = true
		if key_label != "":
			_pulse_key(key_label, 0.25)
	elif was:
		Input.action_release(action)
		_held_actions[action] = false


func _tap_action(action: String, key_label := "") -> void:
	if not InputMap.has_action(action):
		return
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	Input.parse_input_event(ev)
	var ev_up := InputEventAction.new()
	ev_up.action = action
	ev_up.pressed = false
	Input.parse_input_event(ev_up)
	if key_label != "":
		_pulse_key(key_label, 1.0)


func _release_all_holds() -> void:
	for a in HOLD_ACTIONS:
		if bool(_held_actions.get(a, false)):
			Input.action_release(a)
	_held_actions.clear()


func _slew_aim(dt: float, world_dir: Vector3, speed: float) -> void:
	if battle == null or battle.controller == null or world_dir.length_squared() < 1e-6:
		return
	var d := world_dir.normalized()
	var up := Vector3.UP if absf(d.y) < 0.96 else Vector3.RIGHT
	var target_b := Basis.looking_at(d, up)
	battle.controller.aim_basis = battle.controller.aim_basis.slerp(target_b, minf(1.0, dt * speed)).orthonormalized()


func _ensure_enemy_target(pl: Ship) -> Ship:
	if pl.target != null and not pl.target.is_out() and pl.target.faction_id != pl.faction_id:
		return pl.target
	var best: Ship = null
	var best_d2 := INF
	for s in battle.ships:
		var sh: Ship = s
		if sh.faction_id != pl.faction_id and not sh.is_out():
			var d2 := pl.position.distance_squared_to(sh.position)
			if d2 < best_d2:
				best_d2 = d2
				best = sh
	if best != null:
		pl.target = best
	return best


func _dir_to_enemy(pl: Ship) -> Vector3:
	var tgt := _ensure_enemy_target(pl)
	if tgt != null:
		var rel := tgt.position - pl.position
		if rel.length_squared() > 1.0:
			return rel.normalized()
	return pl.forward()


func _nearest_enemy_torp(pl: Ship) -> Torpedo:
	var best: Torpedo = null
	var best_d2 := (PDC.RANGE_TORP * 1.4) * (PDC.RANGE_TORP * 1.4)
	for t in battle.torpedoes:
		var tp: Torpedo = t
		if not tp.alive or tp.faction_id == pl.faction_id:
			continue
		var d2 := pl.position.distance_squared_to(tp.position)
		if d2 < best_d2:
			best_d2 = d2
			best = tp
	return best


func _rejoin_friendly_umbrella(pl: Ship) -> void:
	var fwd := _dir_to_enemy(pl)
	var right := fwd.cross(Vector3.UP).normalized()
	if right.length_squared() < 0.01:
		right = Vector3.RIGHT
	var up := right.cross(fwd).normalized()
	var slot := 0
	for s in battle.ships:
		var sh: Ship = s
		if sh == pl or sh.faction_id != pl.faction_id or sh.is_out():
			continue
		if sh.position.distance_to(pl.position) > 6500.0:
			var side := -1.0 if slot == 0 else 1.0
			sh.position = pl.position + right * (side * 1600.0) + up * (side * 250.0) - fwd * 900.0
			sh.prev_position = sh.position
			sh.velocity = pl.velocity
			sh.reset_physics_interpolation()
		slot += 1
	var cmd: FleetCommander = battle.commanders[pl.faction_id]
	if cmd != null and cmd.pdc_net != null:
		cmd.pdc_net.refresh(cmd.own_ships(), cmd.flagship, cmd._own_rescue, battle.torpedoes)


func _spawn_demo_torpedo_wave(pl: Ship) -> void:
	var shooter := _ensure_enemy_target(pl)
	if shooter == null:
		return
	var cmd: FleetCommander = battle.commanders[pl.faction_id]
	var vip: Ship = cmd.flagship if (cmd != null and cmd.flagship != null and not cmd.flagship.is_out()) else pl
	var incoming_dir := (shooter.position - pl.position).normalized()
	if incoming_dir.length_squared() < 0.01:
		incoming_dir = Vector3.BACK
	var right := incoming_dir.cross(Vector3.UP).normalized()
	if right.length_squared() < 0.01:
		right = Vector3.RIGHT
	var up := right.cross(incoming_dir).normalized()
	# Spawn 8 torpedoes ~5.8 km out: 5 headed for flagship (VIP) and 3 headed for player!
	for i in 8:
		var tgt: Ship = vip if i < 5 else pl
		var spread_x := float(i - 3.5) * 260.0
		var spread_y := (180.0 if (i % 2 == 0) else -180.0)
		var spawn_p := tgt.position + incoming_dir * (5600.0 + float(i) * 140.0) + right * spread_x + up * spread_y
		var vdir := (tgt.position - spawn_p).normalized()
		var tp := Torpedo.new()
		battle.add_child(tp)
		tp.setup(battle, shooter, tgt, spawn_p, tgt.velocity + vdir * 950.0)
		battle.torpedoes.append(tp)
		_demo_wave_torps.append(tp)


func _tutorial_grace_heal(pl: Ship) -> void:
	for m in pl.modules:
		if m.hp < m.max_hp * 0.8:
			m.hp = m.max_hp * 0.85
	# Keep hull sealed & pressurized during guided lessons so stray hits don't
	# cause permanent air-venting hiss or distract from early flight lessons.
	if pl.crew_sys != null:
		for si in pl.crew_sys.section_breaches.size():
			if pl.crew_sys.section_breaches[si] > 0:
				pl.crew_sys.section_breaches[si] = 0
		for si in pl.crew_sys.section_pressure.size():
			if pl.crew_sys.section_pressure[si] < 0.99:
				pl.crew_sys.section_pressure[si] = 1.0
	if battle != null and battle._ship_breach_until.has(pl):
		battle._ship_breach_until.erase(pl)
		battle._ship_breach_count.erase(pl)
	for c in pl.crew:
		if c.hp > 0.0 and c.hp < 70.0:
			c.hp = 85.0
		if c.suit_integrity < 1.0:
			c.suit_integrity = 1.0
		if chapter_idx < 4:
			c.g_stress = minf(c.g_stress, 1.5)
			c.unconscious = false
	if pl.torpedoes_left < 4 and chapter_idx <= 8:
		pl.torpedoes_left = pl.torpedoes_max
	# Also keep our local command ship (Donnager) & primary enemy flagship intact
	# through Chapter 9 so Chapters 7-10 always have live targets and a live PDC hub!
	if chapter_idx < 10:
		for s in battle.ships:
			var sh: Ship = s
			if sh == pl or not sh.alive:
				continue
			if sh.role == "capital":
				for m in sh.modules:
					if m.type in ["reactor", "cic", "sensors"] and m.hp < m.max_hp * 0.55:
						m.hp = m.max_hp * 0.65
				sh.breach_timer = -1.0


# --- Expanse CIC Tutorial Briefing Card (HUD Overlay) ------------------------

func draw_hud(hud: Hud, ci: CanvasItem, pl: Ship) -> void:
	if battle == null or pl == null:
		return
	var pal: Dictionary = CicTheme.palette_for(pl.faction)
	var accent: Color = pal["accent"]
	var accent_hi: Color = pal["accent_hi"]
	var text_col: Color = pal["text"]
	var dim_col: Color = pal["text_dim"]
	var cyan_col: Color = pal["cyan"]
	var good_col: Color = pal["good"]
	var warn_col: Color = pal["warn"]
	var bg_deep: Color = pal["bg_deep"]
	var border_col: Color = pal["border"]

	var ch: Dictionary = CHAPTERS[chapter_idx]
	var w: float = clampf(hud.size.x * 0.36, 480.0, 548.0)
	var mode_tag := "PAUSED" if (demo_ai_active and demo_paused) else ("DEMO AI" if demo_ai_active else "MANUAL")
	var status_col := warn_col if (demo_ai_active and demo_paused) else (cyan_col if demo_ai_active else good_col)
	var header_txt := "CIC TRAINING // %s  [%02d/%02d]" % [mode_tag, chapter_idx + 1, CHAPTERS.size()]
	var mouse_vis := Input.mouse_mode == Input.MOUSE_MODE_VISIBLE

	if card_collapsed:
		var cr := Rect2(16.0, 42.0, minf(w, 400.0), 34.0)
		_card_rect = cr
		_btn_collapse = Rect2(cr.end.x - 92.0, cr.position.y + 4.0, 86.0, 26.0)
		_btn_prev = Rect2(); _btn_pause = Rect2(); _btn_next = Rect2(); _btn_mode = Rect2()
		_seg_rects.clear()
		hud._occupy(cr)
		CicTheme.draw_cic_panel(ci, cr, pal, header_txt, status_col)
		var exp_hov := mouse_vis and _btn_collapse.has_point(_hover_pos)
		ci.draw_rect(_btn_collapse, Color(cyan_col, 0.30 if exp_hov else 0.16))
		ci.draw_rect(_btn_collapse, Color(cyan_col, 0.90 if exp_hov else 0.60), false, 1.0)
		hud._txt(Vector2(_btn_collapse.position.x, _btn_collapse.position.y + 17.5), "+ EXPAND", 11, Color.WHITE if exp_hov else cyan_col, HORIZONTAL_ALIGNMENT_CENTER, _btn_collapse.size.x)
		return

	var h: float = 282.0
	var r := Rect2(16.0, 42.0, w, h)
	_card_rect = r
	hud._occupy(r)

	CicTheme.draw_cic_panel(ci, r, pal, header_txt, status_col)
	CicTheme.draw_scanline_grid(ci, Rect2(r.position.x + 2.0, r.position.y + 23.0, r.size.x - 4.0, r.size.y - 25.0), pal, 0.03)

	# Collapse button in top-right of header bar (clear of CicTheme /// ticks)
	_btn_collapse = Rect2(r.end.x - 48.0, r.position.y + 3.0, 22.0, 16.0)
	var col_hov := mouse_vis and _btn_collapse.has_point(_hover_pos)
	ci.draw_rect(_btn_collapse, Color(accent, 0.28 if col_hov else 0.10))
	ci.draw_rect(_btn_collapse, Color(accent_hi if col_hov else border_col, 0.85), false, 1.0)
	hud._txt(Vector2(_btn_collapse.position.x, _btn_collapse.position.y + 12.5), "-", 12, Color.WHITE if col_hov else dim_col, HORIZONTAL_ALIGNMENT_CENTER, _btn_collapse.size.x)

	var x := r.position.x + 15.0
	var inner_w := r.size.x - 30.0
	var chap_frac := clampf(chapter_t / maxf(float(ch.duration), 0.1), 0.0, 1.0)

	# Interactive clickable 12-chapter segmented progress bar (jump to any lesson!)
	var n_ch := CHAPTERS.size()
	if _seg_rects.size() != n_ch:
		_seg_rects.resize(n_ch)
	var seg_y := r.position.y + 30.0
	var seg_h := 13.0
	var seg_gap := 3.0
	var seg_w := (inner_w - seg_gap * float(n_ch - 1)) / float(n_ch)
	var hov_ch := -1
	for i in n_ch:
		var sr := Rect2(x + float(i) * (seg_w + seg_gap), seg_y, seg_w, seg_h)
		_seg_rects[i] = sr
		var is_hov := mouse_vis and sr.has_point(_hover_pos)
		if is_hov:
			hov_ch = i
		var seg_bg := Color(bg_deep.r + 0.05, bg_deep.g + 0.06, bg_deep.b + 0.08, 0.90)
		ci.draw_rect(sr, seg_bg)
		if i < chapter_idx:
			ci.draw_rect(sr, Color(status_col, 0.85))
		elif i == chapter_idx:
			var fw := sr.size.x * (chap_frac if demo_ai_active else 1.0)
			if fw > 1.0:
				ci.draw_rect(Rect2(sr.position.x, sr.position.y, fw, sr.size.y), accent_hi if demo_ai_active else good_col)
			ci.draw_rect(sr, Color.WHITE, false, 1.3)
		if is_hov:
			ci.draw_rect(sr, Color(1.0, 1.0, 1.0, 0.35))
			ci.draw_rect(sr, Color.WHITE, false, 1.4)
		elif i != chapter_idx:
			ci.draw_rect(sr, Color(border_col, 0.55), false, 1.0)

	# Chapter Title (or hover preview of target lesson!)
	var y := r.position.y + 66.0
	if hov_ch >= 0 and hov_ch != chapter_idx:
		var hch: Dictionary = CHAPTERS[hov_ch]
		var jump_txt := "JUMP TO %02d · %s" % [hov_ch + 1, String(hch.title)]
		hud._txt(Vector2(x, y), hud._fit(jump_txt, inner_w, 17), 17, Color.WHITE)
	else:
		hud._txt(Vector2(x, y), hud._fit(String(ch.title), inner_w, 18), 18, accent_hi)

	# Illuminated physical keycap strip (glows for both Demo AI and human pilot!)
	y += 12.0
	var kx := x
	var now := _now()
	var keys: Array = ch.keys
	for k in keys:
		var ks: String = String(k)
		var is_lit: bool = float(_active_keys.get(ks, 0.0)) > now
		var kw: float = CicTheme.draw_keycap(ci, _panel_font, Vector2(kx, y), ks, is_lit, pal, 13)
		kx += kw + 8.0

	# Clear, high-contrast 2-line mechanic explanation
	y += 45.0
	hud._txt(Vector2(x, y), hud._fit(String(ch.desc1), inner_w, 14), 14, text_col)
	y += 20.0
	hud._txt(Vector2(x, y), hud._fit(String(ch.desc2), inner_w, 14), 14, Color(text_col, 0.88))

	# Live Demo AI / Pilot telemetry strip
	y += 14.0
	var live_r := Rect2(x, y, inner_w, 32.0)
	ci.draw_rect(live_r, Color(status_col.r * 0.14, status_col.g * 0.14, status_col.b * 0.14, 0.86))
	ci.draw_rect(Rect2(live_r.position.x, live_r.position.y, 3.5, live_r.size.y), status_col)
	ci.draw_rect(live_r, Color(status_col, 0.55), false, 1.0)
	var pulse := 0.65 + 0.35 * sin(now * 6.0)
	ci.draw_circle(Vector2(live_r.position.x + 13.0, live_r.position.y + 16.0), 3.6, Color(status_col, pulse))
	hud._txt_raw(Vector2(live_r.position.x + 25.0, live_r.position.y + 21.0), hud._fit(action_status, inner_w - 32.0, 13), 13, Color.WHITE if demo_ai_active else good_col)

	# Chapter sub-progress hairline inside live strip
	if demo_ai_active:
		ci.draw_rect(Rect2(live_r.position.x + 3.5, live_r.end.y - 2.5, (live_r.size.x - 3.5) * chap_frac, 2.5), Color(accent_hi, 0.82))

	# Interactive Clickable Control Bar: [◂ PREV] [❚❚ PAUSE] [NEXT ▸] [▶ TAKE CONTROL F2]
	var by := r.end.y - 44.0
	var bh := 32.0
	var bgap := 6.0
	var w_prev := 74.0
	var w_pause := 86.0
	var w_next := 74.0
	var w_mode := maxf(140.0, inner_w - w_prev - w_pause - w_next - bgap * 3.0)
	var bx := x

	_btn_prev = Rect2(bx, by, w_prev, bh)
	bx += w_prev + bgap
	_btn_pause = Rect2(bx, by, w_pause, bh)
	bx += w_pause + bgap
	_btn_next = Rect2(bx, by, w_next, bh)
	bx += w_next + bgap
	_btn_mode = Rect2(bx, by, w_mode, bh)

	_draw_card_btn(hud, ci, _btn_prev, "< PREV", pal, border_col, false, mouse_vis and _btn_prev.has_point(_hover_pos))
	var pause_lbl := "> PLAY" if demo_paused else "|| PAUSE"
	_draw_card_btn(hud, ci, _btn_pause, pause_lbl, pal, warn_col if demo_paused else border_col, demo_paused, mouse_vis and _btn_pause.has_point(_hover_pos))
	_draw_card_btn(hud, ci, _btn_next, "NEXT >", pal, border_col, false, mouse_vis and _btn_next.has_point(_hover_pos))
	var mode_lbl := "> TAKE CONTROL [F2]" if demo_ai_active else "> WATCH DEMO AI [F2]"
	var mode_col := good_col if demo_ai_active else cyan_col
	_draw_card_btn(hud, ci, _btn_mode, mode_lbl, pal, mode_col, true, mouse_vis and _btn_mode.has_point(_hover_pos))


func _draw_card_btn(hud: Hud, ci: CanvasItem, r: Rect2, label: String, pal: Dictionary, col: Color, primary: bool, hovered: bool) -> void:
	var bg_deep: Color = pal["bg_deep"]
	ci.draw_rect(Rect2(r.position.x, r.position.y + 1.5, r.size.x, r.size.y), Color(0.0, 0.0, 0.0, 0.55))
	var fill: Color
	if primary:
		fill = Color(col, 0.44 if hovered else 0.28)
	else:
		fill = Color(pal["accent"], 0.26) if hovered else Color(bg_deep.r + 0.035, bg_deep.g + 0.04, bg_deep.b + 0.05, 0.92)
	ci.draw_rect(r, fill)
	var edge: Color = col.lightened(0.25) if (primary or hovered) else col
	ci.draw_line(Vector2(r.position.x + 1.0, r.position.y + 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0), Color(edge, 0.72 if (primary or hovered) else 0.35), 1.2)
	ci.draw_rect(r, Color(edge, 0.96 if (primary or hovered) else 0.65), false, 1.3 if (primary or hovered) else 1.0)
	var tc: Color = Color.WHITE if (primary or hovered) else pal["text"]
	hud._txt(Vector2(r.position.x + 3.0, r.position.y + r.size.y * 0.5 + 4.5), hud._fit(label, r.size.x - 6.0, 12), 12, tc, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 6.0)
