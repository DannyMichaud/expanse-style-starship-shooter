class_name SettingsPanel
extends GridContainer
## Settings controls shared by the main menu and the in-game pause menu. Every
## change applies immediately and is saved.

const ACCENT := Color(0.95, 0.72, 0.35)

var _refreshers: Array[Callable] = []   # re-read Settings into the controls


func _ready() -> void:
	columns = 3
	add_theme_constant_override("h_separation", 16)
	add_theme_constant_override("v_separation", 10)
	_slider("Master volume", 0.0, 1.0, 0.05, func(): return Settings.master_volume,
		func(v): Settings.master_volume = v, func(v): return "%d%%" % roundi(v * 100.0))
	_slider("Mouse sensitivity", 0.25, 3.0, 0.05, func(): return Settings.mouse_sens,
		func(v): Settings.mouse_sens = v, func(v): return "%.2f×" % v)
	_toggle("Invert mouse Y", func(): return Settings.invert_y, func(on): Settings.invert_y = on)
	_toggle("Fullscreen" if OS.has_feature("web") else "Fullscreen (F11)", func():
		if OS.has_feature("web"):
			var m := DisplayServer.window_get_mode()
			Settings.fullscreen = (m == DisplayServer.WINDOW_MODE_FULLSCREEN or m == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		return Settings.fullscreen, func(on): Settings.fullscreen = on)
	# F11 toggles fullscreen behind the panel's back.
	visibility_changed.connect(_refresh)


func _input(ev: InputEvent) -> void:
	if ev.is_action_pressed("fullscreen"):
		_refresh.call_deferred()


func _refresh() -> void:
	for r in _refreshers:
		r.call()


func _label(text: String, color := Color(0.86, 0.9, 0.94)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", color)
	return l


func _commit() -> void:
	Settings.apply()
	Settings.save()


func _slider(title: String, lo: float, hi: float, step: float, get_fn: Callable, set_fn: Callable, fmt: Callable) -> void:
	add_child(_label(title))
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = get_fn.call()
	s.custom_minimum_size = Vector2(220, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(s)
	var readout := _label(fmt.call(s.value), ACCENT)
	readout.custom_minimum_size = Vector2(60, 0)
	add_child(readout)
	s.value_changed.connect(func(v: float):
		set_fn.call(v)
		readout.text = fmt.call(v)
		_commit())
	_refreshers.append(func():
		s.set_value_no_signal(get_fn.call())
		readout.text = fmt.call(s.value))


func _toggle(title: String, get_fn: Callable, set_fn: Callable) -> void:
	add_child(_label(title))
	var on: bool = get_fn.call()
	# A toggle button rather than a CheckBox so it picks up the host's button style.
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = on
	b.text = "ON" if on else "OFF"
	b.custom_minimum_size = Vector2(96, 36)
	b.add_theme_font_size_override("font_size", 14)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	add_child(b)
	add_child(Control.new())
	b.toggled.connect(func(v: bool):
		b.text = "ON" if v else "OFF"
		set_fn.call(v)
		_commit())
	_refreshers.append(func():
		var cur: bool = get_fn.call()
		b.set_pressed_no_signal(cur)
		b.text = "ON" if cur else "OFF")
