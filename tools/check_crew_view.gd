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
var ejecta: Node3D
var matte: SubViewport
var spray: TextureRect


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
		if not view.visible:
			view._open()
			if not view.visible:
				return _fail("crew view failed to open")
			view._span = 1.55
			return false
		if view._focus.buckled and not _check_seated_focus(view):
			return _fail("glove or visor left the seated focus range")
		if not _check_work_orbit(view):
			return _fail("work camera lost manual control or did not settle on the tool")
		view._span = 2.65
		# Use the normal launch path with a fixed exit and velocity so this
		# exercises the camera handoff independently of hull damage rolls.
		var ship = current_scene.player
		var member = view._focus
		if not _check_free_balance(ship):
			return _fail("visual balance lost continuity or changed the launch trajectory")
		if ship.class_id == "corvette" and not _check_neighbor(view, ship, member):
			return _fail("nearby patient lost suit detail after treatment")
		if ship.class_id == "corvette" and not _check_decks(view._deck, ship):
			return _fail("missing deck equipment, lift or cabin boundary")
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
			if is_instance_valid(ejecta) or is_instance_valid(spill) or is_instance_valid(bounce) or body._rig._close:
				return _fail("exterior lights or close-up rig survived closure")
			if is_instance_valid(matte) or is_instance_valid(spray):
				return _fail("handoff viewport or compositor survived closure")
			print("F6 handoff, suit silhouette, active light release and deferred cleanup passed.")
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
		var cabin: CrewRig = view._suits[body.member]
		if not view._bridge_active or not cabin.visible or not cabin._close:
			return _fail("lost the deck view during the close handoff")
		if view._viewport.render_target_update_mode != SubViewport.UPDATE_ALWAYS or not is_equal_approx(view._cam.fov, view._flight_cam.fov):
			return _fail("stale deck image or unmatched lenses during the handoff")
		matte = view._matte
		spray = view._spray
		if not spray.is_visible_in_tree() or not view._matched or matte.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
			return _fail("missing handoff compositor or suit mask")
		var progress: float = spray.material.get_shader_parameter(&"progress")
		if progress <= 0.0 or progress > body.seconds_clear() / 0.30:
			return _fail("the opening disappeared before the boots cleared it")
		if not _check_flight_orbit(view):
			return _fail("exterior orbit snapped, lost manual control or swung back through the hull")
		# Read back the rendered alpha. A valid camera mask can still
		# produce an empty image on the compatibility renderer.
		var silhouette := matte.get_texture().get_image()
		var bounds := silhouette.get_used_rect()
		if bounds.size.y < silhouette.get_height() * 0.35 or bounds.size.x > silhouette.get_width() * 0.85:
			return _fail("empty suit mask or deck scenery leaked into it")
		if not view._matte_cam.transform.is_equal_approx(view._cam.transform) or not is_equal_approx(view._matte_cam.fov, view._cam.fov):
			return _fail("suit mask camera drifted from the deck lens")
		ejecta = body.get_node_or_null(^"CabinEjecta")
		if ejecta == null or not ejecta.is_visible_in_tree():
			return _fail("missing exterior debris at handoff")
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


## Differentiate a free flight in the release frame, independently of
## limb response, to check both direction and magnitude of angular momentum.
func _check_momentum(model, spin: Vector3) -> bool:
	const DT := 0.01
	var launch := Vector3(spin.x, model.ROLL_INERTIA * spin.y, spin.z)
	var worst := 0.0
	for i in 120:
		var t := 0.15 * (i + 1)
		var parent := Basis(spin.normalized(), t * spin.length())
		var frame: Basis = parent * model._free_turn(spin, t)
		var before: Basis = Basis(spin.normalized(), (t - DT) * spin.length()) * model._free_turn(spin, t - DT)
		var after: Basis = Basis(spin.normalized(), (t + DT) * spin.length()) * model._free_turn(spin, t + DT)
		var delta := (after * before.transposed()).get_rotation_quaternion()
		var rate := Vector3(delta.x, delta.y, delta.z) / DT
		var momentum: Vector3 = rate + frame.y * (model.ROLL_INERTIA - 1.0) * rate.dot(frame.y)
		worst = maxf(worst, momentum.distance_to(launch))
	print("Free flight peak angular momentum error %.6f" % worst)
	return worst < 0.001


## Reconstruct the weighted center from rendered joints in the ballistic
## frame, including the displaced belt. Check that a reach or a kick does
## not propel the suit after clearing the hull.
func _suit_center(rig: CrewRig) -> Vector3:
	var pose := rig.transform
	var pack := rig._controls.transform * Vector3(0.0, 0.0, -0.08)
	var center := (pose.origin + pose * pack) * 0.27 + (pose * rig._helmet.position) * 0.09
	var bones := rig._palette
	for side in 2:
		center += (pose * rig._gloves[side].position) * 0.024
		for joint: int in [1, 3, 4]:
			var i := (5 * side + joint) * 3
			var p := Vector3(bones[i].w, bones[i+1].w, bones[i+2].w)
			var mass := 0.029 if joint == 1 else (0.068 if joint == 3 else 0.064)
			center += (pose * p) * mass
	return center


## Use a separate launch so the rendered handoff still closes while lit.
func _check_free_balance(ship) -> bool:
	var crew := CrewMember.new("Tester", "Engineer", Vector3.ZERO)
	var spin := Vector3(0.63, 0.47, 1.31)
	var model = load("res://scripts/crew_drift.gd")
	var drift = model.new(crew, ship, {
		"start": Vector3.ZERO, "exit": Vector3.RIGHT, "rotation": Basis.IDENTITY,
		"coast": Vector3.ZERO, "velocity": Vector3.RIGHT * 8.0, "spin": spin,
	})
	# This isolated sweep advances many poses in a single rendered frame.
	drift.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	current_scene.add_child(drift)
	drift.follow(true)
	var local_spin: Vector3 = model.UPRIGHT.transposed() * spin
	var last := Quaternion.IDENTITY
	var maximum := 0.0
	var valid := _check_momentum(model, local_spin)
	for axis: Vector3 in [Vector3.ZERO, Vector3.UP, Vector3.RIGHT]:
		valid = valid and model._free_turn(axis, 4.5).is_equal_approx(Basis.IDENTITY)
	var wrists := PackedVector3Array()
	var late_reach := Vector2.ZERO
	var held := 0
	var last_body := Quaternion.IDENTITY
	var last_hand := [Quaternion.IDENTITY, Quaternion.IDENTITY]
	var peak_rate := 0.0
	var low_rate := INF
	var offset := 0.0
	for i in 330:
		drift.step(1.0 / 30, Vector3.ZERO)
		# Sample in rig space: the overall tumble cannot count as a reach.
		if i == 210:
			for glove in drift._rig._gloves:
				wrists.append(glove.position)
		elif i > 210:
			for j in 2:
				var travel := wrists[j].distance_to(drift._rig._gloves[j].position)
				late_reach[j] = maxf(late_reach[j], travel)
		# The glove must stay at the side of the moving helmet, not
		# hover in world space as the wearer tumbles.
		var rig: CrewRig = drift._rig
		for j in 2:
			var palm_rotation: Quaternion = rig._gloves[j].basis.get_rotation_quaternion()
			if drift.age > 1.5:
				valid = valid and palm_rotation.angle_to(last_hand[j]) < 0.30
			last_hand[j] = palm_rotation
		var effort := rig.drift_clock(drift.age)
		if effort > 3.12 and effort < 4.22:
			var error := INF
			for j in 2:
				var palm: Vector3 = rig._gloves[j].transform * Vector3(0,-0.056,0.029)
				var cup := rig._helmet.transform * Vector3(-0.169 if j == 0 else 0.169,-0.007,-0.014)
				error = minf(error, palm.distance_to(cup))
			valid = valid and error < 0.012
			held += 1
		var visual: Transform3D = drift._rig.transform
		var trunk: Quaternion = (drift.basis * visual.basis).get_rotation_quaternion()
		if drift.seconds_clear() > 1.1:
			var rate := last_body.angle_to(trunk) * 30
			peak_rate = maxf(rate,peak_rate)
			low_rate = minf(rate,low_rate)
			offset = maxf(offset, _suit_center(rig).length())
		last_body = trunk
		# Bound the limb recoil relative to the torque-free rotation.
		# The latter progressively departs from the fixed launch axis.
		var free: Basis = model._free_turn(local_spin, drift.seconds_clear() - model.BOOTS_CLEAR)
		var rotation := (free.transposed() * visual.basis).get_rotation_quaternion()
		maximum = maxf(maximum, rotation.get_angle())
		valid = valid and rotation.angle_to(last) < 0.10 and visual.origin.length() < 0.22
		last = rotation
		if drift.seconds_clear() < 0.44:
			valid = valid and visual.is_equal_approx(Transform3D.IDENTITY)
		else:
			var expected: Basis = Basis(spin.normalized(), spin.length() * drift.age) * drift.UPRIGHT
			valid = valid and drift.basis.is_equal_approx(expected)
			valid = valid and drift.position.is_equal_approx(Vector3.RIGHT + drift.velocity * drift.seconds_clear())
	# Dropping the close-up should release its balancing layer without
	# resetting the tumble. Reacquiring the same instant restores it.
	var tracked: Transform3D = drift._rig.transform
	drift.follow(false)
	drift.step(0.0, Vector3.ZERO)
	var coast: Basis = model._free_turn(local_spin, drift.seconds_clear() - model.BOOTS_CLEAR)
	valid = valid and drift._rig.transform.is_equal_approx(Transform3D(coast, Vector3.ZERO))
	drift.follow(true)
	drift.step(0.0, Vector3.ZERO)
	valid = valid and tracked.is_equal_approx(drift._rig.transform)
	print("Free flight angular speed %.3f–%.3f rad/s, peak recoil %.3f rad" % [low_rate,peak_rate,maximum])
	print("Free flight peak centroid offset %.5f mm" % (offset * 1000.0))
	drift.free()
	valid = valid and offset < 0.00001 and peak_rate < 3.0
	valid = valid and held > 27 and peak_rate - low_rate > 0.40
	return valid and maximum > 0.05 and maximum < 0.33 and minf(late_reach.x, late_reach.y) > 0.35


## Check the full automatic orbit without delaying the live light cleanup.
func _check_flight_orbit(view) -> bool:
	var original: float = view._angle
	var start: Vector3 = body._rotation * view._deck_direction(false, 0.0)
	var previous := start
	var valid := true
	for frame in 331:
		var t := frame / 30.0
		var dir: Vector3 = view._flight_direction(body, t, 0.0)
		# After clearing the hull, turn slowly enough to read a
		# tumbling figure against the moving horizon.
		var limit := 18.0 if t >= 4.2 else 90.0
		valid = valid and dir.is_normalized() and previous.angle_to(dir) < deg_to_rad(limit / 30.0)
		if body.outward().dot(dir) < 0.0:
			valid = valid and body.velocity.distance_to(body._coast) * t > view._span * 1.18
		previous = dir
	valid = valid and start.angle_to(previous) > 0.28
	for i in range(-81, 82):
		view._angle = i * 0.01
		var dir: Vector3 = view._flight_direction(body, 6.0, 0.0)
		if i > -81:
			valid = valid and previous.signed_angle_to(dir, body.deck_up()) * view._orbit_sign > 0.0
		previous = dir
	view._angle = original
	return valid


func _check_neighbor(view, ship, member: CrewMember) -> bool:
	var patient: CrewMember = ship.crew[1] if ship.crew[1] != member else ship.crew[0]
	var pos := patient.pos
	var belted := patient.buckled
	var down := patient.unconscious
	var task := member.task
	var jobs: Dictionary = ship.crew_sys._job_target
	var assigned := jobs.has(member)
	var previous: Variant = jobs.get(member)
	patient.pos = member.pos + Vector3(0.15, -0.91, 0)
	patient.buckled = false
	patient.unconscious = true
	jobs[member] = patient
	member.task = "triage"
	view._process(1.0 / 30.0)
	var suit: CrewRig = view._suits[patient]
	var valid := suit.visible and suit._close
	member.task = "station"
	jobs.erase(member)
	view._process(1.0 / 30.0)
	valid = valid and suit.visible and suit._close
	patient.pos += Vector3.BACK
	view._process(1.0 / 30.0)
	valid = valid and not suit.visible and not suit._close
	member.task = task
	if assigned:
		jobs[member] = previous
	patient.pos = pos
	patient.buckled = belted
	patient.unconscious = down
	return valid


## Keep the camera on the useful side of the lever and above the roller.
## Sweeping the mouse must always turn the lens in the same direction.
func _check_work_orbit(view) -> bool:
	var rig := CrewRig.new("engineer", 4, "MCRN")
	view._viewport.add_child(rig)
	rig.set_closeup(true)
	var original: float = view._angle
	var valid := true
	for job in ["brace_joint", "seal", "repair"]:
		rig.aboard(Vector3.ZERO, Vector3.ZERO, "station", false, 0.75, 0.0, 1.0/30, false)
		for i in 60:
			rig.aboard(Vector3.ZERO, Vector3.ZERO, job, false, 0.75, i/30.0, 1.0/30, false)
			var previous: Vector2 = view._work_orbit
			view._compose_work(rig, true, null, 1.0/30)
			valid = valid and view._work_orbit.distance_to(previous) < deg_to_rad(29.0) / 30.0
		if job == "brace_joint":
			valid = valid and view._work_orbit.x > 0.3
		elif job == "seal":
			valid = valid and view._work_orbit.y > 0.25
		var last := -INF
		for i in range(-81, 82):
			view._angle = i * 0.01
			var dir: Vector3 = view._deck_direction(false, 1.0)
			var yaw := atan2(dir.y, dir.x)
			valid = valid and yaw > last and absf(yaw) <= 0.811
			# Even at the wide end the observer should remain below
			# the ceiling, on the shoulder chosen with the mouse.
			var wide: Vector3 = view._standing_direction(dir, 3.9, 0.52)
			valid = valid and wide.is_normalized() and 0.52 - wide.z * 3.9 < 0.941
			valid = valid and absf(atan2(wide.y,wide.x) - yaw) < 0.0001
			last = yaw
		# A brief stop between tasks should not reset to a centred portrait.
		var bearing: Vector2 = view._work_orbit
		for i in 28:
			rig.aboard(Vector3.ZERO, Vector3.ZERO, "station", false, 0.75, 2.0+i/30.0, 1.0/30, false)
			view._compose_work(rig, true, null, 1.0/30)
		valid = valid and view._work_orbit.dot(bearing) > 0.25 * bearing.length_squared()
		view._compose_work(rig, true, null, 12.0)
		valid = valid and view._work_orbit.length() < 0.002
	view._angle = original
	view._compose_work(rig, false, null, 0.0)
	rig.free()
	return valid and view._work_orbit.is_zero_approx() and view._work_aim.is_zero_approx()


func _check_seated_focus(view) -> bool:
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return true
	var lens: CameraAttributesPractical = view._lens
	if not lens.dof_blur_near_enabled or not lens.dof_blur_far_enabled:
		return false
	var rig: CrewRig = view._suits[view._focus]
	var local: Transform3D = view._cam.transform.affine_inverse() * rig.transform
	for point in [rig._helmet.position + rig._helmet.basis.z * 0.123,
			rig._gloves[0].position, rig._gloves[1].position]:
		var depth: float = -(local * point).z
		if depth < lens.dof_blur_near_distance or depth > lens.dof_blur_far_distance:
			return false
	return true


## Exercise all three bay types in the same view without moving a real
## crew member or starting a leak before the handoff.
func _check_decks(deck, ship) -> bool:
	var observer := CrewMember.new("Tester", "Pilot", Vector3.ZERO)
	var bays: Array = []
	for id in ["quarters", "drive", "cic"]:
		observer.section_idx = ship.structure.layout.module_section[id]
		deck.station(observer.pos, false, 1.0, false)
		deck.atmosphere(ship.crew_sys, observer, null, 0.0, Transform3D.IDENTITY)
		if deck._equipment.mesh == null or deck._equipment.mesh in bays or not deck._ports.visible:
			return false
		bays.append(deck._equipment.mesh)
	# Just before the aisle rebases, the edge of a side orbit looks
	# along the last visible row. Test both ends and the floor under
	# the camera against the rendered surfaces, including the return.
	var walls: TriangleMesh = deck.mesh.generate_triangle_mesh()
	var floor_mesh: TriangleMesh = deck._floor.mesh.generate_triangle_mesh()
	for side: float in [-1.0, 1.0]:
		var eye := Vector3(2.0 * side, 1.34, 6.4)
		for height: float in [0.15, 1.34, 2.65]:
			if walls.intersect_segment(eye, Vector3(12.0 * side, height, 5.7)).is_empty():
				return false
		if walls.intersect_segment(eye, eye + Vector3.BACK * 6.0).is_empty():
			return false
		if floor_mesh.intersect_segment(eye, eye + Vector3(0, -2, -0.4)).is_empty():
			return false
	var local: Basis = ship.sim_basis.transposed()
	var v: Vector3 = local * ship.velocity
	var up := local * Vector3.UP
	var motion: Vector4 = deck._finish.get_shader_parameter(&"motion")
	var attitude: Vector4 = deck._finish.get_shader_parameter(&"attitude")
	if not motion.is_equal_approx(Vector4(v.x, v.y, v.z, ship.ang_vel.length())):
		return false
	if not attitude.is_equal_approx(Vector4(up.x, up.y, up.z, ship.g_load)):
		return false
	deck.station(observer.pos, false, 1.0, true)
	return not deck._ports.visible and not deck._equipment.visible
