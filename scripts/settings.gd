class_name Settings
extends RefCounted
## Player preferences, persisted to user://settings.cfg. Autotest runs clear
## `persist` so they use the defaults and never touch the file.

const PATH := "user://settings.cfg"

static var persist := true

static var master_volume := 0.8   # linear 0..1
static var mouse_sens := 1.0      # multiplier on PlayerController.mouse_sens
static var invert_y := false
static var fullscreen := false
static var relay_url := ""        # optional WebSocket relay URL for cross-play hosting/joining


static func load_and_apply() -> void:
	if persist:
		var cf := ConfigFile.new()
		if cf.load(PATH) == OK:
			master_volume = clampf(cf.get_value("audio", "master_volume", master_volume), 0.0, 1.0)
			mouse_sens = clampf(cf.get_value("input", "mouse_sens", mouse_sens), 0.1, 5.0)
			invert_y = cf.get_value("input", "invert_y", invert_y)
			relay_url = String(cf.get_value("net", "relay_url", relay_url)).strip_edges()
			if not OS.has_feature("web"):
				fullscreen = cf.get_value("video", "fullscreen", fullscreen)
	apply()


static func save() -> void:
	if not persist:
		return
	var cf := ConfigFile.new()
	cf.set_value("audio", "master_volume", master_volume)
	cf.set_value("input", "mouse_sens", mouse_sens)
	cf.set_value("input", "invert_y", invert_y)
	cf.set_value("video", "fullscreen", fullscreen)
	cf.set_value("net", "relay_url", relay_url)
	cf.save(PATH)


static func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))
	AudioServer.set_bus_mute(0, master_volume <= 0.001)
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	var mode := DisplayServer.window_get_mode()
	var is_fs := mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if is_fs != fullscreen:
		DisplayServer.window_set_mode(want)


static func toggle_fullscreen() -> void:
	fullscreen = not fullscreen
	apply()
	save()
