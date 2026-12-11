extends HullFracture
## Clean longitudinal section for the ship viewer. Reuse the battle hull,
## deck planner, machinery and crew positions, without the tear or scorching.
## Only build the slice of rooms behind the plane, even on capital ships.

static func bay_width(length: float) -> float:
	return clampf(length * 0.012, 1.92, 4.5)


func _init(def: Dictionary, geo: Dictionary, attached := -1) -> void:
	super(def, geo.sec_surf, geo.struct, (1 << geo.struct.sections.size()) - 1)
	var cell := bay_width(def.length)
	for si in _sec_surf.size():
		result.skin[si] = {}
		if attached & (1 << si) == 0:
			continue
		for key: String in _sec_surf[si]:
			_tasks.append(_slice.bind(si, key))
		var bounds: AABB = _lay.sec_boxes[si]
		if not _lay.sec_has[si] or bounds.position.x >= 0.0 or bounds.end.x < 0.0:
			continue
		var zone := AABB(Vector3(-cell * 2.6, bounds.position.y, bounds.position.z),
			Vector3(cell * 3.1, bounds.size.y, bounds.size.z))
		var cut := {"box": zone, "cell": cell, "pitch": deck_pitch(def.length),
			"t": 0.07, "hab": habitable(def, _lay, si), "depth": cell * 1.95, "amp": 0.0, "d0": 0.0}
		_cuts[si] = [cut]
		_setup_section(si)
		_axis[si] = Vector2(-cell * 0.5, 0.0)
		_ao[si] = cell * 5.0
		var grid := _grid(si, cut)
		if not grid.is_empty():
			for k in grid.nz:
				_tasks.append(_classify.bind(grid, k))
			for k in grid.nz:
				_tasks.append(_furnish.bind(grid, k))
		_tasks.append(_machinery.bind(si, 0.0))


func _S(_si: int, p: Vector3, _smooth := false) -> float:
	return p.x


func _classify(g: Dictionary, k: int) -> void:
	super(g, k)
	# Leave the viewing side open. The shaft lies one bay behind the cut.
	for j in g.ny:
		for i in g.nx:
			if _cell_p(g, i, j, k).x >= 0.0:
				g.st[(k * g.ny + j) * g.nx + i] = OUT


func _role(g: Dictionary, i: int, j: int, k: int) -> int:
	var role := super(g, i, j, k)
	if role >= R_MACH or role == R_FRAME:
		return role
	var x := int(g.i0) + i
	var y := int(g.j0) + j
	if x == -1:
		return R_SHAFT if y == 0 else R_CORR
	var m: int = g.mod[(k * g.ny + j) * g.nx + i]
	if m < 0 and abs(y) >= 3 and ((int(g.k0) + k) & 7) < 3:
		return R_FRAME
	return R_CORR if y == 0 and m < 0 else R_ROOM


## Fine fittings on the exposed aisle only. The structure and deck layout
## come from the same cells as a fracture, including open lift shafts.
func _corridor(g: Dictionary, thin: Array, glow: Array, i: int, j: int, k: int, p: Vector3, z0: float, z1: float) -> void:
	super(g, thin, glow, i, j, k, p, z0, z1)
	if int(g.i0) + i != -1 or not g.hab:
		return
	var half := float(g.cs) * 0.5
	var rail := Vector3(p.x + half * 0.81, p.y, z0 + 0.18)
	_box(thin, rail, Vector3(0.11, half, 0.095), C_CABLE, 51)
	_box(glow, rail + Vector3(0.092, 0, 0.085), Vector3(0.022, half * 0.71, 0.024), L_WORK)
	# Twin supply lines and the metal yokes supporting the run.
	for n in 2:
		var pipe := rail + Vector3(-0.18 - n * 0.125, 0, 0.086)
		_cyl(thin, pipe - Vector3.UP * half, pipe + Vector3.UP * half, 0.049, 8, C_PIPES[n], false)
	for side: float in [-1.0, 1.0]:
		var yoke := rail + Vector3(-0.129, side * half * 0.84, 0)
		_box(thin, yoke, Vector3(0.264, 0.042, 0.155), C_STEEL)
	# Deck-edge channels with recessed work lamps and grip tape.
	var floor_z := z1 - float(g.ts)
	var fascia := Vector3(p.x + half, p.y, floor_z + 0.084)
	_box(thin, fascia, Vector3(0.052, half, 0.08), C_CABLE)
	_box(thin, fascia + Vector3(0.035, 0, -0.046), Vector3(0.026, half * 0.94, 0.013), C_FRAME)
	for side: float in [-1.0, 1.0]:
		var marker := fascia + Vector3(0.054, side * half * 0.82, 0.018)
		_box(glow, marker, Vector3(0.007, 0.072, 0.014), L_SCREEN, 2)
		_box(thin, marker + Vector3(-0.089, 0, -0.11), Vector3(0.083, 0.129, 0.01), C_HAZARD)


# Keep the machinery intact in section. Expose its front face instead of
# cutting through the middle of a reactor, console or crash couch.
func _emit_later(si: int, tris: Array, key: String, _edge := 0.0, _inner := true, _emax := 0.0) -> void:
	_add_whole(si, tris, key, -1.6)


func _slice(si: int, key: String) -> void:
	var src: Array = _sec_surf[si][key]
	var verts: PackedVector3Array = src[0]
	var norms: PackedVector3Array = src[1]
	var out := _skin_chunk(si, key)
	var lining := _chunk(INTERIOR)
	var base: Color = ShipBuilder._merge_bucket(_livery, key)[1]
	var thick := clampf(_def.length * 0.003, 0.1, 0.45)
	for t in range(0, verts.size(), 3):
		var a := verts[t]
		var b := verts[t + 1]
		var c := verts[t + 2]
		if minf(a.x, minf(b.x, c.x)) >= 0.0:
			continue
		if maxf(a.x, maxf(b.x, c.x)) <= 0.0:
			for v in range(t, t + 3):
				_put(out, verts[v], norms[v], base)
			if key in ["hull", "hull2", "hull3", "engine", "alien"]:
				for v in [t, t + 2, t + 1]:
					_put(lining, verts[v], -norms[v], C_INNER)
			continue
		var kept := []
		var edges := []
		_clip_leaf([a, b, c, norms[t], norms[t + 1], norms[t + 2], base, base, base],
			[a.x, b.x, c.x], kept, edges)
		for tri: Array in kept:
			for v in 3:
				_put(out, tri[v], tri[3 + v], base)
			for v in [0, 2, 1]:
				_put(lining, tri[v], -tri[3 + v], C_INNER)
		for e: Array in edges:
			var inset: Vector3 = e[2] * thick
			_quad_raw(lining, e[0], e[1], e[1] - inset, e[0] - inset, Vector3.RIGHT, C_STEEL, C_STEEL)
