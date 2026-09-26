class_name Effects
extends Node3D
## Lightweight transient visual effects: explosions, flashes, sparks,
## muzzle flashes and tumbling debris. Animated from step(), except impact
## sparks, which fade on the GPU (GpuPool).

const MAX_ACTIVE := 400
const MAX_SPARKS := 512          # hull-impact sparks alive at once (GPU-faded ring)
const SPARK_LIFE := 0.25

const RAIL_WAKE_TIME := 0.2      # s of a slug's flight its glowing wake spans
const RAIL_TRAIL_LIFE := 0.5     # s a wake takes to fade once its slug is gone
const TORP_TRAIL_POINTS := 14    # torpedo exhaust wake samples (Torpedo.TRAIL_STEP apart)
const MAX_VENTS := 48
const SCARS_MIN := 48      # per-ship scar ring buffer, scaled with hull length
const SCARS_MAX := 160
const SCAR_COOL_TIME := 12.0
const SCAR_SHADER := preload("res://shaders/hull_scar.gdshader")

var battle: Node
var _items: Array = []   # [node, age, duration, kind, data]
var _sphere: SphereMesh
var _debris_meshes: Dictionary = {}
var _trail_mesh: ImmediateMesh
var _rail_trails: Dictionary = {}  # id -> [from, head, age since finished, finished, wake length]
var _next_trail_id := 0
var _vents: Array = []           # [CPUParticles3D, time_left]
var _vent_mesh: QuadMesh
var _scar_mesh: QuadMesh
var _scars: Dictionary = {}      # Ship -> {"mm": MultiMesh, "next": int}
var _hot_scars: Array = []       # [MultiMesh, index, age, seed, hole]
var _sparks: GpuPool


func _ready() -> void:
	_sphere = SphereMesh.new()
	_sphere.radius = 1.0
	_sphere.height = 2.0
	_sphere.radial_segments = 16
	_sphere.rings = 8
	_trail_mesh = ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _trail_mesh
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	add_child(mi)
	_vent_mesh = QuadMesh.new()
	_vent_mesh.size = Vector2.ONE
	var vm := StandardMaterial3D.new()
	vm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	vm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	vm.albedo_texture = ShipBuilder.glow_texture()
	vm.vertex_color_use_as_albedo = true
	vm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	vm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_vent_mesh.material = vm
	_scar_mesh = QuadMesh.new()
	_scar_mesh.size = Vector2.ONE
	var sm := ShaderMaterial.new()
	sm.shader = SCAR_SHADER
	_scar_mesh.material = sm
	var spark_mat := ShaderMaterial.new()
	spark_mat.shader = preload("res://shaders/glow_burst.gdshader")
	spark_mat.set_shader_parameter(&"color", Vector3(1.0, 0.7, 0.4))
	spark_mat.set_shader_parameter(&"glow", ShipBuilder.glow_texture())
	var spark_mesh := QuadMesh.new()
	spark_mesh.size = Vector2.ONE
	spark_mesh.material = spark_mat
	_sparks = GpuPool.new(self, spark_mesh, MAX_SPARKS)


## Starts the wake of a railgun slug fired from `from` at `speed` m/s;
## returns its id for update_rail_trail().
func rail_trail(from: Vector3, speed: float) -> int:
	_next_trail_id += 1
	_rail_trails[_next_trail_id] = [from, from, 0.0, false, speed * RAIL_WAKE_TIME]
	return _next_trail_id


func update_rail_trail(id: int, to: Vector3, finished: bool) -> void:
	var tr: Array = _rail_trails.get(id, [])
	if tr.is_empty() or tr[3]:
		return
	tr[1] = to
	tr[3] = finished


## Atmosphere venting from a hull breach at a ship-local point.
func vent(ship: Ship, local_p: Vector3, local_n: Vector3, duration := 18.0) -> void:
	if _vents.size() >= MAX_VENTS:
		return
	var p := CPUParticles3D.new()
	p.mesh = _vent_mesh
	p.amount = 24
	p.lifetime = 1.4
	p.local_coords = true
	p.position = local_p + local_n * 0.5
	p.direction = local_n
	p.spread = 25.0
	p.gravity = Vector3.ZERO
	var s := clampf(ship.length * 0.02, 1.5, 8.0)
	p.initial_velocity_min = s * 4.0
	p.initial_velocity_max = s * 9.0
	p.scale_amount_min = s * 0.6
	p.scale_amount_max = s * 1.6
	var g := Gradient.new()
	g.set_color(0, Color(0.9, 0.95, 1.0, 0.55))
	g.set_color(1, Color(0.8, 0.85, 0.9, 0.0))
	p.color_ramp = g
	p.damping_min = 2.0
	p.damping_max = 4.0
	ship.add_child(p)
	p.emitting = true
	_vents.append([p, duration])


## Persistent scorch / breach mark on a hull at a ship-local surface point.
## `hole` 0..1 blends from a surface scorch to a punched-through breach.
func hull_scar(ship: Ship, local_p: Vector3, local_n: Vector3, size: float, hole: float, face := AABB()) -> void:
	if not is_instance_valid(ship) or not ship.alive or local_n.length_squared() < 1e-6:
		return
	var fit := Ship.fit_to_face(local_p, local_n, face, size)
	var vs := ship.visual_surface(fit[0], local_n.normalized(), fit[1])
	local_p = vs[0]
	local_n = vs[1]
	size = fit[1]
	var entry: Dictionary = _scars.get(ship, {})
	if entry.is_empty():
		var mm := ShipBuilder.pooled_multimesh(_scar_mesh, clampi(int(ship.length * 0.4), SCARS_MIN, SCARS_MAX), true)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ship.add_child(mmi)
		entry = {"mm": mm, "next": 0}
		_scars[ship] = entry
	var n := local_n.normalized()
	var ref := Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
	var x := ref.cross(n).normalized()
	var b := Basis(x, n.cross(x), n).rotated(n, randf() * TAU) * Basis.from_scale(Vector3.ONE * size)
	var mm: MultiMesh = entry.mm
	var idx: int = entry.next % mm.instance_count   # ring buffer: oldest scars are reused
	entry.next += 1
	mm.visible_instance_count = mini(entry.next, mm.instance_count)
	mm.set_instance_transform(idx, Transform3D(b, local_p + n * 0.12))
	var seed := randf()
	mm.set_instance_custom_data(idx, Color(1.0, seed, hole, 0.0))
	# Scars are fixed in ship space: no interpolating in from whatever the
	# recycled slot held before.
	mm.reset_instance_physics_interpolation(idx)
	_hot_scars.append([mm, idx, 0.0, seed, hole])


## First point where the ship-local segment from→to meets the drawn hull, with
## the surface normal turned to face back along the segment: [point, normal],
## or [] on a miss.
func _mesh_hit(ship: Ship, from: Vector3, to: Vector3) -> Array:
	var h := ShipBuilder.triangle_mesh(ship.def).intersect_segment(from, to)
	if h.is_empty():
		return []
	var n: Vector3 = h.normal
	return [h.position, n if n.dot(to - from) <= 0.0 else -n]


## Slug impact mark where a railgun round's path (ship-local entry point on the
## hit box and direction) meets the drawn hull; falls back to the box face.
func impact_scar(ship: Ship, local_p: Vector3, local_dir: Vector3, box_n: Vector3, box: AABB, size: float, hole: float) -> void:
	if not is_instance_valid(ship) or not ship.alive:
		return
	var reach := maxf(4.0, ship.length * 0.03)
	var mh := _mesh_hit(ship, local_p - local_dir * reach, local_p + local_dir * reach)
	if mh.is_empty():
		hull_scar(ship, local_p, box_n, size, hole, box)
	else:
		hull_scar(ship, mh[0], mh[1], size, hole)


## Torpedo blast damage around ship-local `local_p` (the fuse point, usually
## just off the hull): a breach where the blast meets the drawn hull, ringed by
## scorch marks that are each seated on the mesh so the burn follows the
## stepped plating instead of one flat disc sinking into it.
func blast_scars(ship: Ship, local_p: Vector3, size: float, hole: float) -> void:
	if not is_instance_valid(ship) or not ship.alive:
		return
	var half := ship.length * 0.5
	var axis := Vector3(0.0, 0.0, clampf(local_p.z, -half, half))
	var dir := axis - local_p
	var mh := []
	if dir.length() > 1.0:
		mh = _mesh_hit(ship, local_p - dir.normalized() * size, axis)
	if mh.is_empty():
		var sp := ship.surface_point(local_p)
		hull_scar(ship, sp[0], sp[1], size * 0.5, hole, sp[2])
		return
	var c: Vector3 = mh[0]
	var n: Vector3 = mh[1]
	hull_scar(ship, c, n, size * 0.5, hole)
	var ref := Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
	var u := ref.cross(n).normalized()
	var v := n.cross(u)
	var reach := maxf(4.0, ship.length * 0.03)
	for i in 5:
		var a := TAU * (i + randf() * 0.6) / 5.0
		var q := c + (u * cos(a) + v * sin(a)) * size * randf_range(0.25, 0.45)
		var sh := _mesh_hit(ship, q + n * reach, q - n * reach)
		if not sh.is_empty():   # else off the edge of the hull
			hull_scar(ship, sh[0], sh[1], size * randf_range(0.3, 0.42), 0.0)


## Hull scars placed on `ship` so far (including ones the ring buffer recycled).
func scar_count(ship: Ship) -> int:
	return _scars.get(ship, {}).get("next", 0)


func _step_scars(dt: float) -> void:
	var i := 0
	while i < _hot_scars.size():
		var h: Array = _hot_scars[i]
		h[2] += dt
		var mm: MultiMesh = h[0]
		if not is_instance_valid(mm):
			_hot_scars.remove_at(i)
			continue
		var heat := maxf(0.0, 1.0 - h[2] / SCAR_COOL_TIME)
		mm.set_instance_custom_data(h[1], Color(heat, h[3], h[4], 0.0))
		if heat <= 0.0:
			_hot_scars.remove_at(i)
			continue
		i += 1
	for s in _scars.keys():
		if not is_instance_valid(s):
			_scars.erase(s)


func explosion(pos: Vector3, size: float, color: Color, light := true, duration := 1.2) -> void:
	if battle != null and size >= 6.0:
		battle.play_sound("explosion_large" if size > 60.0 else "explosion_small", pos)
	if _items.size() > MAX_ACTIVE:
		return
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	var ball := MeshInstance3D.new()
	ball.mesh = _sphere
	var m := ShipBuilder.additive_material(color, 3.0)
	ball.material_override = m
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ball)
	var flash := Sprite3D.new()
	flash.texture = ShipBuilder.glow_texture()
	var fm := ShipBuilder.glow_sprite_material(color.lerp(Color.WHITE, 0.5), 4.0)
	flash.material_override = fm
	flash.pixel_size = size * 6.0 / 128.0
	root.add_child(flash)
	var l: OmniLight3D = null
	if light:
		l = OmniLight3D.new()
		l.light_color = color
		l.omni_range = size * 12.0
		l.light_energy = 8.0
		root.add_child(l)
	_items.append([root, 0.0, duration, "explosion", {"ball": ball, "mat": m, "fmat": fm, "size": size, "light": l, "color": color}])


## Brief glow where a PDC round strikes a hull (3-6 m across, fading out on the GPU).
func spark(pos: Vector3) -> void:
	var size := randf_range(3.0, 6.0)
	_sparks.cycle(Transform3D(Basis.from_scale(Vector3(size, size, size)), pos), Color(battle.time, SPARK_LIFE, 0.0, 0.0))


func muzzle_flash(pos: Vector3, dir: Vector3, size: float, color: Color) -> void:
	if _items.size() > MAX_ACTIVE:
		return
	var s := Sprite3D.new()
	s.texture = ShipBuilder.glow_texture()
	s.material_override = ShipBuilder.glow_sprite_material(color, 5.0)
	s.pixel_size = size * 4.0 / 128.0
	s.position = pos + dir * size
	add_child(s)
	var l := OmniLight3D.new()
	l.light_color = color
	l.omni_range = size * 20.0
	l.light_energy = 6.0
	s.add_child(l)
	_items.append([s, 0.0, 0.35, "fade", {"mat": s.material_override, "color": color, "light": l}])


func debris(pos: Vector3, base_vel: Vector3, count: int, size: float, faction: String) -> void:
	for i in count:
		if _items.size() > MAX_ACTIVE:
			return
		var mi := MeshInstance3D.new()
		mi.mesh = _debris_mesh(faction)
		mi.position = pos
		var s := size * randf_range(0.4, 1.6)
		mi.scale = Vector3(s * randf_range(0.5, 2.0), s * randf_range(0.2, 0.6), s * randf_range(0.5, 2.0))
		add_child(mi)
		var v := base_vel + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized() * randf_range(5.0, 40.0)
		var w := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 3.0
		_items.append([mi, 0.0, randf_range(8.0, 20.0), "debris", {"vel": v, "w": w}])


## Large hull chunks for a ship breaking apart.
func wreck_chunks(ship: Ship, count: int) -> void:
	var size := ship.length * 0.18
	for i in count:
		var mi := MeshInstance3D.new()
		mi.mesh = _debris_mesh(ship.faction)
		mi.position = ship.global_position + ship.global_basis * Vector3(randf_range(-0.1, 0.1), randf_range(-0.1, 0.1), randf_range(-0.45, 0.45)) * ship.length
		mi.scale = Vector3(size * randf_range(0.3, 0.9), size * randf_range(0.3, 0.9), size * randf_range(0.6, 1.8))
		mi.basis = Basis.from_euler(Vector3(randf() * TAU, randf() * TAU, randf() * TAU)).scaled(mi.scale)
		add_child(mi)
		var v := ship.velocity + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized() * randf_range(3.0, 20.0)
		var w := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 0.4
		_items.append([mi, 0.0, 600.0, "debris", {"vel": v, "w": w}])


func _step_vents(dt: float) -> void:
	var i := 0
	while i < _vents.size():
		var v: Array = _vents[i]
		var p: CPUParticles3D = v[0]
		v[1] -= dt
		if not is_instance_valid(p):
			_vents.remove_at(i)
			continue
		if v[1] <= 0.0 and p.emitting:
			p.emitting = false
		if v[1] < -2.0:
			p.queue_free()
			_vents.remove_at(i)
			continue
		i += 1


## Camera-facing ribbons for railgun shots and torpedo drive trails.
func _draw_trails(dt: float) -> void:
	_trail_mesh.clear_surfaces()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp := cam.global_position
	var started := false
	# Railgun wakes: a short glowing streak behind the slug, bright at the
	# slug and fading to nothing behind it; it fades out once the slug is gone.
	for id in _rail_trails.keys():
		var tr: Array = _rail_trails[id]
		if tr[3]:
			tr[2] += dt
		if tr[2] > RAIL_TRAIL_LIFE:
			_rail_trails.erase(id)
			continue
		var head: Vector3 = tr[1]
		var path: Vector3 = head - tr[0]
		var plen := path.length()
		if plen < 1.0:
			continue
		var a: float = 1.0 - tr[2] / RAIL_TRAIL_LIFE
		if not started:
			_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			started = true
		var tail := head - path * (minf(plen, tr[4]) / plen)
		_ribbon(tail, head, cp, 0.0012, 0.6, Color(0.55, 0.75, 1.0, 0.0), Color(0.8, 0.9, 1.0, 0.9 * a * a))
	# Torpedo exhaust wakes: a short, faint streak of the last moments of the
	# drive's path (no smoke in vacuum; the plume itself is on the torpedo).
	if battle != null:
		for t in battle.torpedoes:
			var tp: Torpedo = t
			var pts: PackedVector3Array = tp.trail
			if pts.size() < 2:
				continue
			if not started:
				_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
				started = true
			var col := Color(0.6, 0.75, 1.0)
			var n := pts.size()
			for k in range(n - 1):
				var a0 := float(k) / float(n)
				var a1 := float(k + 1) / float(n)
				_ribbon(pts[k], pts[k + 1], cp, 0.0006, 0.2, Color(col, a0 * a0 * 0.35), Color(col, a1 * a1 * 0.35))
			_ribbon(pts[n - 1], tp.global_position, cp, 0.0006, 0.2, Color(col, 0.35), Color(col, 0.4))
	if started:
		_trail_mesh.surface_end()


func _ribbon(a: Vector3, b: Vector3, cp: Vector3, width_per_m: float, min_w: float, ca: Color, cb: Color, depth := 0) -> void:
	var seg := b - a
	if seg.length_squared() < 1e-6:
		return
	# Width is set per endpoint from camera distance, so a long segment passing
	# near the camera would inherit the far end's width. Split until each piece
	# is short relative to its distance from the camera.
	if depth < 10:
		var near := Ballistics.point_segment_distance(cp, a, b)
		if seg.length() > maxf(near, 20.0) * 0.8:
			var m := (a + b) * 0.5
			var cm := ca.lerp(cb, 0.5)
			_ribbon(a, m, cp, width_per_m, min_w, ca, cm, depth + 1)
			_ribbon(m, b, cp, width_per_m, min_w, cm, cb, depth + 1)
			return
	var mid := (a + b) * 0.5
	var side := seg.cross(mid - cp)
	if side.length_squared() < 1e-9:
		return
	side = side.normalized()
	var wa := maxf(min_w, a.distance_to(cp) * width_per_m)
	var wb := maxf(min_w, b.distance_to(cp) * width_per_m)
	var a0 := a - side * wa
	var a1 := a + side * wa
	var b0 := b - side * wb
	var b1 := b + side * wb
	_trail_mesh.surface_set_color(ca)
	_trail_mesh.surface_add_vertex(a0)
	_trail_mesh.surface_add_vertex(a1)
	_trail_mesh.surface_set_color(cb)
	_trail_mesh.surface_add_vertex(b1)
	_trail_mesh.surface_set_color(ca)
	_trail_mesh.surface_add_vertex(a0)
	_trail_mesh.surface_set_color(cb)
	_trail_mesh.surface_add_vertex(b1)
	_trail_mesh.surface_add_vertex(b0)


func _debris_mesh(faction: String) -> Mesh:
	if _debris_meshes.has(faction):
		return _debris_meshes[faction]
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	bm.material = ShipBuilder.material(faction, "hull2")
	_debris_meshes[faction] = bm
	return bm


func step(dt: float) -> void:
	var pt := Prof.begin()
	_step_vents(dt)
	_step_scars(dt)
	pt = Prof.end(&"fx.scars", pt)
	_draw_trails(dt)
	Prof.end(&"fx.trails", pt)
	var i := 0
	while i < _items.size():
		var it: Array = _items[i]
		var node: Node3D = it[0]
		it[1] += dt
		var t: float = it[1] / it[2]
		if t >= 1.0:
			node.queue_free()
			_items.remove_at(i)
			continue
		var data: Dictionary = it[4]
		match it[3]:
			"explosion":
				var size: float = data.size
				var ball: MeshInstance3D = data.ball
				var r := size * (0.25 + 0.75 * sqrt(t))
				ball.scale = Vector3.ONE * r
				var c: Color = data.color
				var fade := pow(1.0 - t, 2.0)
				var m: StandardMaterial3D = data.mat
				m.albedo_color = Color(c.r * 3.0 * fade, c.g * 3.0 * fade * (1.0 - t * 0.5), c.b * 3.0 * fade * (1.0 - t), 1.0)
				var fm: StandardMaterial3D = data.fmat
				var ff := pow(maxf(0.0, 1.0 - t * 2.5), 2.0) * 4.0
				fm.albedo_color = Color(ff, ff * 0.9, ff * 0.8, 1.0)
				if data.light:
					data.light.light_energy = 8.0 * fade
			"fade":
				var m: StandardMaterial3D = data.mat
				var c: Color = data.color
				var f := (1.0 - t) * 4.0
				m.albedo_color = Color(c.r * f, c.g * f, c.b * f, 1.0)
				if data.has("light"):
					data.light.light_energy = 6.0 * (1.0 - t)
			"debris":
				node.position += data.vel * dt
				var w: Vector3 = data.w
				if w.length_squared() > 1e-8:
					node.basis = Basis(w.normalized(), w.length() * dt) * node.basis
		i += 1
