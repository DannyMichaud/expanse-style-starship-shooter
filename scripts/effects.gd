class_name Effects
extends Node3D
## Lightweight transient visual effects: explosions, flashes, sparks,
## muzzle flashes and tumbling debris. Animated from step(), except impact
## sparks, which fade on the GPU (GpuPool).

const MAX_ACTIVE := 400
const MAX_SPARKS := 512          # hull-impact sparks alive at once (GPU-faded ring)
const SPARK_LIFE := 0.25

## Railguns, as on the show: violet arcs crawl along the rails while a gun
## charges, it fires with a white barrel flash fringed violet and horizontal
## violet lens streaks (no fireball), the slug leaves a straight lavender line
## from the muzzle that widens as it fades, and violet lightning plays over the
## mount for a moment. A slug passing through a hull shows only glitter along
## its path; a pale cyan glow blooms inside a moment later.
const RAIL_LINE_LIFE := 0.45     # s the muzzle-to-slug line takes to fade
const RAIL_FLASH_TIME := 0.4     # s of barrel flash: white-hot for 2/3 of it, then cooling violet
const RAIL_ARC_AFTER := 0.6      # s of lightning over the mount after a shot
const RAIL_ARC_CHARGE := 0.8     # charge from which arcs crawl along the rails
const RAIL_ARC_HOLD := 1.0       # s they keep crawling once the gun is fully charged
const RAIL_ARC_RANGE := 300.0    # arcs are drawn within this many barrel lengths of the camera
const RAIL_HIT_DELAY := 0.2      # s before the glow inside a holed hull blooms
const RAIL_VIOLET := Color(0.59, 0.45, 0.78)
const RAIL_ARC_CORE := Color(0.91, 0.89, 1.0)
const RAIL_ARC_GLOW := Color(0.42, 0.3, 0.75)
const RAIL_LINE := Color(0.72, 0.68, 0.79)
const RAIL_HIT_GLOW := Color(0.55, 0.79, 0.87)
const MAX_GLITTER := 256
const MAX_STREAKS := 768         # GPU-flown ricochet sparks, molten slag & plasma ejecta
const MAX_PUFFS := 256           # GPU-faded torpedo cold-gas puffs & ignition flashes
const MAX_WAKE := 8192         # torpedo wake segments (Torpedo.WAKE_LIFE / WAKE_STEP per burning torpedo)
const WARHEAD_SIZE := 60.0
const WARHEAD_COLOR := Color(0.45, 0.65, 1.0)
const CHERENKOV_CORE := Color(0.88, 0.97, 1.0)
const CHERENKOV_GLOW := Color(0.24, 0.66, 1.0)
const PDC_HEAT_RANGE := 420.0
const MAX_VENTS := 48
const SCARS_MIN := 48      # per-ship scar ring buffer, scaled with hull length
const SCARS_MAX := 160
const SCAR_COOL_TIME := 12.0
const SCAR_SHADER := preload("res://shaders/hull_scar.gdshader")
const SHOCKWAVE_SHADER := preload("res://shaders/shockwave.gdshader")
const MAX_FRAGMENTS := 48   # pieces torn off ships drifting at once (oldest go first)

var battle: Node
var _items: Array = []   # [node, age, duration, kind, data]
var _sphere: SphereMesh
var _shockwave_sphere: SphereMesh
var _debris_meshes: Dictionary = {}
var _trail_mesh: ImmediateMesh
var _trail_open := false         # _trail_mesh has a surface begun this frame
var _rail_trails: Dictionary = {}  # id -> [muzzle, head, age, finished]
var _rail_flashes: Array = []      # [Railgun, age]: barrel flashes, drawn along the live barrel
var _arc_guns: Dictionary = {}     # Railgun -> Vector2(battle time its charge arcs, after-shot lightning end)
var _hit_arcs: Array = []          # [Ship, entry_local, exit_local, age, duration]
var _pdc_heat: Dictionary = {}     # PDC -> heat (0..1)
var _breach_fx: Dictionary = {}    # Ship -> {"max_t": float, "cd": float, "glow": Sprite3D, "mat": StandardMaterial3D, "light": OmniLight3D}
var _glitter: GpuPool
var _streaks: GpuPool
var _cold_puffs: GpuPool
var _ignitions: GpuPool
var _streak_mesh: QuadMesh
var _next_trail_id := 0
var _vents: Array = []           # [CPUParticles3D, time_left, ice_cd]
var _vent_mesh: QuadMesh
var _scar_mesh: QuadMesh
var _scars: Dictionary = {}      # Ship -> {"mm": MultiMesh, "next": int}
var _hot_scars: Array = []       # [MultiMesh, index, age, seed, hole]
var _sparks: GpuPool
var _wakes: GpuPool
var _fragments: Array[ShipFragment] = []


func _ready() -> void:
	_sphere = SphereMesh.new()
	_sphere.radius = 1.0
	_sphere.height = 2.0
	_sphere.radial_segments = 16
	_sphere.rings = 8
	_shockwave_sphere = SphereMesh.new()
	_shockwave_sphere.radius = 1.0
	_shockwave_sphere.height = 2.0
	_shockwave_sphere.radial_segments = 24
	_shockwave_sphere.rings = 12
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
	var glitter_mat := spark_mat.duplicate() as ShaderMaterial
	glitter_mat.set_shader_parameter(&"color", Vector3(0.85, 0.95, 1.0))
	glitter_mat.set_shader_parameter(&"peak", 6.0)
	var glitter_mesh := QuadMesh.new()
	glitter_mesh.size = Vector2.ONE
	glitter_mesh.material = glitter_mat
	_glitter = GpuPool.new(self, glitter_mesh, MAX_GLITTER)
	var streak_mat := ShaderMaterial.new()
	streak_mat.shader = preload("res://shaders/spark_streak.gdshader")
	var streak_quad := QuadMesh.new()
	streak_quad.size = Vector2.ONE
	streak_quad.material = streak_mat
	_streaks = GpuPool.new(self, streak_quad, MAX_STREAKS)
	var puff_mat := spark_mat.duplicate() as ShaderMaterial
	puff_mat.set_shader_parameter(&"color", Vector3(0.76, 0.88, 1.0))
	puff_mat.set_shader_parameter(&"peak", 2.2)
	var puff_mesh := QuadMesh.new()
	puff_mesh.size = Vector2.ONE
	puff_mesh.material = puff_mat
	_cold_puffs = GpuPool.new(self, puff_mesh, MAX_PUFFS)
	var ign_mat := spark_mat.duplicate() as ShaderMaterial
	ign_mat.set_shader_parameter(&"color", Vector3(1.0, 0.90, 0.65))
	ign_mat.set_shader_parameter(&"peak", 3.0)
	var ign_mesh := QuadMesh.new()
	ign_mesh.size = Vector2.ONE
	ign_mesh.material = ign_mat
	_ignitions = GpuPool.new(self, ign_mesh, MAX_PUFFS)
	var wake_mat := ShaderMaterial.new()
	wake_mat.shader = preload("res://shaders/torp_wake.gdshader")
	wake_mat.set_shader_parameter(&"life", Torpedo.WAKE_LIFE)
	var wake_mesh := QuadMesh.new()
	wake_mesh.size = Vector2.ONE
	wake_mesh.material = wake_mat
	_wakes = GpuPool.new(self, wake_mesh, MAX_WAKE)
	# Lens streaks: glow quads that face the camera but keep a wide, flat
	# scale, so they read as horizontal flares on screen.
	_streak_mesh = QuadMesh.new()
	_streak_mesh.size = Vector2.ONE


## Starts the line of a railgun slug fired from `from`; returns its id for
## update_rail_trail().
func rail_trail(from: Vector3) -> int:
	_next_trail_id += 1
	_rail_trails[_next_trail_id] = [from, from, 0.0, false]
	return _next_trail_id


## Moves a slug line's head to `to`; a `finished` line keeps its head where
## the slug stopped. Lines fade on their own, so later updates are ignored.
func update_rail_trail(id: int, to: Vector3, finished: bool) -> void:
	var tr: Array = _rail_trails.get(id, [])
	if tr.is_empty() or tr[3]:
		return
	tr[1] = to
	tr[3] = finished


## Lays a stretch of torpedo wake from `a` (at battle time `ta`) to `b` (at
## `tb`), drifting at `drift`; it fades out on the GPU over Torpedo.WAKE_LIFE.
func torpedo_wake(a: Vector3, ta: float, b: Vector3, tb: float, drift: Vector3) -> void:
	_wakes.cycle(Transform3D(Basis(a + drift * (tb - ta) - b, drift, Vector3.ZERO), b), Color(tb, tb - ta, 1.0, 0.0))


## A railgun firing: barrel flash, muzzle glow, lens streaks, a light on the
## hull and lightning over the mount afterwards.
func rail_fire(rg: Railgun) -> void:
	_rail_flashes.append([rg, 0.0])
	_arc_guns[rg] = Vector2(-1.0, battle.time + RAIL_ARC_AFTER)
	if _items.size() > MAX_ACTIVE:
		return
	# Riding on the ship, so the flash stays on the muzzle while it flies on.
	var mp := rg.ship.to_local(rg.muzzle_world())
	var size := rg.barrel_length()
	var glow := Sprite3D.new()
	glow.texture = ShipBuilder.glow_texture()
	glow.material_override = ShipBuilder.glow_sprite_material(RAIL_ARC_CORE, 3.0)
	glow.pixel_size = size * 0.3 / 128.0
	glow.position = mp
	rg.ship.add_child(glow)
	var l := OmniLight3D.new()
	l.light_color = RAIL_ARC_CORE
	l.omni_range = size * 12.0
	l.light_energy = 6.0
	glow.add_child(l)
	_items.append([glow, 0.0, RAIL_FLASH_TIME, "fade", {"mat": glow.material_override, "color": RAIL_ARC_CORE, "light": l}])
	_lens_streak(rg.ship, mp, size * 4.0, size * 0.03, RAIL_VIOLET, RAIL_FLASH_TIME * 0.4)
	_lens_streak(rg.ship, mp, size * 2.5, size * 0.02, RAIL_ARC_CORE, RAIL_FLASH_TIME * 0.25)


## Keeps arcs crawling along a railgun's rails (call while it tops up its
## charge); they die down RAIL_ARC_HOLD after the last call.
func rail_charging(rg: Railgun) -> void:
	var v: Vector2 = _arc_guns.get(rg, Vector2(-1.0, -1.0))
	v.x = battle.time + RAIL_ARC_HOLD
	_arc_guns[rg] = v


## A slug striking `ship` (`hit` from Ship.hit_test). One that punches
## through leaves glitter, molten slag droplets erupting from entry and exit,
## brief internal cyan/violet electrical arcs, and a pale cyan glow blooming
## through the holes; one stopped by armor glitters where it struck.
func rail_hit(ship: Ship, hit: Dictionary, penetrated: bool) -> void:
	var entry: Vector3 = hit.point
	var xf := ship.global_transform
	var speck := clampf(ship.length * 0.012, 1.5, 6.0)
	if not penetrated:
		for k in 4:
			_glitter.cycle(Transform3D(Basis.from_scale(Vector3.ONE * speck * randf_range(1.0, 2.5)), xf * entry),
				Color(battle.time, 0.3, 0.0, 0.0))
		return
	var dir: Vector3 = hit.dir
	var far := entry + dir * ship.radius * 2.0
	var ex: Dictionary = ship.hull_tri.intersect_segment(far, entry) if ship.hull_tri != null else {}
	var exit: Vector3 = ex.position if not ex.is_empty() else entry + dir * minf(ship.length * 0.3, 20.0)
	for k in 14:
		var p := entry.lerp(exit, randf()) + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * speck
		_glitter.cycle(Transform3D(Basis.from_scale(Vector3.ONE * speck * randf_range(0.8, 2.0)), xf * p),
			Color(battle.time, randf_range(0.15, 0.4), 0.0, 0.0))
	# Molten glowing slag droplets: back-spatter from entry and high-velocity jet from exit.
	var w_entry := xf * entry
	var w_exit := xf * exit
	var w_dir := (xf.basis * dir).normalized()
	var h_norm: Vector3 = hit.normal
	var w_n := (xf.basis * h_norm).normalized()
	var slag_scale := clampf(ship.length * 0.008, 0.35, 1.6)
	for k in 10:
		var sp_dir := (-w_dir * 0.55 + w_n * 0.45 + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 0.55).normalized()
		var v := ship.velocity + sp_dir * randf_range(45.0, 140.0)
		_spawn_streak(w_entry, v, Vector3(1.0, randf_range(0.55, 0.78), 0.2), slag_scale * 0.45, slag_scale * 5.0, 0.0008, randf_range(0.4, 0.85), 4.5, 0.85)
	for k in 14:
		var ej_dir := (w_dir + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 0.32).normalized()
		var v := ship.velocity + ej_dir * randf_range(90.0, 260.0)
		_spawn_streak(w_exit, v, Vector3(1.0, randf_range(0.48, 0.72), 0.16), slag_scale * 0.5, slag_scale * 7.5, 0.001, randf_range(0.45, 0.95), 5.0, 0.9)
	# Brief internal violet/cyan electrical arcs leaping across the entry/exit breach rims.
	if _hit_arcs.size() < 24:
		_hit_arcs.append([ship, entry, exit, 0.0, 0.55])
	# The glow shows through the entry and exit holes.
	var size := clampf(ship.length * 0.2, 8.0, 50.0)
	for p: Vector3 in [entry - dir * speck, exit + dir * speck]:
		if _items.size() > MAX_ACTIVE:
			return
		var glow := Sprite3D.new()
		glow.texture = ShipBuilder.glow_texture()
		glow.material_override = ShipBuilder.glow_sprite_material(RAIL_HIT_GLOW, 0.0)
		glow.position = p
		ship.add_child(glow)
		_items.append([glow, 0.0, RAIL_HIT_DELAY + 0.6, "rail_glow", {"mat": glow.material_override, "size": size}])


## Glancing orange-white ricochet spark streaks bouncing off sloped armor.
func ricochet(pos: Vector3, refl_dir: Vector3, normal: Vector3, ship_vel: Vector3, is_rail := false) -> void:
	var count := 12 if is_rail else 3
	var base_spd := 190.0 if is_rail else 95.0
	var base_w := 0.55 if is_rail else 0.24
	var base_l := 12.0 if is_rail else 5.0
	var base_dur := 0.48 if is_rail else 0.24
	for k in count:
		var spread := 0.28 if is_rail else 0.34
		var d := (refl_dir + normal * randf_range(0.08, 0.32) + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * spread).normalized()
		var spd := base_spd * randf_range(0.65, 1.45)
		var col := Vector3(1.0, randf_range(0.68, 0.88), randf_range(0.28, 0.48))
		_spawn_streak(pos, ship_vel + d * spd, col, base_w * randf_range(0.7, 1.3), base_l * randf_range(0.6, 1.5),
			0.00075 if is_rail else 0.00045, base_dur * randf_range(0.7, 1.35), 5.2 if is_rail else 4.2, 0.75)


## Pressurized cold-gas launch puff as a torpedo clears its tube.
func torpedo_launch_puff(pos: Vector3, ship_vel: Vector3, launch_dir: Vector3) -> void:
	for k in 4:
		var off := launch_dir * randf_range(0.5, 4.5) + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * randf_range(0.4, 1.4)
		var sz := randf_range(3.5, 8.0)
		_cold_puffs.cycle(Transform3D(Basis.from_scale(Vector3.ONE * sz), pos + off),
			Color(battle.time, randf_range(0.35, 0.65), 0.0, 0.0))
	for k in 5:
		var d := (launch_dir + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 0.45).normalized()
		_spawn_streak(pos, ship_vel + d * randf_range(40.0, 95.0), Vector3(0.68, 0.86, 1.0),
			0.35, 4.5, 0.0005, randf_range(0.3, 0.55), 2.4, 0.0)


## Subtle cold-gas attitude puff during a torpedo's 0.8s coast before ignition.
func torpedo_coast_puff(pos: Vector3, vel: Vector3, up_dir: Vector3) -> void:
	for sgn: float in [-1.0, 1.0]:
		var d := (up_dir * sgn + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 0.25).normalized()
		_cold_puffs.cycle(Transform3D(Basis.from_scale(Vector3.ONE * randf_range(2.2, 4.0)), pos + d * 0.8),
			Color(battle.time, randf_range(0.22, 0.38), 0.0, 0.0))
		_spawn_streak(pos, vel + d * randf_range(25.0, 55.0), Vector3(0.72, 0.88, 1.0),
			0.22, 2.8, 0.00035, randf_range(0.18, 0.32), 2.0, 0.0)


## Crisp bright fusion-drive ignition flash when a torpedo's drive lights up.
func torpedo_ignition(pos: Vector3, vel: Vector3, exhaust_dir: Vector3) -> void:
	_ignitions.cycle(Transform3D(Basis.from_scale(Vector3.ONE * randf_range(5.5, 8.0)), pos),
		Color(battle.time, 0.18, 0.0, 0.0))
	for k in 6:
		var d := (exhaust_dir + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 0.38).normalized()
		_spawn_streak(pos, vel + d * randf_range(80.0, 175.0), Vector3(1.0, 0.86, 0.45),
			0.32, 6.0, 0.0005, randf_range(0.16, 0.30), 4.2, 0.65)
	if _items.size() < int(MAX_ACTIVE * 0.75):
		_lens_streak(self, pos, 16.0, 0.48, Color(1.0, 0.88, 0.58), 0.16)


func _spawn_streak(pos: Vector3, vel: Vector3, color_lin: Vector3, width_m: float, length_m: float,
		w_per_m: float, duration: float, peak_energy: float, cool_shift: float) -> void:
	_streaks.cycle(Transform3D(Basis(vel, color_lin, Vector3(width_m, length_m, w_per_m)), pos),
		Color(battle.time, duration, peak_energy, cool_shift))


## A flat glow across the screen through `pos`, local to `parent`
## (anamorphic lens flare).
func _lens_streak(parent: Node3D, pos: Vector3, w: float, h: float, color: Color, duration: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _streak_mesh
	var m := ShipBuilder.glow_sprite_material(color, 2.0)
	m.billboard_keep_scale = true
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3(w, h, 1.0)
	parent.add_child(mi)
	_items.append([mi, 0.0, duration, "fade", {"mat": m, "color": color}])


## Atmosphere venting from a hull breach at a ship-local point: pressurized
## backlit vacuum mist plus glinting frozen ice crystals stepped in _step_vents.
func vent(ship: Ship, local_p: Vector3, local_n: Vector3, duration := 18.0) -> void:
	if _vents.size() >= MAX_VENTS or not ship.structure.has_section(ship.structure.section_at(local_p)):
		return   # (nothing left there to vent from)
	var p := CPUParticles3D.new()
	p.mesh = _vent_mesh
	p.amount = 28
	p.lifetime = 1.5
	p.local_coords = true
	p.position = local_p + local_n * 0.5
	p.direction = local_n
	p.spread = 32.0
	p.gravity = Vector3.ZERO
	var s := clampf(ship.length * 0.02, 1.5, 8.0)
	p.initial_velocity_min = s * 5.0
	p.initial_velocity_max = s * 11.0
	p.scale_amount_min = s * 0.55
	p.scale_amount_max = s * 1.75
	var g := Gradient.new()
	g.set_color(0, Color(0.86, 0.94, 1.0, 0.62))
	g.set_color(1, Color(0.72, 0.84, 0.96, 0.0))
	p.color_ramp = g
	p.damping_min = 1.8
	p.damping_max = 3.6
	ship.add_child(p)
	p.emitting = true
	_vents.append([p, duration, randf_range(0.04, 0.14)])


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
	if ship.hull_tri == null:
		return []
	var h := ship.hull_tri.intersect_segment(from, to)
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


## Sections `mask` of `ship` (centred at ship-local `com`) torn away as a
## piece flying at `vel`, tumbling at `w`: their hull, the scene nodes in
## `riders` (turrets) and the scars and vents on them go with it.
func break_off(ship: Ship, mask: int, com: Vector3, riders: Array[Node3D], vel: Vector3, w: Vector3) -> void:
	var f := ShipFragment.new()
	f.velocity = vel
	f.ang_vel = w
	add_child(f)
	f.transform = ship.global_transform * Transform3D(Basis.IDENTITY, com)
	f.body.position = -com
	var mi := MeshInstance3D.new()
	mi.mesh = ShipBuilder.section_mesh(ship.def, mask)
	f.body.add_child(mi)
	for n in riders:
		n.reparent(f.body, false)
	for v in _vents:
		if not is_instance_valid(v[0]):
			continue
		var p: CPUParticles3D = v[0]
		if p.get_parent() == ship and mask & (1 << ship.structure.section_at(p.position)) != 0:
			p.reparent(f.body, false)
	_move_scars(ship, mask, f.body)
	f.reset_physics_interpolation()
	_fragments.append(f)
	if _fragments.size() > MAX_FRAGMENTS:
		_fragments.pop_front().queue_free()


## Moves the scars on sections `mask` of `ship` to `body` (a piece torn off).
func _move_scars(ship: Ship, mask: int, body: Node3D) -> void:
	var entry: Dictionary = _scars.get(ship, {})
	if entry.is_empty():
		return
	var mm: MultiMesh = entry.mm
	var moved := {}   # slot on the ship -> slot on the piece
	var xfs: Array[Transform3D] = []
	var data: Array[Color] = []
	for i in mm.visible_instance_count:
		var t := mm.get_instance_transform(i)
		if t.basis.x == Vector3.ZERO or mask & (1 << ship.structure.section_at(t.origin)) == 0:
			continue
		moved[i] = xfs.size()
		xfs.append(t)
		data.append(mm.get_instance_custom_data(i))
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), t.origin))
		mm.reset_instance_physics_interpolation(i)
	if xfs.is_empty():
		return
	var fm := ShipBuilder.pooled_multimesh(_scar_mesh, xfs.size(), true)
	for k in xfs.size():
		fm.set_instance_transform(k, xfs[k])
		fm.set_instance_custom_data(k, data[k])
	fm.visible_instance_count = xfs.size()
	fm.reset_instances_physics_interpolation()
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = fm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mmi)
	for h in _hot_scars:
		if h[0] == mm and moved.has(h[1]):
			h[0] = fm
			h[1] = moved[h[1]]


## Where a joint gave way: a burst of fire and debris, and the ship's side
## of the break venting.
func structural_failure(ship: Ship, j: ShipStructure.Joint) -> void:
	var c := j.region.get_center()
	var size := clampf(sqrt(j.area) * 0.6, 8.0, 90.0)
	var wp := ship.global_transform * c
	explosion(wp, size, Color(1.0, 0.62, 0.32), true, 1.6)
	debris(wp, ship.velocity, 16, clampf(size * 0.08, 0.8, 5.0), ship.def.livery)
	if ship.alive:
		var sp := ship.surface_point(c)
		vent(ship, sp[0], sp[1], 30.0)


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
	# Major reactor / capital explosions get an expanding shockwave shell and anamorphic streak.
	if size >= 50.0:
		var is_reactor := color.b > 0.7
		var sw_col := Color(0.45, 0.8, 1.0) if is_reactor else Color(1.0, 0.68, 0.32)
		var sw_core := Color(0.95, 0.98, 1.0) if is_reactor else Color(1.0, 0.95, 0.82)
		_shockwave(pos, size * 0.25, size * 2.6, sw_col, sw_core, minf(duration * 0.45, 1.15), 3.8)
		_lens_streak(self, pos, size * 14.0, size * 0.24, sw_col, minf(duration * 0.38, 0.95))
		_lens_streak(self, pos, size * 8.0, size * 0.12, sw_core, minf(duration * 0.22, 0.55))


## Expanding ionized plasma shockwave shell (nuclear warheads & reactor breaches).
func _shockwave(pos: Vector3, r0: float, r1: float, col: Color, core_col: Color, duration: float, energy := 4.0) -> void:
	if _items.size() > MAX_ACTIVE:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = _shockwave_sphere
	var sm := ShaderMaterial.new()
	sm.shader = SHOCKWAVE_SHADER
	sm.set_shader_parameter(&"color", col)
	sm.set_shader_parameter(&"core_color", core_col)
	sm.set_shader_parameter(&"progress", 0.0)
	sm.set_shader_parameter(&"energy", energy)
	sm.set_shader_parameter(&"seed", randf() * 10.0)
	mi.material_override = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3.ONE * r0
	add_child(mi)
	_items.append([mi, 0.0, duration, "shockwave", {"mat": sm, "r0": r0, "r1": r1}])


## A torpedo warhead going off, as on the show: multi-layered Expanse nuclear
## detonation — blinding blue-white core, expanding ionized plasma shockwave
## shell, strong horizontal anamorphic lens streak, and bright hull wash light.
func warhead(pos: Vector3) -> void:
	if battle != null:
		battle.play_sound("explosion_small", pos)
	if _items.size() > MAX_ACTIVE:
		return
	_flash(pos, WARHEAD_SIZE * 2.4, Color(0.92, 0.97, 1.0), 0.9, 2200.0, 18.0)
	_flash(pos, WARHEAD_SIZE * 11.5, Color(0.14, 0.34, 0.85), 1.45)
	_shockwave(pos, WARHEAD_SIZE * 0.2, WARHEAD_SIZE * 3.3, Color(0.28, 0.64, 1.0), Color(0.92, 0.98, 1.0), 0.72, 4.4)
	_lens_streak(self, pos, WARHEAD_SIZE * 24.0, WARHEAD_SIZE * 0.32, WARHEAD_COLOR, 0.78)
	_lens_streak(self, pos, WARHEAD_SIZE * 14.0, WARHEAD_SIZE * 0.13, Color(0.92, 0.98, 1.0), 0.42)
	for k in 14:
		var d := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()
		_spawn_streak(pos, d * randf_range(120.0, 340.0), Vector3(0.55, 0.82, 1.0),
			0.75, 16.0, 0.0011, randf_range(0.32, 0.65), 5.5, 0.25)


## A torpedo shot down, as on the show: its drive and fuel go up in a small,
## dull orange puff with no flash.
func torpedo_puff(pos: Vector3) -> void:
	if battle != null:
		battle.play_sound("explosion_small", pos)
	if _items.size() > MAX_ACTIVE:
		return
	_flash(pos, 26.0, Color(0.26, 0.15, 0.08), 0.9)
	_flash(pos, 9.0, Color(0.25, 0.18, 0.12), 0.5)


## A glow sprite `size` m across at `pos` that fades out over `duration`,
## with a light of that colour out to `light_range` if given.
func _flash(pos: Vector3, size: float, color: Color, duration: float, light_range := 0.0, light_energy := 10.0) -> void:
	var s := Sprite3D.new()
	s.texture = ShipBuilder.glow_texture()
	s.material_override = ShipBuilder.glow_sprite_material(color, 4.0)
	s.pixel_size = size / 128.0
	s.position = pos
	add_child(s)
	var data := {"mat": s.material_override, "color": color}
	if light_range > 0.0:
		var l := OmniLight3D.new()
		l.light_color = color
		l.omni_range = light_range
		l.light_energy = light_energy
		s.add_child(l)
		data["light"] = l
		data["light_energy"] = light_energy
	_items.append([s, 0.0, duration, "fade", data])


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


func debris(pos: Vector3, base_vel: Vector3, count: int, size: float, livery: String) -> void:
	for i in count:
		if _items.size() > MAX_ACTIVE:
			return
		var mi := MeshInstance3D.new()
		mi.mesh = _debris_mesh(livery)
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
		mi.mesh = _debris_mesh(ship.def.livery)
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
		elif p.emitting:
			# Glinting frozen ice crystals sparkling inside the venting vacuum plume.
			v[2] -= dt
			if v[2] <= 0.0:
				v[2] = randf_range(0.08, 0.18)
				var par := p.get_parent() as Node3D
				if par != null:
					var wdir := (par.global_basis * p.direction).normalized()
					var wp := par.global_transform * p.position
					var dist := randf_range(2.0, p.initial_velocity_max * 0.75)
					var off := wdir * dist + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * (dist * 0.24)
					var sz := clampf(p.scale_amount_min * randf_range(0.45, 0.95), 0.7, 3.2)
					_glitter.cycle(Transform3D(Basis.from_scale(Vector3.ONE * sz), wp + off),
						Color(battle.time, randf_range(0.12, 0.28), 0.0, 0.0))
		if v[1] < -2.0:
			p.queue_free()
			_vents.remove_at(i)
			continue
		i += 1


## Multi-stage visual buildup during reactor containment failure (pulsing
## Cherenkov blue-white glow & plasma ejecta leaking from engineering).
func _step_reactor_breaches(dt: float) -> void:
	if battle == null:
		return
	var active_ships := {}
	for s in battle.ships:
		var ship: Ship = s
		if not ship.alive or ship.breach_timer <= 0.0 or ship.breach_kind != "reactor":
			continue
		active_ships[ship] = true
		var st: Dictionary = _breach_fx.get(ship, {})
		var rc: Vector3 = ship.mod["reactor"].aabb.get_center() if ship.mod.has("reactor") else Vector3(0.0, 0.0, ship.length * 0.2)
		var rr: float = maxf(ship.mod["reactor"].aabb.size.length() * 0.5, ship.length * 0.08) if ship.mod.has("reactor") else ship.length * 0.1
		if st.is_empty():
			var glow := Sprite3D.new()
			glow.texture = ShipBuilder.glow_texture()
			var mat := ShipBuilder.glow_sprite_material(CHERENKOV_GLOW, 0.0)
			glow.material_override = mat
			glow.position = rc
			glow.pixel_size = rr * 2.5 / 128.0
			glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ship.add_child(glow)
			var l := OmniLight3D.new()
			l.light_color = CHERENKOV_CORE
			l.omni_range = ship.length * 2.2
			l.light_energy = 0.0
			glow.add_child(l)
			st = {"max_t": maxf(ship.breach_timer, 0.5), "cd": 0.05, "glow": glow, "mat": mat, "light": l, "rc": rc, "rr": rr}
			_breach_fx[ship] = st
		var prog := clampf(1.0 - ship.breach_timer / float(st.max_t), 0.0, 1.0)
		var pulse_hz := lerpf(4.0, 18.0, prog)
		var pulse := 0.55 + 0.45 * sin(battle.time * pulse_hz * TAU)
		var energy := (0.4 + 6.5 * prog * prog) * (0.65 + 0.55 * pulse)
		var col := CHERENKOV_GLOW.lerp(CHERENKOV_CORE, prog * 0.75)
		var mat: StandardMaterial3D = st.mat
		mat.albedo_color = Color(col.r * energy, col.g * energy, col.b * energy, 1.0)
		var glow: Sprite3D = st.glow
		glow.pixel_size = float(st.rr) * (2.2 + 5.0 * prog * prog) * (0.85 + 0.25 * pulse) / 128.0
		var l: OmniLight3D = st.light
		l.light_energy = (1.5 + 14.0 * prog * prog) * (0.6 + 0.5 * pulse)
		st.cd -= dt
		if st.cd <= 0.0:
			st.cd = lerpf(0.24, 0.04, prog)
			var w_rc := ship.global_transform * rc
			var n_sparks := 1 + int(prog * 4.0)
			for k in n_sparks:
				var d := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()
				_spawn_streak(w_rc + d * rr * 0.6, ship.velocity + d * randf_range(40.0, 160.0 * (0.5 + prog)),
					Vector3(0.42, 0.82, 1.0), clampf(rr * 0.08, 0.35, 1.6), clampf(rr * 0.8, 5.0, 20.0),
					0.0009, randf_range(0.22, 0.5), 4.5 + prog * 3.0, 0.15)
	for s in _breach_fx.keys():
		if not active_ships.has(s):
			var st: Dictionary = _breach_fx[s]
			if is_instance_valid(st.glow):
				st.glow.queue_free()
			_breach_fx.erase(s)


## Camera-facing ribbons for railgun shots, arcs, PDC barrel heat & reactor breaches.
func _draw_trails(dt: float) -> void:
	_trail_mesh.clear_surfaces()
	_trail_open = false
	# Effects age whether or not there is a camera to draw them for.
	var cam := get_viewport().get_camera_3d()
	var draw := cam != null
	var cp := cam.global_position if draw else Vector3.ZERO
	# Railgun lines: muzzle to slug, dimming evenly and widening as they fade.
	for id in _rail_trails.keys():
		var tr: Array = _rail_trails[id]
		tr[2] += dt
		var t: float = tr[2] / RAIL_LINE_LIFE
		if t >= 1.0:
			_rail_trails.erase(id)
			continue
		if not draw or tr[0].distance_squared_to(tr[1]) < 1.0:
			continue
		var c := Color(RAIL_LINE, 0.8 * (1.0 - t) * (1.0 - t))
		_ribbon(tr[0], tr[1], cp, lerpf(0.0007, 0.0025, t), lerpf(0.4, 1.6, t), c, c)
	_draw_rail_guns(dt, cp, draw)
	_draw_hit_arcs(dt, cp, draw)
	_draw_pdc_heat(dt, cp, draw)
	_draw_breach_arcs(cp, draw)
	if _trail_open:
		_trail_mesh.surface_end()


## Barrel flashes along the live barrel (a gun keeps moving with its ship),
## arcs crawling along charged rails and lightning over just-fired mounts.
func _draw_rail_guns(dt: float, cp: Vector3, draw: bool) -> void:
	var i := 0
	while i < _rail_flashes.size():
		var fl: Array = _rail_flashes[i]
		fl[1] += dt
		var rg: Railgun = fl[0]
		var t: float = fl[1] / RAIL_FLASH_TIME
		if t >= 1.0 or not rg.ship.alive:
			_rail_flashes.remove_at(i)
			continue
		i += 1
		if not draw:
			continue
		var mp := rg.muzzle_world()
		var back := mp - rg.world_dir() * rg.barrel_length()
		# White-hot for the first 2/3, then cooling to violet.
		var hot := clampf(1.5 - t * 1.5, 0.0, 1.0)
		var fade := 1.0 - t
		var core := RAIL_VIOLET.lerp(Color.WHITE, hot)
		var len := rg.barrel_length()
		var lift := (cp - mp).normalized() * len * 0.08   # in front of the barrel mesh
		_ribbon(back + lift, mp + lift, cp, 0.001, len * 0.1, Color(RAIL_VIOLET, fade * 0.7), Color(RAIL_VIOLET, fade * 0.7))
		_ribbon(back + lift, mp + lift, cp, 0.0004, len * 0.035, Color(core, fade), Color(core, fade))
	var now: float = battle.time
	for g in _arc_guns.keys():
		var rg: Railgun = g
		var until: Vector2 = _arc_guns[g]
		var charged := now < until.x and rg.charge >= RAIL_ARC_CHARGE
		if not charged and now >= until.y or not rg.operational():
			_arc_guns.erase(g)
			continue
		if not draw:
			continue
		var mp := rg.muzzle_world()
		var len := rg.barrel_length()
		if mp.distance_squared_to(cp) > len * len * RAIL_ARC_RANGE * RAIL_ARC_RANGE:
			continue
		var dir := rg.world_dir()
		var w := len * 0.012
		# Arcs run along the rails, lifted toward the camera so the barrel
		# mesh doesn't hide them.
		var base := mp + (cp - mp).normalized() * len * 0.08
		if charged:
			# One to three arcs crawl along the channel between the rails,
			# more of them as the charge tops up.
			var n := 1 + int(randf() * 3.0 * (rg.charge - RAIL_ARC_CHARGE) / (1.0 - RAIL_ARC_CHARGE))
			for k in n:
				var s0 := randf_range(0.2, 1.0)
				var s1 := maxf(0.0, s0 - randf_range(0.2, 0.5))
				_arc(base - dir * len * s0, base - dir * len * s1, cp, len * 0.02, w)
		if now < until.y:
			# Lightning tendrils off the mount, reaching up to its size again.
			for k in 3:
				var out := (dir * randf_range(-0.2, 0.6) + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()).normalized()
				_arc(base - dir * len * randf() * 0.5, base + out * len * randf_range(0.3, 1.0), cp, len * 0.04, w)


## Brief violet/cyan electrical arcs leaping across railgun penetration breaches.
func _draw_hit_arcs(dt: float, cp: Vector3, draw: bool) -> void:
	var i := 0
	while i < _hit_arcs.size():
		var ha: Array = _hit_arcs[i]
		ha[3] += dt
		var ship: Ship = ha[0]
		if ha[3] >= ha[4] or not is_instance_valid(ship) or not ship.alive:
			_hit_arcs.remove_at(i)
			continue
		i += 1
		if not draw:
			continue
		var xf := ship.global_transform
		var w_entry := xf * (ha[1] as Vector3)
		var w_exit := xf * (ha[2] as Vector3)
		var max_d := clampf(ship.length * 40.0, 2000.0, 12000.0)
		if w_entry.distance_squared_to(cp) > max_d * max_d:
			continue
		var fade := 1.0 - float(ha[3]) / float(ha[4])
		var span := clampf(ship.length * 0.055, 2.2, 12.0)
		var w := clampf(ship.length * 0.004, 0.18, 0.9) * fade
		for p: Vector3 in [w_entry, w_exit]:
			var out := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized() * span * randf_range(0.5, 1.2)
			var c_glow := Color(RAIL_ARC_GLOW.lerp(RAIL_HIT_GLOW, randf() * 0.65), 0.75 * fade)
			var c_core := Color(RAIL_ARC_CORE, 0.85 * fade)
			_arc_colored(p, p + out, cp, span * 0.18, w, c_core, c_glow)


## Subtle incandescent barrel heat glow & firing shimmer on hot PDC turrets.
func _draw_pdc_heat(dt: float, cp: Vector3, draw: bool) -> void:
	if battle == null:
		return
	for s in battle.ships:
		var ship: Ship = s
		if not ship.alive:
			continue
		for p in ship.pdcs:
			if p.firing:
				_pdc_heat[p] = minf(1.0, float(_pdc_heat.get(p, 0.0)) + dt * 0.45)
	var r2 := PDC_HEAT_RANGE * PDC_HEAT_RANGE
	for k in _pdc_heat.keys():
		var p: PDC = k
		if not is_instance_valid(p.ship) or not p.ship.alive or p.module.detached or not p.module.functional():
			_pdc_heat.erase(k)
			continue
		var heat: float = _pdc_heat[k]
		if not p.firing:
			heat -= dt * 0.20
			if heat <= 0.0:
				_pdc_heat.erase(k)
				continue
			_pdc_heat[k] = heat
		if not draw or heat < 0.08:
			continue
		var mp := p._rig.muzzle_world()
		if mp.distance_squared_to(cp) > r2:
			continue
		var bdir := (p.ship.global_basis * p.aim_local).normalized()
		var blen := p._rig.barrel_length()
		var tip := mp + (cp - mp).normalized() * 0.12
		var base := tip - bdir * (blen * 0.65)
		var flick := randf_range(0.85, 1.25) if p.firing else 1.0
		var col := Color(1.0, lerpf(0.24, 0.62, heat), lerpf(0.04, 0.18, heat), clampf(heat * 0.72 * flick, 0.0, 0.9))
		var tip_col := Color(1.0, lerpf(0.45, 0.85, heat), lerpf(0.10, 0.36, heat), clampf(heat * 0.92 * flick, 0.0, 1.0))
		_ribbon(base, tip, cp, 0.0005, blen * 0.055 * (0.6 + 0.5 * heat), col, tip_col)


## Cherenkov blue-white electrical arcs leaking from reactors losing containment.
func _draw_breach_arcs(cp: Vector3, draw: bool) -> void:
	if not draw or _breach_fx.is_empty():
		return
	for s in _breach_fx.keys():
		var ship: Ship = s
		if not is_instance_valid(ship) or not ship.alive or ship.breach_timer <= 0.0:
			continue
		var st: Dictionary = _breach_fx[s]
		var prog := clampf(1.0 - ship.breach_timer / float(st.max_t), 0.0, 1.0)
		var w_rc := ship.global_transform * (st.rc as Vector3)
		var max_d := clampf(ship.length * 60.0, 4000.0, 24000.0)
		if w_rc.distance_squared_to(cp) > max_d * max_d:
			continue
		var rr: float = st.rr
		var n_arcs := 1 + int(prog * 5.0)
		var w := clampf(rr * 0.045, 0.25, 2.2) * (0.6 + 0.7 * prog)
		for k in n_arcs:
			var d0 := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()
			var d1 := (d0 + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 0.85).normalized()
			var a := w_rc + d0 * rr * randf_range(0.4, 1.1)
			var b := w_rc + d1 * rr * randf_range(1.0, 1.6 + prog * 1.4)
			var c_glow := Color(CHERENKOV_GLOW, 0.55 + 0.4 * prog)
			var c_core := Color(CHERENKOV_CORE, 0.7 + 0.3 * prog)
			_arc_colored(a, b, cp, rr * (0.14 + 0.16 * prog), w, c_core, c_glow)


## One jagged electrical arc from `a` to `b`, re-drawn at random every frame
## so it flickers: a thin near-white core (`w` wide up close) in a violet glow.
func _arc(a: Vector3, b: Vector3, cp: Vector3, jag: float, w: float) -> void:
	_arc_colored(a, b, cp, jag, w, Color(RAIL_ARC_CORE, 0.7), Color(RAIL_ARC_GLOW, 0.7))


func _arc_colored(a: Vector3, b: Vector3, cp: Vector3, jag: float, w: float, core_c: Color, glow_c: Color) -> void:
	var seg := b - a
	var side := seg.cross(a - cp)
	if side.length_squared() < 1e-8:
		return
	side = side.normalized()
	var up := side.cross(seg).normalized()
	var prev := a
	for k in range(1, 11):
		var f := k / 10.0
		var p := a + seg * f
		if k < 10:
			p += (side * randfn(0, 1) + up * randfn(0, 0.5)) * jag
		_ribbon(prev, p, cp, 0.0006, w * 3.0, glow_c, glow_c)
		_ribbon(prev, p, cp, 0.0002, w * 0.7, core_c, core_c)
		prev = p


func _ribbon(a: Vector3, b: Vector3, cp: Vector3, width_per_m: float, min_w: float, ca: Color, cb: Color, depth := 0) -> void:
	var seg := b - a
	if seg.length_squared() < 1e-6:
		return
	if not _trail_open:
		_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		_trail_open = true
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


func _debris_mesh(livery: String) -> Mesh:
	if _debris_meshes.has(livery):
		return _debris_meshes[livery]
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	bm.material = ShipBuilder.material(livery, "hull2")
	_debris_meshes[livery] = bm
	return bm


func step(dt: float) -> void:
	var pt := Prof.begin()
	for f in _fragments:
		f.step(dt)
	_step_vents(dt)
	_step_reactor_breaches(dt)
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
		if not is_instance_valid(node):
			_items.remove_at(i)
			continue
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
			"shockwave":
				var r := lerpf(float(data.r0), float(data.r1), pow(t, 0.58))
				node.scale = Vector3.ONE * r
				var sm: ShaderMaterial = data.mat
				sm.set_shader_parameter(&"progress", t)
			"rail_glow":
				# Dark while the slug's energy spreads, then a quick bloom that fades.
				var at: float = it[1] - RAIL_HIT_DELAY
				var m: StandardMaterial3D = data.mat
				var g: float = 0.0 if at < 0.0 else minf(at / 0.08, 1.0) * (1.0 - at / (it[2] - RAIL_HIT_DELAY))
				m.albedo_color = Color(RAIL_HIT_GLOW.r * g * 4.0, RAIL_HIT_GLOW.g * g * 4.0, RAIL_HIT_GLOW.b * g * 4.0, 1.0)
				var sp := node as Sprite3D
				sp.pixel_size = float(data.size) * (0.5 + 0.5 * clampf(at * 3.0, 0.0, 1.0)) / 128.0
			"fade":
				var m: StandardMaterial3D = data.mat
				var c: Color = data.color
				var f := (1.0 - t) * 4.0
				m.albedo_color = Color(c.r * f, c.g * f, c.b * f, 1.0)
				if data.has("light"):
					data.light.light_energy = float(data.get("light_energy", 6.0)) * (1.0 - t)
			"debris":
				node.position += data.vel * dt
				var w: Vector3 = data.w
				if w.length_squared() > 1e-8:
					node.basis = Basis(w.normalized(), w.length() * dt) * node.basis
		i += 1
