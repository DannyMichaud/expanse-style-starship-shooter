extends SceneTree
## Check the visible suit joints against the collar, tool and deck.
## godot --headless -s tools/check_crew_contact.gd

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var member := CrewMember.new("Patient", "crew", Vector3.ZERO)
	member.unconscious = true
	var patient := CrewRig.new("crew", 1, "MCRN")
	var helper := CrewRig.new("engineer", 4, "MCRN")
	root.add_child(patient)
	root.add_child(helper)
	patient.set_closeup(true, member)
	helper.set_closeup(true)
	helper.assisting = true
	var failed := false
	for side: float in [-1.0, 1.0]:
		for hz: int in [30, 60, 120]:
			if not _fit_collar(helper, patient, side, hz):
				push_error("Collar contact failed on side %d at %d Hz" % [side, hz])
				failed = true
			if not _support_patient(helper, patient, side, hz):
				push_error("Patient support failed on side %d at %d Hz" % [side, hz])
				failed = true
		for item in ["triage", "transfer"]:
			if not _draw_tool(patient, side, item):
				push_error("Lost grip, belt attachment or contact cue during " + item)
				failed = true
	if not _switch_patient(helper, patient):
		push_error("Helper did not stow the reader and switch hands for the second patient")
		failed = true
	helper.free()
	patient.free()
	if not _release_tester():
		push_error("Fingers should open before the wrists leave the tester")
		failed = true
	if not _roller_layers():
		push_error("Repair sheet must sit above the backing on the roller contact plane")
		failed = true
	for job in ["brace_joint", "seal", "repair"]:
		if not _fixture(job):
			push_error("Deck fixture moved with the operator or snapped into place during " + job)
			failed = true
	for hz: int in [30, 60, 120]:
		if not _handoff(hz):
			push_error("Lost stance or grip during tool exchange at %d Hz" % hz)
			failed = true
		if not _turns(hz):
			push_error("Turn motion or boot contact failed at %d Hz" % hz)
			failed = true
		if not _departure(hz):
			push_error("Arm release or recovery step failed at %d Hz" % hz)
			failed = true
		if not _walk(hz, 0.55, true):
			push_error("Lost footing while thrust changed at %d Hz" % hz)
			failed = true
		for g: float in [0.55, 2.8]:
			if not _walk(hz, g):
				push_error("Boot contact failed at %.2f g and %d Hz" % [g, hz])
				failed = true
			if not _ratchet(hz, g):
				push_error("Lever grip or weight transfer failed at %.2f g and %d Hz" % [g, hz])
				failed = true
	quit(1 if failed else 0)


func _draw_tool(patient: CrewRig, side: float, item: String) -> bool:
	var rig := CrewRig.new("engineer", 4, "MCRN")
	root.add_child(rig)
	rig.set_closeup(true)
	rig.assisting = item == "transfer"
	var offset := Vector3(0.15, -0.91 * side, 0.0)
	rig.partner_offset = offset
	var hand := rig._gloves[0 if side > 0.0 else 1]
	var handle := Vector3.UP * 0.157 if rig.assisting else CrewRig.Work.GRIP_L
	var belt := Vector3.ZERO
	var drift := 0.0
	var gap := 0.0
	var draws := 0
	var returns := 0
	var rubs := 0
	var previous := ""
	for i in 350:
		var t := i / 60.0
		var active := i > 20 and i < 288
		var job := ("patch_suit" if rig.assisting else item) if active else "station"
		patient.aboard(offset, offset, "down", false, 0.75, t, 1.0/60.0, false)
		rig.aboard(Vector3.ZERO, Vector3.ZERO, job, false, 0.75, t, 1.0/60.0, false, patient if active else null)
		if rig._tester == null or not rig._tester.visible or rig.tester_stroke >= 0.0:
			rig.free()
			return false
		var hips := (_joint(rig._palette, 6) + _joint(rig._palette, 21)) * 0.5
		if i == 0:
			belt = rig._tester.position - hips
		drift = maxf(drift, belt.distance_to(rig._tester.position - hips))
		if rig.work_contact == "glove_rub" and previous != rig.work_contact:
			rubs += 1
		previous = rig.work_contact
		if rig._work >= 0.32 and rig._work < 1.0:
			var center := hand.transform * CrewRig.Glove.GRIP
			gap = maxf(gap, center.distance_to(rig._duty.transform * handle))
			if active:
				draws += 1
			else:
				returns += 1
	rig.free()
	print("%s side %d, belt drift %.3f mm, grip gap %.3f mm, contact cues %d" %
		[item, side, drift * 1000, gap * 1000, rubs])
	return drift < 0.001 and gap < 0.001 and draws >= 30 and returns >= 20 and rubs == 1


func _roller_layers() -> bool:
	const Parts = preload("res://scripts/close_mesh.gd")
	const Work = preload("res://scripts/suit_work.gd")
	var base := Parts.new()
	Work._roller(base, Parts.new(), Parts.new())
	var backing := -INF
	var sheet := -INF
	for i in base._v.size():
		var v := base._v[i]
		if v.x < -0.21 or absf(v.z) > 0.12:
			continue
		if is_equal_approx(base._c[i].a, Parts.TREAD):
			backing = maxf(backing, v.y)
		if is_equal_approx(base._c[i].a, Parts.RUBBER):
			sheet = maxf(sheet, v.y)
	return is_zero_approx(sheet) and is_finite(backing) and sheet - backing > 0.003


func _fixture(job: String) -> bool:
	var rig := CrewRig.new("engineer", 4, "MCRN")
	root.add_child(rig)
	rig.set_closeup(true)
	var start := Vector3(2.0, 1.5, -3.0)
	var dt := 1.0 / 60.0
	rig.aboard(start, start, "station", false, 0.75, 0.0, dt, false)
	var mount := rig.transform
	var off_axis := 0.0
	var rise := 0.0
	var initial := Vector3.ZERO
	var last := 0.0
	var jump := 0.0
	var lowest := INF
	var last_opening := 0.0
	var widest := 0.0
	var opening_jump := 0.0
	for frame in range(1, 122):
		var walking := frame > 60
		var at := start + Vector3.UP * maxf(0, frame-60) * dt
		rig.aboard(at, start + Vector3.UP * 5, "transit" if walking else job,
			false, 0.75, frame * dt, dt, false)
		if rig._duty == null or not rig._duty.visible:
			break
		# Check the width exposed at deck level, including the first
		# frame of the job. The moving mast alone can hide a popping sill.
		var sill := rig._duty._sill
		var opening := sill.scale.x if sill.visible else 0.0
		widest = maxf(widest, opening)
		opening_jump = maxf(opening_jump, absf(opening - last_opening))
		last_opening = opening
		var fixture := mount.affine_inverse() * rig.transform * rig._duty.transform
		var base := fixture.origin
		# The lowest collar carries the sole plate. Check it directly
		# even while the operator is translating and turning away.
		var sole := fixture * rig._duty._mast[0].transform
		off_axis = maxf(off_axis, sole.origin.length())
		lowest = minf(lowest, (fixture * rig._duty.mesh.get_aabb()).position.y)
		var moving := rig._duty._moving
		lowest = minf(lowest, (fixture * moving.transform * moving.mesh.get_aabb()).position.y)
		for stage in rig._duty._ram:
			lowest = minf(lowest, (fixture * stage.transform * stage.mesh.get_aabb()).position.y)
		if frame == 1:
			initial = base
		else:
			jump = maxf(jump, absf(base.y - last))
		if frame == 60:
			rise = base.y - initial.y
		last = base.y
		if walking:
			off_axis = maxf(off_axis, Vector2(base.x - initial.x, base.z - initial.z).length())
	var stowed := rig._duty != null and not rig._duty.visible
	# The base stays at deck level, so only the four sliding joints
	# contribute stroke. Allow one frame of motion at either end.
	var stroke := (rig._duty._pitch - 0.025) * (CrewRig.Work.STAGES - 1)
	rig.free()
	print("%s stroke %.2f m, base drift %.3f mm, floor clearance %.1f mm" %
		[job, rise, off_axis * 1000.0, (lowest+0.94)*1000])
	return (stowed and off_axis < 0.001 and rise > 0.60 and absf(rise-stroke) < 0.03 and lowest > -0.94
		and absf(last - initial.y) < 0.02 and jump < 0.06
		and widest > 0.99 and opening_jump < 0.5 and last_opening < 0.1)


func _release_tester() -> bool:
	var rig := CrewRig.new("engineer", 4, "MCRN")
	root.add_child(rig)
	rig.set_closeup(true)
	var initial := 0.0
	var separation := INF
	var opening := INF
	var extension := INF
	for phase: float in [0.01, 0.70]:
		# Sample both ends of the piston travel during a forward ejection.
		rig.aboard(Vector3.ZERO, Vector3.ZERO, "repair", false, 0.75, 0.0, 1.0/60.0, false)
		rig._testing_time = phase
		rig.pose(5.0, "repair", false)
		var launch := rig.transform
		for frame in 3:
			var t := frame / 30.0
			rig.transform = launch * Transform3D(Basis(Vector3.UP, -1.2*t), Vector3.BACK * (9.0*t*t))
			rig.pose(t, "adrift", false)
			for i in 2:
				var side := i * 2.0 - 1.0
				var hand := rig._gloves[i]
				var x := side * CrewRig.Tester.GRIP + i * rig._pump.position.x
				var handle := rig._tester.transform * Vector3(x, 0, 0)
				var gap := handle.distance_to(hand.transform * CrewRig.Glove.GRIP)
				if frame < 2:
					initial = maxf(initial, gap)
				else:
					separation = minf(separation, gap)
				var digits := hand.get_child(0) as Skeleton3D
				for finger in 4:
					var base := CrewRig.Glove.knuckle(side, finger)
					var lengths: Vector3 = CrewRig.Glove.LENGTHS[finger]
					var tip := base + Vector3.DOWN * (lengths.x + lengths.y + lengths.z)
					var bent := digits.get_bone_pose(3 + 3*finger) * tip
					if frame == 1 and finger == 0:
						opening = minf(opening, base.y - bent.y)
					if frame == 2:
						extension = minf(extension, base.y - bent.y)
	rig.free()
	print("Tool release at 33/67 ms, wrist gaps %.1f/%.1f mm, index %.1f mm, shortest digit %.1f mm" %
		[initial * 1000, separation * 1000, opening * 1000, extension * 1000])
	return initial < 0.01 and separation > 0.04 and opening > 0.04 and extension > 0.055


func _joint(p: PackedVector4Array, i: int) -> Vector3:
	return Vector3(p[i].w, p[i+1].w, p[i+2].w)


func _ratchet(hz: int, g: float) -> bool:
	var rig := CrewRig.new("engineer", 4, "MCRN")
	root.add_child(rig)
	rig.set_closeup(true)
	var boots := [Vector3.INF, Vector3.INF]
	var gap := 0.0
	var flex := 0.0
	var high := -INF
	var low := INF
	var initial := -INF
	var lead := 0.0
	var cycles := 0
	var returning := false
	var leftmost := INF
	var rightmost := -INF
	var descending := Basis.IDENTITY
	var recovery := 0.0
	var last_y := INF
	var pickup := INF
	var lift := 0.0
	for i in 6 * hz:
		var t := float(i) / hz
		rig.aboard(Vector3.ZERO, Vector3.ZERO, "station" if i == 0 else "brace_joint",
			false, g, t, 1.0 / hz, false)
		var duty := rig._duty
		if rig._work < 1.0:
			if duty == null or not duty.visible or duty.position.y < -0.001:
				continue
			# Once the mast seats, both grips must be secured before
			# the operator lifts the handle into the first stroke.
			var handle := duty.transform * duty._moving.transform * CrewRig.Work.LEVER
			var support := duty.transform * Vector3(0.266,0.354,0.402)
			var hand := rig._gloves[0]
			var error := maxf(handle.distance_to(hand.transform * CrewRig.Glove.GRIP),
				support.distance_to(rig._gloves[1].transform * CrewRig.Glove.GRIP))
			var fingers := hand.get_child(0) as Skeleton3D
			var knuckle := CrewRig.Glove.knuckle(-1.0,0)
			var lengths: Vector3 = CrewRig.Glove.LENGTHS[0]
			var tip := fingers.get_bone_pose(3) * (knuckle + Vector3.DOWN*(lengths.x + lengths.y + lengths.z))
			if error < 0.001 and knuckle.y - tip.y < 0.02:
				pickup = minf(pickup, handle.y)
				lift = maxf(lift, handle.y - pickup)
			elif is_finite(pickup):
				# A momentary touch during the approach is insufficient.
				pickup = INF
				lift = 0.0
			continue
		var p := rig._palette
		# Look for the beginning of a squat before the first bar motion.
		var hips := (_joint(p,6) + _joint(p,21)) * 0.5
		var bar := duty.transform * duty._moving.transform * CrewRig.Work.LEVER
		# Compare the visible pose at the same bar height on the way
		# down and back up. A rigid reversal would retrace the stroke.
		leftmost = minf(leftmost, hips.x)
		rightmost = maxf(rightmost, hips.x)
		var pivot := CrewRig.Work.PIVOT.y
		if cycles == 0 and bar.y <= pivot and last_y > pivot:
			descending = rig._helmet.basis
		elif cycles == 1 and bar.y > pivot and last_y <= pivot:
			recovery = descending.get_rotation_quaternion().angle_to(rig._helmet.quaternion)
		last_y = bar.y
		if cycles == 0 and bar.y > 0.428:
			initial = maxf(initial, hips.y)
			lead = maxf(lead, initial - hips.y)
		if duty.contact == "brace_ratchet" and not returning:
			cycles += 1
		returning = duty.contact == "brace_ratchet"
		high = maxf(high, rig._controls.position.y)
		low = minf(low, rig._controls.position.y)
		for j in 2:
			var glove := rig._gloves[j]
			var handle := bar if j == 0 else duty.transform * Vector3(0.266,0.354,0.402)
			gap = maxf(gap, handle.distance_to(glove.transform * CrewRig.Glove.GRIP))
			var forearm := _joint(p,3 + 15*j) - glove.position
			flex = maxf(flex, forearm.angle_to(glove.basis.y))
			var ankle := _joint(p,12 + 15*j)
			if not boots[j].is_finite():
				boots[j] = ankle
			gap = maxf(gap, ankle.distance_to(boots[j]))
	rig.free()
	print("Ratchet %.2f g at %d Hz, gap %.3f mm, wrist %.1f deg, chest travel %.1f mm, hip lead %.1f mm" %
		[g,hz,gap * 1000,rad_to_deg(flex),(high - low) * 1000,lead * 1000])
	print("  Lateral weight transfer %.1f mm, return angle %.1f deg" % [1000*(rightmost-leftmost), rad_to_deg(recovery)])
	print("  Lever lift after grip %.1f mm" % [1000*lift])
	return (lift > 0.18 and cycles >= 2 and gap < 0.001 and flex < deg_to_rad(32.0) and high - low > 0.165 and lead > 0.01
		and rightmost - leftmost > 0.12 and recovery > deg_to_rad(8.0))


func _handoff(hz: int) -> bool:
	var rig := CrewRig.new("engineer", 4, "MCRN")
	root.add_child(rig)
	rig.set_closeup(true)
	var planted := [Vector3.ZERO,Vector3.ZERO]
	var drift := 0.0
	var gap := 0.0
	var engaged := 0
	var lean := INF
	var carry := INF
	# Keep the preceding grip side loaded through two short pauses.
	# Check each ankle through release, waiting and the next reach.
	for i in 6*hz:
		var t := float(i) / hz
		var job := "station"
		if t < 1.25:
			job = "patch_suit"
		elif t >= 2.15 and t < 3.95:
			job = "brace_joint"
		elif t >= 4.85:
			job = "seal"
		rig.aboard(Vector3.ZERO,Vector3.ZERO,job,false,1.58+1.04*sin(t*2.5),t,1.0/hz,false)
		if (t >= 2.0 and t < 2.15) or (t >= 4.7 and t < 4.85):
			lean = minf(lean,rig._controls.basis.y.z)
			carry = minf(carry,rig._gloves[0].position.z - rig._controls.position.z)
		for j in 2:
			var ankle := _joint(rig._palette,12 + 15*j)
			if i == 0:
				planted[j] = ankle
			drift = maxf(drift,ankle.distance_to(planted[j]))
			if job == "brace_joint" and rig._work == 1.0:
				var duty := rig._duty
				var bar := duty._moving.transform * CrewRig.Work.LEVER if j == 0 else Vector3(0.266,0.354,0.402)
				gap = maxf(gap,(duty.transform * bar).distance_to(rig._gloves[j].transform * CrewRig.Glove.GRIP))
				engaged += 1
	rig.free()
	print("Hand-off %d Hz, drift %.3f mm, grip %.3f mm, lean %.3f, carry %.3f m, contacts %d" %
		[hz, drift*1000, gap*1000, lean, carry, engaged])
	return drift < 0.001 and gap < 0.001 and lean > 0.06 and carry > 0.21 and engaged >= hz


func _departure(hz: int) -> bool:
	# Enter the station on foot so the reversal starts on the same
	# support leg as the corridor shot. Turn while both hands are
	# still loaded, then double back with the pack on the outside.
	var rig := CrewRig.new("engineer", 4, "MCRN")
	root.add_child(rig)
	rig.set_closeup(true)
	var dt := 1.0/hz
	var site := Vector3.RIGHT*4.235
	var route := site
	var width := INF
	var clearance := INF
	var tread := INF
	var reach := 0.0
	var grip := false
	var prior: Array[Vector3] = []
	var peak := Vector4.ZERO
	var span := 0.0
	for frame in 9*hz:
		var t := dt*frame
		if t < 5.5:
			var task := "transit" if t < 4.067 else "brace_joint"
			rig.aboard(site*minf(t*0.25,1.0),site,task,false,0.75,t,dt,false)
			if rig._work < 1.0:
				continue
			var bar := rig._duty.transform * rig._duty._moving.transform * CrewRig.Work.LEVER
			grip = bar.distance_to(rig._gloves[0].transform * CrewRig.Glove.GRIP) < 0.001
		else:
			var elapsed := t-5.5
			var direction := Vector3.UP if elapsed < 1.36 else Vector3.DOWN
			route += direction*(0.96+0.24*sin(elapsed*3.7))*dt
			rig.aboard(route,route+direction*2.0,"transit",false,1.3+0.72*sin(elapsed*2.0),t,dt,false)
		var p := rig._palette
		width = minf(width,_joint(p,24).x-_joint(p,9).x)
		clearance = minf(clearance,_joint(p,12).distance_to(_joint(p,27)))
		if t >= 6.86:
			span = maxf(span,_joint(p,12).distance_to(_joint(p,27)))
		var soles := PackedVector3Array()
		for side in 2:
			var i := 15*side
			var ankle := _joint(p,i+12)
			var up := Vector3(p[i+13].x,p[i+13].y,p[i+13].z)
			var forward := Vector3(p[i+14].x,p[i+14].y,p[i+14].z)
			soles.append(ankle-0.067*up-0.085*forward)
			soles.append(ankle-0.067*up+0.193*forward)
			reach = maxf(reach,ankle.distance_to(_joint(p,i+6)))
			# The wrist alone misses a flip of the elbow plane.
			var points := [rig._gloves[side].position,_joint(p,i+3),ankle,_joint(p,i+9)]
			for j in 4:
				var slot := 4*side+j
				var world: Vector3 = rig.transform*points[j]
				if slot == prior.size():
					prior.append(world)
				if t >= 5.5:
					peak[j] = maxf(peak[j],prior[slot].distance_to(world)/dt)
				prior[slot] = world
		# Check the toe against the opposite heel, including tread
		# width. Separated ankles can still hide overlapping boots.
		var pair := Geometry3D.get_closest_points_between_segments(soles[0],soles[1],soles[2],soles[3])
		tread = minf(tread,pair[0].distance_to(pair[1])-0.13)
	rig.free()
	print("Departure %d Hz, peak wrist %.2f elbow %.2f boot %.2f m/s, knee width %.3f m, ankles %.3f m" %
		[hz,peak.x,peak.y,peak.z,width,clearance])
	# An overlong recovery can whip the knee through even while
	# the boot itself stays within its speed limit.
	print("  Tread clearance %.1f mm, reversal span %.3f m, peak knee %.2f m/s" % [1000*tread,span,peak.w])
	return grip and peak.x < 6.0 and peak.y < 6.0 and peak.z < 6.8 \
		and peak.w < 5.8 and span < 0.78 and width > 0.21 and clearance > 0.18 and tread > 0.0 and reach < 0.814


func _turns(hz: int) -> bool:
	var rig := CrewRig.new("engineer", 4, "MCRN")
	root.add_child(rig)
	rig.set_closeup(true)
	var planted := [Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF]
	var drift := 0.0
	var floor_error := 0.0
	var contacts := 0
	var peak_rate := 0.0
	var head_rate := 0.0
	var boot_speed := 0.0
	var glove_speed := 0.0
	var feet := [Vector3.ZERO,Vector3.ZERO]
	var hands := [Vector3.ZERO,Vector3.ZERO]
	var lead := 0.0
	var outside := 0.0
	var reach := 0.0
	var separation := INF
	var at := Vector3.ZERO
	var dt := 1.0 / hz
	for frame in 6*hz:
		var t := dt*frame
		# Take two corners in opposite directions and then reverse
		# in the aisle. Change speed and load on entry and exit.
		var direction := Vector3.RIGHT
		if t >= 4.0:
			direction = Vector3.LEFT
		elif t >= 1.0 and t < 2.5:
			direction = Vector3.UP
		var previous := rig.basis.z
		var gaze := rig.basis * rig._helmet.basis.z
		at += direction * (0.96 + 0.24*sin(t*3.7)) * dt
		rig.aboard(at,at+direction*2.0,"transit",false,1.3+0.72*sin(t*2.0),t,dt,false)
		var p := rig._palette
		var lowest := INF
		if frame > 0:
			peak_rate = maxf(peak_rate,previous.angle_to(rig.basis.z)/dt)
			head_rate = maxf(head_rate,gaze.angle_to(rig.basis * rig._helmet.basis.z)/dt)
		if t > 1.0 and t < 1.3:
			lead = maxf(lead,-rig._helmet.basis.z.x)
			outside = maxf(outside,-rig._controls.basis.y.x)
		separation = minf(separation,_joint(p,12).distance_to(_joint(p,27)))
		for side in 2:
			var i := 12 + side*15
			var ankle := _joint(p,i)
			# A planted foot can pass the drift check while its partner
			# snaps through an implausibly fast recovery on a reversal.
			var foot := rig.transform*ankle
			var hand := rig.transform*rig._gloves[side].position
			if frame > 0:
				boot_speed = maxf(boot_speed,foot.distance_to(feet[side])/dt)
				glove_speed = maxf(glove_speed,hand.distance_to(hands[side])/dt)
			feet[side] = foot
			hands[side] = hand
			reach = maxf(reach, ankle.distance_to(_joint(p,i-6)))
			var up := Vector3(p[i+1].x,p[i+1].y,p[i+1].z)
			var ahead := Vector3(p[i+2].x,p[i+2].y,p[i+2].z)
			for end in 2:
				var lug := ankle - 0.123*up + ahead*(-0.085 if end == 0 else 0.193)
				lowest = minf(lowest, lug.y - 0.065*absf(p[i].y))
				var slot := side*2+end
				if lug.y > -0.939999:
					planted[slot] = Vector3.INF
				elif planted[slot].is_finite():
					drift = maxf(drift, planted[slot].distance_to(rig.transform*lug))
				else:
					planted[slot] = rig.transform*lug
					contacts += 1
		floor_error = maxf(floor_error,absf(lowest + 0.94))
	var settled := rig.basis.z.dot(Vector3.LEFT) > 0.999
	rig.free()
	print("Turn %d Hz, %d contacts, drift %.3f mm, floor error %.3f mm, rate %.2f, lead %.2f, bank %.2f, reach %.3f, separation %.3f" %
		[hz, contacts, drift*1000.0, floor_error*1000.0, peak_rate, lead, outside, reach, separation])
	print("  Peak helmet speed %.2f rad/s, boot %.2f m/s, glove %.2f m/s" % [head_rate,boot_speed,glove_speed])
	return settled and drift < 0.001 and floor_error < 0.0001 and peak_rate < 5.3 and head_rate < 7.5 and contacts >= 20 \
		and boot_speed < 6.8 and glove_speed < 6.4 \
		and lead > 0.45 and outside > 0.10 and reach < 0.814 and separation > 0.14


func _walk(hz: int, g: float, variable := false) -> bool:
	var rig := CrewRig.new("engineer", 4, "MCRN")
	root.add_child(rig)
	rig.set_closeup(true)
	var planted := [Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF]
	var drift := 0.0
	var floor_error := 0.0
	var extension := PI
	var flexion := 0.0
	var clearance := INF
	var support := INF
	var torso_pitch := 0.0
	var lean_min := INF
	var lean_max := -INF
	var yaw_min := INF
	var yaw_max := -INF
	var heel_strikes := Vector2i.ZERO
	var push_offs := Vector2i.ZERO
	var previous_toe := Vector2.ZERO
	var head_min := INF
	var head_max := -INF
	var bank := 0.0
	var wrist_min := Vector2(INF,INF)
	var wrist_max := Vector2(-INF,-INF)
	var arm_lead := INF
	var ankle_roll := Vector2.ZERO
	var shortest := INF
	var longest := 0.0
	var last_contact := INF
	var last_heel := INF
	var quickest := INF
	var slowest := 0.0
	var brake_height := 0.0
	var descent := 0.0
	var chest_at_sink := 0.0
	var follow_through := 0.0
	var narrowest := INF
	var widest := 0.0
	var stop_width := INF
	var samples := 0
	var strap_time := 0.0
	var strap_error := 0.0
	var strap_angle := 0.0
	var brake_rate := 0.0
	var site := Vector3.RIGHT * (4.235 if variable else 4.544)
	for frame in 6 * hz:
		var t := float(frame) / hz
		# Stop to press the tester or deploy the brace, then walk on
		# from staggered feet. The brace arrives just after braking.
		var testing := t >= (4.067 if variable else 4.0) and t < 5.0
		var task := ("brace_joint" if variable else "repair") if testing else "transit"
		var at := site * 0.25 * (t - clampf(t - 4.0, 0.0, 1.0))
		# Vary thrust in the middle of a step, including during braking.
		var thrust := 1.68 + 1.12*sin(2.0*t) if variable else g
		var sight := rig._helmet.basis.z
		rig.aboard(at, site if t < 5.0 else site * 2.0, task, false, thrust, t, 1.0 / hz, false)
		var p := rig._palette
		var lowest := INF
		# Measure the belt drop and the shoulder follow-through separately.
		# The pack should still be travelling when the legs arrest the hips.
		if t >= 4.0 and t < 4.46:
			brake_rate = maxf(brake_rate,sight.angle_to(rig._helmet.basis.z)*hz)
			var belt := 0.5*(_joint(p,6)+_joint(p,21))
			if frame == 4*hz:
				brake_height = belt.y
			var chest := (rig.transform * rig._controls.position).x
			if brake_height-belt.y > descent:
				descent = brake_height-belt.y
				chest_at_sink = chest
				follow_through = 0.0
			follow_through = maxf(follow_through,chest-chest_at_sink)
		if t >= 4.15 and t < 4.5:
			stop_width = minf(stop_width, _joint(p,24).x - _joint(p,9).x)
		if t > 0.6 and t < 3.6:
			# The engineer settles the left strap. Measure contact in
			# the chest frame over several frames of a moving stride.
			if rig._strap == 1.0:
				var slide := rig._controls.transform * Vector3(-0.126,0.084,0.186)
				var glove := rig._gloves[0]
				strap_time += 1.0/hz
				strap_error = maxf(strap_error,slide.distance_to(glove.transform * CrewRig.Glove.GRIP))
				strap_angle = maxf(strap_angle,glove.basis.y.angle_to(_joint(p,3)-glove.position))
			# The pack moves forward with the stride even when the helmet
			# stays level. Measure pitch independently of side-to-side roll.
			var tilt := asin(rig._controls.basis.y.z)
			torso_pitch += tilt
			head_min = minf(head_min,rig._helmet.position.x)
			head_max = maxf(head_max,rig._helmet.position.x)
			bank = maxf(bank, absf(asin(rig._helmet.basis.x.y)))
			lean_min = minf(lean_min,tilt)
			lean_max = maxf(lean_max,tilt)
			var twist := asin(rig._controls.basis.z.x)
			yaw_min = minf(yaw_min,twist)
			yaw_max = maxf(yaw_max,twist)
			samples += 1
			var stance := sin(rig._phase)
			if absf(stance) > 0.98:
				# Midstride, the belt should be over the planted side.
				var hips := (_joint(p,6) + _joint(p,21)) * 0.5
				support = minf(support, -signf(stance) * hips.x)
			# Reserve room for the width of the glove as each palm
			# swings past the tester's rubber handles.
			for hand in 2:
				var palm := rig._gloves[hand].transform * Vector3(0,-0.054,0)
				palm = rig._tester.transform.affine_inverse() * palm
				var bar := Vector3((hand*2-1) * CrewRig.Tester.GRIP, clampf(palm.y,-0.07,0.07), 0)
				clearance = minf(clearance, palm.distance_to(bar) - 0.016)
		for side in 2:
			var i := 12 + 15 * side
			var hip := _joint(p, i-6)
			var knee := _joint(p, i-3)
			var ankle := _joint(p, i)
			var bend := (knee - hip).angle_to(ankle - knee)
			extension = minf(extension, bend)
			flexion = maxf(flexion, bend)
			var up := Vector3(p[i+1].x, p[i+1].y, p[i+1].z)
			var forward := Vector3(p[i+2].x, p[i+2].y, p[i+2].z)
			var edge := absf(p[i].y)
			if t > 0.6 and t < 3.6:
				ankle_roll[side] = maxf(ankle_roll[side], asin(edge))
			# Track the same tread until it lifts, including startup.
			for end in 2:
				var lug := ankle - up * 0.123 + forward * (-0.085 if end == 0 else 0.193)
				# Include both edges of the tread in the clearance test.
				# The boot rolls onto its inside edge as the ankles pass.
				lowest = minf(lowest, lug.y - 0.065*edge)
				var slot := 2 * side + end
				# Test the braking step as well as the walk. The loaded
				# foot must wait for the other boot to carry the pack.
				if lug.y > -0.939999:
					if end == 1 and planted[slot].is_finite() and t > 0.6 and t < 3.6:
						if previous_toe[side] > 0.12:
							push_offs[side] += 1
					planted[slot] = Vector3.INF
				elif planted[slot].is_finite():
					drift = maxf(drift, planted[slot].distance_to(rig.transform * lug))
				else:
					planted[slot] = rig.transform * lug
					# At heel contact the front tread is still in the air
					# and the opposite glove is ahead of the breastplate.
					if end == 0 and t > 0.6 and t < 3.6 and forward.y*0.278 > 0.044:
						heel_strikes[side] += 1
						narrowest = minf(narrowest, absf(ankle.x))
						widest = maxf(widest, absf(ankle.x))
						var hand := rig._gloves[1-side].position
						arm_lead = minf(arm_lead, hand.z - rig._controls.position.z)
						# On the same beat of successive strides the free glove
						# sometimes stays forward while the other swings through.
						var free_depth := rig._gloves[side].position.z - rig._controls.position.z
						wrist_min[side] = minf(wrist_min[side], free_depth)
						wrist_max[side] = maxf(wrist_max[side], free_depth)
						var strike: float = planted[slot].x
						if is_finite(last_contact):
							shortest = minf(shortest,strike-last_contact)
							longest = maxf(longest,strike-last_contact)
							quickest = minf(quickest,t-last_heel)
							slowest = maxf(slowest,t-last_heel)
						last_contact = strike
						last_heel = t
			previous_toe[side] = -forward.y*0.278
		floor_error = maxf(floor_error, absf(lowest + 0.94))
	rig.free()
	var lean := rad_to_deg(torso_pitch / samples)
	var sway := head_max - head_min
	var spread := wrist_max - wrist_min
	var change := maxf(spread.x,spread.y)
	print("Walk %s g at %d Hz, drift %.3f mm, floor error %.3f mm, knee %.1f–%.1f deg, palm %.1f mm, hip %.1f mm, lean %.1f deg" %
		["variable" if variable else "%.2f" % g, hz, drift * 1000.0, floor_error * 1000.0, rad_to_deg(extension), rad_to_deg(flexion),
		clearance * 1000.0, support * 1000.0, lean])
	print("  Heel strikes %s, toe offs %s, step %.3f–%.3f m, arm lead %.3f m, pitch range %.1f deg" %
		[heel_strikes,push_offs,shortest,longest,arm_lead,rad_to_deg(lean_max-lean_min)])
	var roll := rad_to_deg(minf(ankle_roll.x, ankle_roll.y))
	print("  Head travel %.1f mm, peak bank %.1f deg, free wrist variation %.1f mm, ankle roll %.1f deg" %
		[sway * 1000.0, rad_to_deg(bank), change * 1000.0, roll])
	print("  Chest turn %.1f deg" % rad_to_deg(yaw_max-yaw_min))
	print("  Heel offset %.1f–%.1f mm, braking knee separation %.1f mm" %
		[narrowest * 1000.0, widest * 1000.0, stop_width * 1000.0])
	print("  Heel interval %.0f–%.0f ms, belt drop %.1f mm, chest follow-through %.1f mm" %
		[quickest*1000,slowest*1000,descent*1000,follow_through*1000])
	print("  Strap %.0f ms, gap %.3f mm, wrist %.1f deg, braking gaze %.2f rad/s" %
		[strap_time*1000, strap_error*1000, rad_to_deg(strap_angle), brake_rate])
	return heel_strikes[heel_strikes.min_axis_index()] >= 2 and push_offs[push_offs.min_axis_index()] >= 2 \
		and strap_time > 0.12 and strap_error < 0.001 and strap_angle < deg_to_rad(32) and brake_rate < 5.0 \
		and slowest-quickest > 0.14 and descent > 0.025 and follow_through > 0.01 \
		and stop_width > 0.26 and (not variable or widest - narrowest > 0.02) \
		and sway > 0.03 and sway < 0.13 and bank < 0.05 and change > 0.16 and roll > 3.0 \
		and longest - shortest > 0.14 and arm_lead > 0.12 and lean_max-lean_min > 0.18 \
		and yaw_max-yaw_min > deg_to_rad(25.0) \
		and drift < 0.001 and floor_error < 0.0001 and extension > 0.05 and extension < 0.52 and flexion > 1.0 \
		and clearance > 0.055 and support > 0.072 and is_finite(support) and lean > 9.0 and lean < 22.0


# The hard face of the rear knee cup is 117 mm in front of the shin.
# A planted ankle alone can mask a knee hovering over the deck.
func _knee_gap(p: PackedVector4Array) -> float:
	var i := 9 if _joint(p,12).z < _joint(p,27).z else 24
	return absf(_joint(p,i).y + 0.117*p[i+2].y + 0.94)


func _switch_patient(helper: CrewRig, patient: CrewRig) -> bool:
	# Redirect an assessment before the reader has returned to the belt.
	var hits := [0, 0]
	var stowed := false
	for frame in 360:
		var leg := 0 if frame < 180 else 1
		var side := 1.0 if leg == 0 else -1.0
		var offset := Vector3(0.15, -0.91*side, 0.0)
		var active := frame % 180 >= 15
		helper.partner_offset = offset
		patient.aboard(offset, offset, "down", false, 0.75, frame/30.0, 1.0/30.0, false)
		helper.aboard(Vector3.ZERO, Vector3.ZERO, "triage" if active else "station",
			false, 0.75, frame/30.0, 1.0/30.0, false, patient if active else null)
		if leg == 1 and helper._work == 0.0:
			stowed = true
		if active and helper._duty.presenting >= 0.999 and helper._duty.probe_side == side:
			hits[leg] += 1
	return stowed and hits[0] > 0 and hits[1] > 0


func _support_patient(helper: CrewRig, patient: CrewRig, side: float, hz: int) -> bool:
	var offset := Vector3(0.15, -0.91 * side, 0.0)
	helper.partner_offset = offset
	var hand := helper._gloves[0 if side < 0.0 else 1]
	var dt := 1.0 / hz
	var feet := [Vector3.INF, Vector3.INF]
	var gap := 0.0
	var wobble := 0.0
	var knee_gap := 0.0
	var contacts := 0
	var rest_height := 0.0
	var lowest_hips := INF
	var rest_head := Vector3.ZERO
	var travel := 0.0
	var rebound := 0.0
	var nearest := -INF
	var furthest := INF
	var transfer := 0.0
	var following := 0.0
	var rest_shoulder := 0.0
	var rest_angle := Quaternion.IDENTITY
	var yield_distance := 0.0
	var yield_time := 0.0
	var turn := 0.0
	var turn_time := 0.0
	var released := INF
	var release_arm := Vector3.ZERO
	var follow_through := 0.0
	var low_hip := 0.0
	var pushing_off := 0.0
	var standing := 0.0
	for frame in 7 * hz:
		var t := frame * dt
		var helping := t > 1.0 and t < 5.3
		patient.aboard(offset, offset, "down", false, 0.75, t, dt, false)
		helper.aboard(Vector3.ZERO, Vector3.ZERO, "triage" if helping else "station",
			false, 0.75, t, dt, false, patient if helping else null)
		var height := 0.5 * (_joint(helper._palette, 6).y + _joint(helper._palette, 21).y)
		if helping:
			low_hip = height
		elif t >= 5.3:
			if t <= 5.56:
				pushing_off = height
			standing = height
		var p := patient._palette
		knee_gap = maxf(knee_gap, _knee_gap(p))
		var hips := (_joint(p, 6) + _joint(p, 21)) * 0.5
		# Movement while waiting must be independent of the helper's
		# contact. The glove and both boots still stay planted.
		if t < 3.6:
			nearest = maxf(nearest, patient._helmet.position.z)
			furthest = minf(furthest, patient._helmet.position.z)
		if t > 5.3 and helper._work == 0.0:
			# The torso settles after the reader returns to the belt.
			following = maxf(following, helper._controls.basis.y.z)
		for leg in 2:
			var ankle := _joint(p, 12 + leg * 15)
			if frame == 0:
				feet[leg] = ankle
			wobble = maxf(wobble, maxf(ankle.distance_to(feet[leg]), absf(ankle.y + 0.817)))
		# The glove on the forward knee stays supported regardless
		# of which shoulder the helper reaches.
		var front := 0 if feet[0].z > feet[1].z else 1
		# Measure the free glove relative to its shoulder. The arm should
		# still swing a little after the helper has stopped pushing.
		if lowest_hips < INF and absf(patient._load) < 0.02:
			var arm := patient._gloves[1-front].position - _joint(p, 15*(1-front))
			if released == INF:
				released = t
				release_arm = arm
			if t - released < 0.32:
				follow_through = maxf(follow_through, arm.distance_to(release_arm))
		var pad := _joint(p, 9 + front * 15) + Vector3(-0.033 if front == 0 else 0.033, 0.116, -0.011)
		var glove := patient._gloves[front].transform * CrewRig.Glove.GRIP
		gap = maxf(gap, glove.distance_to(pad))
		var shoulder := _joint(p, 15 if side < 0.0 else 0).y
		if absf(patient._load) < 0.005 and contacts == 0:
			rest_head = patient._helmet.position
			rest_shoulder = shoulder
			rest_angle = patient._helmet.quaternion
			rest_height = hips.y
		# A sinking pelvis alone can fake contact. Measure the shoulder
		# relative to it, then check the actual helmet follows later.
		if contacts > 0 and helping:
			var compress := rest_shoulder - shoulder - (rest_height - hips.y)
			if compress > yield_distance:
				yield_distance = compress
				yield_time = t
			var angle := rest_angle.angle_to(patient._helmet.quaternion)
			if angle > turn:
				turn = angle
				turn_time = t
		if absf(patient._load) > 0.5:
			lowest_hips = minf(lowest_hips, hips.y)
			travel = maxf(travel, rest_head.distance_to(patient._helmet.position))
		elif t > 6.0:
			rebound = maxf(rebound, hips.y - lowest_hips)
		if not helping or helper._job != "triage" or helper._duty.presenting < 0.999:
			continue
		contacts += 1
		knee_gap = maxf(knee_gap, _knee_gap(helper._palette))
		var belt := (_joint(helper._palette, 6) + _joint(helper._palette, 21)) * 0.5
		transfer = maxf(transfer, side * belt.x)
		# Project the centre of the palm into the shoulder shell's frame.
		var palm := (hand.transform * Vector3(0, -0.062, 0)) * Vector3(side, 1, 1)
		var shell := helper._sleeve * Vector3(-0.037, 0.115 - 0.004 * helper._duty.pressure_on_suit, 0.007)
		gap = maxf(gap, palm.distance_to(shell))
	var drop := rest_height - lowest_hips
	print("Triage %d at %d Hz, %d contacts, gap %.3f mm, boots %.3f mm, hips %.1f mm, head %.1f mm" %
		[side, hz, contacts, 1000 * gap, 1000 * wobble, 1000 * drop, 1000 * travel])
	print("  Patient before contact %.1f mm, helper hip transfer %.1f mm, release %.1f to %.1f deg" %
		[1000 * (nearest - furthest), 1000 * transfer, rad_to_deg(asin(following)), rad_to_deg(asin(helper._controls.basis.y.z))])
	print("  Shoulder compression %.1f mm, helmet turn %.1f deg, delay %.0f ms" %
		[1000 * yield_distance, rad_to_deg(turn), 1000 * (turn_time - yield_time)])
	print("  Maximum knee pad gap %.3f mm" % (1000 * knee_gap))
	print("  Free glove travel after release %.1f mm" % (1000 * follow_through))
	print("  Helper hip rise at 0.25 s %.1f mm, full rise %.1f mm" %
		[1000 * (pushing_off - low_hip), 1000 * (standing - low_hip)])
	return (contacts > hz / 4 and gap < 0.001 and wobble < 0.001 and absf(feet[1].z - feet[0].z) > 0.25
		and knee_gap < 0.001 and follow_through > 0.025 and follow_through < 0.09
		and standing - low_hip > 0.25 and pushing_off < lerpf(low_hip, standing, 0.5)
		and yield_distance > 0.032 and turn > deg_to_rad(14.0) and turn_time - yield_time > 0.07
		and nearest - furthest > 0.055 and transfer > 0.09 and following > 0.06 and absf(helper._controls.basis.y.z) < 0.01
		and rest_height < -0.16 and drop > 0.025 and rebound > 0.025 and travel > 0.043 and travel < 0.18)


func _fit_collar(helper: CrewRig, patient: CrewRig, side: float, hz: int) -> bool:
	var offset := Vector3(0.15, -0.91 * side, 0.0)
	var dt := 1.0 / hz
	var near := 0 if side < 0.0 else 1
	var far := 1 - near
	var contacts := 0
	var presses := 0
	var retained := 0
	var release := 0.0
	var band: MeshInstance3D
	var gap := 0.0
	var lead := INF
	var drop := 0.0
	var rest_height := 0.0
	var elbow_row := 15 * far + 3
	helper.partner_offset = offset
	for frame in 5 * hz:
		var t := frame * dt
		var helping := t > 0.65
		patient.aboard(offset, offset, "down", false, 0.75, t, dt, false)
		helper.aboard(Vector3.ZERO, Vector3.ZERO, "patch_suit" if helping else "station",
			false, 0.75, t, dt, false, patient if helping else null)
		var duty := helper._duty
		if duty == null or helper._work < 1.0 or helper._job != "transfer":
			continue
		var hips := (_joint(patient._palette, 6) + _joint(patient._palette, 21)) * 0.5
		if absf(patient._load) < 0.005 and contacts == 0:
			rest_height = hips.y
		var handle := duty.transform * (Vector3.UP * 0.157)
		var grip := helper._gloves[far].transform * CrewRig.Glove.GRIP
		gap = maxf(gap, handle.distance_to(grip))
		var bail := duty.transform * (duty._moving.transform * CrewRig.Work.BAIL)
		var probe := helper._gloves[near].transform * CrewRig.Glove.GRIP
		gap = maxf(gap, bail.distance_to(probe))
		var shoulder := 15 * far
		var sleeve := _joint(patient._palette, shoulder)
		var axis := patient._palette[shoulder + 1]
		sleeve -= Vector3(axis.x, axis.y, axis.z) * CrewRig.Work.BAND
		var target := helper.transform.affine_inverse() * (patient.transform * sleeve)
		if helper.work_contact == "cuff_press":
			presses += 1
			band = patient._arm_patch
			if not is_instance_valid(band) or band.get_parent() != patient._garment:
				return false
		if band != null:
			if not is_instance_valid(band) or not band.visible:
				return false
			gap = maxf(gap, sleeve.distance_to(band.position))
			if duty.presenting < 0.01:
				retained += 1
				release = maxf(release, target.distance_to(duty.transform * CrewRig.Work.DIE))
		if duty.presenting < 0.999:
			continue
		contacts += 1
		drop = maxf(drop, rest_height - hips.y)
		# The applicator must seat centrally on the actual upper arm.
		gap = maxf(gap, target.distance_to(duty.transform * CrewRig.Work.DIE))
		# At full reach the supporting arm passes in front of the chest.
		# Allow for the 20 cm deep pressure panel and the sleeve radius.
		var p := helper._palette
		var elbow := Vector3(p[elbow_row].w, p[elbow_row+1].w, p[elbow_row+2].w)
		var chest := helper._controls.transform.affine_inverse()
		lead = minf(lead, minf((chest * elbow).z, (chest * helper._gloves[far].position).z))
	# The fitted band stays behind through withdrawal, then clears
	# when this close-up procedure has finished stowing the tool.
	for frame in hz + 2:
		var t := 5.0 + frame * dt
		patient.aboard(offset, offset, "down", false, 0.75, t, dt, false)
		helper.aboard(Vector3.ZERO, Vector3.ZERO, "station", false, 0.75, t, dt, false)
	if is_instance_valid(band) and band.visible:
		return false
	print("Collar %d at %d Hz, %d contacts, max gap %.3f mm, forearm depth %.3f m, hip drop %.1f mm" %
		[side, hz, contacts, gap * 1000.0, lead, drop * 1000.0])
	print("  Cuff presses %d, retained %d frames, release %.3f m" % [presses, retained, release])
	return contacts > hz / 4 and gap < 0.001 and lead > 0.26 and drop > 0.023 \
		and presses == 1 and retained > hz / 2 and release > 0.22
