extends SceneTree
## Run with a renderer, at both 60 and 120 fps:
## godot --audio-driver Dummy --fixed-fps 60 -s tools/check_breakup_view.gd -- --autotest --seed=3 --player-manual --ship=corvette

var _frame := 0
var _stage := 0
var _ship
var _fx
var _geometry: Dictionary
var _camera: Camera3D
var _born: Array = []
var _born_chunks: Array = []
var _release_watch: Array = []   # [[tc, prev_ship_local, free_frames_seen]]
var _bow_frag
var _mid_frag
var _saw_tethered := false
var _saw_free := false
var _saw_standalone := false
var _tracked_tethered: Array = []
var _same_transitioned := false
var _failed := false


func _fail(message: String) -> void:
	_failed = true
	push_error("Breakup regression: " + message)
	quit(1)


func _split(joints: Array) -> void:
	var count: int = _fx.fragments.size()
	var tc_count: int = _fx._tear_chunks.size()
	for joint in joints:
		_ship.structure.damage(joint, joint.hp, [])
	_ship.structure.flush()
	if _fx.fragments.size() != count + joints.size():
		_fail("unexpected number of wrecks")
		return
	_born = _fx.fragments.slice(count)
	_born_chunks = _fx._tear_chunks.slice(tc_count)
	for part in _born:
		var center: Vector3 = _ship.global_transform * part._hull_origin
		if part.global_position.distance_to(center) > 0.01 or part.prev_position.distance_to(center) > 0.01:
			_fail("render history shifted the physical release point")


func _before_draw() -> void:
	var pose: Transform3D = _ship.get_global_transform_interpolated()
	for part in _born:
		var shown: Transform3D = part.body.get_global_transform_interpolated()
		if pose.origin.distance_to(shown.origin) > 0.01 or not pose.basis.is_equal_approx(shown.basis):
			_fail("section jumped off the parent on its first frame")
	_born.clear()
	for tc in _born_chunks:
		if not is_instance_valid(tc.root) or not is_instance_valid(tc.owner_a):
			continue
		var owner_pose: Transform3D = tc.owner_a.get_global_transform_interpolated()
		var expected: Vector3 = owner_pose * tc.com
		var shown: Vector3 = tc.root.get_global_transform_interpolated().origin
		if expected.distance_to(shown) > 0.05:
			_fail("seam tear chunk jumped off its parent on its first frame (err=%.4f)" % expected.distance_to(shown))
		_release_watch.append([tc, owner_pose.affine_inverse() * shown - tc.com, 0])
	_born_chunks.clear()
	var keep_watch: Array = []
	for w in _release_watch:
		var tc = w[0]
		if not is_instance_valid(tc.root) or not is_instance_valid(tc.owner_a):
			continue
		var owner_pose: Transform3D = tc.owner_a.get_global_transform_interpolated()
		var shown: Vector3 = tc.root.get_global_transform_interpolated().origin
		var local_off: Vector3 = owner_pose.affine_inverse() * shown - tc.com
		var step_jump: float = local_off.distance_to(w[1] as Vector3)
		if step_jump > 2.5:
			_fail("tear chunk jumped across release/free-motion transition (jump=%.3fm, state=%d)" % [step_jump, tc.state])
		w[1] = local_off
		if tc.state == 1:
			w[2] = int(w[2]) + 1
		if int(w[2]) < 4:
			keep_watch.append(w)
	_release_watch = keep_watch


func _process(_dt: float) -> bool:
	if DisplayServer.get_name() == "headless" or not OS.get_cmdline_user_args().has("--autotest"):
		_fail("requires a renderer and --autotest")
		return false
	_frame += 1
	if _frame > 4800:
		_fail("timed out at stage %d" % _stage)
		return false
	if current_scene == null or current_scene.name != "Battle" or _failed:
		return false
	if _ship == null:
		_ship = current_scene.player
		if _ship == null or _ship.class_id != "corvette":
			_fail("requires --ship=corvette")
			return false
		_fx = current_scene.effects
		_geometry = load("res://scripts/ship_builder.gd").get_geometry(_ship.def)
		_ship.velocity = Vector3(250, 115, 1450)
		_ship.ang_vel = Vector3(0.17, 0.35, -0.25)
		_camera = Camera3D.new()
		_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		current_scene.add_child(_camera)
		_camera.current = true
		RenderingServer.frame_pre_draw.connect(_before_draw)
		_frame = 1
	var pose: Transform3D = _ship.get_global_transform_interpolated()
	_camera.look_at_from_position(pose * Vector3(-54, 20, 18), pose.origin, pose.basis.y)
	match _stage:
		0:
			# Stage 0: Standalone individual hull chunk detachment on a moving ship.
			if _frame >= 8 and pose.origin.distance_to(_ship.position) > 0.5:
				var chunks: Array = _ship.structure.layout.chunks
				var sb := load("res://scripts/ship_builder.gd")
				var target_ci := -1
				for ci in chunks.size():
					if int(chunks[ci].kind) == sb.CHUNK_PLATING and int(chunks[ci].section) == 1:
						target_ci = ci
						break
				if target_ci < 0:
					_fail("no plating chunk found on corvette")
					return false
				var prev_tc: int = _fx._tear_chunks.size()
				var prev_fr: int = _fx.fragments.size()
				var orig_mesh: Mesh = _ship.hull_mesh.mesh
				_ship.structure.damage_chunk(target_ci, _ship.structure.chunk_bond_max[target_ci] * 2.0, [], Vector3.RIGHT, true)
				_ship.structure.flush()
				if not _ship.structure.has_lost_chunks() or _ship.structure.has_chunk(target_ci):
					_fail("standalone chunk did not detach")
					return false
				if _ship.hull_mesh.mesh == orig_mesh:
					_fail("provisional Frame-0 hull cut did not replace parent mesh immediately")
					return false
				if _fx._tear_chunks.size() > prev_tc or _fx.fragments.size() > prev_fr:
					_saw_standalone = true
					_born_chunks = _fx._tear_chunks.slice(prev_tc)
				if not _saw_standalone:
					_fail("standalone chunk detached without spawning real 3D chunk debris")
					return false
				for tc in _born_chunks:
					var mi := tc.body.get_child(0) as MeshInstance3D
					if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
						_fail("standalone chunk spawned with empty visual mesh")
						return false
					# Mode I standalone chunks must never pre-rotate before detaching.
					if tc.mode == 0:
						var peel: Transform3D = _fx._tear_chunk_peel_transform(tc, _ship.global_transform)
						if not peel.basis.is_equal_approx(_ship.global_transform.basis):
							_fail("Mode I chunk rotated before detaching")
							return false
				_stage = 1
		1:
			# Stage 1: Cold joint break (bow worker intentionally stalled) — real seam chunks must tear out immediately!
			if _frame >= 14 and pose.origin.distance_to(_ship.position) > 1.0:
				_geometry.frac[1] = true
				var before_tc: int = _fx._tear_chunks.size()
				_split([_ship.structure.joints[0]])
				_bow_frag = _born[0] if not _born.is_empty() else null
				if _fx._tear_chunks.size() <= before_tc:
					_fail("joint break failed to physically tear out real seam chunks on frame 0")
					return false
				for tc in _fx._tear_chunks:
					if tc.state == 0 and tc.mode >= 1:
						_saw_tethered = true
						if tc not in _tracked_tethered:
							_tracked_tethered.append(tc)
				_stage = 2
		2:
			# Release the stalled bow fracture worker and trigger remaining simultaneous joint breaks.
			_geometry.frac.erase(1)
			load("res://scripts/ship_builder.gd").section_mesh(_ship.def, 1)
			var pre_sim_tc: int = _fx._tear_chunks.size()
			if not _ship.structure.joints.is_empty():
				_split(_ship.structure.joints.duplicate())
				_mid_frag = _born[0] if not _born.is_empty() else null
			# Verify every seam chunk from simultaneous multi-joint breakup has the exact right owner_a.
			for k in range(pre_sim_tc, _fx._tear_chunks.size()):
				var tc = _fx._tear_chunks[k]
				if _ship.structure.has_section(tc.section):
					if tc.owner_a != _ship:
						_fail("surviving-section seam chunk attached to wrong owner_a")
						return false
				else:
					if tc.owner_a == _ship:
						_fail("detached-section seam chunk attached to surviving ship")
						return false
				if tc.state == 0 and tc.mode >= 1 and tc not in _tracked_tethered:
					_tracked_tethered.append(tc)
			_stage = 3
		3:
			for tc in _fx._tear_chunks:
				if tc.state == 0:
					_saw_tethered = true
				elif tc.state == 1:
					_saw_free = true
			for tc in _tracked_tethered:
				if tc.state == 1:
					_same_transitioned = true
			# Ensure no stale chunk worker ever overwrites the surviving ship's mesh with detached bow!
			var cur_aabb: AABB = _ship.hull_mesh.mesh.get_aabb()
			if cur_aabb.position.z < _ship.hull_bounds.position.z - 6.0:
				_fail("stale fracture worker restored detached forward sections onto ship hull_mesh")
				return false
			var middle = _mid_frag.body if is_instance_valid(_mid_frag) else null
			if middle != null:
				for fx in _fx._tear_fx:
					if fx.section == 1 and fx.source != middle:
						_fail("sparks stayed on the wrong piece")
			# Wait until all tethered seam chunks have snapped into free tumble and bow fracture finished.
			var any_tethered := false
			for tc in _fx._tear_chunks:
				if tc.state == 0:
					any_tethered = true
					break
			if not any_tethered and _geometry.frac.get(1) is Dictionary:
				if not _saw_tethered or not _saw_free or not _same_transitioned:
					_fail("seam chunks did not transition through tethered hinge peel to free tumble")
					return false
				for i in _ship.hull_mesh.get_surface_override_material_count():
					if _ship.hull_mesh.get_surface_override_material(i) is ShaderMaterial:
						_fail("temporary material survived the transition")
						return false
				var builder := load("res://scripts/ship_builder.gd")
				var lights: Material = builder.material(_ship.def.livery, "_nav_light")
				var dark: Material = builder.material(_ship.def.livery, "dark")
				var bow: MeshInstance3D = _bow_frag.body.get_child(0)
				for i in bow.mesh.get_surface_count():
					if bow.mesh.surface_get_material(i) == lights and bow.get_surface_override_material(i) != dark:
						_fail("the upload relit a detached compartment")
						return false
				print("PASS standalone chunks, immediate physical seam tear-out, hinge-to-free tumble, simultaneous breaks, cleanup")
				quit()
	return false
