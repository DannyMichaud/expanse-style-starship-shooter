class_name Effects
extends Node3D
## Lightweight transient visual effects: explosions, flashes, sparks,
## muzzle flashes and tumbling debris. All animated from step().

const MAX_ACTIVE := 400

var _items: Array = []   # [node, age, duration, kind, data]
var _sphere: SphereMesh
var _debris_meshes: Dictionary = {}


func _ready() -> void:
	_sphere = SphereMesh.new()
	_sphere.radius = 1.0
	_sphere.height = 2.0
	_sphere.radial_segments = 16
	_sphere.rings = 8


func explosion(pos: Vector3, size: float, color: Color, light := true, duration := 1.2) -> void:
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


func spark(pos: Vector3) -> void:
	if _items.size() > MAX_ACTIVE:
		return
	var s := Sprite3D.new()
	s.texture = ShipBuilder.glow_texture()
	s.material_override = ShipBuilder.glow_sprite_material(Color(1.0, 0.7, 0.4), 3.0)
	s.pixel_size = randf_range(3.0, 6.0) / 128.0
	s.position = pos
	add_child(s)
	_items.append([s, 0.0, 0.25, "fade", {"mat": s.material_override, "color": Color(1.0, 0.7, 0.4)}])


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


func _debris_mesh(faction: String) -> Mesh:
	if _debris_meshes.has(faction):
		return _debris_meshes[faction]
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	bm.material = ShipBuilder.material(faction, "hull2")
	_debris_meshes[faction] = bm
	return bm


func step(dt: float) -> void:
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
