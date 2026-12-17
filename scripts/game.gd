extends Node
## Global game state, scene flow and input map setup (autoload "Game").

const MENU_SCENE := "res://scenes/main_menu.tscn"
const BATTLE_SCENE := "res://scenes/battle.tscn"

const MAX_SQUADRONS := 200

var selected_class: String = "corvette"
var enemy_faction: String = ""     # opposing fleet faction ("" = default rival of selected ship)
var forced_factions: Array[String] = []  # optional CLI override [team0_fac, team1_fac]
var observer := false    # watch an all-AI battle through the director camera, no ship of your own
var observer_wide := false  # panoramic wide-battle camera framing both fleets at once
var tutorial := false    # interactive CIC tutorial with live Demo AI walkthrough
var brawl := false       # close-quarters frigate/corvette/destroyer knife-fight mode
var squadrons := 1       # battle size: each squadron adds five ships to either fleet
var squadron_start := [-1, -1]   # per faction (MCRN, UNN): first squadron template, -1 = pick
var last_result: Dictionary = {}

# Automated test harness (enabled from the command line, see _parse_args).
var autotest := false
var autotest_seconds := 180.0
var autotest_shots_dir := ""
var autotest_shot_times: Array = []
var autotest_menu_shot := false
var autotest_player_ai := true
var autotest_shot_views: Array = []   # extra HUD overlays captured at each shot time
var autotest_restarts := 0             # extra battles to run back to back via the menu
var autotest_restart_pending := false
var autotest_seed := -1                # >= 0: seed the RNG at battle start for reproducible runs
var autotest_fuzz := false             # inject random player input events (robustness test)
var autotest_kill_player := -1.0       # >= 0: destroy the player's ship at this time (spectate/end flow)
var start_now := false                 # --battle: skip the menu and start the battle the other flags set up


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_input()
	_parse_args()
	Settings.persist = not autotest
	Settings.load_and_apply()


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--autotest":
			autotest = true
		elif a.begins_with("--ship="):
			selected_class = a.substr(7)
		elif a.begins_with("--seconds="):
			autotest_seconds = float(a.substr(10))
		elif a.begins_with("--shots="):
			autotest_shots_dir = a.substr(8)
		elif a.begins_with("--shot-times="):
			for t in a.substr(13).split(","):
				autotest_shot_times.append(float(t))
		elif a.begins_with("--shot-views="):
			autotest_shot_views = Array(a.substr(13).split(","))
		elif a.begins_with("--kill-player="):
			autotest_kill_player = float(a.substr(14))
		elif a == "--fuzz":
			autotest_fuzz = true
			autotest_player_ai = false
		elif a.begins_with("--seed="):
			autotest_seed = int(a.substr(7))
		elif a.begins_with("--restarts="):
			autotest_restarts = int(a.substr(11))
		elif a == "--battle":
			start_now = true
		elif a == "--menu-shot":
			autotest_menu_shot = true
		elif a == "--player-manual":
			autotest_player_ai = false
		elif a == "--observer":
			observer = true
		elif a == "--observer-wide":
			observer = true
			observer_wide = true
		elif a.begins_with("--enemy-faction="):
			enemy_faction = a.substr(16).to_upper()
		elif a.begins_with("--factions="):
			var fp := a.substr(11).to_upper().split(",")
			if fp.size() >= 2:
				forced_factions = [fp[0], fp[1]]
		elif a == "--brawl":
			brawl = true
		elif a == "--tutorial":
			tutorial = true
			observer = false
			selected_class = "corvette"
			squadrons = 1
		elif a.begins_with("--templates="):
			# --templates=M,U: the squadron template each fleet starts with (testing)
			var parts := a.substr(12).split(",")
			squadron_start = [int(parts[0]), int(parts[1]) if parts.size() > 1 else -1]
		elif a.begins_with("--squadrons="):
			squadrons = clampi(int(a.substr(12)), 1, MAX_SQUADRONS)
	if autotest or tutorial or start_now:
		call_deferred("start_battle")
	if autotest:
		# Watchdog: never leave a broken test run hanging.
		get_tree().create_timer(1800.0, true, false, true).timeout.connect(func():
			printerr("[autotest] watchdog timeout")
			get_tree().quit(1))


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("fullscreen"):
		Settings.toggle_fullscreen()


func default_enemy_for(fac: String) -> String:
	match fac:
		ShipDefs.FACTION_MCRN:
			return ShipDefs.FACTION_UNN
		ShipDefs.FACTION_UNN:
			return ShipDefs.FACTION_MCRN
		ShipDefs.FACTION_LACONIA:
			return ShipDefs.FACTION_UNN
		ShipDefs.FACTION_JOVIAN:
			return ShipDefs.FACTION_MCRN
		ShipDefs.FACTION_CHORUS:
			return ShipDefs.FACTION_JOVIAN
		_:
			return ShipDefs.FACTION_UNN


var _curtain_layer: CanvasLayer = null
var _curtain_bg: ColorRect = null
var _curtain_label: Label = null
var _loading_battle := false


func start_battle() -> void:
	if _loading_battle:
		return
	get_tree().paused = false
	Engine.time_scale = 1.0
	if autotest or DisplayServer.get_name() == "headless" or Net.is_dedicated_server():
		get_tree().change_scene_to_file(BATTLE_SCENE)
		return
	_loading_battle = true
	_show_loading_curtain("DEPLOYING TO HIGH EARTH ORBIT // INITIALIZING CIC...")
	# Yield one frame so the curtain paints immediately on click instead of freezing on the menu button.
	get_tree().process_frame.connect(_finish_start_battle, CONNECT_ONE_SHOT)


func _finish_start_battle() -> void:
	_loading_battle = false
	get_tree().change_scene_to_file(BATTLE_SCENE)


func _show_loading_curtain(msg: String) -> void:
	if _curtain_layer == null:
		_curtain_layer = CanvasLayer.new()
		_curtain_layer.layer = 100
		_curtain_bg = ColorRect.new()
		_curtain_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_curtain_bg.color = Color(0.012, 0.016, 0.022, 1.0)
		_curtain_bg.mouse_filter = Control.MOUSE_FILTER_STOP
		_curtain_layer.add_child(_curtain_bg)
		var cc := CenterContainer.new()
		cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_curtain_bg.add_child(cc)
		_curtain_label = Label.new()
		_curtain_label.add_theme_font_size_override("font_size", 18)
		_curtain_label.add_theme_color_override("font_color", Color(0.86, 0.93, 1.0, 0.95))
		cc.add_child(_curtain_label)
		add_child(_curtain_layer)
	_curtain_label.text = msg
	_curtain_bg.modulate.a = 1.0
	_curtain_layer.visible = true


func hide_loading_curtain() -> void:
	if _curtain_layer != null:
		_curtain_layer.visible = false


func return_to_menu() -> void:
	_loading_battle = false
	hide_loading_curtain()
	tutorial = false
	brawl = false
	get_tree().paused = false
	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(MENU_SCENE)


func save_screenshot(name: String) -> void:
	if autotest_shots_dir == "":
		return
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(autotest_shots_dir)
	var path := autotest_shots_dir.path_join(name + ".png")
	var err := img.save_png(path)
	if err != OK:
		printerr("[shot] failed to save %s: %s" % [path, error_string(err)])
		return
	print("[shot] ", path)


# --- Input -----------------------------------------------------------------

func _setup_input() -> void:
	_key("thrust", KEY_W)
	_key("flip_burn", KEY_S)
	_key("strafe_left", KEY_A)
	_key("strafe_right", KEY_D)
	_key("strafe_up", KEY_R)
	_key("strafe_down", KEY_F)
	_key("roll_left", KEY_Q)
	_key("roll_right", KEY_E)
	_key("throttle_up", KEY_EQUAL)
	_key("throttle_up", KEY_SHIFT)
	_key("throttle_down", KEY_MINUS)
	_key("throttle_down", KEY_CTRL)
	_key("throttle_preset_1", KEY_1)
	_key("throttle_preset_2", KEY_2)
	_key("throttle_preset_3", KEY_3)
	_key("throttle_preset_4", KEY_4)
	_key("cruise_burn", KEY_QUOTELEFT)
	_key("cruise_burn", KEY_5)
	_key("evasive_jink", KEY_N)
	_mouse("cam_in", MOUSE_BUTTON_WHEEL_UP)
	_mouse("cam_out", MOUSE_BUTTON_WHEEL_DOWN)
	_key("cut_throttle", KEY_X)
	_mouse("fire_railgun", MOUSE_BUTTON_LEFT)
	_mouse("zoom", MOUSE_BUTTON_RIGHT)
	_key("launch_torpedo", KEY_SPACE)
	_key("torpedo_salvo", KEY_G)
	_key("torpedo_salvo_size", KEY_K)
	_key("cycle_target", KEY_T)
	_key("nearest_target", KEY_Y)
	_key("threat_target", KEY_I)
	_key("threat_target", KEY_BACKSPACE)
	_key("cycle_subsystem", KEY_U)
	_key("rail_mode", KEY_L)
	_key("select_weapon_rail", KEY_6)
	_key("select_weapon_torp", KEY_7)
	_key("select_weapon_pdc", KEY_8)
	_key("weapon_config", KEY_F3)
	_key("free_cursor", KEY_ALT)
	_mouse("aim_target", MOUSE_BUTTON_MIDDLE)
	_key("pdc_mode", KEY_V)
	_key("fire_pdc", KEY_Z)
	_key("pdc_vip", KEY_H)
	_key("juice", KEY_J)
	_key("brace_crew", KEY_B)
	_key("toggle_xray", KEY_TAB)
	_key("free_look", KEY_C)
	_key("pause", KEY_ESCAPE)
	_key("help", KEY_F1)
	_key("tactical", KEY_M)
	_key("fleet_autopilot", KEY_P)
	_key("observer_cam", KEY_O)
	_key("fullscreen", KEY_F11)
	_key("mp_squadrons", KEY_F4)
	_key("crew_view", KEY_F6)


func _key(action: String, keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	InputMap.action_add_event(action, ev)


func _mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
