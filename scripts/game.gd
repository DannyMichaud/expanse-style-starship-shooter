extends Node
## Global game state, scene flow and input map setup (autoload "Game").

const MENU_SCENE := "res://scenes/main_menu.tscn"
const BATTLE_SCENE := "res://scenes/battle.tscn"

var selected_class: String = "corvette"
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
var _fuzz_timer := 0.0
var _fuzz_held: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_input()
	_parse_args()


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
		elif a == "--fuzz":
			autotest_fuzz = true
			autotest_player_ai = false
		elif a.begins_with("--seed="):
			autotest_seed = int(a.substr(7))
		elif a.begins_with("--restarts="):
			autotest_restarts = int(a.substr(11))
		elif a == "--menu-shot":
			autotest_menu_shot = true
		elif a == "--player-manual":
			autotest_player_ai = false
	if autotest:
		call_deferred("start_battle")
		# Watchdog: never leave a broken test run hanging.
		get_tree().create_timer(1800.0, true, false, true).timeout.connect(func():
			printerr("[autotest] watchdog timeout")
			get_tree().quit(1))


func _process(dt: float) -> void:
	if autotest_fuzz:
		_fuzz_step(dt)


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
		"roll_right", "throttle_up", "throttle_down", "cut_throttle", "fire_railgun", "zoom", "launch_torpedo",
		"cycle_target", "nearest_target", "aim_target", "pdc_mode", "juice", "toggle_xray", "free_look", "pause",
		"help", "tactical", "fleet_autopilot", "cam_in", "cam_out"]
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


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("fullscreen"):
		var fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fs else DisplayServer.WINDOW_MODE_FULLSCREEN)


func start_battle() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().change_scene_to_file(BATTLE_SCENE)


func return_to_menu() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(MENU_SCENE)


func save_screenshot(name: String) -> void:
	if autotest_shots_dir == "":
		return
	var img := get_viewport().get_texture().get_image()
	var path := autotest_shots_dir.path_join(name + ".png")
	img.save_png(path)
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
	_mouse("cam_in", MOUSE_BUTTON_WHEEL_UP)
	_mouse("cam_out", MOUSE_BUTTON_WHEEL_DOWN)
	_key("cut_throttle", KEY_X)
	_mouse("fire_railgun", MOUSE_BUTTON_LEFT)
	_mouse("zoom", MOUSE_BUTTON_RIGHT)
	_key("launch_torpedo", KEY_SPACE)
	_key("cycle_target", KEY_T)
	_key("nearest_target", KEY_Y)
	_mouse("aim_target", MOUSE_BUTTON_MIDDLE)
	_key("pdc_mode", KEY_V)
	_key("juice", KEY_J)
	_key("toggle_xray", KEY_TAB)
	_key("free_look", KEY_C)
	_key("pause", KEY_ESCAPE)
	_key("help", KEY_F1)
	_key("tactical", KEY_M)
	_key("fleet_autopilot", KEY_P)
	_key("fullscreen", KEY_F11)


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
