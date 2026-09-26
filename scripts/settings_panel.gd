class_name SettingsPanel
extends GridContainer
## Settings controls shared by the main menu and the in-game pause menu. Every
## change applies immediately and is saved.

const ACCENT := Color(0.95, 0.72, 0.35)


func _ready() -> void:
	columns = 3
	add_theme_constant_override("h_separation", 16)
	add_theme_constant_override("v_separation", 10)
	_slider("Master volume", 0.0, 1.0, 0.05, Settings.master_volume,
		func(v): Settings.master_volume = v, func(v): return "%d%%" % roundi(v * 100.0))
	_slider("Mouse sensitivity", 0.25, 3.0, 0.05, Settings.mouse_sens,
		func(v): Settings.mouse_sens = v, func(v): return "%.2f×" % v)
	_toggle("Invert mouse Y", Settings.invert_y, func(on): Settings.invert_y = on)
	_toggle("Fullscreen (F11)", Settings.fullscreen, func(on): Settings.fullscreen = on)


func _label(text: String, color := Color(0.86, 0.9, 0.94)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", color)
	return l


func _commit() -> void:
	Settings.apply()
	Settings.save()


func _slider(title: String, lo: float, hi: float, step: float, value: float, set_fn: Callable, fmt: Callable) -> void:
	add_child(_label(title))
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(220, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(s)
	var readout := _label(fmt.call(value), ACCENT)
	readout.custom_minimum_size = Vector2(60, 0)
	add_child(readout)
	s.value_changed.connect(func(v: float):
		set_fn.call(v)
		readout.text = fmt.call(v)
		_commit())


func _toggle(title: String, on: bool, set_fn: Callable) -> void:
	add_child(_label(title))
	# A toggle button rather than a CheckBox so it picks up the host's button style.
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = on
	b.text = "ON" if on else "OFF"
	b.custom_minimum_size = Vector2(80, 0)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	add_child(b)
	add_child(Control.new())
	b.toggled.connect(func(v: bool):
		b.text = "ON" if v else "OFF"
		set_fn.call(v)
		_commit())
