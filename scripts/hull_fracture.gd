class_name HullFracture
extends RefCounted
## The torn-open hull where a ship broke apart. Where a structural joint
## (ShipStructure) gave way, each side is cut back along a ragged tear instead
## of ending at the clean faces its sections were built from: the plating is
## scorched, curls outward and glows hot along its edge, and the opening shows
## what the class carries there. Habitable hull (crew, quarters, CIC) opens
## onto decks stacked toward the drive, as on the show: corridors, cabins and
## bunks, the keel lift shaft, emergency lighting. Drive pods, sponsons and
## pylons are frame rings, longerons and conduits. Reactors, drives, magazines
## and keel railguns caught in the tear show as the machinery they are, where
## the class has them. Girders, pipes and cable runs stick out of the break.
##
## One build per hull mask (ShipBuilder.section_mesh). It works on plain
## arrays only, so it runs on a worker thread, or a few milliseconds at a time
## where there are none (run()). `result`:
##   "skin":  section -> material key -> [verts, normals, colours]: the
##            section's plating as cut back (replaces ShipBuilder's sec_surf
##            for it), coloured as the livery's bucket (ShipBuilder._merge_bucket)
##   "extra": material key -> [verts, normals, colours]: interior and wreckage
##   "tear":  [verts, normals, colours]: the hot torn edge (tear_glow),
##            alpha 1 carries heat, soot and layer. Other values select
##            the exposed lining, vessel heads, jackets, lines and couplings.
## Colours are final, so putting it in place is only array copies.

const INTERIOR := "_interior"     # vertex-coloured interior (ShipBuilder.material)
const GLOW := "_nav_light"        # vertex-coloured, unshaded, very bright
const MAX_CELLS := 12000         # interior grid cells per tear
const SKIN_BATCH := 1200          # plating triangles per run() task (most copied as they are)
const SKIN_PIECES := 4            # of those the tear may reach, per run() task
const EMIT_BATCH := 48            # pieces per run() task cut back by _emit_later
const FAR := -1e9                 # tear field nowhere near a tear

# Material selectors in vertex alpha, read by torn_metal.gdshader.
const HEAD := 0.12
const JACKET := 0.39
const CLAMP := 0.65
const BACKING := 0.77
const COVER := 0.81
const PIPE := 0.90
const LINING := 0.95

# Interior palette (sRGB vertex colours).
const SOOT := Color(0.03, 0.027, 0.024)
const C_INNER := Color(0.2, 0.19, 0.18)        # back of the plating, insulation
const C_BULK := Color(0.3, 0.3, 0.31)          # bulkheads closing off the rest
const C_FLOOR := Color(0.36, 0.37, 0.38)
const C_CEIL := Color(0.46, 0.46, 0.45)
const C_WALL := Color(0.66, 0.67, 0.66)
const C_CABIN := Color(0.68, 0.62, 0.52)
const C_SHAFT := Color(0.48, 0.49, 0.51)
const C_HAZARD := Color(0.85, 0.64, 0.1)
const C_FRAME := Color(0.42, 0.42, 0.44)
const C_TANK := Color(0.6, 0.61, 0.62)
const C_STEEL := Color(0.3, 0.31, 0.33)
const C_COPPER := Color(0.58, 0.31, 0.13)
const C_TORP := Color(0.44, 0.45, 0.47)
const C_TORP_BAND := Color(0.55, 0.1, 0.06)
const C_COUCH := Color(0.16, 0.24, 0.3)
const C_CABLE := Color(0.05, 0.05, 0.05)
const C_PIPES := [Color(0.5, 0.1, 0.07), Color(0.13, 0.23, 0.46), Color(0.72, 0.56, 0.12), Color(0.46, 0.47, 0.48)]
const C_CRATES := [Color(0.32, 0.34, 0.24), Color(0.4, 0.4, 0.42), Color(0.6, 0.32, 0.1), Color(0.2, 0.26, 0.34)]
const L_EMERG := Color(0.34, 0.035, 0.015)     # x11 in GLOW: red emergency lighting
const L_WORK := Color(0.17, 0.15, 0.11)        # lights still on
const L_SCREEN := Color(0.02, 0.1, 0.085)
const L_CORE := Color(0.03, 0.12, 0.22)

# Interior cell states and roles.
const OUT := 0       # outside the hull
const OPEN := 1      # exposed by the tear
const SOLID := 2     # deeper in, closed off by a bulkhead
const GONE := 3      # torn away
const R_SHAFT := 1
const R_CORR := 2
const R_ROOM := 3
const R_FRAME := 4
const R_MACH := 1000  # + module index

const DIRS6 := [[Vector3.LEFT, -1, 0, 0], [Vector3.RIGHT, 1, 0, 0], [Vector3.DOWN, 0, -1, 0],
	[Vector3.UP, 0, 1, 0], [Vector3.FORWARD, 0, 0, -1], [Vector3.BACK, 0, 0, 1]]
const MACH_TYPES := ["reactor", "drive", "magazine", "railgun"]
const HAB_TYPES := ["compartment", "cic"]

var result := {"skin": {}, "extra": {}, "tear": [PackedVector3Array(), PackedVector3Array(), PackedColorArray()]}

var _def: Dictionary
var _livery: String
var _lay: Dictionary
var _sec_surf: Array
var _tasks: Array[Callable] = []
var _next := 0
var _slice_skin := true
var _skin_only := false
var _total_local_cuts := 0
var _cuts := {}       # section -> Array of tears (tear_frame + build params)
var _cuts_packed := {} # section -> [PackedFloat32Array, PackedInt32Array] for native hull_cut
var _solids_packed := {} # section -> [PackedFloat32Array, PackedInt32Array] for native _inside
var _mods_packed := {}   # section -> [PackedFloat32Array, PackedInt32Array] for native classify_grid
var _solids := {}     # section -> hull pieces for _inside()
var _mods := {}       # section -> [[AABB, module index, type]]
var _scache := {}     # section -> {point: tear field}
var _buckled := {}    # section -> {point: folded position}, shared by adjacent plates and trim
# Additional stiffeners share the opaque interior draw. Per-mask limits
# apply even when several joints have failed on the same piece.
var _ribs_left := 54
var _peels_left := 64
var _plates_left := 12
var _looms_left := 7
var _frames_left := 144
var _posts_left := 52
var _trays_left := 64
var _brackets_left := 26
var _vessels_left := 22
var _clamps_left := 27
var _notches_left := 53
var _returns_left := 92
var _straps_left := 128
var _emax := {}       # section -> plating split length near the tear
var _band := {}       # section -> how far behind the tear the plating is lined inside
var _fine := {}       # section -> how far behind the tear things are split finely (scorch, soot)
var _ao := {}         # section -> depth over which the interior darkens
var _axis := {}       # section -> Vector2: x, y of its lift shaft / deck grid
var _local_open := {} # cut.seed -> bool: whether _grid classified at least one OPEN cell
var _sec_grids := {}  # section -> Array of classified interior grid Dictionaries
var _sec_snap := {}   # active section -> {extra_n: Dictionary, tear_n: int} for per-section caching
var _whole_acc_active := false
var _whole_iv := PackedVector3Array()
var _whole_in := PackedVector3Array()
var _whole_ic := PackedColorArray()
var _whole_is := PackedFloat32Array()
var _whole_gv := PackedVector3Array()
var _whole_gn := PackedVector3Array()
var _whole_gc := PackedColorArray()
var _cancel: Array = []   # single-element [bool] cooperative worker cancellation token
var _rng := RandomNumberGenerator.new()


## A common thrust-deck datum for the viewer, schematic and exposed rooms.
static func deck_pitch(length: float) -> float:
	return clampf(length * 0.012 * 1.38, 2.9, 4.0)


## Sections in `mask` torn from one outside it (joint indices into lay.joints).
static func torn_joints(lay: Dictionary, mask: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for ji in lay.joints.size():
		var jd: Dictionary = lay.joints[ji]
		if (mask & (1 << jd.a) != 0) != (mask & (1 << jd.b) != 0):
			out.append(ji)
	return out


## While a cold cut is running, fold the large end plates facing the
## failed joint. Follow real triangles rather than the joint box, which
## can cover empty space between spars. No worker state or physics data
## is modified. Skip small fittings and longitudinal mounting points.
static func first_folds(def: Dictionary, surfaces: Array, lay: Dictionary, mask: int, previous := -1) -> Array:
	var sheet := [PackedVector3Array(), PackedVector3Array(), PackedColorArray()]
	for ji in torn_joints(lay, mask):
		var jd: Dictionary = lay.joints[ji]
		var pair := (1 << int(jd.a)) | (1 << int(jd.b))
		if (pair & previous) != pair:
			continue
		var side: int = jd.a if mask & (1 << jd.a) != 0 else jd.b
		var cut := breach_frame(def, lay, jd, side)
		if not cut.transverse:
			continue
		var n: Vector3 = cut.n
		var center: Vector3 = cut.c
		var area: float = 4.0 * cut.hu * cut.hv
		var seed := hash([def.id, ji, side])
		for key in ["hull", "hull2", "hull3"]:
			if not surfaces[side].has(key):
				continue
			var verts: PackedVector3Array = surfaces[side][key][0]
			for i in range(0, verts.size(), 3):
				var a := verts[i]
				if absf(a.z-center.z) > cut.hn:
					continue
				var b := verts[i+1]
				var c := verts[i+2]
				if not is_equal_approx(a.z,b.z) or not is_equal_approx(a.z,c.z):
					continue
				if (c-a).cross(b-a).dot(n) < 0.006*area:
					continue
				var lift := n * clampf(0.0015*sqrt(area),0.03,0.18)
				_fold_plate(sheet, a+lift, b+lift, c+lift, n, seed, area, 0)
	return sheet


static func _fold_plate(sheet: Array, a: Vector3, b: Vector3, c: Vector3,
		n: Vector3, seed: int, area: float, level: int) -> void:
	var span := (b-a).cross(c-a).length()
	if span > 0.036*area and level < 4:
		# Split along the longest side. Edges shared with another
		# triangle stay on the same plane even if it subdivides further.
		var ab := a.distance_squared_to(b)
		var bc := b.distance_squared_to(c)
		var ca := c.distance_squared_to(a)
		if bc >= ab and bc >= ca:
			var old_a := a
			a = b
			b = c
			c = old_a
		elif ca >= ab:
			var old_c := c
			c = b
			b = a
			a = old_c
		var split := a.lerp(b,0.31+0.38*_hp(a+b,seed))
		_fold_plate(sheet, a, split, c, n, seed, area, level+1)
		_fold_plate(sheet, split, b, c, n, seed, area, level+1)
		return
	var depth := minf(sqrt(span),9.0)
	var p := a.lerp(b,0.12+0.73*_hp(b+c,seed)).lerp(c,0.08+0.63*_hp(a+c,seed))
	p += n * depth * (0.046 + 0.17 * _hp(p, seed))
	var root := Color(0.13, 0.91, 0.95)
	var ridge := Color(0.21 + 0.52 * _hp(p, seed + 1), 0.46, 0.06)
	_tri_put(sheet,a,b,p,(p-a).cross(b-a).normalized(),root,root,ridge)
	_tri_put(sheet,b,c,p,(p-b).cross(c-b).normalized(),root,root,ridge)
	_tri_put(sheet,c,a,p,(p-c).cross(a-c).normalized(),root,root,ridge)


## Where and how joint `jd` tears on section `side`'s side of it, in ship
## space: centre `c`, `n` out of the piece toward where the other side was,
## `u`, `v` across the break with half-extents `hu`, `hv`, `hn` the joint's
## half-depth along n, and whether `side` is habitable there (`hab`).
static func tear_frame(def: Dictionary, lay: Dictionary, jd: Dictionary, side: int) -> Dictionary:
	var other: int = jd.b if side == jd.a else jd.a
	var reg: AABB = jd.region
	var c: Vector3 = jd.center
	var dir := _near_centroid(lay, other, reg) - _near_centroid(lay, side, reg)
	var sz := reg.size
	var ax := 0 if sz.x <= sz.y and sz.x <= sz.z else (1 if sz.y <= sz.z else 2)
	var ext := [sz.x, sz.y, sz.z]
	ext.sort()
	var n := Vector3.ZERO
	if ext[0] < 0.6 * ext[1] and absf(dir[ax]) > 1e-4:
		n[ax] = signf(dir[ax])   # a slab between the two hulls: tear across it
	elif dir.length_squared() > 1e-6:
		n = dir.normalized()
	else:
		n = Vector3.BACK
	var u := n.cross(Vector3.UP)
	if u.length_squared() < 0.1:
		u = n.cross(Vector3.RIGHT)
	u = u.normalized()
	var v := n.cross(u)
	var hu := 0.0
	var hv := 0.0
	var hn := 0.0
	for i in 8:
		var q := reg.get_endpoint(i) - c
		hu = maxf(hu, absf(q.dot(u)))
		hv = maxf(hv, absf(q.dot(v)))
		hn = maxf(hn, absf(q.dot(n)))
	var margin := clampf(float(def.length) * 0.012, 1.0, 4.0)
	hu = maxf(hu, margin)
	hv = maxf(hv, margin)
	# Torn through (the joint spans this side's breadth: a hull torn in two, a
	# pod torn from its mount) or torn off it (a pod's mounting torn out of
	# the hull, which keeps its pressure hull behind the gouge).
	var through := true
	if lay.sec_has[side]:
		var sz2: Vector3 = (lay.sec_boxes[side] as AABB).size
		through = 2.0 * hu >= 0.75 * u.abs().dot(sz2) and 2.0 * hv >= 0.75 * v.abs().dot(sz2)
	return {"c": c, "n": n, "u": u, "v": v, "hu": hu, "hv": hv, "hn": hn, "margin": margin, "through": through,
		"hab": through and habitable(def, lay, side) and minf(hu, hv) >= 2.5}


## Whether section `si` has crew stations, quarters or a CIC in it.
static func habitable(def: Dictionary, lay: Dictionary, si: int) -> bool:
	for k in def.crew.size():
		if lay.crew_section[k] == si:
			return true
	for md in def.modules:
		if md.type in HAB_TYPES and lay.module_section[md.id] == si:
			return true
	return false


## Centre of section `si`'s hull near `reg`.
static func _near_centroid(lay: Dictionary, si: int, reg: AABB) -> Vector3:
	var reach := reg.grow(maxf(reg.get_longest_axis_size(), 4.0))
	var c := Vector3.ZERO
	var w := 0.0
	for i in lay.boxes.size():
		if lay.box_section[i] != si:
			continue
		var b: AABB = lay.boxes[i]
		if not b.intersects(reach):
			continue
		var x := b.intersection(reach)
		var vol := x.get_volume() + 1e-3 * x.size.length() + 1e-6
		c += x.get_center() * vol
		w += vol
	if w > 0.0:
		return c / w
	return (lay.sec_boxes[si] as AABB).get_center() if lay.sec_has[si] else reg.get_center()


func _init(def: Dictionary, sec_surf: Array, lay: Dictionary, mask: int, detail := 1.0,
		local_chunks: PackedInt32Array = PackedInt32Array(), skin_only := false,
		base_skin: Dictionary = {}, cancel: Array = [],
		inc_joints: PackedInt32Array = PackedInt32Array(),
		skip_sections: Dictionary = {}) -> void:
	_def = def
	_livery = def.livery
	_lay = lay
	_sec_surf = sec_surf
	_skin_only = skin_only
	_total_local_cuts = local_chunks.size()
	_cancel = cancel
	var has_base := skin_only and not base_skin.is_empty()
	if has_base:
		for bsi in base_skin:
			if mask & (1 << int(bsi)) != 0:
				result.skin[bsi] = base_skin[bsi]
	var joint_list := inc_joints if has_base else torn_joints(lay, mask)
	for ji in joint_list:
		var jd: Dictionary = lay.joints[ji]
		if (mask & (1 << int(jd.a)) != 0) == (mask & (1 << int(jd.b)) != 0):
			continue
		var side: int = jd.a if mask & (1 << jd.a) != 0 else jd.b
		if not _cuts.has(side):
			_cuts[side] = []
		_cuts[side].append(visual_cut(def, lay, jd, ji, side, detail))
		_frames_left = maxi(_frames_left, mini(416, int(_cuts[side].back().L * 5)))
	var chunks: Array = lay.get("chunks", [])
	for ci in local_chunks:
		if ci < 0 or ci >= chunks.size():
			continue
		var ch: Dictionary = chunks[ci]
		var side: int = ch.section
		if mask & (1 << side) == 0:
			continue
		if not _cuts.has(side):
			_cuts[side] = []
		_cuts[side].append(chunk_cut(def, lay, ch, detail))
		_frames_left = maxi(_frames_left, mini(416, int(_cuts[side].back().L * 4)))
	for si: int in _cuts:
		if skip_sections.has(si):
			continue
		_setup_section(si)
		var pk: Dictionary = base_skin[si] if (has_base and base_skin.has(si)) else sec_surf[si]
		if skin_only:
			if has_base and result.skin.has(si):
				result.skin.erase(si)
			for key: String in pk:
				_skin_chunk(si, key)
				var ntri: int = (pk[key][0] as PackedVector3Array).size() / 3
				if ntri > 0:
					_tasks.append(_skin.bind(si, key, 0, ntri, pk))
			continue
		var track_sec := not OS.has_feature("web")
		if track_sec:
			_tasks.append(_sec_begin.bind(si))
		var use_nat_s2 := _has_native_stage2_section() and not OS.has_feature("web")
		for key: String in pk:
			var ntri: int = (pk[key][0] as PackedVector3Array).size() / 3
			if use_nat_s2 and ntri > 0:
				_tasks.append(_skin.bind(si, key, 0, ntri))
			else:
				var t0 := 0
				while t0 < ntri:
					_tasks.append(_skin.bind(si, key, t0, mini(t0 + SKIN_BATCH, ntri)))
					t0 += SKIN_BATCH
		# Merge overlapping cuts into connected wound clusters so each section
		# cell (i, j, k) is classified and furnished EXACTLY ONCE (zero duplicates).
		var clusters := _merge_cut_clusters(_cuts[si])
		var use_nat_cls := _has_native_classify() and not OS.has_feature("web")
		var use_nat_furn := _has_native_stage2() and not OS.has_feature("web")
		_sec_grids[si] = []
		for cluster: Dictionary in clusters:
			var g := _grid(si, cluster)
			if not g.is_empty():
				(_sec_grids[si] as Array).append(g)
				if use_nat_cls:
					_tasks.append(_classify_all.bind(g))
				else:
					for k in g.nz:
						_tasks.append(_classify.bind(g, k))
				if use_nat_furn:
					_tasks.append(_furnish_all.bind(g))
				else:
					for k in g.nz:
						_tasks.append(_furnish.bind(g, k))
		for cut: Dictionary in _cuts[si]:
			if cut.get("local_bite", false):
				_tasks.append(_local_backing.bind(si, cut))
			_tasks.append(_stubs.bind(si, cut))
		_tasks.append(_machinery.bind(si))
		if track_sec:
			_tasks.append(_sec_end.bind(si))
	if not _cuts.is_empty() and OS.has_feature("web"):
		_tasks.append(_schedule_profiles)


## Groups overlapping cuts on the same section into disjoint connected regions
## with one canonical grid per region, eliminating duplicate interior triangles.
static func _merge_cut_clusters(cuts: Array) -> Array:
	if cuts.size() <= 1:
		return cuts
	var visited := PackedByteArray()
	visited.resize(cuts.size())
	var out: Array = []
	for i in cuts.size():
		if visited[i] != 0:
			continue
		visited[i] = 1
		var queue: Array[int] = [i]
		var group: Array = []
		while not queue.is_empty():
			var idx: int = queue.pop_back()
			var c: Dictionary = cuts[idx]
			group.append(c)
			var bi: AABB = (c.box as AABB).grow(float(c.cell))
			for j in cuts.size():
				if visited[j] == 0 and bi.intersects(cuts[j].box):
					visited[j] = 1
					queue.append(j)
		if group.size() == 1:
			out.append(group[0])
			continue
		var merged: Dictionary = (group[0] as Dictionary).duplicate()
		var ub: AABB = merged.box
		var min_cell: float = float(merged.cell)
		var max_depth: float = float(merged.depth)
		var max_t: float = float(merged.t)
		var any_hab: bool = bool(merged.hab)
		var any_trans: bool = bool(merged.get("transverse", false))
		var all_local: bool = bool(merged.get("local_bite", false))
		var seeds := PackedInt64Array([int(merged.seed)])
		for k in range(1, group.size()):
			var ck: Dictionary = group[k]
			ub = ub.merge(ck.box)
			min_cell = minf(min_cell, float(ck.cell))
			max_depth = maxf(max_depth, float(ck.depth))
			max_t = maxf(max_t, float(ck.t))
			any_hab = any_hab or bool(ck.hab)
			any_trans = any_trans or bool(ck.get("transverse", false))
			all_local = all_local and bool(ck.get("local_bite", false))
			seeds.append(int(ck.seed))
		merged["box"] = ub
		merged["cell"] = min_cell
		merged["depth"] = max_depth
		merged["t"] = max_t
		merged["hab"] = any_hab
		merged["transverse"] = any_trans
		merged["local_bite"] = all_local
		merged["cluster_seeds"] = seeds
		out.append(merged)
	return out


## Prepare the bevels during the same time-sliced job as the torn shell.
## Wait for all cuts to finish first. A later cut can still add triangles.
func _schedule_profiles() -> void:
	for surfaces: Dictionary in result.skin.values() + [result.extra]:
		for key: String in surfaces:
			if ShipBuilder._merge_bucket(_livery, key)[0] in ["metal", "_hull_panel"]:
				_tasks.append(_finish_profile.bind(surfaces[key], key))


func _finish_profile(part: Array, key: String) -> void:
	part.append(ShipBuilder._edge_profile(part[0], part[1], key == "metal", key == "hull2"))


## Nothing in the mask is torn.
func idle() -> bool:
	return _cuts.is_empty()


func _sec_begin(si: int) -> void:
	var ex_n := {}
	for k: String in result.extra:
		var a: Variant = result.extra[k]
		if a is Array and not (a as Array).is_empty():
			ex_n[k] = ((a as Array)[0] as PackedVector3Array).size()
	_sec_snap[si] = {"ex": ex_n, "tn": (result.tear[0] as PackedVector3Array).size()}


func _sec_end(si: int) -> void:
	var snap: Variant = _sec_snap.get(si)
	if not snap is Dictionary:
		return
	var ex_n: Dictionary = (snap as Dictionary).ex
	var tn0: int = int((snap as Dictionary).tn)
	var se := {}
	for k: String in result.extra:
		var a: Variant = result.extra[k]
		if not a is Array or (a as Array).size() < 3:
			continue
		var v: PackedVector3Array = a[0]
		var n0: int = int(ex_n.get(k, 0))
		if v.size() > n0:
			var nn: PackedVector3Array = a[1]
			var cc: PackedColorArray = a[2]
			se[k] = [v.slice(n0), nn.slice(n0), cc.slice(n0)] if n0 > 0 else [v.duplicate(), nn.duplicate(), cc.duplicate()]
	if not result.has("sec_extra"):
		result["sec_extra"] = {}
	result["sec_extra"][si] = se
	var tv: PackedVector3Array = result.tear[0]
	var st: Array = []
	if tv.size() > tn0:
		var tn_a: PackedVector3Array = result.tear[1]
		var tc_a: PackedColorArray = result.tear[2]
		st = [tv.slice(tn0), tn_a.slice(tn0), tc_a.slice(tn0)] if tn0 > 0 else [tv.duplicate(), tn_a.duplicate(), tc_a.duplicate()]
	if not result.has("sec_tear"):
		result["sec_tear"] = {}
	result["sec_tear"][si] = st
	_sec_snap.erase(si)


## Builds for about `budget_usec` (0: to the end). True once done.
## Pass `allow_group = false` when already running on a WorkerThreadPool task
## to avoid nested group-task waits on the thread pool.
func run(budget_usec := 0, allow_group := true) -> bool:
	_slice_skin = budget_usec > 0
	if allow_group and _skin_only and budget_usec == 0 and _next == 0 and _tasks.size() >= 2 and not OS.has_feature("web"):
		for cuts_arr: Array in _cuts.values():
			for cut: Dictionary in cuts_arr:
				if cut.has("noise") and cut.noise is FastNoiseLite:
					(cut.noise as FastNoiseLite).get_noise_2d(0.0, 0.0)
		var gid := WorkerThreadPool.add_group_task(func(idx: int) -> void:
			_tasks[idx].call(), _tasks.size(), -1, true, "provisional skin")
		WorkerThreadPool.wait_for_group_task_completion(gid)
		_emit_skin_only_backings()
		_next = _tasks.size()
		return true
	var t0 := Time.get_ticks_usec()
	while _next < _tasks.size():
		if not _cancel.is_empty() and bool(_cancel[0]):
			return true
		_tasks[_next].call()
		_next += 1
		if budget_usec > 0 and Time.get_ticks_usec() - t0 >= budget_usec:
			break
	if _next >= _tasks.size() and _skin_only:
		_emit_skin_only_backings()
	return _next >= _tasks.size()


# --- The tear -----------------------------------------------------------------

## Shared by the torn mesh and the equipment that can come loose.
## The physical joint retains its original region and frame.
static func breach_frame(def: Dictionary, lay: Dictionary, jd: Dictionary, side: int) -> Dictionary:
	var cut := tear_frame(def, lay, jd, side)
	var hu: float = cut.hu
	var hv: float = cut.hv
	# An outrigger away from a transverse break can make an entire crew
	# deck look like a shallow gouge. Measure the local hull at the seam
	# for the exposed-room mesh only. Leave the simulation frame intact.
	if not cut.through and absf(cut.n.z) > 0.99 and minf(hu, hv) >= 2.5 and habitable(def, lay, side):
		var width := Vector2.ZERO
		for i in lay.boxes.size():
			var b: AABB = lay.boxes[i]
			if lay.box_section[i] == side and absf(b.get_center().z - cut.c.z) <= b.size.z * 0.5 + cut.margin:
				var r: Vector3 = (b.get_center() - cut.c).abs() + b.size * 0.5
				width = width.max(Vector2(r.x, r.y))
		if width != Vector2.ZERO and width.x * 0.75 <= hu and width.y * 0.75 <= hv:
			cut.through = true
			cut.hab = true
	# An axial joint near the end of a flared hull is a full break too.
	# The widest box in the section can be many decks aft of the joint.
	var axial := absf(cut.n.z) == 1.0
	if axial and not cut.through and lay.sec_has[side]:
		var section: AABB = lay.sec_boxes[side]
		var end := section.end.z if cut.n.z > 0.0 else section.position.z
		if absf(end - cut.c.z) < cut.margin and minf(hu, hv) > 0.30 * maxf(section.size.x, section.size.y):
			cut.through = true
	cut["transverse"] = axial and cut.through and lay.sec_has[side]
	return cut


static func visual_cut(def: Dictionary, lay: Dictionary, jd: Dictionary, ji: int, side: int, detail := 1.0) -> Dictionary:
	var cut := breach_frame(def, lay, jd, side)
	var hu: float = cut.hu
	var hv: float = cut.hv
	var L := 2.0 * sqrt(hu * hv)
	var hab: bool = cut.hab
	cut["L"] = L
	cut["seed"] = hash([def.id, ji, side])
	if hab:
		cut["d0"] = clampf(L * 0.14, 2.5, 14.0)
		cut["amp"] = clampf(L * 0.13, 1.2, 11.0)
		cut["depth"] = clampf(L * 0.3, 7.0, 16.0)
	elif cut.through:
		cut["d0"] = clampf(L * 0.09, 0.8, 7.0)
		cut["amp"] = clampf(L * 0.12, 0.7, 8.0)
		cut["depth"] = clampf(L * 0.28, 3.0, 14.0)
	else:
		# Torn off it: a shallow gouge where the mounting was.
		cut["d0"] = clampf(L * 0.04, 0.6, 3.0)
		cut["amp"] = clampf(L * 0.06, 0.5, 3.5)
		cut["depth"] = clampf(L * 0.1, 2.0, 6.0)
	if cut.transverse:
		# A diagonal rupture opens one flank much farther than the other.
		# Leave a spine of intact structure on short, broad sections.
		var box: AABB = lay.sec_boxes[side]
		var span := absf(cut.c.z - (box.position.z if cut.n.z > 0.0 else box.end.z))
		var recession := 0.211 + 0.069 * _h(cut.seed, 0, 0, 251)
		cut.d0 = minf(span * 0.30, maxf(cut.d0, L * recession))
		cut.amp = minf(span * 0.38, L * 0.338)
		if not hab:
			cut.depth = clampf(L * 0.22, 3.0, 14.0)
	cut["t"] = clampf(L * 0.012, 0.25, 1.0)
	var cell := clampf(L / 15.0, 1.4, 4.95 if cut.transverse else 4.0) / maxf(detail, 0.25)
	cut["cell"] = cell
	cut["pitch"] = deck_pitch(def.length)
	# A pressure deck pulls back at a different angle from its outer
	# armour. A shallow rake cuts across rooms instead of revealing a
	# pristine floor when the seam is almost parallel to that deck.
	var angle := TAU * _h(ji, side, 0, 61)
	cut["rake"] = Vector2(cos(angle) / hu, sin(angle) / hv) * float(cut.pitch) * 0.54
	if cut.transverse:
		# Both faces open toward the same failed flank. Their local u
		# axes point opposite ways. Allow each half to twist as it tears.
		var bearing := TAU * _h(hash(def.id), ji, 0, 256)
		var twist := (_h(cut.seed, 0, 0, 257) - 0.5) * 1.19
		var axis := Vector2(cos(bearing + twist) * signf(cut.n.z) / hu, sin(bearing + twist) / hv)
		cut["slope"] = axis * (0.72 + 0.36 * _h(cut.seed, 0, 0, 258))
	var pos_ext: float = cut.hn + cut.amp + cut.margin * 2.0 + 2.0
	cut["big"] = cut.d0 + cut.amp + pos_ext + 6.0
	var nz := FastNoiseLite.new()
	nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nz.fractal_type = FastNoiseLite.FRACTAL_NONE
	nz.frequency = 1.0
	nz.seed = cut.seed
	cut["noise"] = nz
	cut["f1"] = 2.2 / L
	cut["f2"] = 7.0 / L
	cut["f3"] = 21.0 / L
	# Everything the tear can reach: the field is FAR outside it.
	var c: Vector3 = cut.c
	var n: Vector3 = cut.n
	var back: float = cut.d0 + cut.amp + cut.depth + cell * 2.0
	var box := AABB(c, Vector3.ZERO)
	for dn: float in [-back, pos_ext]:
		for du: float in [-1.25, 1.25]:
			for dv: float in [-1.25, 1.25]:
				box = box.expand(c + n * dn + cut.u * hu * du + cut.v * hv * dv)
	cut["box"] = box
	return cut


## Bounded ragged wound cut for a standalone detached HullChunk on an intact section.
static func chunk_cut(def: Dictionary, lay: Dictionary, ch: Dictionary, detail := 1.0) -> Dictionary:
	var c: Vector3 = ch.center
	var n: Vector3 = ch.normal
	var u: Vector3 = ch.u
	var v: Vector3 = ch.v
	var hu: float = maxf(float(ch.hu), 0.75)
	var hv: float = maxf(float(ch.hv), 0.75)
	var L := 2.0 * sqrt(hu * hv)
	var ch_depth: float = maxf(float(ch.depth), 0.45)
	var seed: int = int(ch.seed)
	var is_struct := int(ch.kind) == ShipBuilder.CHUNK_STRUCTURE
	var d0 := 0.0 if is_struct else ch_depth * 0.48
	var hx_s := maxf((ch.aabb as AABB).size.x * 0.5, 0.45) + 0.25
	var hy_s := maxf((ch.aabb as AABB).size.y * 0.5, 0.45) + 0.25
	var hz_s := maxf((ch.aabb as AABB).size.z * 0.5, 0.45) + 0.25
	var amp := clampf(minf(hx_s, minf(hy_s, hz_s)) * 0.24, 0.35, 3.2) if is_struct else ch_depth * 0.30
	var depth := maxf(hx_s, maxf(hy_s, hz_s)) if is_struct else ch_depth * 0.90
	var t := clampf(L * 0.022, 0.16, 0.72)
	var cell := clampf(L / 8.0, 1.0, 3.6) / maxf(detail, 0.25)
	var pitch := deck_pitch(float(def.length))
	var angle := TAU * _h(seed, 3, 0, 61)
	var rake := Vector2(cos(angle) / hu, sin(angle) / hv) * pitch * 0.32
	var hn := maxf(ch_depth * 0.45, 0.5)
	var pos_ext := maxf(ch_depth * 0.90, 2.5)
	var nz := FastNoiseLite.new()
	nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nz.fractal_type = FastNoiseLite.FRACTAL_NONE
	nz.frequency = 1.0
	nz.seed = seed
	var back := d0 + amp + depth + cell * 1.5
	var box := AABB(c, Vector3.ZERO)
	if is_struct:
		var pad_s := amp + cell * 1.5
		box = AABB(c - Vector3(hx_s + pad_s, hy_s + pad_s, hz_s + pad_s),
			Vector3((hx_s + pad_s) * 2.0, (hy_s + pad_s) * 2.0, (hz_s + pad_s) * 2.0))
	else:
		for dn: float in [-back, pos_ext]:
			for du: float in [-1.22, 1.22]:
				for dv: float in [-1.22, 1.22]:
					box = box.expand(c + n * dn + u * hu * du + v * hv * dv)
		box = box.merge((ch.aabb as AABB).grow(0.45))
	var max_n := pos_ext
	for ci in 8:
		max_n = maxf(max_n, (box.get_endpoint(ci) - c).dot(n))
	var big := d0 + amp + max_n + 4.0
	return {
		"c": c, "n": n, "u": u, "v": v, "hu": hu, "hv": hv, "hn": hn, "margin": 0.35,
		"hx": hx_s, "hy": hy_s, "hz": hz_s,
		"through": false, "transverse": false, "local_bite": true, "chunk_id": int(ch.id),
		"chunk_kind": int(ch.kind), "chunk_aabb": ch.aabb,
		"hab": bool(ch.hab) and ch_depth >= 1.2,
		"L": L, "seed": seed, "d0": d0, "amp": amp, "depth": depth, "t": t,
		"cell": cell, "pitch": pitch, "rake": rake, "big": big, "noise": nz,
		"f1": 2.4 / maxf(L, 1.0), "f2": 7.2 / maxf(L, 1.0), "f3": 20.0 / maxf(L, 1.0),
		"box": box,
	}


## Signed distance (roughly) past the tear surface of `cut`: below zero is
## what is left of the piece. The surface sits d0 back from the joint, ragged
## by amp: broad lobes, sharp torn points and fine teeth, and outside the
## joint's breadth it swings out past everything, leaving that hull whole.
##
## `smooth`: the tear through the interior, which plates and frames tear
## along in broad ragged lobes that differ deck to deck, not the plating's
## fine teeth.
static func _field(cut: Dictionary, p: Vector3, smooth := false) -> float:
	var q := p - (cut.c as Vector3)
	var a := q.dot(cut.u)
	var b := q.dot(cut.v)
	var nz: FastNoiseLite = cut.noise
	var f1: float = cut.f1
	var f2: float = cut.f2
	var j: float
	# Derive `smooth` (interior frame/deck tear) directly from the EXACT same
	# low-frequency 2D exterior noise (omitting only fine f3 skin teeth) so the
	# interior frame silhouette stays locked to the torn exterior hull on all
	# ship sizes, including capital hulls like Donnager.
	if smooth:
		j = 0.55 * nz.get_noise_2d(a * f1, b * f1) \
			+ 0.35 * (2.0 * absf(nz.get_noise_2d(a * f2 + 31.7, b * f2 - 17.3)) - 1.0)
	else:
		var f3: float = cut.f3
		j = 0.55 * nz.get_noise_2d(a * f1, b * f1) \
			+ 0.35 * (2.0 * absf(nz.get_noise_2d(a * f2 + 31.7, b * f2 - 17.3)) - 1.0) \
			+ 0.1 * nz.get_noise_2d(a * f3 - 57.1, b * f3 + 11.9)
	if cut.get("local_bite", false) and int(cut.get("chunk_kind", 2)) == ShipBuilder.CHUNK_STRUCTURE:
		var dx: float = float(cut.hx) - absf(q.x)
		var dy: float = float(cut.hy) - absf(q.y)
		var dz: float = float(cut.hz) - absf(q.z)
		return minf(dx, minf(dy, dz)) + float(cut.amp) * j
	if cut.transverse:
		var rake := (cut.slope as Vector2).dot(Vector2(a, b))
		var bend := rake + 1.06 * j + 0.16
		j = 0.18 + 0.78 * bend / sqrt(0.51 + bend * bend)
		var s := q.dot(cut.n) + float(cut.d0) + float(cut.amp) * j
		if smooth and cut.hab:
			# Bound interior deck setback by local gauge/deck pitch, never scaling with amp.
			var cap_off := minf(float(cut.t) * 1.0, float(cut.pitch) * 0.14)
			s += clampf(float(cut.pitch) * 0.05 + (cut.rake as Vector2).dot(Vector2(a, b)) * 0.10, 0.0, cap_off)
		return s
	if cut.get("local_bite", false) and int(cut.get("chunk_kind", 2)) == ShipBuilder.CHUNK_APPENDAGE:
		# Protruding appendage: remove everything inside the appendage's local volume
		# past its root plane, with a ragged lip at the attachment neck.
		var ab: AABB = cut.chunk_aabb
		var pad := ab.grow(0.18)
		if not pad.has_point(p):
			return -float(cut.big)
		return q.dot(cut.n) + float(cut.d0) + float(cut.amp) * j
	var ea := absf(a) / float(cut.hu)
	var eb := absf(b) / float(cut.hv)
	ea *= ea
	eb *= eb
	var e := sqrt(sqrt(ea * ea + eb * eb)) + 0.06 * nz.get_noise_2d(a * f1 * 0.8 + 101.0, b * f1 * 0.8 - 77.0)
	var s := q.dot(cut.n) + float(cut.d0) + float(cut.amp) * j
	if smooth and cut.hab and not cut.get("local_bite", false):
		s += maxf(0.0, float(cut.pitch) * 0.20 + (cut.rake as Vector2).dot(Vector2(a, b)) * 0.5)
	if e > 1.0:
		s -= minf((e - 1.0) / 0.12, 1.0) * float(cut.big)
	return s


## Project a source onto the broken face. On a transverse cut the
## field changes one-for-one with axial distance, on both layers.
static func release_point(cut: Dictionary, p: Vector3, deck := false) -> Vector3:
	if not cut.transverse:
		return p
	return p - (cut.n as Vector3) * _field(cut, p, deck)


## Conservative convex triangle classification against `cut` (exterior smooth=false):
## returns -1 if the entire triangle is guaranteed S < 0 (outside cut),
## +1 if the entire triangle is guaranteed S > 0 (deep inside removed core),
## or 0 if the triangle may straddle S = 0 and needs field evaluation / splitting.
static func _tri_classify_cut(cut: Dictionary, pa: Vector3, pb: Vector3, pc: Vector3, tri_bb: AABB) -> int:
	var c: Vector3 = cut.c
	var n: Vector3 = cut.n
	var d0: float = float(cut.d0)
	var amp: float = float(cut.amp)
	var qa := pa - c
	var qb := pb - c
	var qc := pc - c
	var na := qa.dot(n)
	var nb := qb.dot(n)
	var nc := qc.dot(n)
	if cut.transverse:
		var s_hi := d0 + amp * 1.02
		if na + s_hi < -0.02 and nb + s_hi < -0.02 and nc + s_hi < -0.02:
			return -1
		var s_lo := d0 - amp * 0.65
		if na + s_lo > 0.02 and nb + s_lo > 0.02 and nc + s_lo > 0.02:
			if (na > 0.02 and nb > 0.02 and nc > 0.02) or (cut.box as AABB).encloses(tri_bb):
				return 1
		return 0
	var box: AABB = cut.box
	if not box.intersects(tri_bb):
		return -1
	if cut.get("local_bite", false) and int(cut.get("chunk_kind", 2)) == ShipBuilder.CHUNK_STRUCTURE:
		var hx: float = float(cut.hx)
		var hy: float = float(cut.hy)
		var hz: float = float(cut.hz)
		var m_out := amp * 1.08 + 0.02
		if (qa.x > hx + m_out and qb.x > hx + m_out and qc.x > hx + m_out) \
				or (qa.x < -hx - m_out and qb.x < -hx - m_out and qc.x < -hx - m_out) \
				or (qa.y > hy + m_out and qb.y > hy + m_out and qc.y > hy + m_out) \
				or (qa.y < -hy - m_out and qb.y < -hy - m_out and qc.y < -hy - m_out) \
				or (qa.z > hz + m_out and qb.z > hz + m_out and qc.z > hz + m_out) \
				or (qa.z < -hz - m_out and qb.z < -hz - m_out and qc.z < -hz - m_out):
			return -1
		var in_x := hx - m_out
		var in_y := hy - m_out
		var in_z := hz - m_out
		if in_x > 0.0 and in_y > 0.0 and in_z > 0.0 \
				and absf(qa.x) <= in_x and absf(qb.x) <= in_x and absf(qc.x) <= in_x \
				and absf(qa.y) <= in_y and absf(qb.y) <= in_y and absf(qc.y) <= in_y \
				and absf(qa.z) <= in_z and absf(qb.z) <= in_z and absf(qc.z) <= in_z \
				and box.encloses(tri_bb):
			return 1
		return 0
	if cut.get("local_bite", false) and int(cut.get("chunk_kind", 2)) == ShipBuilder.CHUNK_APPENDAGE:
		var pad: AABB = (cut.chunk_aabb as AABB).grow(0.18)
		if not pad.intersects(tri_bb):
			return -1
		var s_hi := d0 + amp * 1.08
		if na + s_hi < -0.02 and nb + s_hi < -0.02 and nc + s_hi < -0.02:
			return -1
		var s_lo := d0 - amp * 1.08
		if na + s_lo > 0.02 and nb + s_lo > 0.02 and nc + s_lo > 0.02 \
				and pad.encloses(tri_bb) and box.encloses(tri_bb):
			return 1
		return 0
	var n_hi := -(d0 + amp * 1.08 + 0.02)
	if na < n_hi and nb < n_hi and nc < n_hi:
		return -1
	var u: Vector3 = cut.u
	var hu_out: float = float(cut.hu) * 1.20
	var au := qa.dot(u)
	var bu := qb.dot(u)
	var cu := qc.dot(u)
	if (au > hu_out and bu > hu_out and cu > hu_out) or (au < -hu_out and bu < -hu_out and cu < -hu_out):
		return -1
	var v: Vector3 = cut.v
	var hv_out: float = float(cut.hv) * 1.20
	var av := qa.dot(v)
	var bv := qb.dot(v)
	var cv := qc.dot(v)
	if (av > hv_out and bv > hv_out and cv > hv_out) or (av < -hv_out and bv < -hv_out and cv < -hv_out):
		return -1
	var n_lo := -(d0 - amp * 1.08 - 0.02)
	if na > n_lo and nb > n_lo and nc > n_lo:
		var hu_in: float = float(cut.hu) * 0.74
		var hv_in: float = float(cut.hv) * 0.74
		if absf(au) <= hu_in and absf(bu) <= hu_in and absf(cu) <= hu_in \
				and absf(av) <= hv_in and absf(bv) <= hv_in and absf(cv) <= hv_in \
				and box.encloses(tri_bb):
			return 1
	return 0


## Evaluates `cut` strictly within its active bounding region (or past the
## transverse cut plane), matching `_S()` verbatim so retention and extraction
## are exact mathematical complements.
static func _field_in_box(cut: Dictionary, p: Vector3, smooth := false) -> float:
	if (cut.box as AABB).has_point(p) or (cut.transverse and (p.z - cut.c.z) * cut.n.z > 0.0):
		return _field(cut, p, smooth)
	return FAR


## The tear field of section `si` at `p`: the worst of its tears.
func _S(si: int, p: Vector3, smooth := false) -> float:
	var cache: Dictionary = _scache[si][1 if smooth else 0]
	var hit: Variant = cache.get(p)
	if hit != null:
		return hit
	var s := FAR
	for cut: Dictionary in _cuts[si]:
		# A long fitting can cross the joint and extend beyond the
		# working box. A transverse break discards that entire end.
		s = maxf(s, _field_in_box(cut, p, smooth))
	cache[p] = s
	return s


static func _has_native_cut() -> bool:
	return OS.has_feature("single") and OS.get_environment("FLIP_NO_NATIVE") != "1" \
		and ClassDB.class_exists(&"FleetBroadphase") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"cut_skin_fast")


static func _has_native_stage2() -> bool:
	return _has_native_cut() \
		and ClassDB.class_has_method(&"FleetBroadphase", &"cut_skin_stage2") \
		and ClassDB.class_has_method(&"FleetBroadphase", &"emit_tris_stage2")


static func _has_native_stage2_section() -> bool:
	return _has_native_stage2() \
		and ClassDB.class_has_method(&"FleetBroadphase", &"cut_skin_stage2_section")


static func _has_native_classify() -> bool:
	return _has_native_cut() \
		and ClassDB.class_has_method(&"FleetBroadphase", &"classify_grid")


static func _has_native_shade_verts() -> bool:
	return _has_native_cut() \
		and ClassDB.class_has_method(&"FleetBroadphase", &"shade_verts")


static func _has_native_shade_whole() -> bool:
	return _has_native_cut() \
		and ClassDB.class_has_method(&"FleetBroadphase", &"shade_whole_verts")


static func _has_native_seam() -> bool:
	return _has_native_cut() \
		and ClassDB.class_has_method(&"FleetBroadphase", &"extract_seam_tris")


static func _has_native_solidify() -> bool:
	return _has_native_cut() \
		and ClassDB.class_has_method(&"FleetBroadphase", &"solidify_piece_shell")


static func _pack_solids(solids: Array) -> Array:
	var ns := solids.size()
	var sf := PackedFloat32Array()
	sf.resize(ns * 29)
	var si_a := PackedInt32Array()
	si_a.resize(ns)
	for i in ns:
		var e: Array = solids[i]
		var b: AABB = e[0]
		var inv: Transform3D = e[1]
		var s0: Array = e[2]
		var s1: Array = e[3]
		var fo := i * 29
		sf[fo + 0] = b.position.x; sf[fo + 1] = b.position.y; sf[fo + 2] = b.position.z
		sf[fo + 3] = b.end.x; sf[fo + 4] = b.end.y; sf[fo + 5] = b.end.z
		var bx := inv.basis.x; var by := inv.basis.y; var bz := inv.basis.z; var bo := inv.origin
		sf[fo + 6] = bx.x; sf[fo + 7] = by.x; sf[fo + 8] = bz.x
		sf[fo + 9] = bx.y; sf[fo + 10] = by.y; sf[fo + 11] = bz.y
		sf[fo + 12] = bx.z; sf[fo + 13] = by.z; sf[fo + 14] = bz.z
		sf[fo + 15] = bo.x; sf[fo + 16] = bo.y; sf[fo + 17] = bo.z
		sf[fo + 18] = float(s0[0]); sf[fo + 19] = float(s1[0])
		sf[fo + 20] = maxf(float(s0[1]), 0.02) * 0.5; sf[fo + 21] = maxf(float(s1[1]), 0.02) * 0.5
		sf[fo + 22] = maxf(float(s0[2]), 0.02) * 0.5; sf[fo + 23] = maxf(float(s1[2]), 0.02) * 0.5
		sf[fo + 24] = float(s0[4]); sf[fo + 25] = float(s1[4])
		sf[fo + 26] = float(s0[3]); sf[fo + 27] = float(s1[3])
		sf[fo + 28] = float(e[5])
		si_a[i] = 1 if int(e[4]) > 0 else 0
	return [sf, si_a]


static func _pack_mods(mods: Array) -> Array:
	var nm := mods.size()
	var mf := PackedFloat32Array()
	mf.resize(nm * 6)
	var mi := PackedInt32Array()
	mi.resize(nm * 2)
	for i in nm:
		var m: Array = mods[i]
		var b: AABB = m[0]
		var fo := i * 6
		mf[fo + 0] = b.position.x; mf[fo + 1] = b.position.y; mf[fo + 2] = b.position.z
		mf[fo + 3] = b.end.x; mf[fo + 4] = b.end.y; mf[fo + 5] = b.end.z
		mi[i * 2] = int(m[1])
		mi[i * 2 + 1] = 1 if (m[2] in MACH_TYPES) else 0
	return [mf, mi]


static func _pack_cuts(cuts: Array) -> Array:
	var nc := cuts.size()
	if nc == 0:
		return []
	for k in nc:
		if not (cuts[k] is Dictionary) or not (cuts[k] as Dictionary).has("c"):
			return []
	var cf := PackedFloat32Array()
	cf.resize(nc * 40)
	var ci := PackedInt32Array()
	ci.resize(nc * 4)
	for k in nc:
		var cut: Dictionary = cuts[k]
		var fo := k * 40
		var io := k * 4
		var c: Vector3 = cut.c
		var n: Vector3 = cut.n
		var u: Vector3 = cut.u
		var v: Vector3 = cut.v
		var b: AABB = cut.box
		cf[fo + 0] = c.x; cf[fo + 1] = c.y; cf[fo + 2] = c.z
		cf[fo + 3] = n.x; cf[fo + 4] = n.y; cf[fo + 5] = n.z
		cf[fo + 6] = u.x; cf[fo + 7] = u.y; cf[fo + 8] = u.z
		cf[fo + 9] = v.x; cf[fo + 10] = v.y; cf[fo + 11] = v.z
		cf[fo + 12] = b.position.x; cf[fo + 13] = b.position.y; cf[fo + 14] = b.position.z
		cf[fo + 15] = b.end.x; cf[fo + 16] = b.end.y; cf[fo + 17] = b.end.z
		if cut.has("chunk_aabb"):
			var ca: AABB = cut.chunk_aabb
			cf[fo + 18] = ca.position.x; cf[fo + 19] = ca.position.y; cf[fo + 20] = ca.position.z
			cf[fo + 21] = ca.end.x; cf[fo + 22] = ca.end.y; cf[fo + 23] = ca.end.z
		cf[fo + 24] = float(cut.hu); cf[fo + 25] = float(cut.hv)
		cf[fo + 26] = float(cut.d0); cf[fo + 27] = float(cut.amp)
		cf[fo + 28] = float(cut.big); cf[fo + 29] = float(cut.f1)
		cf[fo + 30] = float(cut.f2); cf[fo + 31] = float(cut.f3)
		if cut.has("slope"):
			var sl: Vector2 = cut.slope
			cf[fo + 32] = sl.x; cf[fo + 33] = sl.y
		if cut.has("rake"):
			var rk: Vector2 = cut.rake
			cf[fo + 34] = rk.x; cf[fo + 35] = rk.y
		cf[fo + 36] = float(cut.get("pitch", 3.0))
		cf[fo + 37] = float(cut.get("t", 0.35))
		cf[fo + 38] = float(cut.get("cell", 2.0))
		ci[io + 0] = int(cut.seed)
		var fl := 0
		if bool(cut.transverse):
			fl |= 1
		if bool(cut.get("local_bite", false)):
			fl |= 2
			var ck := int(cut.get("chunk_kind", 2))
			if ck == ShipBuilder.CHUNK_APPENDAGE:
				fl |= 8
			elif ck == ShipBuilder.CHUNK_STRUCTURE:
				fl |= 16
		if bool(cut.hab):
			fl |= 4
		ci[io + 1] = fl
	return [cf, ci]


func _setup_section(si: int) -> void:
	_scache[si] = [{}, {}]
	_buckled[si] = {}
	_cuts_packed[si] = _pack_cuts(_cuts[si]) if _has_native_cut() else []
	var emax := INF
	var band := 0.0
	var fine := 0.0
	var ao := 0.0
	var local_n := 0
	for cut: Dictionary in _cuts[si]:
		if bool(cut.get("local_bite", false)):
			local_n += 1
		emax = minf(emax, float(cut.cell) * (2.2 if _skin_only else 0.76))
		if not _skin_only:
			fine = maxf(fine, float(cut.amp) * 0.55 + 2.5)
		band = maxf(band, float(cut.d0) + float(cut.amp) + float(cut.depth) + float(cut.cell) * 2.0)
		ao = maxf(ao, float(cut.depth) * 0.65)
	if not _skin_only and local_n >= 6:
		# Cap micro-tessellation across 6-30+ overlapping explosion chunk wounds
		# so magazine/reactor blasts build Stage-2 rapidly without 1M-vertex bloat.
		var mult := clampf(1.0 + float(local_n - 4) * 0.085, 1.0, 2.5)
		emax = minf(emax * mult, 2.1)
	_emax[si] = maxf(emax, 2.4) if _skin_only else emax
	_band[si] = band
	_fine[si] = fine
	_ao[si] = ao
	if _skin_only:
		_solids[si] = []
		_mods[si] = []
		_axis[si] = Vector2.ZERO
		return
	# Hull pieces of the section, for telling inside from out.
	var solids: Array = []
	for pi in _def.parts.size():
		var part: Dictionary = _def.parts[pi]
		if _lay.part_section[pi] != si or not part.collide or part.get("hollow", false) or part.get("open", false):
			continue
		var secs: Array = part.sections
		var inv: Transform3D = (part.xf as Transform3D).affine_inverse()
		var boxes := ShipBuilder._loft_boxes(part)
		for k in boxes.size():
			solids.append([boxes[k], inv, secs[k], secs[k + 1], part.round, part.chamfer])
	_solids[si] = solids
	var mods: Array = []
	for mi in _def.modules.size():
		var md: Dictionary = _def.modules[mi]
		if _lay.module_section[md.id] != si:
			continue
		var t: String = md.type
		if t == "railgun" and (md.size as Vector3).x * md.size.y * md.size.z < 60.0:
			continue   # turret mounts sit on the hull, not in it
		if t in MACH_TYPES or t in HAB_TYPES:
			mods.append([AABB(md.center - md.size * 0.5, md.size), mi, t])
	_mods[si] = mods
	if _has_native_cut():
		_solids_packed[si] = _pack_solids(solids)
		_mods_packed[si] = _pack_mods(mods)
	var sb: AABB = _lay.sec_boxes[si] if _lay.sec_has[si] else AABB()
	_axis[si] = Vector2(sb.get_center().x, sb.get_center().y)


## Whether `p` is inside section `si`'s hull, `inset` in from its plating
## (and `zin` in from the ends of each hull piece).
func _inside(si: int, p: Vector3, inset: float, zin := 0.0) -> bool:
	for e: Array in _solids[si]:
		if not (e[0] as AABB).has_point(p):
			continue
		var lp: Vector3 = (e[1] as Transform3D) * p
		var s0: Array = e[2]
		var s1: Array = e[3]
		var z0: float = s0[0]
		var z1: float = s1[0]
		if lp.z < minf(z0, z1) + zin or lp.z > maxf(z0, z1) - zin:
			continue
		var f := 0.0 if absf(z1 - z0) < 1e-5 else (lp.z - z0) / (z1 - z0)
		var w := lerpf(maxf(s0[1], 0.02), maxf(s1[1], 0.02), f) * 0.5 - inset
		var h := lerpf(maxf(s0[2], 0.02), maxf(s1[2], 0.02), f) * 0.5 - inset
		if w <= 0.0 or h <= 0.0:
			continue
		var dx := absf(lp.x - lerpf(s0[4], s1[4], f))
		var dy := absf(lp.y - lerpf(s0[3], s1[3], f))
		if int(e[4]) > 0:
			if (dx * dx) / (w * w) + (dy * dy) / (h * h) <= 1.0:
				return true
		elif dx <= w and dy <= h and (float(e[5]) <= 0.0 or dx + dy <= w + h - float(e[5]) * minf(w, h)):
			return true
	return false


# --- Cutting ------------------------------------------------------------------

## Splits triangle `t` [a, b, c, na, nb, nc, ca, cb, cc] of section `si` finely
## near its tear and cuts it back to what is left. The pieces kept go to
## `kept` as t + [sa, sb, sc, whether the tear cut it]; the line the tear left
## across each to `segs` as [from, to, face normal, toward the torn-away
## side, colour].
func _cut_tri(si: int, t: Array, emax: float, kept: Array, segs: Array, smooth := false) -> void:
	# The interior tears in smooth lobes: no fine teeth or soot band to resolve.
	var band: float = 0.0 if smooth else _fine[si]
	var lip := 1.25 if smooth else 1.65
	var cache: Dictionary = _scache[si][1 if smooth else 0]
	var stack: Array = [t]
	while not stack.is_empty():
		var x: Array = stack.pop_back()
		var a: Vector3 = x[0]
		var b: Vector3 = x[1]
		var c: Vector3 = x[2]
		# Adjacent faces and the children of a split share almost every
		# vertex. A miss computes the signed field once per section.
		var sa: float = cache.get(a, INF)
		if sa == INF:
			sa = _S(si, a, smooth)
		var sb: float = cache.get(b, INF)
		if sb == INF:
			sb = _S(si, b, smooth)
		var sc: float = cache.get(c, INF)
		if sc == INF:
			sc = _S(si, c, smooth)
		var lab := a.distance_squared_to(b)
		var lbc := b.distance_squared_to(c)
		var lca := c.distance_squared_to(a)
		var l2 := maxf(lab, maxf(lbc, lca))
		if l2 > emax * emax:
			var lm := sqrt(l2) * lip
			var smax := maxf(sa, maxf(sb, sc))
			var smin := minf(sa, minf(sb, sc))
			var split := false
			if smin <= FAR * 0.5:
				var bb := AABB(a, Vector3.ZERO).expand(b).expand(c)
				for cut: Dictionary in _cuts[si]:
					if (cut.box as AABB).intersects(bb):
						split = true
						break
			else:
				# Only where the tear may cross it (the field changes at most
				# about twice as fast as distance), and finer in the soot band.
				split = smax > -(lm + (band if l2 > 4.0 * emax * emax else 0.0)) and smin < lm
			if not split and smax < 0.0 and l2 > emax * emax * 1.5:
				var cm := (a + b + c) * (1.0 / 3.0)
				if _S(si, cm, smooth) >= 0.0:
					split = true
			if split:
				_halve(x, stack)
				continue
		if sa >= 0.0 and sb >= 0.0 and sc >= 0.0:
			continue
		if sa < 0.0 and sb < 0.0 and sc < 0.0:
			kept.append([a, b, c, x[3], x[4], x[5], x[6], x[7], x[8], sa, sb, sc, false])
			continue
		_clip_leaf(x, [sa, sb, sc], kept, segs, _cuts[si], smooth)


## Splits piece `x` ([a, b, c, normals, colours]) in two across its longest
## edge, into `out`.
static func _halve(x: Array, out: Array) -> void:
	var a: Vector3 = x[0]
	var b: Vector3 = x[1]
	var c: Vector3 = x[2]
	var na: Vector3 = x[3]
	var nb: Vector3 = x[4]
	var nc: Vector3 = x[5]
	var ca: Color = x[6]
	var cb: Color = x[7]
	var cc: Color = x[8]
	var lab := a.distance_squared_to(b)
	var lbc := b.distance_squared_to(c)
	var lca := c.distance_squared_to(a)
	if lab >= lbc and lab >= lca:
		var m := (a + b) * 0.5
		var nm := _mid_n(na, nb)
		var cm := ca.lerp(cb, 0.5)
		out.append([a, m, c, na, nm, nc, ca, cm, cc])
		out.append([m, b, c, nm, nb, nc, cm, cb, cc])
	elif lbc >= lca:
		var m := (b + c) * 0.5
		var nm := _mid_n(nb, nc)
		var cm := cb.lerp(cc, 0.5)
		out.append([a, b, m, na, nb, nm, ca, cb, cm])
		out.append([a, m, c, na, nm, nc, ca, cm, cc])
	else:
		var m := (c + a) * 0.5
		var nm := _mid_n(nc, na)
		var cm := cc.lerp(ca, 0.5)
		out.append([a, b, m, na, nb, nm, ca, cb, cm])
		out.append([m, b, c, nm, nb, nc, cm, cb, cc])


static func _max_edge2(x: Array) -> float:
	var a: Vector3 = x[0]
	var b: Vector3 = x[1]
	var c: Vector3 = x[2]
	return maxf(a.distance_squared_to(b), maxf(b.distance_squared_to(c), c.distance_squared_to(a)))


static func _mid_n(a: Vector3, b: Vector3) -> Vector3:
	var m := a + b
	return m.normalized() if m.length_squared() > 1e-8 else a


## Computes exact crossing parameter t in [0, 1] along edge pi->pj.
## Falls back to 8-step bisection ONLY when one endpoint is FAR (outside cut.box),
## avoiding the -1e9 cliff that otherwise collapses t onto the inside vertex.
## When `bias_removed` is true, returns the guaranteed-removed (S >= 0, inside box)
## endpoint so detached pieces never emit vertices outside `cut.box`.
static func _cross_t_single(cut: Dictionary, pi: Vector3, pj: Vector3, si: float, sj: float,
		smooth := false, bias_removed := false) -> float:
	if si > FAR * 0.5 and sj > FAR * 0.5 and absf(si - sj) <= 2.2 * pi.distance_to(pj) + 0.25:
		return si / (si - sj)
	var lo := 0.0
	var hi := 1.0
	var i_in := si >= 0.0
	for _k in 8:
		var mid := (lo + hi) * 0.5
		if (_field_in_box(cut, pi.lerp(pj, mid), smooth) >= 0.0) == i_in:
			lo = mid
		else:
			hi = mid
	if bias_removed:
		return lo if i_in else hi
	return (lo + hi) * 0.5


static func _cross_t_cuts(cuts: Array, pi: Vector3, pj: Vector3, si: float, sj: float, smooth := false) -> float:
	if cuts.is_empty() or (si > FAR * 0.5 and sj > FAR * 0.5 and absf(si - sj) <= 2.2 * pi.distance_to(pj) + 0.25):
		return si / (si - sj)
	var lo := 0.0
	var hi := 1.0
	var i_in := si >= 0.0
	for _k in 8:
		var mid := (lo + hi) * 0.5
		var pm := pi.lerp(pj, mid)
		var sm := FAR
		for cut: Dictionary in cuts:
			sm = maxf(sm, _field_in_box(cut, pm, smooth))
		if (sm >= 0.0) == i_in:
			lo = mid
		else:
			hi = mid
	return (lo + hi) * 0.5


static func _clip_leaf(x: Array, s: Array, kept: Array, segs: Array, cuts: Array = [], smooth := false) -> void:
	var pp: Array = []
	var nn: Array = []
	var cc: Array = []
	var ss: Array = []
	var cross: Array = []
	var outp := Vector3.ZERO
	var nout := 0
	for i in 3:
		var j := (i + 1) % 3
		var si: float = s[i]
		var sj: float = s[j]
		var pi: Vector3 = x[i]
		if si < 0.0:
			pp.append(pi)
			nn.append(x[3 + i])
			cc.append(x[6 + i])
			ss.append(si)
		else:
			outp += pi
			nout += 1
		if (si < 0.0) != (sj < 0.0):
			var f := _cross_t_cuts(cuts, pi, x[j], si, sj, smooth)
			var q := pi.lerp(x[j], f)
			pp.append(q)
			nn.append(_mid_n((x[3 + i] as Vector3).lerp(x[3 + j], f), x[3 + i]))
			cc.append((x[6 + i] as Color).lerp(x[6 + j], f))
			ss.append(0.0)
			cross.append(q)
	for k in range(1, pp.size() - 1):
		kept.append([pp[0], pp[k], pp[k + 1], nn[0], nn[k], nn[k + 1], cc[0], cc[k], cc[k + 1], ss[0], ss[k], ss[k + 1], true])
	if cross.size() != 2 or nout == 0:
		return
	var q0: Vector3 = cross[0]
	var q1: Vector3 = cross[1]
	var fn: Vector3 = ((x[3] as Vector3) + x[4] + x[5]).normalized()
	var e := q1 - q0
	if e.length_squared() < 1e-10:
		return
	e = e.normalized()
	var od := outp / float(nout) - (q0 + q1) * 0.5
	od -= e * od.dot(e)
	od -= fn * od.dot(fn)
	if od.length_squared() < 1e-10:
		return
	var rt_mid := ((pp[0] as Vector3) + (pp[1] as Vector3) + (pp[2] as Vector3)) / 3.0 if pp.size() >= 3 else (q0 + q1) * 0.5
	segs.append([q0, q1, fn, od.normalized(), cc[0], rt_mid])


# --- Plating ------------------------------------------------------------------

func _skin_chunk(si: int, key: String) -> Array:
	var sk: Dictionary = result.skin
	if not sk.has(si):
		sk[si] = {}
	var d: Dictionary = sk[si]
	if not d.has(key):
		d[key] = [PackedVector3Array(), PackedVector3Array(), PackedColorArray()]
	return d[key]


func _chunk(key: String) -> Array:
	var ex: Dictionary = result.extra
	if not ex.has(key):
		ex[key] = [PackedVector3Array(), PackedVector3Array(), PackedColorArray()]
	return ex[key]


## Triangles [t0, t1) of section `si`'s `key` plating: copied where no tear
## comes near, else cut back, scorched, lined inside, edged hot and peeled.
func _skin(si: int, key: String, t0: int, t1: int, src_dict: Dictionary = {}) -> void:
	var src: Array = src_dict[key] if not src_dict.is_empty() else _sec_surf[si][key]
	var verts: PackedVector3Array = src[0]
	var norms: PackedVector3Array = src[1]
	var out := _skin_chunk(si, key)
	var base: Color = ShipBuilder._merge_bucket(_livery, key)[1]
	var cuts: Array = _cuts[si]
	var shell := key in ["hull", "hull2", "hull3", "alien", "alien2", "engine"]
	var prov_panel := shell or key in ["cover_hull", "cover_hull2", "cover_hull3", "accent", "cover_accent"]
	var todo: Array = []
	var run := -1
	# A transverse tear has a strict lower bound on removed depth.
	# Entire end plates on the discarded side need no subdivision.
	var first: Dictionary = cuts[0]
	var transverse: bool = first.transverse and cuts.size() == 1
	var direction: float = first.n.z
	var limit: float = first.c.z * direction - (first.d0 - 0.59 * first.amp)
	var region: AABB = first.box
	if _skin_only:
		var src_uv := PackedVector2Array()
		if ShipBuilder._merge_bucket(_livery, key)[0] in ["_hull_panel", "metal"]:
			if src.size() > 2 and src[2] is PackedVector2Array and (src[2] as PackedVector2Array).size() == verts.size():
				src_uv = src[2]
			elif src.size() > 3 and src[3] is PackedVector2Array and (src[3] as PackedVector2Array).size() == verts.size():
				src_uv = src[3]
		var has_uv := not src_uv.is_empty()
		var out_uv := PackedVector2Array()
		if has_uv:
			if out.size() == 3:
				out.append(PackedVector2Array())
			out_uv = out[3]
		var pk_cuts: Array = _cuts_packed.get(si, [])
		if not pk_cuts.is_empty():
			var nres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"cut_skin_fast",
				verts, norms, src_uv, t0, t1, pk_cuts[0], pk_cuts[1], 1 if prov_panel else 0, float(_def.length))
			if nres is Array and (nres as Array).size() == 3:
				var nv: PackedVector3Array = nres[0]
				var nn: PackedVector3Array = nres[1]
				var nuv: PackedVector2Array = nres[2]
				var ov_n: PackedVector3Array = out[0]
				var on_n: PackedVector3Array = out[1]
				var oc_n: PackedColorArray = out[2]
				if ov_n.is_empty():
					out[0] = nv
					out[1] = nn
					var add_c := PackedColorArray()
					add_c.resize(nv.size())
					add_c.fill(base)
					out[2] = add_c
					if has_uv:
						out[3] = nuv
				else:
					ov_n.append_array(nv)
					on_n.append_array(nn)
					var add_c := PackedColorArray()
					add_c.resize(nv.size())
					add_c.fill(base)
					oc_n.append_array(add_c)
					if has_uv:
						out_uv.append_array(nuv)
						out[3] = out_uv
				return
		# Pre-extract scalar cut bounds once per batch so 90%+ of triangles skip
		# AABB/Array allocations and function calls completely!
		var ncuts := cuts.size()
		var c_x0 := PackedFloat32Array(); c_x0.resize(ncuts)
		var c_x1 := PackedFloat32Array(); c_x1.resize(ncuts)
		var c_y0 := PackedFloat32Array(); c_y0.resize(ncuts)
		var c_y1 := PackedFloat32Array(); c_y1.resize(ncuts)
		var c_z0 := PackedFloat32Array(); c_z0.resize(ncuts)
		var c_z1 := PackedFloat32Array(); c_z1.resize(ncuts)
		var c_tr := PackedByteArray(); c_tr.resize(ncuts)
		var c_cz := PackedFloat32Array(); c_cz.resize(ncuts)
		var c_nz := PackedFloat32Array(); c_nz.resize(ncuts)
		var c_lim := PackedFloat32Array(); c_lim.resize(ncuts)
		var ux0 := INF; var uy0 := INF; var uz0 := INF
		var ux1 := -INF; var uy1 := -INF; var uz1 := -INF
		var lux0 := INF; var luy0 := INF; var luz0 := INF
		var lux1 := -INF; var luy1 := -INF; var luz1 := -INF
		var tr_idx := PackedInt32Array()
		var loc_idx := PackedInt32Array()
		var any_tr := false
		for ci in ncuts:
			var cut: Dictionary = cuts[ci]
			var cb: AABB = cut.box
			c_x0[ci] = cb.position.x; c_x1[ci] = cb.end.x
			c_y0[ci] = cb.position.y; c_y1[ci] = cb.end.y
			c_z0[ci] = cb.position.z; c_z1[ci] = cb.end.z
			ux0 = minf(ux0, cb.position.x); ux1 = maxf(ux1, cb.end.x)
			uy0 = minf(uy0, cb.position.y); uy1 = maxf(uy1, cb.end.y)
			uz0 = minf(uz0, cb.position.z); uz1 = maxf(uz1, cb.end.z)
			if cut.transverse:
				any_tr = true
				c_tr[ci] = 1
				tr_idx.append(ci)
				c_cz[ci] = (cut.c as Vector3).z
				c_nz[ci] = (cut.n as Vector3).z
				c_lim[ci] = c_cz[ci] * c_nz[ci] - (float(cut.d0) - 0.65 * float(cut.amp))
				if c_nz[ci] > 0.0:
					uz1 = INF
				else:
					uz0 = -INF
			else:
				loc_idx.append(ci)
				lux0 = minf(lux0, cb.position.x); lux1 = maxf(lux1, cb.end.x)
				luy0 = minf(luy0, cb.position.y); luy1 = maxf(luy1, cb.end.y)
				luz0 = minf(luz0, cb.position.z); luz1 = maxf(luz1, cb.end.z)
		var has_loc := not loc_idx.is_empty()
		var p_min := clampf(float(_def.length) * 0.012, 1.10, 4.5)
		var p_max := maxf(4.0, float(_def.length) * 0.025)
		var detail_l2_lim := maxf(64.0, pow(float(_def.length) * 0.15, 2.0))
		var active_cuts: Array = []
		var pstack: Array = []
		var p_kept: Array = []
		var p_segs: Array = []
		for t in range(t0, t1):
			var a := verts[t * 3]
			var b := verts[t * 3 + 1]
			var c := verts[t * 3 + 2]
			var tz0 := minf(a.z, minf(b.z, c.z))
			var tz1 := maxf(a.z, maxf(b.z, c.z))
			if tz1 < uz0 or tz0 > uz1:
				if run < 0:
					run = t
				continue
			var tx0 := minf(a.x, minf(b.x, c.x))
			var tx1 := maxf(a.x, maxf(b.x, c.x))
			var ty0 := minf(a.y, minf(b.y, c.y))
			var ty1 := maxf(a.y, maxf(b.y, c.y))
			if not any_tr and (tx1 < ux0 or tx0 > ux1 or ty1 < uy0 or ty0 > uy1):
				if run < 0:
					run = t
				continue
			# Fast O(1) centroid cull for non-shell surface details (greebles,
			# metal trim, dark vents, stripes — ~75% of all triangles!).
			if not prov_panel:
				var top_l2 := maxf(a.distance_squared_to(b), maxf(b.distance_squared_to(c), c.distance_squared_to(a)))
				if top_l2 <= detail_l2_lim:
					var mid := (a + b + c) * (1.0 / 3.0)
					var kill := false
					for ci in tr_idx:
						if mid.z * c_nz[ci] >= c_lim[ci]:
							kill = true
							break
						if (mid.z - c_cz[ci]) * c_nz[ci] > 0.0 \
								or (mid.x >= c_x0[ci] and mid.x <= c_x1[ci] and mid.y >= c_y0[ci] and mid.y <= c_y1[ci] and mid.z >= c_z0[ci] and mid.z <= c_z1[ci]):
							if _field(cuts[ci], mid) >= 0.0:
								kill = true
								break
					if not kill and has_loc and mid.x >= lux0 and mid.x <= lux1 and mid.y >= luy0 and mid.y <= luy1 and mid.z >= luz0 and mid.z <= luz1:
						for ci in loc_idx:
							if mid.x >= c_x0[ci] and mid.x <= c_x1[ci] and mid.y >= c_y0[ci] and mid.y <= c_y1[ci] and mid.z >= c_z0[ci] and mid.z <= c_z1[ci]:
								if _field(cuts[ci], mid) >= 0.0:
									kill = true
									break
					if kill:
						if run >= 0:
							if has_uv:
								if out_uv.size() < (out[0] as PackedVector3Array).size():
									out_uv.resize((out[0] as PackedVector3Array).size())
								out_uv.append_array(src_uv.slice(run * 3, t * 3))
							_copy_run(out, verts, norms, run, t, base)
							run = -1
					else:
						if run < 0:
							run = t
					continue
			active_cuts.clear()
			var dropped := false
			var bb_made := false
			var bb := AABB()
			for ci in tr_idx:
				var nz_i := c_nz[ci]
				var min_zn := minf(a.z * nz_i, minf(b.z * nz_i, c.z * nz_i))
				if min_zn >= c_lim[ci]:
					dropped = true
					break
				var max_zn := maxf(a.z * nz_i, maxf(b.z * nz_i, c.z * nz_i))
				if max_zn <= c_cz[ci] * nz_i \
						and (tx1 < c_x0[ci] or tx0 > c_x1[ci] or ty1 < c_y0[ci] or ty0 > c_y1[ci] or tz1 < c_z0[ci] or tz0 > c_z1[ci]):
					continue
				if not bb_made:
					bb = AABB(Vector3(tx0, ty0, tz0), Vector3(tx1 - tx0, ty1 - ty0, tz1 - tz0))
					bb_made = true
				var cls := _tri_classify_cut(cuts[ci], a, b, c, bb)
				if cls > 0:
					dropped = true
					break
				if cls == 0:
					active_cuts.append(cuts[ci])
			if not dropped and has_loc and not (tx1 < lux0 or tx0 > lux1 or ty1 < luy0 or ty0 > luy1 or tz1 < luz0 or tz0 > luz1):
				for ci in loc_idx:
					if tx1 < c_x0[ci] or tx0 > c_x1[ci] or ty1 < c_y0[ci] or ty0 > c_y1[ci] or tz1 < c_z0[ci] or tz0 > c_z1[ci]:
						continue
					if not bb_made:
						bb = AABB(Vector3(tx0, ty0, tz0), Vector3(tx1 - tx0, ty1 - ty0, tz1 - tz0))
						bb_made = true
					var cls := _tri_classify_cut(cuts[ci], a, b, c, bb)
					if cls > 0:
						dropped = true
						break
					if cls == 0:
						active_cuts.append(cuts[ci])
			if dropped:
				if run >= 0:
					if has_uv:
						if out_uv.size() < (out[0] as PackedVector3Array).size():
							out_uv.resize((out[0] as PackedVector3Array).size())
						out_uv.append_array(src_uv.slice(run * 3, t * 3))
					_copy_run(out, verts, norms, run, t, base)
					run = -1
				continue
			if active_cuts.is_empty():
				if run < 0:
					run = t
				continue
			if run >= 0:
				if has_uv:
					if out_uv.size() < (out[0] as PackedVector3Array).size():
						out_uv.resize((out[0] as PackedVector3Array).size())
					out_uv.append_array(src_uv.slice(run * 3, t * 3))
				_copy_run(out, verts, norms, run, t, base)
				run = -1
			var sa0 := FAR; var sb0 := FAR; var sc0 := FAR
			var local_emax := INF
			var local_amp := 0.35
			var min_r := INF
			var min_big := INF
			var local_has_bite := false
			for cut: Dictionary in active_cuts:
				var cr := minf(float(cut.hu), float(cut.hv))
				if cut.get("local_bite", false):
					local_has_bite = true
					local_emax = minf(local_emax, minf(float(cut.cell) * 0.80, cr * 0.45))
					min_r = minf(min_r, cr)
					min_big = minf(min_big, float(cut.big))
				else:
					local_emax = minf(local_emax, maxf(p_min, minf(float(cut.cell) * 1.35, cr * 0.85)))
				local_amp = maxf(local_amp, float(cut.amp) * 1.15)
				sa0 = maxf(sa0, _field_in_box(cut, a))
				sb0 = maxf(sb0, _field_in_box(cut, b))
				sc0 = maxf(sc0, _field_in_box(cut, c))
			var p_floor := 0.32 if (prov_panel and local_has_bite) else (p_min if prov_panel else p_min * 2.2)
			if _skin_only and local_has_bite:
				var n_cuts := cuts.size()
				if n_cuts >= 8:
					local_emax *= 2.0
					p_floor = maxf(p_floor, clampf(float(_def.length) * 0.018, 1.35, 3.8))
				elif n_cuts >= 3:
					local_emax *= 1.55
					p_floor = maxf(p_floor, clampf(float(_def.length) * 0.013, 0.95, 2.6))
				elif n_cuts >= 2:
					local_emax *= 1.35
					p_floor = maxf(p_floor, clampf(float(_def.length) * 0.010, 0.70, 1.8))
			var p_hi := maxf(p_max, p_floor)
			var p_emax := clampf(local_emax, p_floor, p_hi)
			var p_emax2 := p_emax * p_emax
			var ch_lim_frac := 0.55 if _skin_only else 0.25
			var ch_lim2 := (min_r * ch_lim_frac) * (min_r * ch_lim_frac)
			var big_cut := -min_big * 0.85
			var classify_lim2 := p_emax2 * 9.0
			pstack.clear()
			pstack.append([a, b, c, norms[t * 3], norms[t * 3 + 1], norms[t * 3 + 2], sa0, sb0, sc0])
			var p_splits := 0
			while not pstack.is_empty():
				var cur: Array = pstack.pop_back()
				var pa: Vector3 = cur[0]
				var pb: Vector3 = cur[1]
				var pc: Vector3 = cur[2]
				var sa: float = cur[6]
				var sb: float = cur[7]
				var sc: float = cur[8]
				var smax := maxf(sa, maxf(sb, sc))
				var smin := minf(sa, minf(sb, sc))
				if smin > local_amp:
					continue
				var lab := pa.distance_squared_to(pb)
				var lbc := pb.distance_squared_to(pc)
				var lca := pc.distance_squared_to(pa)
				var l2 := maxf(lab, maxf(lbc, lca))
				if l2 > classify_lim2 or smax <= FAR * 0.5:
					var sub_bb := AABB(pa, Vector3.ZERO).expand(pb).expand(pc)
					var any_zero := false
					var sub_drop := false
					for cut: Dictionary in active_cuts:
						var cls := _tri_classify_cut(cut, pa, pb, pc, sub_bb)
						if cls > 0:
							sub_drop = true
							break
						if cls == 0:
							any_zero = true
					if sub_drop:
						continue
					if not any_zero:
						for v in 3:
							_put(out, cur[v], cur[3 + v], base)
						continue
				if l2 > p_emax2 and p_splits < 4096:
					var want_split := false
					var lm := sqrt(l2) * 1.65 + local_amp
					if local_has_bite:
						if smin > FAR * 0.5:
							want_split = (smax > -lm and smin < lm) or (l2 >= ch_lim2 and smax > -lm * 2.0)
						else:
							want_split = smax <= FAR * 0.5 or smax > -lm or l2 >= ch_lim2
					else:
						want_split = smax <= FAR * 0.5 or (smax > -lm and smin < lm)
					if want_split:
						p_splits += 1
						var na: Vector3 = cur[3]; var nb: Vector3 = cur[4]; var nc: Vector3 = cur[5]
						if lab >= lbc and lab >= lca:
							var m := (pa + pb) * 0.5
							var nm := _mid_n(na, nb)
							var sm := FAR
							for cut: Dictionary in active_cuts:
								sm = maxf(sm, _field_in_box(cut, m))
							pstack.append([pa, m, pc, na, nm, nc, sa, sm, sc])
							pstack.append([m, pb, pc, nm, nb, nc, sm, sb, sc])
						elif lbc >= lca:
							var m := (pb + pc) * 0.5
							var nm := _mid_n(nb, nc)
							var sm := FAR
							for cut: Dictionary in active_cuts:
								sm = maxf(sm, _field_in_box(cut, m))
							pstack.append([pa, pb, m, na, nb, nm, sa, sb, sm])
							pstack.append([pa, m, pc, na, nm, nc, sa, sm, sc])
						else:
							var m := (pc + pa) * 0.5
							var nm := _mid_n(nc, na)
							var sm := FAR
							for cut: Dictionary in active_cuts:
								sm = maxf(sm, _field_in_box(cut, m))
							pstack.append([pa, pb, m, na, nb, nm, sa, sb, sm])
							pstack.append([m, pb, pc, nm, nb, nc, sm, sb, sc])
						continue
				if smin >= 0.0:
					continue
				if smax <= 0.0:
					if local_has_bite and l2 > p_emax2 * 0.25 and p_splits < 4096:
						var cm := (pa + pb + pc) * (1.0 / 3.0)
						var sm_c := FAR
						for cut: Dictionary in active_cuts:
							sm_c = maxf(sm_c, _field_in_box(cut, cm))
						if sm_c >= 0.0:
							p_splits += 1
							var na: Vector3 = cur[3]; var nb: Vector3 = cur[4]; var nc: Vector3 = cur[5]
							if lab >= lbc and lab >= lca:
								var m := (pa + pb) * 0.5
								var nm := _mid_n(na, nb)
								var sm := FAR
								for cut: Dictionary in active_cuts:
									sm = maxf(sm, _field_in_box(cut, m))
								pstack.append([pa, m, pc, na, nm, nc, sa, sm, sc])
								pstack.append([m, pb, pc, nm, nb, nc, sm, sb, sc])
							elif lbc >= lca:
								var m := (pb + pc) * 0.5
								var nm := _mid_n(nb, nc)
								var sm := FAR
								for cut: Dictionary in active_cuts:
									sm = maxf(sm, _field_in_box(cut, m))
								pstack.append([pa, pb, m, na, nb, nm, sa, sb, sm])
								pstack.append([pa, m, pc, na, nm, nc, sa, sm, sc])
							else:
								var m := (pc + pa) * 0.5
								var nm := _mid_n(nc, na)
								var sm := FAR
								for cut: Dictionary in active_cuts:
									sm = maxf(sm, _field_in_box(cut, m))
								pstack.append([pa, pb, m, na, nb, nm, sa, sb, sm])
								pstack.append([m, pb, pc, nm, nb, nc, sm, sb, sc])
							continue
					for v in 3:
						_put(out, cur[v], cur[3 + v], base)
					continue
				p_kept.clear()
				p_segs.clear()
				_clip_leaf([pa, pb, pc, cur[3], cur[4], cur[5], base, base, base], [sa, sb, sc], p_kept, p_segs, active_cuts)
				for kt: Array in p_kept:
					for v in 3:
						_put(out, kt[v], kt[3 + v], base)
		if run >= 0:
			if has_uv:
				if out_uv.size() < (out[0] as PackedVector3Array).size():
					out_uv.resize((out[0] as PackedVector3Array).size())
				out_uv.append_array(src_uv.slice(run * 3, t1 * 3))
			_copy_run(out, verts, norms, run, t1, base)
		if has_uv:
			if out_uv.size() < (out[0] as PackedVector3Array).size():
				out_uv.resize((out[0] as PackedVector3Array).size())
			out[3] = out_uv
		return
	if _has_native_stage2_section() and not OS.has_feature("web"):
		var pk_cuts_s2: Array = _cuts_packed.get(si, [])
		var pk_sols_s2: Array = _solids_packed.get(si, [])
		if not pk_cuts_s2.is_empty() and not pk_sols_s2.is_empty():
			var emax_s2: float = _emax[si]
			var scale_s2 := emax_s2 * (1.0 if shell else 1.25)
			var th_s2: float = cuts[0].t
			var scorch_s2: float = float(cuts[0].amp) * 1.24 + 2.8
			for c_it: Dictionary in cuts:
				th_s2 = maxf(th_s2, float(c_it.t))
				scorch_s2 = maxf(scorch_s2, float(c_it.amp) * 1.24 + 2.8)
			var band_s2: float = _band[si]
			var reach_s2 := minf(float(_fine[si]), 13.0 * th_s2) if cuts.size() == 1 else float(_fine[si])
			var plain_s2 := -maxf(maxf(scorch_s2, reach_s2), band_s2 if shell else 0.0)
			var pf_s2 := PackedFloat32Array([
				base.r, base.g, base.b, base.a,
				scale_s2, float(_fine[si]), band_s2, float(_ao[si]),
				th_s2, scorch_s2, reach_s2, plain_s2, emax_s2,
			])
			var s2_sec: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"cut_skin_stage2_section",
				verts, norms, t0, t1, pk_cuts_s2[0], pk_cuts_s2[1], pk_sols_s2[0], pk_sols_s2[1],
				pf_s2, 1 if shell else 0, 1 if _ribs_left > 0 else 0)
			if s2_sec is Array and (s2_sec as Array).size() == 9:
				_apply_stage2_skin_result(si, out, base, th_s2, emax_s2, s2_sec as Array)
				return
	for t in range(t0, t1):
		var a := verts[t * 3]
		var b := verts[t * 3 + 1]
		var c := verts[t * 3 + 2]
		var bb := AABB(a, Vector3.ZERO).expand(b).expand(c)
		if transverse and minf(a.z * direction, minf(b.z * direction, c.z * direction)) >= limit \
				and region.encloses(bb):
			if run >= 0:
				_copy_run(out, verts, norms, run, t, base)
				run = -1
			continue
		var near := false
		for cut: Dictionary in cuts:
			if (cut.box as AABB).intersects(bb):
				near = true
				break
		if not near:
			if run < 0:
				run = t
			continue
		if run >= 0:
			_copy_run(out, verts, norms, run, t, base)
			run = -1
		var col := Color.WHITE
		todo.append([a, b, c, norms[t * 3], norms[t * 3 + 1], norms[t * 3 + 2], col, col, col])
	if run >= 0:
		_copy_run(out, verts, norms, run, t1, base)
	# The plating the tear may reach, cut back a few pieces per task (big
	# panels first broken up, so no one task runs long where it is time-sliced).
	var lim2: float = pow(float(_emax[si]) * 8.0, 2.0)
	var pieces: Array = []
	while not todo.is_empty():
		var x: Array = todo.pop_back()
		if _max_edge2(x) > lim2:
			_halve(x, todo)
		else:
			pieces.append(x)
	if pieces.is_empty():
		return
	# Stencils, windows and surface fittings share the bend. They have no
	# pressure skin of their own to line or peel when a joint lets go.
	# Only a time-sliced build needs to retain each group as a task.
	if not _slice_skin:
		_skin_tris(si, out, base, shell, pieces)
		return
	var at := _next + 1
	for i in range(0, pieces.size(), SKIN_PIECES):
		_tasks.insert(at, _skin_tris.bind(si, out, base, shell, pieces.slice(i, i + SKIN_PIECES)))
		at += 1


static func _copy_run(out: Array, verts: PackedVector3Array, norms: PackedVector3Array, t0: int, t1: int, base: Color) -> void:
	# (Typed locals share the array; an `as` cast would copy it.)
	var ov: PackedVector3Array = out[0]
	var on: PackedVector3Array = out[1]
	ov.append_array(verts.slice(t0 * 3, t1 * 3))
	on.append_array(norms.slice(t0 * 3, t1 * 3))
	var cols: PackedColorArray = out[2]
	var add := PackedColorArray()
	add.resize((t1 - t0) * 3)
	add.fill(base)
	cols.append_array(add)


func _nearest_cut(si: int, p: Vector3) -> Dictionary:
	var cuts: Array = _cuts[si]
	var patch: Dictionary = cuts[0]
	if cuts.size() > 1:
		var nearest := INF
		for cut: Dictionary in cuts:
			var distance := absf(_field(cut, p))
			if distance < nearest:
				nearest = distance
				patch = cut
	return patch


# Buckling falls away behind the fracture. Sample in the joint frame,
# independent of vertex normal, so both sides of a chamfer and any painted
# marks on it bend together. Only the visual mesh is changed.
func _fold(si: int, p: Vector3, s: float) -> Vector3:
	var cache: Dictionary = _buckled[si]
	var prior: Variant = cache.get(p)
	if prior != null:
		return prior
	var cut := _nearest_cut(si, p)
	var q := p - (cut.c as Vector3)
	var x := q.dot(cut.u) / float(cut.hu)
	var y := q.dot(cut.v) / float(cut.hv)
	var radial: Vector3 = cut.u * x + cut.v * y
	var nz: FastNoiseLite = cut.noise
	# The lip rolls in broad runs. Keep short creases shallower than the
	# local gauge so thin plates and their trim do not fan out into teeth.
	var fold := nz.get_noise_2d(x * 1.38 + 8.2, y * 1.38 - 4.3)
	var buckle := nz.get_noise_2d(x * 3.8, y * 3.8)
	# The seam pulls the rows of armour behind it into a shallow trough.
	# The outer lip still turns up independently of the trough.
	var w := smoothstep(-minf(float(cut.t) * 6.0, float(_fine[si])), 0.0, s)
	var dent := smoothstep(-minf(float(cut.t) * 13.0, float(_fine[si])), 0.0, s)
	if cut.get("local_bite", false):
		# Flare local breach lips outward along cut.n without pulling plating
		# back inward across the newly opened wound.
		var flare := maxf(0.15, 0.45 + 0.55 * fold)
		var out_pull := maxf(0.0, 0.12 + 0.25 * buckle)
		var cn: Vector3 = cut.n
		var moved_lb: Vector3 = p + (radial * out_pull + cn * (0.65 * flare - 0.18 * buckle)) * (float(cut.t) * 1.25 * w)
		cache[p] = moved_lb
		return moved_lb
	var delta: Vector3 = radial * (0.29 + fold * 1.95 + buckle * 0.33) + cut.n * (0.94 * fold - 0.55 * buckle)
	var moved := p + delta * (float(cut.t) * 1.96 * w)
	moved -= radial * (float(cut.t) * (1.13 + 0.83 * buckle) * dent * (1.0 - w))
	cache[p] = moved
	return moved


func _apply_stage2_skin_result(si: int, out: Array, base: Color, th: float, emax: float, s2: Array) -> void:
	var ov: PackedVector3Array = out[0]
	var on: PackedVector3Array = out[1]
	var ot: PackedColorArray = out[2]
	var tear: Array = result.tear
	var rv: PackedVector3Array = s2[0]
	var rn: PackedVector3Array = s2[1]
	var rt: PackedColorArray = s2[2]
	var tv: PackedVector3Array = s2[3]
	var tn: PackedVector3Array = s2[4]
	var tc: PackedColorArray = s2[5]
	var sv2: PackedVector3Array = s2[6]
	var sf2: PackedFloat32Array = s2[7]
	var si2: PackedInt32Array = s2[8]
	var nseg := si2.size() / 5
	var tear_v: PackedVector3Array = tear[0]
	var tear_n: PackedVector3Array = tear[1]
	var tear_c: PackedColorArray = tear[2]
	if nseg == 0:
		if not rv.is_empty():
			if ov.is_empty():
				out[0] = rv; out[1] = rn; out[2] = rt
			else:
				ov.append_array(rv); on.append_array(rn); ot.append_array(rt)
				out[0] = ov; out[1] = on; out[2] = ot
		if not tv.is_empty():
			tear_v.append_array(tv); tear_n.append_array(tn); tear_c.append_array(tc)
			tear[0] = tear_v; tear[1] = tear_n; tear[2] = tear_c
		return
	var inner := _chunk(INTERIOR)
	var cuts_arr: Array = _cuts[si]
	var cur_o := 0
	var cur_t := 0
	for k in nseg:
		if _ribs_left <= 0 and _peels_left <= 0:
			break
		var pi := si2[k * 5]
		var sflags := si2[k * 5 + 1]
		var o_end := si2[k * 5 + 2]
		var t_bef := si2[k * 5 + 3]
		var t_aft := si2[k * 5 + 4]
		if t_bef > cur_t:
			tear_v.append_array(tv.slice(cur_t, t_bef))
			tear_n.append_array(tn.slice(cur_t, t_bef))
			tear_c.append_array(tc.slice(cur_t, t_bef))
			cur_t = t_bef
		var q0 := sv2[k * 4]; var q1 := sv2[k * 4 + 1]
		var fn := sv2[k * 4 + 2]; var od := sv2[k * 4 + 3]
		if (sflags & 1) != 0 and _ribs_left > 0:
			tear[0] = tear_v; tear[1] = tear_n; tear[2] = tear_c
			_longeron(si, inner, q0 - fn * th, q1 - fn * th, fn, cuts_arr[pi])
			tear_v = tear[0]; tear_n = tear[1]; tear_c = tear[2]
		if t_aft > cur_t:
			tear_v.append_array(tv.slice(cur_t, t_aft))
			tear_n.append_array(tn.slice(cur_t, t_aft))
			tear_c.append_array(tc.slice(cur_t, t_aft))
			cur_t = t_aft
		if (sflags & 2) != 0 and _peels_left > 0:
			_peels_left -= 1
			if o_end > cur_o:
				ov.append_array(rv.slice(cur_o, o_end))
				on.append_array(rn.slice(cur_o, o_end))
				ot.append_array(rt.slice(cur_o, o_end))
				cur_o = o_end
			out[0] = ov; out[1] = on; out[2] = ot
			tear[0] = tear_v; tear[1] = tear_n; tear[2] = tear_c
			_peel(out, inner, tear, [q0, q1, fn, od], (q0 + q1) * 0.5, base, emax * 1.23, sf2[k * 2], sf2[k * 2 + 1])
			ov = out[0]; on = out[1]; ot = out[2]
			tear_v = tear[0]; tear_n = tear[1]; tear_c = tear[2]
	if cur_o < rv.size():
		if cur_o == 0 and ov.is_empty():
			ov = rv; on = rn; ot = rt
		elif cur_o == 0:
			ov.append_array(rv); on.append_array(rn); ot.append_array(rt)
		else:
			ov.append_array(rv.slice(cur_o))
			on.append_array(rn.slice(cur_o))
			ot.append_array(rt.slice(cur_o))
	if cur_t < tv.size():
		if cur_t == 0 and tear_v.is_empty():
			tear_v = tv; tear_n = tn; tear_c = tc
		elif cur_t == 0:
			tear_v.append_array(tv); tear_n.append_array(tn); tear_c.append_array(tc)
		else:
			tear_v.append_array(tv.slice(cur_t))
			tear_n.append_array(tn.slice(cur_t))
			tear_c.append_array(tc.slice(cur_t))
	out[0] = ov; out[1] = on; out[2] = ot
	tear[0] = tear_v; tear[1] = tear_n; tear[2] = tear_c


func _skin_tris(si: int, out: Array, base: Color, shell: bool, ts: Array) -> void:
	var emax: float = _emax[si]
	# Only load-bearing skins need dense tessellation at the exposed
	# sandwich. The attached covers can be cut at their own coarser scale.
	var scale := emax * (1.0 if shell else 1.25)
	var kept: Array = []
	var segs: Array = []
	var ov: PackedVector3Array = out[0]
	var on: PackedVector3Array = out[1]
	var ot: PackedColorArray = out[2]
	var tear: Array = result.tear
	var cut0: Dictionary = _cuts[si][0]
	var th: float = cut0.t
	# Alpha names the coating on the skin, including hardware above it.
	var charred := Color(SOOT, base.a)
	var scorch: float = cut0.amp * 1.24 + 2.8
	for c_it: Dictionary in _cuts[si]:
		th = maxf(th, float(c_it.t))
		scorch = maxf(scorch, float(c_it.amp) * 1.24 + 2.8)
	var band: float = _band[si]
	var reach := minf(float(_fine[si]), 13.0 * th) if _cuts[si].size() == 1 else float(_fine[si])
	var plain := -maxf(maxf(scorch, reach), band if shell else 0.0)
	var pk_cuts: Array = _cuts_packed.get(si, [])
	var used_native := false
	if not pk_cuts.is_empty():
		var in_v := PackedVector3Array()
		var in_n := PackedVector3Array()
		for t: Array in ts:
			if _inside(si, ((t[0] as Vector3) + t[1] + t[2]) / 3.0, 0.3, 0.3):
				continue
			in_v.append(t[0]); in_v.append(t[1]); in_v.append(t[2])
			in_n.append(t[3]); in_n.append(t[4]); in_n.append(t[5])
		if in_v.is_empty():
			return
		if _has_native_stage2():
			var pf := PackedFloat32Array([
				base.r, base.g, base.b, base.a,
				scale, float(_fine[si]), band, float(_ao[si]),
				th, scorch, reach, plain, emax,
			])
			var s2: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"cut_skin_stage2",
				in_v, in_n, pk_cuts[0], pk_cuts[1], pf, 1 if shell else 0, 1 if _ribs_left > 0 else 0)
			if s2 is Array and (s2 as Array).size() == 9:
				var rv: PackedVector3Array = s2[0]
				var rn: PackedVector3Array = s2[1]
				var rt: PackedColorArray = s2[2]
				var tv: PackedVector3Array = s2[3]
				var tn: PackedVector3Array = s2[4]
				var tc: PackedColorArray = s2[5]
				var sv2: PackedVector3Array = s2[6]
				var sf2: PackedFloat32Array = s2[7]
				var si2: PackedInt32Array = s2[8]
				var nseg := si2.size() / 5
				var tear_v: PackedVector3Array = tear[0]
				var tear_n: PackedVector3Array = tear[1]
				var tear_c: PackedColorArray = tear[2]
				if nseg == 0:
					if not rv.is_empty():
						ov.append_array(rv); on.append_array(rn); ot.append_array(rt)
					if not tv.is_empty():
						tear_v.append_array(tv); tear_n.append_array(tn); tear_c.append_array(tc)
					out[0] = ov; out[1] = on; out[2] = ot
					tear[0] = tear_v; tear[1] = tear_n; tear[2] = tear_c
					return
				var inner := _chunk(INTERIOR)
				var cuts_arr: Array = _cuts[si]
				var cur_o := 0
				var cur_t := 0
				for k in nseg:
					var pi := si2[k * 5]
					var sflags := si2[k * 5 + 1]
					var o_end := si2[k * 5 + 2]
					var t_bef := si2[k * 5 + 3]
					var t_aft := si2[k * 5 + 4]
					if t_bef > cur_t:
						tear_v.append_array(tv.slice(cur_t, t_bef))
						tear_n.append_array(tn.slice(cur_t, t_bef))
						tear_c.append_array(tc.slice(cur_t, t_bef))
						cur_t = t_bef
					var q0 := sv2[k * 4]; var q1 := sv2[k * 4 + 1]
					var fn := sv2[k * 4 + 2]; var od := sv2[k * 4 + 3]
					if (sflags & 1) != 0 and _ribs_left > 0:
						tear[0] = tear_v; tear[1] = tear_n; tear[2] = tear_c
						_longeron(si, inner, q0 - fn * th, q1 - fn * th, fn, cuts_arr[pi])
						tear_v = tear[0]; tear_n = tear[1]; tear_c = tear[2]
					if t_aft > cur_t:
						tear_v.append_array(tv.slice(cur_t, t_aft))
						tear_n.append_array(tn.slice(cur_t, t_aft))
						tear_c.append_array(tc.slice(cur_t, t_aft))
						cur_t = t_aft
					if (sflags & 2) != 0 and _peels_left > 0:
						_peels_left -= 1
						if o_end > cur_o:
							ov.append_array(rv.slice(cur_o, o_end))
							on.append_array(rn.slice(cur_o, o_end))
							ot.append_array(rt.slice(cur_o, o_end))
							cur_o = o_end
						out[0] = ov; out[1] = on; out[2] = ot
						tear[0] = tear_v; tear[1] = tear_n; tear[2] = tear_c
						_peel(out, inner, tear, [q0, q1, fn, od], (q0 + q1) * 0.5, base, emax * 1.23, sf2[k * 2], sf2[k * 2 + 1])
						ov = out[0]; on = out[1]; ot = out[2]
						tear_v = tear[0]; tear_n = tear[1]; tear_c = tear[2]
				if cur_o < rv.size():
					ov.append_array(rv.slice(cur_o))
					on.append_array(rn.slice(cur_o))
					ot.append_array(rt.slice(cur_o))
				if cur_t < tv.size():
					tear_v.append_array(tv.slice(cur_t))
					tear_n.append_array(tn.slice(cur_t))
					tear_c.append_array(tc.slice(cur_t))
				out[0] = ov; out[1] = on; out[2] = ot
				tear[0] = tear_v; tear[1] = tear_n; tear[2] = tear_c
				return
		var nres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"cut_tris_keep",
			in_v, in_n, PackedColorArray(), pk_cuts[0], pk_cuts[1], scale, float(_fine[si]), 0, 1 if shell else 0)
		if nres is Array and (nres as Array).size() == 7:
			used_native = true
			var kv: PackedVector3Array = nres[0]
			var kn: PackedVector3Array = nres[1]
			var ks: PackedFloat32Array = nres[3]
			var sv: PackedVector3Array = nres[4]
			var tri_ends: PackedInt32Array = nres[6]
			var n_in := tri_ends.size() / 2
			var k_cur := 0
			var s_cur := 0
			for ti in n_in:
				var k_end := tri_ends[ti * 2]
				var s_end := tri_ends[ti * 2 + 1]
				for ki in range(k_cur, k_end):
					var s0 := ks[ki * 4]; var s1 := ks[ki * 4 + 1]; var s2 := ks[ki * 4 + 2]
					var smax := maxf(s0, maxf(s1, s2))
					var p0 := kv[ki * 3]; var p1 := kv[ki * 3 + 1]; var p2 := kv[ki * 3 + 2]
					var n0 := kn[ki * 3]; var n1 := kn[ki * 3 + 1]; var n2 := kn[ki * 3 + 2]
					if smax <= plain:
						ov.append(p0); ov.append(p1); ov.append(p2)
						on.append(n0); on.append(n1); on.append(n2)
						ot.append(base); ot.append(base); ot.append(base)
						continue
					var tilt := Vector3.ZERO
					var crease := Vector3.ZERO
					if smax > -reach:
						var old := (p2 - p0).cross(p1 - p0).normalized()
						p0 = _fold(si, p0, s0)
						p1 = _fold(si, p1, s1)
						p2 = _fold(si, p2, s2)
						var bent := (p2 - p0).cross(p1 - p0).normalized()
						if old.dot(bent) > 0.1:
							tilt = (bent - old) * (0.51 + 0.39 * (1.0 - old.dot(bent)))
						else:
							crease = bent
					var pts := [p0, p1, p2]
					var nms := [n0, n1, n2]
					var svals := [s0, s1, s2]
					for v in 3:
						var s: float = svals[v]
						var p: Vector3 = pts[v]
						var m := 0.0
						if s > -scorch:
							m = clampf(1.0 + s / scorch, 0.0, 1.0)
							m *= clampf(0.94 + 0.51 * (cut0.noise as FastNoiseLite).get_noise_3dv(p * 0.32), 0.35, 1.0)
						ov.append(p)
						var normal: Vector3 = nms[v]
						if crease != Vector3.ZERO:
							normal = crease
						elif tilt != Vector3.ZERO:
							normal = (normal + tilt).normalized()
						on.append(normal)
						ot.append(base.lerp(charred, m))
					if shell and smax > -band:
						var lining := [p0 - n0 * th, p1 - n1 * th, p2 - n2 * th]
						var area: Vector3 = (lining[1] - lining[0]).cross(lining[2] - lining[0])
						if area.is_zero_approx():
							continue
						var facet := area.normalized()
						for v: int in [0, 2, 1]:
							var n := -on[on.size() - 3 + v]
							if n.dot(facet) < 0.67:
								n = facet
							var s: float = svals[v]
							var p: Vector3 = pts[v]
							var lip := maxf(0.0, 1.0 + s / (th * 4.2))
							var h := _heat(_nearest_cut(si, p), p) if lip > 0.0 else 0.0
							var exposed := maxf(0.0, 1.0 + s / float(_ao[si]))
							_put(tear, lining[v], n, Color(h, lip, exposed, LINING))
				if shell and s_end > s_cur:
					var inner := _chunk(INTERIOR)
					for si_k in range(s_cur, s_end):
						var sq0 := sv[si_k * 4]; var sq1 := sv[si_k * 4 + 1]
						var fn := sv[si_k * 4 + 2]; var od := sv[si_k * 4 + 3]
						var patch := _nearest_cut(si, (sq0 + sq1) * 0.5)
						var q0 := _fold(si, sq0, 0.0)
						var q1 := _fold(si, sq1, 0.0)
						var h0 := _heat(patch, q0)
						var h1 := _heat(patch, q1)
						var c0 := Color(h0, _hp(q0, 9), 0.0)
						var c1 := Color(h1, _hp(q1, 9), 0.0)
						var b0 := q0 - fn * th
						var b1 := q1 - fn * th
						if _ribs_left > 0:
							_longeron(si, inner, b0, b1, fn, patch)
						var inset0: Vector3 = patch.n * th * (0.155 + c0.g * 0.36)
						var inset1: Vector3 = patch.n * th * (0.155 + c1.g * 0.36)
						var a0 := q0 - fn * (th * 0.22) - inset0
						var a1 := q1 - fn * (th * 0.22) - inset1
						var d0 := b0 + fn * (th * 0.18) - inset0
						var d1 := b1 + fn * (th * 0.18) - inset1
						_rim(tear, q0, q1, a0, a1, (od - fn).normalized(), c0, c1, 0.0, 0.22)
						_rim(tear, a0, a1, d0, d1, od, c0, c1, 0.22, 0.82)
						_rim(tear, d0, d1, b0, b1, (od + fn).normalized(), c0, c1, 0.82, 1.0)
						var mid := (q0 + q1) * 0.5
						if _peels_left > 0 and _hp(mid, 11) < 0.083 and q0.distance_to(q1) > emax * 0.43:
							_peels_left -= 1
							_peel(out, inner, tear, [q0, q1, fn, od], mid, base, emax * 1.23, h0, h1)
				k_cur = k_end
				s_cur = s_end
	if used_native:
		return
	for t: Array in ts:
		if _inside(si, ((t[0] as Vector3) + t[1] + t[2]) / 3.0, 0.3, 0.3):
			continue  # Buried in the hull, would show in the tear.
		kept.clear()
		segs.clear()
		_cut_tri(si, t, scale, kept, segs)
		for k: Array in kept:
			var smax := maxf(float(k[9]), maxf(float(k[10]), float(k[11])))
			if smax <= plain:
				ov.append(k[0])
				ov.append(k[1])
				ov.append(k[2])
				on.append(k[3])
				on.append(k[4])
				on.append(k[5])
				ot.append(base)
				ot.append(base)
				ot.append(base)
				continue
			var tilt := Vector3.ZERO
			var crease := Vector3.ZERO
			if smax > -reach:
				var a: Vector3 = k[0]
				var b: Vector3 = k[1]
				var c: Vector3 = k[2]
				k[0] = _fold(si, a, k[9])
				k[1] = _fold(si, b, k[10])
				k[2] = _fold(si, c, k[11])
				var old := (c - a).cross(b - a).normalized()
				var bent: Vector3 = ((k[2] as Vector3) - k[0]).cross((k[1] as Vector3) - k[0]).normalized()
				if old.dot(bent) > 0.1:
					tilt = (bent - old) * (0.51 + 0.39 * (1.0 - old.dot(bent)))
				else:
					# A doubled-over triangle now faces the other way.
					crease = bent
			for v in 3:
				var s: float = k[9 + v]
				var p: Vector3 = k[v]
				var m := 0.0
				if s > -scorch:
					m = clampf(1.0 + s / scorch, 0.0, 1.0)
					m *= clampf(0.94 + 0.51 * (cut0.noise as FastNoiseLite).get_noise_3dv(p * 0.32), 0.35, 1.0)
				ov.append(p)
				var normal: Vector3 = k[3 + v]
				if crease != Vector3.ZERO:
					normal = crease
				elif tilt != Vector3.ZERO:
					normal = (normal + tilt).normalized()
				on.append(normal)
				ot.append(base.lerp(charred, m))
			if shell and smax > -band:
				# Conduct some of the heat around the inner lip. The outer
				# skin casts the shadow. Pack heat, proximity and shelter into
				# the lining itself, with no additional layer of geometry.
				# The offset can turn the lining back on itself at a crease.
				# Keep the smooth bend only where it still faces the lining.
				var lining := [k[0] - k[3] * th, k[1] - k[4] * th, k[2] - k[5] * th]
				var area: Vector3 = (lining[1] - lining[0]).cross(lining[2] - lining[0])
				if area.is_zero_approx():
					continue
				var facet := area.normalized()
				for v: int in [0, 2, 1]:
					var n := -on[on.size() - 3 + v]
					if n.dot(facet) < 0.67:
						n = facet
					var s: float = k[9 + v]
					var p: Vector3 = k[v]
					var lip := maxf(0.0, 1.0 + s / (th * 4.2))
					var h := _heat(_nearest_cut(si, p), p) if lip > 0.0 else 0.0
					var exposed := maxf(0.0, 1.0 + s / float(_ao[si]))
					_put(tear, lining[v], n, Color(h, lip, exposed, LINING))
		if segs.is_empty() or not shell:
			continue
		var inner := _chunk(INTERIOR)
		for sg: Array in segs:
			var patch := _nearest_cut(si, (sg[0] + sg[1]) * 0.5)
			var q0 := _fold(si, sg[0], 0.0)
			var q1 := _fold(si, sg[1], 0.0)
			sg[0] = q0
			sg[1] = q1
			var fn: Vector3 = sg[2]
			var od: Vector3 = sg[3]
			var h0 := _heat(patch, q0)
			var h1 := _heat(patch, q1)
			var c0 := Color(h0, _hp(q0, 9), 0.0)
			var c1 := Color(h1, _hp(q1, 9), 0.0)
			# Blue encodes depth into the exposed sandwich. Each segment
			# shares its end points and heat values with its neighbours.
			var b0 := q0 - fn * th
			var b1 := q1 - fn * th
			if _ribs_left > 0:
				_longeron(si, inner, b0, b1, fn, patch)
			# A recessed core sits between two sheared face sheets. Retract
			# along the joint axis so neighbouring edges agree at every corner.
			var inset0: Vector3 = patch.n * th * (0.155 + c0.g * 0.36)
			var inset1: Vector3 = patch.n * th * (0.155 + c1.g * 0.36)
			var a0 := q0 - fn * (th * 0.22) - inset0
			var a1 := q1 - fn * (th * 0.22) - inset1
			var d0 := b0 + fn * (th * 0.18) - inset0
			var d1 := b1 + fn * (th * 0.18) - inset1
			_rim(tear, q0, q1, a0, a1, (od - fn).normalized(), c0, c1, 0.0, 0.22)
			_rim(tear, a0, a1, d0, d1, od, c0, c1, 0.22, 0.82)
			_rim(tear, d0, d1, b0, b1, (od + fn).normalized(), c0, c1, 0.82, 1.0)
			var mid := (q0 + q1) * 0.5
			# Leave stretches of crushed lip between strips that rolled over.
			if _peels_left > 0 and _hp(mid, 11) < 0.083 and q0.distance_to(q1) > emax * 0.43:
				_peels_left -= 1
				_peel(out, inner, tear, sg, mid, base, emax * 1.23, h0, h1)


# Longerons sit on the cut's actual inner lip. Space them in the
# joint frame so subdivision does not turn into a row of tiny struts.
func _longeron(si: int, ch: Array, a: Vector3, b: Vector3, fn: Vector3, cut: Dictionary) -> void:
	var n: Vector3 = cut.n
	var local_bite: bool = cut.get("local_bite", false)
	if not local_bite and absf(fn.dot(n)) > 0.46:
		return
	var axis: Vector3 = cut.u if absf(fn.dot(cut.v)) > absf(fn.dot(cut.u)) else cut.v
	var pitch := float(cut.cell) * 0.94
	var u := a.dot(axis) / pitch
	var v := b.dot(axis) / pitch
	if floorf(u) == floorf(v):
		return
	var p := a.lerp(b, (ceilf(minf(u, v)) - u) / (v - u))
	var z := -fn if local_bite else n.slide(fn).normalized()
	if z.length_squared() < 1e-4:
		z = -n
	var w := float(cut.t) * 0.35
	var h := _hp(p, 118)
	var span_in := float(cut.depth) * (0.45 + 0.45 * h) if local_bite else float(cut.pitch) * (0.45 + 0.83 * h)
	var q := p - z * span_in
	if local_bite:
		q = p - n * span_in
	if not _inside(si, q, w * 0.25):
		return
	var col := C_STEEL.lerp(C_SHAFT, h)
	_channel(ch, p, q, -fn if not local_bite else axis, w, w * 1.74, col)
	_ribs_left -= 1
	if _looms_left > 0 and h > 0.75:
		_umbilical(ch, cut, p - fn * w * 1.1, axis, z, fn)
		_looms_left -= 1
	if _plates_left > 0 and h < 0.45 and cut.transverse:
		# Torn outer shrouds peel off across several neighbouring
		# segments of skin, still held by their last intact longeron.
		var width := minf(float(cut.cell), float(cut.L) * 0.1) * (0.48 + 0.83 * _hp(p, 121))
		var span := axis * width
		var root := p + fn * float(cut.t) * 0.73
		var mid := root - z * width * 0.29
		var left := mid - span
		var right := mid + span * 0.79
		# Split the sheet along a stress line. Both strips share the
		# same foot, but pull out and curl by different amounts.
		for strip: Array in [[left, mid, fn, z], [mid, right, fn, z]]:
			var at: Vector3 = (strip[0] + strip[1]) * 0.5
			_peel(ch, ch, result.tear, strip, at, C_STEEL, width * 1.36, _heat(cut, root), h)
		_plates_left -= 1
	if h > 0.48 and _ribs_left > 0:
		var at := p.lerp(q, 0.21 + h * 0.44) - fn * w * 1.58
		_channel(ch, at - axis * w * 1.56, at + axis * w * 1.56, -fn, w * 0.6, w * 0.55, C_CABIN)
		_ribs_left -= 1


# A cable bundle has a common bend at its clamp and unequal lengths
# past it. The cut tips splay out, with a little bare conductor showing.
func _umbilical(ch: Array, cut: Dictionary, p: Vector3, axis: Vector3, z: Vector3, face: Vector3) -> void:
	var h := _hp(p, 200)
	var w := float(cut.t) * 0.22
	var reach := minf(float(cut.cell), float(cut.L) * 0.11) * (1.37 + 1.86 * h)
	var sweep := axis * (1.0 if h > 0.49 else -1.0)
	var run := (z * 0.81 - face * 0.56 + sweep * 0.24).normalized()
	var across := run.cross(sweep).normalized()
	for lane in 3:
		var k := _hp(p, 206 + lane)
		var r := w * (0.71 if lane == 2 else 0.49)
		var side := sweep * w * (lane - 1) * 1.48
		var a := p + side
		var tangent := run
		var col: Color = [C_STEEL, C_TORP_BAND, C_CABLE][lane]
		# Sweep a square section along a curved centreline.
		var u := sweep * r
		var v := across * r
		var ring := [a - u - v, a - u + v, a + u + v, a + u - v]
		for segment in range(1, 7):
			var t := segment / 6.0
			tangent = (run + sweep * (t * (1.43 + k)) - z * t * t * (0.97 + k) + face * (lane - 1) * t * t * 0.65).normalized()
			var b := a + tangent * (reach * (1.23 - k * 0.57) / 6.0)
			u = across.cross(tangent).normalized() * r
			v = tangent.cross(u).normalized() * r
			var next := [b - u - v, b - u + v, b + u + v, b + u - v]
			for i in 4:
				var j := (i + 1) % 4
				var normal: Vector3 = (next[i] + next[j] - b * 2.0).normalized()
				_quad_raw(ch, ring[i], next[i], next[j], ring[j], normal, col, col)
			a = b
			ring = next
		var tip := a + tangent * r * (2.3 + k * 4.1)
		_channel(result.tear, a - v * 0.28, tip - v * 0.28, v.normalized(), r * 0.39, r * 0.69, Color(0.66 + k * 0.31, 0.22, 0.04))


static func _rim(tear: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3,
		left: Color, right: Color, start: float, end: float) -> void:
	# The diagonal cross follows the actual rake of the exposed
	# laminate. Its outward side is known from the unbent skin.
	var facet := (d - a).cross(c - b).normalized()
	if not facet.is_zero_approx():
		normal = facet if facet.dot(normal) > 0.0 else -facet
	left.b = start
	right.b = start
	var l := Color(left.r, left.g, end)
	var r := Color(right.r, right.g, end)
	_tri_put(tear, a, b, d, normal, left, right, r)
	_tri_put(tear, a, d, c, normal, left, r, l)


## A strip buckles along its length and rolls around its own centreline.
## Adjacent stations share the skins and the recessed core of each edge.
func _peel(out: Array, inner: Array, tear: Array, sg: Array, mid: Vector3,
		base: Color, scale: float, h0: float, h1: float) -> void:
	var left: Vector3 = sg[0]
	var right: Vector3 = sg[1]
	var normal: Vector3 = sg[2]
	var outward: Vector3 = sg[3]
	var width := left.distance_to(right)
	if width < 0.001:
		return
	var length := minf(width * 1.49, scale * (0.29 + 0.83 * _hp(mid, 13)))
	var angle := 0.21 + 1.82 * _hp(mid, 17)
	var twist := (_hp(mid, 19) - 0.5) * 1.36
	var pick := _hp(mid, 30)
	var gauge := minf(scale * (0.101 + 0.082 * pick), width * 0.29)
	var back_l := left - normal * gauge
	var back_r := right - normal * gauge
	var charred := Color(SOOT, base.a)
	var face := base.lerp(charred, 0.27)
	var heat := Color(0.48 * (h0 + h1), 0.31, 0.14)
	var alloy := _hp(mid, 31)
	var lane := 0.46 + twist * 0.29
	var t := 0.0
	var inset := Vector3.ZERO
	for i in 3:
		var station := 0.38 if i == 0 else (0.72 if i == 1 else 1.0)
		var a := angle * station * station
		var tangent := (outward * cos(a) + normal * sin(a)).normalized()
		var folded := (normal * cos(a) - outward * sin(a)).normalized()
		var roll := station * twist
		folded = folded.rotated(tangent, roll)
		var reach := length * (station - t)
		var skew := 0.17 * twist + (_hp(mid, 37 + i) - 0.5) * 0.29
		var rake := (right - left).rotated(tangent, (station - t) * twist)
		var centre := (left + right) * 0.5 + tangent * reach
		var tip_l := centre - rake * (0.52 - 0.114 * _hp(mid, 50 + i)) + tangent * (skew * reach)
		var tip_r := centre + rake * (0.52 - 0.108 * _hp(mid, 57 + i)) - tangent * (skew * reach)
		var under_l := tip_l - folded * gauge
		var under_r := tip_r - folded * gauge
		var burnt := base.lerp(charred, 0.26 + 0.52 * station)
		_quad_raw(out, left, tip_l, tip_r, right, folded, face, burnt)
		# The backing carries a pressed pattern around the twist. Use
		# the actual normal of each triangle at the heavily curled end.
		var n1 := (under_l - back_l).cross(under_r - back_l).normalized()
		var n2 := (under_r - back_l).cross(back_r - back_l).normalized()
		if n1.dot(folded) > 0.0:
			n1 = -n1
		if n2.dot(folded) > 0.0:
			n2 = -n2
		var l := Color(0.0, t, alloy, BACKING)
		var r := Color(1.0, t, alloy, BACKING)
		var u := Color(0.0, station, alloy, BACKING)
		var v := Color(1.0, station, alloy, BACKING)
		_tri_put(tear, back_l, under_l, under_r, n1, l, u, v)
		_tri_put(tear, back_l, under_r, back_r, n2, l, v, r)
		# Some plates still carry a hat section, others have only
		# part of the transverse retaining band and its raised end.
		if width > gauge * 3.0 and gauge > 0.04:
			if pick > 0.68:
				var root := back_l.lerp(back_r, lane)
				var end := under_l.lerp(under_r, lane)
				var lift := gauge * (0.76 + twist) if i == 2 else 0.0
				_channel(inner, root, end, -folded, gauge * 0.29, gauge * 0.44, C_STEEL, lift)
			elif i == 0 and pick < 0.5:
				var end := under_l.lerp(under_r, 0.51 + 0.91 * pick)
				_channel(inner, under_l, end, -folded, gauge * 0.26, gauge * 0.21, C_COPPER if alloy > 0.74 else C_FRAME, gauge * 0.44)
		var split := Color(heat.r * (0.59 + 0.56 * _hp(mid, 25 + i)), 0.51, 0.08)
		var axis := tip_l.direction_to(tip_r)
		var next := axis * (gauge * 0.34) if i < 2 else Vector3.ZERO
		_split_edge(tear, left, tip_l, back_l, under_l, inset, next, heat, split)
		_split_edge(tear, right, tip_r, back_r, under_r, -inset, -next, heat, split)
		if i == 2 and _notches_left > 0 and gauge > 0.039 and twist < 0.12:
			_notches_left -= 1
			_torn_tip(out, inner, tear, tip_l, tip_r, tangent, folded, gauge, burnt, heat, _hp(mid, 20))
			return
		face = burnt
		left = tip_l
		right = tip_r
		back_l = under_l
		back_r = under_r
		inset = next
		t = station
	_rim(tear, left, right, back_l, back_r, outward, heat, heat, 0.0, 1.0)


static func _split_edge(tear: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		start: Vector3, end: Vector3, hot: Color, cold: Color) -> void:
	var l := a.lerp(c, 0.29) + start
	var r := b.lerp(d, 0.29) + end
	var out := -(start + end).normalized()
	_rim(tear, a, b, l, r, out, hot, cold, 0.0, 0.29)
	_rim(tear, l, r, c, d, out, hot, cold, 0.29, 1.0)


# Split a folded end at an unequal pair of shears. The crests of the
# tear share the full gauge of the panel, even on a curl seen edge-on.
static func _torn_tip(out: Array, inner: Array, tear: Array, a: Vector3, b: Vector3,
		forward: Vector3, normal: Vector3, gauge: float, face: Color, heat: Color, pick: float) -> void:
	var across := a.direction_to(b)
	var scale := minf(gauge * 4.2, a.distance_to(b) * 0.72)
	var dz := normal * gauge
	var claw := a.lerp(b, 0.035 + pick * 0.18) + (forward + normal * (0.20 + pick * 0.27)) * scale
	var nick := a.lerp(b, 0.42 + pick * 0.39) + forward * scale * (0.38 + 0.73 * pick)
	var tip := b + (forward * (0.36 + 0.48 * pick) - normal * 0.14) * scale
	var mid := (a + b) * 0.5
	var points := [a, claw, nick, tip, b]
	var heated := Color(heat.r * 1.2, 0.25, 0.17)
	for i in 4:
		var u: Vector3 = points[i]
		var v: Vector3 = points[i + 1]
		var n := (u - mid).cross(v - mid).normalized()
		if n.dot(normal) < 0.0:
			n = -n
		_tri_put(out, mid, u, v, n, face, face, face)
		_tri_put(inner, mid - dz, u - dz, v - dz, -n, C_INNER, SOOT, SOOT)
		var e := (v - u).normalized()
		var side := (forward * e.dot(across) - across * e.dot(forward)).normalized()
		_rim(tear, u, v, u - dz, v - dz, side, heat, heated, 0.0, 1.0)


## How hot the plating tore at `p`: in patches along the edge, some of it dark.
static func _heat(cut: Dictionary, p: Vector3) -> float:
	var nz: FastNoiseLite = cut.noise
	var f: float = float(cut.f2) * 0.8
	var h := clampf(0.51 + 0.98 * nz.get_noise_3d(p.x * f + 7.0, p.y * f - 3.0, p.z * f), 0.0, 1.0)
	return h * h * (0.72 + 0.28 * _hp(p, 7))


## Interior colour `col` darkened deeper behind the tear and sooted at it.
static func _shade(col: Color, s: float, ao_len: float) -> Color:
	if s <= FAR * 0.5:
		return col * 0.3
	# Partitions occlude most of the sky within the first few decks,
	# even when the tear runs deep into a capital ship.
	var depth := clampf(-s / clampf(ao_len, 0.1, 7.5), 0.0, 1.0)
	var f := lerpf(1.0, 0.28, sqrt(depth))
	var m := clampf(1.0 + s / 1.6, 0.0, 1.0) * 0.75
	var c := col.lerp(SOOT, m) * f
	return c


## A stable 0..1 hash of point `p`.
static func _hp(p: Vector3, salt: int) -> float:
	return _h(int(floor(p.x * 7.0)), int(floor(p.y * 7.0)), int(floor(p.z * 7.0)), salt)


static func _h(i: int, j: int, k: int, s: int) -> float:
	var x := (i * 73856093) ^ (j * 19349663) ^ (k * 83492791) ^ (s * 2654435761)
	x = (x ^ (x >> 13)) * 1274126177
	x = x ^ (x >> 16)
	return float(x & 0xFFFFFF) / 16777216.0


static func _put(ch: Array, p: Vector3, n: Vector3, c: Color) -> void:
	var cv: PackedVector3Array = ch[0]
	var cn: PackedVector3Array = ch[1]
	var cc: PackedColorArray = ch[2]
	cv.append(p)
	cn.append(n)
	cc.append(c)


## One triangle facing `n` (Godot: clockwise front faces).
static func _tri_put(ch: Array, a: Vector3, b: Vector3, c: Vector3, n: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	# A cut touching a corner can leave coincident or collinear
	# vertices. Drop only the collapsed face, without moving its neighbours.
	var area := (b - a).cross(c - a)
	if area.is_zero_approx():
		return
	if area.dot(n) > 0.0:
		var t := b
		b = c
		c = t
		var tc := cb
		cb = cc
		cc = tc
	var cv: PackedVector3Array = ch[0]
	var cn: PackedVector3Array = ch[1]
	var colors: PackedColorArray = ch[2]
	cv.append(a)
	cv.append(b)
	cv.append(c)
	cn.append(n)
	cn.append(n)
	cn.append(n)
	colors.append(ca)
	colors.append(cb)
	colors.append(cc)


## Quad facing `n`, coloured c0 at p0 and p3, c1 at p1 and p2.
static func _quad_raw(ch: Array, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3, c0: Color, c1: Color) -> void:
	_tri_put(ch, p0, p1, p2, n, c0, c1, c1)
	_tri_put(ch, p0, p2, p3, n, c0, c1, c0)


# --- Interior pieces ----------------------------------------------------------
# Pieces are triangles [a, b, c, na, nb, nc, ca, cb, cc], cut back with the
# plating (_emit).

static func _quad(out: Array, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3, col: Color) -> void:
	if (p1 - p0).cross(p2 - p0).dot(n) > 0.0:
		var t := p1
		p1 = p3
		p3 = t
	out.append([p0, p1, p2, n, n, n, col, col, col])
	out.append([p0, p2, p3, n, n, n, col, col, col])


## Box at `c`, half-size `h` along the axes of `bs`; `faces` bits: -x +x -y +y -z +z.
static func _box(out: Array, c: Vector3, h: Vector3, col: Color, faces := 63, bs := Basis.IDENTITY) -> void:
	for ax in 3:
		for sg in 2:
			if faces & (1 << (ax * 2 + sg)) == 0:
				continue
			var n: Vector3 = bs[ax] * (1.0 if sg == 1 else -1.0)
			var u: Vector3 = bs[(ax + 1) % 3] * h[(ax + 1) % 3]
			var w: Vector3 = bs[(ax + 2) % 3] * h[(ax + 2) % 3]
			var fc := c + n * h[ax]
			_quad(out, fc - u - w, fc + u - w, fc + u + w, fc - u + w, n, col)


## Box from `a` to `b`, `w` across.
static func _beam(out: Array, a: Vector3, b: Vector3, w: float, col: Color, faces := 63) -> void:
	var d := b - a
	var ln := d.length()
	if ln < 1e-4:
		return
	var z := d / ln
	var x := z.cross(Vector3.UP if absf(z.y) < 0.9 else Vector3.RIGHT).normalized()
	_box(out, (a + b) * 0.5, Vector3(w * 0.5, w * 0.5, ln * 0.5), col, faces, Basis(x, z.cross(x), z))


static func _cyl(out: Array, a: Vector3, b: Vector3, r: float, sides: int, col: Color, caps := true) -> void:
	var d := b - a
	var ln := d.length()
	if ln < 1e-4 or r <= 0.0:
		return
	var z := d / ln
	var u := z.cross(Vector3.UP if absf(z.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := z.cross(u)
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var p0 := a + d0 * r
		var p1 := a + d1 * r
		var p2 := b + d1 * r
		var p3 := b + d0 * r
		var fn := d0 + d1
		if (p1 - p0).cross(p2 - p0).dot(fn) > 0.0:
			out.append([p0, p3, p2, d0, d0, d1, col, col, col])
			out.append([p0, p2, p1, d0, d1, d1, col, col, col])
		else:
			out.append([p0, p1, p2, d0, d1, d1, col, col, col])
			out.append([p0, p2, p3, d0, d1, d0, col, col, col])
		if caps:
			for e: Array in [[a, -z], [b, z]]:
				var cpt: Vector3 = e[0]
				var cn: Vector3 = e[1]
				var q0 := cpt + d0 * r
				var q1 := cpt + d1 * r
				if (q0 - cpt).cross(q1 - cpt).dot(cn) > 0.0:
					out.append([cpt, q1, q0, cn, cn, cn, col, col, col])
				else:
					out.append([cpt, q0, q1, cn, cn, cn, col, col, col])


## Cuts pieces `tris` back with section `si`'s plating and adds them to `key`,
## darker deeper in. Cut-open pieces (`inner`) show their dark insides, and
## plates `edge` thick a torn edge.
## _emit, as tasks run() does next (a few pieces each), so no one task runs
## long where it is time-sliced.
func _emit_later(si: int, tris: Array, key: String, edge := 0.0, inner := true, emax := 0.0) -> void:
	if tris.is_empty():
		return
	if _has_native_stage2() and not OS.has_feature("web"):
		_emit(si, tris, key, edge, inner, emax)
		return
	var at := _next + 1
	var i := 0
	while i < tris.size():
		_tasks.insert(at, _emit.bind(si, tris.slice(i, i + EMIT_BATCH), key, edge, inner, emax))
		at += 1
		i += EMIT_BATCH


# Only clipped partition endpoints come loose. The same displacement on both
# sides of a sheet keeps its exposed edge and the other face together.
static func _drawn_edge(cut: Dictionary, p: Vector3) -> Vector3:
	var noise: FastNoiseLite = cut.noise
	var w := minf(float(cut.cell), 3.6)
	var q := p / w
	var bend := noise.get_noise_3dv(q * 0.75)
	var kink := noise.get_noise_3dv(q * 1.72)
	var offset: Vector3 = cut.n * (0.19 + bend * 0.69) + cut.u * (kink * 0.37) + cut.v * (bend * 0.34)
	return p + offset * (w * 0.34)


# Pressed straps bridge the remaining deck sheet. Clip each run to the
# deformed surface, including across the diagonals of a buckled plate.
func _deck_strap(ch: Array, k: Array, normal: Vector3, gauge: float) -> void:
	var a: Vector3 = k[0]
	var b: Vector3 = k[1]
	var c: Vector3 = k[2]
	var pitch := clampf(gauge * 5.9, 0.68, 1.28)
	var x := minf(a.x, minf(b.x, c.x))
	var line := ceilf(x / pitch) * pitch
	if line >= maxf(a.x, maxf(b.x, c.x)):
		return
	var first := Vector3.ZERO
	var found := false
	for i in 3:
		var u: Vector3 = k[i]
		var v: Vector3 = k[(i + 1) % 3]
		if (u.x < line) == (v.x < line):
			continue
		var point := u.lerp(v, (line - u.x) / (v.x - u.x))
		if not found:
			first = point
			found = true
			continue
		if point.distance_squared_to(first) < 0.004:
			return
		var along := first.direction_to(point)
		var up := normal.slide(along).normalized()
		var w := gauge * 0.22
		_channel(ch, first, point, up, w, w * 0.76, C_STEEL * 0.68)
		_straps_left -= 1
		return


func _emit(si: int, tris: Array, key: String, edge := 0.0, inner := true, emax := 0.0) -> void:
	if tris.is_empty():
		return
	var ch := _chunk(key)
	var kept: Array = []
	var segs: Array = []
	if emax <= 0.0:
		emax = _emax[si] * 1.3
	var pk_cuts: Array = _cuts_packed.get(si, [])
	var used_native_emit := false
	if not pk_cuts.is_empty():
		var in_v := PackedVector3Array()
		var in_n := PackedVector3Array()
		var in_c := PackedColorArray()
		var nt := tris.size()
		in_v.resize(nt * 3); in_n.resize(nt * 3); in_c.resize(nt * 3)
		for ti in nt:
			var t: Array = tris[ti]
			in_v[ti * 3] = t[0]; in_v[ti * 3 + 1] = t[1]; in_v[ti * 3 + 2] = t[2]
			in_n[ti * 3] = t[3]; in_n[ti * 3 + 1] = t[4]; in_n[ti * 3 + 2] = t[5]
			in_c[ti * 3] = t[6]; in_c[ti * 3 + 1] = t[7]; in_c[ti * 3 + 2] = t[8]
		if _has_native_stage2():
			var glow_n := key == GLOW
			var panel_n := edge > 0.0 and key == INTERIOR and (_cuts[si][0] as Dictionary).has("noise")
			var eflags := (1 if inner else 0) | (2 if glow_n else 0) | (4 if panel_n else 0) \
				| (8 if _straps_left > 0 else 0) | (16 if _returns_left > 0 else 0)
			var epf := PackedFloat32Array([emax, float(_fine[si]), float(_ao[si]), edge])
			var eres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"emit_tris_stage2",
				in_v, in_n, in_c, pk_cuts[0], pk_cuts[1], epf, eflags)
			if eres is Array and (eres as Array).size() == 12:
				var ecv: PackedVector3Array = eres[0]
				if not ecv.is_empty():
					var cv: PackedVector3Array = ch[0]; cv.append_array(ecv); ch[0] = cv
					var cn: PackedVector3Array = ch[1]; cn.append_array(eres[1]); ch[1] = cn
					var cc: PackedColorArray = ch[2]; cc.append_array(eres[2]); ch[2] = cc
				var eiv: PackedVector3Array = eres[3]
				if not eiv.is_empty():
					var ins := _chunk(INTERIOR)
					var iv: PackedVector3Array = ins[0]; iv.append_array(eiv); ins[0] = iv
					var inrm: PackedVector3Array = ins[1]; inrm.append_array(eres[4]); ins[1] = inrm
					var ic: PackedColorArray = ins[2]; ic.append_array(eres[5]); ins[2] = ic
				var etv: PackedVector3Array = eres[6]
				if not etv.is_empty():
					var tr: Array = result.tear
					var tv0: PackedVector3Array = tr[0]; tv0.append_array(etv); tr[0] = tv0
					var tn0: PackedVector3Array = tr[1]; tn0.append_array(eres[7]); tr[1] = tn0
					var tc0: PackedColorArray = tr[2]; tc0.append_array(eres[8]); tr[2] = tc0
				var sv_str: PackedVector3Array = eres[9]
				var nstr := sv_str.size() / 4
				for k in nstr:
					if _straps_left <= 0:
						break
					_deck_strap(ch, [sv_str[k * 4], sv_str[k * 4 + 1], sv_str[k * 4 + 2]], sv_str[k * 4 + 3], edge)
				var fv: PackedVector3Array = eres[10]
				var ff: PackedFloat32Array = eres[11]
				for k in ff.size():
					if _returns_left <= 0:
						break
					_broken_frame(ch, fv[k * 4], fv[k * 4 + 1], fv[k * 4 + 2], fv[k * 4 + 3], edge, ff[k])
					_returns_left -= 1
				return
		var nres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"cut_tris_keep",
			in_v, in_n, in_c, pk_cuts[0], pk_cuts[1], emax, float(_fine[si]), 1, 1 if edge > 0.0 else 0)
		if nres is Array and (nres as Array).size() == 7:
			used_native_emit = true
			var kv: PackedVector3Array = nres[0]
			var kn: PackedVector3Array = nres[1]
			var kc: PackedColorArray = nres[2]
			var ks: PackedFloat32Array = nres[3]
			var sv: PackedVector3Array = nres[4]
			var sc: PackedColorArray = nres[5]
			var nk := kv.size() / 3
			for ki in nk:
				kept.append([kv[ki * 3], kv[ki * 3 + 1], kv[ki * 3 + 2],
					kn[ki * 3], kn[ki * 3 + 1], kn[ki * 3 + 2],
					kc[ki * 3], kc[ki * 3 + 1], kc[ki * 3 + 2],
					ks[ki * 4], ks[ki * 4 + 1], ks[ki * 4 + 2], ks[ki * 4 + 3] > 0.5])
			var ns := sv.size() / 4
			for si_k in ns:
				segs.append([sv[si_k * 4], sv[si_k * 4 + 1], sv[si_k * 4 + 2], sv[si_k * 4 + 3], sc[si_k]])
	if not used_native_emit:
		for t: Array in tris:
			_cut_tri(si, t, emax, kept, segs, true)
	var ao: float = _ao[si]
	var glow := key == GLOW
	var inside := _chunk(INTERIOR) if inner else []
	var panel := edge > 0.0 and key == INTERIOR and (_cuts[si][0] as Dictionary).has("noise")
	var bend := panel and not segs.is_empty()
	for k: Array in kept:
		if bend and bool(k[12]):
			for v in 3:
				if k[9 + v] == 0.0:
					k[v] = _drawn_edge(_nearest_cut(si, k[v]), k[v])
			var n: Vector3 = ((k[2] as Vector3) - k[0]).cross((k[1] as Vector3) - k[0]).normalized()
			if _straps_left > 0 and absf(k[3].z) > 0.99 and n.dot(k[3]) > 0.63:
				_deck_strap(ch, k, n, edge)
			# Only the lip turns. Keep the inboard normal continuous
			# across the tessellation of each pressed panel.
			if n.dot(k[3]) > 0.12:
				for v in 3:
					if k[9 + v] == 0.0:
						k[3 + v] = (k[3 + v] as Vector3).lerp(n, 0.58).normalized()
		for v in 3:
			var col: Color = k[6 + v]
			if not glow:
				col = _shade(col, k[9 + v], ao)
			# A zero alpha tags torn decks and partitions for their pressed
			# finish. Keep these opaque faces in the shadow-casting hull.
			if panel:
				col.a = 0.0
			_put(ch, k[v], k[3 + v], col)
		if inner and not glow and (bool(k[12]) or maxf(float(k[9]), maxf(float(k[10]), float(k[11]))) > -emax * 1.5):
			for v: int in [0, 2, 1]:
				_put(inside, k[v], -(k[3 + v] as Vector3), _shade((k[6 + v] as Color) * 0.3, k[9 + v], ao))
	if edge > 0.0:
		for sg: Array in segs:
			var q0: Vector3 = sg[0]
			var q1: Vector3 = sg[1]
			if bend:
				q0 = _drawn_edge(_nearest_cut(si, q0), q0)
				q1 = _drawn_edge(_nearest_cut(si, q1), q1)
			var fn: Vector3 = sg[2]
			var col := _shade((sg[4] as Color) * 0.85, -2.0, ao)
			if bend and _returns_left > 0 and q0.distance_squared_to(q1) > edge * edge * 7.0:
				var pick := _hp(q0.lerp(q1, 0.5), 274)
				if pick < 0.45:
					_broken_frame(ch, q0, q1, fn, sg[3], edge, pick)
					_returns_left -= 1
			if bend and _hp(q0, 273) < 0.42:
				var heat := Color(0.31 + 0.56 * _hp(q0, 197), 0.43, 0.06)
				_rim(result.tear, q0, q1, q0 - fn * edge, q1 - fn * edge, sg[3], heat,
					Color(heat.r * 0.48, 0.57, 0.97), 0.0, 1.0)
				continue
			_quad_raw(ch if not glow else _chunk(INTERIOR), q0, q1, q1 - fn * edge, q0 - fn * edge, sg[3], col, col)


# Keep the rolled edge of a partition and the stiffener that runs under
# it. As the joint gives, the ribs kink away from the stripped panel.
static func _broken_frame(ch: Array, a: Vector3, b: Vector3, face: Vector3, out: Vector3,
		gauge: float, pick: float) -> void:
	var along := a.direction_to(b)
	var axis := along.cross(face).normalized()
	if axis.is_zero_approx():
		return
	if axis.dot(out) < 0.0:
		axis = -axis
	var h := gauge * 0.47
	var root := a - face * h
	var end := b - face * h
	var shade := C_STEEL.lerp(C_SHAFT, pick)
	_channel(ch, root, end, axis, h * 1.14, h * 0.81, shade)
	# The outer flange lies back across the wall. Leave one end
	# sprung free, with its return still secured below the split.
	var flange := face * h + axis * h * 0.19
	_channel(ch, root + flange, end + flange, face, h * 0.91, h * 0.32, C_FRAME, pick * h)
	var stud := root.lerp(end, 0.19 + pick * 1.12) + axis * (0.8 * h)
	var tip := stud + (axis * (1.72 + 6.0 * pick) + face * (1.32 - 5.4 * pick)) * gauge
	var w := gauge * 0.29
	_channel(ch, stud, tip, along, w, w * 1.32, shade, w * 0.72)
	_channel(ch, stud, tip, -along, w, w * 1.32, C_FRAME * 0.66)
	if pick < 0.2:
		var x := face * w
		var z := tip + (axis + face) * (3.84 * w)
		_channel(ch, tip, z, along, w * 0.54, w, C_COPPER)
		_channel(ch, tip - x, z - 2.4 * x, -along, w * 0.55, w, C_CABLE)


# --- Decks, corridors and frames ----------------------------------------------

## The grid of cells (decks along z, like the ship's thrust decks) that a tear
## of section `si` opens up.
func _grid(si: int, cut: Dictionary) -> Dictionary:
	var zone: AABB = cut.box
	if _lay.sec_has[si]:
		zone = zone.intersection((_lay.sec_boxes[si] as AABB).grow(float(cut.cell)))
	if not zone.has_volume():
		return {}
	var ax: Vector2 = _axis[si]
	var cs: float = cut.cell
	var pz: float = cut.pitch
	var g := {}
	var cell_cap: int = mini(MAX_CELLS, 2400) if (bool(cut.get("local_bite", false)) and (_cuts[si].size() >= 4 or _total_local_cuts >= 4)) else MAX_CELLS
	for attempt in 8:
		var i0 := floori((zone.position.x - ax.x) / cs)
		var i1 := ceili((zone.end.x - ax.x) / cs)
		var j0 := floori((zone.position.y - ax.y) / cs)
		var j1 := ceili((zone.end.y - ax.y) / cs)
		var k0 := floori(zone.position.z / pz)
		var k1 := ceili(zone.end.z / pz) - 1
		g = {"si": si, "cut": cut, "cs": cs, "pz": pz, "ax": ax, "i0": i0, "j0": j0, "k0": k0,
			"nx": i1 - i0 + 1, "ny": j1 - j0 + 1, "nz": k1 - k0 + 1, "hab": cut.hab,
			"ts": clampf(cs * 0.12, 0.2, 0.45), "tw": clampf(cs * 0.06, 0.1, 0.22),
			"ring": clampi(roundi(9.0 / cs), 3, 5)}
		if int(g.nx) * int(g.ny) * int(g.nz) <= cell_cap:
			break
		cs *= 1.2
		pz = clampf(cs * 1.35, 2.8, 4.4)
	var n: int = int(g.nx) * int(g.ny) * int(g.nz)
	var st := PackedByteArray()
	st.resize(n)
	var md := PackedInt32Array()
	md.resize(n)
	md.fill(-1)
	var sv := PackedFloat32Array()
	sv.resize(n)
	g["st"] = st
	g["mod"] = md
	g["s"] = sv
	return g


func _cell_p(g: Dictionary, i: int, j: int, k: int) -> Vector3:
	var ax: Vector2 = g.ax
	return Vector3(ax.x + float(int(g.i0) + i) * float(g.cs), ax.y + float(int(g.j0) + j) * float(g.cs),
		(float(int(g.k0) + k) + 0.5) * float(g.pz))


func _classify_all(g: Dictionary) -> void:
	var si: int = g.si
	var pk_cuts: Array = _cuts_packed.get(si, [])
	var pk_sols: Array = _solids_packed.get(si, [])
	var pk_mods: Array = _mods_packed.get(si, [])
	if not pk_cuts.is_empty() and not pk_sols.is_empty() and not pk_mods.is_empty():
		var cut: Dictionary = g.cut
		var ax: Vector2 = g.ax
		var cs: float = g.cs
		var local_bite: bool = cut.get("local_bite", false)
		var gf := PackedFloat32Array([ax.x, ax.y, cs, float(g.pz), float(cut.t), float(cut.depth), cs * 0.5])
		var gi := PackedInt32Array([int(g.i0), int(g.j0), int(g.k0), int(g.nx), int(g.ny), int(g.nz), 0, int(g.nz), 1 if local_bite else 0])
		var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"classify_grid",
			pk_cuts[0], pk_cuts[1], pk_sols[0], pk_sols[1], pk_mods[0], pk_mods[1], gf, gi)
		if res is Array and (res as Array).size() == 4:
			g["st"] = res[0]
			g["mod"] = res[1]
			g["s"] = res[2]
			var flags: PackedInt32Array = res[3]
			if local_bite and not flags.is_empty() and flags[0] != 0:
				_local_open[int(cut.seed)] = true
				if cut.has("cluster_seeds"):
					for csd in (cut.cluster_seeds as PackedInt64Array):
						_local_open[csd] = true
			return
	for k in int(g.nz):
		_classify(g, k)


func _classify(g: Dictionary, k: int) -> void:
	var si: int = g.si
	var cut: Dictionary = g.cut
	var cs: float = g.cs
	var hz: float = float(g.pz) * 0.5 - 0.1
	var th: float = cut.t
	var depth: float = cut.depth
	var nx: int = g.nx
	var ny: int = g.ny
	var st: PackedByteArray = g.st
	var md: PackedInt32Array = g.mod
	var sv: PackedFloat32Array = g.s
	var mods: Array = _mods[si]
	var hc := cs * 0.5
	var local_bite: bool = cut.get("local_bite", false)
	for j in ny:
		for i in nx:
			var p := _cell_p(g, i, j, k)
			var idx := (k * ny + j) * nx + i
			if local_bite:
				# Let interior frame cells reach right up to the torn outer armor lip
				# so decks and ribs physically connect to the exterior breach.
				if not _inside(si, p, th * 0.35):
					continue
				var corners_in := 0
				for off: Vector3 in [Vector3(-hc, -hc, 0), Vector3(hc, -hc, 0), Vector3(-hc, hc, 0), Vector3(hc, hc, 0)]:
					if _inside(si, p + off, 0.04):
						corners_in += 1
				if corners_in < 2:
					continue
			elif not _inside(si, p, th + 0.1) or not _inside(si, p + Vector3(-hc, -hc, 0), th * 0.5) \
					or not _inside(si, p + Vector3(hc, -hc, 0), th * 0.5) or not _inside(si, p + Vector3(-hc, hc, 0), th * 0.5) \
					or not _inside(si, p + Vector3(hc, hc, 0), th * 0.5) or not _inside(si, p + Vector3(0, 0, -hz), th) \
					or not _inside(si, p + Vector3(0, 0, hz), th):
				continue
			var s := _S(si, p, true)
			sv[idx] = s
			var gone_lim := cs * (0.72 if local_bite else 1.8)
			st[idx] = GONE if s > gone_lim else (SOLID if s < -depth else OPEN)
			if local_bite and st[idx] == OPEN:
				_local_open[int(cut.seed)] = true
				if cut.has("cluster_seeds"):
					for csd in (cut.cluster_seeds as PackedInt64Array):
						_local_open[csd] = true
			for m: Array in mods:
				if (m[0] as AABB).has_point(p):
					md[idx] = m[1]
					if m[2] in MACH_TYPES:
						break


func _state(g: Dictionary, i: int, j: int, k: int) -> int:
	if i < 0 or j < 0 or k < 0 or i >= int(g.nx) or j >= int(g.ny) or k >= int(g.nz):
		return OUT
	return (g.st as PackedByteArray)[(k * int(g.ny) + j) * int(g.nx) + i]


func _role(g: Dictionary, i: int, j: int, k: int) -> int:
	var m: int = (g.mod as PackedInt32Array)[(k * int(g.ny) + j) * int(g.nx) + i]
	if m >= 0 and _def.modules[m].type in MACH_TYPES:
		return R_MACH + m
	if not g.hab:
		return R_FRAME
	var di: int = int(g.i0) + i
	var dj: int = int(g.j0) + j
	if di == 0 and dj == 0:
		return R_SHAFT
	if di == 0 or dj == 0:
		return R_CORR
	if maxi(absi(di), absi(dj)) % int(g.ring) == 0:
		return R_CORR
	return R_ROOM


## Which room a room cell is in: blocks of one to three cells between corridors.
func _room(g: Dictionary, i: int, j: int, k: int) -> int:
	var di: int = int(g.i0) + i
	var dj: int = int(g.j0) + j
	var ring: int = g.ring
	var band := (maxi(absi(di), absi(dj))) / ring
	var q := (2 if di > 0 else 0) + (1 if dj > 0 else 0)
	var kk: int = int(g.k0) + k
	var cabin: bool = (g.mod as PackedInt32Array)[(k * int(g.ny) + j) * int(g.nx) + i] >= 0
	var rw := 1 + int(_h(band, q, kk, 5) * (2.0 if cabin else 3.0))
	return hash([q, band, absi(di) / rw, absi(dj) / rw, kk])


func _furnish_all(g: Dictionary) -> void:
	var si: int = g.si
	var cs: float = g.cs
	var pz: float = g.pz
	var ts: float = g.ts
	var tw: float = g.tw
	var all_tris: Array = []
	var all_part: Array = []
	var use_nat_whole := _has_native_shade_whole()
	if use_nat_whole:
		_whole_acc_active = true
		_whole_iv.clear(); _whole_in.clear(); _whole_ic.clear(); _whole_is.clear()
		_whole_gv.clear(); _whole_gn.clear(); _whole_gc.clear()
	for k in int(g.nz):
		_furnish(g, k, all_tris, all_part)
	if use_nat_whole:
		_whole_acc_active = false
		if not _whole_iv.is_empty():
			var ao: float = _ao[si]
			var has_dust: bool = (_cuts[si][0] as Dictionary).has("noise")
			var seed0: int = int(_cuts[si][0].seed) if has_dust else 0
			var seed_pack := PackedInt32Array([seed0])
			var shaded: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"shade_whole_verts",
				_whole_iv, _whole_ic, _whole_is, ao, 1 if has_dust else 0, seed_pack)
			if shaded is PackedColorArray and (shaded as PackedColorArray).size() == _whole_iv.size():
				var ch := _chunk(INTERIOR)
				var cv: PackedVector3Array = ch[0]; cv.append_array(_whole_iv); ch[0] = cv
				var cn: PackedVector3Array = ch[1]; cn.append_array(_whole_in); ch[1] = cn
				var cc: PackedColorArray = ch[2]; cc.append_array(shaded); ch[2] = cc
			else:
				var ch_fb := _chunk(INTERIOR)
				for idx in _whole_iv.size():
					_put(ch_fb, _whole_iv[idx], _whole_in[idx], _shade(_whole_ic[idx], _whole_is[idx], ao))
			_whole_iv.clear(); _whole_in.clear(); _whole_ic.clear(); _whole_is.clear()
		if not _whole_gv.is_empty():
			var gch := _chunk(GLOW)
			var gv: PackedVector3Array = gch[0]; gv.append_array(_whole_gv); gch[0] = gv
			var gn: PackedVector3Array = gch[1]; gn.append_array(_whole_gn); gch[1] = gn
			var gc: PackedColorArray = gch[2]; gc.append_array(_whole_gc); gch[2] = gc
			_whole_gv.clear(); _whole_gn.clear(); _whole_gc.clear()
	_emit_later(si, all_tris, INTERIOR, ts, true, cs * 1.1)
	_emit_later(si, all_part, INTERIOR, tw, false, maxf(cs, pz))


func _furnish(g: Dictionary, k: int, out_tris: Variant = null, out_part: Variant = null) -> void:
	var si: int = g.si
	var cs: float = g.cs
	var pz: float = g.pz
	var ts: float = g.ts
	var tw: float = g.tw
	var hab: bool = g.hab
	var pressure: bool = g.cut.get("transverse", false) and not hab
	var nx: int = g.nx
	var ny: int = g.ny
	var sv: PackedFloat32Array = g.s
	var kk: int = int(g.k0) + k
	var z0 := float(kk) * pz
	var z1 := z0 + pz
	var hc := cs * 0.5
	var tris: Array = out_tris if out_tris is Array else []       # plates and frames, torn along the interior tear
	var partitions: Array = out_part if out_part is Array else [] # cabin walls crossing the break
	var thin: Array = []       # walls and fittings: standing whole, or gone with their cell
	var glow: Array = []
	for j in ny:
		for i in nx:
			var s0 := _state(g, i, j, k)
			if s0 == OUT or s0 == SOLID:
				continue
			var idx := (k * ny + j) * nx + i
			var p := _cell_p(g, i, j, k)
			var role := _role(g, i, j, k)
			var keep0 := s0 == OPEN and sv[idx] < -0.1
			# Walls toward +x and +y, where either side still stands.
			for dirn in 2:
				var ni := i + (1 if dirn == 0 else 0)
				var nj := j + (1 if dirn == 1 else 0)
				var s1 := _state(g, ni, nj, k)
				if s1 == OUT or s1 == SOLID:
					continue
				var nidx := (k * ny + nj) * nx + ni
				var keep1 := s1 == OPEN and sv[nidx] < -0.1
				if not keep0 and not keep1:
					continue
				var r1 := _role(g, ni, nj, k)
				var door := _h(i + int(g.i0), j + int(g.j0), kk, 23 + dirn) < 0.3
				var wall := false
				var col := C_WALL
				if role >= R_MACH or r1 >= R_MACH:
					wall = role != r1 and hab
					door = false
					col = C_BULK
				elif role == R_FRAME or r1 == R_FRAME:
					wall = false
				elif role == R_SHAFT or r1 == R_SHAFT:
					wall = true
					col = C_SHAFT
					door = door or _h(i, j, kk, 29) < 0.5
				elif role == R_CORR and r1 == R_CORR:
					wall = false
				elif role == R_ROOM and r1 == R_ROOM:
					wall = _room(g, i, j, k) != _room(g, ni, nj, k)
					col = C_CABIN if (g.mod as PackedInt32Array)[idx] >= 0 else C_WALL
					door = door and _h(i, j, kk, 31) < 0.5
				else:
					wall = true
				if wall:
					var ax := Vector3.RIGHT if dirn == 0 else Vector3.UP
					var along := Vector3.UP if dirn == 0 else Vector3.RIGHT
					var wc := p + ax * hc
					# Only the exposed course is cut through. Deeper partitions
					# and the clean ship viewer keep their complete door frames.
					var exposed: bool = g.cut.has("noise") and maxf(sv[idx], sv[nidx]) > -maxf(cs, pz) * 0.55
					if exposed:
						# The outer course loses entire partition panels in
						# groups. Leave part of the framing in the opening.
						var span := _h(i >> 1, j >> 1, kk, 73 + dirn)
						if span < 0.36 and role != R_SHAFT and r1 != R_SHAFT:
							if span < 0.17:
								var stud := wc - along * (hc - tw) - Vector3.BACK * ts * 0.5
								_box(partitions, stud, Vector3(tw, tw, (pz - ts) * 0.5), C_STEEL)
							continue
						if col != C_SHAFT:
							col = Color(col * (0.37 + 0.42 * span), col.a)
					_wall(partitions if exposed else thin, wc, ax, along, cs, z0, z1 - ts, tw, door, col.lerp(C_CEIL, _h(i, j, kk, 37) * 0.3))
					if exposed and _posts_left > 1:
						_wall_post(g, wc, ax, along, door)
					if g.cut.has("noise") and _trays_left > 0 and absf(g.cut.n.z) > 0.8:
						_wall_trays(g, wc, ax, along, door)
					if col == C_SHAFT:
						_box(thin, Vector3(wc.x, wc.y, z1 - ts - 0.2), Vector3(tw, tw, 0.2) + along.abs() * (hc - 0.02), C_HAZARD)
					_add_whole(si, thin, INTERIOR, minf(sv[idx] if keep0 else 0.0, sv[nidx] if keep1 else 0.0))
			if s0 != OPEN:
				continue
			# Place deck plate first for R_CORR/R_ROOM so we don't emit a duplicate
			# horizontal bulkhead quad directly on top of the deck's bottom face at z1.
			var has_deck := false
			if role == R_CORR or role == R_ROOM:
				has_deck = _deck(g, tris, i, j, k, p, z1, ts)
			# Bulkheads closing off the hull behind the opening.
			for e: Array in DIRS6:
				if _state(g, i + int(e[1]), j + int(e[2]), k + int(e[3])) == SOLID:
					if int(e[3]) == 1 and has_deck:
						continue
					var dn: Vector3 = e[0]
					if pressure:
						# The far wall of an open tank bay is a continuous
						# buckled liner. Only the aft face of each column
						# contributes, even when neighbours tear decks apart.
						if dn.dot(g.cut.n) < -0.99:
							_liner(g, p, hc)
						continue
					var half := Vector3(hc, hc, pz * 0.5)
					var fc := p + dn * half
					var u := Vector3(dn.y, dn.z, dn.x).abs() * half
					var w := Vector3(dn.z, dn.x, dn.y).abs() * half
					_quad(tris, fc - u - w, fc + u - w, fc + u + w, fc - u + w, -dn, C_BULK if hab else C_BULK * 0.75)
			match role:
				R_SHAFT:
					# Keel lift: guide rails and ladder rungs; now and then the car.
					for sx: float in [-1.0, 1.0]:
						_box(thin, Vector3(p.x + sx * hc * 0.55, p.y + hc * 0.7, (z0 + z1) * 0.5), Vector3(0.08, 0.08, pz * 0.5), C_FRAME)
					var r := z0 + 0.2
					while r < z1:
						_box(thin, Vector3(p.x, p.y - hc * 0.75, r), Vector3(hc * 0.4, 0.04, 0.04), C_FRAME, 60)
						r += 0.45
					if _h(i, j, kk, 41) < 0.12:
						_box(thin, Vector3(p.x, p.y, z1 - 1.4), Vector3(hc * 0.8, hc * 0.8, 1.2), C_SHAFT * 0.8)
				R_CORR, R_ROOM:
					if not has_deck:
						continue
					# Cabins more than two standing decks from the tear are
					# closed behind bulkheads. Omit concealed furniture there.
					if g.cut.has("noise") and (not keep0 or sv[idx] < -1.66 * pz):
						continue
					if role == R_CORR:
						_corridor(g, thin, glow, i, j, k, p, z0, z1)
					else:
						_room_fittings(g, thin, glow, i, j, k, p, z0, z1)
				R_FRAME:
					_frame(g, tris, thin, i, j, k, p, z0, z1)
			if keep0:
				_add_whole(si, thin, INTERIOR, sv[idx])
				_add_whole(si, glow, GLOW, sv[idx])
			else:
				thin.clear()
				glow.clear()
	if out_tris == null:
		_emit_later(si, tris, INTERIOR, ts, true, cs * 1.1)   # (the interior tears in broad lobes)
		_emit_later(si, partitions, INTERIOR, tw, false, maxf(cs, pz))


## Adds pieces `tris` to `key` whole, shaded as at tear field `s`, and clears them.
func _add_whole(si: int, tris: Array, key: String, s: float) -> void:
	if tris.is_empty():
		return
	if _whole_acc_active:
		var nt := tris.size()
		if key == GLOW:
			var o := _whole_gv.size()
			_whole_gv.resize(o + nt * 3)
			_whole_gn.resize(o + nt * 3)
			_whole_gc.resize(o + nt * 3)
			for ti in nt:
				var t: Array = tris[ti]
				var p := o + ti * 3
				_whole_gv[p] = t[0]; _whole_gv[p + 1] = t[1]; _whole_gv[p + 2] = t[2]
				_whole_gn[p] = t[3]; _whole_gn[p + 1] = t[4]; _whole_gn[p + 2] = t[5]
				_whole_gc[p] = t[6]; _whole_gc[p + 1] = t[7]; _whole_gc[p + 2] = t[8]
		else:
			var o := _whole_iv.size()
			_whole_iv.resize(o + nt * 3)
			_whole_in.resize(o + nt * 3)
			_whole_ic.resize(o + nt * 3)
			_whole_is.resize(o + nt * 3)
			for ti in nt:
				var t: Array = tris[ti]
				var p := o + ti * 3
				_whole_iv[p] = t[0]; _whole_iv[p + 1] = t[1]; _whole_iv[p + 2] = t[2]
				_whole_in[p] = t[3]; _whole_in[p + 1] = t[4]; _whole_in[p + 2] = t[5]
				_whole_ic[p] = t[6]; _whole_ic[p + 1] = t[7]; _whole_ic[p + 2] = t[8]
				_whole_is[p] = s; _whole_is[p + 1] = s; _whole_is[p + 2] = s
		tris.clear()
		return
	var ch := _chunk(key)
	var glow := key == GLOW
	var ao: float = _ao[si]
	# The same deposit crosses adjacent fittings close to the breach.
	# Use hull coordinates so cabinet edges and corners agree. The
	# clean viewer has no tear noise and keeps its original colours.
	var dust: FastNoiseLite = _cuts[si][0].get("noise") if not glow and s > -4.8 else null
	var amount := 0.71 * smoothstep(-4.8, -0.65, s)
	for t: Array in tris:
		for v in 3:
			var col: Color = t[6 + v]
			if dust != null:
				var p: Vector3 = t[v]
				var streak := dust.get_noise_3d(p.x * 0.74, p.y * 0.74, p.z * 0.36)
				col = col.lerp(SOOT, amount * smoothstep(-0.48, 0.56, streak))
			_put(ch, t[v], t[3 + v], col if glow else _shade(col, s, ao))
	tris.clear()


## The deck plate under a cell (toward the drive, +z, is down under thrust).
## Suppress floor-mounted equipment where only the joist survived.
func _deck(g: Dictionary, tris: Array, i: int, j: int, k: int, p: Vector3, z1: float, ts: float) -> bool:
	var hc: float = float(g.cs) * 0.5
	var faces := 48   # top and bottom
	var sides := [[0, -1, 0], [1, 1, 0], [2, 0, -1], [3, 0, 1]]
	for e in sides:
		var ni: int = i + int(e[1])
		var nj: int = j + int(e[2])
		var ns := _state(g, ni, nj, k)
		var nr := _role(g, ni, nj, k) if ns == OPEN or ns == GONE else 0
		if ns == OUT or ns == SOLID or nr == R_SHAFT or nr >= R_MACH:
			faces |= 1 << int(e[0])
	# In the outer course some deck sheets have pulled away entirely.
	# The remaining longitudinal members are clipped with their deck.
	if g.cut.has("noise") and g.cut.transverse:
		var s := _S(g.si, Vector3(p.x, p.y, z1), true)
		if absf(s) < 0.62 * float(g.pz):
			faces = 63  # Adjacent tiles may have torn away.
		if s > -0.62 * float(g.pz) and _h(i, j, k, 317) < 0.41:
			var y := hc - ts * 0.38
			var beam := Vector3(p.x, p.y - y, z1 - ts * 0.5)
			_box(tris, beam, Vector3(hc, ts * 0.36, ts * 0.49), C_STEEL)
			return false
	var top := C_FLOOR.lerp(Color(0.3, 0.3, 0.28), _h(i, j, k, 3) * 0.5)
	if _service_face(g, Vector3(p.x, p.y, z1 - ts * 0.5), false):
		top *= 0.68
	_box(tris, Vector3(p.x, p.y, z1 - ts * 0.5), Vector3(hc, hc, ts * 0.5), top, faces)
	return true


# A hat section fixed along a panel. Both sloping returns and the cap
# are real surfaces, with the root shaded into the recess. The far
# end can lift away from the base where its fastenings have failed.
static func _channel(ch: Array, a: Vector3, b: Vector3, n: Vector3, width: float,
		rise: float, col: Color, lift := 0.0) -> void:
	var along := a.direction_to(b)
	var r := along.cross(n).normalized()
	var x := r * width
	var h := n * rise
	var c := a + h
	var d := b + h + n * lift
	var lip := x * 0.73
	var shade := Color(col * 0.28, col.a)
	_quad_raw(ch, a - x, c - lip, d - lip, b - x, (n * 0.24 - r).normalized(), shade, col)
	_quad_raw(ch, a + x, c + lip, d + lip, b + x, (n * 0.24 + r).normalized(), shade, col)
	_quad_raw(ch, c - lip, d - lip, d + lip, c + lip, (n - along * (lift / a.distance_to(b))).normalized(), col, Color(col * 0.86, col.a))
	# Leave open-ended extrusions uncapped. Close a lifted cover.
	if lift > 0.0:
		_quad_raw(ch, b - x, d - lip, d + lip, b + x, along, shade, col)


# Die-formed service covers sit in the recesses between raised channels.
# Keep their supporting flange in the main shadow-casting mesh.
func _cover(center: Vector3, x: Vector3, y: Vector3, n: Vector3, pick: float) -> void:
	var a := center - x - y
	var b := center + x - y
	var c := center + x + y
	var d := center - x + y
	var ca := Color(0, 0, pick, COVER)
	var cb := Color(1, 0, pick, COVER)
	var cc := Color(1, 1, pick, COVER)
	var cd := Color(0, 1, pick, COVER)
	_tri_put(result.tear, a, b, c, n, ca, cb, cc)
	_tri_put(result.tear, a, c, d, n, ca, cc, cd)


# Retaining straps, access covers and conduit are still fixed to the
# surviving courses of a breached bulkhead. Stop before the moving lip.
func _wall_trays(g: Dictionary, p: Vector3, ax: Vector3, along: Vector3, door: bool) -> void:
	var half := float(g.cs) * 0.5
	var jamb := 0.5 if door and half > 0.8 else 0.0
	var z := Vector3.BACK * signf(g.cut.n.z)
	var h := float(g.tw) * 0.5
	var anchor := p - z * (float(g.pz) * 0.42 - float(g.ts) * 0.65)
	var s := _S(g.si, anchor, true)
	if s >= -0.42 or s < -2.38 * float(g.pz):
		return
	var ch := _chunk(INTERIOR)
	for n: Vector3 in [ax, -ax]:
		var pick := _hp(p + n * h, 263)
		var x := along if pick < 0.5 else -along
		var w := (half - jamb) * 0.39
		var root := anchor + n * h + x * (jamb + (half - jamb) * 0.49)
		var length := minf(0.72 * float(g.pz), -_S(g.si, root, true) - h)
		if length < 0.39:
			continue
		var end := root + z * length
		var col := _shade(C_SHAFT, s * 0.66, _ao[g.si])
		_channel(ch, root, end, n, w, h * 0.58, col)
		var stand := n * h * 0.65
		if pick < 0.43 and length > w * 1.7:
			_cover(root.lerp(end, 0.61) + stand, x * w * 0.76, z * length * 0.26, n, pick * 2.1)
		else:
			var clamp_at := root.lerp(end, 0.26) + stand
			for wire in 2:
				var run := stand + x * w * (-0.33 if wire == 0 else 0.18)
				var sheath := C_COPPER if wire == 0 and pick > 0.76 else C_FRAME * 0.66
				_channel(ch, root + run, end + run - z * length * wire * 0.21, n, h * 0.48, h * 0.77, sheath)
			_channel(ch, clamp_at - x * w, clamp_at + x * w, n, h * 0.49, h * 1.12, col)
		_trays_left -= 1
		if _trays_left == 0:
			return


# A surviving jamb or stud on the exposed part of a partition. Locate
# its free end from the same field used to cut the wall triangles.
func _wall_post(g: Dictionary, p: Vector3, ax: Vector3, along: Vector3, door: bool) -> void:
	var pick := _hp(p, 135)
	var n := ax if pick > 0.5 else -ax
	var z := Vector3.BACK * signf(g.cut.n.z)
	if z == Vector3.ZERO:
		return
	var d := 0.57 if door and float(g.cs) > 1.6 else float(g.cs) * 0.39
	var mid := p + along * (d if pick > 0.35 else -d) + n * float(g.tw) * 0.51
	var start := mid - z * float(g.pz) * 0.43
	var end := mid + z * float(g.pz) * 0.42
	var s := _S(g.si, start, true)
	if s > -0.36:
		return
	var t := _S(g.si, end, true)
	if t > 0.0:
		end = start.lerp(end, -s / (t - s))
	if start.distance_squared_to(end) < 0.09:
		return
	var ch := _chunk(INTERIOR)
	var h := float(g.tw) * 0.63
	var col := _shade(C_FRAME, s, _ao[g.si])
	if not door and pick > 0.36:
		# The jamb and the last surviving service box share a mounting
		# edge. Keep the box clear of an opened or missing wall.
		var span := (end - start) * 0.29
		var w := float(g.cs) * 0.19
		var offset := along * (-w * 1.44)
		var center := start.lerp(end, 0.44) + offset
		if _S(g.si, center + span + offset, true) < -0.11:
			_channel(ch, center - span, center + span, n, w, h * 0.72, col)
			_cover(center + n * h * 0.79, span, along * w * 0.69, n, _hp(mid, 155))
	if pick > 0.61:
		# Battery-backed marker at the surviving end of the jamb.
		var lamp := end + n * h * (0.55 + pick) + z * h * 0.12
		var led := Color(0.57, 0.065, 0.018) if pick > 0.72 else Color(0.32, 0.4, 0.51)
		_quad_raw(_chunk(GLOW), lamp - along * h - n * h, lamp + along * h - n * h,
			lamp + along * h + n * h, lamp - along * h + n * h, z, led, led)
	# Keep the supply and return together until the tray pulls free.
	if pick < 0.30:
		var rise := n * h * 2.3
		var kink := end + rise + z * h * 3.2
		var free := end + z * float(g.pz) * (0.24 + pick) + n * float(g.cs) * (0.27 + pick)
		for lane in 2:
			var delta := along * h * (1.15 if lane == 0 else -1.15)
			var metal := C_COPPER if lane == 0 else C_FRAME
			_pipe(ch, start + rise + delta, kink + delta, free + delta - z * (lane * h * 2.0), (1.0 - lane * 0.38) * h, metal)
	_channel(ch, start, end, n, h, h, col, pick * h * 1.2)
	_posts_left -= 1
	if pick > 0.5:
		_channel(ch, start + n * h, start.lerp(end, 0.84) + n * h, n, h * 0.49, h * 0.48, C_SHAFT * 0.7, pick * h)
		_posts_left -= 1


# Only the first standing face of a deck or ring gets the exposed
# substructure. Never populate the cutaway's complete working deck.
func _service_face(g: Dictionary, p: Vector3, frame: bool) -> bool:
	if _frames_left < 6 or not g.cut.has("noise") or absf(g.cut.n.z) < 0.67:
		return false
	var n := Vector3.BACK * signf(g.cut.n.z)
	var c := p + n * float(g.ts) * 0.5
	var si: int = g.si
	var s := _S(si, c, true)
	if s > -0.12 or s < -float(g.pz) * (2.2 if frame else 1.1):
		return false
	if _S(si, c + n * float(g.pz) * (2.0 if frame else 1.0), true) < 0.0:
		return false
	var hc := float(g.cs) * 0.5
	var x := Vector3.RIGHT * hc
	var y := Vector3.UP * hc
	if absf(p.y - g.ax.y) > absf(p.x - g.ax.x):
		x = Vector3.UP * hc
		y = Vector3.RIGHT * hc
	# If one edge has torn away, retract the fittings toward the
	# intact fasteners. Skip the tiles that have lost their base.
	var retreat := Vector3.ZERO
	var missing := 0
	for corner: Vector3 in [c - x - y, c + x - y, c + x + y, c - x + y]:
		if _S(si, corner, true) > 0.0:
			retreat += c - corner
			missing += 1
	if missing > 2 or (missing > 0 and retreat.length_squared() < 0.001):
		return false
	if retreat.length_squared() > 0.001:
		c += retreat.normalized() * hc * 0.42
		x *= 0.54
		y *= 0.54
		hc *= 0.54
		for corner: Vector3 in [c - x - y, c + x - y, c + x + y, c - x + y]:
			if _S(si, corner, true) > 0.0:
				return false
	var ch := _chunk(INTERIOR)
	var col := _shade(C_WALL, minf(s, -1.1), _ao[si])
	var pick := _hp(p, 129)
	var h := hc * (0.15 if frame else 0.099)
	_channel(ch, c - x * 0.86 - y, c - x * 0.86 + y, n, h * 0.75, h, col)
	_channel(ch, c - x - y * 0.86, c + x - y * 0.86, n, h * 0.52, h * 0.8, col)
	_frames_left -= 2
	if pick > 0.78 and not frame:
		# Protected emergency lights on the edge of the cable tray.
		# The lamps remain fixed to the last intact section.
		var run := x * (0.13 if pick > 0.85 else 0.28)
		var side := y * 0.045
		var lamp := c - y * 0.86 - x * 0.42 + n * h * 0.87
		var led := Color(0.59, 0.056, 0.014) if pick > 0.85 else Color(0.33, 0.37, 0.46)
		_quad_raw(_chunk(GLOW), lamp - run - side, lamp + run - side, lamp + run + side, lamp - run + side, n, led, led)
	if frame:
		if pick < 0.34:
			return true
		var end := 0.84 if pick > 0.54 else -0.36 + pick * 1.8
		var span := x if _hp(p, 132) > 0.5 else -x
		_channel(ch, c - span * 0.82 + y * 0.91, c + (span - y) * end, n, h * 0.64, h * 0.72, col * 0.84)
		_frames_left -= 1
		if pick > 0.62:
			_channel(ch, c + x * 0.57 - y, c + x * 0.57 + y, n, h * 0.48, h * 1.12, col * 0.78)
			_frames_left -= 1
	elif pick < 0.33:
		# A missing cover exposes the cable chase. Straps run across
		# the surviving bundle, stopping at the broken upper ferrule.
		for run in 2:
			var mid := c + x * (pick * 1.8 - 0.24 - run * 0.24)
			var wire := _shade(C_PIPES[3 if run == 0 else int(_hp(p, 149) * 3.0)], minf(s, -1.0), _ao[si])
			_channel(ch, mid - y, mid + y * (0.94 - run * pick), n, h, h * 1.15, wire)
		for sy: float in [-0.6, 0.4]:
			var mid := c + y * sy + x * (pick * 1.8 - 0.36)
			_channel(ch, mid - x * 0.35, mid + x * 0.35, n, h * 0.53, h * 1.4, col)
		_frames_left -= 4
	else:
		var mid := c + y * 0.1
		var lift := maxf(0.0, pick - 0.62) * hc
		_channel(ch, mid - x * 0.69, mid + x * 0.9, n, hc * 0.68, h * 0.55, col * 0.8, lift)
		var center := mid + x * 0.105 + n * (h * 0.61 + lift * 0.5)
		if pick < 0.74 or lift > hc * 0.27:
			_cover(center, x * 0.76 + n * lift * 0.48, y * 0.48, n, _hp(p, 154))
		_frames_left -= 1
	return true


static func _wall(out: Array, c: Vector3, ax: Vector3, along: Vector3, w: float, z0: float, z1: float, tw: float, door: bool, col: Color) -> void:
	var h := z1 - z0
	if h <= 0.1:
		return
	var base := Vector3(c.x, c.y, 0.0)
	# (No top or bottom faces: they are against the deck plates.)
	if not door or w < 1.6 or h < 2.3:
		_box(out, base + Vector3(0, 0, (z0 + z1) * 0.5), ax.abs() * tw * 0.5 + along.abs() * w * 0.5 + Vector3(0, 0, h * 0.5), col, 15)
		return
	# A doorway in it: jambs either side and a lintel.
	var dw := 1.0
	var dh := minf(2.1, h - 0.3)
	var side := (w - dw) * 0.5
	for sg: float in [-1.0, 1.0]:
		var cc := base + along * sg * (dw * 0.5 + side * 0.5) + Vector3(0, 0, (z0 + z1) * 0.5)
		_box(out, cc, ax.abs() * tw * 0.5 + along.abs() * side * 0.5 + Vector3(0, 0, h * 0.5), col, 15)
	var lc := base + Vector3(0, 0, z0 + (h - dh) * 0.5)
	_box(out, lc, ax.abs() * tw * 0.5 + along.abs() * dw * 0.5 + Vector3(0, 0, (h - dh) * 0.5), col, 47)


func _corridor(g: Dictionary, thin: Array, glow: Array, i: int, j: int, k: int, p: Vector3, z0: float, z1: float) -> void:
	var hc: float = float(g.cs) * 0.5
	var kk: int = int(g.k0) + k
	var di: int = int(g.i0) + i
	var along := Vector3.UP if di == 0 else Vector3.RIGHT
	if _h(i, j, kk, 43) < 0.8:
		var lc: Color = L_EMERG if _h(i, j, kk, 47) < 0.7 else L_WORK
		_box(glow, Vector3(p.x, p.y, z0 + 0.08), along.abs() * hc * 0.7 + Vector3(0.12, 0.12, 0.05) - along.abs() * 0.12, lc, 32)
	# Cable tray along the ceiling and a pipe run in the corner.
	var side := Vector3(along.y, along.x, 0)
	_box(thin, p + side * hc * 0.7 + Vector3(0, 0, z0 + 0.25 - p.z), along.abs() * hc + side.abs() * 0.25 + Vector3(0, 0, 0.06), C_FRAME, 47)
	if _h(i, j, kk, 53) < 0.45:
		var pc: Color = C_PIPES[int(_h(i, j, 0, 59) * 4.0)]
		var pp := Vector3(p.x, p.y, 0) - side * hc * 0.75 + along * hc * 0.8
		_cyl(thin, pp + Vector3(0, 0, z0), pp + Vector3(0, 0, z1), clampf(hc * 0.08, 0.07, 0.18), 6, pc, false)


func _room_fittings(g: Dictionary, thin: Array, glow: Array, i: int, j: int, k: int, p: Vector3, z0: float, z1: float) -> void:
	var hc: float = float(g.cs) * 0.5
	var ts: float = g.ts
	var kk: int = int(g.k0) + k
	var floor_z := z1 - ts
	var m: int = (g.mod as PackedInt32Array)[(k * int(g.ny) + j) * int(g.nx) + i]
	var r := _h(i, j, kk, 61)
	# Recessed work strip, with the fittings tied to the module under it.
	var service := bool(m >= 0 and _def.modules[m].type == "cic")
	var station := Vector3(p.x, p.y, floor_z)
	var task_light := Color(0.22, 0.31, 0.38) if service else Color(0.36, 0.25, 0.14)
	var height := floor_z - z0
	var rack := Vector3(p.x - hc * 0.66, p.y, floor_z - height * 0.48)
	if service or m >= 0 or r < 0.48:
		var lamp := Vector3(p.x + hc * 0.74, p.y, z0 + 0.12)
		_box(thin, lamp, Vector3(0.08, hc * 0.79, 0.08), C_FRAME)
		_box(glow, lamp + Vector3(0.065, 0, 0.04), Vector3(0.03, hc * 0.7, 0.045), task_light)
	if service:
		# Ops rack with split displays, recessed controls and a foot rail.
		_box(thin, rack, Vector3(hc * 0.26, hc * 0.82, height * 0.46), C_SHAFT)
		for sy: float in [-1.0, 1.0]:
			var screen := rack + Vector3(hc * 0.27, sy * hc * 0.39, -0.34)
			_box(glow, screen, Vector3(0.015, hc * 0.35, 0.29), Color(0.06, 0.21, 0.31))
			for row in 3:
				_box(glow, screen + Vector3(0.025, 0, row * 0.075 - 0.15), Vector3(0.009, hc * (0.24 - row * 0.04), 0.012), Color(0.22, 0.41, 0.45), 2)
		_box(thin, rack + Vector3(hc * 0.45, 0, 0.16), Vector3(hc * 0.24, hc * 0.82, 0.06), C_FRAME)
		_box(thin, station + Vector3(0, 0, -0.12), Vector3(0.04, hc * 0.75, 0.04), C_HAZARD)
	elif m >= 0 and _def.modules[m].id == "quarters":
		# Stacked berths, padded liners and retaining straps.
		for level in 2:
			var bed := station + Vector3(-hc * 0.18, 0, -0.22 - level * 1.04)
			var half_len := minf(1.0, hc * 0.91)
			_box(thin, bed, Vector3(0.44, half_len, 0.075), C_FRAME)
			_box(thin, bed + Vector3.FORWARD * 0.16, Vector3(0.41, half_len * 0.93, 0.09), C_COUCH)
			for sg: float in [-1.0, 1.0]:
				_box(thin, bed + Vector3(0.42, sg * half_len * 0.58, -0.15), Vector3(0.025, 0.046, 0.16), C_HAZARD)
	elif m >= 0 or r < 0.24:
		# Color-coded service cabinets, handholds and paired status lamps.
		_box(thin, rack, Vector3(0.27, hc * 0.78, height * 0.47), C_SHAFT)
		if g.cut.has("noise") and _brackets_left > 0:
			# Exposed rear, with an open cable return below the drawers.
			var ch := _chunk(INTERIOR)
			var back := rack + Vector3.LEFT * 0.27
			for row in 3:
				var socket := back + Vector3.BACK * (height * (row - 1) * 0.28)
				_channel(ch, socket - Vector3.UP * hc * 0.78, socket + Vector3.UP * hc * 0.78,
					Vector3.LEFT, 0.061, 0.061, C_STEEL)
			var loom := back + Vector3.LEFT * 0.06 + Vector3.UP * hc * 0.38
			_channel(ch, loom - Vector3.BACK * height * 0.39, loom + Vector3.BACK * height * 0.37,
				Vector3.LEFT, 0.064, 0.048, C_COPPER * 0.72, r * 0.16)
			_brackets_left -= 1
		for row in 3:
			var drawer := rack + Vector3(0.28, 0, height * (row - 1) * 0.29)
			_box(thin, drawer, Vector3(0.055, hc * 0.72, height * 0.126), C_CRATES[(row + k) % 4])
			_box(thin, drawer + Vector3.RIGHT * 0.085, Vector3(0.04, hc * 0.25, 0.035), C_FRAME)
			_box(glow, drawer + Vector3(0.06, -hc * 0.55, -0.08), Vector3(0.02, 0.075, 0.025), L_SCREEN, 2)
	elif r < 0.72:
		var sz := Vector3(0.45, hc * 0.68, height * 0.27)
		var crate := station - Vector3.BACK * sz.z
		_box(thin, crate, sz, C_CRATES[int(r * 10.0) % 4])
		for sg: float in [-1.0, 1.0]:
			_box(thin, crate + Vector3(0.45, sg * sz.y * 0.7, 0), Vector3(0.04, 0.07, sz.z), C_FRAME)
		if g.cut.has("noise") and _brackets_left > 0:
			# Remaining straps wrap around the sides and exposed rear.
			var ch := _chunk(INTERIOR)
			for z: float in [-0.67, 0.56]:
				var edge := crate + Vector3(-sz.x, 0, sz.z * z)
				_channel(ch, edge - Vector3.UP * sz.y, edge + Vector3.UP * sz.y, Vector3.LEFT, 0.043, 0.052, C_FRAME)
				for side: float in [-1.0, 1.0]:
					var end := edge + Vector3.UP * sz.y * side
					_channel(ch, end, end + Vector3.RIGHT * sz.x * 2.0, Vector3.UP * side, 0.043, 0.052, C_FRAME)
			_brackets_left -= 1


## Unpressurised structure: ring frames and longerons inside the plating,
## conduits down the middle.
func _frame(g: Dictionary, tris: Array, thin: Array, i: int, j: int, k: int, p: Vector3, z0: float, z1: float) -> void:
	var hc: float = float(g.cs) * 0.5
	var ts: float = g.ts
	var kk: int = int(g.k0) + k
	var di: int = int(g.i0) + i
	var dj: int = int(g.j0) + j
	var shell := Vector3.ZERO
	var rim := false
	for e: Array in [[-1, 0], [1, 0], [0, -1], [0, 1]]:
		if _state(g, i + int(e[0]), j + int(e[1]), k) == OUT:
			shell += Vector3(e[0], e[1], 0)
		elif _state(g, i + 2 * int(e[0]), j + 2 * int(e[1]), k) == OUT:
			rim = true
	var pressure: bool = g.cut.get("transverse", false) and not g.hab
	if (shell != Vector3.ZERO or rim) and kk % 2 == 0:
		# Ring frame, two cells deep.
		var fc := Vector3(p.x, p.y, z0 + ts * 0.5)
		var plated := _service_face(g, fc, true)
		_box(tris, fc, Vector3(hc, hc, ts * 0.5), C_FRAME * 0.55 if plated else C_FRAME, 48)
	if shell != Vector3.ZERO:
		if _h(di, dj, 0, 101) < 0.35:
			var lc := Vector3(p.x, p.y, 0) + shell.normalized() * hc * 0.45
			_box(thin, lc + Vector3(0, 0, (z0 + z1) * 0.5), Vector3(hc * 0.22, hc * 0.22, float(g.pz) * 0.5), C_FRAME * 1.1, 15)
		return
	if absi(di) <= 1 and absi(dj) <= 1:
		if (di + dj) % 2 != 0:
			var pc: Color = C_PIPES[(di + 2 * dj + 4) % 4]
			_cyl(thin, Vector3(p.x, p.y, z0), Vector3(p.x, p.y, z1), clampf(hc * 0.3, 0.15, 0.7), 8, pc, false)
		return
	if posmod(di, 3) == 1 and posmod(dj, 3) == 1:
		# Propellant tank filling the block of cells around this one.
		var fits := true
		for e: Vector2i in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
			if _state(g, i + e.x, j + e.y, k) == OUT:
				fits = false
		if fits and pressure:
			# Build once from the last surviving bulkhead, not once for
			# each deck that the same vessel crosses.
			var step := int(signf(g.cut.n.z))
			if _state(g, i, j, k - step) == SOLID:
				_pressure_bay(g, p - g.cut.n * (float(g.pz) * 0.5), di, dj)
			return
		if fits:
			# Saddles between adjacent cells tie the cylinders into the
			# frame. Clip the long members with the surrounding plate.
			var brace := clampf(hc * 0.31, 0.16, 0.53)
			var hub := Vector3(p.x, p.y, z0 + ts)
			var right := Vector3.RIGHT * (hc * 2.88)
			var up := Vector3.UP * (hc * 2.88)
			if posmod(kk,3) == 0:
				_beam(tris, hub-right-up, hub+right-up, brace, C_STEEL)
				_beam(tris, hub-right-up, hub-right+up, brace, C_STEEL)
				# Two opposing saddle braces hug the circular shell.
				for s: float in [-1.0,1.0]:
					_beam(thin, hub + s*(right + up*0.23), hub + s*(right*0.23 + up), brace*0.72, C_FRAME)
			_box(thin, hub-right-up+Vector3.BACK*(0.5*(z1-z0)-ts),
				Vector3(brace*0.68,brace*0.68,(z1-z0)*0.5), C_STEEL, 15)
			# A narrower return vessel sits beside each pair of main
			# cylinders. Its diameter and clamp positions stay aligned
			# through every deck that the vessel spans.
			var narrow := posmod(di + 2*dj, 9) == 3
			var radius := hc * (1.81 if narrow else 2.5)
			var tc := C_TANK.lerp(C_STEEL, _h(di, dj, 0, 109) * 0.64)
			var a := Vector3(p.x,p.y,z0)
			var b := Vector3(p.x,p.y,z1)
			_cyl(tris, a, b, radius, 16, tc if not narrow else C_STEEL, false)
			if posmod(kk, 3) == 0:
				_cyl(tris, a, a+Vector3.BACK*0.35, radius+0.08*hc, 16, C_HAZARD, false)
			if narrow:
				for x: float in [-1.0,1.0]:
					var offset := Vector3.RIGHT*x*2.22*hc
					_cyl(thin, a+offset, b+offset, hc*0.23, 6, C_COPPER, false)
			# Ends exposed through a cut are hollow. Only vessels at a
			# surviving bulkhead get a diaphragm and a central coupling.
			for step: int in [-1,1]:
				if _state(g, i, j, k+step) == SOLID:
					var cap := b if step > 0 else a
					var axis := Vector3.FORWARD * step * minf(0.8, hc)
					_cyl(thin, cap, cap+axis*0.54, radius*0.97, 12, C_STEEL)
					_cyl(thin, cap+axis*0.54, cap+axis, radius*0.31, 8, tc)
			return
	if kk % 2 == 0 and _h(di, dj, kk, 103) < 0.2:
		# Cross bracing between the frames.
		_beam(thin, Vector3(p.x - hc, p.y - hc, z0 + ts), Vector3(p.x + hc, p.y + hc, z0 + ts), clampf(hc * 0.15, 0.1, 0.35), C_FRAME)


# Project from a common datum so neighbouring tiles meet despite
# starting at different depths. No extra subdivision behind the tanks.
func _liner(g: Dictionary, center: Vector3, half: float) -> void:
	var n: Vector3 = g.cut.n
	var x := Vector3.RIGHT * half
	var y := Vector3.UP * half
	center.z = g.cut.c.z
	var plate := [center - x - y, center + x - y, center + x + y, center - x + y]
	for i in 4:
		var p: Vector3 = plate[i]
		plate[i] = p - n * (_field(g.cut, p, true) + float(g.cut.depth))
	var ch := _chunk(INTERIOR)
	# The exposed tank-bay wall carries the same pressed sheet finish.
	_quad_raw(ch, plate[0], plate[1], plate[2], plate[3], n, Color(SOOT, 0.0), Color(C_INNER * 0.53, 0.0))
	if _hp(center, 185) < 0.31:
		_channel(ch, plate[0], plate[1], n, half * 0.12, half * 0.15, C_STEEL * 0.53)
		_channel(ch, plate[1], plate[3], n, half * 0.067, half * 0.10, C_FRAME * 0.54)


# Clockwise samples along two adjacent meridians, with a separate normal
# on each ring. This keeps cylindrical highlights continuous at the weld.
static func _rolled(ch: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3,
		ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	_put(ch, a, na, ca)
	_put(ch, b, nb, cb)
	_put(ch, c, nc, cc)
	_put(ch, a, na, ca)
	_put(ch, c, nc, cc)
	_put(ch, d, nd, cd)


# Turn a small profile about n. Each point gives radius, axial height,
# inclination of the normal and distance along the finished surface.
# The tear draw also carries the non-emissive hardware. Encode turn,
# profile station, alloy and part type in its existing colour stream.
const DOME := [Vector4(1, 0, 0, 0), Vector4(0.95, 0.20, 0.60, 0.21),
	Vector4(0.76, 0.38, 1.04, 0.49), Vector4(0.46, 0.51, 1.30, 0.79),
	Vector4(0.19, 0.564, 1.46, 1)]
const SOCKET := [Vector4(0.29, 0.52, 0, 0), Vector4(0.29, 0.59, 0.41, 0.31),
	Vector4(0.245, 0.625, 1.44, 0.53), Vector4(0.070, 0.625, 1.57, 1)]
const STRAP := [Vector4(1, -0.5, -0.8, 0), Vector4(1.32, -0.38, 0, 0.18),
	Vector4(1.32, 0.38, 0, 0.82), Vector4(1, 0.5, 0.8, 1)]


func _turn(center: Vector3, n: Vector3, x: Vector3, radius: float, sides: int,
		profile: Array, alloy: float, kind: float) -> void:
	var ch: Array = result.tear
	var y := n.cross(x)
	var prev := x
	for s in range(1, sides + 1):
		var u := float(s) / sides
		var radial := x * cos(u * TAU) + y * sin(u * TAU)
		var a := Vector3.ZERO
		var d := Vector3.ZERO
		var na := Vector3.ZERO
		var nd := Vector3.ZERO
		var ca := Color.BLACK
		var cd := Color.BLACK
		for p: Vector4 in profile:
			var offset := center + n * (radius * p.y)
			var b := offset + prev * (radius * p.x)
			var c := offset + radial * (radius * p.x)
			var nb := prev * cos(p.z) + n * sin(p.z)
			var nc := radial * cos(p.z) + n * sin(p.z)
			var cb := Color(u - 1.0 / sides, p.w, alloy, kind)
			var cc := Color(u, p.w, alloy, kind)
			if p.w > 0.0:
				_rolled(ch, a, b, c, d, na, nb, nc, nd, ca, cb, cc, cd)
			a = b
			d = c
			na = nb
			nd = nc
			ca = cb
			cd = cc
		prev = radial


func _head(crown: Vector3, n: Vector3, x: Vector3, radius: float, depth: float,
		sides: int, alloy: float) -> void:
	var y := n.cross(x)
	var ch := _chunk(INTERIOR)
	var seat := crown + n * radius * 0.61
	var end := seat + n * radius * (0.17 + 0.22 * alloy)
	var dir := (x + y * 0.55 - n * (0.19 + 0.54 * alloy)).normalized()
	var length := 0.24 + alloy * 0.53 + _hp(crown, 180) * 0.61
	# Keep the barrel in the shadow-casting interior draw. Run the
	# jacket back to the saddle, leaving the heel exposed.
	var back := -0.96 * depth / radius
	var jacket := [Vector4(0.99, back, -0.8, 0), Vector4(1.014, back + 0.04, 0, 0.05),
		Vector4(1.014, -0.19, 0, 0.76), Vector4(1.049, -0.16, -0.34, 0.79),
		Vector4(1.049, -0.026, 0.24, 0.97), Vector4(1, 0, 1.12, 1)]
	_turn(crown, n, x, radius, sides, jacket, alloy, JACKET)
	_turn(crown, n, x, radius, sides, DOME, alloy, HEAD)
	_turn(crown, n, x, radius, 12, SOCKET, alloy, CLAMP)
	# A thin strip torn from the retaining hoop. Register both ends
	# on actual profile vertices and pull the loose side off the shell.
	var station := int(_hp(crown, 217) * sides)
	if station % 3 != 0:
		var side_a := x.rotated(n, TAU * station / sides)
		var side_b := x.rotated(n, TAU * (station + 1) / sides)
		var root := crown - n * (radius * 0.026)
		var a := root + side_a * (radius * 1.049)
		var b := root + side_b * (radius * 1.049)
		var sheet := [a, b, (side_a + side_b).normalized(), n]
		_peel(ch, ch, result.tear, sheet, a.lerp(b, 0.5), C_SHAFT, radius * 0.39, alloy * 0.62, 0.23)
	if alloy < 0.38:
		# Recessed plug where the entire delivery line has gone.
		_turn(seat, n, x, radius * 0.147, 8, STRAP, alloy, CLAMP)
		_channel(ch, seat - y * radius * 0.14, seat + y * radius * 0.14, n, radius * 0.072, radius * 0.13, C_COPPER)
	else:
		_pipe(ch, seat, end, end + dir * radius * length, radius * 0.091, C_STEEL if alloy < 0.74 else C_COPPER)
	if alloy > 0.47:
		var boss := crown - y * radius * 0.57 + n * radius * 0.42
		var turn := boss + n * radius * 0.24
		_pipe(ch, boss, turn, turn - y * radius * 0.63 - n * radius * 0.41, radius * 0.041, C_COPPER)
	# Paired side rails transmit the hoop loads back to the saddle. A
	# broken side stays secured at the heel and bends out of the bay.
	for sign_side: float in [-1.0, 1.0]:
		var side := x * sign_side
		var heel := crown - n * depth * 0.91 + side * radius
		var toe := crown - n * radius * 0.084 + side * radius * 1.018
		var w := radius * 0.058
		var lift := maxf(0.0, alloy - 0.52) * radius if sign_side < 0.0 else 0.0
		_channel(ch, heel, toe, side, w, w * 1.67, C_STEEL, lift)
		var latch := toe + side * (w * 1.5 + lift)
		_channel(ch, latch - y * w * 1.85, latch + y * w * 1.85, side, w, w, C_COPPER if alloy > 0.63 else C_SHAFT)
		_channel(ch, heel + side * w, heel + n * depth * 0.33 + side * w, side, w * 1.57, w * 1.37, C_FRAME)


# A pressure vessel runs the full length of the exposed bay. A surviving
# one has a dished head and retaining hoop. An opened one has a dark liner,
# metal pulled out into a lip and whole segments peeled off on one side.
func _pressure_bay(g: Dictionary, base: Vector3, i: int, j: int) -> void:
	var n: Vector3 = g.cut.n
	var r := float(g.cs) * 1.34
	var h := _h(i, j, 0, 172)
	var phi := TAU * _h(i, j, 0, 173)
	var x := Vector3(cos(phi), sin(phi), 0)
	var y := n.cross(x)
	var ch := _chunk(INTERIOR)
	var depth := clampf(-_S(g.si, base, true), r * 0.7, r * 3.6)
	var crown := base + n * (depth * (0.49 + 0.54 * _h(i, j, 0, 174)))
	var radius := r * (0.54 + 0.43 * _h(i, j, 0, 175))
	var shade := C_TANK.lerp(C_STEEL, _h(i, j, 0, 176))
	var intact := h > 0.79
	var ring := C_COPPER if _h(i, j, 0, 179) > 0.58 else C_SHAFT
	var foot := base - n * (r * 0.79)
	# Some bays have lost the whole pressure shell. Leave the restraints
	# and a bent supply manifold anchored in the rear of the bay.
	var dx := Vector3.RIGHT * r
	var dy := Vector3.UP * r
	if h < 0.31 or h > 0.82:
		# A gusset ties both braces into the rail. Breaks in adjacent
		# bays leave this bracket visible through the empty saddle.
		var corner := base - dx - dy
		var face := corner + n * r * 0.216
		_channel(ch, corner, base + dx + dy, n, r * 0.076, r * 0.13, C_STEEL)
		_channel(ch, corner, base - dx + dy, n, r * 0.058, r * 0.21, C_FRAME)
		_channel(ch, corner, base + dx - dy, n, r * 0.062, r * 0.21, C_STEEL)
		var toe := face + dx * 0.51
		var heel := face + dy * 0.51
		_tri_put(ch, face, toe, heel, n, C_INNER, C_SHAFT, C_SHAFT)
		_channel(ch, toe, heel, n, r * 0.042, r * 0.052, C_CABIN)
		for tip: Vector3 in [toe, heel]:
			_channel(ch, tip - dy * 0.079, tip + dy * 0.079, n, r * 0.049, r * 0.076, C_STEEL)
	if h < 0.22 or radius < r * 0.69:
		var root := base + x * r * (0.88 if h >= 0.22 else 0.52)
		var bend := root + n * depth * 0.74
		var tip := bend + (n * 0.73 - x * 1.24 + y * 0.79) * r
		for lane in 2:
			var offset := y * r * (0.16 if lane == 0 else -0.16)
			_pipe(ch, root + offset, bend + offset, tip + offset, r * (0.15 if lane == 0 else 0.089), ring if lane == 0 else C_STEEL)
		if h < 0.22:
			return
	var detail := _vessels_left > 0
	var sides := (20 if intact else 16) if detail else 12
	if detail:
		_vessels_left -= 1
	if intact:
		var alloy := _h(i, j, 0, 183)
		if detail:
			_head(crown, n, x, radius, crown.distance_to(foot), sides, alloy)
		else:
			# Keep the stained jacket beyond the fitting budget. Use
			# two spans instead of the rolled edges and takeoff.
			var back := -0.96 * crown.distance_to(foot) / radius
			var jacket := [Vector4(0.99, back, 0, 0), Vector4(1.023, back + 0.07, 0, 0.09), Vector4(1, 0, 0, 1)]
			_turn(crown, n, x, radius, sides, jacket, alloy, JACKET)
			_turn(crown, n, x, radius, sides, DOME, alloy, HEAD)
	var mouth := 0 if intact else 1 + int(_h(i, j, 0, 181) * sides * 0.61)
	var previous := Vector3.ZERO
	var edge := Vector3.ZERO
	var crease := Vector3.ZERO
	var collar := foot.lerp(crown, 0.49)
	for s in range(mouth, sides + 1):
		var idx := s % sides
		var theta := float(s) * TAU / sides
		var radial := x * cos(theta) + y * sin(theta)
		var lip := crown + radial * radius
		var joint := collar + radial * radius
		if not intact:
			var crush := _h(i, j, idx, 178) - 0.5
			var pinch := 0.15 * sin(3.0 * theta + phi)
			lip += (n * (crush * 0.89 + sin(theta) * 0.37) + radial * (crush * 0.52 + pinch) - x * 0.31) * radius
			joint += (n * pinch + radial * crush * 0.23) * radius
		if s > mouth:
			var a := foot + previous * radius
			var b := foot + radial * radius
			if intact:
				_rolled(ch, a, edge, lip, b, previous, previous, radial, radial,
					shade * 0.11, shade * 0.76, shade * 0.76, shade * 0.11)
				_tri_put(ch, edge, lip, crown, n, SOOT, SOOT, SOOT)
			else:
				var fn := (previous + radial).normalized()
				var wall := shade * (0.28 + 0.29 * _hp(joint, 190))
				_rolled(ch, a, crease, joint, b, previous, previous, radial, radial,
					shade * 0.13, wall, wall, shade * 0.13)
				var tilt := (lip - edge).cross(edge - crease).normalized()
				_quad_raw(ch, crease, edge, lip, joint, tilt, wall, shade * (0.12 + 0.63 * h))
				var p := edge - previous * radius * 0.079
				var q := lip - radial * radius * 0.079
				var c := crease - previous * radius * 0.071
				var d := joint - radial * radius * 0.071
				# The tank's clamping band follows the crushed collar. The
				# longitudinal ribs twist off it and pull up at the open end.
				_channel(ch, crease, joint, fn, radius * 0.064, radius * 0.042, ring)
				if detail and idx % 2 == 0:
					_channel(ch, crease, edge, previous, radius * 0.036, radius * 0.049, C_FRAME,
						radius * (0.03 + 0.12 * _hp(edge, 207)))
				_quad_raw(ch, a, c, d, b, -fn, SOOT, C_INNER * 0.47)
				var heat := Color(0.25 + 0.81 * _hp(lip, 191), 0.18, 0.04)
				var inside := Color(heat.r, 0.87, 1.0, LINING)
				_quad_raw(result.tear, c, p, q, d, -tilt, Color(0.0, 0.0, 0.13, LINING), inside)
				_quad_raw(result.tear, p, edge, lip, q, n, Color(0.76 * h, 0.52, 0.9), heat)
				if s == mouth + 1 or s == sides:
					var left := s == mouth + 1
					var free := crease if left else joint
					var bent := edge if left else lip
					var out := fn.cross(n) if left else n.cross(fn)
					# Return the shell into the lining along both sides of the split.
					var back := c if left else d
					var tip := p if left else q
					_tri_put(ch, a if left else b, free, back, out, SOOT, wall, C_INNER)
					_quad_raw(ch, free, bent, tip, back, out, wall, C_INNER)
					var strip := [free, bent, fn, out]
					_peel(ch, ch, result.tear, strip, free.lerp(bent, 0.5), shade, radius * 0.64, h, heat.r)
				elif detail and _hp(edge, 193) > 0.68:
					_peel(ch, ch, result.tear, [edge, lip, fn, n], edge.lerp(lip, 0.5), ring, radius * 0.28, h, heat.r)
		previous = radial
		edge = lip
		crease = joint


# Sweep a mitered elbow. The inner return at the free end is deliberately
# recessed so the mouth stays dark at a grazing angle.
func _pipe(ch: Array, a: Vector3, b: Vector3, c: Vector3, radius: float, col: Color) -> void:
	var start := a.direction_to(b)
	var end := b.direction_to(c)
	var axis := start.cross(end).normalized()
	if axis == Vector3.ZERO:
		return
	var middle := (start + end).normalized()
	var x := axis * radius
	var radial := [start.cross(x), middle.cross(x) / maxf(middle.dot(start), 0.5), end.cross(x)]
	var sides := 8 if radius > 0.12 else 6
	var reach := b.distance_to(c)
	if _clamps_left > 0 and reach > 4.1 * radius:
		# Seat the split coupling some distance from the free end.
		var at := c - end * minf(0.49 * reach, radius * (1.8 + 2.3 * _hp(b, 196)))
		_turn(at, end, axis, radius, sides, STRAP, _hp(c, 192), CLAMP)
		_clamps_left -= 1
	var ra := x
	var rb := x
	# The torn end flattens across one diameter and splits on a rake.
	# Share the mouth ring with the bore and close its last vertex
	# exactly on the first, even at a jagged split.
	var crush := 0.12 + 0.56 * _hp(c, 195)
	var shear := minf(reach * 0.21, radius * 0.89)
	var alloy := (0.82 if col == C_COPPER else 0.23) + _hp(c, 199) * 0.16
	var tear: Array = result.tear
	var rc := x * (1.0 - crush)
	var down := axis
	var offset := end * shear * _hp(c, 213)
	var heat := Color(0.14 + 0.73 * _hp(c, 194), 0.34, 0.08)
	for side in range(1, sides + 1):
		var u := float(side) / sides
		var angle := TAU * float(side % sides) / sides
		var ca := cos(angle)
		var sa := sin(angle)
		var qa: Vector3 = x * ca + radial[0] * sa
		var qb: Vector3 = x * ca + radial[1] * sa
		var qc: Vector3 = x * (ca * (1.0 - crush)) + radial[2] * sa
		var next := end * shear * (ca * 0.58 + _hp(c, 213 + side % sides) - 0.58)
		var up := ra / radius
		var un := qa / radius
		var dn: Vector3 = (x * ca + radial[2] * sa) / radius
		_rolled(ch, a + ra, b + rb, b + qb, a + qa, up, up, un, un,
			col * 0.15, col * 0.74, col * 0.74, col * 0.15)
		var left := c + offset
		var right := c + next
		var prev := u - 1.0 / sides
		_rolled(tear, b + rb, left + rc, right + qc, b + qb, down, down, dn, dn,
			Color(prev, 0, alloy, PIPE), Color(prev, 1, alloy, PIPE), Color(u, 1, alloy, PIPE), Color(u, 0, alloy, PIPE))
		var p := left + rc * 0.72
		var q := right + qc * 0.72
		_quad_raw(tear, p, left + rc, right + qc, q, end, Color(0.1, 0.65, 0.91), heat)
		# Keep the drawn bore in the shadow-casting mesh.
		_quad_raw(ch, b + rb * 0.72, p, q, b + qb * 0.72, -(rc + qc).normalized(), SOOT, C_INNER * 0.42)
		_tri_put(ch, b + rb * 0.72, b + qb * 0.72, b, middle, SOOT, SOOT, SOOT)
		ra = qa
		rb = qb
		rc = qc
		down = dn
		offset = next


# --- Machinery ----------------------------------------------------------------

## Reactors, drives, magazines and keel guns the tears of section `si` cut
## through, and the crash couches near them.
func _machinery(si: int, open_x := INF) -> void:
	var tris: Array = []
	var glow: Array = []
	var near := func(b: AABB) -> bool:
		for cut: Dictionary in _cuts[si]:
			if (cut.box as AABB).intersects(b):
				return true
		return false
	for m: Array in _mods[si]:
		var bx: AABB = m[0]
		var t: String = m[2]
		if not t in MACH_TYPES or not near.call(bx):
			continue
		var c := bx.get_center()
		var sz := bx.size
		var rr := minf(sz.x, sz.y) * 0.5
		var hz := sz.z * 0.5
		match t:
			"reactor":
				var r := rr * 0.8
				_cyl(tris, c - Vector3(0, 0, hz * 0.85), c + Vector3(0, 0, hz * 0.85), r, 20, C_STEEL)
				for i in 12:
					var radial := Vector3(cos(i * TAU / 12), sin(i * TAU / 12), 0)
					var p := c + radial * r * 1.15
					_cyl(tris, p - Vector3.BACK * hz * 0.77, p + Vector3.BACK * hz * 0.77, r * 0.042, 6, C_FRAME)
				for f: float in [-0.6, -0.2, 0.2, 0.6]:
					var zc := c.z + f * hz
					_cyl(tris, Vector3(c.x, c.y, zc - sz.z * 0.04), Vector3(c.x, c.y, zc + sz.z * 0.04), r * 1.12, 20, C_COPPER)
				for f: float in [-0.4, 0.4]:
					var zc := c.z + f * hz
					_cyl(glow, Vector3(c.x, c.y, zc - sz.z * 0.012), Vector3(c.x, c.y, zc + sz.z * 0.012), r * 1.02, 20, L_CORE, false)
				for e: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
					var a := Vector3(c.x + e.x * r * 0.7, c.y + e.y * r * 0.7, c.z)
					_beam(tris, a, Vector3(c.x + e.x * sz.x * 0.48, c.y + e.y * sz.y * 0.48, c.z), rr * 0.12, C_FRAME)
			"drive":
				var r := rr * 0.84
				_cyl(tris, c - Vector3(0, 0, hz * 0.9), c + Vector3(0, 0, hz * 0.9), r, 20, C_STEEL * 0.8)
				for f: float in [-0.5, 0.0, 0.5]:
					var zc := c.z + f * hz
					_cyl(tris, Vector3(c.x, c.y, zc - sz.z * 0.03), Vector3(c.x, c.y, zc + sz.z * 0.03), r * 1.1, 20, C_FRAME)
				for e: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
					var a := Vector3(c.x + e.x * sz.x * 0.4, c.y + e.y * sz.y * 0.4, c.z)
					_cyl(tris, a - Vector3(0, 0, hz), a + Vector3(0, 0, hz), rr * 0.08, 8, C_PIPES[0 if e.x > 0 else 1], false)
			"magazine":
				var sp := clampf(minf(sz.x, sz.y) / 3.0, 1.0, 2.4)
				var tr := sp * 0.33
				var tl := clampf(sp * 4.5, 4.0, 10.0)
				var nxr := maxi(1, int(sz.x / sp))
				var nyr := maxi(1, int(sz.y / sp))
				for ix in nxr:
					for iy in nyr:
						var x := bx.position.x + (float(ix) + 0.5) * sz.x / float(nxr)
						var y := bx.position.y + (float(iy) + 0.5) * sz.y / float(nyr)
						var z := bx.position.z + 0.3
						while z + tl <= bx.end.z:
							var tb := AABB(Vector3(x - tr, y - tr, z), Vector3(tr * 2.0, tr * 2.0, tl))
							if near.call(tb):
								_cyl(tris, Vector3(x, y, z + tl * 0.18), Vector3(x, y, z + tl), tr, 8, C_TORP)
								_cyl(tris, Vector3(x, y, z), Vector3(x, y, z + tl * 0.18), tr * 0.75, 8, C_TORP_BAND)
							z += tl + 0.6
					# Omit partitions on the open side of a clean inspection cut.
					var divider := bx.position.x + (float(ix) + 1.0) * sz.x / float(nxr)
					if divider < open_x:
						_box(tris, Vector3(divider, c.y, c.z), Vector3(0.06, sz.y * 0.5, hz), C_FRAME, 3)
			"railgun":
				# Keel gun: the rails and the coils along them.
				var w := sz.x
				for sx: float in [-1.0, 1.0]:
					_box(tris, c + Vector3(sx * w * 0.2, 0, 0), Vector3(w * 0.06, sz.y * 0.28, hz), C_STEEL * 1.3)
				var z := bx.position.z + 1.0
				while z < bx.end.z:
					var rb := AABB(Vector3(c.x - rr, c.y - rr, z - 0.2), Vector3(rr * 2.0, rr * 2.0, 0.4))
					if near.call(rb):
						_cyl(tris, Vector3(c.x, c.y, z - 0.15), Vector3(c.x, c.y, z + 0.15), rr * 0.92, 12, C_COPPER)
					z += 2.5
	for k in _def.crew.size():
		if _lay.crew_section[k] != si:
			continue
		var cp: Vector3 = _def.crew[k].pos
		if not near.call(AABB(cp - Vector3.ONE, Vector3.ONE * 2.0)):
			continue
		# Crash couch, lying back toward the drive.
		_box(tris, cp + Vector3(0, 0, 0.35), Vector3(0.38, 0.95, 0.12), C_FRAME)
		_box(tris, cp + Vector3(0, 0, 0.18), Vector3(0.34, 0.9, 0.08), C_COUCH)
		_box(tris, cp + Vector3(0, 0.85, 0.05), Vector3(0.3, 0.12, 0.2), C_COUCH)
		for side: float in [-1.0, 1.0]:
			_beam(tris, cp + Vector3(0.3 * side, 0.69, 0.08), cp + Vector3(0.09 * side, -0.16, 0.04), 0.065, C_HAZARD)
			_box(tris, cp + Vector3(0.38 * side, 0, -0.04), Vector3(0.065, 0.39, 0.12), C_SHAFT)
		_box(tris, cp + Vector3(0.0, -0.35, -0.55), Vector3(0.36, 0.16, 0.045), C_SHAFT)
		_box(glow, cp + Vector3(0.0, -0.35, -0.49), Vector3(0.31, 0.125, 0.02), L_SCREEN)
		_beam(tris, cp + Vector3(0.35, -0.35, 0.12), cp + Vector3(0.35, -0.35, -0.55), 0.06, C_FRAME)
	_emit_later(si, tris, INTERIOR)
	_emit_later(si, glow, GLOW)


# --- Wreckage -----------------------------------------------------------------

# An I section tears unevenly. The flanges stay in the plane of the bend
# but can project beyond the fractured web by different amounts.
static func _girder(tris: Array, hot: Array, a: Vector3, b: Vector3, w: float,
		across: Vector3, last: bool) -> void:
	var z := a.direction_to(b)
	var frame := Basis(across, z.cross(across), z)
	var h := a.distance_to(b) * 0.5
	var mid := (a + b) * 0.5
	_box(tris, mid, Vector3(w * 0.09, w * 0.52, h), C_FRAME * 0.78, 51, frame)
	for side: float in [-1.0, 1.0]:
		var off := frame.y * (w * 0.52 * side)
		var delta := w * (0.56 * _hp(b + off, 45) - 0.21) if last else w * 0.04
		var depth := maxf(0.02, h + delta)
		_box(tris, mid + off + z * (depth - h), Vector3(w * 0.46, w * 0.105, depth), C_STEEL, 31, frame)
		if last:
			_box(hot, a + off + z * depth * 2.0, Vector3(w * 0.46, w * 0.105, w * 0.04), C_STEEL, 47, frame)


## Girders, pipes and cable runs torn off with ragged ends, sticking out of
## the break. Their ends glow with the plating's edge.
func _stubs(si: int, cut: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(cut.seed) + 17
	var cs: float = cut.cell
	var hu: float = cut.hu
	var hv: float = cut.hv
	var want := clampi(int(hu * hv * 4.0 / (cs * cs) * 0.06), 6, 36)
	if bool(cut.get("local_bite", false)) and _cuts[si].size() >= 4:
		want = mini(want, maxi(3, int(36.0 / sqrt(float(_cuts[si].size())))))
	var tris: Array = []
	var hot: Array = []
	var n: Vector3 = cut.n
	var u: Vector3 = cut.u
	var v: Vector3 = cut.v
	var made := 0
	for attempt in want * 4:
		if made >= want:
			break
		var p: Vector3 = (cut.c as Vector3) + u * rng.randf_range(-0.95, 0.95) * hu + v * rng.randf_range(-0.95, 0.95) * hv - n * float(cut.d0)
		for it in 4:
			p -= n * _field(cut, p)
		if absf(_field(cut, p)) > 0.3 or not _inside(si, p - n * 1.2, float(cut.t) + 0.3):
			continue
		made += 1
		var kind := rng.randf()
		var dir := (n + u * rng.randf_range(-0.25, 0.25) + v * rng.randf_range(-0.25, 0.25)).normalized()
		# Stringers project out of the inboard deck and follow its
		# setback. Using the outer plating datum can leave a whole
		# beam suspended in the gap on a diagonal rupture.
		if cut.transverse:
			p = release_point(cut, p, true)
			if not _inside(si, p - dir * 1.2, float(cut.t) + 0.3):
				continue
		var start := p - dir * rng.randf_range(2.0, 5.0)
		var pts: Array = [start, p]
		var segs := 2 if kind < 0.8 else 5
		var out_len := rng.randf_range(0.4, 1.0) * (float(cut.amp) * 0.6 + 1.0) * (1.8 if kind >= 0.8 else 1.0)
		if cut.transverse and cut.hab:
			out_len = minf(out_len, float(cut.pitch) * (1.04 + kind * 1.86))
		var bend_ax := dir.cross(u if absf(dir.dot(u)) < 0.9 else v).normalized().rotated(dir, rng.randf() * TAU)
		var bend := rng.randf_range(0.1, 0.5) * (2.2 if kind >= 0.8 else 1.0)
		var d := dir
		var q := p
		for s in segs:
			d = d.rotated(bend_ax, bend / float(segs) * (1.0 + float(s)))
			q += d * out_len / float(segs)
			pts.append(q)
		var col: Color
		var w: float
		if kind < 0.45:
			col = C_FRAME
			w = clampf(float(cut.L) * 0.012, 0.25, 0.8)
		elif kind < 0.8:
			col = C_PIPES[rng.randi() % 4]
			w = clampf(float(cut.L) * 0.01, 0.15, 0.6)
		else:
			col = C_CABLE
			w = clampf(float(cut.L) * 0.004, 0.06, 0.2)
		if kind >= 0.45 and kind < 0.8:
			_cyl(tris, start, p, w * 0.5, 8, col * 0.43, false)
			_pipe(_chunk(INTERIOR), p, pts[2], pts[3], w * 0.5, col)
			continue
		for s in range(pts.size() - 1):
			var a: Vector3 = pts[s]
			var b: Vector3 = pts[s + 1]
			var last := s == pts.size() - 2
			if kind < 0.45:
				_girder(tris, hot, a, b, w, bend_ax, last)
			else:
				_cyl(tris, a, b, w * 0.5, 5, col, false)
				if last:
					for strand in 3:
						var fan := bend_ax.rotated(d, TAU * strand / 3.0)
						var tip := b + (d + fan * 0.31) * w * (1.6 + 3.0 * _hp(b, 52 + strand))
						_beam(tris, b + fan * w * 0.28, tip, w * 0.18, C_PIPES[strand])
						_beam(hot, tip, tip + d * w * 0.68, w * 0.14, col)
	var ch := _chunk(INTERIOR)
	var ao: float = _ao[si]
	var pk_cuts_st: Array = _cuts_packed.get(si, [])
	if not tris.is_empty() and not pk_cuts_st.is_empty() and _has_native_shade_verts():
		var nt := tris.size()
		var sv := PackedVector3Array(); sv.resize(nt * 3)
		var sn := PackedVector3Array(); sn.resize(nt * 3)
		var sc := PackedColorArray(); sc.resize(nt * 3)
		for ti in nt:
			var t: Array = tris[ti]
			var o := ti * 3
			sv[o] = t[0]; sv[o + 1] = t[1]; sv[o + 2] = t[2]
			sn[o] = t[3]; sn[o + 1] = t[4]; sn[o + 2] = t[5]
			sc[o] = t[6]; sc[o + 1] = t[7]; sc[o + 2] = t[8]
		var shaded: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"shade_verts",
			sv, sc, pk_cuts_st[0], pk_cuts_st[1], ao, -0.8)
		if shaded is PackedColorArray and (shaded as PackedColorArray).size() == sv.size():
			var cv: PackedVector3Array = ch[0]; cv.append_array(sv); ch[0] = cv
			var cn: PackedVector3Array = ch[1]; cn.append_array(sn); ch[1] = cn
			var cc: PackedColorArray = ch[2]; cc.append_array(shaded); ch[2] = cc
		else:
			for t: Array in tris:
				for k in 3:
					_put(ch, t[k], t[3 + k], _shade(t[6 + k], minf(_S(si, t[k], true), -0.8), ao))
	else:
		for t: Array in tris:
			for k in 3:
				_put(ch, t[k], t[3 + k], _shade(t[6 + k], minf(_S(si, t[k], true), -0.8), ao))
	var tear: Array = result.tear
	for t: Array in hot:
		for k in 3:
			_put(tear, t[k], t[3 + k], Color(0.23 + 0.56 * _hp(t[k], 107), 0.3, 0))


# --- Local Chunk Backing & Complementary Detached Chunk Extraction ------------

## Recessed dark bulkhead and cross-ribs behind a local chunk wound, so thin
## hulls (e.g. blade waists) or shallow bites still expose structural framing
## even when no full interior deck cell fits inside the thickness.
## Fast zero-subdivision inner bulkhead liners for Stage-1/provisional wounds so
## openings never read as empty holes into space while Stage-2 finishes.
## Clamps corners strictly inside the detached chunk AABB to avoid protrusions.
func _emit_skin_only_backings() -> void:
	var ch: Array = []
	var dark := C_BULK * 0.42
	var dark_back := dark * 0.6
	for si: int in _cuts:
		for cut: Dictionary in _cuts[si]:
			var ck := int(cut.get("chunk_kind", 2))
			if not cut.get("local_bite", false) or ck == ShipBuilder.CHUNK_APPLIQUE or ck == ShipBuilder.CHUNK_STRUCTURE:
				continue
			var ab: AABB = cut.get("chunk_aabb", AABB())
			if not ab.has_volume():
				continue
			var safe_ab := ab.grow(-0.08) if (ab.size.x > 0.25 and ab.size.y > 0.25 and ab.size.z > 0.25) else ab
			var c: Vector3 = cut.c
			var n: Vector3 = cut.n
			var u: Vector3 = cut.u
			var v: Vector3 = cut.v
			var hu: float = float(cut.hu) * 0.72
			var hv: float = float(cut.hv) * 0.72
			var setback := minf(float(cut.d0) + float(cut.amp) * 0.25, float(cut.depth) * 0.55)
			var center := (c - n * setback).clamp(safe_ab.position, safe_ab.end)
			var p0 := (center - u * hu - v * hv).clamp(safe_ab.position, safe_ab.end)
			var p1 := (center + u * hu - v * hv).clamp(safe_ab.position, safe_ab.end)
			var p2 := (center + u * hu + v * hv).clamp(safe_ab.position, safe_ab.end)
			var p3 := (center - u * hu + v * hv).clamp(safe_ab.position, safe_ab.end)
			if p0.distance_squared_to(p2) < 0.04 or p1.distance_squared_to(p3) < 0.04:
				continue
			if ch.is_empty():
				ch = _chunk(INTERIOR)
			_quad_raw(ch, p0, p1, p2, p3, n, dark, dark)
			_quad_raw(ch, p0, p3, p2, p1, -n, dark_back, dark_back)


## True when `cut`'s own local volume has real furnished deck/bulkhead closure
## (OPEN cells backed by SOLID cells or habitable deck cells inside `cut.box`).
func _has_backed_interior(si: int, cut: Dictionary) -> bool:
	var grids: Array = _sec_grids.get(si, [])
	if grids.is_empty():
		return _local_open.get(int(cut.seed), false)
	var cbox: AABB = cut.box
	var backed := 0
	var hab_open := 0
	for g: Dictionary in grids:
		var nx: int = g.nx
		var ny: int = g.ny
		var nz: int = g.nz
		var cs: float = g.cs
		var pz: float = g.pz
		var ax: Vector2 = g.ax
		var i0 := clampi(floori((cbox.position.x - ax.x) / cs) - int(g.i0), 0, nx - 1)
		var i1 := clampi(ceili((cbox.end.x - ax.x) / cs) - int(g.i0), 0, nx - 1)
		var j0 := clampi(floori((cbox.position.y - ax.y) / cs) - int(g.j0), 0, ny - 1)
		var j1 := clampi(ceili((cbox.end.y - ax.y) / cs) - int(g.j0), 0, ny - 1)
		var k0 := clampi(floori(cbox.position.z / pz) - int(g.k0), 0, nz - 1)
		var k1 := clampi(ceili(cbox.end.z / pz) - int(g.k0), 0, nz - 1)
		var st: PackedByteArray = g.st
		var hab: bool = bool(g.hab)
		for k in range(k0, k1 + 1):
			var koff := k * ny
			for j in range(j0, j1 + 1):
				var roff := (koff + j) * nx
				for i in range(i0, i1 + 1):
					if st[roff + i] != OPEN:
						continue
					if hab:
						hab_open += 1
					if (i > 0 and st[roff + i - 1] == SOLID) \
							or (i + 1 < nx and st[roff + i + 1] == SOLID) \
							or (j > 0 and st[roff + i - nx] == SOLID) \
							or (j + 1 < ny and st[roff + i + nx] == SOLID) \
							or (k > 0 and st[roff + i - nx * ny] == SOLID) \
							or (k + 1 < nz and st[roff + i + nx * ny] == SOLID):
						backed += 1
						if backed >= 2:
							return true
	return hab_open >= 4


func _local_backing(si: int, cut: Dictionary) -> void:
	var ck := int(cut.get("chunk_kind", 2))
	if ck == ShipBuilder.CHUNK_APPLIQUE or ck == ShipBuilder.CHUNK_STRUCTURE:
		return
	var c: Vector3 = cut.c
	var n: Vector3 = cut.n
	var u: Vector3 = cut.u
	var v: Vector3 = cut.v
	var hu0: float = float(cut.hu) * 1.02
	var hv0: float = float(cut.hv) * 1.02
	var depth: float = float(cut.depth)
	var has_int := _has_backed_interior(si, cut)
	# When furnished 3D decks/rooms exist, place a recessed dark pressure-hull
	# backplate BEHIND the open cavity (at ~0.85-1.10 * depth) so decks/walls
	# remain 100% visible in front while sealing any line-of-sight gaps to empty
	# space. When no interior cells fit, emit a closer ribbed structural plate.
	var fracs: Array = [1.05, 0.88, 0.72, 0.54] if has_int else [0.72, 0.54, 0.36, 0.20]
	var center := Vector3.ZERO
	var found := false
	for frac: float in fracs:
		var setback: float = (float(cut.d0) + depth * frac) if has_int else minf(float(cut.d0) + float(cut.amp) * 0.28, depth * frac)
		var cand := c - n * setback
		if _inside(si, cand, 0.06):
			center = cand
			found = true
			break
	if not found:
		return
	# Trim half-extents against analytic hull solids (including rib thickness margin)
	# and require verified containment so backing never protrudes past curved/thin hulls.
	var rib_w := clampf(float(cut.t) * 0.42, 0.08, 0.34)
	var margin := 0.08 if has_int else (0.08 + rib_w)
	var hu := hu0
	var hv := hv0
	var fit_ok := false
	for _shrink in 6:
		if _inside(si, center - u * hu - v * hv, margin) \
				and _inside(si, center + u * hu - v * hv, margin) \
				and _inside(si, center + u * hu + v * hv, margin) \
				and _inside(si, center - u * hu + v * hv, margin) \
				and _inside(si, center - u * hu, margin) \
				and _inside(si, center + u * hu, margin) \
				and _inside(si, center - v * hv, margin) \
				and _inside(si, center + v * hv, margin):
			fit_ok = true
			break
		hu *= 0.82
		hv *= 0.82
	if not fit_ok:
		return
	var tris: Array = []
	var dark := C_BULK * (0.44 if has_int else 0.58)
	var p0 := center - u * hu - v * hv
	var p1 := center + u * hu - v * hv
	var p2 := center + u * hu + v * hv
	var p3 := center - u * hu + v * hv
	_quad(tris, p0, p1, p2, p3, n, dark)
	if not has_int:
		var rib_col := C_FRAME * 0.72
		for k: float in [-0.55, 0.0, 0.55]:
			var ra: Vector3 = center - u * hu * 0.92 + v * (hv * k)
			var rb: Vector3 = center + u * hu * 0.92 + v * (hv * k)
			_beam(tris, ra, rb, rib_w, rib_col)
		for k: float in [-0.5, 0.5]:
			var ra: Vector3 = center + u * (hu * k) - v * hv * 0.92
			var rb: Vector3 = center + u * (hu * k) + v * hv * 0.92
			_beam(tris, ra, rb, rib_w * 0.85, C_STEEL * 0.78)
	var back_emax := maxf(float(_emax[si]), maxf(hu, hv) * 0.45)
	_emit_later(si, tris, INTERIOR, 0.0, true, back_emax)


## Evaluates whether point `p` was already removed by an earlier chunk wound.
static func _excluded(p: Vector3, exclude_cuts: Array) -> bool:
	for ec: Dictionary in exclude_cuts:
		if (ec.box as AABB).has_point(p) and _field(ec, p) >= 0.0:
			return true
	return false


## Slices triangle `t` against `cut`, collecting the REMOVED side (S >= 0) into
## `removed` and the exact shared fracture boundary into `segs` (pointing inward
## toward the retained side so extruded rims face outward on the detached piece).
static func _cut_tri_removed(cut: Dictionary, t: Array, emax: float,
		removed: Array, segs: Array, exclude_cuts: Array) -> void:
	var lip := 1.65
	var max_depth_iters := 4096
	var iters := 0
	var is_local: bool = cut.get("local_bite", false)
	var box: AABB = cut.box
	var emax2 := emax * emax
	var core_amp := maxf(float(cut.amp) * 1.15, 0.35)
	var min_r := minf(float(cut.hu), float(cut.hv))
	var ch_lim2 := (min_r * 0.25) * (min_r * 0.25)
	var big_cut := -float(cut.big) * 0.85
	var t0_a: Vector3 = t[0]; var t0_b: Vector3 = t[1]; var t0_c: Vector3 = t[2]
	var stack: Array = [[t0_a, t0_b, t0_c, t[3], t[4], t[5], t[6], t[7], t[8],
		_field_in_box(cut, t0_a), _field_in_box(cut, t0_b), _field_in_box(cut, t0_c)]]
	var classify_lim2 := emax2 * 6.25
	while not stack.is_empty() and iters < max_depth_iters:
		iters += 1
		var x: Array = stack.pop_back()
		var a: Vector3 = x[0]
		var b: Vector3 = x[1]
		var c: Vector3 = x[2]
		var sa: float = x[9]
		var sb: float = x[10]
		var sc: float = x[11]
		var lab := a.distance_squared_to(b)
		var lbc := b.distance_squared_to(c)
		var lca := c.distance_squared_to(a)
		var l2 := maxf(lab, maxf(lbc, lca))
		var cls := 0
		if l2 > classify_lim2:
			var tri_bb := AABB(a, Vector3.ZERO).expand(b).expand(c)
			cls = _tri_classify_cut(cut, a, b, c, tri_bb)
			if cls < 0:
				continue
			if cls > 0 and is_local:
				var excl_hit := false
				for ec: Dictionary in exclude_cuts:
					if (ec.box as AABB).intersects(tri_bb):
						excl_hit = true
						break
				if not excl_hit:
					removed.append([a, b, c, x[3], x[4], x[5], x[6], x[7], x[8], sa, sb, sc, false])
					continue
		if l2 > emax2:
			var lm := sqrt(l2) * lip
			var smax := maxf(sa, maxf(sb, sc))
			var smin := minf(sa, minf(sb, sc))
			var do_split := false
			if is_local:
				var lm_loc := lm + core_amp
				if smin > FAR * 0.5:
					do_split = smin <= core_amp and ((smax > -lm_loc) or (l2 >= ch_lim2 and smax > -lm_loc * 2.0))
				elif smax <= FAR * 0.5:
					do_split = box.intersects(AABB(a, Vector3.ZERO).expand(b).expand(c))
				else:
					do_split = smax > -lm_loc or l2 >= ch_lim2
			elif cls > 0:
				do_split = l2 > emax2 * 5.76
			elif smax <= FAR * 0.5:
				do_split = box.intersects(AABB(a, Vector3.ZERO).expand(b).expand(c))
			else:
				do_split = smax > -lm and smin < lm
			if do_split:
				var na: Vector3 = x[3]; var nb: Vector3 = x[4]; var nc: Vector3 = x[5]
				var ca: Color = x[6]; var cb: Color = x[7]; var cc: Color = x[8]
				if lab >= lbc and lab >= lca:
					var m := (a + b) * 0.5
					var nm := _mid_n(na, nb)
					var cm := ca.lerp(cb, 0.5)
					var sm := _field_in_box(cut, m)
					stack.append([a, m, c, na, nm, nc, ca, cm, cc, sa, sm, sc])
					stack.append([m, b, c, nm, nb, nc, cm, cb, cc, sm, sb, sc])
				elif lbc >= lca:
					var m := (b + c) * 0.5
					var nm := _mid_n(nb, nc)
					var cm := cb.lerp(cc, 0.5)
					var sm := _field_in_box(cut, m)
					stack.append([a, b, m, na, nb, nm, ca, cb, cm, sa, sb, sm])
					stack.append([a, m, c, na, nm, nc, ca, cm, cc, sa, sm, sc])
				else:
					var m := (c + a) * 0.5
					var nm := _mid_n(nc, na)
					var cm := cc.lerp(ca, 0.5)
					var sm := _field_in_box(cut, m)
					stack.append([a, b, m, na, nb, nm, ca, cb, cm, sa, sb, sm])
					stack.append([m, b, c, nm, nb, nc, cm, cb, cc, sm, sb, sc])
				continue
		if sa < 0.0 and sb < 0.0 and sc < 0.0:
			continue
		var mid := (a + b + c) / 3.0
		if not exclude_cuts.is_empty() and _excluded(mid, exclude_cuts):
			continue
		if sa >= 0.0 and sb >= 0.0 and sc >= 0.0:
			removed.append([a, b, c, x[3], x[4], x[5], x[6], x[7], x[8], sa, sb, sc, false])
			continue
		_clip_leaf_removed(x, [sa, sb, sc], removed, segs, cut)


static func _clip_leaf_removed(x: Array, s: Array, removed: Array, segs: Array, cut: Dictionary = {}) -> void:
	var pp: Array = []
	var nn: Array = []
	var cc: Array = []
	var ss: Array = []
	var cross: Array = []
	var cross_idx: Array[int] = []
	var inp := Vector3.ZERO
	var nin := 0
	for i in 3:
		var j := (i + 1) % 3
		var si: float = s[i]
		var sj: float = s[j]
		var pi: Vector3 = x[i]
		if si >= 0.0:
			pp.append(pi)
			nn.append(x[3 + i])
			cc.append(x[6 + i])
			ss.append(si)
		else:
			inp += pi
			nin += 1
		if (si >= 0.0) != (sj >= 0.0):
			var f := _cross_t_single(cut, pi, x[j], si, sj, false, true) if not cut.is_empty() else si / (si - sj)
			var q := pi.lerp(x[j], f)
			pp.append(q)
			nn.append(_mid_n((x[3 + i] as Vector3).lerp(x[3 + j], f), x[3 + i]))
			cc.append((x[6 + i] as Color).lerp(x[6 + j], f))
			ss.append(0.0)
			cross.append(q)
			cross_idx.append(pp.size() - 1)
	for k in range(1, pp.size() - 1):
		removed.append([pp[0], pp[k], pp[k + 1], nn[0], nn[k], nn[k + 1], cc[0], cc[k], cc[k + 1], ss[0], ss[k], ss[k + 1], true])
	if cross.size() != 2 or nin == 0:
		return
	var q0: Vector3 = cross[0]
	var q1: Vector3 = cross[1]
	var fn: Vector3 = ((x[3] as Vector3) + x[4] + x[5]).normalized()
	var e := q1 - q0
	if e.length_squared() < 1e-10:
		return
	e = e.normalized()
	# Point outward from the removed plate toward the retained hull it snapped off.
	var od := inp / float(nin) - (q0 + q1) * 0.5
	od -= e * od.dot(e)
	od -= fn * od.dot(fn)
	if od.length_squared() < 1e-10:
		return
	# Pick the EXACT emitted triangle that contains both crossing points q0 & q1
	# so a quad's rim segment always lands on the sector owning its supporting triangle!
	var rt_mid := (q0 + q1) * 0.5
	var ci0: int = cross_idx[0]
	var ci1: int = cross_idx[1]
	for k in range(1, pp.size() - 1):
		if (ci0 == 0 or ci0 == k or ci0 == k + 1) and (ci1 == 0 or ci1 == k or ci1 == k + 1):
			rt_mid = ((pp[0] as Vector3) + (pp[k] as Vector3) + (pp[k + 1] as Vector3)) / 3.0
			break
	segs.append([q0, q1, fn, od.normalized(), cc[0], rt_mid])


## Builds a solid two-sided detached 3D chunk (real livery materials + bevels,
## reversed inner lining, 3-layer glowing molten torn laminate sidewalls, and
## optional backside stiffener ribs) in ship-space coordinates.
static func _solidify_piece(livery: String, buckets: Dictionary, segs: Array,
		th: float, cut: Dictionary, add_ribs := true, close_open_edges := false,
		raw_only := false, force_all_shell := false) -> Dictionary:
	var tri_count := 0
	var sum_p := Vector3.ZERO
	var vert_count := 0
	var bb := AABB()
	var first := true
	var merged := {}
	var tear := [PackedVector3Array(), PackedVector3Array(), PackedColorArray()]
	var inner := [PackedVector3Array(), PackedVector3Array(), PackedColorArray()]
	var scorch: float = float(cut.amp) * 1.2 + 2.2
	# Track open shell boundary edges so inter-sector cuts & detached appendages get closed sidewalls.
	var edge_counts := {}
	var edge_info := {}
	var root_cand: Array = []
	var root_n: Vector3 = cut.n
	var root_c: Vector3 = cut.c
	var root_min_d := INF
	for key: String in buckets:
		var tris: Array = buckets[key]
		if tris.is_empty():
			continue
		var mb: Array = ShipBuilder._merge_bucket(livery, key)
		var bkey: String = mb[0]
		# Merge minor secondary matte/paint buckets into INTERIOR on detached
		# debris to cut GPU draw calls ~2x while preserving beveled `_hull_panel`,
		# `metal`, `_alien`, and glowing 3-layer `tear` rims at full quality.
		if bkey in ["dark", "engine", "_paint", "windows", "_nav_light"]:
			bkey = INTERIOR
		var base: Color = mb[1]
		var charred := Color(SOOT, base.a)
		var shell := key in ["hull", "hull2", "hull3", "alien", "alien2", "engine"] \
			or (force_all_shell and key not in ["glow", "lights", "windows", "glass"])
		var kv := PackedVector3Array()
		var kn := PackedVector3Array()
		var has_col := bkey in ShipBuilder.VC_BUCKETS or bkey == INTERIOR
		var kc := PackedColorArray()
		for k: Array in tris:
			tri_count += 1
			for v in 3:
				var p: Vector3 = k[v]
				var n: Vector3 = k[3 + v]
				var s: float = float(k[9 + v])
				kv.append(p)
				kn.append(n)
				if has_col:
					var m := 0.0
					if s < scorch:
						m = clampf(1.0 - s / maxf(scorch, 0.1), 0.0, 1.0) * 0.72
					kc.append(base.lerp(charred, m))
				sum_p += p
				vert_count += 1
				if first:
					bb = AABB(p, Vector3.ZERO)
					first = false
				else:
					bb = bb.expand(p)
			if shell:
				if close_open_edges:
					var fn: Vector3 = ((k[3] as Vector3) + (k[4] as Vector3) + (k[5] as Vector3)).normalized()
					var tc_mid: Vector3 = ((k[0] as Vector3) + (k[1] as Vector3) + (k[2] as Vector3)) / 3.0
					for ei in 3:
						var p0: Vector3 = k[ei]
						var p1: Vector3 = k[(ei + 1) % 3]
						var q0 := Vector3i(roundi(p0.x * 50.0), roundi(p0.y * 50.0), roundi(p0.z * 50.0))
						var q1 := Vector3i(roundi(p1.x * 50.0), roundi(p1.y * 50.0), roundi(p1.z * 50.0))
						var ek: Array = [q0, q1] if (q0.x < q1.x or (q0.x == q1.x and (q0.y < q1.y or (q0.y == q1.y and q0.z < q1.z)))) else [q1, q0]
						edge_counts[ek] = int(edge_counts.get(ek, 0)) + 1
						if int(edge_counts[ek]) == 1 and p0.distance_squared_to(p1) > 1e-6 and fn.length_squared() > 0.5:
							var e_dir := (p1 - p0).normalized()
							var out_e := ((p0 + p1) * 0.5 - tc_mid).slide(e_dir).slide(fn)
							if out_e.length_squared() > 1e-6:
								edge_info[ek] = [p0, p1, fn, out_e.normalized()]
								if force_all_shell:
									var rd := ((p0 + p1) * 0.5 - root_c).dot(root_n)
									root_min_d = minf(root_min_d, rd)
									root_cand.append([p0, p1, fn, out_e.normalized(), rd])
				# Reversed dark hull backing offset inward by local gauge `th`.
				var l0: Vector3 = (k[0] as Vector3) - (k[3] as Vector3) * th
				var l1: Vector3 = (k[1] as Vector3) - (k[4] as Vector3) * th
				var l2: Vector3 = (k[2] as Vector3) - (k[5] as Vector3) * th
				var area := (l1 - l0).cross(l2 - l0)
				if not area.is_zero_approx():
					var facet := -area.normalized()
					var lv := [l0, l1, l2]
					for v: int in [0, 2, 1]:
						var bn: Vector3 = -(k[3 + v] as Vector3)
						if bn.dot(facet) < 0.67:
							bn = facet
						var s: float = float(k[9 + v])
						var lip := maxf(0.0, 1.0 - s / maxf(th * 4.5, 0.2))
						var h := _heat(cut, k[v]) if lip > 0.0 else 0.0
						_put(tear, lv[v], bn, Color(h, lip, 0.72, LINING))
		# Preserve per-key ceramic bevel flag (`key == "hull2"`) BEFORE merging buckets!
		var need_uv := bkey in ["_hull_panel", "metal"]
		var kuv := ShipBuilder._edge_profile(kv, kn, key == "metal", key == "hull2") if need_uv else PackedVector2Array()
		if not merged.has(bkey):
			if need_uv:
				merged[bkey] = [kv, kn, kc if has_col else null, kuv]
			else:
				merged[bkey] = [kv, kn, kc if has_col else null]
		else:
			var dst: Array = merged[bkey]
			var ov: PackedVector3Array = dst[0]
			var on: PackedVector3Array = dst[1]
			ov.append_array(kv)
			on.append_array(kn)
			dst[0] = ov
			dst[1] = on
			if has_col:
				var ot: PackedColorArray = dst[2]
				ot.append_array(kc)
				dst[2] = ot
			if need_uv:
				var ou: PackedVector2Array = dst[3]
				ou.append_array(kuv)
				dst[3] = ou
	if tri_count == 0 or vert_count == 0:
		return {"empty": true, "tri_count": 0}
	var com := sum_p / float(vert_count)
	var hinge_sum := Vector3.ZERO
	var hinge_n := 0
	var rib_budget := 6 if add_ribs else 0
	var rim_edges := {}
	for sg: Array in segs:
		var p0: Vector3 = sg[0]
		var p1: Vector3 = sg[1]
		if close_open_edges:
			var q0 := Vector3i(roundi(p0.x * 50.0), roundi(p0.y * 50.0), roundi(p0.z * 50.0))
			var q1 := Vector3i(roundi(p1.x * 50.0), roundi(p1.y * 50.0), roundi(p1.z * 50.0))
			var ek: Array = [q0, q1] if (q0.x < q1.x or (q0.x == q1.x and (q0.y < q1.y or (q0.y == q1.y and q0.z < q1.z)))) else [q1, q0]
			rim_edges[ek] = true
		hinge_sum += (p0 + p1) * 0.5
		hinge_n += 1
	# Also close open inter-sector / appendage boundaries so detached chunks are solid all around.
	var all_rim_segs: Array = segs.duplicate()
	if close_open_edges:
		for ek in edge_counts:
			if int(edge_counts[ek]) == 1 and not rim_edges.has(ek) and edge_info.has(ek):
				var info: Array = edge_info[ek]
				all_rim_segs.append([info[0], info[1], info[2], info[3], Color.WHITE])
	# Watertight sub-part appendages that snap off cleanly without open boundary edges
	# still receive a molten 3-layer laminate collar along their torn attachment root!
	if all_rim_segs.is_empty() and not root_cand.is_empty():
		var root_tol := root_min_d + maxf(th * 2.5, 0.35)
		for rc: Array in root_cand:
			if float(rc[4]) <= root_tol:
				all_rim_segs.append([rc[0], rc[1], rc[2], rc[3], Color.WHITE])
				if all_rim_segs.size() >= 16:
					break
		if all_rim_segs.is_empty():
			var rc0: Array = root_cand[0]
			all_rim_segs.append([rc0[0], rc0[1], rc0[2], rc0[3], Color.WHITE])
	for sg: Array in all_rim_segs:
		var q0: Vector3 = sg[0]
		var q1: Vector3 = sg[1]
		var fn: Vector3 = sg[2]
		var od: Vector3 = sg[3]
		var h0 := _heat(cut, q0)
		var h1 := _heat(cut, q1)
		var c0 := Color(h0, _hp(q0, 9), 0.0)
		var c1 := Color(h1, _hp(q1, 9), 0.0)
		var b0 := q0 - fn * th
		var b1 := q1 - fn * th
		var inset0 := -od * th * (0.14 + c0.g * 0.28)
		var inset1 := -od * th * (0.14 + c1.g * 0.28)
		var a0 := q0 - fn * (th * 0.22) + inset0
		var a1 := q1 - fn * (th * 0.22) + inset1
		var d0 := b0 + fn * (th * 0.18) + inset0
		var d1 := b1 + fn * (th * 0.18) + inset1
		_rim(tear, q0, q1, a0, a1, (od + fn).normalized(), c0, c1, 0.0, 0.22)
		_rim(tear, a0, a1, d0, d1, od, c0, c1, 0.22, 0.82)
		_rim(tear, d0, d1, b0, b1, (od - fn).normalized(), c0, c1, 0.82, 1.0)
		if rib_budget > 0 and q0.distance_to(q1) > th * 1.4 and _hp(q0 + q1, 41) < 0.35:
			var mid_b := (b0 + b1) * 0.5
			var inward := (com - mid_b).slide(fn)
			if inward.length_squared() > 0.25:
				var end_b := mid_b + inward.normalized() * minf(inward.length() * 0.72, th * 4.5)
				_channel(inner, mid_b, end_b, -fn, th * 0.32, th * 0.55, C_STEEL)
				rib_budget -= 1
	if not (inner[0] as PackedVector3Array).is_empty():
		merged[INTERIOR] = inner
	var hinge := hinge_sum / float(hinge_n) if hinge_n > 0 else com
	if raw_only:
		return {
			"empty": false,
			"merged": merged,
			"tear_arr": tear,
			"com": com,
			"bounds": AABB(bb.position - com, bb.size),
			"hinge": hinge,
			"tri_count": tri_count,
		}
	return finalize_piece(livery, {
		"empty": false,
		"merged": merged,
		"tear_arr": tear,
		"com": com,
		"bounds": AABB(bb.position - com, bb.size),
		"hinge": hinge,
		"tri_count": tri_count,
	})


## Converts a thread-safe raw piece dict (`merged`, `tear_arr`) into live GPU
## `ArrayMesh`es on the main thread (~0.2 ms per piece).
static func finalize_piece(livery: String, raw: Dictionary) -> Dictionary:
	if raw.get("empty", true):
		return raw
	var mesh := ArrayMesh.new()
	ShipBuilder._set_surfaces(mesh, livery, raw.merged)
	var tear_mesh := ArrayMesh.new()
	var tear: Array = raw.tear_arr
	if not (tear[0] as PackedVector3Array).is_empty():
		ShipBuilder._fill_tear_mesh(tear_mesh, {"tear": tear})
	var out := raw.duplicate()
	out.erase("merged")
	out.erase("tear_arr")
	out["mesh"] = mesh
	out["tear"] = tear_mesh
	return out


## Fast native-backed solidifier taking packed `[rv, rn, rs]` per bucket and
## flat `segs_v` (`4 * Vector3` per segment: q0, q1, fn, od), avoiding nested
## GDScript per-triangle Array allocations and Dictionary edge maps.
static func _solidify_piece_packed(livery: String, buckets: Dictionary, segs_v: PackedVector3Array,
		th: float, cut: Dictionary, cut_pk: Array, add_ribs := true, close_open_edges := false,
		raw_only := false, force_all_shell := false) -> Dictionary:
	var tri_count := 0
	var sum_p := Vector3.ZERO
	var vert_count := 0
	var bb := AABB()
	var first := true
	var merged := {}
	var inner := [PackedVector3Array(), PackedVector3Array(), PackedColorArray()]
	var scorch: float = maxf(float(cut.amp) * 1.2 + 2.2, 0.1)
	var inv_scorch := 1.0 / scorch
	var shell_v := PackedVector3Array()
	var shell_n := PackedVector3Array()
	var shell_s := PackedFloat32Array()
	for key: String in buckets:
		var pack_b: Array = buckets[key]
		var kv: PackedVector3Array = pack_b[0]
		if kv.is_empty():
			continue
		var kn: PackedVector3Array = pack_b[1]
		var ks: PackedFloat32Array = pack_b[2]
		var nv := kv.size()
		tri_count += nv / 3
		vert_count += nv
		var mb: Array = ShipBuilder._merge_bucket(livery, key)
		var bkey: String = mb[0]
		if bkey in ["dark", "engine", "_paint", "windows", "_nav_light"]:
			bkey = INTERIOR
		var base: Color = mb[1]
		var charred := Color(SOOT, base.a)
		var shell := key in ["hull", "hull2", "hull3", "alien", "alien2", "engine"] \
			or (force_all_shell and key not in ["glow", "lights", "windows", "glass"])
		var has_col := bkey in ShipBuilder.VC_BUCKETS or bkey == INTERIOR
		var kc := PackedColorArray()
		if has_col:
			kc.resize(nv)
		for vi in nv:
			var p := kv[vi]
			sum_p += p
			if first:
				bb = AABB(p, Vector3.ZERO)
				first = false
			else:
				bb = bb.expand(p)
			if has_col:
				var sv := ks[vi]
				if sv < scorch:
					var m := clampf(1.0 - sv * inv_scorch, 0.0, 1.0) * 0.72
					kc[vi] = base.lerp(charred, m)
				else:
					kc[vi] = base
		if shell:
			shell_v.append_array(kv)
			shell_n.append_array(kn)
			shell_s.append_array(ks)
		var need_uv := bkey in ["_hull_panel", "metal"]
		var kuv := ShipBuilder._edge_profile(kv, kn, key == "metal", key == "hull2") if need_uv else PackedVector2Array()
		if not merged.has(bkey):
			if need_uv:
				merged[bkey] = [kv, kn, kc if has_col else null, kuv]
			else:
				merged[bkey] = [kv, kn, kc if has_col else null]
		else:
			var dst: Array = merged[bkey]
			var ov: PackedVector3Array = dst[0]; ov.append_array(kv); dst[0] = ov
			var on: PackedVector3Array = dst[1]; on.append_array(kn); dst[1] = on
			if has_col:
				var ot: PackedColorArray = dst[2]; ot.append_array(kc); dst[2] = ot
			if need_uv:
				var ou: PackedVector2Array = dst[3]; ou.append_array(kuv); dst[3] = ou
	if tri_count == 0 or vert_count == 0:
		return {"empty": true, "tri_count": 0}
	var com := sum_p / float(vert_count)
	var hinge_sum := Vector3.ZERO
	var n_segs := segs_v.size() / 4
	for si_k in n_segs:
		hinge_sum += (segs_v[si_k * 4] + segs_v[si_k * 4 + 1]) * 0.5
	var tear := [PackedVector3Array(), PackedVector3Array(), PackedColorArray()]
	var sres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"solidify_piece_shell",
		shell_v, shell_n, shell_s, segs_v, cut_pk[0], cut_pk[1], th,
		1 if close_open_edges else 0, 1 if force_all_shell else 0, 1 if add_ribs else 0)
	if not (sres is Array and (sres as Array).size() == 4):
		return {}
	tear = [sres[0], sres[1], sres[2]]
	var rib_v: PackedVector3Array = sres[3]
	var rib_budget := 6 if add_ribs else 0
	var nribs := rib_v.size() / 3
	for ri in nribs:
		if rib_budget <= 0:
			break
		var b0 := rib_v[ri * 3]
		var b1 := rib_v[ri * 3 + 1]
		var fn := rib_v[ri * 3 + 2]
		var mid_b := (b0 + b1) * 0.5
		var inward := (com - mid_b).slide(fn)
		if inward.length_squared() > 0.25:
			var end_b := mid_b + inward.normalized() * minf(inward.length() * 0.72, th * 4.5)
			_channel(inner, mid_b, end_b, -fn, th * 0.32, th * 0.55, C_STEEL)
			rib_budget -= 1
	if not (inner[0] as PackedVector3Array).is_empty():
		if merged.has(INTERIOR):
			var dst_i: Array = merged[INTERIOR]
			var iv: PackedVector3Array = dst_i[0]; iv.append_array(inner[0]); dst_i[0] = iv
			var inrm: PackedVector3Array = dst_i[1]; inrm.append_array(inner[1]); dst_i[1] = inrm
			var ic: PackedColorArray = dst_i[2]; ic.append_array(inner[2]); dst_i[2] = ic
		else:
			merged[INTERIOR] = inner
	var hinge := hinge_sum / float(n_segs) if n_segs > 0 else com
	if raw_only:
		return {
			"empty": false,
			"merged": merged,
			"tear_arr": tear,
			"com": com,
			"bounds": AABB(bb.position - com, bb.size),
			"hinge": hinge,
			"tri_count": tri_count,
		}
	return finalize_piece(livery, {
		"empty": false,
		"merged": merged,
		"tear_arr": tear,
		"com": com,
		"bounds": AABB(bb.position - com, bb.size),
		"hinge": hinge,
		"tri_count": tri_count,
	})


## Extracts a solid two-sided 3D piece for a single standalone detached HullChunk
## directly from `sec_surf`, excluding triangles already removed by earlier wounds.
static func extract_chunk_piece(def: Dictionary, sec_surf: Array, lay: Dictionary,
		ch: Dictionary, already_removed: PackedInt32Array = PackedInt32Array(),
		raw_only := false) -> Dictionary:
	var si: int = ch.section
	if si < 0 or si >= sec_surf.size():
		return {"empty": true, "tri_count": 0}
	var cut := chunk_cut(def, lay, ch, 1.0)
	var exclude_cuts: Array = []
	var chunks: Array = lay.get("chunks", [])
	for rci in already_removed:
		if rci == int(ch.id) or rci < 0 or rci >= chunks.size():
			continue
		var rch: Dictionary = chunks[rci]
		if int(rch.section) == si and (rch.aabb as AABB).grow(0.5).intersects(cut.box):
			exclude_cuts.append(chunk_cut(def, lay, rch, 1.0))
	var pk: Dictionary = sec_surf[si]
	var is_app := int(ch.kind) == ShipBuilder.CHUNK_APPENDAGE
	var emax: float = clampf(minf(float(cut.cell) * 0.76, minf(float(cut.hu), float(cut.hv)) * 0.45), 0.30, 3.6)
	var use_nat_ext := _has_native_cut()
	var ext_pk: Array = []
	if use_nat_ext:
		var all_c: Array = [cut]
		all_c.append_array(exclude_cuts)
		ext_pk = _pack_cuts(all_c)
	if not ext_pk.is_empty() and _has_native_solidify():
		var p_buckets := {}
		var segs_v := PackedVector3Array()
		var has_std_shell := false
		var nat_ok := true
		for key: String in pk:
			var src: Array = pk[key]
			var verts: PackedVector3Array = src[0]
			var norms: PackedVector3Array = src[1]
			var std_shell := key in ["hull", "hull2", "hull3", "alien", "alien2", "engine"]
			var solid_key := std_shell or (is_app and key not in ["glow", "lights", "windows", "glass"])
			var clip_key := solid_key or key in ["cover_hull", "cover_hull2", "cover_hull3", "accent", "cover_accent"]
			var scale := emax * (1.0 if clip_key else 2.2)
			var nres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"extract_chunk_tris",
				verts, norms, ext_pk[0], ext_pk[1], 1 if solid_key else 0, 1 if clip_key else 0, scale)
			if not (nres is Array and (nres as Array).size() == 4):
				nat_ok = false
				break
			var rv: PackedVector3Array = nres[0]
			if not rv.is_empty():
				p_buckets[key] = [rv, nres[1], nres[2]]
				if std_shell:
					has_std_shell = true
			var sv: PackedVector3Array = nres[3]
			if solid_key and not sv.is_empty():
				var ns := sv.size() / 5
				var old_s := segs_v.size()
				segs_v.resize(old_s + ns * 4)
				for si_k in ns:
					segs_v[old_s + si_k * 4 + 0] = sv[si_k * 5 + 0]
					segs_v[old_s + si_k * 4 + 1] = sv[si_k * 5 + 1]
					segs_v[old_s + si_k * 4 + 2] = sv[si_k * 5 + 2]
					segs_v[old_s + si_k * 4 + 3] = sv[si_k * 5 + 3]
		if nat_ok:
			var force_solid := is_app or not has_std_shell
			var close_edges := force_solid or segs_v.is_empty()
			var piece := _solidify_piece_packed(def.livery, p_buckets, segs_v, float(cut.t), cut, ext_pk,
				true, close_edges, raw_only, force_solid)
			if not piece.is_empty():
				if not piece.empty:
					piece["chunk_id"] = int(ch.id)
					piece["section"] = si
					piece["outward"] = ch.normal
					piece["cut_n"] = ch.normal
					piece["mass_t"] = float(ch.mass_t)
				return piece
	var buckets := {}
	var all_segs: Array = []
	var region: AABB = cut.box
	var rx0 := region.position.x; var rx1 := region.end.x
	var ry0 := region.position.y; var ry1 := region.end.y
	var rz0 := region.position.z; var rz1 := region.end.z
	var has_std_shell := false
	for key: String in pk:
		var src: Array = pk[key]
		var verts: PackedVector3Array = src[0]
		var norms: PackedVector3Array = src[1]
		var std_shell := key in ["hull", "hull2", "hull3", "alien", "alien2", "engine"]
		var solid_key := std_shell or (is_app and key not in ["glow", "lights", "windows", "glass"])
		var clip_key := solid_key or key in ["cover_hull", "cover_hull2", "cover_hull3", "accent", "cover_accent"]
		var scale := emax * (1.0 if clip_key else 2.2)
		var scale2 := scale * scale
		var out_tris: Array = []
		var did_nat := false
		if not ext_pk.is_empty():
			var nres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"extract_chunk_tris",
				verts, norms, ext_pk[0], ext_pk[1], 1 if solid_key else 0, 1 if clip_key else 0, scale)
			if nres is Array and (nres as Array).size() == 4:
				did_nat = true
				var rv: PackedVector3Array = nres[0]
				var rn: PackedVector3Array = nres[1]
				var rs: PackedFloat32Array = nres[2]
				var sv: PackedVector3Array = nres[3]
				var nr := rv.size() / 3
				for ri in nr:
					out_tris.append([rv[ri * 3], rv[ri * 3 + 1], rv[ri * 3 + 2],
						rn[ri * 3], rn[ri * 3 + 1], rn[ri * 3 + 2],
						Color.WHITE, Color.WHITE, Color.WHITE,
						rs[ri * 3], rs[ri * 3 + 1], rs[ri * 3 + 2], false])
				if solid_key and not sv.is_empty():
					var ns := sv.size() / 5
					for si_k in ns:
						all_segs.append([sv[si_k * 5], sv[si_k * 5 + 1], sv[si_k * 5 + 2], sv[si_k * 5 + 3], Color.WHITE, sv[si_k * 5 + 4]])
		if not did_nat:
			var ntri := verts.size() / 3
			for t in ntri:
				var a := verts[t * 3]
				var b := verts[t * 3 + 1]
				var c := verts[t * 3 + 2]
				var tx0 := minf(a.x, minf(b.x, c.x))
				var tx1 := maxf(a.x, maxf(b.x, c.x))
				if tx1 < rx0 or tx0 > rx1:
					continue
				var ty0 := minf(a.y, minf(b.y, c.y))
				var ty1 := maxf(a.y, maxf(b.y, c.y))
				if ty1 < ry0 or ty0 > ry1:
					continue
				var tz0 := minf(a.z, minf(b.z, c.z))
				var tz1 := maxf(a.z, maxf(b.z, c.z))
				if tz1 < rz0 or tz0 > rz1:
					continue
				if not clip_key and tx0 >= rx0 and tx1 <= rx1 and ty0 >= ry0 and ty1 <= ry1 and tz0 >= rz0 and tz1 <= rz1:
					var tl2 := maxf(a.distance_squared_to(b), maxf(b.distance_squared_to(c), c.distance_squared_to(a)))
					if tl2 <= scale2:
						var mid_d := (a + b + c) * (1.0 / 3.0)
						var sm_d := _field_in_box(cut, mid_d)
						if sm_d >= 0.0 and (exclude_cuts.is_empty() or not _excluded(mid_d, exclude_cuts)):
							out_tris.append([a, b, c, norms[t * 3], norms[t * 3 + 1], norms[t * 3 + 2], Color.WHITE, Color.WHITE, Color.WHITE, sm_d, sm_d, sm_d, false])
						continue
				var tri_bb_pre := AABB(Vector3(tx0, ty0, tz0), Vector3(tx1 - tx0, ty1 - ty0, tz1 - tz0))
				if _tri_classify_cut(cut, a, b, c, tri_bb_pre) < 0:
					continue
				var tri := [a, b, c, norms[t * 3], norms[t * 3 + 1], norms[t * 3 + 2], Color.WHITE, Color.WHITE, Color.WHITE]
				_cut_tri_removed(cut, tri, scale, out_tris, all_segs if solid_key else [], exclude_cuts)
		if not out_tris.is_empty():
			buckets[key] = out_tris
			if std_shell:
				has_std_shell = true
	var force_solid := is_app or not has_std_shell
	var close_edges := force_solid or all_segs.is_empty()
	var piece := _solidify_piece(def.livery, buckets, all_segs, float(cut.t), cut, true, close_edges, raw_only, force_solid)
	if not piece.empty:
		piece["chunk_id"] = int(ch.id)
		piece["section"] = si
		piece["outward"] = ch.normal
		piece["cut_n"] = ch.normal
		piece["mass_t"] = float(ch.mass_t)
	return piece


## Extracts 4-8 real solid 3D hull chunks directly from the removed seam band
## (S >= 0) of `visual_cut` on one side of a failed joint, partitioned into
## irregular angular sectors around the seam circumference for physical tear-out.
static func extract_seam_chunks(def: Dictionary, sec_surf: Array, lay: Dictionary,
		ji: int, side: int, already_removed: PackedInt32Array = PackedInt32Array(),
		hit_local := Vector3.ZERO, raw_only := false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if side < 0 or side >= sec_surf.size() or ji < 0 or ji >= lay.joints.size():
		return out
	var cut := visual_cut(def, lay, lay.joints[ji], ji, side, 1.0)
	var exclude_cuts: Array = []
	var chunks: Array = lay.get("chunks", [])
	for rci in already_removed:
		if rci < 0 or rci >= chunks.size():
			continue
		var rch: Dictionary = chunks[rci]
		if int(rch.section) == side and (rch.aabb as AABB).grow(0.5).intersects(cut.box):
			exclude_cuts.append(chunk_cut(def, lay, rch, 1.0))
	var n_sec := clampi(int(round(float(cut.L) * 0.26)), 4, 8)
	var sector_buckets: Array = []
	var sector_segs: Array = []
	for s in n_sec:
		sector_buckets.append({})
		sector_segs.append([])
	var c_cut: Vector3 = cut.c
	var u_cut: Vector3 = cut.u
	var v_cut: Vector3 = cut.v
	var n_cut: Vector3 = cut.n
	var seed: int = int(cut.seed)
	var phase := TAU * _h(seed, ji, side, 91)
	var emax: float = clampf(maxf(float(cut.cell) * 1.65, minf(float(cut.hu), float(cut.hv)) * 0.30), 1.6, 5.2)
	var region: AABB = cut.box
	var transverse: bool = cut.transverse
	var direction: float = n_cut.z
	var limit: float = c_cut.z * direction - (float(cut.d0) - 0.59 * float(cut.amp))
	var pk: Dictionary = sec_surf[side]
	if _has_native_seam() and _has_native_solidify():
		var all_sc: Array = [cut]
		all_sc.append_array(exclude_cuts)
		var seam_pk := _pack_cuts(all_sc)
		if not seam_pk.is_empty():
			var sec_pb: Array = []
			var sec_ps: Array = []
			for s in n_sec:
				sec_pb.append({})
				sec_ps.append(PackedVector3Array())
			var nat_seam_ok := true
			for key: String in pk:
				var src: Array = pk[key]
				var verts: PackedVector3Array = src[0]
				var norms: PackedVector3Array = src[1]
				var shell := key in ["hull", "hull2", "hull3", "alien", "alien2", "engine"]
				var scale := emax * (1.0 if shell else 2.4)
				var sres: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"extract_seam_tris",
					verts, norms, seam_pk[0], seam_pk[1], 1 if shell else 0, scale, n_sec, phase)
				if not (sres is Array and (sres as Array).size() == 6):
					nat_seam_ok = false
					break
				var rv: PackedVector3Array = sres[0]
				var rn: PackedVector3Array = sres[1]
				var rs: PackedFloat32Array = sres[2]
				var r_sec: PackedInt32Array = sres[3]
				var sv: PackedVector3Array = sres[4]
				var s_sec: PackedInt32Array = sres[5]
				var nt_r := r_sec.size()
				if nt_r > 0:
					var cnts := PackedInt32Array(); cnts.resize(n_sec)
					for ti in nt_r:
						cnts[r_sec[ti]] += 1
					var b_v: Array = []; var b_n: Array = []; var b_s: Array = []; var curs := PackedInt32Array(); curs.resize(n_sec)
					for s in n_sec:
						var c3 := cnts[s] * 3
						var av := PackedVector3Array(); av.resize(c3); b_v.append(av)
						var an := PackedVector3Array(); an.resize(c3); b_n.append(an)
						var af := PackedFloat32Array(); af.resize(c3); b_s.append(af)
					for ti in nt_r:
						var s_i := r_sec[ti]
						var o := curs[s_i] * 3
						curs[s_i] += 1
						var av: PackedVector3Array = b_v[s_i]
						var an: PackedVector3Array = b_n[s_i]
						var af: PackedFloat32Array = b_s[s_i]
						var i3 := ti * 3
						av[o] = rv[i3]; av[o + 1] = rv[i3 + 1]; av[o + 2] = rv[i3 + 2]
						an[o] = rn[i3]; an[o + 1] = rn[i3 + 1]; an[o + 2] = rn[i3 + 2]
						af[o] = rs[i3]; af[o + 1] = rs[i3 + 1]; af[o + 2] = rs[i3 + 2]
					for s in n_sec:
						if cnts[s] > 0:
							(sec_pb[s] as Dictionary)[key] = [b_v[s], b_n[s], b_s[s]]
				var ns_r := s_sec.size()
				for si_k in ns_r:
					var s_i := s_sec[si_k]
					var ps_arr: PackedVector3Array = sec_ps[s_i]
					var o4 := si_k * 4
					ps_arr.append(sv[o4]); ps_arr.append(sv[o4 + 1]); ps_arr.append(sv[o4 + 2]); ps_arr.append(sv[o4 + 3])
					sec_ps[s_i] = ps_arr
			var theta0_n := phase
			if hit_local != Vector3.ZERO:
				var qh_n := hit_local - c_cut
				var uh_n := qh_n.dot(u_cut)
				var vh_n := qh_n.dot(v_cut)
				if uh_n * uh_n + vh_n * vh_n > 0.04:
					theta0_n = atan2(vh_n, uh_n)
			var base_mass_n: float = clampf(float(def.mass_t) * 0.012 / float(n_sec), 1.5, 85.0)
			if nat_seam_ok:
				for s in n_sec:
					var sbuck_n: Dictionary = sec_pb[s]
					if sbuck_n.is_empty():
						continue
					var piece_n := _solidify_piece_packed(def.livery, sbuck_n, sec_ps[s], float(cut.t), cut, seam_pk, true, true, raw_only)
					if piece_n.is_empty():
						nat_seam_ok = false
						out.clear()
						break
					if piece_n.empty:
						continue
					var qcom_n: Vector3 = (piece_n.com as Vector3) - c_cut
					var theta_n := atan2(qcom_n.dot(v_cut), qcom_n.dot(u_cut))
					var psi_n := 0.5 * (1.0 - cos(theta_n - theta0_n))
					var mode_n := 0 if psi_n < 0.35 else (1 if psi_n < 0.75 else 2)
					var rad_n := (u_cut * qcom_n.dot(u_cut) + v_cut * qcom_n.dot(v_cut))
					var outward_n := rad_n.normalized() if rad_n.length_squared() > 1e-4 else (u_cut * cos(theta_n) + v_cut * sin(theta_n)).normalized()
					var snag_local_n: Vector3 = (piece_n.com as Vector3) + n_cut * maxf(float(cut.d0) * 0.45, 0.8)
					piece_n["joint_index"] = ji
					piece_n["section"] = side
					piece_n["sector"] = s
					piece_n["theta"] = theta_n
					piece_n["psi"] = psi_n
					piece_n["mode"] = mode_n
					piece_n["outward"] = outward_n
					piece_n["cut_n"] = n_cut
					piece_n["snag"] = snag_local_n
					piece_n["mass_t"] = base_mass_n * clampf(float(piece_n.tri_count) / 24.0, 0.5, 3.0)
					piece_n["seed"] = hash([seed, s])
					out.append(piece_n)
			if nat_seam_ok:
				return retarget_seam_modes(out, cut, hit_local)
	for key: String in pk:
		var src: Array = pk[key]
		var verts: PackedVector3Array = src[0]
		var norms: PackedVector3Array = src[1]
		var shell := key in ["hull", "hull2", "hull3", "alien", "alien2", "engine"]
		var scale := emax * (1.0 if shell else 2.4)
		var scale2 := scale * scale
		var rx0 := region.position.x; var rx1 := region.end.x
		var ry0 := region.position.y; var ry1 := region.end.y
		var rz0 := region.position.z; var rz1 := region.end.z
		var ntri := verts.size() / 3
		for t in ntri:
			var a := verts[t * 3]
			var b := verts[t * 3 + 1]
			var c := verts[t * 3 + 2]
			var tx0 := minf(a.x, minf(b.x, c.x))
			var tx1 := maxf(a.x, maxf(b.x, c.x))
			var ty0 := minf(a.y, minf(b.y, c.y))
			var ty1 := maxf(a.y, maxf(b.y, c.y))
			var tz0 := minf(a.z, minf(b.z, c.z))
			var tz1 := maxf(a.z, maxf(b.z, c.z))
			var in_reg := not (tx1 < rx0 or tx0 > rx1 or ty1 < ry0 or ty0 > ry1 or tz1 < rz0 or tz0 > rz1)
			var tl2 := maxf(a.distance_squared_to(b), maxf(b.distance_squared_to(c), c.distance_squared_to(a)))
			var sec_lim2 := scale2 * 2.25
			var fast_removed := transverse and (n_sec <= 1 or tl2 <= sec_lim2) \
				and minf(a.z * direction, minf(b.z * direction, c.z * direction)) >= limit \
				and tx0 >= rx0 and tx1 <= rx1 and ty0 >= ry0 and ty1 <= ry1 and tz0 >= rz0 and tz1 <= rz1
			if not fast_removed and not in_reg:
				continue
			if not shell and not fast_removed:
				if tl2 <= scale2:
					var mid_d := (a + b + c) * (1.0 / 3.0)
					if _field_in_box(cut, mid_d) >= 0.0 and (exclude_cuts.is_empty() or not _excluded(mid_d, exclude_cuts)):
						var qd := mid_d - c_cut
						var ang_d := atan2(qd.dot(v_cut), qd.dot(u_cut)) - phase
						var jit_d := 0.24 * (cut.noise as FastNoiseLite).get_noise_2d(qd.dot(u_cut) * float(cut.f1), qd.dot(v_cut) * float(cut.f1))
						var si_d := posmod(int(floor((ang_d + jit_d) / TAU * float(n_sec))), n_sec)
						var sb_d: Dictionary = sector_buckets[si_d]
						if not sb_d.has(key):
							sb_d[key] = []
						sb_d[key].append([a, b, c, norms[t * 3], norms[t * 3 + 1], norms[t * 3 + 2], Color.WHITE, Color.WHITE, Color.WHITE, 0.5, 0.5, 0.5, false])
					continue
			var removed: Array = []
			var segs: Array = []
			var tri := [a, b, c, norms[t * 3], norms[t * 3 + 1], norms[t * 3 + 2], Color.WHITE, Color.WHITE, Color.WHITE]
			if fast_removed:
				var mid_fast := (a + b + c) / 3.0
				if exclude_cuts.is_empty() or not _excluded(mid_fast, exclude_cuts):
					var sa := _field_in_box(cut, a)
					var sb := _field_in_box(cut, b)
					var sc := _field_in_box(cut, c)
					removed.append([a, b, c, tri[3], tri[4], tri[5], Color.WHITE, Color.WHITE, Color.WHITE, sa, sb, sc, false])
			else:
				_cut_tri_removed(cut, tri, scale, removed, segs if shell else [], exclude_cuts)
				# Subdivide oversized interior triangles (e.g. bulkhead end-caps) when
				# splitting into multiple radial sectors so no piece inherits a giant spike.
				if n_sec > 1 and not removed.is_empty():
					var split_out: Array = []
					var stk: Array = removed
					var siter := 0
					while not stk.is_empty() and siter < 2048:
						siter += 1
						var rt_i: Array = stk.pop_back()
						var ra: Vector3 = rt_i[0]; var rb: Vector3 = rt_i[1]; var rc: Vector3 = rt_i[2]
						var lab := ra.distance_squared_to(rb)
						var lbc := rb.distance_squared_to(rc)
						var lca := rc.distance_squared_to(ra)
						if maxf(lab, maxf(lbc, lca)) <= sec_lim2:
							split_out.append(rt_i)
							continue
						var na: Vector3 = rt_i[3]; var nb: Vector3 = rt_i[4]; var nc: Vector3 = rt_i[5]
						var sa_i: float = rt_i[9]; var sb_i: float = rt_i[10]; var sc_i: float = rt_i[11]
						if lab >= lbc and lab >= lca:
							var m := (ra + rb) * 0.5; var nm := (na + nb).normalized()
							if nm.length_squared() < 1e-4: nm = na
							var sm := (sa_i + sb_i) * 0.5
							stk.append([ra, m, rc, na, nm, nc, rt_i[6], rt_i[7], rt_i[8], sa_i, sm, sc_i, rt_i[12]])
							stk.append([m, rb, rc, nm, nb, nc, rt_i[6], rt_i[7], rt_i[8], sm, sb_i, sc_i, rt_i[12]])
						elif lbc >= lca:
							var m := (rb + rc) * 0.5; var nm := (nb + nc).normalized()
							if nm.length_squared() < 1e-4: nm = nb
							var sm := (sb_i + sc_i) * 0.5
							stk.append([ra, rb, m, na, nb, nm, rt_i[6], rt_i[7], rt_i[8], sa_i, sb_i, sm, rt_i[12]])
							stk.append([ra, m, rc, na, nm, nc, rt_i[6], rt_i[7], rt_i[8], sa_i, sm, sc_i, rt_i[12]])
						else:
							var m := (rc + ra) * 0.5; var nm := (nc + na).normalized()
							if nm.length_squared() < 1e-4: nm = nc
							var sm := (sc_i + sa_i) * 0.5
							stk.append([ra, rb, m, na, nb, nm, rt_i[6], rt_i[7], rt_i[8], sa_i, sb_i, sm, rt_i[12]])
							stk.append([m, rb, rc, nm, nb, nc, rt_i[6], rt_i[7], rt_i[8], sm, sb_i, sc_i, rt_i[12]])
					for rem_i: Array in stk:
						split_out.append(rem_i)
					removed = split_out
			# Assign each removed triangle AND each boundary segment via its exact own
			# centroid so every rim segment lands strictly on the sector owning that triangle!
			for rt: Array in removed:
				var mp: Vector3 = ((rt[0] as Vector3) + rt[1] + rt[2]) / 3.0
				var q := mp - c_cut
				var ang := atan2(q.dot(v_cut), q.dot(u_cut)) - phase
				var jitter := 0.24 * (cut.noise as FastNoiseLite).get_noise_2d(q.dot(u_cut) * float(cut.f1), q.dot(v_cut) * float(cut.f1))
				var s_idx := posmod(int(floor((ang + jitter) / TAU * float(n_sec))), n_sec)
				var sbuck: Dictionary = sector_buckets[s_idx]
				if not sbuck.has(key):
					sbuck[key] = []
				sbuck[key].append(rt)
			for sg: Array in segs:
				var sp: Vector3 = sg[5] if sg.size() >= 6 else ((sg[0] as Vector3) + (sg[1] as Vector3)) * 0.5
				var qs := sp - c_cut
				var ang_s := atan2(qs.dot(v_cut), qs.dot(u_cut)) - phase
				var jit_s := 0.24 * (cut.noise as FastNoiseLite).get_noise_2d(qs.dot(u_cut) * float(cut.f1), qs.dot(v_cut) * float(cut.f1))
				var seg_si := posmod(int(floor((ang_s + jit_s) / TAU * float(n_sec))), n_sec)
				sector_segs[seg_si].append(sg)
	# Initiation angle theta_0 from the actual struck flank (falls back to seeded phase).
	var theta0 := phase
	if hit_local != Vector3.ZERO:
		var qh := hit_local - c_cut
		var uh := qh.dot(u_cut)
		var vh := qh.dot(v_cut)
		if uh * uh + vh * vh > 0.04:
			theta0 = atan2(vh, uh)
	var base_mass: float = clampf(float(def.mass_t) * 0.012 / float(n_sec), 1.5, 85.0)
	for s in n_sec:
		var sbuck: Dictionary = sector_buckets[s]
		if sbuck.is_empty():
			continue
		var piece := _solidify_piece(def.livery, sbuck, sector_segs[s], float(cut.t), cut, true, true, raw_only)
		if piece.empty:
			continue
		var qcom: Vector3 = (piece.com as Vector3) - c_cut
		var theta := atan2(qcom.dot(v_cut), qcom.dot(u_cut))
		var psi := 0.5 * (1.0 - cos(theta - theta0))
		var mode := 0 if psi < 0.35 else (1 if psi < 0.75 else 2)
		var rad := (u_cut * qcom.dot(u_cut) + v_cut * qcom.dot(v_cut))
		var outward := rad.normalized() if rad.length_squared() > 1e-4 else (u_cut * cos(theta) + v_cut * sin(theta)).normalized()
		var snag_local: Vector3 = (piece.com as Vector3) + n_cut * maxf(float(cut.d0) * 0.45, 0.8)
		piece["joint_index"] = ji
		piece["section"] = side
		piece["sector"] = s
		piece["theta"] = theta
		piece["psi"] = psi
		piece["mode"] = mode
		piece["outward"] = outward
		piece["cut_n"] = n_cut
		piece["snag"] = snag_local
		piece["mass_t"] = base_mass * clampf(float(piece.tri_count) / 24.0, 0.5, 3.0)
		piece["seed"] = hash([seed, s])
		out.append(piece)
	# Recompute initiation-angle modes dynamically so cached seam geometry works for any hit_local.
	return retarget_seam_modes(out, cut, hit_local)


## Updates `psi` and `mode` (0=snap, 1=drag-hinge, 2=peel) on extracted seam
## chunks for a specific struck flank `hit_local` without re-slicing geometry.
static func retarget_seam_modes(pieces: Array[Dictionary], cut: Dictionary, hit_local: Vector3) -> Array[Dictionary]:
	if pieces.is_empty():
		return pieces
	var c_cut: Vector3 = cut.c
	var u_cut: Vector3 = cut.u
	var v_cut: Vector3 = cut.v
	var ji: int = int(pieces[0].get("joint_index", 0))
	var side: int = int(pieces[0].get("section", 0))
	var theta0 := TAU * _h(int(cut.seed), ji, side, 91)
	if hit_local != Vector3.ZERO:
		var qh := hit_local - c_cut
		var uh := qh.dot(u_cut)
		var vh := qh.dot(v_cut)
		if uh * uh + vh * vh > 0.04:
			theta0 = atan2(vh, uh)
	var res: Array[Dictionary] = []
	for p: Dictionary in pieces:
		var q: Dictionary = p.duplicate()
		var theta: float = float(q.get("theta", 0.0))
		var psi := 0.5 * (1.0 - cos(theta - theta0))
		q["psi"] = psi
		q["mode"] = 0 if psi < 0.35 else (1 if psi < 0.75 else 2)
		res.append(q)
	return res


## Pure deterministic chunk launch kinematics shared by host and MP clients so
## detached standalone and seam tear-out chunks follow identical trajectories.
static func chunk_kinematics(seed: int, index: int, com: Vector3, outward: Vector3,
		cut_n: Vector3, mode: int, release_pose: Transform3D, v0: Vector3, w0: Vector3,
		hit_dir := Vector3.ZERO) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed ^ (index * 2654435761))
	var world_out := (release_pose.basis * outward).normalized()
	var world_n := (release_pose.basis * cut_n).normalized()
	var arm := release_pose.basis * com
	var base_v := v0 + w0.cross(arm)
	var scatter := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized()
	var speed: float
	var delay: float
	var spin_mag: float
	match mode:
		0: # Mode I — Initiation blast / tension snap
			delay = rng.randf_range(0.0, 0.04)
			speed = rng.randf_range(7.0, 18.0)
			spin_mag = rng.randf_range(1.6, 4.4)
		1: # Mode II — Bridging drag-and-hinge snap
			delay = rng.randf_range(0.06, 0.18)
			speed = rng.randf_range(4.5, 11.5)
			spin_mag = rng.randf_range(1.2, 3.2)
		_: # Mode III — Compression hinge peel
			delay = rng.randf_range(0.14, 0.28)
			speed = rng.randf_range(2.2, 6.2)
			spin_mag = rng.randf_range(0.6, 2.0)
	var dir := (world_out * 0.78 + world_n * rng.randf_range(-0.25, 0.55) + scatter * 0.28)
	if hit_dir != Vector3.ZERO:
		dir += hit_dir.normalized() * 0.35
	dir = dir.normalized() if dir.length_squared() > 1e-4 else world_out
	var spin_axis := world_out.cross(world_n)
	if spin_axis.length_squared() < 0.04:
		spin_axis = scatter
	spin_axis = (spin_axis.normalized() + scatter * 0.45).normalized()
	return {
		"vel": base_v + dir * speed,
		"ang_vel": w0 + spin_axis * spin_mag,
		"unzip_delay": delay,
	}
