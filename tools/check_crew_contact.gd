extends SceneTree
## Check the visible joints against the pressure suit and the two contact points.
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
	helper.free()
	patient.free()
	quit(1 if failed else 0)


func _fit_collar(helper: CrewRig, patient: CrewRig, side: float, hz: int) -> bool:
	var offset := Vector3(0.15, -0.91 * side, 0.0)
	var dt := 1.0 / hz
	var near := 0 if side < 0.0 else 1
	var far := 1 - near
	var contacts := 0
	var gap := 0.0
	var lead := INF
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
		var handle := duty.transform * (Vector3.UP * 0.157)
		var grip := helper._gloves[far].transform * CrewRig.Glove.GRIP
		gap = maxf(gap, handle.distance_to(grip))
		if duty.presenting < 0.999:
			continue
		contacts += 1
		# The back of the near glove rests on the patient's sleeve.
		var sleeve := helper._sleeve * Vector3(-0.083, -0.148, 0)
		sleeve.x *= side
		var pad := helper._gloves[near].transform * Vector3(0, -0.046, -0.040)
		gap = maxf(gap, sleeve.distance_to(pad))
		# At full reach the supporting arm passes in front of the chest.
		# Allow for the 20 cm deep pressure panel and the sleeve radius.
		var p := helper._palette
		var elbow := Vector3(p[elbow_row].w, p[elbow_row+1].w, p[elbow_row+2].w)
		var chest := helper._controls.transform.affine_inverse()
		lead = minf(lead, minf((chest * elbow).z, (chest * helper._gloves[far].position).z))
	print("Collar %d at %d Hz, %d contacts, max gap %.3f mm, forearm depth %.3f m" %
		[side, hz, contacts, gap * 1000.0, lead])
	return contacts > hz / 4 and gap < 0.001 and lead > 0.26
