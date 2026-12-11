extends SceneTree
## Close F6 with the departing suit still lit, then render past deferred deletion.
## Run from the project root with a real display (Xvfb works):
## godot --audio-driver Dummy --fixed-fps 30 -s tools/check_crew_view.gd -- --autotest --seed=3 --ship=corvette

var frames := 0
var body
var crossed := false
var lit_frames := 0
var closed := 0
var spill: OmniLight3D
var bounce: OmniLight3D


func _fail(reason: String) -> bool:
	push_error("F6 regression: " + reason)
	quit(1)
	return false


func _process(_dt: float) -> bool:
	frames += 1
	if DisplayServer.get_name() == "headless" or not OS.get_cmdline_user_args().has("--autotest"):
		return _fail("requires a real renderer and --autotest")
	if frames > 150:
		return _fail("timed out waiting for a lit exterior suit")
	if current_scene == null or current_scene.name != "Battle":
		return false
	var view = current_scene.hud.get_node("CrewView")
	if body == null:
		view._open()
		if not view.visible:
			return _fail("crew view failed to open")
		# Use the normal launch path with a fixed exit and velocity so this
		# exercises the camera handoff independently of hull damage rolls.
		var ship = current_scene.player
		var member = view._focus
		var start: Vector3 = ship.global_transform * member.pos
		var out: Vector3 = ship.global_basis.x
		ship.crew_sys.leave_ship(member, {
			"start": start, "exit": start + out * 1.5, "rotation": ship.global_basis,
			"coast": ship.velocity, "velocity": ship.velocity + out * 9.0, "spin": Vector3.UP,
		})
		body = current_scene.effects.adrift[member]
		return false
	var layer: int = view.SPILL_LAYER
	if closed > 0:
		# The renderer previously crashed while flushing dirty instances
		# after the lights were freed. Do not quit on the close frame.
		if frames - closed >= 5:
			if is_instance_valid(spill) or is_instance_valid(bounce) or body._rig._close:
				return _fail("exterior lights or close-up rig survived closure")
			print("F6 handoff, active light release and deferred cleanup passed.")
			quit()
		return false
	if view._drifter != body:
		crossed = crossed or view._tracked_body == body
		return false
	if not crossed or not body._tracked or not view._spill.visible or not view._bounce.visible:
		return _fail("missed the illuminated handoff")
	var rig = body._rig
	if not rig.get_layer_mask_value(layer) or not rig._helmet.get_layer_mask_value(layer):
		return _fail("suit or helmet missing from spill layer")
	lit_frames += 1
	if lit_frames == 2:
		spill = view._spill
		bounce = view._bounce
		var mask := 1 << (layer - 1)
		if spill.light_cull_mask != mask or bounce.light_cull_mask != mask or spill.shadow_caster_mask != mask:
			return _fail("spill or shadow mask includes other geometry")
		view._close()
		closed = frames
		if spill.visible or bounce.visible or body._tracked or view.visible:
			return _fail("close left lights or tracking active")
		if rig.get_layer_mask_value(layer) or rig._helmet.get_layer_mask_value(layer):
			return _fail("spill layer retained on the suit or helmet")
	return false
