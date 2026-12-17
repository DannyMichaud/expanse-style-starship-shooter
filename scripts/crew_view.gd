extends Control
## Live longitudinal cutaway in ship coordinates. Build only on demand for
## the ship the player is inspecting. The battle keeps running behind it.
const CUTAWAY := preload("res://scripts/ship_cutaway.gd")
const INK := Color("07111d")
const TEXT := Color("e4effa")
const MUTED := Color("97b3c9")
const CYAN := Color("61dfec")
const ALERT := Color("ff9862")

const SPILL_LAYER := 20
const BRIDGE_TIME := 0.206
const WORK_PAN_LIMIT := 0.49 # radians per second
const MAX_LENS_RISE := 0.94 # metres above the standing belt
const KEY_MOUNT := Vector3(1.04, -1.12, -1.57)
const RIM_MOUNT := Vector3(-1.22, 0.81, -1.41)

var _battle: Node
var _subject: Ship
var _viewport: SubViewport
var _cam: Camera3D
var _mesh: MeshInstance3D
var _eva: SubViewport
var _flight_cam: Camera3D
var _contact: MeshInstance3D
var _bridge_active := false
var _matched := false
var _panel := false
var _spray: TextureRect
var _matte: SubViewport
var _matte_cam: Camera3D
var _tracked_body: CrewDrift
var _drifter: CrewDrift
var _spill: OmniLight3D
var _bounce: OmniLight3D
var _focus_distance := 0.0
var _orbit_sign := 1.0
var _build: HullFracture
var _mask := 0
var _chunk_ver := -1
var _suits := {}
var _focus: CrewMember
var _listener: CrewMember
var _aboard := true
var _last_pressure := 1.0
var _last_step := -1
var _last_stroke := NAN
var _last_contact := ""
var _span := 2.65
var _zoom_goal := 0.0
var _angle := 0.28
var _work_orbit := Vector2.ZERO
var _pan_rate := Vector2.ZERO
var _work_aim := Vector3.ZERO
var _rest_time := 0.0
var _pair_offset := 0.0
var _work_weight := 1.0
var _turn_weight := 1.0
var _walk_lead := 0.0
var _socket_drop := 0.0
var _push := 0.0
const Deck := preload("res://scripts/crew_deck.gd")
var _deck: Deck
var _key: DirectionalLight3D
var _light: OmniLight3D
var _rim: OmniLight3D
var _cabin: Sky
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


func _view_pixels() -> Vector2i:
	# Frame coordinates follow the logical UI. Resolve fine helmet and glove details
	# when the browser scales that UI up on a high-resolution display.
	var scale := clampf(get_screen_transform().get_scale().x * 2.0, 1.0, 1.5) if OS.has_feature("web") else 1.0
	return Vector2i(_frame.size * scale)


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
	_viewport.msaa_3d = Viewport.MSAA_4X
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
	_rim.shadow_bias = 0.028
	_rim.shadow_normal_bias = 0.47
	_rim.shadow_blur = 1.7
	_viewport.add_child(_rim)
	_mesh = MeshInstance3D.new()
	_viewport.add_child(_mesh)
	_cabin = Sky.new()
	_cabin.radiance_size = Sky.RADIANCE_SIZE_256
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/cabin_radiance.gdshader")
	material.set_shader_parameter(&"room", preload("res://assets/finishes/deck_radiance.jpg"))
	_cabin.sky_material = material
	for c in people:
		var rig := CrewRig.new(c.base_role, c.slot, _subject.faction)
		_viewport.add_child(rig)
		_suits[c] = rig
	_mask = 0
	# The Web player often occupies a small iframe. Open one wheel step
	# closer to the grips and the visor when the subject is seated.
	_span = 2.12 if OS.has_feature("web") and _focus.buckled else 2.65
	_zoom_goal = 0.0
	_angle = 0.28
	show()
	set_process(true)


func _close() -> void:
	hide()
	set_process(false)
	_battle.sfx.set_crew_listener(false)
	_listener = null
	_last_step = -1
	_last_stroke = NAN
	_last_contact = ""
	_suits.clear()
	_build = null
	_focus = null
	_subject = null
	_untrack()
	_viewport.queue_free()
	_contact = null
	_cabin = null
	_drifter = null
	if _eva != null:
		_spray.queue_free()
		_spray = null
		_matte.queue_free()
		_matte = null
		_matte_cam = null
		_eva.queue_free()
		_eva = null
		_flight_cam = null
	_lens = null
	_spill = null
	_bounce = null
	_focus_distance = 0.0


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
		var start := _zoom_goal if _zoom_goal > 0.0 else _span
		_zoom_goal = clampf(start * (0.8 if ev.is_action_pressed("cam_in") else 1.25), 0.74, _subject.length * 1.35)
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


func _untrack() -> void:
	_bridge_active = false
	# Unpair the lights before changing layers. Removing both on the same
	# frame while lit can leave the renderer pointing at freed geometry.
	if _eva != null:
		_spray.hide()
		_matte.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_spill.hide()
		_bounce.hide()
	if is_instance_valid(_tracked_body):
		_spill_layers(_tracked_body, false)
		if is_instance_valid(_tracked_body._rig):
			_tracked_body._rig.chest_lift = NAN
		_tracked_body.follow(false)
	_tracked_body = null


# The EVA viewport shares its world with the battle. Reserve one additive
# light mask on the followed suit only, including its close-up attachments.
func _spill_layers(body: CrewDrift, on: bool) -> void:
	var rig := body._rig
	if not is_instance_valid(rig):
		return
	rig.set_layer_mask_value(SPILL_LAYER, on)
	for part in rig.get_children():
		if part is VisualInstance3D:
			part.set_layer_mask_value(SPILL_LAYER, on)


func _spill_light() -> OmniLight3D:
	var lamp := OmniLight3D.new()
	lamp.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	lamp.light_cull_mask = 1 << (SPILL_LAYER - 1)
	lamp.omni_range = 9.8
	_eva.add_child(lamp)
	return lamp


func _light_opening(body: CrewDrift, pose: Transform3D) -> void:
	# Measure separation from the coasting jamb, not distance travelled
	# in the battle frame. Hold the lights at the opening as the suit spins.
	var offset := (body.velocity - body._coast) * maxf(0.0, body.seconds_clear())
	var gain := (1.0 - smoothstep(3.5, 5.0, _span)) * (1.0 - smoothstep(6.9, 10.4, offset.length()))
	_spill.visible = gain > 0.001
	_bounce.visible = _spill.visible
	if body._rig == null:
		return
	var lit := _spill.visible and body._rig._close
	if body._rig.get_layer_mask_value(SPILL_LAYER) != lit:
		_spill_layers(body, lit)
	if not lit:
		return
	var opening := pose.origin - offset
	_spill.position = opening + body._rotation * KEY_MOUNT
	# Point lights already attenuate over distance. A second falloff
	# here used to extinguish the warm spill almost at the sill.
	_spill.light_energy = 5.1 * gain
	_bounce.position = opening + body._rotation * RIM_MOUNT
	_bounce.light_energy = 7.6 * gain


## Space uses the live battle world. The actual departing suit, debris,
## illumination, torn plating and other ships must all share one timeline.
func _follow(target: CrewDrift, portrait: float, crossing: bool) -> void:
	# Prepare the exterior rig on a physics tick while the interior lens
	# still sees the suit. Otherwise the first frame in space uses fleet LOD.
	if target != _tracked_body:
		_untrack()
		_tracked_body = target
		if target != null:
			target.follow(true)
	if crossing:
		_bridge_active = true
	var body := target if not crossing else null
	if body != null and _drifter != body:
		# Start on the sunlit side of the departure path, then keep the
		# choice stable when the ship turns or breaks up.
		var out := body.outward()
		var axis := body.deck_up()
		_orbit_sign = 1.0 if axis.cross(out).dot(_battle.SUN_DIR) >= 0 else -1.0
		# Sides facing the deck camera can share its shoulder angle.
		# Looking back through the hull would lose the suit in the armor.
		var shoulder := body._rotation * _through_opening(body, _deck_direction(false, portrait))
		_matched = _span < 4.0 and axis == -body._rotation.z and shoulder.dot(out) > 0.04
		var vent := _deck._breach
		_panel = _bridge_active and _matched and vent != null and vent.visible and vent._lining.visible
	_drifter = body
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED if body != null else SubViewport.UPDATE_ALWAYS
	if body == null:
		if _eva != null:
			_spill.hide()
			_bounce.hide()
			_eva.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	if _eva == null:
		_eva = SubViewport.new()
		_eva.world_3d = _battle.get_viewport().find_world_3d()
		_eva.msaa_3d = _viewport.msaa_3d
		# Smooth subpixel highlights on the moving suit in addition to
		# the MSAA coverage along its silhouette.
		if RenderingServer.get_current_rendering_method() == "forward_plus":
			_eva.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		add_child(_eva)
		_flight_cam = Camera3D.new()
		_flight_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_flight_cam.attributes = _lens
		_eva.add_child(_flight_cam)
		# Resolve contact shadows between the pack, sleeves and webbing.
		# The shared battle environment samples several metres of hull.
		var orbit := _eva.world_3d.environment
		if orbit != null and orbit.ssao_enabled:
			var suit_light := orbit.duplicate() as Environment
			suit_light.ssao_radius = 0.22
			suit_light.ssao_intensity = 3.8
			suit_light.ssil_radius = 0.52
			_flight_cam.environment = suit_light
		_spill = _spill_light()
		_spill.shadow_caster_mask = _spill.light_cull_mask
		_spill.shadow_enabled = true
		_spill.shadow_bias = 0.028
		_spill.shadow_normal_bias = 0.53
		_spill.light_color = Color("ff724e")
		_bounce = _spill_light()
		_bounce.light_color = Color("89caff")
		# Move the scenery off the first layer in the private deck world.
		# The normal camera sees both layers. The half-size alpha pass
		# sees just the wearer, keeping the dense cloud behind the suit.
		_matte = SubViewport.new()
		_matte.world_3d = _viewport.find_world_3d()
		_matte.transparent_bg = true
		_matte.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
		add_child(_matte)
		_matte_cam = Camera3D.new()
		_matte_cam.cull_mask = 1
		_matte_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_matte_cam.environment = Environment.new()
		_matte.add_child(_matte_cam)
		_spray = TextureRect.new()
		_spray.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_spray.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_spray.texture = _viewport.get_texture()
		var mist := ShaderMaterial.new()
		mist.shader = preload("res://shaders/crew_spray.gdshader")
		mist.set_shader_parameter(&"outside", _eva.get_texture())
		mist.set_shader_parameter(&"wearer", _matte.get_texture())
		_spray.material = mist
		_spray.hide()
		add_child(_spray)
	_eva.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_eva.size = _view_pixels()
	var normal := body.outward()
	var up := body.deck_up()
	var clear := maxf(body.seconds_clear(), 0.0)
	var dir := _flight_direction(body, clear, portrait)
	var pose := body.get_global_transform_interpolated()
	_light_opening(body, pose)
	preload("res://scripts/cabin_breach.gd").coast(body, pose, _panel)
	var suit := pose * body._rig.transform if is_instance_valid(body._rig) else pose
	var focus := pose.origin.lerp(suit * (Vector3.UP * 0.685), portrait)
	focus += _release_offset(body, suit.basis.y, portrait)
	# Once the lens has moved to the side, leave space ahead of the
	# drifter. A short pan catches up as the initial burst subsides.
	var lead := smoothstep(0.16, 1.59, clear) * (1.0 - 0.67 * smoothstep(2.24, 5.48, clear))
	var wide := smoothstep(1.68, 3.28, _span)
	focus += normal.slide(dir) * (lead * minf(_span * (0.27 + 0.18 * wide), 1.53))
	# Keep the opening in shot as the wearer coasts past. Leave a
	# little transverse motion instead of matching the belt exactly.
	var pass_by := smoothstep(2.42, 6.13, clear)
	var travel := minf(_span * (0.24 + 0.095 * wide), 1.22) * (1.0 - portrait)
	# Let the suit cross back into the frame as the lens falls behind.
	# This is a single correction following the roll, with no idle sway.
	var settle := smoothstep(5.61, 10.86, clear)
	var across := up.cross(dir).normalized()
	focus += across * (_orbit_sign * (pass_by - 0.68 * settle) * travel)
	focus += up * (travel * (0.13 * smoothstep(0.97, 2.47, clear) - 0.31 * pass_by + 0.29 * settle))
	# After the debris has passed, tighten a full-length view on the
	# wearer. Leave manual close-ups and fleet-scale views unchanged.
	var follow := smoothstep(0.92, 3.4, clear) * smoothstep(2.15, 3.3, _span)
	follow *= 1.0 - 0.82 * smoothstep(5.8, 12.6, clear)
	var fov := 48.0 - 6.0 * follow * (1.0 - smoothstep(3.6, 5.8, _span))
	var dist := _span * 1.18
	if _span < 4.0 and clear < 0.52:
		var match_weight := 1.0 - smoothstep(0.0, 0.52, clear)
		var deck_fov := _deck_fov()
		dist = lerpf(dist, 0.5 * _span / tan(deg_to_rad(deck_fov * 0.5)), match_weight)
		fov = lerpf(fov, deck_fov, match_weight)
		focus += up * (0.052 * match_weight)
	_flight_cam.set_perspective(fov, 0.035, _battle.camera.far)
	# The lens coasts off the deck vertical through the turn. Let it
	# recover after the pan without pinning the horizon to the helmet.
	var roll := smoothstep(0.62, 4.08, clear) - smoothstep(4.42, 10.52, clear)
	var bank := -0.073 * _orbit_sign * roll * (travel / 1.22)
	_flight_cam.look_at_from_position(focus + dir * dist, focus, up.rotated(dir, bank))
	if _bridge_active:
		_departure(body, pose, focus, dist)
	_spray.visible = _bridge_active
	_matte.render_target_update_mode = SubViewport.UPDATE_ALWAYS if _bridge_active and _matched else SubViewport.UPDATE_DISABLED


# On a tight portrait the shoulder lens can start outside the cutaway
# and look through solid plating. Steer into the actual exit while the
# subject is still inboard. Keep the same bearing through the lens match.
func _through_opening(body: CrewDrift, dir: Vector3) -> Vector3:
	var launch := body._rotation.transposed() * (body._exit - body._start).normalized()
	if launch.x < 0.77 or _span >= 2.65:
		return dir
	var pass_by := smoothstep(0.0, 0.70, body.age / body._duration)
	# Short transits and grazing views leave little room for a pan.
	pass_by *= smoothstep(0.08, 0.25, body._duration) * smoothstep(0.28, 0.65, launch.dot(dir))
	pass_by *= 1.0 - smoothstep(1.18, 2.65, _span)
	pass_by *= 1.0 - smoothstep(0.0, 0.72, body.seconds_clear())
	return dir.slerp(launch, pass_by * 0.83)


func _flight_direction(body: CrewDrift, clear: float, portrait: float) -> Vector3:
	var normal := body.outward()
	var up := body.deck_up()
	# Preserve the launch angle and ease into the first turn as the
	# suit clears the debris. Compress positive mouse travel near the
	# hull tangent so even the last few degrees remain controllable.
	var sweep := smoothstep(0.0, 4.06, clear)
	var tangent := 1.12 + (_angle * 0.48 if _angle > 0.0 else _angle)
	var turn := lerpf(0.065 + _angle, tangent, sweep)
	# With the sun behind the breach the first swing leaves a silhouette.
	# Wait until the whole camera orbit clears the local hull plane before
	# turning farther into the sunlight. Keep the player's orbit offset.
	var separation := (body.velocity - body._coast).length() * clear
	var sun: Vector3 = _battle.SUN_DIR
	var azimuth := atan2(absf(up.cross(normal).dot(sun)), normal.dot(sun))
	# Settle at a raking angle. Chasing the sun all the way around
	# the body would pan the planet across the frame during the roll.
	var arc := smoothstep(1.1, 7.66, clear) * smoothstep(1.25, 2.1, separation / _span)
	turn += clampf(azimuth - 1.12, 0.0, 1.24) * arc
	var dir := normal.rotated(up, _orbit_sign * turn)
	# Let sunlight rake across the suit. Keep the deck axis as the
	# horizon during the roll.
	var rise := up.dot(sun) * 0.30 * smoothstep(0.55, 3.94, clear)
	rise += 0.23 * smoothstep(2.38, 7.18, clear)
	dir = (dir + up * rise).normalized()
	if _matched and clear < 4.0:
		var shoulder := body._rotation * _through_opening(body, _deck_direction(false, portrait))
		# A breach near the edge of the deck view may need to swing
		# across the wearer. Give a larger change of side more time.
		var initial := normal.rotated(up, _orbit_sign * (0.065 + _angle))
		var duration := maxf(0.96, shoulder.angle_to(initial) * 1.25)
		dir = dir.slerp(shoulder, 1.0 - smoothstep(0.0, duration, clear))
	return dir


## The lens initially stays with the compartment as the wearer accelerates.
## Evaluate the same response in both views, in the launch frame, so losing
## the deck camera doesn't reset the move or introduce ship-speed jitter.
func _release_offset(body: CrewDrift, spine: Vector3, portrait: float) -> Vector3:
	var travel := body._exit - body._start
	var progress := clampf(body.age / body._duration, 0.0, 1.0)
	var clear := body.seconds_clear()
	var close := 1.0 - smoothstep(3.6, 4.0, _span)
	var delay := minf(0.135 * _span, 0.32)
	var lag := minf(delay, travel.length() * progress * progress * 0.24)
	lag *= 1.0 - smoothstep(0.028, 0.43, clear)
	var offset := -travel.normalized() * lag
	var rate := body._spin.length()
	if rate > 0.0001 and portrait > 0.0:
		var angle := minf(0.125, rate * minf(body.age, 0.076))
		var tracked := spine.rotated(body._spin / rate, -angle)
		offset += (tracked - spine) * (0.685 * portrait)
	return offset * close


# Register both lenses around the live suit as the camera crosses
# the torn pressure skin and picks up the exterior lights.
func _departure(body: CrewDrift, pose: Transform3D, focus: Vector3, dist: float) -> void:
	var clear := body.seconds_clear()
	var normal := body._start.direction_to(body._exit)
	# When the views align, hold on the jagged opening until the
	# trailing boot clears it. A fast exit needs less overlap.
	var duration := BRIDGE_TIME
	if _matched:
		duration = clampf(2.85 / maxf(body.velocity.distance_to(body._coast), 1.0), BRIDGE_TIME, 0.44)
	if clear >= duration or _span >= 4.0:
		_bridge_active = false
		return
	_deck.show()
	_key.hide()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var inverse := body._rotation.transposed()
	var travel := (body._exit - body._start) + (body.velocity - body._coast) * clear
	var wearer := body.member.pos + inverse * travel
	if _matched:
		var lens := wearer + inverse * (_flight_cam.position - pose.origin)
		_cam.transform = Transform3D(inverse * _flight_cam.basis, lens)
		if not _spray.visible:
			_deck.layers = 2
			for part in _deck.find_children("*", "GeometryInstance3D", true, false):
				part.layers = 2
		_matte.size = _eva.size / 2
		_matte_cam.transform = _cam.transform
		_matte_cam.set_perspective(_flight_cam.fov, _flight_cam.near, 25.0)
	else:
		# Opposite exits need two angles. Continue the interior shot to
		# the dense part of the plume before revealing the outside shot.
		var target := wearer + inverse * (focus - pose.origin)
		_cam.look_at_from_position(target + _deck_direction(false, 0.0) * dist, target, Vector3.FORWARD)
	_cam.fov = _flight_cam.fov
	_spray.position = _frame.position
	_spray.size = _frame.size
	var mist := _spray.material as ShaderMaterial
	mist.set_shader_parameter(&"progress", clear / duration)
	mist.set_shader_parameter(&"matched", _matched)
	mist.set_shader_parameter(&"panel", _panel)
	if _panel:
		# Trace each lens ray onto the plane of the sheared skin. The
		# rim can move independently of the mask on the tumbling suit.
		var lens := _deck._breach._frame.inverse() * _cam.transform
		var height := tan(deg_to_rad(_cam.fov * 0.5))
		mist.set_shader_parameter(&"eye", lens.origin)
		mist.set_shader_parameter(&"right", lens.basis.x * height * _frame.size.aspect())
		mist.set_shader_parameter(&"up", lens.basis.y * height)
		mist.set_shader_parameter(&"front", -lens.basis.z)
	mist.set_shader_parameter(&"offset", clampf(normal.dot(_flight_cam.basis.x) * (2.2 if _matched else 1.0), -0.82, 0.82))
	_deck.atmosphere(_subject.crew_sys, _focus, body, _battle.time, _cam.transform)
	var person: CrewRig = _suits[_focus]
	person.show()
	person.set_closeup(true, _focus)
	person.transform = Transform3D(inverse * pose.basis, wearer)
	person.pose(body.age, "adrift" if _focus.capable() else "down", false, false, body.basis.transposed() * body._spin)


# The grate is 0.94 m below the pelvis. Project the actual animated soles
# onto its local plane so an airborne boot loses its contact shadow.
func _ground(person: CrewRig, active: bool) -> void:
	if not active:
		if _contact != null:
			_contact.hide()
		return
	if _contact == null:
		_contact = MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(1.72,1.76)
		_contact.mesh = plane
		_contact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var finish := ShaderMaterial.new()
		finish.shader = preload("res://shaders/suit_contact.gdshader")
		_contact.material_override = finish
		_viewport.add_child(_contact)
	_contact.show()
	_contact.transform = Transform3D(Deck.DECK, person.position + Vector3.BACK * 0.933)
	var material := _contact.material_override as ShaderMaterial
	var bones := person._palette
	# The pressure garment packs three rows per joint, with the boot
	# last in each five-joint chain. Use its solved pose including gait.
	for side in 2:
		var i := (4 + side * 5) * 3
		var ankle := Vector3(bones[i].w,bones[i+1].w,bones[i+2].w)
		var up := Vector3(bones[i+1].x,bones[i+1].y,bones[i+1].z)
		var forward := Vector3(bones[i+2].x,bones[i+2].y,bones[i+2].z)
		var heel := person.basis*(ankle - up*0.123 - forward*0.085)
		var toe := person.basis*(ankle - up*0.123 + forward*0.193)
		material.set_shader_parameter(&"left_heel" if side == 0 else &"right_heel",Vector3(-heel.y,heel.x,0.94-heel.z))
		material.set_shader_parameter(&"left_toe" if side == 0 else &"right_toe",Vector3(-toe.y,toe.x,0.94-toe.z))


func _deck_fov() -> float:
	return lerpf(34.0, 54.0, smoothstep(0.92, 3.6, _span))


func _deck_direction(seated: bool, portrait: float) -> Vector3:
	# Leave the ends of the player's manual orbit unchanged.
	var room := 1.0 - absf(_angle) / 0.81
	var orbit := _work_orbit * _turn_weight
	var azimuth := _angle + (lerpf(0.12, 0.36, portrait) if seated else room * orbit.x)
	var elevation := lerpf(0.28, 1.08, portrait) if seated else 0.078 + orbit.y
	return Vector3(cos(azimuth), sin(azimuth), -elevation).normalized()


# Keep a standing observer inside the bay as the player pulls back.
# Lower the sightline without changing the bearing or optical distance.
func _standing_direction(dir: Vector3, dist: float, target_height: float) -> Vector3:
	var rise := -dir.z * dist
	var knee := MAX_LENS_RISE - target_height - 0.13
	if rise <= knee or _work_weight <= 0.0:
		return dir
	var allowed := knee + 0.13 * tanh((rise - knee) / 0.13)
	var sine := clampf(lerpf(rise, allowed, _work_weight) / dist, -0.96, 0.96)
	var across := dir.slide(Vector3.FORWARD).normalized()
	return across * sqrt(1.0 - sine*sine) + Vector3.FORWARD * sine


# Pan with the reach rather than changing the player's zoom. Use the two
# solved wrist positions so the lens settles with the actual work, even
# when a job is interrupted or pauses under heavy acceleration.
func _compose_work(person: CrewRig, active: bool, body: CrewDrift, dt: float,
		neighbor: CrewRig = null) -> void:
	# The tool has left the hands. Follow the launch timing instead of
	# chasing its new position or snapping straight back to the helmet.
	if body != null and _listener == _focus and (active or body == _tracked_body):
		# Let the pan coast through the opening after releasing focus.
		_turn_weight = 1.0 - smoothstep(0.0, 1.14, body.age)
		_work_weight = 1.0 - smoothstep(0.0, minf(0.24, body._duration), body.age)
		return
	_work_weight = 1.0
	_turn_weight = 1.0
	var orbit := Vector2.ZERO
	var aim := Vector3.ZERO
	var push := 0.0
	if active and body == null and person._work > 0.0:
		var side := clampf(-person.partner_offset.y / 0.8, -1.0, 1.0)
		# Stay on a nearby shoulder. Most of the change in sightline
		# comes from looking down at the work, not circling the wearer.
		var read := smoothstep(0.05, 3.2, person._testing_time)
		var offset := 0.0
		match person._job:
			"brace_joint":
				# Come up over the lever on the return stroke so the
				# raised glove leaves the visor visible.
				orbit = Vector2(0.45 - 0.06*read, 0.052 + 0.063*read)
				offset = -0.29
			"seal":
				# Look along the first track, then across the seam as
				# the roller comes back toward the operator.
				orbit = Vector2(0.52 + 0.085*read, 0.32 + 0.072*read)
				offset = -0.22
			"patch_suit":
				orbit = Vector2(-0.22 - 0.16*read, 0.231 - 0.064*read)
				offset = 0.39 + 0.071*read
				push = 0.117 + 0.064*read
			"triage":
				orbit = Vector2((0.52 - 0.073*read) * side, 0.19 - 0.093*read)
			"transfer":
				orbit = Vector2((-0.24 - 0.15*read) * side, 0.141 + 0.126*read)
			"repair":
				# See across the face of the gauge while the piston
				# seats. When pressure builds, come level with the readout.
				orbit = Vector2(-0.24 - 0.094*read, 0.077 - 0.114*read)
				offset = 0.265
				push = 0.033 + 0.05*read
		# Keep both visors and the reader in the tighter two-shot, with
		# room for the patient's shoulders to shift under the examiner.
		var pair := smoothstep(0.1, 0.74, person.partner_offset.length())
		push -= 0.135 * pair
		push *= smoothstep(0.21, 0.95, person._work)
		# A technician approaching along the passage may still be facing
		# down the aisle. Favour that shoulder without crossing the wall.
		orbit.x += person.basis.z.y * 0.55
		if person._job == "brace_joint":
			# A side approach can put the jack directly in front of
			# the visor. Pick the open shoulder using the fixed socket,
			# so pumping the lever cannot reverse the choice mid-stroke.
			var post := person.basis * CrewRig.Work.FOOT
			var bearing := atan2(post.y, post.x)
			if bearing > 0.18:
				# Allow for the initial positive mouse orbit.
				orbit.x = minf(orbit.x, bearing - 0.85)
			else:
				orbit.x = maxf(orbit.x, bearing + 0.58)
		orbit.x = clampf(orbit.x, -0.72, 0.72)
		orbit *= smoothstep(0.03, 0.91, person._work)
		var grip := (person._gloves[0].position + person._gloves[1].position) * 0.5
		var target := person._helmet.position.lerp(grip, 0.47)
		if person._job == "repair":
			# Include the gauge as the tester is seated on the manifold.
			var gauge := person._duty.transform * CrewRig.Work.GAUGE
			target = target.lerp(gauge, 0.35 * smoothstep(0.73, 0.95, person._work))
		target.x *= 0.65
		# Follow the patient and reader below the standing belt line.
		var low := 0.33 - 0.19 * minf(person._knee_load, person._work)
		target.y = clampf(target.y - 0.052, low, 0.48)
		# Keep headroom when pushing in on the sleeve or the gauge.
		target.y += 0.38 * maxf(push, 0.0) - 0.031 * pair
		if person._job == "seal":
			# Sight the near edge of the work plate as the seam comes
			# under the roller. The angled view otherwise clips its lip.
			target.z += 0.083
			target.y -= 0.059
		elif person._job == "repair":
			target.y += 0.041
		aim = person.basis * (target - Vector3.UP * 0.685)
		aim += person.partner_offset * (0.54 if person._job == "transfer" else 0.49)
		aim.y += offset * lerpf(0.54, 1.0, smoothstep(0.84, 1.18, _span))
		aim *= smoothstep(0.04, 0.9, person._work)
	# A new crew selection is a cut. Do not slew there from another bay.
	var reset := not active or _listener != _focus
	_rest_time = _rest_time + dt if not reset and person._work < 0.05 else 0.0
	var across := 0.0
	if active and neighbor != null and neighbor.visible:
		across = clampf((neighbor.position.y - person.position.y) * 0.48, -0.46, 0.46)
	_pair_offset = across if reset else lerpf(_pair_offset, across, 1.0 - exp(-4.2 * dt))
	# Leave room for both leaves of the jack socket to open under
	# the near edge of the frame. Come back up with the rising mast.
	var socket := 0.0
	if active and _focus.task == "brace_joint" and person._job == "brace_joint":
		socket = 0.132 * smoothstep(2.0, 2.38, _span) * (1.0 - smoothstep(0.19, 0.56, person._work))
	_socket_drop = socket if reset else lerpf(_socket_drop, socket, 1.0 - exp(-15.0 * dt))
	var travel := 0.0
	if active and _focus.task in ["transit", "brace"]:
		var right := Vector3.FORWARD.cross(_deck_direction(false, 0.0)).normalized()
		travel = clampf(person.basis.z.dot(right) * 0.42, -0.22, 0.22)
		# Track a walk from the quarter, leaving the boots and the
		# changing depth of the aisle visible. Ease out on approach.
		var pace := smoothstep(0.0, 0.93, person._gait) * (1.0 - person._work)
		var along := person.basis.z
		var angle := 0.25 + 0.23 * smoothstep(0.18, 3.2, person._remaining)
		orbit += Vector2(along.x * angle + along.y * 0.42, 0.055) * pace
	_walk_lead = travel if reset else lerpf(_walk_lead, travel, 1.0 - exp(-4.3 * dt))
	# Hold the last sight line while stowing a tool. If another job
	# starts, glide to the new shoulder without re-centring in between.
	var follow := 1.0
	if active and _focus.capable() and _focus.task not in ["transit", "brace"]:
		follow = smoothstep(0.02, 0.82, person._work)
		# Leave room on the working side as the hands lower. A nearby
		# casualty stays in the shot while the operator changes tools.
		var lead := _work_aim.y if not reset else 0.0
		if neighbor != null and neighbor.visible:
			lead = lerpf(lead, _pair_offset, 1.0 if reset else 0.17)
		var release := smoothstep(0.52, 2.15, _rest_time)
		aim.y = lerpf(lead * (1.0 - release), aim.y, follow)
		# Keep the last shoulder during a brief pause between jobs.
		# Follow the new reach immediately, without swinging through
		# a frontal pose on the way back to the same side.
		if not reset:
			orbit = _work_orbit.lerp(orbit, maxf(release,follow))
	var turn_speed := lerpf(1.35, 4.25, follow)
	# Settle onto the fitting, then let the arms move through the frame.
	var aim_speed := lerpf(2.25, 6.4, follow) - 4.9 * smoothstep(0.0, 0.46, person._testing_time) * follow
	_push = push if reset else lerpf(_push, push, 1.0 - exp(-2.4 * dt))
	if reset:
		_pan_rate = Vector2.ZERO
		_work_orbit = orbit
		_work_aim = aim
		return
	# Critically damp the shoulder move. Ease in and out of a turn
	# instead of snapping straight to a constant orbit speed. The
	# manual bearing is applied separately and remains immediate.
	var error := _work_orbit - orbit
	var slope := _pan_rate + error * turn_speed
	var decay := exp(-turn_speed * dt)
	var pan := orbit + (error + slope * dt) * decay
	_pan_rate = (_pan_rate - slope * turn_speed * dt) * decay
	var step := pan - _work_orbit
	var allowance := WORK_PAN_LIMIT * dt
	if allowance > 0.0:
		_work_orbit += step.normalized() * allowance * tanh(step.length() / allowance)
		_pan_rate = _pan_rate.limit_length(WORK_PAN_LIMIT)
	_work_aim = _work_aim.lerp(aim, 1.0 - exp(-aim_speed * dt))


func _process(dt: float) -> void:
	if not is_instance_valid(_subject) or _battle.ended or _battle.hud.menus.is_any_open():
		_close()
		return
	if _zoom_goal > 0.0:
		_span = lerpf(_span, _zoom_goal, 1.0 - exp(-18.0 * dt))
		if absf(_span - _zoom_goal) < _zoom_goal * 0.002:
			_span = _zoom_goal
			_zoom_goal = 0.0
	var roster := _roster()
	if roster.is_empty():
		_close()
		return
	if not roster.has(_focus):
		_focus = roster[0]
	if _mask != _subject.structure.attached or _chunk_ver != _subject.structure.chunk_ver:
		_mask = _subject.structure.attached
		_chunk_ver = _subject.structure.chunk_ver
		_build = CUTAWAY.new(_subject.def, ShipBuilder.get_geometry(_subject.def), _mask, _subject.structure.attached_lost_chunks())
		_mesh.visible = false
	if _build != null and _build.run(4700):
		var geo := ShipBuilder.get_geometry(_subject.def)
		var mesh := ArrayMesh.new()
		var livery: String = _subject.def.livery
		ShipBuilder._set_surfaces(mesh, livery, ShipBuilder._merged(geo.sec_surf, livery, _mask, _build.result))
		_mesh.mesh = mesh
		_mesh.visible = true
		_build = null
	var body: CrewDrift = _battle.effects.adrift.get(_focus)
	# A launch starts inside. The exterior lens would otherwise look at
	# solid plating while the suit is still travelling through the opening.
	var crossing := body != null and body.seconds_clear() < 0.0 and _span < 4.0
	var outside := body != null and not crossing
	var pressure: float = 0.0 if body != null else _subject.crew_sys.section_pressure[_focus.section_idx]
	var effort := clampf(0.17 * _subject.g_load + (1.0 - pressure) * 0.53 + (1.0 - _focus.oxygen), 0.0, 1.0)
	if body == null and _focus.capable() and not _focus.buckled:
		match _focus.task:
			"brace_joint", "transfer":
				effort += 0.34
			"transit", "brace":
				effort += 0.22
			"seal", "repair", "triage", "patch_suit":
				effort += 0.13
	var pulse := 1.0 if _focus.unconscious else clampf((_focus.g_stress - 3.2) / (CrewMember.BLACKOUT_STRESS - 3.2), 0.0, 1.0)
	_battle.sfx.set_crew_listener(true, outside, pressure, effort, not _focus.dead(), _subject.power(), pulse, _span)
	var chest: float = _battle.sfx.chest_lift()
	if body != null and is_instance_valid(body._rig):
		body._rig.chest_lift = chest
	if _listener == _focus and _aboard and (body != null or _last_pressure - pressure > 0.21):
		_battle.sfx.play("frame_shock", -1.0 if body != null else -4.0)
	_aboard = body == null
	_last_pressure = pressure
	var in_void := body == null and not _subject.structure.is_point_intact(_focus.pos)
	var close := not outside and not in_void and _span < 4.0
	var delta := _focus.waypoint() - _focus.pos
	var climbing := _focus.task in ["transit","brace"] and not _focus.buckled and absf(delta.z) > 0.02 and Vector2(delta.x,delta.y).length() < 0.02
	if body == null:
		_battle.sfx.set_compartment(_subject.structure.layout.sec_boxes[_focus.section_idx], _focus.pos, climbing, _cam.basis.x)
	_deck.visible = close
	_key.visible = not close
	var person: CrewRig = _suits[_focus]
	var was_stowed := person._work <= 0.0
	var partner: CrewMember
	var offset_to_partner := Vector3.ZERO
	if close and body == null and _focus.task in ["triage", "patch_suit"]:
		var patient: Variant = _subject.crew_sys._job_target.get(_focus)
		# Emergency self-sealing in vacuum pre-empts the assigned job.
		person.assisting = patient is CrewMember and patient != _focus and not (_focus.in_vacuum and _focus.suit_integrity < 0.99)
		person.linked_oxygen = patient.oxygen if patient is CrewMember else _focus.oxygen
		# Share a close-up only with a real, visible suit in reach on this
		# deck. A distant or restrained patient stays on the telemetry link.
		if person.assisting and roster.has(patient) and not patient.buckled and not _battle.effects.adrift.has(patient):
			var gap: Vector3 = patient.pos - _focus.pos
			if absf(gap.z) < 0.28 and gap.x <= 0.55 and absf(gap.y) > 0.74 and gap.length() < 1.22:
				partner = patient
				offset_to_partner = gap
	person.partner_offset = person.partner_offset.lerp(offset_to_partner,1.0-exp(-8.0*dt))
	# Keep the casualty in the same suit while the helper draws or puts
	# away a tool. Only the actual job target gets a contact pose. Keep
	# the budget at one detailed neighbor even in a crowded compartment.
	var close_neighbor := partner
	if close and body == null and partner == null and not climbing:
		var nearest := 1.45
		for c: CrewMember in roster:
			if c == _focus or c.buckled or c.capable() or _battle.effects.adrift.has(c):
				continue
			var gap := c.pos - _focus.pos
			if absf(gap.z) >= 0.43 or gap.x > 0.55 or gap.x <= -1.32:
				continue
			var distance := gap.length()
			if distance < nearest:
				close_neighbor = c
				nearest = distance
	# Pose the other suit first so the helper reaches its current shoulder,
	# even when the helper comes first in the crew manifest.
	var order := _suits.keys()
	if partner != null:
		order.erase(_focus)
		order.append(_focus)
	for c: CrewMember in order:
		var rig: CrewRig = _suits[c]
		rig.chest_lift = chest if c == _focus else NAN
		if outside and c == _focus and _bridge_active and _tracked_body == body:
			# _departure poses this rig with the interpolated exterior transform.
			continue
		rig.visible = (crossing and c == _focus) or (not outside and roster.has(c) and not _battle.effects.adrift.has(c))
		if close and c != _focus:
			# The near bay ends at the adjacent decks and the cut plane.
			var offset := c.pos - _focus.pos
			rig.visible = rig.visible and not climbing and not c.buckled and absf(offset.z) < 0.43 and offset.x <= 0.55 and offset.x > -1.32 and absf(offset.y) < 4.0
		rig.set_closeup(rig.visible and (c == _focus or c == close_neighbor) and close, c)
		if not rig.visible:
			# Next time this sailor enters the bay, start at their live
			# position without blending from a different deck.
			rig._last_pos = Vector3.INF
			continue
		if crossing and c == _focus:
			rig.transform = body.deck_pose()
			rig.pose(body.age, "adrift" if c.capable() else "down", false, false, body.basis.transposed() * body._spin)
			continue
		rig.aboard(c.pos, c.waypoint(), c.task if c.capable() else "down", c.buckled,
			_subject.g_load, _battle.time, dt, not close, _suits.get(partner) if c == _focus else null)
	_ground(person, close and body == null and _focus.capable() and not _focus.buckled and not climbing
		and (_subject.g_load > 0.35 or _focus.task not in ["transit","brace"]))
	var step := floori(person._phase / PI)
	if _listener == _focus and step != _last_step and not climbing and not outside \
			and _focus.task in ["transit", "brace"] and not _focus.buckled and _subject.g_load > 0.35:
		_battle.sfx.play("boot_r" if step % 2 else "boot", -1.2 if step % 2 else 0.0, 0.96 if step % 2 else 1.03)
	_last_step = step
	var stroke := person.tester_stroke if close and body == null else NAN
	if _listener == _focus and not is_nan(_last_stroke) and stroke >= 0.0:
		if _last_stroke < 0.0:
			_battle.sfx.play("tester_clip")
		elif _last_stroke < 0.06 and stroke >= 0.06:
			_battle.sfx.play("tester_draw", 0.0, person.tester_rate)
		elif _last_stroke > 0.025 and stroke <= 0.025 and person._work >= 1.0:
			_battle.sfx.play("tester_seat")
	_last_stroke = stroke
	# Only a visible opening stroke, never a return or a cut to a raised jack.
	if _listener == _focus and close and body == null and was_stowed and person._job == "brace_joint" \
			and person._work > 0.0 and person._work < 1.0:
		_battle.sfx.play_brace_lift()
	var contact := person.work_contact if close and body == null else ""
	if _listener == _focus and contact != "" and contact != _last_contact:
		_battle.sfx.play(contact)
	_last_contact = contact
	_compose_work(person, close and not _focus.buckled, body, dt, _suits.get(close_neighbor))
	_listener = _focus
	var portrait := 1.0 - smoothstep(0.78, 2.15, _span)
	var focus := person.position + person.basis.y * (0.685 * portrait)
	if close:
		focus += _work_aim * (portrait * _work_weight)
		# In wide shots retain the feet while allowing space for
		# either the tool or the casualty on the working side.
		var reach := smoothstep(0.03, 0.91, person._work)
		var work_side := lerpf(_pair_offset, _work_aim.y * 1.23, 0.74 * reach)
		focus.y += work_side * (1.0 - portrait) * _work_weight
		if crossing:
			var shift := _release_offset(body, body._rotation * person.basis.y, portrait)
			focus += body._rotation.transposed() * shift
	_mesh.visible = not outside and not close and _build == null
	_frame = Rect2(36, 88, size.x - 72, size.y - 163)
	_follow(body, portrait, crossing)
	var env := _cam.environment
	var dist := _span * 1.18
	var clear := smoothstep(-0.134, 0.0, body.seconds_clear()) if crossing or _bridge_active else 0.0
	if not outside:
		env.background_mode = Environment.BG_COLOR
		# The cabin occupies less of the visor as the wearer passes the jamb.
		env.ambient_light_energy = (0.19 if close else 0.25) - 0.04 * clear
		env.background_energy_multiplier = 1.0 - 0.63 * clear
		env.sky = _cabin
		env.sky_rotation = Vector3.ZERO
		var dir := Vector3(cos(_angle), 0.06, sin(_angle)).normalized()
		if close:
			_deck.station(_focus.pos if crossing else person.position, _focus.buckled, pressure, climbing)
			dir = _deck_direction(_focus.buckled, portrait)
			if crossing:
				dir = _through_opening(body, dir)
			if _focus.buckled:
				# Leave room in front of the suit for the instrument bank.
				var screen_space := 0.19 - 0.16 * smoothstep(0.0, 0.62, portrait)
				focus += Vector3.FORWARD.cross(dir).normalized() * (screen_space * _span)
				# Frame the rail and isolation feet at the wide end, then
				# come up to the grips and finally the helmet.
				var grips := smoothstep(1.1, 1.64, _span) * (1.0 - smoothstep(1.76, 2.55, _span))
				focus += Vector3.FORWARD * (0.16 * grips - 0.062)
			else:
				focus += Vector3.FORWARD.cross(dir).normalized() * (_walk_lead * _span * _work_weight)
				focus += Vector3.FORWARD * (0.052 - _socket_drop * _work_weight)
		# A long lens at deck scale gives depth without bending the room
		# layout. Pull back toward an elevation for a whole-ship view.
		var fov := lerpf(34.0, 12.0, smoothstep(5.0, 22.0, _span))
		if close:
			fov = _deck_fov()
		dist = 0.5 * _span / tan(deg_to_rad(fov * 0.5))
		if close:
			dist *= 1.0 - _push * _work_weight * smoothstep(0.74, 1.25, _span) * (1.0 - smoothstep(1.28, 1.9, _span))
			dist *= 1.0 + 0.53 * _socket_drop * _work_weight
		if close and not _focus.buckled:
			dir = _standing_direction(dir, dist, person.position.z - focus.z)
		if close and _focus.buckled:
			dist *= 1.0 - 0.085 * smoothstep(1.82, 2.58, _span)
		_cam.set_perspective(fov, maxf(0.035, dist * 0.005), dist + _subject.length * 2.0 + 40.0)
		_cam.look_at_from_position(focus + dir * dist, focus, Vector3.FORWARD)
		if close:
			_deck.atmosphere(_subject.crew_sys, _focus, body, _battle.time, _cam.transform)
	var exposure := 1.59 if outside else (1.25 if crossing else 1.0)
	if outside:
		# Close the iris progressively as the sun comes over the
		# camera shoulder. The Earth and the suit share one exposure.
		var sun_angle := _flight_cam.basis.z.dot(_battle.SUN_DIR)
		exposure -= 0.45 * smoothstep(-0.05, 0.72, sun_angle)
	_lens.exposure_multiplier = lerpf(_lens.exposure_multiplier, exposure, 1.0 - exp(-7.0 * dt))
	_focus_lens(person, body if outside else null, env.ssao_enabled, dt, _suits.get(partner))
	_light.position = focus + Vector3(1.25, 0.95, -0.37)
	_light.light_color = Color("87caff") if outside or not _focus.in_vacuum else Color("ff6d46")
	_rim.visible = not outside or _bridge_active
	_rim.position = focus + Vector3(-0.64, -0.93, -0.74)
	_light.shadow_enabled = close or _bridge_active
	_rim.shadow_enabled = _light.shadow_enabled and env.ssao_enabled
	_light.light_energy = 1.6
	_rim.light_energy = 3.2
	if close or _bridge_active:
		_light.shadow_bias = 0.028
		_light.shadow_normal_bias = 0.53
		_light.position = person.position + KEY_MOUNT
		_light.light_energy = 6.6 - 2.2 * clear
		_light.light_color = Color("ff6541") if _focus.in_vacuum else Color("ffe5c5")
		_rim.position = person.position + RIM_MOUNT
		_rim.light_energy = 8.4 - 0.8 * clear
		_rim.light_color = Color("89caff")
		if not climbing:
			# Use the fixed banks over the aisle. Blend to the known
			# launch mounts before the exterior lights take over.
			var cabin := 1.0 if body == null else 1.0 - smoothstep(0.0, minf(0.22, body._duration), body.age)
			_light.position += _ceiling_offset(_light.position) * cabin
			_rim.position += _ceiling_offset(_rim.position) * cabin
			var strip := cos(person.position.x * PI / Deck.PITCH)
			_light.light_energy *= 1.0 + cabin * (0.23 * strip - 0.09)
			_rim.light_energy *= 1.0 - cabin * (0.16 * strip + 0.14)
			if _focus.buckled:
				# A restrained pilot faces up toward the cold display.
				# Let that spill reach the eyes below the visor brow.
				_rim.position += Vector3(0.37, 1.76, 0.26) * cabin
				_rim.light_energy *= 1.0 + 0.24 * cabin
		if crossing or _bridge_active:
			_light.light_color = Color("ffe5c5").lerp(Color("ff6541"), smoothstep(0.11, 0.31, body.age))
	_viewport.size = _view_pixels()
	queue_redraw()


## Approximate the centre of light from adjacent overhead strips with
## two shadow maps. Hold each pool near a fixture, then cross the gap
## smoothly. Use ship coordinates so a rebased floor keeps its phase.
func _ceiling_offset(p: Vector3) -> Vector3:
	var row := p.x * PI / Deck.PITCH
	var bay := p.y * TAU / Deck.BAY_WIDTH
	return Vector3(-0.38 * sin(row), -0.18 * sin(bay), -0.07)


# Follow the actual optical distance, including the lens match as the
# shoulder clears the jamb. Rack from the visor to the working hands.
func _focus_lens(person: CrewRig, body: CrewDrift, supported: bool, dt: float, patient: CrewRig = null) -> void:
	var rig := person if body == null else body._rig
	var enabled := supported and _span < 3.22 and is_instance_valid(rig) and rig._close
	_lens.dof_blur_far_enabled = enabled
	_lens.dof_blur_near_enabled = enabled
	if not enabled:
		_focus_distance = 0.0
		return
	var camera := _cam if body == null else _flight_cam
	var pose := rig.transform if body == null else body.get_global_transform_interpolated() * rig.transform
	var axis := camera.basis.z
	var eye := pose * (rig._helmet.position + rig._helmet.basis.z * 0.123)
	var depth := (camera.position - eye).dot(axis)
	var seated := body == null and _focus.buckled
	var near_limit := depth - 0.19
	var far_limit := depth + 0.18
	var working := smoothstep(0.44, 0.96, rig._work) if body == null else 0.0
	if body == null and _focus.task != "adrift":
		var hands := (rig._gloves[0].position + rig._gloves[1].position) * 0.5
		var grip := (camera.position - pose * hands).dot(axis)
		var pull := 0.29 if _focus.buckled else 0.78 * smoothstep(0.25, 0.91, rig._work)
		depth = lerpf(depth, grip, pull)
		# A seated pilot is looking at the controls. Keep both glove
		# planes and the visor sharp, even when orbiting across the bar.
		if seated or working > 0.0:
			for hand in rig._gloves:
				var palm: float = (camera.position - pose * hand.position).dot(axis)
				near_limit = minf(near_limit, palm - 0.09)
				far_limit = maxf(far_limit, palm + 0.09)
			if patient != null and patient._close:
				var visor := patient.transform * patient._helmet.position
				var other := (camera.position - visor).dot(axis)
				near_limit = minf(near_limit, other - 0.15)
				far_limit = maxf(far_limit, other + 0.1)
	if _focus_distance <= 0.0 or absf(_focus_distance - depth) > 0.66:
		_focus_distance = depth
	_focus_distance = lerpf(_focus_distance, depth, 1.0 - exp(-18.0 * dt))
	var far_depth := _focus_distance + 0.18
	var weight := 1.0 if seated else working
	_lens.dof_blur_far_distance = lerpf(far_depth, maxf(far_depth, far_limit), weight)
	_lens.dof_blur_far_transition = 3.1 if seated else 2.22
	var near_depth := _focus_distance - 0.19
	_lens.dof_blur_near_distance = maxf(0.05, lerpf(near_depth, minf(near_depth, near_limit), weight))
	_lens.dof_blur_near_transition = 1.62 if seated else 1.28
	# Opening the view should reveal the other side of the bay. Keep
	# the jamb and debris legible even during a very close handoff.
	var aperture := 0.032 if seated else 0.046
	if _tracked_body != null:
		aperture = lerpf(aperture, 0.024, smoothstep(0.0, 0.17, _tracked_body.age))
	_lens.dof_blur_amount = aperture * (1.0 - smoothstep(0.86, 3.22, _span))


func _draw() -> void:
	if not visible or _focus == null or _frame.size.x <= 0:
		return
	var font := ThemeDB.fallback_font
	var safe := 38.0
	var inner := size.x - safe * 2
	var at := Vector2(safe, 65.0)
	var roster := _roster()
	var outside: bool = _battle.effects.adrift.has(_focus)
	var crossing := outside and not is_instance_valid(_drifter)
	var section := "OVERBOARD" if outside else _subject.crew_sys.section_name(_focus.section_idx).to_upper()
	if crossing:
		section = "DECOMPRESSION"
	var pressure := 0.0 if outside else _subject.crew_sys.section_pressure[_focus.section_idx]
	var color := ALERT if outside or pressure < 0.4 else CYAN
	draw_rect(Rect2(Vector2.ZERO, size), INK)
	if _spray == null or not _spray.visible:
		draw_texture_rect((_eva if is_instance_valid(_drifter) and _eva != null else _viewport).get_texture(), _frame, false)
	draw_rect(_frame, Color(color, 0.48), false, 1.5)
	draw_string(font, at - Vector2(0, 34), "CREW   /   %s     ·     %02d / %02d" % [_subject.ship_name.to_upper(), roster.find(_focus) + 1, roster.size()], HORIZONTAL_ALIGNMENT_LEFT, inner, 14, CYAN)
	# The crew roster says "Overboard" as soon as the suit is released.
	# The camera still follows it through the cabin for a few frames.
	var task := "Caught in breach" if crossing else _focus.task_label
	draw_string(font, at, "%s    /    %s" % [_focus.title().to_upper(), task], HORIZONTAL_ALIGNMENT_LEFT, inner * 0.6, 22, TEXT)
	draw_string(font, at - Vector2(0, 34), "%s    ·    %.2f ATM" % [section, pressure], HORIZONTAL_ALIGNMENT_RIGHT, inner, 15, color)
	draw_string(font, at, "%s    ·    O₂ %d%%    ·    SUIT %d%%" % [_focus.status_text(), roundi(_focus.oxygen * 100), roundi(_focus.suit_integrity * 100)], HORIZONTAL_ALIGNMENT_RIGHT, inner, 17, TEXT)
	var footer := Vector2(safe, size.y - 31)
	var arrows := "Left / Right" if OS.has_feature("web") else "←  →"
	draw_string(font, footer, arrows + "   Crew      /      Wheel   Zoom      /      Mouse   Orbit      /      F6   Return", HORIZONTAL_ALIGNMENT_LEFT, inner, 15, MUTED)
	var state := "OPENING SECTION" if _build != null and _span >= 4.0 and not outside else ("FREE DRIFT" if outside else ("RESTRAINED" if _focus.buckled else "UNRESTRAINED"))
	draw_string(font, footer, "CROSSING BREACH" if crossing else state, HORIZONTAL_ALIGNMENT_RIGHT, inner, 15, color)
