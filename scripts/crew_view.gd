extends Control
## Live longitudinal cutaway in ship coordinates. Build only on demand for
## the ship the player is inspecting. The battle keeps running behind it.
const CUTAWAY := preload("res://scripts/ship_cutaway.gd")
const INK := Color("07111dfb")
const TEXT := Color("e4effa")
const MUTED := Color("97b3c9")
const CYAN := Color("61dfec")
const ALERT := Color("ff9862")

var _battle: Node
var _subject: Ship
var _viewport: SubViewport
var _cam: Camera3D
var _mesh: MeshInstance3D
var _exterior: MeshInstance3D
var _build: HullFracture
var _mask := 0
var _suits := {}
var _focus: CrewMember
var _listener: CrewMember
var _aboard := true
var _last_pressure := 1.0
var _last_step := -1
var _span := 2.65
var _angle := 0.28
const Deck := preload("res://scripts/crew_deck.gd")
var _deck: Deck
var _key: DirectionalLight3D
var _light: OmniLight3D
var _rim: OmniLight3D
var _cabin: Sky
var _space: Sky
var _lens: CameraAttributesPractical
var _frame: Rect2


func _ready() -> void:
	_battle = get_parent().battle
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	set_process(false)


## Include launches that occurred while the camera was closed. Slot numbers
## are local to a hull, so match the ship itself even on identical classes.
static func tracked_crew(ship: Ship, adrift: Dictionary) -> Array[CrewMember]:
	var people := ship.crew.duplicate()
	for body: CrewDrift in adrift.values():
		if body.source_ship_id == ship.get_instance_id():
			people.append(body.member)
	return people


func _open() -> void:
	_subject = _battle.player if Net.is_client() else _battle.controller.view_ship()
	if not is_instance_valid(_subject):
		return
	var people := tracked_crew(_subject, _battle.effects.adrift)
	if people.is_empty():
		_battle.hud.flash("No crew aboard")
		return
	_focus = people[0]
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_2X if OS.has_feature("web") else Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_viewport)
	_cam = Camera3D.new()
	_viewport.add_child(_cam)
	_cam.environment = Environment.new()
	var env := _cam.environment
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("040911")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("9fb4cc")
	env.ambient_light_energy = 0.25
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.14
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.glow_enabled = true
	env.glow_intensity = 0.42
	env.glow_hdr_threshold = 1.45
	env.ssao_enabled = RenderingServer.get_current_rendering_method() == "forward_plus"
	env.ssao_radius = 0.49
	env.ssao_intensity = 3.3
	env.ssao_light_affect = 0.64
	_lens = CameraAttributesPractical.new()
	_lens.dof_blur_amount = 0.0
	_cam.attributes = _lens
	var key := DirectionalLight3D.new()
	key.basis = Basis.looking_at(Vector3(-0.56, 0.47, 0.89), Vector3.FORWARD)
	key.light_energy = 1.48
	key.light_color = Color("ffedd8")
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 35
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_key = key
	_viewport.add_child(key)
	var uniform: Array = CrewRig.UNIFORMS.get(_subject.faction, CrewRig.UNIFORMS.UNN)
	_deck = Deck.new(uniform[2])
	_viewport.add_child(_deck)
	_light = OmniLight3D.new()
	_light.omni_range = 5.0
	_light.light_energy = 1.6
	_viewport.add_child(_light)
	_rim = OmniLight3D.new()
	_rim.omni_range = 3.6
	_rim.light_energy = 3.2
	_rim.light_color = Color("a6d5ff")
	_viewport.add_child(_rim)
	_mesh = MeshInstance3D.new()
	_viewport.add_child(_mesh)
	_exterior = MeshInstance3D.new()
	_viewport.add_child(_exterior)
	_space = _battle.get_viewport().find_world_3d().environment.sky
	_cabin = Sky.new()
	_cabin.radiance_size = Sky.RADIANCE_SIZE_256
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/cabin_radiance.gdshader")
	_cabin.sky_material = material
	for c in people:
		var rig := CrewRig.new(c.base_role, c.slot, _subject.faction)
		_viewport.add_child(rig)
		_suits[c] = rig
	_mask = 0
	_span = 2.65
	_angle = 0.28
	show()
	set_process(true)


func _close() -> void:
	hide()
	set_process(false)
	_battle.sfx.set_crew_listener(false)
	_listener = null
	_last_step = -1
	_suits.clear()
	_build = null
	_focus = null
	_subject = null
	_viewport.queue_free()
	_cabin = null
	_space = null
	_lens = null


func _input(ev: InputEvent) -> void:
	if get_tree().paused or _battle.ended:
		return
	if ev.is_action_pressed("crew_view"):
		if visible:
			_close()
		elif not _battle.hud.show_help and not _battle.hud.show_tactical and not _battle.hud.show_xray:
			_open()
		get_viewport().set_input_as_handled()
		return
	if not visible:
		return
	if ev.is_action_pressed("pause") or ev.is_action_pressed("tactical") or ev.is_action_pressed("toggle_xray") or ev.is_action_pressed("help"):
		_close()
		if ev.is_action_pressed("pause"):
			get_viewport().set_input_as_handled()
		return
	if ev.is_action_pressed("cam_in") or ev.is_action_pressed("cam_out"):
		_span = clampf(_span * (0.8 if ev.is_action_pressed("cam_in") else 1.25), 0.74, _subject.length * 1.35)
	elif ev is InputEventKey and ev.pressed and ev.keycode in [KEY_LEFT, KEY_RIGHT]:
		var roster := _roster()
		if not roster.is_empty():
			_focus = roster[posmod(roster.find(_focus) + (1 if ev.keycode == KEY_RIGHT else -1), roster.size())]
	elif ev is InputEventMouseMotion:
		_angle = clampf(_angle + ev.relative.x * 0.0035, -0.81, 0.81)
	else:
		return
	get_viewport().set_input_as_handled()


func _roster() -> Array:
	var roster := []
	for c in _suits:
		if _subject.crew.has(c) or _battle.effects.adrift.has(c):
			roster.append(c)
	return roster


func _process(dt: float) -> void:
	if not is_instance_valid(_subject) or _battle.ended or _battle.hud.menus.is_any_open():
		_close()
		return
	var roster := _roster()
	if roster.is_empty():
		_close()
		return
	if not roster.has(_focus):
		_focus = roster[0]
	if _mask != _subject.structure.attached:
		_mask = _subject.structure.attached
		_build = CUTAWAY.new(_subject.def, ShipBuilder.get_geometry(_subject.def), _mask)
		_mesh.visible = false
	if _build != null and _build.run(4700):
		var geo := ShipBuilder.get_geometry(_subject.def)
		var mesh := ArrayMesh.new()
		var livery: String = _subject.def.livery
		ShipBuilder._set_surfaces(mesh, livery, ShipBuilder._merged(geo.sec_surf, livery, _mask, _build.result))
		_mesh.mesh = mesh
		_mesh.visible = true
		_build = null
	var outside: bool = _battle.effects.adrift.has(_focus)
	var pressure: float = 0.0 if outside else _subject.crew_sys.section_pressure[_focus.section_idx]
	var effort := clampf(0.17 * _subject.g_load + (1.0 - pressure) * 0.53 + (1.0 - _focus.oxygen), 0.0, 1.0)
	_battle.sfx.set_crew_listener(true, outside, pressure, effort, not _focus.dead())
	if _listener == _focus and _aboard and (outside or _last_pressure - pressure > 0.21):
		_battle.sfx.play("frame_shock", -1.0 if outside else -4.0)
	_aboard = not outside
	_last_pressure = pressure
	var close := not outside and _span < 4.0
	var delta := _focus.waypoint() - _focus.pos
	var climbing := _focus.task in ["transit","brace"] and not _focus.buckled and absf(delta.z) > 0.02 and Vector2(delta.x,delta.y).length() < 0.02
	_deck.visible = close
	_key.visible = not close
	for c: CrewMember in _suits:
		var rig: CrewRig = _suits[c]
		rig.visible = roster.has(c)
		if close and c != _focus:
			# The near bay ends at the adjacent decks and the cut plane.
			var offset := c.pos - _focus.pos
			rig.visible = rig.visible and not climbing and not c.buckled and not _battle.effects.adrift.has(c) and absf(offset.z) < 0.43 and offset.x <= 0.55 and offset.x > -1.32 and absf(offset.y) < 4.0
		rig.set_closeup(rig.visible and c == _focus and _span < 3.8)
		if not rig.visible:
			# Next time this sailor enters the bay, start at their live
			# position without blending from a different deck.
			rig._last_pos = Vector3.INF
			continue
		var body: CrewDrift = _battle.effects.adrift.get(c)
		if body != null:
			rig.transform = _subject.global_transform.affine_inverse() * body.global_transform
			rig.pose(body.age, "adrift" if c.capable() else "down", false)
		else:
			rig.aboard(c.pos, c.waypoint(), c.task if c.capable() else "down", c.buckled,
				_subject.g_load, _battle.time, dt, not close)
	var person: CrewRig = _suits[_focus]
	var step := floori(person._phase / PI)
	if _listener == _focus and step != _last_step and not climbing and not outside \
			and _focus.task in ["transit", "brace"] and not _focus.buckled and _subject.g_load > 0.35:
		_battle.sfx.play("boot", -1.2 if step % 2 else 0.0, 0.91 if step % 2 else 1.03)
	_last_step = step
	_listener = _focus
	var portrait := 1.0 - smoothstep(0.78, 2.15, _span)
	var focus := person.position + person.basis.y * (0.685 * portrait)
	_mesh.visible = not outside and not close and _build == null
	_exterior.visible = outside
	var env := _cam.environment
	var dist := 0.0
	if outside:
		_exterior.mesh = _subject.hull_mesh.mesh
		env.background_mode = Environment.BG_SKY
		env.sky = _space
		env.sky_rotation = _subject.global_basis.inverse().get_euler()
		var flight: CrewDrift = _battle.effects.adrift[_focus]
		var normal := _subject.global_basis.inverse() * flight.outward()
		var axis := Vector3.UP if absf(normal.y) < 0.9 else Vector3.BACK
		var dir := normal.rotated(axis, clampf(1.12 + _angle, 0.3, 1.51))
		dist = _span * 1.18
		_cam.set_perspective(48.0, 0.04, _subject.length * 6.0 + 300.0)
		_cam.look_at_from_position(focus + dir * dist, focus, axis)
	else:
		env.background_mode = Environment.BG_COLOR
		env.sky = _cabin
		env.sky_rotation = Vector3.ZERO
		var dir := Vector3(cos(_angle), 0.06, sin(_angle)).normalized()
		if close:
			_deck.station(person.position, _focus.buckled, _subject.crew_sys.section_pressure[_focus.section_idx], climbing)
			var azimuth := _angle + (0.08 if _focus.buckled else 0.0)
			var elevation := lerpf(0.57, 0.91, portrait) if _focus.buckled else 0.078
			dir = Vector3(cos(azimuth), sin(azimuth), -elevation).normalized()
			if _focus.buckled:
				focus += Vector3.FORWARD * lerpf(0.10, 0.016, portrait)
			else:
				focus += Vector3.FORWARD * 0.052
		# A long lens at deck scale gives depth without bending the room
		# layout. Pull back toward an elevation for a whole-ship view.
		var fov := lerpf(34.0, 12.0, smoothstep(5.0, 22.0, _span))
		if close:
			fov = lerpf(34.0, 54.0, smoothstep(0.92, 3.6, _span))
		dist = 0.5 * _span / tan(deg_to_rad(fov * 0.5))
		_cam.set_perspective(fov, maxf(0.035, dist * 0.005), dist + _subject.length * 2.0 + 40.0)
		_cam.look_at_from_position(focus + dir * dist, focus, Vector3.FORWARD)
	_lens.dof_blur_far_enabled = env.ssao_enabled and _span < 4.5
	if _lens.dof_blur_far_enabled:
		_lens.dof_blur_far_distance = dist + 0.51
		_lens.dof_blur_far_transition = 2.1
		_lens.dof_blur_amount = 0.10 * (1.0 - smoothstep(1.4, 4.5, _span))
	_light.position = focus + Vector3(1.25, 0.95, -0.37)
	_light.light_color = Color("87caff") if outside or not _focus.in_vacuum else Color("ff6d46")
	_rim.visible = not outside
	_rim.position = focus + Vector3(-0.64, -0.93, -0.74)
	_light.shadow_enabled = close
	_light.light_energy = 1.6
	_rim.light_energy = 3.2
	if close:
		_light.shadow_bias = 0.028
		_light.shadow_normal_bias = 0.53
		_light.position = person.position + Vector3(1.04, -1.12, -1.57)
		_light.light_energy = 6.6
		_light.light_color = Color("ff6541") if _focus.in_vacuum else Color("ffe5c5")
		_rim.position = person.position + Vector3(-1.22, 0.81, -1.41)
		_rim.light_energy = 8.4
		_rim.light_color = Color("89caff")
	_frame = Rect2(36, 88, size.x - 72, size.y - 163)
	_viewport.size = Vector2i(_frame.size)
	queue_redraw()


func _draw() -> void:
	if not visible or _focus == null or _frame.size.x <= 0:
		return
	var font := ThemeDB.fallback_font
	var safe := 38.0
	var inner := size.x - safe * 2
	var at := Vector2(safe, 65.0)
	var roster := _roster()
	var outside: bool = _battle.effects.adrift.has(_focus)
	var section := "OVERBOARD" if outside else _subject.crew_sys.section_name(_focus.section_idx).to_upper()
	var pressure := 0.0 if outside else _subject.crew_sys.section_pressure[_focus.section_idx]
	var color := ALERT if outside or pressure < 0.4 else CYAN
	draw_rect(Rect2(Vector2.ZERO, size), INK)
	draw_texture_rect(_viewport.get_texture(), _frame, false)
	draw_rect(_frame, Color(color, 0.48), false, 1.5)
	draw_string(font, at - Vector2(0, 34), "CREW   /   %s     ·     %02d / %02d" % [_subject.ship_name.to_upper(), roster.find(_focus) + 1, roster.size()], HORIZONTAL_ALIGNMENT_LEFT, inner, 14, CYAN)
	draw_string(font, at, "%s    /    %s" % [_focus.title().to_upper(), _focus.task_label], HORIZONTAL_ALIGNMENT_LEFT, inner * 0.6, 22, TEXT)
	draw_string(font, at - Vector2(0, 34), "%s    ·    %.2f ATM" % [section, pressure], HORIZONTAL_ALIGNMENT_RIGHT, inner, 15, color)
	draw_string(font, at, "%s    ·    O₂ %d%%    ·    SUIT %d%%" % [_focus.status_text(), roundi(_focus.oxygen * 100), roundi(_focus.suit_integrity * 100)], HORIZONTAL_ALIGNMENT_RIGHT, inner, 17, TEXT)
	var footer := Vector2(safe, size.y - 31)
	draw_string(font, footer, "←  →   Crew      /      Wheel   Zoom      /      Mouse   Orbit      /      F6   Return", HORIZONTAL_ALIGNMENT_LEFT, inner, 15, MUTED)
	var state := "OPENING SECTION" if _build != null and _span >= 4.0 and not outside else ("FREE DRIFT" if outside else ("RESTRAINED" if _focus.buckled else "UNRESTRAINED"))
	draw_string(font, footer, state, HORIZONTAL_ALIGNMENT_RIGHT, inner, 15, color)
