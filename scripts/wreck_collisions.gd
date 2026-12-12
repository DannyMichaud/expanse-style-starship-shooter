class_name WreckCollisions
## Ships running into wreckage (Effects.fragments): box-vs-box contact
## between the ship's hull boxes and the piece's, pushed apart and bounced
## off each other by mass, the ship taking damage from the energy of a hard
## impact. Run on the authoritative side once ships and wreckage have moved
## (Battle._physics_process).

const RESTITUTION := 0.25
const DMG_PER_MJ := 2.0          # hull damage per MJ the collision absorbs
const DMG_MAX := 2500.0
const HARM_SPEED := 2.0          # closing speed (m/s) below which a bump does no harm
const MAX_PUSH := 1.5            # most a contact separates the bodies in one tick (m): no popping

static var _cands: Array = []


## Resolves this tick's contacts. `dt`: the tick, for how far ships can have
## moved since the ship index was built.
static func resolve(battle: Node, dt: float) -> void:
	var effects: Node = battle.effects
	if effects.fragments.is_empty():
		return
	var index: ShipIndex = battle.index
	var pad := index.max_radius + index.max_speed * dt
	# A hard hit can tear pieces off the ship (new fragments) and retire old
	# ones: walk a copy.
	for fr: ShipFragment in effects.fragments.duplicate():
		if not fr.alive or fr.hull_boxes.is_empty():
			continue
		var center := fr.position
		var radius := fr.radius
		if not index.query_near(center, radius + pad, _cands):
			continue
		for s in _cands:
			var o: Ship = s
			var reach := o.radius + radius
			if o.sim_pos.distance_squared_to(center) > reach * reach:
				continue
			var c := _contact(o, fr)
			if o == fr.parent:
				# Torn from this ship: still overlapping it where it tore.
				# Ignore it until they have drifted apart.
				if c.is_empty():
					fr.parent = null
				continue
			if not c.is_empty():
				_respond(battle, o, fr, c)
				if not fr.alive:
					break
				# Separation can move the piece before the next candidate.
				center = fr.position
				radius = fr.radius
	_cands.clear()


## Deepest overlap between ship `o`'s hull boxes and piece `fr`'s, in ship
## space: {"n": normal from the ship into the piece, "depth", "p": contact
## point}; {} if they don't touch.
static func _contact(o: Ship, fr: ShipFragment) -> Dictionary:
	var ib := o.sim_inv_basis
	var rb := ib * fr.basis
	var fo := ib * (fr.position - o.sim_pos)
	var u: Array[Vector3] = [rb.x, rb.y, rb.z]
	# Every box pair in this contact has the same relative orientation.
	var axes: Array[Vector3] = []
	var best_depth := 0.0
	var best_n := Vector3.ZERO
	var best_fc := Vector3.ZERO
	var best_fe := Vector3.ZERO
	for fb in fr.hull_boxes:
		var fc := fo + rb * fb.get_center()
		var fe := fb.size * 0.5
		var reach := fe.length()
		if not o.hull_bounds.grow(reach).has_point(fc):
			continue
		for sb in o.hull_boxes:
			if not sb.grow(reach).has_point(fc):
				continue
			var r := _sat(sb.get_center(), sb.size * 0.5, fc, u, fe, axes)
			if r.w > best_depth:
				best_depth = r.w
				best_n = Vector3(r.x, r.y, r.z)
				best_fc = fc
				best_fe = fe
	if best_depth <= 0.0:
		return {}
	# Contact: the piece's corner deepest into the ship, backed out half the overlap.
	var p := best_fc
	for k in 3:
		p -= u[k] * best_fe[k] * signf(u[k].dot(best_n))
	return {"n": best_n, "depth": best_depth, "p": p + best_n * best_depth * 0.5}


## Separating-axis test of an axis-aligned box (centre `ac`, half-size `ae`)
## against an oriented one (centre `bc`, unit axes `u`, half-size `be`).
## Returns (normal from a to b, overlap) along the axis of least overlap, or
## w <= 0 if they are apart.
static func _sat(ac: Vector3, ae: Vector3, bc: Vector3, u: Array[Vector3], be: Vector3, axes: Array[Vector3]) -> Vector4:
	var d := bc - ac
	var best := INF
	var best_l := Vector3.ZERO
	if axes.is_empty():
		axes.append_array([Vector3.RIGHT, Vector3.UP, Vector3.BACK, u[0], u[1], u[2]])
		for i in 3:
			var e := axes[i]
			for k in 3:
				var cr := e.cross(u[k])
				if cr.length_squared() > 1e-8:
					axes.append(cr.normalized())
	for l in axes:
		var ra := ae.x * absf(l.x) + ae.y * absf(l.y) + ae.z * absf(l.z)
		var rb := be.x * absf(l.dot(u[0])) + be.y * absf(l.dot(u[1])) + be.z * absf(l.dot(u[2]))
		var dist := d.dot(l)
		var overlap := ra + rb - absf(dist)
		if overlap <= 0.0:
			return Vector4(0, 0, 0, -1.0)
		if overlap < best:
			best = overlap
			best_l = l if dist >= 0.0 else -l
	return Vector4(best_l.x, best_l.y, best_l.z, best)


## Pushes ship and piece apart, bounces them off each other and, past a
## walking-pace bump, damages the ship by the energy the impact absorbed.
static func _respond(battle: Node, o: Ship, fr: ShipFragment, c: Dictionary) -> void:
	var n: Vector3 = o.sim_basis * (c.n as Vector3)
	var p: Vector3 = o.sim_pos + o.sim_basis * (c.p as Vector3)
	var depth: float = minf(c.depth, MAX_PUSH)
	var ms := maxf(o.mass_of(o.structure.attached), 1.0)
	var mf := fr.mass_t
	var is_ := ms * o.length * o.length / 12.0
	# Out of each other, the lighter body moving further.
	var share := mf / (ms + mf)
	o.sim_pos -= n * depth * share
	o.position = o.sim_pos
	fr.position += n * depth * (1.0 - share)
	var rs := p - o.sim_pos
	var rf := p - fr.position
	var vn := ((fr.velocity + fr.ang_vel.cross(rf)) - (o.velocity + o.ang_vel.cross(rs))).dot(n)
	if vn >= 0.0:
		return   # already separating
	var k := 1.0 / ms + 1.0 / mf + rs.cross(n).length_squared() / is_ + rf.cross(n).length_squared() / fr.inertia
	var j := n * (-(1.0 + RESTITUTION) * vn / k)
	o.velocity -= j / ms
	o.ang_vel -= rs.cross(j) / is_
	fr.impulse(j, p)
	if -vn < HARM_SPEED:
		return
	var m_red := 1.0 / (1.0 / ms + 1.0 / mf)
	var e_mj := 0.5 * m_red * vn * vn * (1.0 - RESTITUTION * RESTITUTION) * 0.001
	battle.effects.debris(p, o.velocity, 8, clampf(sqrt(e_mj) * 0.2, 0.6, 4.0), fr.livery)
	battle.effects.spark(p)
	if o.alive:
		o.take_blast(c.p, clampf(sqrt(e_mj) * 2.0 + 5.0, 6.0, 60.0), minf(e_mj * DMG_PER_MJ, DMG_MAX), null)
