class_name Effects
extends Node3D
## Lightweight transient visual effects: explosions, flashes, sparks,
## muzzle flashes and tumbling debris. Flashes, lens streaks, sparks, wakes
## and debris are GPU/MultiMesh-pooled with a fixed OmniLight3D pool so massive
## 50v50 ToT salvos never spike draw calls or scene-node churn.

enum Scrap { PLATE, FRAME, DUCT, SHROUD, VESSEL, TRUSS }

const MAX_ACTIVE := 240          # remaining node-based items (fireballs, shockwaves, rail hit glows)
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
const RAIL_VIOLET := Color(0.59, 0.45, 0.78)
const RAIL_ARC_CORE := Color(0.91, 0.89, 1.0)
const RAIL_ARC_GLOW := Color(0.42, 0.3, 0.75)
const RAIL_LINE := Color(0.72, 0.68, 0.79)
const RAIL_HIT_GLOW := Color(0.55, 0.79, 0.87)
const MAX_GLITTER := 256
const MAX_STREAKS := 768         # GPU-flown ricochet sparks, molten slag & plasma ejecta
const MAX_PUFFS := 256           # GPU-faded torpedo cold-gas puffs & ignition flashes
const MAX_FLASHES := 512         # GPU-faded explosion flashes, torpedo puffs & anamorphic lens streaks
const MAX_WAKE := 8192           # torpedo wake segments (Torpedo.WAKE_LIFE / WAKE_STEP per burning torpedo)
const MAX_FX_LIGHTS := 8         # fixed OmniLight3D pool on Web/Compatibility
const MAX_FX_LIGHTS_FWD := 32    # Forward+ clustered light pool (eliminates breach/explosion light popping)
const MAX_LIGHT_REQS := 64
const MAX_DEBRIS_PER_LIVERY := 192
const COOK_OFF_DELAYS := [0.18, 0.49, 0.76]
const WARHEAD_SIZE := 60.0
const WARHEAD_COLOR := Color(0.45, 0.65, 1.0)
const CHERENKOV_CORE := Color(0.88, 0.97, 1.0)
const CHERENKOV_GLOW := Color(0.24, 0.66, 1.0)
const PDC_HEAT_RANGE := 420.0
const VENT_CULL_RANGE := 7500.0
const MAX_VENTS := 48
const VAPOR_LIFE := 0.87
const VAPOR_COUNT := 28
const SCARS_MIN := 48            # per-ship scar ring buffer, scaled with hull length
const SCARS_MAX := 160
const OPEN_SCARS := 4            # newest full breaches with recessed wall geometry
const SCAR_COOL_TIME := 12.0
const SCAR_SHADER := preload("res://shaders/hull_scar.gdshader")
const EJECTA_SHADER := preload("res://shaders/ejecta.gdshader")
const NOISE := preload("res://scripts/hull_finish.gd")
const SHOCKWAVE_SHADER := preload("res://shaders/shockwave.gdshader")
const FLASH_SHADER := preload("res://shaders/flash_pool.gdshader")
const MAX_FRAGMENTS := 48        # pieces torn off ships drifting at once (macro wrecks protected)
const MAX_TEAR_CHUNKS := 96      # real solid detached hull plates & seam tear-out chunks
const MAX_CHUNK_EXTRACTS := 24   # visible hull plates extracted per salvo so panels rip off instead of vanishing
const TEAR_FX_TIME := 26.0       # s severed cabling keeps sparking where a hull tore
const MAX_TEAR_FX := 64

var battle: Node
var _items: Array = []           # [node, age, duration, kind, data]
var _cloud_pool: Array[MeshInstance3D] = []
var _burst_pool: Array[MeshInstance3D] = []
var _cookoffs: Array[Dictionary] = []
var _vaporize_waves: Array[Dictionary] = []
var _plasma_noise: ImageTexture3D
var _sphere: SphereMesh
var _shockwave_mesh: ArrayMesh
var _debris_pools: Dictionary = {}  # (livery, shape) -> MultiMesh + packed arrays
var _debris_dt := 0.0
var _pool_time := 0.0   # last completed CPU effects step
var _pool_tick := -1
var _last_frac_pframe := -1
var _phys_skip_frac := 0
var _trail_mesh: ArrayMesh
var _strip_pos := PackedVector3Array()
var _strip_uv := PackedVector2Array()
var _strip_clock := PackedVector2Array()
var _strip_color := PackedColorArray()
var _strip_indices := PackedInt32Array()
var _vertices := 0
var _indices := 0
var _cam_fwd := Vector3.FORWARD
var _planes: Array[Plane] = []
var _rail_trails: Dictionary = {}  # id -> [muzzle, head, age, finished]
var _rail_flashes: Array = []      # [Railgun, age]: barrel flashes, drawn along the live barrel
var _arc_guns: Dictionary = {}     # Railgun -> Vector2(battle time its charge arcs, after-shot lightning end)
var _hit_arcs: Array = []          # [Ship, entry_local, exit_local, age, duration]
var _pdc_heat: Dictionary = {}     # PDC -> heat (0..1)
var _breach_fx: Dictionary = {}    # Ship -> {"max_t": float, "cd": float, "glow": Node3D, "mat": ShaderMaterial, "rc": Vector3, "rr": float, "light_e": float}
var _breach_ships: Array[Ship] = [] # Ships with active reactor containment countdowns
var _glitter: GpuPool
var _spray_pool: GpuPool
var _streaks: GpuPool
var _cold_puffs: GpuPool
var _ignitions: GpuPool
var _flashes: GpuPool
var _next_trail_id := 0
var _vents: Array[Vent] = []
var _vapor: GpuPool
var _vapor_left := 0.0
var _mist_rng := RandomNumberGenerator.new()
var _pierced_shader: Shader
static var _web_pierced_shader: Shader
var _scar_mesh: ArrayMesh
var _scars: Dictionary = {}        # Ship -> mark ring and active aperture materials
var _dents: Dictionary = {}        # Ship -> Array[Dictionary] of active 3D hull dents
var _hot_scars: Array = []         # [MultiMesh, index, age, seed, hole]
const MAX_HULL_DENTS := 6
const _DENT_P_NAMES: Array[StringName] = [&"dent_p0", &"dent_p1", &"dent_p2", &"dent_p3", &"dent_p4", &"dent_p5"]
const _DENT_D_NAMES: Array[StringName] = [&"dent_d0", &"dent_d1", &"dent_d2", &"dent_d3", &"dent_d4", &"dent_d5"]
var _scar_prune_t := 0.0
var _sparks: GpuPool
var _wakes: GpuPool
var adrift: Dictionary = {}  # CrewMember -> CrewDrift
var fragments: Array[ShipFragment] = []   # torn-off pieces still in the field (hittable)
var fragments_ver := 0                      # bumped whenever `fragments` changes
const WRECK_CELL := 1000.0                  # coarse grid torpedoes look wreckage up in
const WRECK_PAD := 300.0                    # covers a torpedo's step and the piece's own
const _NO_WRECK: Array[ShipFragment] = []
var _wreck_cells := {}                      # Vector3i -> Array[ShipFragment], in fragments order
var _wreck_version := -1
var _wreck_lo: Array[Vector3i] = []
var _wreck_hi: Array[Vector3i] = []
var _tear_fx: Array[TearFx] = []
var _tear_mats := {}                # quantized break_time bucket -> shared TEAR_SHADER ShaderMaterial
var _tear_chunks: Array[TearChunk] = []
var _tear_free_bounds := AABB()
var _tear_free_count := 0
var _tear_native_synced := false
var _tear_native_count := 0
var _tear_sync_pos := PackedVector3Array()
var _tear_sync_prev := PackedVector3Array()
var _tear_sync_rad := PackedFloat32Array()
const TEAR_CELL := 250.0
var _tear_grid: Dictionary = {}      # Vector3i -> Array[TearChunk] (free state==1 chunks)
var _tear_grid_pool: Array = []      # pooled bucket arrays to avoid per-tick GC churn
var _tear_grid_used := 0
var _tear_grid_stamp := 0
var _pending_seams: Array[Dictionary] = []
var _pending_chunks: Array[Dictionary] = []
var _orphaned_tasks: Array[int] = []
var _seam_extract_frame := -1
var _seam_extract_count := 0
var _light_pool: Array[OmniLight3D] = []
var _fx_light_cap := MAX_FX_LIGHTS
var _light_reqs: Array = []        # [pos, attach_node, local_off, color, range, base_energy, age, dur, fade_pow]
var _light_scored: Array = []      # reused scratch array for sorting active lights
var _dead_keys: Array = []         # reused scratch array for dict erasures
# Arc subdivision and particle counts depend on the camera. A change of
# viewpoint must never advance the simulation random stream.
var _vfx_rng := RandomNumberGenerator.new()


## The opening follows its section until the last broken cables go dark.
class TearFx:
	var source: Node3D
	var point: Vector3
	var cut: Dictionary
	var section: int
	var remaining := TEAR_FX_TIME
	var cooldown := 0.0
	var shed_at: float
	var held := 2
	var shed_done := false
	var parity: int


## Physical detached hull chunk or seam tear-out plate (solid two-sided geometry
## with real livery, inner lining, and molten laminate rim). Mode II/III plates
## stay tethered on the opening seam, physically hinging and dragging as the
## halves separate before snapping into torque-free anisotropic ballistic tumble.
class TearChunk:
	var root: Node3D
	var body: Node3D
	var owner_a: Node3D
	var owner_b: Node3D
	var section: int
	var com: Vector3
	var hinge: Vector3
	var snag: Vector3
	var hinge_axis: Vector3
	var outward: Vector3
	var mode: int
	var state := 0          # 0 = TETHERED_TEARING, 1 = FREE
	var prev_age := 0.0
	var age := 0.0
	var prev_peel_angle := 0.0
	var curr_peel_angle := 0.0
	var prev_peel_axis := Vector3.UP
	var curr_peel_axis := Vector3.UP
	var unzip_delay := 0.0
	var life := 24.0
	var velocity := Vector3.ZERO
	var ang_vel := Vector3.ZERO
	var inertia_body := Vector3.ONE
	var launch_vel := Vector3.ZERO
	var launch_omega := Vector3.ZERO
	var mass_t := 4.0
	var span := 2.0
	var sound_played := false
	var chunk_id := -1
	var started_at := 0.0
	var first_frame := true
	var birth_pframe := -1
	var birth_pin_owner := true
	var prev_pose := Transform3D.IDENTITY
	var curr_pose := Transform3D.IDENTITY
	var half_ext := Vector3.ONE * 0.5
	var local_center := Vector3.ZERO
	var radius := 1.0
	var livery := ""
	var parent_ship: Ship = null
	var parent_ship_b: Ship = null
	var parent_frag: ShipFragment = null
	var parent_frag_b: ShipFragment = null

	func impulse(j: Vector3, world_point: Vector3) -> void:
		velocity += j / maxf(mass_t, 0.5)
		var b := curr_pose.basis
		var r_local := b.transposed() * (world_point - curr_pose.origin)
		var j_local := b.transposed() * j
		var t_local := r_local.cross(j_local)
		ang_vel += b * Vector3(
			t_local.x / maxf(inertia_body.x, 0.25),
			t_local.y / maxf(inertia_body.y, 0.25),
			t_local.z / maxf(inertia_body.z, 0.25))
		if ang_vel.length_squared() > 144.0:
			ang_vel = ang_vel.normalized() * 12.0


## Only the opening follows the hull. Material that has already left it
## keeps its release velocity even when the section breaks away.
class Vent:
	var source: Node3D
	var point: Vector3
	var normal: Vector3
	var section: int
	var size: float
	var remaining: float
	var range_sq: float
	var pressure := 1.0
	var ice_cd := 0.0
	var mist_cd := 0.0
	var deflection := Vector3.ZERO
	var stream_speed := 0.5
	var elapsed := 0.0


static func vent_quad() -> QuadMesh:
	var vent_mesh := QuadMesh.new()
	vent_mesh.size = Vector2.ONE
	var vm := ShaderMaterial.new()
	vm.shader = preload("res://shaders/hull_vent.gdshader")
	vm.render_priority = 1 # Mist in front of the transparent scar still tests against solid hull depth.
	vm.set_shader_parameter(&"vapor", preload("res://scripts/hull_finish.gd").noise_map())
	vent_mesh.material = vm
	return vent_mesh


# The custom Web renderer links each lighting variant on first draw.
# Keep the *same* Shader that the offscreen viewport drew in the menu.
static func pierced_hull_shader() -> Shader:
	if _web_pierced_shader != null:
		return _web_pierced_shader
	var shader := Shader.new()
	shader.code = "#define PIERCED_HULL\n" + NOISE.SHADER.code
	if OS.has_feature("web") and ClassDB.class_exists(&"FleetBroadphase"):
		_web_pierced_shader = shader
	return shader


func _ready() -> void:
	_vfx_rng.seed = 0x5F3759DF
	_sphere = SphereMesh.new()
	_sphere.radius = 1.0
	_sphere.height = 2.0
	_sphere.radial_segments = 14
	_sphere.rings = 7
	if DisplayServer.get_name() != "headless":
		_shockwave_mesh = _burst_mesh()
		# One tileable density field for every fireball. Build it before combat
		# so the first detonation never has to generate or upload a volume.
		var noise := FastNoiseLite.new()
		noise.seed = 631
		noise.frequency = 0.088
		noise.fractal_octaves = 3
		var slices := noise.get_seamless_image_3d(64, 64, 64)
		_plasma_noise = ImageTexture3D.new()
		_plasma_noise.create(Image.FORMAT_L8, 64, 64, 64, false, slices)
	_trail_mesh = ArrayMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _trail_mesh
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/light_trail.gdshader")
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	add_child(mi)
	_mist_rng.seed = 0xEC1453
	_vapor = GpuPool.new(self, vent_quad(), MAX_VENTS * VAPOR_COUNT)
	_vapor.clear_cycle()
	_scar_mesh = _scar_disc()
	if DisplayServer.get_name() != "headless":
		CrewRig.prepare_mesh()
		_pierced_shader = pierced_hull_shader()
		# Eager renderers can prepare this variant during load.
		_pierced_shader.get_rid()
		# These are otherwise first requested during a hit, a breakup or
		# an ignition. Resolve the shaders before the simulation starts.
		for shader: Shader in [SCAR_SHADER, EJECTA_SHADER, SHOCKWAVE_SHADER,
				ShipBuilder.TEAR_SHADER, preload("res://shaders/reactor_leak.gdshader")]:
			shader.get_rid()
	var large_battle := Net.is_multiplayer() or Game.squadrons > 3
	var n_sparks := MAX_SPARKS if large_battle else 256
	var n_glitter := MAX_GLITTER if large_battle else 128
	var n_streaks := MAX_STREAKS if large_battle else 384
	var n_puffs := MAX_PUFFS if large_battle else 128
	var n_flashes := MAX_FLASHES if large_battle else 256
	var n_wake := MAX_WAKE if large_battle else 2048
	var spark_mat := ShaderMaterial.new()
	spark_mat.shader = preload("res://shaders/glow_burst.gdshader")
	spark_mat.set_shader_parameter(&"color", Vector3(1.0, 0.7, 0.4))
	spark_mat.set_shader_parameter(&"glow", ShipBuilder.glow_texture())
	var spark_mesh := QuadMesh.new()
	spark_mesh.size = Vector2.ONE
	spark_mesh.material = spark_mat
	_sparks = GpuPool.new(self, spark_mesh, n_sparks)
	var glitter_mat := spark_mat.duplicate() as ShaderMaterial
	glitter_mat.set_shader_parameter(&"color", Vector3(0.85, 0.95, 1.0))
	glitter_mat.set_shader_parameter(&"peak", 3.2)
	glitter_mat.set_shader_parameter(&"moving", true)
	var glitter_mesh := QuadMesh.new()
	glitter_mesh.size = Vector2.ONE
	glitter_mesh.material = glitter_mat
	_glitter = GpuPool.new(self, glitter_mesh, n_glitter)
	var streak_mat := ShaderMaterial.new()
	streak_mat.shader = preload("res://shaders/spark_streak.gdshader")
	var streak_quad := QuadMesh.new()
	streak_quad.size = Vector2.ONE
	streak_quad.material = streak_mat
	_streaks = GpuPool.new(self, streak_quad, n_streaks, true)
	_spray_pool = GpuPool.new(self, _spray_mesh(), 1536 if large_battle else 768)
	var puff_mat := spark_mat.duplicate() as ShaderMaterial
	puff_mat.set_shader_parameter(&"color", Vector3(0.76, 0.88, 1.0))
	puff_mat.set_shader_parameter(&"peak", 2.2)
	var puff_mesh := QuadMesh.new()
	puff_mesh.size = Vector2.ONE
	puff_mesh.material = puff_mat
	_cold_puffs = GpuPool.new(self, puff_mesh, n_puffs)
	var ign_mat := spark_mat.duplicate() as ShaderMaterial
	ign_mat.set_shader_parameter(&"color", Vector3(1.0, 0.90, 0.65))
	ign_mat.set_shader_parameter(&"peak", 3.0)
	var ign_mesh := QuadMesh.new()
	ign_mesh.size = Vector2.ONE
	ign_mesh.material = ign_mat
	_ignitions = GpuPool.new(self, ign_mesh, n_puffs)
	var flash_mat := ShaderMaterial.new()
	flash_mat.shader = FLASH_SHADER
	flash_mat.render_priority = 2 # Apply the flash over soot and escaping mist.
	flash_mat.set_shader_parameter(&"glow", ShipBuilder.glow_texture())
	var flash_mesh := QuadMesh.new()
	flash_mesh.size = Vector2.ONE
	flash_mesh.material = flash_mat
	_flashes = GpuPool.new(self, flash_mesh, n_flashes)
	var wake_mat := ShaderMaterial.new()
	wake_mat.shader = preload("res://shaders/torp_wake.gdshader")
	wake_mat.set_shader_parameter(&"life", Torpedo.WAKE_LIFE)
	var wake_mesh := QuadMesh.new()
	wake_mesh.size = Vector2.ONE
	wake_mesh.material = wake_mat
	_wakes = GpuPool.new(self, wake_mesh, n_wake)
	# Fixed OmniLight3D pool: explosions, warheads, railguns and reactor breaches
	# share up to _fx_light_cap active lights prioritized by distance/brightness.
	_fx_light_cap = MAX_FX_LIGHTS if (ShipBuilder.compatibility_effects or OS.has_feature("mobile")) else MAX_FX_LIGHTS_FWD
	for k in _fx_light_cap:
		var l := OmniLight3D.new()
		l.shadow_enabled = false
		l.visible = false
		l.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(l)
		_light_pool.append(l)


## Standalone fallback: ensures RenderLod runs once per rendered frame even if
## Battle._process hasn't called RenderLod.update() yet (deduplicated per frame).
func _process(dt: float) -> void:
	# Defer heavy fracture mesh uploads onto non-physics render frames (which
	# take ~3 ms vs ~20 ms on physics ticks) so 30 Hz physics frames don't spike
	# over the 33.33 ms double-tick threshold in 1000v1000 combat.
	var pframe := Engine.get_physics_frames()
	var is_phys_frame := pframe != _last_frac_pframe
	_last_frac_pframe = pframe
	var skip_frac: bool = is_phys_frame and battle != null and battle.ships.size() >= 600 and _phys_skip_frac < 2
	var did_upload := false
	if skip_frac:
		_phys_skip_frac += 1
	else:
		_phys_skip_frac = 0
		var frac_budget := 400 if (OS.has_feature("web") or is_phys_frame) else 3000
		did_upload = ShipBuilder.pump_fractures(frac_budget)
	if did_upload and not _pending_chunks.is_empty():
		_drain_pending_chunks(false)
	if battle != null:
		if not _tear_chunks.is_empty():
			_align_tear_chunks()
		if not _light_scored.is_empty():
			_align_lights()
		RenderLod.update(battle, dt)


func eject_crew(c: CrewMember, ship: Ship, launch: Dictionary) -> void:
	var body := CrewDrift.new(c, ship, launch)
	add_child(body)
	body.reset_physics_interpolation()
	adrift[c] = body


func clear_all() -> void:
	for body: CrewDrift in adrift.values():
		body.queue_free()
	adrift.clear()
	for it in _items:
		var n: Node = it[0] if (it is Array and not it.is_empty()) else null
		if n != null and is_instance_valid(n):
			n.queue_free()
	_items.clear()
	_cookoffs.clear()
	_vaporize_waves.clear()
	_rail_trails.clear()
	_rail_flashes.clear()
	_arc_guns.clear()
	_hit_arcs.clear()
	_pdc_heat.clear()
	for k in _breach_fx:
		var bf: Dictionary = _breach_fx[k]
		var g: Node = bf.get("glow")
		if g != null and is_instance_valid(g):
			g.queue_free()
	_breach_fx.clear()
	_breach_ships.clear()
	# The battle clock resets between multiplayer rounds. Retain the pool
	# allocations but discard all old shader timestamps and debris.
	for pool: GpuPool in [_vapor, _sparks, _glitter, _streaks, _spray_pool, _cold_puffs,
			_ignitions, _flashes, _wakes]:
		pool.clear_cycle()
	_pool_time = 0.0
	_pool_tick = -1
	_last_frac_pframe = -1
	for debris: Dictionary in _debris_pools.values():
		debris.count = 0
		debris.next = 0
		debris.mm.visible_instance_count = 0
		debris.mmi.hide()
	_vapor_left = 0.0
	_vents.clear()
	for k in _scars:
		if is_instance_valid(k):
			_close_apertures(k, _scars[k])
		# Its ship may already have freed the scar mesh between rounds.
		var mmi: Variant = (_scars[k] as Dictionary).get("mmi")
		if mmi != null and is_instance_valid(mmi):
			mmi.queue_free()
	_scars.clear()
	for k in _dents:
		if is_instance_valid(k) and (k as Ship).hull_mesh != null:
			_clear_dents_on_mesh((k as Ship).hull_mesh)
	_dents.clear()
	_hot_scars.clear()
	for fr in fragments:
		if fr != null and is_instance_valid(fr):
			fr.queue_free()
	fragments.clear()
	fragments_ver += 1
	_wreck_cells.clear()
	_tear_fx.clear()
	_tear_mats.clear()
	_cancel_pending_seams()
	_pending_chunks.clear()
	_clear_tear_chunks()
	_light_reqs.clear()
	_light_scored.clear()
	for l in _light_pool:
		if l != null and is_instance_valid(l):
			l.visible = false
	if _trail_mesh != null:
		_trail_mesh.clear_surfaces()
		_vertices = 0
		_indices = 0


func _exit_tree() -> void:
	_cancel_pending_seams()
	_tear_native_synced = false
	_sync_native_tears(0)
	RenderLod.cleanup()
	adrift.clear()
	_items.clear()
	_cookoffs.clear()
	_vaporize_waves.clear()
	_cloud_pool.clear()
	_burst_pool.clear()
	_debris_pools.clear()
	_rail_trails.clear()
	_rail_flashes.clear()
	_arc_guns.clear()
	_hit_arcs.clear()
	_pdc_heat.clear()
	_breach_fx.clear()
	_breach_ships.clear()
	_vents.clear()
	_scars.clear()
	_dents.clear()
	_hot_scars.clear()
	fragments.clear()
	_tear_fx.clear()
	_tear_mats.clear()
	_pending_chunks.clear()
	_tear_chunks.clear()
	_light_pool.clear()
	_light_reqs.clear()
	_light_scored.clear()
	_dead_keys.clear()


func _spawn_flash(pos: Vector3, vel: Vector3, w: float, h: float, color: Color, duration: float, peak := 4.0, fade_pow := 1.0, radius := 0.0, at := -1.0) -> void:
	# Battle time can trail physics by one tick. Align the onset of a
	# volume flash with the first visible frame of the breach or ejecta.
	var lag := 1.0 / Engine.physics_ticks_per_second if radius > 0.0 else 0.0
	_flashes.cycle(
		Transform3D(Basis(vel, Vector3(color.r, color.g, color.b), Vector3(w, h, radius)), pos - vel * lag),
		Color(at if at >= 0.0 else battle.time - lag, duration, peak, fade_pow))


func _add_light(pos: Vector3, color: Color, light_range: float, energy: float, duration: float,
		fade_pow := 1.0, attach: Node3D = null, local_off := Vector3.ZERO, drift := Vector3.ZERO) -> void:
	if light_range <= 0.0 or energy <= 0.0 or duration <= 0.0:
		return
	if attach == null and battle != null and battle.ships.size() >= 600 and battle.camera != null:
		var max_d := light_range + 4500.0
		if pos.distance_squared_to(battle.camera.global_position) > max_d * max_d:
			return
	if _light_reqs.size() >= MAX_LIGHT_REQS:
		_light_reqs.pop_front()
	_light_reqs.append([pos, attach, local_off, color, light_range, energy, 0.0, duration, fade_pow, drift])


## Starts the line of a railgun slug fired from `from`; returns its id for
## update_rail_trail().
func rail_trail(from: Vector3, superweapon := false) -> int:
	_next_trail_id += 1
	_rail_trails[_next_trail_id] = [from, from, 0.0, false, superweapon]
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


## A railgun firing: barrel flash, muzzle glow, lens streaks, a pooled light on
## the hull and lightning over the mount afterwards.
func rail_fire(rg: Railgun) -> void:
	_rail_flashes.append([rg, 0.0])
	_arc_guns[rg] = Vector2(-1.0, battle.time + RAIL_ARC_AFTER)
	var mw := rg.muzzle_world()
	var mp := rg.ship.to_local(mw)
	var size := rg.barrel_length()
	var vel := rg.ship.velocity
	if rg.superweapon:
		# Keep the overexposed core inside the jaws. The much dimmer
		# lens scatter extends beyond them without a solid blue disc.
		var mag_col := Color(0.64, 0.57, 1.0)
		var mag_core := Color(0.9, 0.95, 1.0)
		_spawn_flash(mw, vel, size * 1.9, size * 1.7, mag_core, RAIL_FLASH_TIME * 1.7, 5.6, 1.55)
		_spawn_flash(mw, vel, size * 14.0, size * 0.16, mag_col, RAIL_FLASH_TIME * 1.5, 2.75, 1.3)
		_spawn_flash(mw, vel, size * 8.8, size * 7.7, mag_col, RAIL_FLASH_TIME * 1.6, 1.25, 1.7)
	else:
		_spawn_flash(mw, vel, size * 0.3, size * 0.3, RAIL_ARC_CORE, RAIL_FLASH_TIME, 4.0)
		_spawn_flash(mw, vel, size * 4.0, size * 0.03, RAIL_VIOLET, RAIL_FLASH_TIME * 0.4, 4.0)
		_spawn_flash(mw, vel, size * 2.5, size * 0.02, RAIL_ARC_CORE, RAIL_FLASH_TIME * 0.25, 4.0)
	_add_light(mw, RAIL_ARC_CORE, size * 12.0, 6.0, RAIL_FLASH_TIME, 1.0, rg.ship, mp)


## Optional GPU-pooled PDC muzzle flash for callers wanting zero per-mount Sprite3Ds.
func pdc_flash(pos: Vector3, vel: Vector3, size: float) -> void:
	_spawn_flash(pos, vel, size, size, Color(1.0, 0.75, 0.4), 0.06, 2.2)


## Keeps arcs crawling along a railgun's rails (call while it tops up its
## charge); they die down RAIL_ARC_HOLD after the last call.
func rail_charging(rg: Railgun) -> void:
	if battle != null and battle.ships.size() >= 600 and rg.ship != null and not rg.ship.lod_near:
		return
	var v: Vector2 = _arc_guns.get(rg, Vector2(-1.0, -1.0))
	v.x = battle.time + RAIL_ARC_HOLD
	_arc_guns[rg] = v


# A strip of cladding and four thin flakes share one instance. UV.x
# identifies each piece, so it can spin separately in the shader.
static func _spray_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var ids := PackedVector2Array()
	var indices := PackedInt32Array()
	# Four solid sections carry the two sheared edges around the fold.
	var section := [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]
	for z: float in [-0.5, -0.13, 0.21, 0.5]:
		for corner: Vector2 in section:
			vertices.append(Vector3(corner.x, corner.y, z))
			ids.append(Vector2.ZERO)
	for row in 3:
		for j in 4:
			var a := row * 4 + j
			var b := row * 4 + (j + 1) % 4
			indices.append_array(PackedInt32Array([a, a + 4, b, b, a + 4, b + 4]))
	indices.append_array(PackedInt32Array([0, 1, 2, 0, 2, 3, 12, 14, 13, 12, 15, 14]))
	# The offcuts are double-sided and keep one crease each. This
	# limits the entire group to 44 triangles in the shared pool.
	for i in 4:
		var a := vertices.size()
		for z: float in [-0.5, 0.0, 0.5]:
			vertices.append(Vector3(-0.5, 0.5, z))
			vertices.append(Vector3(0.5, 0.5, z))
			ids.append(Vector2(i + 1, 0))
			ids.append(Vector2(i + 1, 0))
		for j in [0,2,1, 1,2,3, 2,4,3, 3,4,5]:
			indices.append(a + j)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = ids
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/metal_spray.gdshader")
	mat.set_shader_parameter(&"weather", NOISE.noise_map())
	mesh.surface_set_material(0, mat)
	return mesh


## Folds of incandescent foil, chips and dark plate fragments. Compute once
## on impact, then leave the ballistic travel and spin to the GPU. Only
## cosmetic material comes off here. The joint graph owns actual sections.
func _spray(ship: Ship, local: Vector3, normal: Vector3, diameter: float, count: int, speed: float, shedding := false, at := -1.0) -> void:
	ship.sync_node_pose()
	var pos := ship.global_transform * local
	var axis := (ship.global_basis * normal).normalized()
	var drift := ship.velocity + ship.ang_vel.cross(ship.global_basis * local)
	var forward := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var lateral := forward.cross(axis)
	for i in count:
		var angle := _vfx_rng.randf_range(0.0, TAU)
		var radial := forward * sin(angle) + lateral * cos(angle)
		# Most of the shed foil is fine swarf. Keep a few larger folds.
		var scale_sample := _vfx_rng.randf_range(0.0, 1.0)
		var width := (0.016 + 0.078 * scale_sample * scale_sample) * diameter
		var scale := Vector3(width, width * 0.098, width * _vfx_rng.randf_range(1.8, 4.1))
		var direction := (axis + radial * _vfx_rng.randf_range(0.15, 2.9)).normalized()
		var velocity := drift + direction * speed * _vfx_rng.randf_range(0.15, 1.25)
		var spin := (radial + axis * _vfx_rng.randf_range(-0.8, 0.8)) * _vfx_rng.randf_range(2.5, 21.0)
		var start := pos + (axis * 0.092 + radial * _vfx_rng.randf_range(0.03, 0.16)) * diameter
		var heat := _vfx_rng.randf_range(0.24, 1.09) if i % 3 else 0.0
		var span := _vfx_rng.randf_range(0.74, 2.48)
		# Metal from the failed joint is visible in reflected light
		# after it cools. Ordinary hits keep their brief spray.
		if shedding:
			span *= 3.6
			scale *= 1.04
			spin *= 0.72 / sqrt(0.76 + scale.z)
		else:
			scale *= 0.31
		_spray_pool.cycle(Transform3D(Basis(velocity, scale, spin), start), Color(at if at >= 0.0 else battle.time, span, angle, heat))


func _impact_flash(ship: Ship, p: Vector3, n: Vector3, diameter: float, pierced: bool) -> void:
	ship.sync_node_pose()
	var local := p + n * diameter * 0.28
	var pos := ship.global_transform * local
	var drift := ship.velocity + ship.ang_vel.cross(ship.global_basis * local)
	var light := Color(1.0, 0.67, 0.39) if pierced else Color(1.0, 0.77, 0.51)
	_add_light(pos, light, diameter * 3.4, diameter * diameter * 3.2, 0.28, 2.65, ship, local)
	var axis := ship.global_basis * n
	_spawn_flash(pos - axis * diameter * 0.18, drift, diameter * 2.12, diameter * 1.92,
		Color(1.0, 0.86, 0.67), 0.112, 4.6, 2.9, diameter * 0.51)
	_spray(ship, p, n, diameter, 32 if pierced else 12, 64.0 if pierced else 38.0)
	if pierced and _items.size() < MAX_ACTIVE and _nearby(pos):
		_cloud(pos, diameter * 1.98, Color(1.0, 0.63, 0.24), 0.30, drift + axis * 16.0, axis)


func _nearby(pos: Vector3) -> bool:
	var camera := get_viewport().get_camera_3d()
	return camera != null and camera.global_position.distance_squared_to(pos) < 4600.0 * 4600.0


## A slug striking `ship` (`hit` from Ship.hit_test). One that punches
## through leaves glitter, molten slag droplets erupting from entry and exit,
## brief internal cyan/violet electrical arcs, and a pale cyan glow blooming
## through the holes; one stopped by armor glitters where it struck.
func rail_hit(ship: Ship, hit: Dictionary, penetrated: bool) -> void:
	ship.sync_node_pose()
	if not ship._has_hull_mod:
		ship._has_hull_mod = true
		RenderLod.mark_ship_dirty(ship)
	var entry: Vector3 = hit.point
	var dir: Vector3 = hit.dir
	var diameter := clampf(ship.length * 0.03, 2.0, 9.0)
	var mark := impact_scar(ship, entry, dir, hit.normal, hit.box,
		diameter * (1.0 if penetrated else 0.7), 1.0 if penetrated else 0.0)
	if mark.is_empty():
		return
	entry = mark[0]
	_impact_flash(ship, entry, mark[1], diameter, penetrated)
	if hit.leak:
		vent(ship, entry, mark[1])
	var xf := ship.global_transform
	var speck := clampf(ship.length * 0.012, 1.5, 6.0)
	if not penetrated:
		for k in 4:
			_glitter.cycle(Transform3D(Basis(Vector3.RIGHT * speck * _vfx_rng.randf_range(0.12, 0.36), ship.velocity, Vector3.BACK), xf * entry),
				Color(battle.time, 0.3, 0.0, 0.0))
		return
	var ex := _exit_scar(ship, hit, diameter * 1.4, 1.0)
	var exit: Vector3 = ex[0] if not ex.is_empty() else entry
	if not ex.is_empty():
		_impact_flash(ship, exit, ex[1], diameter * 1.19, true)
	for k in 14:
		var origin := entry.lerp(exit, _vfx_rng.randf())
		var scatter := _gaussian_vector()
		var p := origin + scatter * speck * 0.23
		var drift := ship.velocity + ship.ang_vel.cross(xf.basis * p) + xf.basis * scatter * 11.0
		var width := speck * _vfx_rng.randf_range(0.086, 0.29)
		_glitter.cycle(Transform3D(Basis(Vector3.RIGHT * width, drift, Vector3.BACK), xf * p),
			Color(battle.time, _vfx_rng.randf_range(0.083, 0.21), 0.0, 0.0))
	# Molten glowing slag droplets: back-spatter from entry and high-velocity jet from exit.
	var w_entry := xf * entry
	var w_exit := xf * exit
	var w_dir := (xf.basis * dir).normalized()
	var h_norm: Vector3 = hit.normal
	var w_n := (xf.basis * h_norm).normalized()
	var slag_scale := clampf(ship.length * 0.008, 0.35, 1.6)
	for k in 10:
		var sp_dir := (-w_dir * 0.55 + w_n * 0.45 + _gaussian_vector() * 0.55).normalized()
		var v := ship.velocity + sp_dir * _vfx_rng.randf_range(45.0, 140.0)
		var amber := _vfx_rng.randf_range(0.55, 0.78)
		var warmth := inverse_lerp(0.55, 0.78, amber)
		var scale := slag_scale * (0.50 + warmth * warmth * 0.53)
		_spawn_streak(w_entry, v, Vector3(1.0, amber, 0.2), scale * 0.055, scale * 3.2,
			0.00049, _vfx_rng.randf_range(0.4, 0.85), 4.5, 0.85, sp_dir)
	for k in (14 if not ex.is_empty() else 0):
		var ej_dir := (w_dir + _gaussian_vector() * 0.32).normalized()
		var v := ship.velocity + ej_dir * _vfx_rng.randf_range(90.0, 260.0)
		var amber := _vfx_rng.randf_range(0.48, 0.72)
		var warmth := inverse_lerp(0.48, 0.72, amber)
		var scale := slag_scale * (0.50 + warmth * warmth * 0.53)
		_spawn_streak(w_exit, v, Vector3(1.0, amber, 0.16), scale * 0.065, scale * 4.3,
			0.00056, _vfx_rng.randf_range(0.45, 0.95), 5.0, 0.9, ej_dir)
	# Brief internal violet/cyan electrical arcs leaping across the entry/exit breach rims.
	if not ex.is_empty() and _hit_arcs.size() < 24:
		_hit_arcs.append([ship, entry, exit, 0.0, 0.55])


## Glancing orange-white ricochet spark streaks bouncing off sloped armor.
func ricochet(pos: Vector3, refl_dir: Vector3, normal: Vector3, ship_vel: Vector3, is_rail := false) -> void:
	var count := 12 if is_rail else 3
	var base_spd := 190.0 if is_rail else 95.0
	var base_w := 0.55 if is_rail else 0.24
	var base_l := 12.0 if is_rail else 5.0
	var base_dur := 0.48 if is_rail else 0.24
	for k in count:
		var spread := 0.28 if is_rail else 0.34
		var d := (refl_dir + normal * _vfx_rng.randf_range(0.08, 0.32) + _gaussian_vector() * spread).normalized()
		var spd := base_spd * _vfx_rng.randf_range(0.65, 1.45)
		var col := Vector3(1.0, _vfx_rng.randf_range(0.68, 0.88), _vfx_rng.randf_range(0.28, 0.48))
		_spawn_streak(pos, ship_vel + d * spd, col, base_w * _vfx_rng.randf_range(0.7, 1.3), base_l * _vfx_rng.randf_range(0.6, 1.5),
			0.00075 if is_rail else 0.00045, base_dur * _vfx_rng.randf_range(0.7, 1.35), 5.2 if is_rail else 4.2, 0.75, d)


## Pressurized cold-gas launch puff as a torpedo clears its tube.
func torpedo_launch_puff(pos: Vector3, ship_vel: Vector3, launch_dir: Vector3) -> void:
	for k in 4:
		var off := launch_dir * _vfx_rng.randf_range(0.5, 4.5) + _gaussian_vector() * _vfx_rng.randf_range(0.4, 1.4)
		var sz := _vfx_rng.randf_range(3.5, 8.0)
		_cold_puffs.cycle(Transform3D(Basis.from_scale(Vector3.ONE * sz), pos + off),
			Color(battle.time, _vfx_rng.randf_range(0.35, 0.65), 0.0, 0.0))
	for k in 5:
		var d := (launch_dir + _gaussian_vector() * 0.45).normalized()
		_spawn_streak(pos, ship_vel + d * _vfx_rng.randf_range(40.0, 95.0), Vector3(0.68, 0.86, 1.0),
			0.35, 4.5, 0.0005, _vfx_rng.randf_range(0.3, 0.55), 2.4, 0.0, d)


## Subtle cold-gas attitude puff during a torpedo's 0.8s coast before ignition.
func torpedo_coast_puff(pos: Vector3, vel: Vector3, up_dir: Vector3) -> void:
	for sgn: float in [-1.0, 1.0]:
		var d := (up_dir * sgn + _gaussian_vector() * 0.25).normalized()
		_cold_puffs.cycle(Transform3D(Basis.from_scale(Vector3.ONE * _vfx_rng.randf_range(2.2, 4.0)), pos + d * 0.8),
			Color(battle.time, _vfx_rng.randf_range(0.22, 0.38), 0.0, 0.0))
		_spawn_streak(pos, vel + d * _vfx_rng.randf_range(25.0, 55.0), Vector3(0.72, 0.88, 1.0),
			0.22, 2.8, 0.00035, _vfx_rng.randf_range(0.18, 0.32), 2.0, 0.0, d)


## Crisp bright fusion-drive ignition flash when a torpedo's drive lights up.
func torpedo_ignition(pos: Vector3, vel: Vector3, exhaust_dir: Vector3) -> void:
	_ignitions.cycle(Transform3D(Basis.from_scale(Vector3.ONE * _vfx_rng.randf_range(5.5, 8.0)), pos),
		Color(battle.time, 0.18, 0.0, 0.0))
	for k in 6:
		var d := (exhaust_dir + _gaussian_vector() * 0.38).normalized()
		_spawn_streak(pos, vel + d * _vfx_rng.randf_range(80.0, 175.0), Vector3(1.0, 0.86, 0.45),
			0.32, 6.0, 0.0005, _vfx_rng.randf_range(0.16, 0.30), 4.2, 0.65, d)
	_spawn_flash(pos, vel, 16.0, 0.48, Color(1.0, 0.88, 0.58), 0.16, 4.0)


func _spawn_streak(pos: Vector3, vel: Vector3, color_lin: Vector3, width_m: float, length_m: float,
		w_per_m: float, duration: float, peak_energy: float, cool_shift: float, axis: Vector3) -> void:
	var slot := _streaks.cycle(Transform3D(Basis(vel, color_lin, Vector3(width_m, length_m, w_per_m)), pos),
		Color(battle.time, duration, peak_energy, cool_shift))
	# Motion inherits ship velocity. Tail direction is relative to the
	# source so a fast ship cannot align every spark with its orbit.
	var encoded := axis * 0.5 + Vector3.ONE * 0.5
	_streaks.mm.set_instance_color(slot, Color(encoded.x, encoded.y, encoded.z))


## A flat glow across the screen through `pos`, local to `parent`
## (anamorphic lens flare), routed through the GPU flash pool (0 scene nodes).
func _lens_streak(parent: Node3D, pos: Vector3, w: float, h: float, color: Color, duration: float) -> void:
	var wp := pos if parent == self else parent.global_transform * pos
	var vel := (parent as Ship).velocity if parent is Ship else Vector3.ZERO
	_spawn_flash(wp, vel, w, h, color, duration, 4.0)


## Atmosphere venting from a hull breach at a ship-local point: pressurized
## backlit vacuum mist plus glinting frozen ice crystals stepped in _step_vents.
func vent(ship: Ship, local_p: Vector3, local_n: Vector3, duration := 18.0) -> void:
	var section := ship.structure.section_at(local_p)
	if ship.structure.has_section(section):
		_add_vent(ship, ship.length, local_p, local_n, duration, section)


func _add_vent(parent: Node3D, length: float, local_p: Vector3, local_n: Vector3,
		duration: float, section: int) -> void:
	if _vents.size() >= MAX_VENTS or local_n.is_zero_approx():
		return
	var v := Vent.new()
	v.source = parent
	v.section = section
	v.normal = local_n.normalized()
	v.point = local_p + v.normal * 0.06
	v.remaining = duration
	v.range_sq = clampf(length * 40.0, 5500.0, VENT_CULL_RANGE) ** 2
	v.size = clampf(length * 0.02, 1.5, 8.0)
	v.ice_cd = _vfx_rng.randf_range(0.04, 0.14)
	_vents.append(v)


## Concentrate the triangles on the cut face and crest. A
## single broad ring carries the soot falloff out onto intact material.
static func _scar_disc() -> ArrayMesh:
	const SEGMENTS := 20
	var points := PackedVector3Array([Vector3.ZERO])
	var normals := PackedVector3Array([Vector3.BACK])
	var tex := PackedVector2Array([Vector2.ZERO])
	var indices := PackedInt32Array()
	for radius: float in [0.121, 0.194, 0.258, 0.332, 0.505, 1.0]:
		var start := points.size()
		for i in SEGMENTS:
			var p := Vector2.from_angle(i * TAU / SEGMENTS) * radius
			points.append(Vector3(p.x, p.y, 0) * 0.5)
			normals.append(Vector3.BACK)
			tex.append(p)
			var a := start + i
			var b := start + (i + 1) % SEGMENTS
			if start == 1:
				indices.append_array(PackedInt32Array([0, b, a]))
			else:
				indices.append_array(PackedInt32Array([a - SEGMENTS, b, a, a - SEGMENTS, b - SEGMENTS, b]))
	# Independent strips off the inner lip. The second UV encodes
	# distance along a strip and which corner is being peeled up.
	var strips := PackedVector2Array()
	strips.resize(points.size())
	for i: int in [0, 2, 5, 9, 14, 15]:
		var root := points.size()
		for j in 3:
			for k in 2:
				var p := Vector2.from_angle((i + k) * TAU / SEGMENTS) * 0.258
				points.append(Vector3(p.x, p.y, 0) * 0.5)
				normals.append(Vector3.BACK)
				tex.append(p)
				strips.append(Vector2(j * 0.5, (i + 1) * (1 if k else -1)))
		for j in 2:
			var a := root + 2 * j
			# Both sides of the folded sheet can be seen.
			indices.append_array(PackedInt32Array([a, a + 1, a + 2, a + 1, a + 3, a + 2,
				a, a + 2, a + 1, a + 1, a + 2, a + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = tex
	arrays[Mesh.ARRAY_TEX_UV2] = strips
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := ShaderMaterial.new()
	material.shader = SCAR_SHADER
	material.set_shader_parameter(&"damage_noise", preload("res://scripts/hull_finish.gd").noise_map())
	mesh.surface_set_material(0, material)
	mesh.custom_aabb = AABB(Vector3(-0.5, -0.5, -0.25), Vector3(1.0, 1.0, 0.46))
	return mesh


## Persistent scorch / breach mark on a hull at a ship-local surface point.
## Absolute hole size ranges from 0 (scorch) to 1. Exits use negative values.
func hull_scar(ship: Ship, local_p: Vector3, local_n: Vector3, size: float, hole: float, face := AABB(), travel := Vector3.ZERO) -> void:
	if not is_instance_valid(ship) or local_n.length_squared() < 1e-6:
		return
	# Mesh contacts are already on the struck facet. Lifting them onto the
	# tallest nearby fitting can leave the entire hole hovering above it.
	# Reserve the footprint search for fallback hits on collision boxes.
	if face.size != Vector3.ZERO:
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
		mmi.custom_aabb = ship.hull_bounds.grow(2.0 * size)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = clampf(ship.length * 90.0, 12000.0, 28000.0)
		ship.add_child(mmi)
		# The renderer may still return the last interpolated frame when a
		# plate detaches. Keep its fixed transforms and flat-mark data here.
		var poses: Array[Transform3D] = []
		poses.resize(mm.instance_count)
		var marks := PackedColorArray()
		marks.resize(mm.instance_count)
		entry = {"mm": mm, "mmi": mmi, "next": 0, "cuts": {}, "materials": [], "poses": poses, "marks": marks}
		_scars[ship] = entry
	var n := local_n.normalized()
	var ref := Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
	var x := ref.cross(n).normalized()
	# Align the long axis with projected travel. Narrow the cross axis
	# rather than expanding beyond the space reserved by fit_to_face.
	var angle := _vfx_rng.randf() * TAU
	var tangent := travel.normalized().slide(n)
	x = tangent.normalized() if tangent.length_squared() > 0.001 else x.rotated(n, angle)
	var width := 1.0 - 0.47 * tangent.length_squared()
	var b := Basis(x, n.cross(x) * width, n) * Basis.from_scale(Vector3.ONE * size)
	var mm: MultiMesh = entry.mm
	var idx: int = entry.next % mm.instance_count   # ring buffer: oldest scars are reused
	entry.next += 1
	mm.visible_instance_count = mini(entry.next, mm.instance_count)
	entry.poses[idx] = Transform3D(b, local_p + n * clampf(0.007 * size, 0.008, 0.045))
	mm.set_instance_transform(idx, entry.poses[idx])
	var seed := _vfx_rng.randf()
	# A negative cooling interval enables the brief internal discharge
	# on full cut-throughs. It follows this mark onto any released piece.
	var cooling := minf(SCAR_COOL_TIME, size * 4.0)
	if absf(hole) >= 1.0 and not travel.is_zero_approx():
		cooling = -cooling
	if entry.cuts.erase(idx):
		if entry.cuts.is_empty():
			_close_apertures(ship, entry)
		else:
			_write_apertures(entry)
	var data := Color(battle.time, seed, hole, cooling)
	entry.marks[idx] = data
	if absf(hole) >= 1.0 and _pierce(ship, entry, idx, local_p, b):
		# The integer part flags a recess. The fraction still seeds the folds.
		data.g += 2.0
	mm.set_instance_custom_data(idx, data)
	# Scars are fixed in ship space: no interpolating in from whatever the
	# recycled slot held before.
	mm.reset_instance_physics_interpolation(idx)


# Only surfaces of the struck ship use a shader with discard. The normal
# fleet material keeps its early depth test. Marks on wrecks, unsupported
# corners, small impacts and older marks use the analytic liner instead.
func _pierce(ship: Ship, entry: Dictionary, idx: int, p: Vector3, b: Basis) -> bool:
	if _pierced_shader == null or not ship.alive or not ship.has_hull_tri():
		return false
	if ship.structure.attached != (1 << ship.structure.layout.sections.size()) - 1:
		return false
	var radius := b.z.length() * 0.17
	if radius < 0.20 or b.y.length() < radius * 4.8:
		return false
	# A socket must sit on continuous plating. Never punch an unsupported
	# mark through open space beyond the edge of the supporting fitting.
	var probe := b.z * 0.055
	for tangent: Vector3 in [b.x, b.y, -b.x, -b.y]:
		var q := p + tangent.normalized() * radius
		if _mesh_hit(ship, q + probe, q - probe).is_empty():
			return false
	var cuts: Dictionary = entry.cuts
	if entry.materials.is_empty():
		var hull := ship.hull_mesh
		for i in hull.mesh.get_surface_count():
			var mat := hull.mesh.surface_get_material(i) as ShaderMaterial
			if mat == null or mat.shader != NOISE.SHADER or hull.get_surface_override_material(i) != null:
				continue
			var local := mat.duplicate() as ShaderMaterial
			local.shader = _pierced_shader
			hull.set_surface_override_material(i, local)
			entry.materials.append(local)
		if entry.materials.is_empty():
			return false
	if cuts.size() >= OPEN_SCARS:
		var oldest: int = cuts.keys()[0]
		_flatten(entry, oldest)
	cuts[idx] = Vector4(p.x, p.y, p.z, radius * radius)
	_write_apertures(entry)
	return true


func _write_apertures(entry: Dictionary) -> void:
	var apertures := PackedVector4Array(entry.cuts.values())
	apertures.resize(OPEN_SCARS)
	for mat: ShaderMaterial in entry.materials:
		mat.set_shader_parameter(&"apertures", apertures)


func _flatten(entry: Dictionary, idx: int) -> void:
	var mm: MultiMesh = entry.mm
	mm.set_instance_custom_data(idx, entry.marks[idx])
	mm.reset_instance_physics_interpolation(idx)
	entry.cuts.erase(idx)


func _close_apertures(ship: Ship, entry: Dictionary) -> void:
	if entry.materials.is_empty():
		return
	for idx: int in entry.cuts.keys():
		_flatten(entry, idx)
	var hull := ship.hull_mesh
	for i in hull.get_surface_override_material_count():
		if hull.get_surface_override_material(i) in entry.materials:
			hull.set_surface_override_material(i, null)
	entry.materials.clear()


## First point where the ship-local segment from→to meets the drawn hull, with
## the surface normal turned to face back along the segment: [point, normal],
## or [] on a miss.
func _mesh_hit(ship: Ship, from: Vector3, to: Vector3) -> Array:
	if not ship.has_hull_tri() and ship.armor_mesh == null:
		return []
	var h := ship.intersect_hull(from, to)
	if h.is_empty():
		return []
	var n: Vector3 = h.normal
	return [h.position, n if n.dot(to - from) <= 0.0 else -n]


## Return the resolved mark so sparks and venting originate on the same facet.
func impact_scar(ship: Ship, local_p: Vector3, local_dir: Vector3, box_n: Vector3, box: AABB, size: float, hole: float, exit_side := false, use_mesh_hit := true) -> Array:
	if not is_instance_valid(ship) or not ship.structure.has_section(ship.structure.section_at(local_p)):
		return []
	var mh: Array = []
	if use_mesh_hit:
		var reach := maxf(4.0, ship.length * 0.03)
		mh = _mesh_hit(ship, local_p - local_dir * reach, local_p + local_dir * reach)
	# The exit probe runs backwards. Preserve actual travel and use the
	# sign of the hole field to distinguish peeled exits from entries.
	var travel := -local_dir if exit_side else local_dir
	if exit_side:
		hole = -hole
	if mh.is_empty():
		hull_scar(ship, local_p, box_n, size, hole, box, travel)
		return [local_p, box_n]
	hull_scar(ship, mh[0], mh[1], size, hole, AABB(), travel)
	return mh


func _exit_scar(ship: Ship, hit: Dictionary, size: float, hole: float, use_mesh_hit := true) -> Array:
	if not hit.through:
		return []
	var mark := impact_scar(ship, hit.exit_point, -hit.dir, hit.exit_normal, AABB(), size, hole, true, use_mesh_hit)
	if hit.exit_leak and not mark.is_empty():
		vent(ship, mark[0], mark[1], 18.0 if hole >= 1.0 else 5.0)
	return mark


func small_impact(ship: Ship, hit: Dictionary, use_mesh_hit := true) -> void:
	ship.sync_node_pose()
	var mark := impact_scar(ship, hit.point, hit.dir, hit.normal, hit.box,
		0.68 if hit.penetrated else 0.45, 0.52 if hit.penetrated else 0.0, false, use_mesh_hit)
	if hit.leak and not mark.is_empty():
		vent(ship, mark[0], mark[1], 5.0)
	_exit_scar(ship, hit, 0.84, 0.6, use_mesh_hit)


## Records a physical + shaded 3D blast dent on `ship.hull_mesh` via per-instance
## shader uniforms (keeping fleet materials shared). Repeated hits in the same
## area merge, widen and cave deeper into the hull plating.
func hull_dent(ship: Ship, local_p: Vector3, radius: float, depth: float,
		surface_c := Vector3.INF, surface_n := Vector3.ZERO) -> void:
	if not is_instance_valid(ship) or ship.hull_mesh == null or radius <= 0.1 or depth <= 0.01:
		return
	if not ship._has_hull_mod:
		ship._has_hull_mod = true
		RenderLod.mark_ship_dirty(ship)
	var c := surface_c
	var n := surface_n
	if c == Vector3.INF or n.length_squared() < 1e-4:
		var half := ship.length * 0.5
		var axis := Vector3(0.0, 0.0, clampf(local_p.z, -half, half))
		var dir := axis - local_p
		var mh := []
		if dir.length() > 1.0:
			mh = _mesh_hit(ship, local_p - dir.normalized() * radius, axis)
		if mh.is_empty():
			var sp := ship.surface_point(local_p)
			c = sp[0]
			n = sp[1]
		else:
			c = mh[0]
			n = mh[1]
	var in_dir := -n.normalized()
	var list: Array = _dents.get(ship, [])
	var slot := -1
	var best_d := INF
	for i in list.size():
		var d: Dictionary = list[i]
		var dist: float = (d.p as Vector3).distance_to(c)
		if dist < maxf(float(d.r), radius) * 0.78 and (d.dir as Vector3).dot(in_dir) > 0.25 and dist < best_d:
			best_d = dist
			slot = i
	if slot >= 0:
		var d: Dictionary = list[slot]
		d.p = (d.p as Vector3).lerp(c, 0.30)
		var blended := (d.dir as Vector3) + in_dir * 0.5
		d.dir = blended.normalized() if blended.length_squared() > 1e-4 else in_dir
		d.r = minf(maxf(float(d.r), radius) * 1.12, minf(radius * 1.60, maxf(ship.length * 0.08, 12.0)))
		d.depth = minf(float(d.depth) + depth * 0.48, minf(depth * 2.2, 3.6))
		d.t = battle.time
	elif list.size() < MAX_HULL_DENTS:
		slot = list.size()
		list.append({"p": c, "r": radius, "dir": in_dir, "depth": depth, "t": battle.time})
		_dents[ship] = list
	else:
		var oldest := 0
		var oldest_t := INF
		for i in list.size():
			var dt_i := float((list[i] as Dictionary).t)
			if dt_i < oldest_t:
				oldest_t = dt_i
				oldest = i
		slot = oldest
		list[slot] = {"p": c, "r": radius, "dir": in_dir, "depth": depth, "t": battle.time}
	_write_dent_slot(ship.hull_mesh, slot, list[slot])


static func _write_dent_slot(mi: MeshInstance3D, slot: int, d: Dictionary) -> void:
	if mi == null or slot < 0 or slot >= MAX_HULL_DENTS:
		return
	var p: Vector3 = d.p
	var v: Vector3 = (d.dir as Vector3) * float(d.depth)
	mi.set_instance_shader_parameter(_DENT_P_NAMES[slot], Vector4(p.x, p.y, p.z, float(d.r)))
	mi.set_instance_shader_parameter(_DENT_D_NAMES[slot], Vector4(v.x, v.y, v.z, float(d.t)))


static func _clear_dents_on_mesh(mi: MeshInstance3D) -> void:
	if mi == null:
		return
	for i in MAX_HULL_DENTS:
		mi.set_instance_shader_parameter(_DENT_P_NAMES[i], Vector4.ZERO)
		mi.set_instance_shader_parameter(_DENT_D_NAMES[i], Vector4.ZERO)


func _copy_dents_to_mesh(ship: Ship, mi: MeshInstance3D) -> void:
	var list: Array = _dents.get(ship, [])
	if list.is_empty() or mi == null:
		return
	for i in list.size():
		_write_dent_slot(mi, i, list[i])


## Torpedo blast damage around ship-local `local_p` (the fuse point, usually
## just off the hull): a 3D hull dent + deep breach where the blast meets the
## drawn hull, ringed by heavy scorch/spall marks seated on the mesh so the
## burn follows stepped plating instead of one flat disc sinking into it.
func blast_scars(ship: Ship, local_p: Vector3, size: float, hole: float) -> void:
	if not is_instance_valid(ship):
		return
	if not ship._has_hull_mod:
		ship._has_hull_mod = true
		RenderLod.mark_ship_dirty(ship)
	var half := ship.length * 0.5
	var axis := Vector3(0.0, 0.0, clampf(local_p.z, -half, half))
	var dir := axis - local_p
	var mh := []
	if dir.length() > 1.0:
		mh = _mesh_hit(ship, local_p - dir.normalized() * size, axis)
	if mh.is_empty():
		var center_dir := ship.hull_bounds.get_center() - local_p
		if center_dir.length() > 1.0:
			mh = _mesh_hit(ship, local_p - center_dir.normalized() * size, ship.hull_bounds.get_center())
	var dent_r := clampf(size * 0.44, 5.5, 22.0) * (0.72 if ship.hull_regen > 0.0 else 1.0)
	var dent_depth := clampf(dent_r * 0.16, 0.9, 2.8) * (0.55 if ship.hull_regen > 0.0 else 1.0)
	if mh.is_empty():
		var sp := ship.surface_point(local_p)
		hull_dent(ship, local_p, dent_r, dent_depth, sp[0], sp[1])
		vent(ship, sp[0], sp[1], 32.0)
		hull_scar(ship, sp[0], sp[1], size * 0.68, maxf(hole, 0.92), sp[2])
		return
	var c: Vector3 = mh[0]
	var n: Vector3 = mh[1]
	hull_dent(ship, local_p, dent_r, dent_depth, c, n)
	vent(ship, c, n, 35.0)
	hull_scar(ship, c, n, size * 0.68, maxf(hole, 0.92))
	if battle != null and battle.ships.size() >= 600:
		var vp := get_viewport()
		var cam := vp.get_camera_3d() if vp != null else null
		if cam != null and ship.sim_pos.distance_squared_to(cam.global_position) > 12000.0 * 12000.0:
			return
	var ref := Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
	var u := ref.cross(n).normalized()
	var v := n.cross(u)
	var reach := maxf(6.0, ship.length * 0.045)
	const RING := 6
	for i in RING:
		var a := TAU * (i + _vfx_rng.randf() * 0.55) / float(RING)
		var q := c + (u * cos(a) + v * sin(a)) * size * _vfx_rng.randf_range(0.26, 0.48)
		var sh := _mesh_hit(ship, q + n * reach, q - n * reach)
		if not sh.is_empty():   # else off the edge of the hull
			hull_scar(ship, sh[0], sh[1], size * _vfx_rng.randf_range(0.36, 0.54), 0.0)


## Sections `mask` of `ship` (centred at ship-local `com`) torn away as a
## piece flying at `vel`, tumbling at `w`: their hull, the scene nodes in
## `riders` (turrets) and the scars and vents on them go with it. Where it
## tore from the ship over joints `torn` its hull is torn open, glowing hot,
## sparking, and venting if there was air in it. `boxes` (ship space) and
## `mass_t` make it a solid piece of wreckage that rounds and torpedoes hit.
func break_off(ship: Ship, mask: int, com: Vector3, riders: Array[Node3D], vel: Vector3, w: Vector3, torn: Array,
		boxes: Array[AABB], mass_t: float, previous: int,
		group_lost: PackedInt32Array = PackedInt32Array(), group_excl: Array[AABB] = [],
		pre_prov: Dictionary = {}, pre_armor: TriangleMesh = null, defer_prov := false,
		fast_cut := true, prov_chunks: PackedInt32Array = PackedInt32Array(),
		base_skin: Dictionary = {}, inc_joints: PackedInt32Array = PackedInt32Array()) -> ShipFragment:
	ship.sync_node_pose()
	var f := ShipFragment.new()
	f.velocity = vel
	f.ang_vel = w
	f.livery = ship.def.livery
	f.parent = ship
	f.origin_ship_id = ship.get_instance_id()
	for prev_f in fragments:
		if prev_f.alive and prev_f.origin_ship_id == f.origin_ship_id:
			f.sibling_ignore[prev_f.get_instance_id()] = true
			prev_f.sibling_ignore[f.get_instance_id()] = true
	if ship.battle != null and ship.battle._batch != null and ship.battle._batch.fleet_pose_valid:
		ship.battle._batch.sync_ship_pose(ship)
	f.net_key = Vector3i(ship.net_id, mask, 0)
	add_child(f)
	f.transform = Transform3D(ship.sim_basis, ship.sim_pos) * Transform3D(Basis.IDENTITY, com)
	# Frame-0 fast armor BVH (appendage boxes only, ~0.08 ms) + analytic chunk-cut
	# hole pass-through; exact clipped BVH builds asynchronously inside the worker!
	var f_armor := pre_armor if pre_armor != null else ShipBuilder.armor_mesh_filtered(ship.def, mask, group_excl)
	f.set_hull(boxes, com, mass_t, f_armor)
	if pre_armor == null and not group_lost.is_empty():
		f.set_pending_chunk_cuts(ship.def, ship.structure.layout, group_lost)
	f.body.position = -com
	var mi := MeshInstance3D.new()
	# The detached section still shelters the exposed decks from the sun.
	# The directional light culls casters beyond its shadow volume.
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	mi.visibility_range_end = 25000.0
	f.body.add_child(mi)
	_copy_dents_to_mesh(ship, mi)
	var glow: MeshInstance3D
	if group_lost.is_empty():
		mi.mesh = ShipBuilder.section_mesh(ship.def, mask, previous, fast_cut, true, f)
		ShipBuilder.darken_hull(ship.def, mask, mi)
		glow = ShipBuilder.tear_glow(ship.def, mask, battle.time, fast_cut)
		f.body.add_child(glow)
	else:
		glow = ShipBuilder.HullLayer.new()
		glow.mesh = ArrayMesh.new()
		var tm := ShaderMaterial.new()
		tm.shader = ShipBuilder.TEAR_SHADER
		tm.set_shader_parameter(&"break_time", battle.time)
		glow.material_override = tm
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		glow.visibility_range_end = 22000.0
		f.body.add_child(glow)
		if defer_prov:
			mi.mesh = ShipBuilder.section_mesh(ship.def, mask, previous, fast_cut, false)
			ShipBuilder.darken_hull(ship.def, mask, mi)
		elif not base_skin.is_empty() and prov_chunks.is_empty() and (float(ship.def.length) >= 100.0 or inc_joints.is_empty()):
			ShipBuilder.publish_existing_skin(ship.def, mask, base_skin, mi, true)
		else:
			var cut_chunks := prov_chunks if (not prov_chunks.is_empty() or not base_skin.is_empty()) else group_lost
			ShipBuilder.apply_provisional_chunk_cut(ship.def, mask, cut_chunks, mi, glow, true, pre_prov, base_skin, inc_joints)
		ShipBuilder.request_instance_fracture(ship.def, mask, group_lost, mi, glow, f, 1, true, group_excl)
	for j: ShipStructure.Joint in torn:
		if (mask & (1 << j.a) != 0) != (mask & (1 << j.b) != 0):
			_tear(f.body, ship, j, j.a if mask & (1 << j.a) != 0 else j.b, mask, mi, glow)
	for n in riders:
		# Turrets may have been LOD-hidden while on the ship; restore visibility
		# on the fragment (TurretRig's visibility_range_end still culls at range).
		RenderLod.track_parent(n, true)
		n.visible = true
		n.reparent(f.body, false)
	for v in _vents:
		if v.source == ship and mask & (1 << v.section) != 0:
			v.source = f.body
	for fx in _tear_fx:
		if fx.source == ship and mask & (1 << fx.section) != 0:
			fx.source = f.body
	for req in _light_reqs:
		if req[1] == ship and mask & (1 << ship.structure.section_at(req[2])) != 0:
			req[1] = f.body
	for tc in _tear_chunks:
		if tc.state == 0 and tc.owner_a == ship and mask & (1 << tc.section) != 0:
			tc.owner_a = f.body
	for cj: Dictionary in _pending_chunks:
		if cj.get("owner_node") == ship and (mask & (1 << int(cj.get("csec", -1)))) != 0:
			cj["owner_node"] = f.body
			cj["hole_open"] = false
			if cj.has("heavy_frag") and is_instance_valid(cj.heavy_frag):
				(cj.heavy_frag as ShipFragment).pin_visual_to_owner(f.body)
			if cj.has("owner_com"):
				cj["owner_com"] = com
				cj["base_v"] = vel
				cj["base_w"] = w
	for sj: Dictionary in _pending_seams:
		if sj.get("owner_a") == ship and (mask & (1 << int(sj.get("side", -1)))) != 0:
			sj["owner_a"] = f.body
			sj["owner_com"] = com
			sj["base_v"] = vel
			sj["base_w"] = w
	_move_scars(ship, mask, f.body)
	f.reset_physics_interpolation()
	if Engine.is_in_physics_frame():
		var pf := Engine.get_physics_frames()
		f._birth_pframe = pf
		if battle != null and battle._kin_pframe == pf:
			f._skip_step_pframe = pf
	else:
		f.match_hull()
	fragments.append(f)
	fragments_ver += 1
	_evict_fragments()
	return f


## Protect multi-section macro wrecks: evict single-chunk fragments first when
## `fragments` exceeds MAX_FRAGMENTS.
func _evict_fragments() -> void:
	while fragments.size() > MAX_FRAGMENTS:
		var victim := 0
		for i in fragments.size():
			if fragments[i].is_chunk:
				victim = i
				break
		var old: ShipFragment = fragments[victim]
		fragments.remove_at(victim)
		old.alive = false
		old.queue_free()


## Spawns a cohesive, multi-chunk ShipFragment for an emergent mid-section /
## arbitrary chunk-graph structural breakup (no hard-coded joint seam required!).
## Uses the exact complementary lost-chunk mask in HullFracture so the severed
## half displays full 3D interiors, intact plating, prior wounds & molten rim.
func break_off_cluster(ship: Ship, cl: Dictionary, riders: Array[Node3D],
		vel: Vector3, w: Vector3, break_seed := 0) -> ShipFragment:
	var f := ShipFragment.new()
	f.velocity = vel
	f.ang_vel = w
	f.livery = ship.def.livery
	f.parent = ship
	f.origin_ship_id = ship.get_instance_id()
	for prev_f in fragments:
		if prev_f.alive and prev_f.origin_ship_id == f.origin_ship_id:
			f.sibling_ignore[prev_f.get_instance_id()] = true
			prev_f.sibling_ignore[f.get_instance_id()] = true
	var sec_mask: int = int(cl.sec_mask)
	var com: Vector3 = cl.com
	var comp_lost: PackedInt32Array = cl.complement_lost
	var boxes: Array[AABB] = cl.boxes
	var mass_t: float = float(cl.mass_t)
	if ship.battle != null and ship.battle._batch != null and ship.battle._batch.fleet_pose_valid:
		ship.battle._batch.sync_ship_pose(ship)
	f.net_key = Vector3i(ship.net_id, sec_mask, break_seed & 0xFFFF)
	add_child(f)
	f.transform = Transform3D(ship.sim_basis, ship.sim_pos) * Transform3D(Basis.IDENTITY, com)
	var f_armor := ShipBuilder.armor_mesh_filtered(ship.def, sec_mask, [])
	f.set_hull(boxes, com, mass_t, f_armor)
	if not comp_lost.is_empty():
		f.set_pending_chunk_cuts(ship.def, ship.structure.layout, comp_lost)
	f.body.position = -com
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	mi.visibility_range_end = 25000.0
	f.body.add_child(mi)
	_copy_dents_to_mesh(ship, mi)
	var glow := ShipBuilder.HullLayer.new()
	glow.mesh = ArrayMesh.new()
	var tm := ShaderMaterial.new()
	tm.shader = ShipBuilder.TEAR_SHADER
	tm.set_shader_parameter(&"break_time", battle.time)
	glow.material_override = tm
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.visibility_range_end = 22000.0
	f.body.add_child(glow)
	# Async Stage-2 furnished interior fracture on WorkerThreadPool (zero main-thread freeze!).
	ShipBuilder.request_instance_fracture(ship.def, sec_mask, comp_lost, mi, glow, f, 1, true)
	for n in riders:
		RenderLod.track_parent(n, true)
		n.visible = true
		n.reparent(f.body, false)
	# Fiery tear burst along the severed structural boundary.
	var wp := ship.global_transform * com
	var sz := clampf((cl.bounds as AABB).size.length() * 0.45, 10.0, 55.0)
	explosion(wp, sz, Color(1.0, 0.56, 0.18), true, 1.15, (vel + ship.velocity) * 0.5)
	debris(wp, vel, clampi(int(sz * 0.35), 5, 16), 1.0, ship.def.livery)
	f.reset_physics_interpolation()
	if Engine.is_in_physics_frame():
		var pf := Engine.get_physics_frames()
		f._birth_pframe = pf
		if battle != null and battle._kin_pframe == pf:
			f._skip_step_pframe = pf
	else:
		f.match_hull()
	fragments.append(f)
	fragments_ver += 1
	_evict_fragments()
	return f


## Spawns real solid two-sided 3D hull chunks for standalone chunk breakoffs.
## Heavy chunks (>= 15 t or carrying detached turret riders) become collidable
## ShipFragments; standard hull plates run in the TearChunk pool with scars
## transferred and blowout vents spawned on the ship's open breach.
func break_off_chunks(ship: Ship, detached: PackedInt32Array, riders_by_chunk := {},
		hit_dirs := {}, release := {}, break_seed := 0, max_extracts := MAX_CHUNK_EXTRACTS,
		section_owners := {}) -> void:
	if detached.is_empty() or not is_instance_valid(ship):
		return
	var lay := ship.structure.layout
	var chunks: Array = lay.get("chunks", [])
	var already := ship.structure.all_lost_chunks()
	# Exclude sibling chunks from the SAME salvo so adjacent clean chunks hit
	# the shared class `g.chunk_pieces` cache instead of clipping one another.
	var det_batch_set := {}
	for dci in detached:
		det_batch_set[int(dci)] = true
	var prior_lost := PackedInt32Array()
	for aci in already:
		if not det_batch_set.has(int(aci)):
			prior_lost.append(aci)
	ship.sync_node_pose()
	var near := _nearby(ship.sim_pos) or ship.is_hero_visible(7500.0)
	var contact: bool = ship == battle._audio_ship or (ship.is_player and not battle.observer)
	var rel_pose: Transform3D = release.get("pose", ship.global_transform)
	var rel_at: float = float(release.get("at", battle.fragment_time))
	var sound_count := 0
	var heavy_list: Array[int] = []
	var light_list: Array[int] = []
	for ci in detached:
		if ci < 0 or ci >= chunks.size():
			continue
		var riders: Array[Node3D] = riders_by_chunk.get(ci, [] as Array[Node3D])
		if not riders.is_empty():
			heavy_list.append(ci)
		else:
			light_list.append(ci)
	if light_list.size() > 1:
		light_list.sort_custom(func(a: int, b: int) -> bool: return float(chunks[a].area) > float(chunks[b].area))
	var is_hero_ship: bool = ShipBuilder._hero_owner_id == ship.get_instance_id()
	var eff_max_ext := max_extracts if is_hero_ship else mini(max_extracts, 4)
	var extract_budget: int = (eff_max_ext if near else 0) if ShipBuilder.fracture_enabled() else 0
	var extracted := 0
	var sync_light_extracted := 0
	var ordered: Array[int] = []
	ordered.append_array(heavy_list)
	ordered.append_array(light_list)
	for ci in ordered:
		var ch: Dictionary = chunks[ci]
		var csec: int = int(ch.section)
		var owner_info: Dictionary = section_owners.get(csec, {})
		var owner_node: Node3D = owner_info.get("node", ship)
		if owner_node == null or not is_instance_valid(owner_node):
			owner_node = ship
		var base_v: Vector3 = owner_info.get("vel", release.get("vel", ship.velocity))
		var base_w: Vector3 = owner_info.get("ang_vel", release.get("ang_vel", ship.ang_vel))
		var owner_com: Vector3 = owner_info.get("com", Vector3.ZERO)
		var riders: Array[Node3D] = riders_by_chunk.get(ci, [] as Array[Node3D])
		var wp: Vector3 = owner_node.global_transform * (ch.center as Vector3)
		var out_w: Vector3 = (owner_node.global_basis * (ch.normal as Vector3)).normalized()
		# Completely disintegrated chunks vaporize into incandescent slag streaks & fine charred scrap
		# instead of detaching as intact flying hull plates or heavy rider fragments.
		if ship.structure.is_chunk_disintegrated(ci):
			for rn in riders:
				if is_instance_valid(rn):
					rn.queue_free()
			if near:
				var span_v := clampf(sqrt(float(ch.area)) * 0.14, 0.35, 1.1)
				debris(wp, base_v + out_w * 28.0, 4, span_v, ship.def.livery, out_w)
				for sk in 4:
					var sd := (out_w + _random_direction() * 0.65).normalized()
					_spawn_streak(wp, base_v + sd * _vfx_rng.randf_range(95.0, 260.0),
						Vector3(1.0, 0.56, 0.16), 0.30, clampf(span_v * 5.0, 3.0, 10.0),
						0.0005, _vfx_rng.randf_range(0.32, 0.72), 4.2, 0.35, sd)
			continue
		var heavy := not riders.is_empty()
		var hit_d: Vector3 = hit_dirs.get(ci, Vector3.ZERO)
		var world_hit_d: Vector3 = rel_pose.basis * hit_d if hit_d != Vector3.ZERO else Vector3.ZERO
		if sound_count < 4:
			var pitch := lerpf(1.35, 0.78, clampf(float(ch.mass_t) / 45.0, 0.0, 1.0))
			battle.play_sound("chunk_tear", wp, contact, pitch)
			sound_count += 1
		if near:
			_spray(ship, ch.center, ch.normal, clampf(sqrt(float(ch.area)) * 0.45, 2.0, 9.0), 8, 28.0, true)
		# Habitable plating loss vents cabin air from the ship's open cavity (never from the flying plate).
		if owner_node == ship and bool(ch.hab) and int(ch.kind) == ShipBuilder.CHUNK_PLATING and ship.crew_sys != null:
			var pr: float = ship.crew_sys.section_pressure[csec]
			if pr > 0.02:
				_add_vent(ship, ship.length, ch.center, ch.normal, clampf(pr * 18.0, 4.0, 22.0), csec)
		# Zero-stall lockstep extraction:
		# - Only extract synchronously when `hole_open` is already true AND the chunk
		#   is already cached (`< 0.5 ms`), or on Web builds without WorkerThreadPool.
		# - All cold/multi-chunk/capital/rider plates extract asynchronously on high-priority
		#   WorkerThreadPool tasks and publish ATOMICALLY on the exact same rendered frame
		#   that `hull_mi.mesh` uploads their open hole + interior!
		var hole_open := (owner_node == ship) and ship._visible_holes.has(ci)
		var ch_cached := ShipBuilder.has_cached_chunk(ship.def, ci, prior_lost)
		var allow_sync_single := hole_open and detached.size() == 1 and float(ship.def.length) < 100.0 \
			and section_owners.is_empty() and (ch_cached or float(ch.area) <= 40.0)
		var piece: Dictionary = {"empty": true}
		var async_chunk_job := {}
		if ShipBuilder.fracture_enabled() and near and (heavy or extracted < extract_budget):
			var wait_parent := (not hole_open) and ShipBuilder.has_pending_instance_fracture(owner_node)
			if (not wait_parent and (ch_cached or allow_sync_single)) or OS.has_feature("web"):
				piece = ShipBuilder.extract_chunk_piece(ship.def, ci, prior_lost)
				extracted += 1
			else:
				extracted += 1
				async_chunk_job = ShipBuilder.start_async_chunk_extract(ship.def, ci, prior_lost, owner_node)
				if not heavy:
					_pending_chunks.append({
						"async": async_chunk_job,
						"ship": ship, "def": ship.def, "livery": ship.def.livery, "ci": ci, "ch": ch,
						"csec": csec, "owner_node": owner_node, "already": prior_lost, "break_seed": break_seed,
						"owner_com": owner_com, "rel_pose": rel_pose, "base_v": base_v, "base_w": base_w,
						"world_hit_d": world_hit_d, "hole_open": hole_open,
					})
					continue
		# Physical rider-bearing ShipFragments MUST use deterministic `ch.center`
		# (not mesh-dependent `piece.com`) so headless dedicated servers and
		# rendered clients compute identical center of mass, velocity and spin!
		if heavy:
			var com: Vector3 = ch.center
			var kin := HullFracture.chunk_kinematics(break_seed, ci,
				com - owner_com, ch.normal, ch.normal, 0, rel_pose, base_v, base_w, world_hit_d)
			var f := ShipFragment.new()
			f.is_chunk = true
			f.velocity = kin.vel
			f.ang_vel = kin.ang_vel
			f.livery = ship.def.livery
			f.parent = ship
			f.origin_ship_id = ship.get_instance_id()
			for prev_f in fragments:
				if prev_f.alive and prev_f.origin_ship_id == f.origin_ship_id:
					f.sibling_ignore[prev_f.get_instance_id()] = true
					prev_f.sibling_ignore[f.get_instance_id()] = true
			f.net_key = Vector3i(ship.net_id, ci, 1)
			add_child(f)
			f.transform = owner_node.global_transform * Transform3D(Basis.IDENTITY, com)
			var ch_boxes: Array[AABB] = [ch.aabb]
			f.set_hull(ch_boxes, com, float(ch.mass_t), null)
			f.body.position = -com
			if not Engine.is_in_physics_frame() and not async_chunk_job.is_empty():
				f.match_hull()
			for n in riders:
				RenderLod.track_parent(n, true)
				n.visible = true
				n.reparent(f.body, false)
			_move_chunk_scars(ship, ch, f.body)
			f.reset_physics_interpolation()
			if Engine.is_in_physics_frame():
				var pf := Engine.get_physics_frames()
				f._birth_pframe = pf
				if battle != null and battle._kin_pframe == pf:
					f._skip_step_pframe = pf
			if not release.is_empty():
				f.sync_release(rel_pose, rel_at, battle.time, 0.0)
			if not piece.empty:
				_attach_chunk_visuals(f.body, piece, ship.def.livery)
				if not Engine.is_in_physics_frame():
					f.match_hull()
			elif not async_chunk_job.is_empty():
				# Pin the visible body (with its turrets still mounted) directly to the
				# intact parent hull for close-up / hero ships (which get immediate high-priority
				# worker extraction in 1-2 frames). Mid/far chunks remain unpinned with
				# body.visible = true (never toggling visibility mid-tick) and attach their
				# extracted mesh inside _physics_process before f.step(dt) for 0.0m reveal continuity.
				var do_pin: bool = ship.is_player or ship.get_instance_id() == ShipBuilder._hero_owner_id or ship.is_hero_visible(1200.0)
				if do_pin:
					f.pin_visual_to_owner(owner_node)
				_pending_chunks.append({
					"async": async_chunk_job, "heavy_body": f.body, "heavy_frag": f,
					"ship": ship, "ci": ci, "owner_node": owner_node,
					"csec": csec, "livery": ship.def.livery, "hole_open": hole_open,
					"unpinned": not do_pin,
				})
			elif not Engine.is_in_physics_frame():
				f.match_hull()
			fragments.append(f)
			fragments_ver += 1
			_evict_fragments()
		elif not piece.empty:
			var kin := HullFracture.chunk_kinematics(break_seed, ci,
				(piece.com as Vector3) - owner_com, ch.normal, ch.normal, 0, rel_pose, base_v, base_w, world_hit_d)
			var tc := _spawn_tear_chunk(owner_node, null, csec, piece, kin, 0, ci, ship.def.livery)
			if tc != null:
				_move_chunk_scars(ship, ch, tc.body)
		else:
			_move_chunk_scars(ship, ch, null)
			if near:
				_shed(ship, ch.center, out_w, 6, clampf(sqrt(float(ch.area)) * 0.24, 0.8, 4.2))


## Transfers scars inside a detached chunk's actual cut field onto the
## departing piece (or retires them if `body == null`), flattening ONLY the
## specific `_pierce` apertures that overlap the detached chunk.
func _move_chunk_scars(ship: Ship, ch: Dictionary, body: Node3D) -> void:
	var entry: Dictionary = _scars.get(ship, {})
	if entry.is_empty():
		return
	var mm: MultiMesh = entry.mm
	if mm.visible_instance_count == 0 and (entry.cuts as Dictionary).is_empty():
		return
	var padded: AABB = (ch.aabb as AABB).grow(0.35)
	var cut := {}
	var xfs: Array[Transform3D] = []
	var data: Array[Color] = []
	var removed_cut := false
	for ap_idx: int in entry.cuts.keys():
		var ap: Vector4 = entry.cuts[ap_idx]
		var ap_p := Vector3(ap.x, ap.y, ap.z)
		if not padded.has_point(ap_p):
			continue
		if cut.is_empty():
			cut = HullFracture.chunk_cut(ship.def, ship.structure.layout, ch, 1.0)
		if HullFracture._field_in_box(cut, ap_p) >= -0.35:
			_flatten(entry, ap_idx)
			removed_cut = true
	for i in mm.visible_instance_count:
		var t: Transform3D = entry.poses[i]
		if t.basis.x == Vector3.ZERO or not padded.has_point(t.origin):
			continue
		if cut.is_empty():
			cut = HullFracture.chunk_cut(ship.def, ship.structure.layout, ch, 1.0)
		if HullFracture._field_in_box(cut, t.origin) < -0.35:
			continue
		if body != null:
			xfs.append(t)
			data.append(entry.marks[i])
		if entry.cuts.has(i):
			_flatten(entry, i)
			removed_cut = true
		entry.poses[i] = Transform3D(Basis.from_scale(Vector3.ZERO), t.origin)
		mm.set_instance_transform(i, entry.poses[i])
		mm.reset_instance_physics_interpolation(i)
	if removed_cut:
		if entry.cuts.is_empty():
			_close_apertures(ship, entry)
		else:
			_write_apertures(entry)
	if body == null or xfs.is_empty():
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
	mmi.visibility_range_end = 15000.0
	body.add_child(mmi)


## Residual flare on a detached compartment. Only the visual pool is involved.
func fragment_flare(pos: Vector3, drift: Vector3, size: float, dt: float) -> void:
	var tint := Color(1.0, 0.59, 0.26)
	_spawn_flash(pos, drift, size * 2.8, size * 2.8, Color(1.0, 0.89, 0.73), 0.18, 3.1, 2.0)
	# The CPU pools advance once later this tick. The GPU flash above starts
	# at battle.time and already compensates for physics interpolation.
	var previous := pos - drift * dt
	_add_light(previous, tint, size * 4.0, size * size * 0.18, 0.65, 2.0, null, Vector3.ZERO, drift)
	if _items.size() < MAX_ACTIVE:
		_cloud(previous, size, tint, 0.91, drift).reset_physics_interpolation()


## Moves the scars on sections `mask` of `ship` to `body` (a piece torn off).
func _move_scars(ship: Ship, mask: int, body: Node3D) -> void:
	var entry: Dictionary = _scars.get(ship, {})
	if entry.is_empty():
		return
	var mm: MultiMesh = entry.mm
	if mm.visible_instance_count == 0 and (entry.cuts as Dictionary).is_empty():
		return
	_close_apertures(ship, entry)
	var xfs: Array[Transform3D] = []
	var data: Array[Color] = []
	for i in mm.visible_instance_count:
		var t: Transform3D = entry.poses[i]
		if t.basis.x == Vector3.ZERO or mask & (1 << ship.structure.section_at(t.origin)) == 0:
			continue
		xfs.append(t)
		data.append(entry.marks[i])
		entry.poses[i] = Transform3D(Basis.from_scale(Vector3.ZERO), t.origin)
		mm.set_instance_transform(i, entry.poses[i])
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
	mmi.visibility_range_end = 15000.0
	body.add_child(mmi)


## Where a joint gave way: a burst of fire and real solid seam chunks physically
## tearing out in 3 staggered modes (snap / bridging drag-hinge / peel) instead
## of rolling damage into view with a shader wipe.
func structural_failure(ship: Ship, j: ShipStructure.Joint, section_owners := {},
		prior_lost: PackedInt32Array = PackedInt32Array(), release := {}, break_seed := 0,
		async_only := false) -> void:
	ship.sync_node_pose()
	# A failure before motion uses the previous pose. After motion, CPU
	# effects may still have a step to run while GPU effects use the clock.
	var at: float = battle.fragment_time
	var lead := _pool_lead()
	var c := j.region.get_center()
	var size := clampf(sqrt(j.area) * 0.6, 8.0, 90.0)
	var wp := ship.global_transform * c
	# Failure releases material around the actual circumference of the
	# broken joint. Keep the large spherical flash for a reactor event.
	var layout := ship.structure.layout
	var joint: Dictionary = layout.joints[j.index]
	var tf := HullFracture.visual_cut(ship.def, layout, joint, j.index, j.a)
	var other := HullFracture.visual_cut(ship.def, layout, joint, j.index, j.b)
	var drift := ship.velocity + ship.ang_vel.cross(ship.global_basis * c)
	var near := _nearby(wp)
	# Wider joints release over a longer interval. A crew member aboard
	# hears the frame directly, even when the exterior camera is far away.
	var contact: bool = ship == battle._audio_ship or (ship.is_player and not battle.observer)
	var pitch := lerpf(1.25, 0.69, smoothstep(2.0, 75.0, sqrt(j.area)))
	battle.play_sound("joint_tear", wp, contact, pitch)
	# Light the gap only for the initial impulse. An unshadowed point
	# at the centroid otherwise lights every partition from behind.
	_add_light(wp - drift * lead, Color(1.0, 0.78, 0.55), size * 1.13, size * size * 0.29, 0.23, 2.1, null, Vector3.ZERO, drift)
	# Stress concentrates on one flank. A few short, directional
	# discharges light the gap while the colder fragments keep moving.
	var phase := _vfx_rng.randf_range(0.0, TAU)
	var count := 9 if near else 4
	for k in count:
		var theta := phase + (k + _vfx_rng.randf_range(-0.33, 0.33)) * TAU / count
		var radial: Vector3 = tf.u * cos(theta) + tf.v * sin(theta)
		var out := (radial + (tf.n as Vector3) * _vfx_rng.randf_range(-0.95, 0.95)).normalized()
		var edge: Vector3 = tf.c + (tf.u * tf.hu * cos(theta) + tf.v * tf.hv * sin(theta)) * 0.89
		var burst := ship.global_transform * edge
		var axis := ship.global_basis * out
		var local_drift := ship.velocity + ship.ang_vel.cross(ship.global_basis * edge)
		var hot := _vfx_rng.randf() * 0.54 + 0.46 * maxf(0.0, cos(theta - phase))
		var span := size * (0.14 + hot * 0.51)
		if near and k % 3 == 0:
			_add_light(burst - local_drift * lead, Color(1.0,0.59,0.29), size * (0.32 + 0.34 * hot),
				size * size * (0.035 + 0.17 * hot), 0.24 + 0.37 * hot, 2.3, null, Vector3.ZERO, local_drift)
		_spray(ship, edge, out, minf(size * 0.34, 12.0), 13 if near else 5, 32.0 + hot * 34.0, near, at)
		_spawn_flash(burst, local_drift, span, span * 0.85, Color(1.0, 0.68 + 0.21 * hot, 0.49),
			0.065 + hot * 0.11, 1.3 + hot * 2.9, 2.6, 0.0, at)
		if near and hot > 0.27:
			# Loose dust entrained by the shearing plate continues on
			# the same path after the short thermal flash disappears.
			for layer in 3:
				var seed := _mist_rng.randf()
				var spray := (axis + ship.global_basis * radial * (seed - 0.5)) * size * (0.83 + 0.71 * layer)
				var scale := size * (0.24 + 0.22 * seed)
				var xf := Transform3D(Basis(local_drift + spray, spray, Vector3.BACK * scale), burst)
				_vapor.cycle(xf, Color(at, VAPOR_LIFE * (0.54 + seed * 0.23), hot * 0.69, seed))
			_vapor_left = VAPOR_LIFE
		if (k == 0 or hot > 0.74) and _items.size() < MAX_ACTIVE:
			var jet := local_drift + axis * (size * (0.67 + 0.45 * hot))
			_cloud(burst - jet * lead, span * 1.64, Color(1.0, 0.58, 0.23), 0.24 + 0.21 * hot, jet, axis)
	# Physically tear real solid 3D hull chunks out of BOTH sides of the failed seam!
	# Cached seams spawn immediately; uncached overflow on massive simultaneous
	# multi-joint breakups queues cleanly onto the next 1-2 frames (never skipped).
	var st := ship.structure
	var spawned_real := 0
	if ShipBuilder.fracture_enabled() and (near or ship.is_hero_visible(4600.0)):
		var pf := Engine.get_physics_frames()
		if pf != _seam_extract_frame:
			_seam_extract_frame = pf
			_seam_extract_count = 0
		var rel_pose: Transform3D = release.get("pose", ship.global_transform)
		var info_a: Dictionary = section_owners.get(j.a, {})
		var info_b: Dictionary = section_owners.get(j.b, {})
		for side: int in [j.a, j.b]:
			var info_side: Dictionary = info_a if side == j.a else info_b
			var info_other: Dictionary = info_b if side == j.a else info_a
			var owner_a: Node3D = info_side.get("node")
			var owner_b: Node3D = info_other.get("node")
			if owner_a == null or not is_instance_valid(owner_a):
				continue
			var cached := ShipBuilder.has_cached_seam(ship.def, j.index, side, prior_lost)
			if not cached and not OS.has_feature("web") and (async_only or _seam_extract_count >= 1 or float(ship.def.length) >= 150.0):
				# Dispatch overflow / capital-ship uncached seam extractions to WorkerThreadPool
				# so multi-joint breakups avoid synchronous main-thread stalls while still
				# tearing out Frame-0 real 3D seam chunks on the primary joint!
				var aj := ShipBuilder.start_async_seam_extract(ship.def, j.index, side, prior_lost, j.last_hit_local, owner_a)
				_pending_seams.append({
					"async": aj,
					"def": ship.def, "livery": ship.def.livery, "ji": j.index, "side": side,
					"owner_a": owner_a, "owner_b": owner_b,
					"prior_lost": prior_lost.duplicate(), "hit_local": j.last_hit_local,
					"rel_pose": rel_pose,
					"base_v": info_side.get("vel", ship.velocity),
					"base_w": info_side.get("ang_vel", ship.ang_vel),
					"owner_com": info_side.get("com", Vector3.ZERO),
					"break_seed": break_seed,
				})
				spawned_real += 1
				continue
			if not cached and _seam_extract_count >= 1:
				_pending_seams.append({
					"def": ship.def, "livery": ship.def.livery, "ji": j.index, "side": side,
					"owner_a": owner_a, "owner_b": owner_b,
					"prior_lost": prior_lost.duplicate(), "hit_local": j.last_hit_local,
					"rel_pose": rel_pose,
					"base_v": info_side.get("vel", ship.velocity),
					"base_w": info_side.get("ang_vel", ship.ang_vel),
					"owner_com": info_side.get("com", Vector3.ZERO),
					"break_seed": break_seed,
				})
				continue
			spawned_real += _emit_seam_side(ship.def, ship.def.livery, j.index, side,
				owner_a, owner_b, prior_lost, j.last_hit_local, rel_pose,
				info_side.get("vel", ship.velocity), info_side.get("ang_vel", ship.ang_vel),
				info_side.get("com", Vector3.ZERO), break_seed)
			if not cached:
				_seam_extract_count += 1
	# Keep a light generic accent burst if far away or headless; avoid double-stacking debris near camera.
	var generic_n := 4 if spawned_real > 0 else 12
	for i in generic_n:
		var theta := phase + i * (TAU / float(generic_n)) + _vfx_rng.randf_range(-0.12, 0.12)
		var out: Vector3 = tf.u * cos(theta) + tf.v * sin(theta)
		var local: Vector3 = tf.c + (tf.u * tf.hu * cos(theta) + tf.v * tf.hv * sin(theta)) * _vfx_rng.randf_range(0.81, 0.98)
		var face := tf if i % 2 == 0 else other
		var jet: Vector3 = out + face.n * _vfx_rng.randf_range(-0.41, 1.92)
		_shed(ship, local, jet, 1, clampf(size * 0.072, 0.59, 5.0))
	if st.has_section(j.a) != st.has_section(j.b):
		_tear(ship, ship, j, j.a if st.has_section(j.a) else j.b, st.attached, ship.hull_mesh, ship._tear_glow)


# A handful of plates delaminate in fans. Flakes from the same fold
# share one impulse, with lighter ones spinning and travelling faster.
# The spray pool carries them ballistically without physics bodies.
func _strip_laminate(fx: TearFx, phase: float, velocity: Vector3, omega: Vector3) -> void:
	var tf := fx.cut
	var body := fx.source
	var span := minf(tf.hu, tf.hv)
	var u: Vector3 = tf.u
	var v: Vector3 = tf.v
	var normal: Vector3 = body.global_basis * tf.n
	var size := clampf(span * 0.059, 0.071, 2.92)
	var speed := 3.6 + 5.37 * sqrt(span)
	var fans := clampi(3 + int(sqrt(span)), 4, 9)
	for i in range(fx.parity, fans, 2):
		var angle := phase + (i + _vfx_rng.randf_range(-0.31, 0.31)) * TAU / fans
		var edge: Vector3 = tf.c + (u * cos(angle) * float(tf.hu) + v * sin(angle) * float(tf.hv)) * 0.93
		edge = HullFracture.release_point(tf, edge)
		var radial := body.global_basis * (u * cos(angle) + v * sin(angle))
		var side := radial.cross(normal)
		var jet := radial + body.global_basis * (tf.n as Vector3) * _vfx_rng.randf_range(-0.62, 1.54) + side * _vfx_rng.randf_range(-0.87, 0.87)
		var impulse := speed * _vfx_rng.randf_range(0.56, 1.24)
		for k in _vfx_rng.randi_range(7, 15):
			var origin := body.global_basis * edge + side * size * _vfx_rng.randf_range(-1.3, 1.3)
			var drift := velocity + omega.cross(origin)
			var scale := _vfx_rng.randf()
			var width := size * (0.12 + scale * scale * 0.84)
			var extent := Vector3(width, width * 0.12, width * _vfx_rng.randf_range(1.38, 3.32))
			var dir := (jet + _random_direction() * 0.82).normalized()
			var launch := drift + dir * impulse * (1.54 - 0.74 * scale) * _vfx_rng.randf_range(0.63, 1.61)
			# A sheared fastener torques the strip along its old fold.
			# Slower, heavier plates remain coherent for the first turn.
			var axis := (side * (0.61 + scale) + _random_direction()).normalized()
			var spin := axis * _vfx_rng.randf_range(1.26, 5.49) / sqrt(0.32 + extent.z)
			var motion := Transform3D(Basis(launch, extent, spin), body.global_position + origin)
			var heat := _vfx_rng.randf_range(0.17, 0.71) if k % 4 == 0 else 0.0
			_spray_pool.cycle(motion, Color(battle.fragment_time, _vfx_rng.randf_range(4.7, 9.3), _vfx_rng.randf() * TAU, heat))


# Secondary structural scrap starts at the failed seam with the
# motion of the hull there. These are visual instances in the existing
# pool. Only ShipStructure releases a separate, hittable section.
func _shed_fittings(fx: TearFx, phase: float, velocity: Vector3, omega: Vector3, livery: String) -> void:
	var tf := fx.cut
	var body := fx.source
	var span := minf(tf.hu, tf.hv)
	var size := minf(10.0, span * 0.22)
	var count := clampi(int(sqrt(span) * 1.43), 1, 10)
	var axial: Vector3 = body.global_basis * tf.n
	var bottles := 2 if tf.transverse and not tf.hab else 0
	var previous := -1
	for i in range(fx.parity, count, 2):
		# The failing side of the joint sheds most of its contents.
		# Torn braces and their cladding start near one another.
		var theta := phase + (i + _vfx_rng.randf_range(-0.47, 0.47)) * TAU / count
		theta += 0.53 * sin(theta - phase)
		var ray: Vector3 = tf.u * cos(theta) + tf.v * sin(theta)
		var edge: Vector3 = tf.u * (cos(theta) * float(tf.hu)) + tf.v * (sin(theta) * float(tf.hv))
		var pick := _vfx_rng.randf()
		var shape := Scrap.SHROUD if pick < 0.53 else Scrap.TRUSS
		if bottles > 0 and pick >= 0.71 and previous != Scrap.VESSEL:
			shape = Scrap.VESSEL
			bottles -= 1
		elif previous == shape:
			# A bent cover usually brings away a length of its support.
			shape = Scrap.TRUSS if shape == Scrap.SHROUD else Scrap.SHROUD
		previous = shape
		var panel := shape == Scrap.SHROUD
		var point: Vector3 = tf.c + edge * (0.98 if panel else 0.68)
		var arm := body.global_basis * HullFracture.release_point(tf, point, not panel)
		var drift := velocity + omega.cross(arm)
		var outward := body.global_basis * ray
		var lateral := outward.cross(axial)
		var escape: Vector3 = body.global_basis * tf.n
		var dir := (outward + escape * _vfx_rng.randf_range(-0.36, 1.48) + lateral * _vfx_rng.randf_range(-0.94, 0.94)).normalized()
		var scale := size * _vfx_rng.randf_range(0.59, 1.35)
		var extent := Vector3(_vfx_rng.randf_range(0.8, 1.12), 1.0, _vfx_rng.randf_range(0.81, 1.29)) * scale
		if panel:
			extent.x *= lerpf(0.46, 1.15, pick)
			extent.y *= 0.67 + 1.3 * absf(sin(theta))
		var kick := (1.8 + 4.17 * sqrt(span)) * _vfx_rng.randf_range(0.52, 1.64) * sqrt(size / scale)
		var rot := Basis(lateral, outward, axial).rotated(outward, _vfx_rng.randf_range(-0.63, 0.63))
		rot = rot.rotated(lateral, 0.87 * dir.dot(escape))
		var spin := omega + _random_direction() * _vfx_rng.randf_range(0.74, 2.7) / sqrt(maxf(scale, 0.44))
		_add_debris_piece(_get_debris_pool(livery, shape), body.global_position + arm,
			drift + dir * kick, rot, spin, extent, _vfx_rng.randf_range(12.0, 21.0))


## Joint `j` of `ship` torn on section `side`'s side, now on `node` (the ship,
## or the piece torn off it, both in ship space): severed cabling sparks
## across the break for a while, and air vents out of it if it was crewed.
func _tear(node: Node3D, ship: Ship, j: ShipStructure.Joint, side: int, _mask: int,
		_hull: MeshInstance3D, _glow: MeshInstance3D) -> void:
	var lay := ship.structure.layout
	var tf := HullFracture.visual_cut(ship.def, lay, lay.joints[j.index], j.index, side)
	var n: Vector3 = tf.n
	var depth := minf(float(tf.hu), float(tf.hv)) * 0.15
	var c := HullFracture.release_point(tf, tf.c - n * depth, true)
	if tf.hab:
		var rake: Vector2 = tf.rake
		var split: Vector3 = tf.u * rake.x + tf.v * rake.y
		var origin := HullFracture.release_point(tf, c + split.normalized() * depth * 1.54, true)
		_add_vent(node, ship.length, origin, (n + split.normalized() * 0.27).normalized(), 30.0, side)
	if _tear_fx.size() < MAX_TEAR_FX:
		# Reflected light from one side of the opening cools with the torn
		# edge. Keep the source with the rotating section, even in shadow.
		var span := clampf(minf(tf.hu, tf.hv), 1.0, 42.0)
		# Follow one torn edge into the receding section. Reproject on
		# the sloping break so the lamp cannot light a whole deck below it.
		var edge: Vector3 = c + tf.u * span * 0.63 - tf.v * span * 0.34
		var rim := HullFracture.release_point(tf, edge, true) + n * span * 0.12
		_add_light(node.global_transform * rim, Color(1.0,0.47,0.21), span * 0.53,
			span * span * 0.022, 2.15, 2.0, node, rim)
		var fx := TearFx.new()
		fx.parity = 0 if side == j.a else 1
		fx.source = node
		fx.section = side
		fx.point = c
		fx.cut = tf
		fx.shed_at = 0.19 + 0.37 * float(int(tf.seed) % 1009) / 1009.0
		_tear_fx.append(fx)


func release_skin(_hull: MeshInstance3D) -> void:
	pass


func _sync_native_tears(count: int) -> void:
	if OS.get_environment("FLIP_NO_NATIVE") == "1" or not ClassDB.class_has_method(&"FleetBroadphase", &"pdc_sync_tears"):
		_tear_native_synced = false
		_tear_native_count = 0
		return
	if count == 0 and _tear_native_synced and _tear_native_count == 0:
		return
	if _tear_sync_pos.size() != count:
		_tear_sync_pos.resize(count)
		_tear_sync_prev.resize(count)
		_tear_sync_rad.resize(count)
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"pdc_sync_tears",
		_tear_sync_pos, _tear_sync_prev, _tear_sync_rad)
	_tear_native_synced = res is PackedInt32Array
	_tear_native_count = count if _tear_native_synced else 0


func _clear_tear_chunks() -> void:
	for tc in _tear_chunks:
		if is_instance_valid(tc.root):
			tc.root.queue_free()
	_tear_chunks.clear()
	_tear_free_count = 0
	_tear_free_bounds = AABB()
	_tear_grid.clear()
	_sync_native_tears(0)


func _get_tear_mat(now: float) -> ShaderMaterial:
	var key := floori(now * 2.0)
	if _tear_mats.has(key):
		return _tear_mats[key]
	if _tear_mats.size() >= 64:
		_tear_mats.clear()
	var tm := ShaderMaterial.new()
	tm.shader = ShipBuilder.TEAR_SHADER
	tm.set_shader_parameter(&"break_time", float(key) * 0.5)
	_tear_mats[key] = tm
	return tm


func _spawn_tear_chunk(owner_a: Node3D, owner_b: Node3D, section: int, piece: Dictionary,
		kin: Dictionary, mode: int, chunk_id: int, livery: String) -> TearChunk:
	if piece.empty or not is_instance_valid(owner_a):
		return null
	while _tear_chunks.size() >= MAX_TEAR_CHUNKS:
		var evict_i := 0
		for i in _tear_chunks.size():
			if _tear_chunks[i].state == 1:
				evict_i = i
				break
		var old_tc := _tear_chunks[evict_i]
		_tear_chunks.remove_at(evict_i)
		if is_instance_valid(old_tc.root):
			old_tc.root.queue_free()
	var tc := TearChunk.new()
	tc.owner_a = owner_a
	tc.owner_b = owner_b
	tc.section = section
	tc.com = piece.com
	tc.hinge = piece.get("hinge", piece.com)
	tc.snag = piece.get("snag", piece.com)
	var out_dir: Vector3 = piece.get("outward", Vector3.RIGHT)
	var cut_n: Vector3 = piece.get("cut_n", Vector3.BACK)
	tc.outward = out_dir
	var h_ax := out_dir.cross(cut_n)
	if h_ax.length_squared() < 1e-4:
		h_ax = out_dir.cross(Vector3.UP if absf(out_dir.y) < 0.9 else Vector3.RIGHT)
	tc.hinge_axis = h_ax.normalized()
	tc.prev_peel_axis = tc.hinge_axis
	tc.curr_peel_axis = tc.hinge_axis
	tc.mode = mode
	tc.unzip_delay = float(kin.unzip_delay)
	tc.launch_vel = kin.vel
	tc.launch_omega = kin.ang_vel
	tc.velocity = kin.vel
	tc.ang_vel = kin.ang_vel
	tc.mass_t = maxf(float(piece.get("mass_t", 4.0)), 1.0)
	var pbounds: AABB = piece.bounds
	var sz: Vector3 = pbounds.size.max(Vector3.ONE * 0.45)
	tc.half_ext = sz * 0.5
	tc.local_center = pbounds.get_center()
	tc.radius = tc.half_ext.length() + tc.local_center.length()
	tc.livery = livery
	if owner_a is Ship:
		tc.parent_ship = owner_a as Ship
	elif owner_a != null and owner_a.get_parent() is ShipFragment:
		var pfa := owner_a.get_parent() as ShipFragment
		tc.parent_frag = pfa
		tc.parent_ship = pfa.parent
	if owner_b is Ship:
		tc.parent_ship_b = owner_b as Ship
	elif owner_b != null and owner_b.get_parent() is ShipFragment:
		var pfb := owner_b.get_parent() as ShipFragment
		tc.parent_frag_b = pfb
		if tc.parent_ship_b == null:
			tc.parent_ship_b = pfb.parent
	tc.span = maxf(sz.length(), 0.9)
	tc.inertia_body = Vector3(
		tc.mass_t * (sz.y * sz.y + sz.z * sz.z) / 12.0,
		tc.mass_t * (sz.x * sz.x + sz.z * sz.z) / 12.0,
		tc.mass_t * (sz.x * sz.x + sz.y * sz.y) / 12.0
	).max(Vector3.ONE * 0.4)
	tc.chunk_id = chunk_id
	tc.started_at = battle.time
	tc.root = Node3D.new()
	tc.body = Node3D.new()
	tc.body.position = -tc.com
	tc.root.add_child(tc.body)
	var mi := MeshInstance3D.new()
	mi.mesh = piece.mesh
	ShipBuilder._darken_surfaces(mi, livery)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 24000.0
	tc.body.add_child(mi)
	var tear_m: ArrayMesh = piece.tear
	if tear_m != null and tear_m.get_surface_count() > 0:
		var gl := MeshInstance3D.new()
		gl.mesh = tear_m
		gl.material_override = _get_tear_mat(battle.time)
		gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gl.visibility_range_end = 22000.0
		tc.body.add_child(gl)
	add_child(tc.root)
	tc.root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if owner_a is Ship:
		var os := owner_a as Ship
		if battle != null and battle._batch != null and battle._batch.fleet_pose_valid:
			battle._batch.sync_ship_pose(os, false)
	var phys_owner: Transform3D = ShipFragment.owner_phys_pose(owner_a)
	var prev_owner: Transform3D = ShipFragment.owner_prev_pose(owner_a)
	var show_pose: Transform3D = ShipFragment.owner_visual_pose(owner_a)
	tc.curr_pose = phys_owner * Transform3D(Basis.IDENTITY, tc.com)
	tc.prev_pose = prev_owner * Transform3D(Basis.IDENTITY, tc.com)
	tc.birth_pframe = Engine.get_physics_frames()
	tc.root.global_transform = show_pose * Transform3D(Basis.IDENTITY, tc.com)
	_tear_chunks.append(tc)
	return tc


## Keeps still-tethered plates locked to the interpolated hull and smoothly
## interpolates free-tumbling plates from their exact (prev_pose, curr_pose)
## physics ticks so release transitions never jump at 60 or 120+ FPS.
func _align_tear_chunks() -> void:
	var alpha := Engine.get_physics_interpolation_fraction()
	var cur_pf := Engine.get_physics_frames()
	for tc in _tear_chunks:
		if not is_instance_valid(tc.root):
			continue
		if tc.birth_pin_owner and tc.birth_pframe == cur_pf and is_instance_valid(tc.owner_a):
			tc.root.global_transform = ShipFragment.owner_visual_pose(tc.owner_a) * Transform3D(Basis.IDENTITY, tc.com)
		elif tc.state == 0 and is_instance_valid(tc.owner_a):
			var pose_a := ShipFragment.owner_visual_pose(tc.owner_a)
			tc.root.global_transform = _tear_chunk_peel_transform(tc, pose_a, alpha)
		elif alpha <= 0.0:
			tc.root.global_transform = tc.prev_pose
		elif alpha >= 1.0:
			tc.root.global_transform = tc.curr_pose
		else:
			tc.root.global_transform = tc.prev_pose.interpolate_with(tc.curr_pose, alpha)


func _tear_chunk_peel_transform(tc: TearChunk, pose_a: Transform3D, alpha := 1.0, phys_mode := false) -> Transform3D:
	# Mode I (initiation blast/tension snap) never pre-rotates before detaching.
	if tc.mode == 0 or tc.first_frame or tc.unzip_delay <= 0.005:
		return pose_a * Transform3D(Basis.IDENTITY, tc.com)
	var angle: float = tc.curr_peel_angle if phys_mode else lerpf(tc.prev_peel_angle, tc.curr_peel_angle, alpha)
	if angle <= 1e-6:
		return pose_a * Transform3D(Basis.IDENTITY, tc.com)
	var axis: Vector3 = tc.curr_peel_axis if phys_mode else tc.prev_peel_axis.lerp(tc.curr_peel_axis, alpha)
	if axis.length_squared() < 1e-6:
		axis = tc.hinge_axis
	else:
		axis = axis.normalized()
	var rot := Basis(axis, angle)
	var offset_from_hinge := tc.com - tc.hinge
	var local_pos := tc.hinge + rot * offset_from_hinge
	return pose_a * Transform3D(rot, local_pos)


func _attach_chunk_visuals(body: Node3D, piece: Dictionary, livery: String) -> void:
	if body == null or not is_instance_valid(body) or piece.get("empty", true):
		return
	var mi := MeshInstance3D.new()
	mi.mesh = piece.mesh
	ShipBuilder._darken_surfaces(mi, livery)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 26000.0
	body.add_child(mi)
	if (piece.tear as ArrayMesh).get_surface_count() > 0:
		var gl := MeshInstance3D.new()
		gl.mesh = piece.tear
		gl.material_override = _get_tear_mat(battle.time)
		gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gl.visibility_range_end = 22000.0
		body.add_child(gl)


## Retires a WorkerThreadPool task ID safely so discarded jobs are always
## joined before shutdown (preventing Godot `WorkerThreadPool::finish` SIGABRT).
func _retire_async_task(job: Dictionary) -> void:
	if job.has("async"):
		var aj: Dictionary = job.async
		var tid := ShipBuilder.cancel_async_extract(aj)
		if tid >= 0:
			_orphaned_tasks.append(tid)


## Returns true once every pending async plate extract for `owner_node`'s
## `job_chunks` has completed on WorkerThreadPool, allowing `hull_mi.mesh`
## and all newly detaching plates to publish on the exact same rendered frame.
func are_chunk_extracts_ready(owner_node: Node, job_chunks: PackedInt32Array) -> bool:
	if _pending_chunks.is_empty() or owner_node == null or not is_instance_valid(owner_node):
		return true
	var chunk_set := {}
	for ci in job_chunks:
		chunk_set[int(ci)] = true
	for cj: Dictionary in _pending_chunks:
		if not cj.has("async") or bool(cj.get("shatter", false)):
			continue
		var on_raw: Variant = cj.get("owner_node")
		var matches_owner: bool = (on_raw == owner_node)
		if not matches_owner and is_instance_valid(on_raw) and (on_raw as Node).get_parent() == owner_node:
			matches_owner = true
		if not matches_owner:
			continue
		var cci: int = int(cj.get("ci", -1))
		if cci >= 0 and not chunk_set.has(cci):
			continue
		if not ShipBuilder.is_async_extract_done(cj.async as Dictionary):
			return false
	return true


func _cancel_pending_seams() -> void:
	for job: Dictionary in _pending_seams:
		if job.has("async"):
			var tid := ShipBuilder.cancel_async_extract(job.async as Dictionary)
			if tid >= 0:
				WorkerThreadPool.wait_for_task_completion(tid)
	_pending_seams.clear()
	for cj: Dictionary in _pending_chunks:
		if cj.has("async"):
			var tid := ShipBuilder.cancel_async_extract(cj.async as Dictionary)
			if tid >= 0:
				WorkerThreadPool.wait_for_task_completion(tid)
	_pending_chunks.clear()
	for tid in _orphaned_tasks:
		if tid >= 0:
			WorkerThreadPool.wait_for_task_completion(tid)
	_orphaned_tasks.clear()
	ShipBuilder.shutdown_workers()


func _spawn_seam_pieces(seam_pieces: Array[Dictionary], livery: String, ji: int, side: int,
		owner_a: Node3D, owner_b: Node3D, rel_pose: Transform3D, base_v: Vector3, base_w: Vector3,
		owner_com: Vector3, break_seed: int) -> int:
	if owner_a == null or not is_instance_valid(owner_a):
		return 0
	var spawned := 0
	for p_idx in seam_pieces.size():
		var piece: Dictionary = seam_pieces[p_idx]
		var kin := HullFracture.chunk_kinematics(break_seed ^ int(piece.seed), (ji << 4) | (side << 3) | p_idx,
			(piece.com as Vector3) - owner_com, piece.outward, piece.cut_n, int(piece.mode), rel_pose, base_v, base_w)
		var tc := _spawn_tear_chunk(owner_a, owner_b, side, piece, kin, int(piece.mode), -1, livery)
		if tc != null:
			spawned += 1
	return spawned


func _emit_seam_side(def: Dictionary, livery: String, ji: int, side: int,
		owner_a: Node3D, owner_b: Node3D, prior_lost: PackedInt32Array, hit_local: Vector3,
		rel_pose: Transform3D, base_v: Vector3, base_w: Vector3, owner_com: Vector3,
		break_seed: int) -> int:
	if owner_a == null or not is_instance_valid(owner_a):
		return 0
	var seam_pieces := ShipBuilder.extract_seam_chunks(def, ji, side, prior_lost, hit_local)
	return _spawn_seam_pieces(seam_pieces, livery, ji, side, owner_a, owner_b,
		rel_pose, base_v, base_w, owner_com, break_seed)


func _drain_pending_seams() -> void:
	if not _orphaned_tasks.is_empty():
		var still_orphaned: Array[int] = []
		for tid in _orphaned_tasks:
			if tid >= 0:
				if WorkerThreadPool.is_task_completed(tid):
					WorkerThreadPool.wait_for_task_completion(tid)
				else:
					still_orphaned.append(tid)
		_orphaned_tasks = still_orphaned
	var t_drain := Time.get_ticks_usec()
	var sync_budget := 1
	var async_seam_budget := 2
	var remaining: Array[Dictionary] = []
	for job: Dictionary in _pending_seams:
		if Time.get_ticks_usec() - t_drain > 2200:
			remaining.append(job)
			continue
		if job.has("async"):
			var aj: Dictionary = job.async
			if async_seam_budget <= 0 or not ShipBuilder.is_async_extract_done(aj):
				remaining.append(job)
				continue
			async_seam_budget -= 1
			var seam_pieces := ShipBuilder.finish_async_seam_extract(aj)
			var oa_raw: Variant = job.owner_a
			if is_instance_valid(oa_raw):
				var ob_raw: Variant = job.owner_b
				var ob: Node3D = ob_raw if is_instance_valid(ob_raw) else null
				_spawn_seam_pieces(seam_pieces, job.livery, int(job.ji), int(job.side),
					oa_raw as Node3D, ob, job.rel_pose, job.base_v, job.base_w,
					job.owner_com, int(job.break_seed))
			continue
		if sync_budget <= 0:
			remaining.append(job)
			continue
		var oa_raw: Variant = job.owner_a
		if not is_instance_valid(oa_raw):
			continue
		var ob_raw: Variant = job.owner_b
		var ob: Node3D = ob_raw if is_instance_valid(ob_raw) else null
		_emit_seam_side(job.def, job.livery, int(job.ji), int(job.side),
			oa_raw as Node3D, ob, job.prior_lost, job.hit_local, job.rel_pose,
			job.base_v, job.base_w, job.owner_com, int(job.break_seed))
		sync_budget -= 1
	_pending_seams = remaining
	_drain_pending_chunks(true)


func _drain_pending_chunks(allow_sync: bool, only_unpinned_heavy := false) -> void:
	var t_drain := Time.get_ticks_usec()
	var cbudget := 1 if (allow_sync and not only_unpinned_heavy) else 0
	var shatter_budget := 2 if allow_sync else 16
	var async_budget := 3 if allow_sync else 24
	var rem_chunks: Array[Dictionary] = []
	for cj: Dictionary in _pending_chunks:
		if only_unpinned_heavy and not (cj.has("heavy_body") and bool(cj.get("unpinned", false))):
			rem_chunks.append(cj)
			continue
		if not only_unpinned_heavy and Time.get_ticks_usec() - t_drain > 2200:
			rem_chunks.append(cj)
			continue
		if cj.has("async"):
			var caj: Dictionary = cj.async
			var is_shatter := bool(cj.get("shatter", false))
			if (is_shatter and shatter_budget <= 0) or (not is_shatter and async_budget <= 0):
				rem_chunks.append(cj)
				continue
			if not ShipBuilder.is_async_extract_done(caj):
				rem_chunks.append(cj)
				continue
			# Release a detached plate on the EXACT frame its own hole is visibly
			# opened on the parent hull (`_visible_holes.has(ci)`), so continuous
			# fire on newer chunks NEVER traps earlier ready plates!
			var gate_owner: Variant = cj.get("owner_node")
			var cci: int = int(cj.get("ci", -1))
			var hole_ready: bool = bool(cj.get("hole_open", false)) or not is_instance_valid(gate_owner)
			if not hole_ready and gate_owner is Ship and cci >= 0 and (gate_owner as Ship)._visible_holes.has(cci):
				hole_ready = true
			if not hole_ready and not ShipBuilder.has_pending_instance_fracture(gate_owner as Node):
				hole_ready = true
			if not hole_ready:
				rem_chunks.append(cj)
				continue
			if cj.has("heavy_body"):
				if bool(cj.get("unpinned", false)) and not Engine.is_in_physics_frame():
					rem_chunks.append(cj)
					continue
				if not is_shatter:
					async_budget -= 1
				var piece_h := ShipBuilder.finish_async_chunk_extract(caj)
				var hb_raw: Variant = cj.heavy_body
				if is_instance_valid(hb_raw):
					var hb := hb_raw as Node3D
					_attach_chunk_visuals(hb, piece_h, cj.livery)
					if not hb.visible:
						hb.visible = true
					var hf_raw: Variant = cj.get("heavy_frag")
					if is_instance_valid(hf_raw):
						(hf_raw as ShipFragment).release_visual_pin()
				continue
			if not is_shatter:
				async_budget -= 1
			var piece := ShipBuilder.finish_async_chunk_extract(caj)
			var owner_raw: Variant = cj.owner_node
			if not is_instance_valid(owner_raw) or piece.get("empty", true):
				continue
			if is_shatter:
				shatter_budget -= 1
				var ch_s: Dictionary = cj.ch
				var spose: Transform3D = cj.shatter_pose
				var svel: Vector3 = cj.shatter_vel
				var somega: Vector3 = cj.shatter_omega
				var dt_wait := maxf(0.0, battle.time - float(cj.get("shatter_t", battle.time)))
				var base_pose := spose * Transform3D(Basis.IDENTITY, piece.com)
				var adv_origin := base_pose.origin + svel * dt_wait
				var adv_basis := base_pose.basis
				var w_len := somega.length()
				if w_len > 1e-4 and dt_wait > 0.0:
					adv_basis = (Basis(somega / w_len, w_len * dt_wait) * adv_basis).orthonormalized()
				var adv_pose := Transform3D(adv_basis, adv_origin)
				var kin_s := HullFracture.chunk_kinematics(int(cj.break_seed), cci,
					(piece.com as Vector3), ch_s.normal, ch_s.normal, 0,
					spose, svel, Vector3.ZERO, cj.out_w)
				kin_s.unzip_delay = 0.0
				var tc_s := _spawn_tear_chunk(owner_raw as Node3D, null, int(cj.csec), piece, kin_s, 0, cci, cj.livery)
				if tc_s != null:
					var tick := 1.0 / Engine.physics_ticks_per_second
					tc_s.state = 1
					tc_s.birth_pin_owner = false
					tc_s.curr_pose = adv_pose
					tc_s.prev_pose = Transform3D(adv_basis, adv_origin - svel * tick)
					tc_s.root.global_transform = tc_s.prev_pose.interpolate_with(tc_s.curr_pose, Engine.get_physics_interpolation_fraction())
					tc_s.velocity = svel
					tc_s.ang_vel = somega
				continue
			var ch: Dictionary = cj.ch
			var onode := owner_raw as Node3D
			var live_pose: Transform3D
			var live_v: Vector3 = cj.base_v
			var live_w: Vector3 = cj.base_w
			if onode is Ship:
				var os_c := onode as Ship
				if battle != null and battle._batch != null and battle._batch.fleet_pose_valid:
					battle._batch.sync_ship_pose(os_c, false)
				live_pose = Transform3D(os_c.sim_basis, os_c.sim_pos)
				live_v = os_c.velocity
				live_w = os_c.ang_vel
			else:
				live_pose = onode.global_transform
				if onode.get_parent() is ShipFragment:
					var pf := onode.get_parent() as ShipFragment
					live_v = pf.velocity
					live_w = pf.ang_vel
			var kin := HullFracture.chunk_kinematics(int(cj.break_seed), cci,
				(piece.com as Vector3) - (cj.owner_com as Vector3), ch.normal, ch.normal, 0,
				live_pose, live_v, live_w, cj.world_hit_d)
			var tc := _spawn_tear_chunk(onode, null, int(cj.csec), piece, kin, 0, cci, cj.livery)
			var s_raw: Variant = cj.ship
			if tc != null and is_instance_valid(s_raw):
				_move_chunk_scars(s_raw as Ship, ch, tc.body)
			continue
		if cbudget <= 0:
			rem_chunks.append(cj)
			continue
		var owner_raw: Variant = cj.owner_node
		if not is_instance_valid(owner_raw):
			continue
		var cci_s: int = int(cj.get("ci", -1))
		var s_ready: bool = bool(cj.get("hole_open", false))
		if not s_ready and owner_raw is Ship and cci_s >= 0 and (owner_raw as Ship)._visible_holes.has(cci_s):
			s_ready = true
		if not s_ready and not ShipBuilder.has_pending_instance_fracture(owner_raw as Node):
			s_ready = true
		if not s_ready:
			rem_chunks.append(cj)
			continue
		var piece := ShipBuilder.extract_chunk_piece(cj.def, cci_s, cj.already)
		if not piece.empty:
			var ch: Dictionary = cj.ch
			var kin := HullFracture.chunk_kinematics(int(cj.break_seed), cci_s,
				(piece.com as Vector3) - (cj.owner_com as Vector3), ch.normal, ch.normal, 0,
				cj.rel_pose, cj.base_v, cj.base_w, cj.world_hit_d)
			var tc := _spawn_tear_chunk(owner_raw as Node3D, null, int(cj.csec), piece, kin, 0, cci_s, cj.livery)
			var s_raw: Variant = cj.ship
			if tc != null and is_instance_valid(s_raw):
				_move_chunk_scars(s_raw as Ship, ch, tc.body)
		cbudget -= 1
	_pending_chunks = rem_chunks


func _step_tear_chunks(dt: float, cp: Vector3, draw: bool) -> void:
	var cur_pf := Engine.get_physics_frames()
	var i := _tear_chunks.size() - 1
	while i >= 0:
		var tc := _tear_chunks[i]
		if not is_instance_valid(tc.root):
			_tear_chunks.remove_at(i)
			i -= 1
			continue
		if tc.state == 0 and tc.birth_pframe == cur_pf:
			# Hold newly born plates at exact unpeeled birth pose through their birth physics tick
			# so sync-spawned and async-drained pieces both start peeling smoothly from angle=0 on tick+1.
			tc.prev_age = 0.0
			tc.age = 0.0
			tc.first_frame = true
			tc.prev_peel_angle = 0.0
			tc.curr_peel_angle = 0.0
			tc.prev_peel_axis = tc.hinge_axis
			tc.curr_peel_axis = tc.hinge_axis
			if is_instance_valid(tc.owner_a) and not tc.owner_a.is_queued_for_deletion():
				if tc.owner_a is Ship and battle != null and battle._batch != null and battle._batch.fleet_pose_valid:
					battle._batch.sync_ship_pose(tc.owner_a as Ship, false)
				tc.curr_pose = ShipFragment.owner_phys_pose(tc.owner_a) * Transform3D(Basis.IDENTITY, tc.com)
			i -= 1
			continue
		tc.prev_age = tc.age
		tc.age += dt
		tc.first_frame = false
		if tc.age >= tc.life:
			tc.root.queue_free()
			_tear_chunks.remove_at(i)
			i -= 1
			continue
		if tc.state == 0:
			tc.prev_peel_angle = tc.curr_peel_angle
			tc.prev_peel_axis = tc.curr_peel_axis
			var lost_owner := not is_instance_valid(tc.owner_a) or tc.owner_a.is_queued_for_deletion()
			var pose_a := Transform3D.IDENTITY
			if not lost_owner:
				if tc.owner_a is Ship:
					var os_t := tc.owner_a as Ship
					if battle != null and battle._batch != null and battle._batch.fleet_pose_valid:
						battle._batch.sync_ship_pose(os_t, false)
				if is_instance_valid(tc.owner_b) and tc.owner_b is Ship and battle != null and battle._batch != null and battle._batch.fleet_pose_valid:
					battle._batch.sync_ship_pose(tc.owner_b as Ship, false)
				pose_a = ShipFragment.owner_phys_pose(tc.owner_a)
				if tc.mode != 0 and tc.unzip_delay > 0.005:
					var frac_p := clampf(tc.age / maxf(tc.unzip_delay, 0.02), 0.0, 1.0)
					var stretch := 0.0
					var drag_local := Vector3.ZERO
					if is_instance_valid(tc.owner_b) and not tc.owner_b.is_queued_for_deletion():
						var pose_b := ShipFragment.owner_phys_pose(tc.owner_b)
						var drag_w := (pose_b * tc.snag) - (pose_a * tc.snag)
						stretch = drag_w.length() * clampf(tc.age / 0.05, 0.0, 1.0)
						if stretch > 1e-4:
							drag_local = pose_a.basis.inverse() * drag_w
					var target_angle: float
					if tc.mode == 1:
						# Mode II: smooth hemisphere-locked steering toward separation pull (never snaps axis).
						if stretch > 1e-4:
							var lever := tc.snag - tc.hinge
							if lever.length_squared() < 1e-4:
								lever = tc.com - tc.hinge
							var drag_ax := lever.cross(drag_local)
							if drag_ax.length_squared() > 1e-5:
								var cand_ax := drag_ax.normalized()
								if cand_ax.dot(tc.curr_peel_axis) > 0.25:
									var steer_w := 0.15 * (1.0 - clampf(tc.curr_peel_angle, 0.0, 0.85))
									tc.curr_peel_axis = tc.curr_peel_axis.lerp(cand_ax, steer_w).normalized()
						target_angle = clampf(stretch / maxf(tc.span, 1.0) * 0.65 + frac_p * 0.22, 0.0, 0.95)
					else:
						# Mode III: compression lip peel driven by seam separation and creep.
						target_angle = clampf(frac_p * 0.58 + stretch / maxf(tc.span, 1.0) * 0.45, 0.0, 1.05)
					# Plastically bent armor plate never springs backward if owner_b rebounds or is evicted.
					if target_angle > tc.curr_peel_angle:
						tc.curr_peel_angle = minf(target_angle, tc.curr_peel_angle + dt * 2.4)
				tc.curr_pose = _tear_chunk_peel_transform(tc, pose_a, 1.0, true)
				if draw and tc.mode >= 1 and _vfx_rng.randf() < 0.35:
					var hp := pose_a * tc.hinge
					if hp.distance_squared_to(cp) < 1600.0 * 1600.0:
						var sdir := _random_direction()
						_spawn_streak(hp, tc.launch_vel + sdir * 12.0, Vector3(1.0, 0.55, 0.16), 0.18, 0.45, 0.0002, 0.22, 3.4, 0.4, sdir)
			else:
				tc.curr_pose.origin += tc.launch_vel * dt
			if lost_owner or tc.age >= tc.unzip_delay:
				# Final weld snaps — launch into torque-free anisotropic tumble!
				tc.state = 1
				if not lost_owner:
					var owner_v := Vector3.ZERO
					var owner_w := Vector3.ZERO
					if tc.owner_a is Ship:
						owner_v = (tc.owner_a as Ship).velocity
						owner_w = (tc.owner_a as Ship).ang_vel
					else:
						var pfrag := tc.owner_a.get_parent() as ShipFragment
						if pfrag != null:
							owner_w = pfrag.ang_vel
							owner_v = pfrag.velocity + owner_w.cross(pfrag.global_basis * tc.owner_a.position)
					var arm_delta := (tc.curr_pose.origin - pose_a.origin) - pose_a.basis * tc.com
					tc.velocity = tc.launch_vel + owner_w.cross(arm_delta)
				else:
					tc.velocity = tc.launch_vel
				tc.ang_vel = tc.launch_omega
				if not tc.sound_played and tc.mode >= 1 and tc.curr_pose.origin.distance_squared_to(cp) < 4200.0 * 4200.0:
					tc.sound_played = true
					var pitch := lerpf(1.32, 0.80, clampf(tc.mass_t / 40.0, 0.0, 1.0))
					battle.play_sound("chunk_tear", tc.curr_pose.origin, false, pitch)
		else:
			tc.curr_pose.origin += tc.velocity * dt
			if not tc.ang_vel.is_finite():
				tc.ang_vel = Vector3.ZERO
			var w0_sq := tc.ang_vel.length_squared()
			if w0_sq > 1e-10:
				var b := tc.curr_pose.basis
				var wb := b.transposed() * tc.ang_vel
				var l_b := Vector3(tc.inertia_body.x * wb.x, tc.inertia_body.y * wb.y, tc.inertia_body.z * wb.z)
				var dw_b := l_b.cross(wb)
				wb += Vector3(dw_b.x / maxf(tc.inertia_body.x, 0.1), dw_b.y / maxf(tc.inertia_body.y, 0.1), dw_b.z / maxf(tc.inertia_body.z, 0.1)) * dt
				var nw := b * wb
				if nw.is_finite():
					var max_w := minf(sqrt(w0_sq) * 1.02, 16.0)
					var w_len := nw.length()
					if w_len > max_w:
						nw *= max_w / w_len
						w_len = max_w
					tc.ang_vel = nw
					if w_len > 1e-5:
						var ax := nw / w_len
						if ax.is_normalized():
							tc.curr_pose.basis = (Basis(ax, w_len * dt) * b).orthonormalized()
		i -= 1
	# Refresh tight world-space broadphase AABB + spatial hash of free TearChunks
	# for O(1) projectile/torpedo rejection across 20 km fleet battles.
	_tear_free_count = 0
	_tear_grid.clear()
	for bi in _tear_grid_used:
		(_tear_grid_pool[bi] as Array).clear()
	_tear_grid_used = 0
	var have_b := false
	var fb := AABB()
	var inv_cell := 1.0 / TEAR_CELL
	var sync_cap := _tear_chunks.size()
	if _tear_sync_pos.size() < sync_cap:
		_tear_sync_pos.resize(sync_cap)
		_tear_sync_prev.resize(sync_cap)
		_tear_sync_rad.resize(sync_cap)
	for tc in _tear_chunks:
		if tc.state != 1 or not is_instance_valid(tc.root):
			continue
		var c := tc.curr_pose.origin
		_tear_sync_pos[_tear_free_count] = c
		_tear_sync_prev[_tear_free_count] = tc.prev_pose.origin
		_tear_sync_rad[_tear_free_count] = tc.radius
		var pad_r := tc.radius + 3.0
		var ext := Vector3.ONE * pad_r
		var cb := AABB(c - ext, ext * 2.0)
		if not have_b:
			fb = cb
			have_b = true
		else:
			fb = fb.merge(cb)
		var lo := Vector3i(floori((c.x - pad_r) * inv_cell), floori((c.y - pad_r) * inv_cell), floori((c.z - pad_r) * inv_cell))
		var hi := Vector3i(floori((c.x + pad_r) * inv_cell), floori((c.y + pad_r) * inv_cell), floori((c.z + pad_r) * inv_cell))
		for cx in range(lo.x, hi.x + 1):
			var kx := (cx + 32768) << 34
			for cy in range(lo.y, hi.y + 1):
				var kxy := kx | ((cy + 32768) << 17)
				for cz in range(lo.z, hi.z + 1):
					var key := kxy | (cz + 32768)
					var bucket: Variant = _tear_grid.get(key)
					if bucket == null:
						var nb: Array
						if _tear_grid_used < _tear_grid_pool.size():
							nb = _tear_grid_pool[_tear_grid_used]
						else:
							nb = []
							_tear_grid_pool.append(nb)
						_tear_grid_used += 1
						nb.append(tc)
						_tear_grid[key] = nb
					else:
						(bucket as Array).append(tc)
		_tear_free_count += 1
	_tear_free_bounds = fb if have_b else AABB()
	_sync_native_tears(_tear_free_count)
	# Drain newly completed async seam/chunk extractions AFTER stepping existing
	# pieces so immediate-release Mode I plates stay in state=0 on their birth
	# tick and align to the interpolated moving hull on their first rendered frame.
	_drain_pending_seams()


## Fast O(1)-guarded spatial-hash segment hit test against free-tumbling TearChunk hull plates.
## Applies momentum/spin transfer, sparks, and shatters lighter plates on heavy hits.
## Returns world impact point or Vector3.INF on miss.
func hit_tear_chunk(p0: Vector3, p1: Vector3, proj_kind: int, proj_vel: Vector3, dt: float,
		shooter: Ship = null, is_torpedo := false, checked_bounds := false) -> Vector3:
	if _tear_free_count <= 0 or _tear_grid.is_empty():
		return Vector3.INF
	if not checked_bounds:
		var seg_bb := AABB(p0, Vector3.ZERO).expand(p1).grow(2.5)
		if not _tear_free_bounds.intersects(seg_bb):
			return Vector3.INF
	var inv_cell := 1.0 / TEAR_CELL
	var seg := p1 - p0
	var step_len := seg.length()
	var n_steps := maxi(1, ceili(step_len / (TEAR_CELL * 0.45)))
	var best_frac := INF
	var best_tc: TearChunk = null
	var best_wp := Vector3.INF
	var last_key := -1
	for si in n_steps + 1:
		var pt := p0 if n_steps == 0 else p0 + seg * (float(si) / float(n_steps))
		var key := ((floori(pt.x * inv_cell) + 32768) << 34) | ((floori(pt.y * inv_cell) + 32768) << 17) | (floori(pt.z * inv_cell) + 32768)
		if key == last_key:
			continue
		last_key = key
		var bucket: Variant = _tear_grid.get(key)
		if bucket == null:
			continue
		for tc: TearChunk in bucket:
			if tc.state != 1 or not is_instance_valid(tc.root) or tc.age >= tc.life:
				continue
			if is_torpedo and shooter != null and tc.age < 0.35 and (tc.parent_ship == shooter or tc.parent_ship_b == shooter):
				continue
			var c1 := tc.curr_pose.origin
			var c0 := tc.prev_pose.origin
			var reach := tc.radius + step_len + c1.distance_to(c0)
			if p1.distance_squared_to(c1) > reach * reach:
				continue
			var p0_rel := p0 + (c1 - c0)
			if Ballistics.point_segment_distance(c1, p0_rel, p1) > tc.radius:
				continue
			var inv_b := tc.curr_pose.basis.transposed()
			var la := inv_b * (p0_rel - c1) - tc.local_center
			var lb := inv_b * (p1 - c1) - tc.local_center
			var he := tc.half_ext
			var box := AABB(-he, he * 2.0)
			var hit_v: Variant = box.intersects_segment(la, lb)
			if hit_v == null:
				continue
			var hp_local: Vector3 = (hit_v as Vector3) + tc.local_center
			var d_seg := lb - la
			var d2 := d_seg.length_squared()
			var frac := clampf(((hit_v as Vector3) - la).dot(d_seg) / maxf(d2, 1e-8), 0.0, 1.0)
			if frac < best_frac:
				best_frac = frac
				best_tc = tc
				best_wp = c1 + tc.curr_pose.basis * hp_local
	if best_tc == null:
		return Vector3.INF
	var slug_t := 0.28 if is_torpedo else (0.04 if proj_kind == 1 else 0.002)
	best_tc.impulse((proj_vel - best_tc.velocity) * slug_t, best_wp)
	spark(best_wp)
	if is_torpedo:
		warhead(best_wp, best_tc.velocity)
		debris(best_wp, best_tc.velocity, 12, clampf(best_tc.span * 0.25, 0.7, 2.4), best_tc.livery)
		best_tc.age = best_tc.life
	elif proj_kind == 1:   # KIND_RAIL
		debris(best_wp, best_tc.velocity, 8, clampf(best_tc.span * 0.22, 0.6, 1.8), best_tc.livery)
		if best_tc.mass_t < 15.0:
			best_tc.age = best_tc.life
	return best_wp


## Sparks and molten drips off severed cabling across fresh tears.
func _step_tear_fx(dt: float, cp: Vector3, draw: bool) -> void:
	var n := _tear_fx.size()
	var i := 0
	while i < n:
		var fx := _tear_fx[i]
		fx.remaining -= dt
		if not is_instance_valid(fx.source) or fx.remaining <= 0.0:
			n -= 1
			if i < n:
				_tear_fx[i] = _tear_fx[n]
			_tear_fx.resize(n)
			continue
		i += 1
		var elapsed := TEAR_FX_TIME - fx.remaining
		var shed := not fx.shed_done and elapsed >= 0.08 + 0.05 * float(fx.parity)
		fx.cooldown -= dt
		if (fx.cooldown > 0.0 and not shed) or not draw:
			continue
		var node := fx.source
		if not node.visible or not node.is_visible_in_tree():
			continue
		if node is Ship:
			var sh := node as Ship
			var cull_r := VENT_CULL_RANGE + sh.radius
			if sh.sim_pos.distance_squared_to(cp) > cull_r * cull_r:
				fx.shed_done = true
				continue
			sh.sync_node_pose()
		var wp := node.global_transform * fx.point
		if wp.distance_squared_to(cp) > VENT_CULL_RANGE * VENT_CULL_RANGE:
			fx.shed_done = true
			continue
		# Use velocity at the original hull origin on both sides. A piece
		# tumbles about its own centre of mass, offset from that origin.
		var velocity: Vector3
		var omega: Vector3
		var livery: String
		if node is Ship:
			velocity = node.velocity
			omega = node.ang_vel
			livery = node.def.livery
		else:
			var piece := node.get_parent() as ShipFragment
			if piece == null:
				continue
			omega = piece.ang_vel
			velocity = piece.velocity + omega.cross(piece.global_basis * node.position)
			livery = piece.livery
		# Fading with the heat: frequent at first, now and then later.
		var life := fx.remaining / TEAR_FX_TIME
		if shed:
			if life > 0.89:
				var phase := _vfx_rng.randf_range(0.0, TAU)
				_strip_laminate(fx, phase, velocity, omega)
				_shed_fittings(fx, phase, velocity, omega, livery)
			fx.shed_done = true
			if fx.cooldown > 0.0:
				continue
		fx.cooldown = _vfx_rng.randf_range(0.04, 0.3) / maxf(life, 0.15)
		var offset: Vector3 = fx.cut.u * _vfx_rng.randf_range(-0.85, 0.85) * float(fx.cut.hu) \
			+ fx.cut.v * _vfx_rng.randf_range(-0.85, 0.85) * float(fx.cut.hv)
		var lp: Vector3 = HullFracture.release_point(fx.cut, fx.point + offset, true)
		var p := node.global_transform * lp
		var drift := velocity + omega.cross(node.global_basis * lp)
		var nw: Vector3 = node.global_basis * fx.cut.n
		var radius := minf(fx.cut.hu, fx.cut.hv)
		var span := clampf(radius * 0.024, 0.10, 0.46)
		_spawn_flash(p, drift, span * 2.2, span * 1.5, Color(1.0,0.66,0.31), 0.068, 3.1, 2.0)
		for k in (3 if life > 0.75 else 1):
			var dir := (nw + _random_direction() * 0.93).normalized()
			var speed := _vfx_rng.randf_range(4.0,18.0)
			_spawn_streak(p, drift + dir * speed, Vector3(1.0,0.48,0.13), span * 0.16, speed * 0.034,
				0.00019, _vfx_rng.randf_range(0.15,0.46), 3.7, 0.4, dir)
		if fx.held > 0 and TEAR_FX_TIME - fx.remaining >= fx.shed_at and life > 0.89:
			var outward := (nw + node.global_basis * offset.normalized() * 0.71).normalized()
			debris(p, drift, 1, clampf(radius * 0.092, 0.34, 3.0), livery, outward)
			fx.held -= 1
			fx.shed_at += 0.62 + 0.53 * fx.shed_at


## Hull scars placed on `ship` so far (including ones the ring buffer recycled).
func scar_count(ship: Ship) -> int:
	return _scars.get(ship, {}).get("next", 0)


func _step_scars(dt: float) -> void:
	# Scar cooling runs entirely on the GPU via `battle_now` in hull_scar.gdshader.
	_scar_prune_t += dt
	if _scar_prune_t >= 0.5:
		_scar_prune_t = 0.0
		if not _scars.is_empty():
			_dead_keys.clear()
			for s in _scars:
				if not is_instance_valid(s):
					_dead_keys.append(s)
				elif not s.alive:
					_close_apertures(s, _scars[s])
			for s in _dead_keys:
				_scars.erase(s)
		if not _dents.is_empty():
			_dead_keys.clear()
			for s in _dents:
				if not is_instance_valid(s):
					_dead_keys.append(s)
			for s in _dead_keys:
				_dents.erase(s)


## The flash is short compared with the expanding metal vapour. The two
## light sources move out past the hull, where they can light its armour.
func explosion(pos: Vector3, size: float, color: Color, light := true, duration := 1.2,
		drift := Vector3.ZERO, outlet := Vector3.ZERO, secondary := Vector3.ZERO,
		reactor := false) -> void:
	if battle != null and size >= 6.0:
		if size > 60.0:
			battle.play_sound("explosion_large", pos)
		else:
			var atten := lerpf(-4.5, 0.0, clampf((size - 6.0) / 36.0, 0.0, 1.0))
			battle.play_sound("explosion_small", pos, false, 1.0, atten)
	var halo := Color(0.32, 0.65, 1.0) if reactor else color
	var core := CHERENKOV_CORE if reactor else Color(1.0, 0.87, 0.57)
	_spawn_flash(pos, drift, size * 1.45, size * 1.45, core, 0.32 if reactor else 0.21,
		4.2 if reactor else 3.5, 1.8, size * 0.22)
	_spawn_flash(pos, drift, size * 3.6, size * 3.6, halo, 0.88 if reactor else 0.57,
		1.45 if reactor else 1.15, 1.55, size * 0.24)
	_spawn_flash(pos, drift, size * 4.5, size * 0.032, halo, 0.44, 1.85, 1.55, size * 0.19)
	if light:
		var power := size * size
		_add_light(pos, halo, size * 14.0, power * 2.8, 0.68, 2.0, null, Vector3.ZERO, drift)
		for axis: Vector3 in [outlet, secondary]:
			if not axis.is_zero_approx():
				_add_light(pos + axis * size * 0.15, color, size * 5.0, power * 0.38,
					duration * 0.78, 2.0, null, Vector3.ZERO, drift + axis * size * 0.31)
	_shockwave(pos, size * 0.16, size * 3.8, halo, core,
		1.85 if reactor else 1.48, 3.2 if reactor else 2.8, drift, outlet, secondary, true)
	if _items.size() <= MAX_ACTIVE + 64:
		_cloud(pos, size, color, duration, drift, outlet, secondary, 0.49 if reactor else 0.0)


## A partial failure vents outwards from the magazine. Secondary
## charges coast with the ruptured rack even if its parent is gone by ignition.
func cook_off(ship: Ship, pos: Vector3, reach: float) -> void:
	ship.sync_node_pose()
	var local := ship.to_local(pos)
	var radial := Vector3(local.x, local.y, 0.0)
	var axis := ship.global_basis * (Vector3.UP if radial.is_zero_approx() else radial.normalized())
	var size := clampf(reach * 3.4, 48.0, 120.0)
	explosion(pos, size, Color(1.0, 0.49, 0.11), true, 1.85, ship.velocity, axis, -axis)
	_chain_reaction(pos, size, ship.velocity, axis, -axis, ship.global_basis.z, true)


func _chain_reaction(pos: Vector3, size: float, drift: Vector3, outlet: Vector3,
		secondary: Vector3, along: Vector3, partial: bool) -> void:
	for k in (2 if partial else 3):
		if _cookoffs.size() >= MAX_ACTIVE:
			break
		var axis := secondary if k == 1 else outlet
		var rack := along * (-1.0 if k == 0 else 1.0)
		var dir := (axis + rack * (0.64 if k < 2 else 1.5) + _random_direction() * 0.27).normalized()
		var speed := size * _vfx_rng.randf_range(0.42, 0.72)
		_cookoffs.append({"time": COOK_OFF_DELAYS[k], "pos": pos + rack * size * 0.09,
			"drift": drift + dir * speed, "axis": dir, "size": size * (0.39 if partial else 0.52)})


func _step_cookoffs(dt: float) -> void:
	for i in range(_cookoffs.size() - 1, -1, -1):
		var charge := _cookoffs[i]
		charge.time -= dt
		if charge.time > 0.0:
			charge.pos += charge.drift * dt
			continue
		_cookoffs.remove_at(i)
		var pos: Vector3 = charge.pos
		var drift: Vector3 = charge.drift
		var axis: Vector3 = charge.axis
		var size: float = charge.size
		var flame := Color(1.0, 0.52, 0.08)
		var core := Color(1.0, 0.91, 0.67)
		_spawn_flash(pos, drift, size * 1.65, size * 1.65, core, 0.24, 3.3, 1.65, size * 0.19)
		_add_light(pos, flame, size * 5.0, size * size, 0.62, 2.0, null, Vector3.ZERO, drift)
		if _items.size() < MAX_ACTIVE:
			_cloud(pos, size, flame, 1.47, drift, axis, -axis, 0.0)
			_shockwave(pos, size * 0.12, size * 4.5, flame, core, 1.24, 2.1, drift, axis, -axis)


func _prune_scars_mask(ship: Ship, mask: int) -> void:
	var entry: Dictionary = _scars.get(ship, {})
	if entry.is_empty():
		return
	var mm: MultiMesh = entry.mm
	if mm.visible_instance_count == 0 and (entry.cuts as Dictionary).is_empty():
		return
	var removed_cut := false
	for ap_idx: int in entry.cuts.keys():
		var ap: Vector4 = entry.cuts[ap_idx]
		var sec := ship.structure.section_at(Vector3(ap.x, ap.y, ap.z))
		if (mask & (1 << sec)) != 0:
			_flatten(entry, ap_idx)
			removed_cut = true
	for i in mm.visible_instance_count:
		var t: Transform3D = entry.poses[i]
		if t.basis.x == Vector3.ZERO:
			continue
		if (mask & (1 << ship.structure.section_at(t.origin))) == 0:
			continue
		if entry.cuts.has(i):
			_flatten(entry, i)
			removed_cut = true
		entry.poses[i] = Transform3D(Basis.from_scale(Vector3.ZERO), t.origin)
		mm.set_instance_transform(i, entry.poses[i])
		mm.reset_instance_physics_interpolation(i)
	if removed_cut:
		if entry.cuts.is_empty():
			_close_apertures(ship, entry)
		else:
			_write_apertures(entry)


func _step_vaporize_waves(dt: float) -> void:
	for i in range(_vaporize_waves.size() - 1, -1, -1):
		var w := _vaporize_waves[i]
		w.age = float(w.age) + dt
		w.pos = (w.pos as Vector3) + (w.drift as Vector3) * dt
		var age: float = float(w.age)
		var max_age: float = float(w.max_age)
		var reactor: bool = w.reactor
		if not reactor and age < float(w.delay):
			continue
		var pos: Vector3 = w.pos
		var drift: Vector3 = w.drift
		var vap_core_r: float = float(w.vap_core_r)
		var shatter_r: float = float(w.shatter_r)
		var livery: String = w.livery
		# Match the optically dense luminous plasma core (`boundary <= 0.64` in
		# ejecta.gdshader, where `r = 1.48 * boundary <= 0.95`), guaranteeing NO
		# hull section or chunk ever vanishes in clear dark space outside the fireball!
		var fb_t := clampf(age / maxf(float(w.fb_dur), 0.1), 0.0, 1.0)
		var wave_r := float(w.fb_size) * (0.25 + 0.75 * sqrt(fb_t)) * 0.64 if reactor else vap_core_r
		var sh: Variant = w.ship
		if reactor and age >= float(w.delay) and is_instance_valid(sh) and sh is Ship:
			var ship := sh as Ship
			ship.sync_node_pose()
			pos = ship.global_transform * (w.origin_local as Vector3)
			drift = ship.velocity
			var vres := ship.vaporize_hull_sections(w.origin_local, vap_core_r, shatter_r, wave_r)
			var oblit_mask: int = int(vres.oblit_mask)
			if oblit_mask != 0:
				w["oblit_total"] = int(w.get("oblit_total", 0)) | oblit_mask
				var surv: int = int(vres.surviving)
				for vi in range(_vents.size() - 1, -1, -1):
					if _vents[vi].source == ship and (surv & (1 << _vents[vi].section)) == 0:
						_vents.remove_at(vi)
				for fi in range(_tear_fx.size() - 1, -1, -1):
					if _tear_fx[fi].source == ship and (surv & (1 << _tear_fx[fi].section)) == 0:
						_tear_fx.remove_at(fi)
				for ci_j in range(_pending_chunks.size() - 1, -1, -1):
					var cj := _pending_chunks[ci_j]
					if bool(cj.get("shatter", false)) or cj.has("heavy_body"):
						continue
					if cj.get("ship") == ship and (surv & (1 << int(cj.get("csec", -1)))) == 0:
						_retire_async_task(cj)
						_pending_chunks.remove_at(ci_j)
				for si_j in range(_pending_seams.size() - 1, -1, -1):
					var sj := _pending_seams[si_j]
					if sj.get("ship") == ship and (surv & (1 << int(sj.get("side", -1)))) == 0:
						_retire_async_task(sj)
						_pending_seams.remove_at(si_j)
				if surv == 0 and _scars.has(ship):
					_close_apertures(ship, _scars[ship])
					var rec: Dictionary = _scars[ship]
					var mmi: Node = rec.get("mmi")
					if mmi != null and is_instance_valid(mmi):
						mmi.queue_free()
					_scars.erase(ship)
				elif _scars.has(ship):
					_prune_scars_mask(ship, oblit_mask)
				# Launch real charred 3D hull chunks violently outward from shattered mid-zone
				# sections via high-priority async extraction (zero main-thread stall!).
				var shat_list: Array = vres.shatter_chunks
				var near_vap := _nearby(pos) or ship.is_hero_visible(7500.0)
				if not shat_list.is_empty() and ShipBuilder.fracture_enabled() and near_vap:
					var already := PackedInt32Array()
					var bseed: int = int(w.seed)
					ship.sync_node_pose()
					var spose := Transform3D(ship.sim_basis, ship.sim_pos)
					var prev_spose := Transform3D(ship.prev_basis, ship.prev_position)
					for sc_item: Dictionary in shat_list:
						var ci: int = int(sc_item.ci)
						var ch: Dictionary = sc_item.ch
						var out_w: Vector3 = sc_item.out_w
						var svel := drift + out_w * _vfx_rng.randf_range(75.0, 145.0)
						var somega := _random_direction() * _vfx_rng.randf_range(1.8, 5.2)
						if ShipBuilder.has_cached_chunk(ship.def, ci, already) or OS.has_feature("web"):
							var piece := ShipBuilder.extract_chunk_piece(ship.def, ci, already)
							if not piece.empty:
								var kin := HullFracture.chunk_kinematics(bseed, ci,
									(piece.com as Vector3), ch.normal, ch.normal, 0,
									spose, svel, Vector3.ZERO, out_w)
								kin.unzip_delay = 0.0
								var tc := _spawn_tear_chunk(ship, null, int(sc_item.csec), piece, kin, 0, ci, livery)
								if tc != null:
									tc.state = 1
									tc.birth_pin_owner = true
									tc.curr_pose = spose * Transform3D(Basis.IDENTITY, piece.com)
									tc.prev_pose = prev_spose * Transform3D(Basis.IDENTITY, piece.com)
									tc.root.global_transform = ShipFragment.owner_visual_pose(ship) * Transform3D(Basis.IDENTITY, piece.com)
									tc.velocity = svel
									tc.ang_vel = somega
						else:
							var async_s := ShipBuilder.start_async_chunk_extract(ship.def, ci, already, ship)
							_pending_chunks.append({
								"async": async_s, "shatter": true, "hole_open": true,
								"ship": ship, "owner_node": ship, "ci": ci, "ch": ch,
								"csec": int(sc_item.csec), "livery": livery, "break_seed": bseed,
								"shatter_pose": spose, "shatter_vel": svel, "shatter_omega": somega,
								"shatter_t": battle.time, "out_w": out_w,
							})
				if near_vap:
					for ci_p: Vector3 in vres.vap_centers:
						var out_d := (ci_p - pos)
						out_d = out_d.normalized() if out_d.length_squared() > 1e-4 else _random_direction()
						debris(ci_p, drift + out_d * 58.0, 12, clampf(ship.length * 0.014, 0.40, 1.5), livery, out_d)
						for k in 6:
							var sd := (out_d + _random_direction() * 0.85).normalized()
							_spawn_streak(ci_p, drift + sd * _vfx_rng.randf_range(130.0, 380.0),
								Vector3(1.0, 0.52, 0.14), 0.38, clampf(shatter_r * 0.07, 4.0, 18.0),
								0.00055, _vfx_rng.randf_range(0.42, 0.95), 4.4, 0.35, sd)
			var part_chunks: PackedInt32Array = vres.partial_chunks
			if not part_chunks.is_empty():
				ship.break_chunks(part_chunks, {}, {}, int(w.seed))
		if age >= float(w.delay):
			_vaporize_debris_in_sphere(pos, minf(vap_core_r, wave_r), minf(shatter_r, wave_r), reactor, drift)
		if not reactor or age >= max_age:
			if reactor and is_instance_valid(sh) and sh is Ship:
				(sh as Ship).apply_vaporize_recoil(w.origin_local, int(w.get("oblit_total", 0)))
			_vaporize_waves.remove_at(i)


## Disintegrates detached TearChunks and engulfed ShipFragments strictly inside
## the blinding plasma core (`vap_r`), while kicking outer-shell debris (`vap_r..shatter_r`)
## violently outward so scorched remnants fly out of the fireball instead of vanishing!
func _vaporize_debris_in_sphere(center: Vector3, vap_r: float, shatter_r: float,
		reactor: bool, base_vel: Vector3) -> void:
	if vap_r <= 0.0 and shatter_r <= 0.0:
		return
	var vap_r2 := vap_r * vap_r
	var shat_r2 := shatter_r * shatter_r
	var near := _nearby(center)
	for tc in _tear_chunks:
		if tc.age >= tc.life or not is_instance_valid(tc.root):
			continue
		var p := tc.curr_pose.origin
		var d2 := p.distance_squared_to(center)
		if d2 <= vap_r2 and tc.age > 0.08:
			tc.age = tc.life
			if near:
				var d := (p - center)
				d = d.normalized() if d.length_squared() > 1e-4 else _random_direction()
				debris(p, base_vel + d * 48.0, 3, clampf(tc.span * 0.16, 0.28, 0.85), tc.livery, d)
				_spawn_streak(p, base_vel + d * _vfx_rng.randf_range(110.0, 290.0),
					Vector3(1.0, 0.58, 0.18), 0.28, 5.5, 0.0005, 0.48, 4.2, 0.3, d)
		elif d2 <= shat_r2 and tc.state == 1 and tc.age > 0.08:
			var dist := sqrt(d2)
			var out_d := (p - center) / maxf(dist, 0.01)
			tc.velocity += out_d * (1.0 - dist / maxf(shatter_r, 1.0)) * 22.0
	var frag_changed := false
	for fi in range(fragments.size() - 1, -1, -1):
		var fr := fragments[fi]
		if not fr.alive or not is_instance_valid(fr):
			continue
		var d2 := fr.position.distance_squared_to(center)
		if d2 > shat_r2:
			continue
		var dist := sqrt(d2)
		var out_d := (fr.position - center) / maxf(dist, 0.01)
		if out_d.length_squared() < 1e-4:
			out_d = _random_direction()
		var vaporize_frag := (d2 <= vap_r2) and ((reactor and (fr.is_chunk or fr.mass_t < 20000.0 or dist < vap_r * 0.85))
			or (not reactor and fr.is_chunk and dist < vap_r * 0.85))
		if vaporize_frag:
			if near:
				var sc := clampf(fr.radius * 0.08, 0.35, 1.3)
				debris(fr.position, fr.velocity + out_d * 55.0, 8, sc, fr.livery, out_d)
				for k in 5:
					var sd := (out_d + _random_direction() * 0.75).normalized()
					_spawn_streak(fr.position, fr.velocity + sd * _vfx_rng.randf_range(120.0, 340.0),
						Vector3(1.0, 0.54, 0.15), 0.35, 7.0, 0.00055, 0.55, 4.5, 0.35, sd)
			fr.alive = false
			fr.queue_free()
			fragments.remove_at(fi)
			frag_changed = true
		elif reactor:
			if not Net.is_client():
				var push := (1.0 - dist / maxf(shatter_r, 1.0)) * 45.0 * maxf(fr.mass_t, 1.0)
				fr.impulse(out_d * push, fr.position - out_d * fr.radius * 0.35)
				if battle != null and battle.net_sync != null and fr.net_key.x > 0:
					battle.net_sync.server_on_frag_impulse(fr)
			if near:
				spark(fr.position - out_d * fr.radius * 0.4)
	if frag_changed:
		fragments_ver += 1


# Reuse the paired instance and material during salvos. Park only a
# bounded number of idle nodes. Active lifetimes and admission are unchanged.
func _take_burst(pool: Array[MeshInstance3D], mesh: Mesh, shader: Shader) -> MeshInstance3D:
	if not pool.is_empty():
		return pool.pop_back()
	var node := MeshInstance3D.new()
	var mat := ShaderMaterial.new()
	mat.shader = shader
	if shader == EJECTA_SHADER:
		mat.set_shader_parameter(&"plasma_noise", _plasma_noise)
	else:
		mat.set_shader_parameter(&"turbulence", NOISE.noise_map())
	node.material_override = mat
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func _cloud(pos: Vector3, size: float, color: Color, duration: float, drift: Vector3,
		axis := Vector3.ZERO, secondary := Vector3.ZERO, ion_time := -1.0) -> MeshInstance3D:
	var ball := _take_burst(_cloud_pool, _sphere, EJECTA_SHADER)
	var m := ball.material_override as ShaderMaterial
	m.set_shader_parameter(&"progress", 0.0)
	m.set_shader_parameter(&"jet_axis", axis)
	m.set_shader_parameter(&"secondary", secondary)
	m.set_shader_parameter(&"color", color)
	m.set_shader_parameter(&"ion_time", ion_time)
	m.set_shader_parameter(&"seed", _vfx_rng.randf())
	ball.transform = Transform3D(Basis.from_scale(Vector3.ONE * (size * 0.25)), pos)
	ball.reset_physics_interpolation()
	ball.show()
	# Let full fireballs glow and expand across their entire duration rather than
	# cutting off at 1.24 s; only tiny impact puffs cool early.
	var cool_rate := 1.0 if size >= 35.0 else maxf(1.0, duration / 1.24)
	_items.append([ball, 0.0, duration, "explosion", {"mat": m, "size": size,
		"drift": drift, "cool": cool_rate}])
	return ball


## Build a single shared burst. Each pocket of hot gas carries a spray of fine
## particles in the same direction. Scatter their velocities and cool at
## different rates so an expanding sphere never outlines the blast in vacuum.
func _burst_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 71945
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var profile := PackedVector2Array()
	var packet := PackedColorArray()
	var index := PackedInt32Array()
	for pocket in 72:
		var axis := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		# Most of the ejecta escapes through one of two openings. Fast
		# entrained grains keep the direction of their parent spray.
		var focus := rng.randf_range(0.61, 0.93)
		var primary := focus if pocket < 31 else 0.0
		var secondary := focus if pocket >= 31 and pocket < 51 else 0.0
		var reach := rng.randf_range(0.26, 0.92)
		var spread := rng.randf_range(0.014, 0.093)
		var heat := rng.randf_range(0.23, 1.0)
		var salt := rng.randf()
		for i in 10:
			var dust := i == 0 or (i == 1 and pocket % 3 == 0)
			var scatter := Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * spread
			var head := (axis + scatter).normalized() * reach * rng.randf_range(0.51, 1.18)
			# Only the slower gas has a physical tail. The shader gives
			# the metal flecks a short, constant exposure instead.
			var tail := head * rng.randf_range(0.18, 0.69) if dust else head
			var width := rng.randf_range(0.043, 0.165) if dust else rng.randf_range(0.00052, 0.0025)
			var power := heat * rng.randf_range(0.18, 1.0)
			var state := Color(primary, secondary, salt, rng.randf())
			var first := pos.size()
			for corner in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
				pos.append(tail if corner.y == 0.0 else head)
				uv.append(corner)
				profile.append(Vector2(width, power))
				packet.append(state)
			for j in [0, 1, 2, 0, 2, 3]:
				index.append(first + j)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = profile
	arrays[Mesh.ARRAY_COLOR] = packet
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3.ONE * -1.3, Vector3.ONE * 2.6)
	return mesh


## An expanding spray of ablated material carries the energy of the blast.
func _shockwave(pos: Vector3, r0: float, r1: float, col: Color, core_col: Color, duration: float,
		energy := 4.0, drift := Vector3.ZERO, outlet := Vector3.ZERO, secondary := Vector3.ZERO,
		priority := false) -> void:
	if _items.size() > MAX_ACTIVE + (64 if priority else 0):
		return
	var mi := _take_burst(_burst_pool, _shockwave_mesh, SHOCKWAVE_SHADER)
	var sm := mi.material_override as ShaderMaterial
	sm.set_shader_parameter(&"color", col)
	sm.set_shader_parameter(&"core_color", core_col)
	sm.set_shader_parameter(&"progress", 0.0)
	sm.set_shader_parameter(&"energy", energy)
	var phase := _vfx_rng.randf() * TAU
	sm.set_shader_parameter(&"seed", phase)
	var rot := Basis.from_euler(Vector3(phase * 1.9, phase, phase * 0.79))
	# Rotate the cloud of dispersed particles for each event, while
	# retaining the actual hull exits in world space.
	sm.set_shader_parameter(&"outlet", rot.transposed() * outlet if outlet != Vector3.ZERO else Vector3.BACK)
	sm.set_shader_parameter(&"secondary", rot.transposed() * secondary if secondary != Vector3.ZERO else Vector3(0.75, -0.30, -0.59))
	mi.transform = Transform3D(rot, pos)
	mi.scale = Vector3.ONE * r0
	mi.reset_physics_interpolation()
	mi.show()
	_items.append([mi, 0.0, duration, "shockwave", {"mat": sm, "r0": r0, "r1": r1, "drift": drift}])


## A blinding nuclear/plasma warhead detonation: hot white-blue core flash,
## expanding incandescent plasma fireball, shockwave ejecta, lens streaks & light wash.
func warhead(pos: Vector3, drift: Vector3) -> void:
	if battle != null:
		battle.play_sound("explosion_small", pos)
	var size := WARHEAD_SIZE
	_spawn_flash(pos, drift, size * 1.18, size * 1.18, CHERENKOV_CORE, 0.21, 4.3, 1.75, size * 0.18)
	_spawn_flash(pos, drift, size * 3.0, size * 3.0, WARHEAD_COLOR, 0.43, 1.2, 1.6, size * 0.22)
	_spawn_flash(pos, drift, size * 6.0, size * 0.029, WARHEAD_COLOR, 0.30, 1.9, 1.55, size * 0.18)
	_add_light(pos, CHERENKOV_CORE, 1100.0, 6100.0, 0.45, 2.0, null, Vector3.ZERO, drift)
	_shockwave(pos, size * 0.18, size * 3.6, WARHEAD_COLOR, CHERENKOV_CORE, 0.94, 3.0, drift)
	if _items.size() <= MAX_ACTIVE + 32:
		_cloud(pos, size * 0.83, Color(1.0, 0.65, 0.24), 1.15, drift, Vector3.ZERO, Vector3.ZERO, 0.27)
	for k in 18:
		var d := _gaussian_vector().normalized()
		var s_col := Vector3(0.62, 0.86, 1.0) if k < 8 else Vector3(1.0, 0.66, 0.24)
		_spawn_streak(pos, drift + d * _vfx_rng.randf_range(130.0, 380.0), s_col,
			0.34, 6.5 + 6.5 * absf(d.y), 0.00072, _vfx_rng.randf_range(0.38, 0.78), 4.6, 0.25, d)
	_vaporize_debris_in_sphere(pos, 18.0, 30.0, false, drift)


## Dispersing fuel after an interception retains the craft's velocity.
func torpedo_puff(pos: Vector3, drift: Vector3) -> void:
	if battle != null:
		battle.play_sound("explosion_small", pos, false, 1.22, -6.5)
	var lag := 1.0 / Engine.physics_ticks_per_second
	var at: float = battle.time - lag
	var p := pos - drift * lag
	_spawn_flash(p, drift, 26.0, 26.0, Color(0.26, 0.15, 0.08), 0.9, 4.0, 1.0, 0.0, at)
	_spawn_flash(p, drift, 9.0, 9.0, Color(0.25, 0.18, 0.12), 0.5, 4.0, 1.0, 0.0, at)


## Brief glow where a PDC round strikes a hull (3-6 m across, fading out on the GPU).
func spark(pos: Vector3) -> void:
	var size := _vfx_rng.randf_range(3.0, 6.0)
	_sparks.cycle(Transform3D(Basis.from_scale(Vector3(size, size, size)), pos), Color(battle.time, SPARK_LIFE, 0.0, 0.0))


func muzzle_flash(pos: Vector3, dir: Vector3, size: float, color: Color) -> void:
	var wp := pos + dir * size
	_spawn_flash(wp, Vector3.ZERO, size * 4.0, size * 4.0, color, 0.35, 4.0)
	_add_light(wp, color, size * 20.0, 6.0, 0.35, 1.0)


func _get_debris_pool(livery: String, shape: Scrap) -> Dictionary:
	var key := livery + str(shape)
	if _debris_pools.has(key):
		return _debris_pools[key]
	# Reserve a quarter of the original budget for equipment shed
	# at failed joints. Keep ordinary hit debris in the 2:1:1 ratio.
	var capacity := MAX_DEBRIS_PER_LIVERY / 12
	if shape <= Scrap.DUCT:
		capacity = MAX_DEBRIS_PER_LIVERY * 3 / (8 if shape == Scrap.PLATE else 16)
	# Small cable trays and torn plates also carry the uneven heat stain.
	# Like the large fittings, their tint is set once at release.
	var mm := ShipBuilder.pooled_multimesh(_debris_mesh(livery, shape), capacity, false, true)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Debris_" + key
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	mmi.visible = false
	add_child(mmi)
	var pos_arr := PackedVector3Array()
	var vel_arr := PackedVector3Array()
	var w_arr := PackedVector3Array()
	var scl_arr := PackedVector3Array()
	var age_arr := PackedFloat32Array()
	var dur_arr := PackedFloat32Array()
	var rot_arr: Array[Basis] = []
	var spin: Array[Basis] = []
	pos_arr.resize(capacity)
	vel_arr.resize(capacity)
	w_arr.resize(capacity)
	scl_arr.resize(capacity)
	age_arr.resize(capacity)
	dur_arr.resize(capacity)
	rot_arr.resize(capacity)
	spin.resize(capacity)
	var pool := {
		"mm": mm, "mmi": mmi, "count": 0, "next": 0,
		"pos": pos_arr, "vel": vel_arr, "rot": rot_arr, "spin": spin, "w": w_arr, "scl": scl_arr,
		"age": age_arr, "dur": dur_arr,
	}
	_debris_pools[key] = pool
	return pool


## The CPU pools advance at the end of the tick. A release at a pose
## they have not reached must not get an extra tick of drift.
func _pool_lead() -> float:
	return clampf(battle.fragment_time - _pool_time, 0.0, 1.0 / Engine.physics_ticks_per_second)


func _add_debris_piece(pool: Dictionary, p: Vector3, v: Vector3, rot: Basis, w: Vector3, scl: Vector3, dur: float) -> void:
	var idx: int
	var cnt: int = pool.count
	var capacity: int = pool.pos.size()
	if cnt < capacity:
		idx = cnt
		pool.count = cnt + 1
	else:
		idx = int(pool.next) % capacity
		pool.next = idx + 1
	var current := p - v * _pool_lead()
	pool.pos[idx] = current
	pool.vel[idx] = v
	pool.rot[idx] = rot
	pool.w[idx] = w
	pool.spin[idx] = _spin_step(w, _debris_dt)
	pool.scl[idx] = scl
	pool.age[idx] = 0.0
	pool.dur[idx] = dur
	var mm: MultiMesh = pool.mm
	mm.visible_instance_count = pool.count
	# Reused slots must not interpolate from unrelated wreckage. If this
	# tick has already run, seed the previous point on the new trajectory.
	var pose := Transform3D(rot.scaled_local(scl), current)
	var stepped := _pool_tick == Engine.get_physics_frames()
	mm.set_instance_transform(idx, pose.translated(-v / Engine.physics_ticks_per_second) if stepped else pose)
	mm.set_instance_color(idx, _scorch(pool.dur[idx]))
	mm.reset_instance_physics_interpolation(idx)
	if stepped:
		mm.set_instance_transform(idx, pose)
	var mmi: MultiMeshInstance3D = pool.mmi
	if not mmi.visible:
		mmi.visible = true


# Use the existing random lifetime to vary scorching without changing
# the RNG stream. Alpha holds the original stock and finish id.
static func _scorch(lifetime: float) -> Color:
	var soot := sin(lifetime * 14.76)
	return Color(0.97, 0.98, 1.0).lerp(Color(0.44, 0.38, 0.33), soot * soot)


func _gaussian_vector() -> Vector3:
	return Vector3(_vfx_rng.randfn(), _vfx_rng.randfn(), _vfx_rng.randfn())


func _random_direction() -> Vector3:
	var y := _vfx_rng.randf_range(-1.0, 1.0)
	var theta := _vfx_rng.randf_range(0.0, TAU)
	var r := sqrt(maxf(0.0, 1.0 - y * y))
	return Vector3(r * cos(theta), y, r * sin(theta))


func _shed(ship: Ship, local: Vector3, normal: Vector3, count: int, size: float) -> void:
	ship.sync_node_pose()
	var offset := ship.global_basis * local
	var drift := ship.velocity + ship.ang_vel.cross(offset)
	debris(ship.global_position + offset, drift, count, size, ship.def.livery, ship.global_basis * normal)


func debris(pos: Vector3, base_vel: Vector3, count: int, size: float, livery: String, outward := Vector3.ZERO) -> void:
	if size <= 0.0:
		return
	if battle != null and battle.ships.size() >= 600 and battle.camera != null:
		if pos.distance_squared_to(battle.camera.global_position) > 42250000.0:
			return
	outward = outward.normalized()
	for i in count:
		var roll := _vfx_rng.randf()
		var shape := Scrap.PLATE if roll < 0.5 else (Scrap.FRAME if roll < 0.75 else Scrap.DUCT)
		var pool := _get_debris_pool(livery, shape)
		# More splinters than large pieces. A similar impulse gives a
		# small splinter a faster tumble and a longer outward trajectory.
		var fraction := _vfx_rng.randf()
		var s := size * (0.32 + 1.28 * fraction * fraction)
		var scl := Vector3(_vfx_rng.randf_range(0.5, 1.55), _vfx_rng.randf_range(0.48, 1.14),
				_vfx_rng.randf_range(0.7, 1.6)) * s
		var offset := _random_direction()
		var axis := _random_direction()
		var direction := (outward + offset * 0.78).normalized()
		var v := base_vel + direction * _vfx_rng.randf_range(10.0, 26.0) / sqrt(s / size)
		var normal := outward if outward != Vector3.ZERO else direction
		var rot := Basis(normal, _vfx_rng.randf_range(0.0, TAU)) * Basis(Quaternion(Vector3.UP, normal))
		var w := axis * _vfx_rng.randf_range(1.4, 5.5) / sqrt(maxf(0.26, s))
		# Separate the visible outline from the impulse and tumble.
		# Narrow flakes split off the ends of panels, while a few long
		# sections of web and cable tray survive almost intact.
		var strip := sin(roll * 69.7)
		var width := 0.37 + 0.83 * fraction
		scl.x *= width * (0.89 + 0.44 * strip)
		scl.y *= width * (0.73 - 0.34 * strip)
		scl.z *= 0.43 + 0.79 * fraction + 0.25 * absf(strip)
		_add_debris_piece(pool, pos, v, rot, w, scl, _vfx_rng.randf_range(8.0, 20.0))


## Match the flash and scars to the internal blast. Real sections only
## separate later, when ShipStructure.flush() resolves failed joints.
func ship_loss(ship: Ship, kind: String, origin: Vector3, reach: float) -> void:
	if reach <= 0.0:
		return
	var world := ship.global_transform * origin
	var reactor := kind == "reactor"
	var color := Color(1.0, 0.95, 0.85) if reactor else Color(1.0, 0.7, 0.4)
	# Reuse the four scar traces. The shortest paths out of the hull
	# set the two main plumes, with no extra hull queries or RNG draws.
	var walls := []
	var outlet := Vector3.ZERO
	var secondary := Vector3.ZERO
	var nearest := INF
	var second := INF
	var primary_face := Vector3.ZERO
	var secondary_face := Vector3.ZERO
	for axis: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN]:
		var outside := origin + axis * reach
		var wall := _mesh_hit(ship, outside, origin)
		if wall.is_empty():
			continue
		walls.append(wall)
		var direction := ship.global_basis * (axis + (wall[1] as Vector3) * 0.56).normalized()
		var distance := origin.distance_squared_to(wall[0])
		if distance < nearest:
			second = nearest
			secondary = outlet
			secondary_face = primary_face
			nearest = distance
			outlet = direction
			primary_face = wall[0]
		elif distance < second:
			second = distance
			secondary = direction
			secondary_face = wall[0]
	# Light starts at the two closest openings and advances with the
	# escaping material. A shallow depth range lets the hull mask the
	# far side. Leave scar iteration order and fragment motion intact.
	if nearest < INF:
		_spawn_flash(ship.global_transform * primary_face, ship.velocity + outlet * reach * 0.87,
			reach * 2.6, reach * 2.6, Color(1.0, 0.96, 0.88), 0.36, 4.5, 1.9, reach * 0.16)
	if second < INF:
		_spawn_flash(ship.global_transform * secondary_face, ship.velocity + secondary * reach * 0.58,
			reach * 2.0, reach * 2.0, color, 0.28, 3.6, 1.65, reach * 0.12)
	# Keep a visible minimum for small escorts. Large ships still scale
	# with their compartment and hull, independent of camera distance.
	var fb_size := maxf(80.0, maxf(reach * 4.0, ship.length * 0.52))
	if reactor:
		if ship.length < 100.0:
			fb_size = maxf(88.0, maxf(reach * 4.8, ship.length * 1.75))
		else:
			fb_size = maxf(125.0, maxf(reach * 6.0, ship.length * 0.96))
	if outlet.is_zero_approx():
		outlet = ship.global_basis.y
	if secondary.is_zero_approx():
		secondary = -outlet
	explosion(world, fb_size, Color(1.0, 0.52, 0.14), true, 3.8 if reactor else 3.0,
		ship.velocity, outlet, secondary, reactor)
	if not reactor:
		_chain_reaction(world, fb_size, ship.velocity, outlet, secondary, ship.global_basis.z, false)
	for k in (24 if reactor else 32):
		var sd := _random_direction()
		var sc := Vector3(0.48, 0.77, 1.0) if reactor and k < 12 else Vector3(1.0, 0.47, 0.11)
		_spawn_streak(world, ship.velocity + sd * fb_size * _vfx_rng.randf_range(1.3, 4.0), sc,
			0.48, clampf(fb_size * 0.10, 6.0, 30.0), 0.00062, _vfx_rng.randf_range(0.65, 1.48), 5.0, 0.51, sd)
	# Schedule sweeping wavefront vaporization strictly tied to the visible
	# expanding plasma fireball radius:
	# - Inner blinding core (`vap_core_r`): completely vaporized into plasma & slag.
	# - Mid fiery shell (`vap_core_r .. shatter_r`): shattered into real spinning
	#   charred 3D hull plates blasting outward so small remnants survive!
	# - Beyond `shatter_r`: outer hull sections survive and tumble away.
	var fb_dur := 3.8 if reactor else 3.0
	var vap_core_r: float
	var shatter_r: float
	if reactor:
		if ship.length < 100.0:
			vap_core_r = minf(fb_size * 0.34, ship.length * 0.65)
			shatter_r = fb_size * 0.48
		else:
			vap_core_r = minf(fb_size * 0.30, ship.length * 0.35)
			shatter_r = minf(fb_size * 0.48, ship.length * 0.48)
	else:
		vap_core_r = maxf(reach * 0.75, 28.0)
		shatter_r = maxf(reach * 1.15, 44.0)
	_vaporize_waves.append({
		"age": 0.0,
		"delay": 0.06 if reactor else 0.14,
		"max_age": 1.55 if reactor else 0.16,
		"fb_size": fb_size,
		"fb_dur": fb_dur,
		"ship": ship,
		"origin_local": origin,
		"pos": world,
		"drift": ship.velocity,
		"vap_core_r": vap_core_r,
		"shatter_r": shatter_r,
		"reactor": reactor,
		"livery": ship.def.livery,
		"seed": hash([ship.ship_name, int(battle.time * 60.0)]) & 0xFFFF,
	})
	# Prefetch the torn surviving hull mask(s) right on ignition frame 0 while
	# the blinding plasma flash obscures the hull, so the furnished torn interior
	# is already cached before the wavefront exposes surviving sections!
	if reactor and ship.structure != null and ShipBuilder.fracture_enabled():
		var pre_sec_boxes: Array = ship.structure.layout.sec_boxes
		var cur_m := ship.structure.attached
		var pre_masks: Array = []
		for probe_age: float in [0.12, 0.45, 1.55]:
			var pf_t := clampf(probe_age / maxf(fb_dur, 0.1), 0.0, 1.0)
			var pr_w := fb_size * (0.25 + 0.75 * sqrt(pf_t)) * 0.64
			var pr_lim := minf(shatter_r, pr_w)
			var ob_m := 0
			for si in pre_sec_boxes.size():
				if (cur_m & (1 << si)) != 0 and Ship._aabb_far_dist(pre_sec_boxes[si], origin) <= pr_lim:
					ob_m |= 1 << si
			var sm := cur_m & ~ob_m
			if sm != 0 and sm != cur_m and sm not in pre_masks:
				pre_masks.append(sm)
		if not pre_masks.is_empty():
			var gg := ShipBuilder.get_geometry(ship.def)
			for pm: int in pre_masks:
				ShipBuilder._start_fracture(ship.def, gg, pm, ship)
	var damage_size := clampf(reach * 0.6, 2.0, 25.0)
	for wall: Array in walls:
		var point: Vector3 = wall[0]
		var normal: Vector3 = wall[1]
		var size := minf(damage_size, origin.distance_to(point) * 1.15)
		# An enclosed failure has no path to eject scrap into space.
		_shed(ship, point, normal, 6, clampf(size * 0.15, 0.18, 3.0))
		# Pressure from inside rolls the lip outward. The secondary
		# strikes strip coating downrange along each traced facet.
		hull_scar(ship, point, normal, size * 1.29, -0.8)
		for i in 6:
			var scatter := Vector3(_vfx_rng.randf_range(-0.38, 0.38), _vfx_rng.randf_range(-0.38, 0.38),
				_vfx_rng.randf_range(-0.78, 0.78)) * size
			var facet := _mesh_hit(ship, point + scatter + normal * size, point + scatter - normal * size)
			if not facet.is_empty():
				hull_scar(ship, facet[0], facet[1], size * _vfx_rng.randf_range(0.52, 1.14),
					-0.27 if i < 2 else 0.0, AABB(), scatter)


static func _spin_step(w: Vector3, dt: float) -> Basis:
	var speed := w.length_squared()
	if speed <= 1e-8:
		return Basis.IDENTITY
	var magnitude := sqrt(speed)
	return Basis(w / magnitude, magnitude * dt)


func _step_debris(dt: float) -> void:
	# Ballistic fragments keep their angular velocity. Cache the exact
	# per-tick rotation until a change in the simulation time step.
	var refresh := dt != _debris_dt
	_debris_dt = dt
	for k in _debris_pools:
		var pool: Dictionary = _debris_pools[k]
		var cnt: int = pool.count
		if cnt == 0:
			continue
		var mm: MultiMesh = pool.mm
		var pos_arr: PackedVector3Array = pool.pos
		var vel_arr: PackedVector3Array = pool.vel
		var rot_arr: Array[Basis] = pool.rot
		var w_arr: PackedVector3Array = pool.w
		var spin: Array[Basis] = pool.spin
		if refresh:
			for j in cnt:
				spin[j] = _spin_step(w_arr[j], dt)
		var scl_arr: PackedVector3Array = pool.scl
		var age_arr: PackedFloat32Array = pool.age
		var dur_arr: PackedFloat32Array = pool.dur
		var i := 0
		while i < cnt:
			var a := age_arr[i] + dt
			if a >= dur_arr[i]:
				cnt -= 1
				if i < cnt:
					pos_arr[i] = pos_arr[cnt]
					vel_arr[i] = vel_arr[cnt]
					rot_arr[i] = rot_arr[cnt]
					w_arr[i] = w_arr[cnt]
					spin[i] = spin[cnt]
					scl_arr[i] = scl_arr[cnt]
					age_arr[i] = age_arr[cnt]
					dur_arr[i] = dur_arr[cnt]
					mm.set_instance_color(i, _scorch(dur_arr[i]))
					mm.set_instance_transform(i, Transform3D(rot_arr[i].scaled_local(scl_arr[i]), pos_arr[i]))
					mm.reset_instance_physics_interpolation(i)
				continue
			age_arr[i] = a
			var p := pos_arr[i] + vel_arr[i] * dt
			pos_arr[i] = p
			var r := spin[i] * rot_arr[i]
			if ((_pool_tick + i) & 15) == 0:
				r = r.orthonormalized()
			rot_arr[i] = r
			mm.set_instance_transform(i, Transform3D(r.scaled_local(scl_arr[i]), p))
			i += 1
		if cnt == pool.count:
			continue
		pool.count = cnt
		mm.visible_instance_count = cnt
		if cnt == 0:
			(pool.mmi as MultiMeshInstance3D).visible = false


func _step_vents(dt: float, cp: Vector3, draw: bool) -> void:
	if _vapor_left > 0.0:
		_vapor_left -= dt
		if _vapor_left <= 0.0:
			_vapor.clear_cycle()
	var vn := _vents.size()
	for i in range(vn - 1, -1, -1):
		var v := _vents[i]
		v.remaining -= dt
		v.elapsed += dt
		if not is_instance_valid(v.source) or v.remaining <= 0.0:
			vn -= 1
			if i < vn:
				_vents[i] = _vents[vn]
			_vents.resize(vn)
			continue
		var node := v.source
		if node is Ship:
			var crew := (node as Ship).crew_sys
			if crew != null:
				v.pressure = crew.section_pressure[v.section] if crew.section_breaches[v.section] > 0 else 0.0
		else:
			# Torn-off cabins have no simulated air supply. Bleed away
			# their residual mist quickly, without touching crew state.
			v.pressure *= exp(-dt * 0.92)
		if v.pressure < 0.025:
			vn -= 1
			if i < vn:
				_vents[i] = _vents[vn]
			_vents.resize(vn)
			continue
		if not draw or not node.visible or not node.is_visible_in_tree():
			continue
		v.mist_cd -= dt
		v.ice_cd -= dt
		if v.mist_cd > 0.0 and v.ice_cd > 0.0:
			continue
		if node is Ship:
			if (node as Ship).sim_pos.distance_squared_to(cp) > v.range_sq:
				continue
			(node as Ship).sync_node_pose()
		elif node.global_position.distance_squared_to(cp) > v.range_sq:
			continue
		var point := node.global_transform * v.point
		var normal := node.global_basis * v.normal
		var drift := Vector3.ZERO
		if node is Ship:
			var ship := node as Ship
			drift = ship.velocity + ship.ang_vel.cross(point - ship.global_position)
		elif node.get_parent() is ShipFragment:
			var piece := node.get_parent() as ShipFragment
			drift = piece.velocity + piece.ang_vel.cross(point - piece.global_position)
		var flow := sqrt(v.pressure) * minf(1.0, v.remaining)
		if v.mist_cd <= 0.0:
			var interval := VAPOR_LIFE / VAPOR_COUNT
			var late := minf(-v.mist_cd, interval)
			# Seed each packet at the sub-tick release point. A fast
			# ship can travel many times its length in a puff's lifetime.
			var seed := _mist_rng.randf()
			var offset := Vector3(_mist_rng.randfn(), _mist_rng.randfn(), _mist_rng.randfn())
			# Keep adjacent releases overlapping near the opening. The
			# shader expands the mist as the packets fan out downstream.
			# The first released gas travels fastest. A narrower stream
			# persists at lower pressure and feeds the expanding front.
			var surge := exp(-v.elapsed * 4.1)
			# Neighbouring packets share the flow at the opening. Retain
			# the deflection in the rotating source's frame until release.
			v.deflection = v.deflection * 0.77 + offset * 0.64
			v.stream_speed = lerpf(v.stream_speed, seed, 0.42)
			var lateral := node.global_basis * v.deflection.slide(v.normal).limit_length(2.2)
			var axis := normal + lateral * (0.032 + 0.038 * surge)
			var jet := axis * (v.size * lerpf(18.2, 12.9, v.stream_speed) * (0.86 + 0.14 * flow + 0.38 * surge))
			var size := v.size * _mist_rng.randf_range(0.84, 1.14)
			var xf := Transform3D(Basis(drift + jet, jet, Vector3.BACK * size), point - drift * late)
			_vapor.cycle(xf, Color(battle.time - late, VAPOR_LIFE, flow, seed))
			_vapor_left = VAPOR_LIFE + dt
			v.mist_cd = interval - late
		if v.ice_cd <= 0.0:
			v.ice_cd = _vfx_rng.randf_range(0.08, 0.18) / maxf(0.2, flow)
			var scatter := Vector3(_vfx_rng.randfn(0, 0.13), _vfx_rng.randfn(0, 0.13), _vfx_rng.randfn(0, 0.13))
			var vel := drift + (normal + scatter) * (v.size * _vfx_rng.randf_range(8.1, 14.7))
			var size := clampf(v.size * _vfx_rng.randf_range(0.029, 0.073), 0.05, 0.45) * flow
			_glitter.cycle(Transform3D(Basis(Vector3.RIGHT * size, vel, Vector3.BACK), point),
				Color(battle.time, _vfx_rng.randf_range(0.24, 0.61), 0.0, 0.0))


## Trace the casing once per hull configuration. The closest
## faces carry the strongest leaks. These stay attached to the actual
## skin and share the noise field without consuming any effect RNG.
func _reactor_leaks(ship: Ship, center: Vector3, radius: float, mat: ShaderMaterial, root: Node3D) -> void:
	var faces := []
	var reach := maxf(ship.length * 0.5, radius * 4.0)
	for axis: Vector3 in [Vector3.UP, Vector3.LEFT, Vector3.DOWN, Vector3.RIGHT]:
		var hit := _mesh_hit(ship, center + axis*reach, center)
		if not hit.is_empty() and ship.structure.has_section(ship.structure.section_at(hit[0])):
			faces.append([center.distance_squared_to(hit[0]), hit[0], hit[1]])
	faces.sort_custom(func(a, b): return a[0] < b[0])
	for i in mini(3, faces.size()):
		var point: Vector3 = faces[i][1]
		var normal: Vector3 = faces[i][2]
		var dir := (normal + center.direction_to(point)).normalized()
		var up := Vector3.BACK if absf(dir.z) < 0.9 else Vector3.UP
		var leak := MeshInstance3D.new()
		leak.mesh = _sphere
		leak.material_override = mat
		leak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		leak.transform = Transform3D(Basis.looking_at(-dir,up).scaled(Vector3.ONE * radius * (1.38 - 0.31*i)), point)
		root.add_child(leak)


func register_reactor_breach(ship: Ship) -> void:
	if ship != null and not _breach_ships.has(ship):
		_breach_ships.append(ship)


## Multi-stage visual buildup during reactor containment failure (pulsing
## Cherenkov blue-white glow & plasma ejecta leaking from engineering).
func _step_reactor_breaches(dt: float) -> void:
	if battle == null or (_breach_ships.is_empty() and _breach_fx.is_empty()):
		return
	var any_active := false
	for bi in range(_breach_ships.size() - 1, -1, -1):
		var ship: Ship = _breach_ships[bi]
		if not is_instance_valid(ship) or not ship.alive or ship.breach_timer <= 0.0 or ship.breach_kind != "reactor":
			_breach_ships.remove_at(bi)
			continue
		any_active = true
		var st: Dictionary = _breach_fx.get(ship, {})
		var rc: Vector3 = ship.mod["reactor"].aabb.get_center() if ship.mod.has("reactor") else Vector3(0.0, 0.0, ship.length * 0.2)
		var rr: float = maxf(ship.mod["reactor"].aabb.size.length() * 0.5, ship.length * 0.08) if ship.mod.has("reactor") else ship.length * 0.1
		if st.is_empty():
			var mat := ShaderMaterial.new()
			mat.shader = preload("res://shaders/reactor_leak.gdshader")
			mat.set_shader_parameter(&"turbulence", NOISE.noise_map())
			var glow := Node3D.new()
			ship.add_child(glow)
			st = {"max_t": maxf(ship.breach_timer, 0.5), "cd": 0.05, "glow": glow, "hull": null, "mat": mat, "rc": rc, "rr": rr, "light_e": 0.0}
			_breach_fx[ship] = st
		# A separation can leave the visual hull unavailable for a tick.
		var hull_tag := [ship.hull_tri, ship._hull_tri_ver]
		if st.hull != hull_tag:
			for leak in st.glow.get_children():
				leak.hide()
				leak.queue_free()
			st.hull = hull_tag
			if ship.has_hull_tri() and ship.structure.has_section(ship.structure.layout.core):
				_reactor_leaks(ship, rc, rr, st.mat, st.glow)
		var prog := clampf(1.0 - ship.breach_timer / float(st.max_t), 0.0, 1.0)
		var pulse_hz := lerpf(4.0, 18.0, prog)
		var pulse := 0.55 + 0.45 * sin(battle.time * pulse_hz * TAU)
		var mat: ShaderMaterial = st.mat
		mat.set_shader_parameter(&"progress", prog)
		mat.set_shader_parameter(&"age", prog * float(st.max_t))
		mat.set_shader_parameter(&"surge", pulse)
		st.light_e = (1.5 + 14.0 * prog * prog) * (0.6 + 0.5 * pulse)
		st.cd -= dt
		if st.cd <= 0.0:
			st.cd = lerpf(0.24, 0.04, prog)
			ship.sync_node_pose()
			var w_rc := ship.global_transform * rc
			var n_sparks := 1 + int(prog * 4.0)
			for k in n_sparks:
				var d := _gaussian_vector().normalized()
				_spawn_streak(w_rc + d * rr * 0.6, ship.velocity + d * _vfx_rng.randf_range(40.0, 160.0 * (0.5 + prog)),
					Vector3(0.42, 0.82, 1.0), clampf(rr * 0.08, 0.35, 1.6), clampf(rr * 0.8, 5.0, 20.0),
					0.0009, _vfx_rng.randf_range(0.22, 0.5), 4.5 + prog * 3.0, 0.15, d)
	if not _breach_fx.is_empty():
		_dead_keys.clear()
		for s in _breach_fx:
			var ship: Ship = s
			if not any_active or not is_instance_valid(ship) or not ship.alive or ship.breach_timer <= 0.0 or ship.breach_kind != "reactor":
				_dead_keys.append(s)
		for s in _dead_keys:
			var st: Dictionary = _breach_fx[s]
			if is_instance_valid(st.glow):
				st.glow.queue_free()
			_breach_fx.erase(s)


## Updates transient light requests and assigns the top MAX_FX_LIGHTS nearest/brightest
## lights to the fixed OmniLight3D pool.
func _step_lights(dt: float, cp: Vector3, draw: bool) -> void:
	_light_scored.clear()
	var i := 0
	var n := _light_reqs.size()
	while i < n:
		var req: Array = _light_reqs[i]
		req[6] += dt
		var t: float = req[6] / req[7]
		# A recycled fragment can vanish before its hot edge cools.
		# Validate it before assigning to the typed attachment.
		if t >= 1.0 or (typeof(req[1]) == TYPE_OBJECT and not is_instance_valid(req[1])):
			n -= 1
			_light_reqs[i] = _light_reqs[n]
			_light_reqs.resize(n)
			continue
		if draw:
			var attach: Node3D = req[1]
			var wp: Vector3 = attach.global_transform * (req[2] as Vector3) if attach != null else (req[0] as Vector3) + (req[9] as Vector3) * float(req[6])
			var lr: float = req[4]
			var max_d := lr + 4000.0
			var d2 := wp.distance_squared_to(cp)
			if d2 <= max_d * max_d:
				var rem := 1.0 - t
				var fp: float = req[8]
				var fade := rem * rem if fp > 1.5 else rem
				var dist_fade := 1.0 - smoothstep(max_d * 0.70, max_d, sqrt(d2))
				var e: float = float(req[5]) * fade * dist_fade
				if e > 0.05:
					var score := e / maxf(d2 * 1e-6, 0.01)
					_light_scored.append([score, wp, req[3], lr, e, req])
		i += 1
	if draw and not _breach_fx.is_empty():
		for s in _breach_fx:
			var ship: Ship = s
			if not is_instance_valid(ship) or not ship.alive:
				continue
			var st: Dictionary = _breach_fx[s]
			var e: float = st.light_e
			if e <= 0.05:
				continue
			var wp := ship.global_transform * (st.rc as Vector3)
			var lr := ship.length * 2.2
			var max_d := lr + 4000.0
			var d2 := wp.distance_squared_to(cp)
			if d2 <= max_d * max_d:
				var dist_fade := 1.0 - smoothstep(max_d * 0.70, max_d, sqrt(d2))
				var ef := e * dist_fade
				if ef > 0.05:
					_light_scored.append([ef / maxf(d2 * 1e-6, 0.01), wp, CHERENKOV_CORE, lr, ef, null])
	var active := _light_scored.size()
	if active > _fx_light_cap:
		_light_scored.sort_custom(func(a, b): return a[0] > b[0])
		active = _fx_light_cap
	for k in _fx_light_cap:
		var l: OmniLight3D = _light_pool[k]
		if k < active:
			var c: Array = _light_scored[k]
			l.position = c[1]
			l.light_color = c[2]
			l.omni_range = c[3]
			var en: float = c[4]
			l.light_energy = en
			var show_l := en > 0.02
			if l.visible != show_l:
				l.visible = show_l
		elif l.visible:
			l.visible = false


## Lamps are pooled, so interpolating the light nodes themselves would
## draw a streak when the scoring order changes. Follow the source instead.
func _align_lights() -> void:
	var lag := (1.0 - Engine.get_physics_interpolation_fraction()) / Engine.physics_ticks_per_second
	for k in mini(_light_scored.size(), _fx_light_cap):
		var scored: Array = _light_scored[k]
		if scored[5] == null:
			continue
		var req: Array = scored[5]
		if is_instance_valid(req[1]):
			_light_pool[k].position = req[1].get_global_transform_interpolated() * (req[2] as Vector3)
		else:
			_light_pool[k].position = (scored[1] as Vector3) - (req[9] as Vector3) * lag


## Camera-facing ribbons for railgun shots, arcs, PDC barrel heat & reactor breaches.
func _draw_trails(dt: float, cam: Camera3D, cp: Vector3, draw: bool) -> void:
	if _vertices > 0:
		_trail_mesh.clear_surfaces()
		_vertices = 0
		_indices = 0
	if draw:
		_planes = cam.get_frustum()
	_cam_fwd = -cam.global_basis.z if draw else Vector3.FORWARD
	# Light left along the path. The wake widens and cools in place.
	if not _rail_trails.is_empty():
		_dead_keys.clear()
		for id in _rail_trails:
			var tr: Array = _rail_trails[id]
			tr[2] += dt
			var is_mag: bool = tr.size() > 4 and bool(tr[4])
			var life := RAIL_LINE_LIFE * (2.6 if is_mag else 1.0)
			var t: float = tr[2] / life
			if t >= 1.0:
				_dead_keys.append(id)
				continue
			if not draw or tr[0].distance_squared_to(tr[1]) < 1.0:
				continue
			# The beam geometry is built at the end of a physics step. Its
			# bright head is rendered at battle_now, between the last two
			# steps. Give the shader the time the head passed each edge.
			# A completed trail ends exactly at the recorded contact.
			var flight := Vector3.ZERO
			if not tr[3]:
				flight = Vector3(0.0, tr[2], battle.time - tr[2])
			if is_mag:
				var wake := Color(0.42, 0.32, 1.0, 1.0 - t)
				_ribbon(tr[0], tr[1], cp, lerpf(0.006, 0.017, t), lerpf(20.0, 54.0, t), wake, wake, 0, 0.0, flight)
			else:
				var c := Color(RAIL_LINE, 0.8 * (1.0 - t) * (1.0 - t))
				_ribbon(tr[0], tr[1], cp, lerpf(0.0007, 0.0025, t), lerpf(0.4, 1.6, t), c, c, 0, -1.0, flight)
		for id in _dead_keys:
			_rail_trails.erase(id)
	_draw_rail_guns(dt, cp, draw)
	_draw_hit_arcs(dt, cp, draw)
	_draw_pdc_heat(dt, cp, draw)
	_draw_breach_arcs(cp, draw)
	if _vertices > 0:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _strip_pos.slice(0, _vertices)
		arrays[Mesh.ARRAY_TEX_UV] = _strip_uv.slice(0, _vertices)
		arrays[Mesh.ARRAY_TEX_UV2] = _strip_clock.slice(0, _vertices)
		arrays[Mesh.ARRAY_COLOR] = _strip_color.slice(0, _vertices)
		arrays[Mesh.ARRAY_INDEX] = _strip_indices.slice(0, _indices)
		_trail_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## Trail vertices use world coordinates. During a physics
## tick get_global_transform_interpolated() still returns the current
## transform. Sample the same translation the hull will display.
static func _ribbon_offset(hull: Ship) -> Vector3:
	if not hull.is_physics_interpolated_and_enabled():
		return Vector3.ZERO
	return (hull.prev_position - hull.position) * (1.0 - Engine.get_physics_interpolation_fraction())


# Leave a guard band for camera motion between the physics and render
# transforms. A straddling ribbon must draw even if both ends are offscreen.
func _offscreen(a: Vector3, b: Vector3, pad: float) -> bool:
	for plane in _planes:
		if plane.distance_to(a) > pad and plane.distance_to(b) > pad:
			return true
	return false


## Barrel flashes along the live barrel (a gun keeps moving with its ship),
## arcs crawling along charged rails and lightning over just-fired mounts.
func _draw_rail_guns(dt: float, cp: Vector3, draw: bool) -> void:
	var i := 0
	var n := _rail_flashes.size()
	while i < n:
		var fl: Array = _rail_flashes[i]
		fl[1] += dt
		var rg: Railgun = fl[0]
		var t: float = fl[1] / RAIL_FLASH_TIME
		if t >= 1.0 or not is_instance_valid(rg.ship) or not rg.ship.alive:
			n -= 1
			_rail_flashes[i] = _rail_flashes[n]
			_rail_flashes.resize(n)
			continue
		i += 1
		if not draw:
			continue
		rg.ship.sync_node_pose()
		var mp := rg.muzzle_world() + _ribbon_offset(rg.ship)
		var blen := rg.barrel_length()
		if _cam_fwd.dot(mp - cp) < -blen * 2.0:
			continue
		var back := mp - rg.world_dir() * blen
		# White-hot for the first 2/3, then cooling to violet.
		var hot := clampf(1.5 - t * 1.5, 0.0, 1.0)
		var fade := 1.0 - t
		var core := RAIL_VIOLET.lerp(Color.WHITE, hot)
		var lift := (cp - mp).normalized() * blen * 0.08   # in front of the barrel mesh
		_ribbon(back + lift, mp + lift, cp, 0.001, blen * 0.1, Color(RAIL_VIOLET, fade * 0.7), Color(RAIL_VIOLET, fade * 0.7))
		_ribbon(back + lift, mp + lift, cp, 0.0004, blen * 0.035, Color(core, fade), Color(core, fade))
	if _arc_guns.is_empty():
		return
	var now: float = battle.time
	_dead_keys.clear()
	for g in _arc_guns:
		var rg: Railgun = g
		var until: Vector2 = _arc_guns[g]
		var charged := now < until.x and rg.charge >= RAIL_ARC_CHARGE
		if (not charged and now >= until.y) or not rg.operational():
			_dead_keys.append(g)
			continue
		if not draw:
			continue
		var blen := rg.barrel_length()
		var max_ship_r := blen * RAIL_ARC_RANGE + rg.ship.radius
		if rg.ship.sim_pos.distance_squared_to(cp) > max_ship_r * max_ship_r:
			continue
		rg.ship.sync_node_pose()
		var mp := rg.muzzle_world() + _ribbon_offset(rg.ship)
		if mp.distance_squared_to(cp) > blen * blen * RAIL_ARC_RANGE * RAIL_ARC_RANGE:
			continue
		if _cam_fwd.dot(mp - cp) < -blen * 2.0:
			continue
		var dir := rg.world_dir()
		var w := blen * 0.012
		# Arcs run along the rails, lifted toward the camera so the barrel
		# mesh doesn't hide them.
		var base := mp + (cp - mp).normalized() * blen * 0.08
		# Charged filaments use deterministic phases. Cull only these
		# here so after-flash arcs still consume exactly the same RNG.
		if charged and not _offscreen(base, base - dir * blen, 0.16 * blen + 0.05 * mp.distance_to(cp)):
			# Keep each luminous thread alive for several frames. Its
			# envelope dies away before the next one appears elsewhere.
			var fill := (rg.charge - RAIL_ARC_CHARGE) / (1.0 - RAIL_ARC_CHARGE)
			var phase := now * 6.9 + (hash(rg.ship.ship_name) & 255) * 0.139
			for k in 2:
				var clock := phase + 0.58 * k
				var age := fposmod(clock, 1.0)
				var pulse := smoothstep(0.0, 0.13, age) * (1.0 - smoothstep(0.23, 0.82, age))
				pulse *= 0.31 + 0.45 * fill if k == 0 else 0.38 * fill
				if pulse < 0.03:
					continue
				var pattern := floorf(clock) * 4.615 + 7.71 * k
				var s0 := 0.59 + 0.25 * sin(pattern) - 0.12 * age
				var s1 := maxf(0.02, s0 - 0.14 - 0.09 * sin(0.31 * pattern) - 0.055 * age)
				_arc_colored(base - dir * blen * s0, base - dir * blen * s1, cp, blen * 0.009,
					w, Color(0.74, 0.92, 1.0, pulse), Color(0.24, 0.48, 0.95, pulse), pattern + age)
		if now < until.y:
			# Lightning tendrils off the mount, reaching up to its size again.
			for k in 3:
				var out := (dir * _vfx_rng.randf_range(-0.2, 0.6) + _gaussian_vector().normalized()).normalized()
				_arc(base - dir * blen * _vfx_rng.randf() * 0.5, base + out * blen * _vfx_rng.randf_range(0.3, 1.0), cp, blen * 0.04, w)
	for g in _dead_keys:
		_arc_guns.erase(g)


## Brief violet/cyan electrical arcs leaping across railgun penetration breaches.
func _draw_hit_arcs(dt: float, cp: Vector3, draw: bool) -> void:
	if _hit_arcs.is_empty():
		return
	var i := 0
	var n := _hit_arcs.size()
	while i < n:
		var ha: Array = _hit_arcs[i]
		ha[3] += dt
		var ship: Ship = ha[0]
		if ha[3] >= ha[4] or not is_instance_valid(ship) or not ship.alive:
			n -= 1
			_hit_arcs[i] = _hit_arcs[n]
			_hit_arcs.resize(n)
			continue
		i += 1
		if not draw:
			continue
		var max_d := clampf(ship.length * 40.0, 2000.0, 12000.0)
		var ship_r := max_d + ship.radius
		if ship.sim_pos.distance_squared_to(cp) > ship_r * ship_r:
			continue
		ship.sync_node_pose()
		var xf := ship.global_transform.translated(_ribbon_offset(ship))
		var w_entry := xf * (ha[1] as Vector3)
		var w_exit := xf * (ha[2] as Vector3)
		if w_entry.distance_squared_to(cp) > max_d * max_d:
			continue
		var fade := 1.0 - float(ha[3]) / float(ha[4])
		# Short discharges stay within the torn aperture and its rim.
		var span := clampf(ship.length * 0.03, 2.0, 9.0) * 0.27
		var w := clampf(ship.length * 0.0008, 0.025, 0.18) * fade
		w *= lerpf(0.13, 1.0, smoothstep(30.0, 420.0, minf(cp.distance_to(w_entry),cp.distance_to(w_exit))))
		for p: Vector3 in [w_entry, w_exit]:
			var out := _gaussian_vector().normalized() * span * _vfx_rng.randf_range(0.5, 1.2)
			var c_glow := Color(RAIL_ARC_GLOW.lerp(RAIL_HIT_GLOW, _vfx_rng.randf() * 0.65), 0.75 * fade)
			var c_core := Color(RAIL_ARC_CORE, 0.85 * fade)
			_arc_colored(p, p + out, cp, span * 0.18, w, c_core, c_glow)


## Subtle incandescent barrel heat glow & firing shimmer on hot PDC turrets.
func _draw_pdc_heat(dt: float, cp: Vector3, draw: bool) -> void:
	if battle == null:
		return
	# Only track PDC heat on ships near enough for barrel glow to be visible
	# (skips ~98% of 1,200 PDCs in 50v50 battles).
	if draw:
		var use_near := RenderLod._lod_inited_bid == battle.get_instance_id()
		if use_near:
			var ships_arr: Array[Ship] = battle.ships
			for si in RenderLod.near_node_ships:
				var ship: Ship = ships_arr[si]
				if not ship.alive or not ship.lod_near:
					continue
				var scan_r := PDC_HEAT_RANGE + ship.radius + 250.0
				if ship.sim_pos.distance_squared_to(cp) > scan_r * scan_r:
					continue
				for p in ship.pdcs:
					if p.firing:
						_pdc_heat[p] = minf(1.0, float(_pdc_heat.get(p, 0.0)) + dt * 0.45)
		else:
			for s in battle.ships:
				var ship: Ship = s
				if not ship.alive:
					continue
				var scan_r := PDC_HEAT_RANGE + ship.radius + 250.0
				if ship.sim_pos.distance_squared_to(cp) > scan_r * scan_r:
					continue
				for p in ship.pdcs:
					if p.firing:
						_pdc_heat[p] = minf(1.0, float(_pdc_heat.get(p, 0.0)) + dt * 0.45)
	if _pdc_heat.is_empty():
		return
	var r2 := PDC_HEAT_RANGE * PDC_HEAT_RANGE
	_dead_keys.clear()
	for k in _pdc_heat:
		var p: PDC = k
		if not is_instance_valid(p.ship) or not p.ship.alive or p.module.detached or not p.module.functional():
			_dead_keys.append(k)
			continue
		var heat: float = _pdc_heat[k]
		if not p.firing:
			heat -= dt * 0.20
			if heat <= 0.0:
				_dead_keys.append(k)
				continue
			_pdc_heat[k] = heat
		if not draw or heat < 0.08:
			continue
		var mp := p._rig.muzzle_world() + _ribbon_offset(p.ship)
		if mp.distance_squared_to(cp) > r2:
			continue
		var bdir := (p.ship.global_basis * p.aim_local).normalized()
		var blen := p._rig.barrel_length()
		var tip := mp + (cp - mp).normalized() * 0.12
		var base := tip - bdir * (blen * 0.65)
		var flick := _vfx_rng.randf_range(0.85, 1.25) if p.firing else 1.0
		var col := Color(1.0, lerpf(0.24, 0.62, heat), lerpf(0.04, 0.18, heat), clampf(heat * 0.72 * flick, 0.0, 0.9))
		var tip_col := Color(1.0, lerpf(0.45, 0.85, heat), lerpf(0.10, 0.36, heat), clampf(heat * 0.92 * flick, 0.0, 1.0))
		_ribbon(base, tip, cp, 0.0005, blen * 0.055 * (0.6 + 0.5 * heat), col, tip_col)
	for k in _dead_keys:
		_pdc_heat.erase(k)


## Cherenkov blue-white electrical arcs leaking from reactors losing containment.
func _draw_breach_arcs(cp: Vector3, draw: bool) -> void:
	if not draw or _breach_fx.is_empty():
		return
	for s in _breach_fx:
		var ship: Ship = s
		if not is_instance_valid(ship) or not ship.alive or ship.breach_timer <= 0.0:
			continue
		var st: Dictionary = _breach_fx[s]
		var prog := clampf(1.0 - ship.breach_timer / float(st.max_t), 0.0, 1.0)
		var w_rc := ship.global_transform * (st.rc as Vector3) + _ribbon_offset(ship)
		var max_d := clampf(ship.length * 60.0, 4000.0, 24000.0)
		if w_rc.distance_squared_to(cp) > max_d * max_d:
			continue
		var rr: float = st.rr
		var n_arcs := 1 + int(prog * 5.0)
		var w := clampf(rr * 0.045, 0.25, 2.2) * (0.6 + 0.7 * prog)
		for k in n_arcs:
			var d0 := _gaussian_vector().normalized()
			var d1 := (d0 + _gaussian_vector() * 0.85).normalized()
			var a := w_rc + d0 * rr * _vfx_rng.randf_range(0.4, 1.1)
			var b := w_rc + d1 * rr * _vfx_rng.randf_range(1.0, 1.6 + prog * 1.4)
			var c_glow := Color(CHERENKOV_GLOW, 0.55 + 0.4 * prog)
			var c_core := Color(CHERENKOV_CORE, 0.7 + 0.3 * prog)
			_arc_colored(a, b, cp, rr * (0.14 + 0.16 * prog), w, c_core, c_glow)


## One jagged electrical arc from `a` to `b`, re-drawn at random every frame
## so it flickers: a thin near-white core (`w` wide up close) in a violet glow.
func _arc(a: Vector3, b: Vector3, cp: Vector3, jag: float, w: float) -> void:
	_arc_colored(a, b, cp, jag, w, Color(RAIL_ARC_CORE, 0.7), Color(RAIL_ARC_GLOW, 0.7))


func _arc_colored(a: Vector3, b: Vector3, cp: Vector3, jag: float, w: float, core_c: Color, glow_c: Color, phase := INF) -> void:
	if _cam_fwd.dot(a - cp) < 0.0 and _cam_fwd.dot(b - cp) < 0.0:
		return
	var seg := b - a
	var side := seg.cross(a - cp)
	if side.length_squared() < 1e-8:
		return
	side = side.normalized()
	var up := side.cross(seg).normalized()
	var steps := 5 if a.distance_squared_to(cp) > 2250000.0 else 10
	var inv_steps := 1.0 / float(steps)
	# Two triangles per span. The shader resolves the filament inside
	# the wider scattered light, including at subpixel widths.
	var radius := minf(maxf(w * 2.7, a.distance_to(cp) * 0.0018), seg.length() * 0.15)
	var color := core_c.lerp(glow_c, 0.54)
	var prev := a
	_strip_edge(a, a, -2.0, color)
	var jitter := Vector3.ZERO
	for k in range(1, steps + 1):
		var f := float(k) * inv_steps
		var p := a + seg * f
		var profile := minf(1.0, minf(f, 1.0 - f) * 4.0)
		if k < steps:
			var kick: Vector3
			if is_finite(phase):
				kick = side * (sin(phase + k * 2.83) + 0.62 * sin(phase * 3.4 + k * 1.69))
				kick += up * (0.46 * sin(phase + k * 0.71))
			else:
				kick = side * _vfx_rng.randfn(0, 1) + up * _vfx_rng.randfn(0, 0.5)
			jitter = jitter * 0.42 + kick * 0.72
			p += jitter * jag * profile
		var local_side := (p - prev).cross(p - cp).normalized()
		if local_side.dot(side) < 0.0:
			local_side = -local_side
		var reach := side.lerp(local_side, 0.75).normalized() * radius * profile * (1.0 - f * 0.36)
		_strip_edge(p - reach, p + reach, -2.0 - f, color)
		_strip_quad()
		prev = p


## A nonnegative offset tracks metres from the beginning of the broad wake.
## Preserve that coordinate across splits so the frayed edges cannot slide.
func _ribbon(a: Vector3, b: Vector3, cp: Vector3, width_per_m: float, min_w: float,
		ca: Color, cb: Color, depth := 0, offset := -1.0, flight := Vector3.ZERO) -> void:
	if depth == 0:
		if _cam_fwd.dot(a - cp) < 0.0 and _cam_fwd.dot(b - cp) < 0.0:
			return
		var far_end := sqrt(maxf(a.distance_squared_to(cp), b.distance_squared_to(cp)))
		if _offscreen(a, b, maxf(min_w, far_end * width_per_m) + 0.05 * far_end):
			return
	var seg := b - a
	var seg_len_sq := seg.length_squared()
	if seg_len_sq < 1e-6:
		return
	# Width is set per endpoint from camera distance, so a long segment passing
	# near the camera would inherit the far end's width. Split until each piece
	# is short relative to its distance from the camera.
	if depth < 6:
		var u := clampf((cp - a).dot(seg) / seg_len_sq, 0.0, 1.0)
		var near_sq := cp.distance_squared_to(a + seg * u)
		if seg_len_sq > maxf(near_sq, 625.0) * 1.21:
			var m := (a + b) * 0.5
			var cm := ca.lerp(cb, 0.5)
			var mid_time := (flight.x + flight.y) * 0.5
			_ribbon(a, m, cp, width_per_m, min_w, ca, cm, depth + 1, offset, Vector3(flight.x, mid_time, flight.z))
			var mid_offset := offset + 0.5 * sqrt(seg_len_sq) if offset >= 0.0 else offset
			_ribbon(m, b, cp, width_per_m, min_w, cm, cb, depth + 1, mid_offset, Vector3(mid_time, flight.y, flight.z))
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
	var end := offset + sqrt(seg_len_sq) if offset >= 0.0 else offset
	# Keep the launch clock separate from the short travel time to each
	# edge. Even late in a battle it then rounds exactly as the head does.
	if flight.y > 0.0:
		_strip_edge(a0, a1, offset, ca, Vector2(flight.x, flight.z))
		_strip_edge(b0, b1, end, cb, Vector2(flight.y, flight.z))
	else:
		_strip_edge(a0, a1, offset, ca)
		_strip_edge(b0, b1, end, cb)
	_strip_quad()


# A connected arc shares both vertices of each interior cross section.
# Reuse the staging buffers between frames and submit one indexed surface.
func _strip_edge(left: Vector3, right: Vector3, along: float, color: Color, clock := Vector2(-1.0, 0.0)) -> void:
	if _vertices >= _strip_pos.size():
		var size := maxi(256, 2 * _vertices)
		_strip_pos.resize(size)
		_strip_uv.resize(size)
		_strip_clock.resize(size)
		_strip_color.resize(size)
		_strip_indices.resize(size * 3)
	_strip_pos[_vertices] = left
	_strip_uv[_vertices] = Vector2(-1.0, along)
	_strip_clock[_vertices] = clock
	_strip_color[_vertices] = color
	_strip_pos[_vertices + 1] = right
	_strip_uv[_vertices + 1] = Vector2(1.0, along)
	_strip_clock[_vertices + 1] = clock
	_strip_color[_vertices + 1] = color
	_vertices += 2


func _strip_quad() -> void:
	var base := _vertices - 4
	_strip_indices[_indices] = base
	_strip_indices[_indices + 1] = base + 1
	_strip_indices[_indices + 2] = base + 3
	_strip_indices[_indices + 3] = base
	_strip_indices[_indices + 4] = base + 3
	_strip_indices[_indices + 5] = base + 2
	_indices += 6


# Build these once per livery. Use only hull finishes, so the cladding,
# accent paint and exposed braces merge into a single MultiMesh surface.
static func _scrap_bar(scrap: Dictionary, key: String, a: Vector3, b: Vector3, w: float, h: float) -> void:
	var dir := a.direction_to(b)
	var rot := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.96 else Vector3.RIGHT)
	ShipBuilder._emit_box(scrap, key, Transform3D(rot, (a + b) * 0.5), Vector3(w, h, a.distance_to(b)), true)


static func _scrap_shroud(scrap: Dictionary) -> void:
	# The stiffener folds inward while one finger of skin peels the
	# other way. Leave the split open all the way to the torn return.
	ShipBuilder._emit_loft(scrap, {"sections": [[-0.79,0.12,0.042,0.31,-0.46], [-0.48,0.61,0.083,0.09,-0.28],
		[-0.33,1.12,0.11,0.05,-0.04], [0.13,0.97,0.092,0.01,0.0], [0.23,0.61,0.09,-0.04,-0.18],
		[0.52,0.41,0.075,-0.15,-0.23], [0.66,0.16,0.047,-0.37,-0.35]],
		"xf": Transform3D.IDENTITY, "chamfer": 0.34, "round": 0, "mat": "hull"})
	ShipBuilder._emit_loft(scrap, {"sections": [[0.1,0.31,0.092,0.01,0.29], [0.32,0.29,0.074,0.08,0.36],
		[0.53,0.23,0.061,0.25,0.29], [0.62,0.092,0.04,0.47,0.19]],
		"xf": Transform3D.IDENTITY, "chamfer": 0.0, "round": 0, "mat": "hull3"})
	_scrap_bar(scrap, "accent", Vector3(-0.32,0.135,-0.47), Vector3(-0.25,0.076,-0.04), 0.15, 0.031)
	_scrap_bar(scrap, "hull3", Vector3(-0.26,0.047,-0.38), Vector3(-0.57,0.16,-0.56), 0.048, 0.051)
	_scrap_bar(scrap, "hull2", Vector3(-0.54,0.035,-0.38), Vector3(-0.48,0.016,0.13), 0.074, 0.036)
	_scrap_bar(scrap, "hull3", Vector3(-0.48,0.022,0.13), Vector3(-0.55,-0.21,0.55), 0.047, 0.026)
	_scrap_bar(scrap, "hull2", Vector3(0.33,-0.13,0.48), Vector3(0.14,-0.35,0.65), 0.027, 0.038)
	_scrap_bar(scrap, "hull", Vector3(0.14,-0.35,0.65), Vector3(0.22,-0.37,0.81), 0.024, 0.029)
	for side: float in [-1.0, 1.0]:
		_scrap_bar(scrap, "hull2", Vector3(side * 0.35, 0.01, -0.37), Vector3(side * 0.32, -0.13, 0.53), 0.079, 0.13)
	_scrap_bar(scrap, "hull", Vector3(-0.41,-0.10,-0.26), Vector3(0.53,-0.12,-0.2), 0.13, 0.09)
	_scrap_bar(scrap, "hull3", Vector3(0.35,0.01,-0.37), Vector3(0.57,-0.23,-0.72), 0.071, 0.11)
	_scrap_bar(scrap, "hull2", Vector3(-0.34,-0.13,0.24), Vector3(0.23,-0.17,0.26), 0.085, 0.064)
	_scrap_bar(scrap, "hull", Vector3(0.22,-0.17,0.26), Vector3(0.35,-0.26,0.32), 0.052, 0.046)
	_scrap_bar(scrap, "hull2", Vector3(0.23,0.09,-0.42), Vector3(0.31,0.07,0.23), 0.072, 0.035)


static func _scrap_vessel(scrap: Dictionary) -> void:
	# Pressure bottle, still in one saddle. A crushed takeoff sits
	# off axis and one of the two supply lines has snapped short.
	ShipBuilder._emit_loft(scrap, {"sections": [[-0.63,0.23,0.23,0,0], [-0.58,0.39,0.39,0,0],
		[-0.51,0.51,0.51,0,0], [-0.38,0.58,0.58,0,0], [0.39,0.58,0.58,0,0], [0.53,0.45,0.51,0.02,0.02],
		[0.61,0.25,0.23,0.04,0.09], [0.63,0.19,0.14,0.05,0.11]],
		"xf": Transform3D.IDENTITY, "chamfer": 0.0, "round": 12, "smooth_sweep": true, "mat": "hull3"})
	for z: float in [-0.31, 0.26]:
		ShipBuilder._emit_loft(scrap, {"sections": [[z-0.055,0.63,0.63,0,0], [z+0.055,0.63,0.63,0,0]],
			"xf": Transform3D.IDENTITY, "chamfer": 0.0, "round": 12, "mat": "accent"})
	ShipBuilder._emit_loft(scrap, {"sections": [[-0.69,0.21,0.21,0,0], [-0.66,0.29,0.29,0,0],
		[-0.59,0.29,0.29,0,0]], "xf": Transform3D.IDENTITY, "chamfer": 0.0, "round": 8, "mat": "hull2"})
	_scrap_bar(scrap, "hull2", Vector3(-0.22,0.21,-0.38), Vector3(-0.22,0.21,0.32), 0.085, 0.095)
	_scrap_bar(scrap, "hull", Vector3(-0.22,0.21,0.32), Vector3(-0.33,0.29,0.45), 0.047, 0.049)
	_scrap_bar(scrap, "hull3", Vector3(-0.24,0.25,0.22), Vector3(-0.34,0.25,0.3), 0.068, 0.082)
	_scrap_bar(scrap, "hull2", Vector3(-0.42,-0.25,-0.31), Vector3(0.47,-0.25,-0.31), 0.14, 0.14)
	_scrap_bar(scrap, "hull", Vector3(0.12,0.05,0.56), Vector3(0.24,0.11,0.82), 0.12, 0.115)
	_scrap_bar(scrap, "accent", Vector3(-0.04,0.0,-0.57), Vector3(-0.16,-0.14,-0.77), 0.059, 0.067)
	_scrap_bar(scrap, "hull2", Vector3(0.07,0.0,0.61), Vector3(0.23,0.09,0.68), 0.095, 0.14)


static func _scrap_truss(scrap: Dictionary) -> void:
	# Box truss with one chord buckled and a wiring tray torn free.
	var a := Vector3(-0.26,0.03,-0.8)
	var b := Vector3(-0.26,0.03,0.79)
	var c := Vector3(0.27,-0.04,-0.61)
	var d := Vector3(0.27,-0.04,0.38)
	var pivot := a.lerp(b, 0.51)
	_scrap_bar(scrap, "hull3", a, b, 0.12, 0.17)
	_scrap_bar(scrap, "hull3", c, d, 0.11, 0.18)
	_scrap_bar(scrap, "hull", d, Vector3(0.52,-0.23,0.61), 0.115, 0.18)
	for tip: Vector3 in [c, d]:
		_scrap_bar(scrap, "hull3", tip, pivot, 0.076, 0.079)
		_scrap_bar(scrap, "hull", tip, Vector3(a.x, a.y, tip.z), 0.071, 0.14)
	_scrap_bar(scrap, "accent", a + Vector3.UP * 0.13, pivot + Vector3.UP * 0.12, 0.17, 0.083)
	_scrap_bar(scrap, "accent", pivot + Vector3.UP * 0.12, Vector3(-0.44,0.29,0.46), 0.12, 0.061)
	_scrap_bar(scrap, "hull2", c - Vector3.UP * 0.1, d - Vector3.UP * 0.1, 0.19, 0.043)
	_scrap_bar(scrap, "hull", b, b + Vector3(-0.13,-0.15,0.15), 0.083, 0.07)
	_scrap_bar(scrap, "hull3", pivot + Vector3.UP * 0.14, pivot + Vector3(0.17,0.13,0.36), 0.054, 0.034)


func _debris_mesh(livery: String, shape: Scrap) -> Mesh:
	var scrap := {}
	match shape:
		Scrap.SHROUD:
			_scrap_shroud(scrap)
		Scrap.VESSEL:
			_scrap_vessel(scrap)
		Scrap.TRUSS:
			_scrap_truss(scrap)
		Scrap.FRAME:
			# The upper flange has parted from the web and curled out.
			_scrap_bar(scrap, "hull2", Vector3(0,0,-0.68), Vector3(0,0,0.56), 0.046, 0.28)
			_scrap_bar(scrap, "hull3", Vector3(0,-0.14,-0.79), Vector3(0,-0.14,0.65), 0.31, 0.042)
			_scrap_bar(scrap, "hull", Vector3(0,0.14,-0.61), Vector3(0,0.14,0.37), 0.27, 0.043)
			_scrap_bar(scrap, "hull3", Vector3(0,0.14,0.35), Vector3(0.08,0.28,0.76), 0.24, 0.037)
		Scrap.DUCT:
			# Open cable tray with a bent sidewall and one surviving clamp.
			_scrap_bar(scrap, "hull2", Vector3(0,-0.07,-0.64), Vector3(0,-0.07,0.34), 0.35, 0.041)
			_scrap_bar(scrap, "hull", Vector3(-0.16,0,-0.62), Vector3(-0.16,0,0.39), 0.04, 0.17)
			_scrap_bar(scrap, "hull3", Vector3(0.16,0,-0.64), Vector3(0.16,0,0.09), 0.04, 0.17)
			_scrap_bar(scrap, "hull3", Vector3(0.16,0,0.08), Vector3(0.27,-0.08,0.34), 0.04, 0.15)
			_scrap_bar(scrap, "hull", Vector3(-0.18,0.07,-0.17), Vector3(0.18,0.07,-0.17), 0.11, 0.043)
			_scrap_bar(scrap, "accent", Vector3(-0.06,0,-0.59), Vector3(-0.05,0.02,0.55), 0.073, 0.088)
			_scrap_bar(scrap, "hull2", Vector3(0.053,0,-0.57), Vector3(0.073,0,0.34), 0.088, 0.09)
			_scrap_bar(scrap, "hull3", Vector3(0.073,0,0.32), Vector3(0.12,0.17,0.78), 0.044, 0.048)
		Scrap.PLATE:
			ShipBuilder._emit_loft(scrap, {"sections": [[-0.54, 0.56, 0.16, 0.14, 0.12],
				[-0.23, 0.93, 0.23, -0.12, 0.0], [0.3, 0.86, 0.14, -0.04, -0.06],
				[0.48, 0.38, 0.09, 0.28, -0.26]], "xf": Transform3D.IDENTITY,
				"chamfer": 0.45, "round": 0, "mat": "hull2"}, true)
			_scrap_bar(scrap, "hull3", Vector3(0.18,-0.12,-0.49), Vector3(0.18,-0.20,0.43), 0.073, 0.29)
			_scrap_bar(scrap, "hull", Vector3(-0.16,-0.11,-0.42), Vector3(-0.27,-0.18,0.31), 0.072, 0.27)
			_scrap_bar(scrap, "hull3", Vector3(-0.25,-0.28,0.10), Vector3(0.21,-0.29,0.10), 0.09, 0.08)
	var bm := ArrayMesh.new()
	var merged := {}
	for key: String in scrap:
		ShipBuilder._merge_chunk(merged, livery, key, [PackedVector3Array(scrap[key][0]), PackedVector3Array(scrap[key][1])])
	ShipBuilder._set_surfaces(bm, livery, merged)
	return bm


## Moves the torn-off pieces; before rounds and torpedoes are swept against
## them this tick (Battle._physics_process).
func step_fragments(dt: float) -> void:
	# Snapshot TearChunk previous poses BEFORE WreckCollisions or new async chunk spawns,
	# so render-frame interpolation smoothly spans the entire physics tick (no sawtooth).
	for tc in _tear_chunks:
		tc.prev_pose = tc.curr_pose
	# Attach ready unpinned chunk visuals inside _physics_process BEFORE f.step(dt)
	# advances fragment transforms, so newly added meshes interpolate from prev -> curr
	# on their very first rendered frame with zero reveal-frame jump.
	if not _pending_chunks.is_empty():
		_drain_pending_chunks(false, true)
	var rebuild := _wreck_version != fragments_ver or _wreck_lo.size() != fragments.size()
	if rebuild:
		_wreck_version = fragments_ver
		_wreck_cells.clear()
		_wreck_lo.resize(fragments.size())
		_wreck_hi.resize(fragments.size())
	for i in fragments.size():
		var f := fragments[i]
		f.step(dt)
		if f.hull_boxes.is_empty():
			continue
		var r := Vector3.ONE * (f.radius + WRECK_PAD)
		var lo := Vector3i(((f.position - r) / WRECK_CELL).floor())
		var hi := Vector3i(((f.position + r) / WRECK_CELL).floor())
		if not rebuild:
			if _wreck_lo[i] == lo and _wreck_hi[i] == hi:
				continue
			_remove_wreck(f, _wreck_lo[i], _wreck_hi[i])
		_wreck_lo[i] = lo
		_wreck_hi[i] = hi
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				for z in range(lo.z, hi.z + 1):
					var c := Vector3i(x, y, z)
					if not _wreck_cells.has(c):
						var l: Array[ShipFragment] = [f]
						_wreck_cells[c] = l
						continue
					# Preserve the sweep order when a piece crosses a cell edge.
					var occupants: Array[ShipFragment] = _wreck_cells[c]
					var slot := occupants.size()
					if not rebuild:
						while slot > 0 and fragments.find(occupants[slot - 1]) > i:
							slot -= 1
					occupants.insert(slot, f)


func _remove_wreck(f: ShipFragment, lo: Vector3i, hi: Vector3i) -> void:
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var c := Vector3i(x, y, z)
				var occupants: Array[ShipFragment] = _wreck_cells[c]
				occupants.erase(f)
				if occupants.is_empty():
					_wreck_cells.erase(c)


## Wreckage that may lie within WRECK_PAD of world point `p`.
func wreck_near(p: Vector3) -> Array[ShipFragment]:
	return _wreck_cells.get(Vector3i((p / WRECK_CELL).floor()), _NO_WRECK)


func step(dt: float) -> void:
	var pt := Prof.begin()
	var cam := get_viewport().get_camera_3d()
	var draw := cam != null
	var cp := cam.global_position if draw else Vector3.ZERO
	if not adrift.is_empty():
		for c: CrewMember in adrift.keys():
			var body: CrewDrift = adrift[c]
			body.step(dt, cp)
			if body.age >= 120.0:
				body.queue_free()
				adrift.erase(c)
	_pool_time = battle.time
	_pool_tick = Engine.get_physics_frames()
	_step_debris(dt)
	_step_tear_chunks(dt, cp, draw)
	_step_vents(dt, cp, draw)
	_step_tear_fx(dt, cp, draw)
	_step_reactor_breaches(dt)
	if not _cookoffs.is_empty():
		_step_cookoffs(dt)
	if not _vaporize_waves.is_empty():
		_step_vaporize_waves(dt)
	_step_lights(dt, cp, draw)
	_step_scars(dt)
	pt = Prof.end(&"fx.scars", pt)
	_draw_trails(dt, cam, cp, draw)
	Prof.end(&"fx.trails", pt)
	var i := 0
	var n := _items.size()
	while i < n:
		var it: Array = _items[i]
		var node: Node3D = it[0]
		it[1] += dt
		var t: float = it[1] / it[2]
		if not is_instance_valid(node):
			n -= 1
			_items[i] = _items[n]
			_items.resize(n)
			continue
		if t >= 1.0:
			var idle := _cloud_pool if it[3] == "explosion" else _burst_pool
			if idle.size() < 48:
				node.hide()
				idle.append(node as MeshInstance3D)
			else:
				node.queue_free()
			n -= 1
			_items[i] = _items[n]
			_items.resize(n)
			continue
		var data: Dictionary = it[4]
		match it[3]:
			"explosion":
				var cooling := t * float(data.cool)
				if cooling < 1.0:
					var r := float(data.size) * (0.25 + 0.75 * sqrt(t))
					var p := node.position + (data.drift as Vector3) * dt
					node.transform = Transform3D(Basis.from_scale(Vector3.ONE * r), p)
					var m: ShaderMaterial = data.mat
					m.set_shader_parameter(&"progress", cooling)
				elif node.visible:
					node.visible = false
			"shockwave":
				var r := lerpf(float(data.r0), float(data.r1), t)
				node.scale = Vector3.ONE * r
				node.position += (data.drift as Vector3) * dt
				var sm: ShaderMaterial = data.mat
				sm.set_shader_parameter(&"progress", t)
		i += 1
