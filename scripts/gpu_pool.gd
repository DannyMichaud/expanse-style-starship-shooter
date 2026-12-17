class_name GpuPool
extends RefCounted
## Fixed-capacity MultiMesh of instances animated on the GPU from their spawn
## data: the mesh's shader reads INSTANCE_CUSTOM and the `battle_now` shader
## global (set by Battle each frame), so the CPU writes an instance only when
## it is spawned or freed, never per tick.

var mm: MultiMesh
var _renderer: MultiMeshInstance3D
var _free := PackedInt32Array()
var _capacity: int
var _used := 0   # slots handed out so far (the drawn range)


func _init(parent: Node3D, mesh: Mesh, count: int, colors := false) -> void:
	_capacity = count
	mm = ShipBuilder.pooled_multimesh(mesh, count, true, colors, false)
	var mmi := MultiMeshInstance3D.new()
	_renderer = mmi
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Instances move in the shader: the node can't bound them.
	mmi.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	# Instances hold spawn data, not per-tick poses: nothing to interpolate.
	mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	parent.add_child(mmi)


## Writes a free slot and returns it, or -1 when every slot is in use.
func open(xform: Transform3D, custom: Color) -> int:
	var s: int
	if not _free.is_empty():
		s = _free[_free.size() - 1]
		_free.resize(_free.size() - 1)
	elif _used < _capacity:
		s = _used
		_used += 1
		mm.visible_instance_count = _used
	else:
		return -1
	mm.set_instance_transform(s, xform)
	mm.set_instance_custom_data(s, custom)
	return s


## Frees a slot from open(); its shader must hide an all-zero INSTANCE_CUSTOM.
func close(s: int) -> void:
	mm.set_instance_custom_data(s, Color(0.0, 0.0, 0.0, 0.0))
	_free.append(s)


## For instances that expire on their own in the shader: writes the next slot
## round-robin, reusing the oldest once all have been handed out. Don't mix
## with open()/close() on one pool.
func cycle(xform: Transform3D, custom: Color) -> int:
	var s := _used % _capacity
	_used += 1
	if _used == 1:
		_renderer.show()
	if _used <= _capacity:
		mm.visible_instance_count = _used
	mm.set_instance_transform(s, xform)
	mm.set_instance_custom_data(s, custom)
	return s


## Reset a round-robin pool after its last live slot expires. Each slot
## must be rewritten by cycle() before it can become visible again.
func clear_cycle() -> void:
	_renderer.hide()
	mm.visible_instance_count = 0
	_used = 0
