extends SceneTree
## Exercise the per-ship material overrides and the scar pool across rendered frames.
## godot --audio-driver Dummy --fixed-fps 60 -s tools/check_breach_view.gd -- --autotest --seed=3 --ship=corvette

const PLATE := Vector3(-5.715, -0.05, -11.7)
var frame := 0
var fragment: Node3D
var entry: Dictionary
var leaks: Node3D
var old_leak: WeakRef


func _fail(message: String) -> bool:
	push_error("Breach regression " + message)
	quit(1)
	return false


func _process(_dt: float) -> bool:
	if DisplayServer.get_name() == "headless" or not OS.get_cmdline_user_args().has("--autotest"):
		return _fail("requires a renderer and --autotest")
	frame += 1
	if frame > 120:
		return _fail("timed out")
	if current_scene == null or current_scene.name != "Battle":
		return false
	var ship = current_scene.player
	var fx = current_scene.effects
	if fragment == null:
		if ship == null or ship.class_id != "corvette":
			return _fail("requires --ship=corvette")
		fragment = Node3D.new()
		current_scene.add_child(fragment)
		frame = 1
		for i in fx.OPEN_SCARS + 1:
			fx.impact_scar(ship, PLATE, Vector3.RIGHT, Vector3.LEFT, AABB(), 2.0, 1.0)
		entry = fx._scars[ship]
		if entry.cuts.size() != fx.OPEN_SCARS or entry.cuts.has(0) or entry.materials.is_empty():
			return _fail("oldest aperture did not yield to a new breach")
	elif frame == 4:
		for i in fx.OPEN_SCARS + 1:
			var rendered: Color = entry.mm.get_instance_custom_data(i)
			if (rendered.g > 1.5) != entry.cuts.has(i):
				return _fail("rendered mark disagrees with aperture slots")
		for i in entry.mm.instance_count:
			fx.impact_scar(ship, PLATE, Vector3.RIGHT, Vector3.LEFT, AABB(), 0.68, 0.52)
		if not entry.cuts.is_empty() or not entry.materials.is_empty():
			return _fail("overwriting the last slot left a hole")
		# Transfer immediately. An interpolated MultiMesh read can still
		# describe the previous occupant of this slot.
		fx.impact_scar(ship, PLATE, Vector3.RIGHT, Vector3.LEFT, AABB(), 2.0, 1.0)
		if entry.cuts.size() != 1:
			return _fail("could not reopen a slot")
		fx._move_scars(ship, 1 << ship.structure.section_at(PLATE), fragment)
		if not entry.cuts.is_empty() or fragment.get_child_count() != 1:
			return _fail("scar transfer lost the detached surface")
		for i in ship.hull_mesh.mesh.get_surface_count():
			if ship.hull_mesh.get_surface_override_material(i) != null:
				return _fail("intact material was not restored")
	elif frame == 8:
		var marks: MultiMesh = fragment.get_child(0).multimesh
		if marks.instance_count != entry.mm.instance_count:
			return _fail("fragment lost marks")
		for i in marks.instance_count:
			if marks.get_instance_custom_data(i).g > 1.5:
				return _fail("fragment retained a live aperture")
		fx.impact_scar(ship, PLATE, Vector3.RIGHT, Vector3.LEFT, AABB(), 2.0, 1.0)
		fx.clear_all()
		if not fx._scars.is_empty() or not entry.materials.is_empty():
			return _fail("pool reset retained a material")
		# Containment can fail on the same tick that a section comes off.
		# No emitter should be anchored to a hull that's still rebuilding.
		var hull = ship.hull_tri
		ship.hull_tri = null
		ship._start_breach(ship.mod["reactor"], 1.23)
		fx._step_reactor_breaches(0.0)
		leaks = fx._breach_fx[ship].glow
		if leaks.get_child_count() != 0:
			return _fail("reactor lit an absent hull")
		ship.hull_tri = hull
		fx._step_reactor_breaches(0.0)
		if leaks.get_child_count() != 3:
			return _fail("corvette did not resolve three reactor leak surfaces")
		old_leak = weakref(leaks.get_child(0))
		var joint = ship.structure.joints[0]
		ship.structure.damage(joint, joint.hp, [])
		ship.structure.flush()
		fx._step_reactor_breaches(0.0)
		if old_leak.get_ref() != null and old_leak.get_ref().visible:
			return _fail("reactor still lit a superseded hull")
	elif frame == 14:
		if old_leak.get_ref() != null or not is_instance_valid(leaks) or leaks.get_child_count() == 0:
			return _fail("reactor leaks did not follow the rebuilt hull")
		for leak in leaks.get_children():
			if not ship.structure.has_section(ship.structure.section_at(leak.position)):
				return _fail("reactor leak remained on a missing section")
		ship.breach_timer = 0.0
		fx._step_reactor_breaches(0.0)
	elif frame == 16:
		if is_instance_valid(leaks) or fx._breach_fx.has(ship):
			return _fail("reactor effect survived the breach")
		print("Breach override, ring reuse, transfer, reactor leaks and cleanup passed.")
		quit()
	return false
