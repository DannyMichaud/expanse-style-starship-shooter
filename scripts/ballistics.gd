class_name Ballistics
extends RefCounted
## Intercept math shared by PDCs, railguns, the HUD lead pip and the AI.

## Time for a projectile fired at `speed` (inheriting shooter velocity) to
## reach a target with relative position/velocity/acceleration. -1 if none.
static func intercept_time(rel_pos: Vector3, rel_vel: Vector3, rel_acc: Vector3, speed: float) -> float:
	var a := rel_vel.dot(rel_vel) - speed * speed
	var b := 2.0 * rel_pos.dot(rel_vel)
	var c := rel_pos.dot(rel_pos)
	var t := -1.0
	if absf(a) < 1e-6:
		if absf(b) > 1e-6:
			t = -c / b
	else:
		var disc := b * b - 4.0 * a * c
		if disc < 0.0:
			return -1.0
		var sq := sqrt(disc)
		var t1 := (-b - sq) / (2.0 * a)
		var t2 := (-b + sq) / (2.0 * a)
		if t1 > 0.0 and t2 > 0.0:
			t = minf(t1, t2)
		else:
			t = maxf(t1, t2)
	if t <= 0.0:
		return -1.0
	if rel_acc != Vector3.ZERO:
		for i in 3:
			var aim := rel_pos + rel_vel * t + rel_acc * (0.5 * t * t)
			t = aim.length() / speed
		# From an absurdly long first solution (near-parallel velocities) the
		# refinement diverges past float range: no usable solution either way.
		if not is_finite(t) or not aim_offset(rel_pos, rel_vel, rel_acc, t).is_finite():
			return -1.0
	return t


## World-space aim point (relative to shooter) for the given intercept time.
static func aim_offset(rel_pos: Vector3, rel_vel: Vector3, rel_acc: Vector3, t: float) -> Vector3:
	return rel_pos + rel_vel * t + rel_acc * (0.5 * t * t)


## Returns normalized aim direction, or Vector3.ZERO if no firing solution.
static func lead_dir(shooter_pos: Vector3, shooter_vel: Vector3, target_pos: Vector3, target_vel: Vector3,
		target_acc: Vector3, speed: float) -> Vector3:
	var rp := target_pos - shooter_pos
	var rv := target_vel - shooter_vel
	var t := intercept_time(rp, rv, target_acc, speed)
	if t < 0.0:
		return Vector3.ZERO
	return aim_offset(rp, rv, target_acc, t).normalized()


static func perturb(d: Vector3, sigma: float) -> Vector3:
	if sigma <= 0.0:
		return d
	var perp := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
	return d.rotated(perp, randfn(0.0, sigma)).rotated(d, randf() * TAU).normalized()


## Closest distance between point c and segment a-b.
static func point_segment_distance(c: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-9:
		return c.distance_to(a)
	var t := clampf((c - a).dot(ab) / l2, 0.0, 1.0)
	return c.distance_to(a + ab * t)


static func rotate_toward(v: Vector3, target: Vector3, max_angle: float) -> Vector3:
	var ang := v.angle_to(target)
	if ang <= max_angle or ang < 1e-6:
		return target
	return v.slerp(target, max_angle / ang).normalized()


static func clamp_to_cone(v: Vector3, axis: Vector3, cos_limit: float) -> Vector3:
	var c := v.dot(axis)
	if c >= cos_limit:
		return v
	var perp := v - axis * c
	if perp.length_squared() < 1e-8:
		perp = axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT)
	return (perp.normalized() * sqrt(maxf(0.0, 1.0 - cos_limit * cos_limit)) + axis * cos_limit).normalized()


## Sweeps local-space segment la -> lb against `boxes` (union `bounds`) and
## returns the first hit: {"point", "dir", "normal", "frac" (0..1 along the
## segment), "box", "box_i"}; {} on a miss.
static func sweep_boxes(la: Vector3, lb: Vector3, boxes: Array[AABB], bounds: AABB) -> Dictionary:
	return _sweep_boxes(la, lb, boxes, bounds, {}, Vector3.ZERO)


## The ship and its fragments share cached plating in original ship
## coordinates. A fragment's local coordinates are relative to its centre.
static func sweep_plating(la: Vector3, lb: Vector3, hull_boxes: Array[AABB], hull_bounds: AABB,
		armor_mesh: TriangleMesh, origin := Vector3.ZERO) -> Dictionary:
	if armor_mesh == null:
		return {}
	# The native mesh query rejects grazing misses without walking every box.
	# Still test the boxes for contacts to preserve the original section choice.
	var contact := armor_mesh.intersect_segment(la + origin, lb + origin)
	if contact.is_empty():
		return {}
	return _sweep_boxes(la, lb, hull_boxes, hull_bounds, contact, origin)


static func _sweep_boxes(la: Vector3, lb: Vector3, boxes: Array[AABB], bounds: AABB,
		contact: Dictionary, origin: Vector3) -> Dictionary:
	var seg := lb - la
	var seg_len2 := seg.length_squared()
	if seg_len2 < 1e-12:
		return {}
	var seg_len := sqrt(seg_len2)
	var inv_len := 1.0 / seg_len
	var dir := seg * inv_len
	var has_x := absf(dir.x) >= 1e-9
	var has_y := absf(dir.y) >= 1e-9
	var has_z := absf(dir.z) >= 1e-9
	var inv_x := (1.0 / dir.x) if has_x else 0.0
	var inv_y := (1.0 / dir.y) if has_y else 0.0
	var inv_z := (1.0 / dir.z) if has_z else 0.0
	var ox := la.x
	var oy := la.y
	var oz := la.z
	# Union bounds slab reject.
	var umin := 0.0
	var umax := seg_len
	var hb_min := bounds.position
	var hb_max := bounds.end
	if not has_x:
		if ox < hb_min.x or ox > hb_max.x: return {}
	else:
		var t1 := (hb_min.x - ox) * inv_x
		var t2 := (hb_max.x - ox) * inv_x
		if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
		if t1 > umin: umin = t1
		if t2 < umax: umax = t2
		if umin > umax: return {}
	if not has_y:
		if oy < hb_min.y or oy > hb_max.y: return {}
	else:
		var t1 := (hb_min.y - oy) * inv_y
		var t2 := (hb_max.y - oy) * inv_y
		if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
		if t1 > umin: umin = t1
		if t2 < umax: umax = t2
		if umin > umax: return {}
	if not has_z:
		if oz < hb_min.z or oz > hb_max.z: return {}
	else:
		var t1 := (hb_min.z - oz) * inv_z
		var t2 := (hb_max.z - oz) * inv_z
		if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
		if t1 > umin: umin = t1
		if t2 < umax: umax = t2
		if umin > umax: return {}
	var best_t := INF
	var best_i := -1
	for i in boxes.size():
		var b := boxes[i]
		var lo := b.position
		var hi := b.end
		var bt0 := 0.0
		var bt1 := minf(seg_len, best_t)
		if not has_x:
			if ox < lo.x or ox > hi.x: continue
		else:
			var t1 := (lo.x - ox) * inv_x
			var t2 := (hi.x - ox) * inv_x
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1: continue
		if not has_y:
			if oy < lo.y or oy > hi.y: continue
		else:
			var t1 := (lo.y - oy) * inv_y
			var t2 := (hi.y - oy) * inv_y
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1: continue
		if not has_z:
			if oz < lo.z or oz > hi.z: continue
		else:
			var t1 := (lo.z - oz) * inv_z
			var t2 := (hi.z - oz) * inv_z
			if t1 > t2: var tmp := t1; t1 = t2; t2 = tmp
			if t1 > bt0: bt0 = t1
			if t2 < bt1: bt1 = t2
			if bt0 > bt1: continue
		best_t = bt0
		best_i = i
	if best_i < 0:
		return {}
	var best_b := boxes[best_i]
	if contact.is_empty():
		var point := la + dir * best_t
		return {"point": point, "dir": dir, "normal": aabb_normal(point, best_b), "frac": best_t * inv_len, "box": best_b, "box_i": best_i}
	# The box identifies the section, but incidence is on the plating.
	var p: Vector3 = contact.position - origin
	var n: Vector3 = contact.normal
	if not best_b.grow(0.001).has_point(p):
		for i in boxes.size():
			if boxes[i].grow(0.001).has_point(p):
				best_b = boxes[i]
				best_i = i
				break
	return {"point": p, "dir": dir, "normal": -n if n.dot(dir) > 0.0 else n, "face_normal": n,
		"frac": la.distance_to(p) / la.distance_to(lb), "box": best_b, "box_i": best_i}


## Outward normal of the face of `b` nearest `p` (first in -x,+x,-y,+y,-z,+z on ties).
static func aabb_normal(p: Vector3, b: AABB) -> Vector3:
	var lo := p - b.position
	var hi := b.end - p
	var best := absf(lo.x)
	var n := Vector3.LEFT
	if absf(hi.x) < best:
		best = absf(hi.x)
		n = Vector3.RIGHT
	if absf(lo.y) < best:
		best = absf(lo.y)
		n = Vector3.DOWN
	if absf(hi.y) < best:
		best = absf(hi.y)
		n = Vector3.UP
	if absf(lo.z) < best:
		best = absf(lo.z)
		n = Vector3.FORWARD
	if absf(hi.z) < best:
		n = Vector3.BACK
	return n
