class_name ShipFragment
extends Node3D
## A piece torn off a ship (Ship.break_away): its hull sections and the guns,
## scars and vents that were on them, tumbling away as wreckage. It keeps the
## hit boxes of its sections, so rounds and torpedoes strike it like a hull
## (ProjectileManager, Torpedo), ships run into it (WreckCollisions) and its
## momentum takes the blow.
## The node sits at the piece's centre so it tumbles about that; `body`
## holds the piece in the ship space it came from.

var velocity := Vector3.ZERO
var ang_vel := Vector3.ZERO
var body := Node3D.new()
var alive := true                   # false once dropped from the field (Effects.break_off)
var livery := ""
var parent: Ship = null             # torn from this ship; it ignores the piece until they part
var mass_t := 1.0
var hull_boxes: Array[AABB] = []    # in this node's space
var hull_bounds := AABB()
var _armor_mesh: TriangleMesh
var _hull_origin := Vector3.ZERO
var radius := 0.0
var prev_position := Vector3.ZERO   # at the start of the last step()
var inertia := 1.0                  # t*m^2, as a uniform sphere of `radius`
var _flare_at := -1.0
var _flare_origin := Vector3.ZERO
var _flare_size := 0.0


func _init() -> void:
	add_child(body)


## Sets the piece's hit boxes (`boxes` in the space of the ship it came from,
## whose `com` this node sits on) and its mass.
func set_hull(boxes: Array[AABB], com: Vector3, p_mass_t: float, armor_mesh: TriangleMesh) -> void:
	_armor_mesh = armor_mesh
	_hull_origin = com
	hull_boxes.clear()
	for b in boxes:
		hull_boxes.append(AABB(b.position - com, b.size))
	hull_bounds = hull_boxes[0] if not hull_boxes.is_empty() else AABB()
	radius = 0.0
	for b in hull_boxes:
		hull_bounds = hull_bounds.merge(b)
		for i in 8:
			radius = maxf(radius, b.get_endpoint(i).length())
	mass_t = maxf(p_mass_t, 1.0)
	inertia = 0.4 * mass_t * maxf(radius, 1.0) * maxf(radius, 1.0)
	prev_position = position


## Use the battle clock on both peers. A late event must not restart the
## countdown, and a discarded piece leaves no independent timer behind.
func carry_flare(cue: Dictionary) -> void:
	var fx := get_parent() as Effects
	if not alive or fx == null or cue.at <= fx.battle.time:
		return
	_flare_at = cue.at
	_flare_origin = cue.origin
	_flare_size = cue.size


func step(dt: float) -> void:
	prev_position = position
	position += velocity * dt
	if ang_vel.length_squared() > 1e-12:
		basis = (Basis(ang_vel.normalized(), ang_vel.length() * dt) * basis).orthonormalized()
	if _flare_at >= 0.0:
		var fx := get_parent() as Effects
		if not alive or is_queued_for_deletion() or fx == null:
			_flare_at = -1.0
		elif fx.battle.time >= _flare_at:
			# A clock jump can skip the entire flash. Drop it in that case.
			if fx.battle.time - _flare_at < 0.18:
				var point := body.global_transform * _flare_origin
				var drift := velocity + ang_vel.cross(global_basis * (_flare_origin - _hull_origin))
				fx.fragment_flare(point, drift, _flare_size, dt)
			_flare_at = -1.0


## Sweeps a world-space segment (a round's or torpedo's last step) against the
## piece, compensating for its own motion. Same result as Ship.hit_test, in
## this node's space; {} on a miss.
func hit_test(p0: Vector3, p1: Vector3) -> Dictionary:
	if hull_boxes.is_empty():
		return {}
	var inv_b := basis.inverse()
	return Ballistics.sweep_plating(inv_b * (p0 - prev_position), inv_b * (p1 - position),
		hull_boxes, hull_bounds, _armor_mesh, _hull_origin)


## Momentum `j` (t*m/s, world) delivered at world point `at`.
func impulse(j: Vector3, at: Vector3) -> void:
	velocity += j / mass_t
	ang_vel += (at - position).cross(j) / inertia
