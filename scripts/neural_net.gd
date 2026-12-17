class_name NeuralNet
extends RefCounted
## Zero-allocation pure-GDScript multilayer perceptron (MLP) runtime.
## Supports arbitrary 2-3+ dense layers on PackedFloat32Array with linear,
## tanh, relu, and sigmoid activations. Pre-allocates per-layer scratch
## buffers at construction so forward() allocates nothing per tick and
## unrolls common layer widths (16, 20, 12) for fast GDScript VM execution.

const ACT_LINEAR := 0
const ACT_TANH := 1
const ACT_RELU := 2
const ACT_SIGMOID := 3

const PREACT_CLAMP := 20.0

var input_size := 0
var output_size := 0
var layer_count := 0

var _in_dims := PackedInt32Array()
var _out_dims := PackedInt32Array()
var _acts := PackedInt32Array()
var _weights: Array[PackedFloat32Array] = []
var _biases: Array[PackedFloat32Array] = []
var _bufs: Array[PackedFloat32Array] = []
var _in_buf := PackedFloat32Array()
var _flat_dims := PackedInt32Array()
var _flat_w := PackedFloat32Array()
var _flat_b := PackedFloat32Array()
var _allow_native := true
static var _native_checked := false
static var _native_ok := false


## Builds a network from compact layer specs:
##   [{"in": int, "out": int, "act": int, "w": PackedFloat32Array, "b": PackedFloat32Array}, ...]
func setup(layers: Array) -> void:
	layer_count = layers.size()
	_in_dims.resize(layer_count)
	_out_dims.resize(layer_count)
	_acts.resize(layer_count)
	_weights.resize(layer_count)
	_biases.resize(layer_count)
	_bufs.resize(layer_count)
	for l in layer_count:
		var spec: Dictionary = layers[l]
		var in_n: int = spec["in"]
		var out_n: int = spec["out"]
		_in_dims[l] = in_n
		_out_dims[l] = out_n
		_acts[l] = spec.get("act", ACT_TANH)
		_weights[l] = spec["w"]
		_biases[l] = spec["b"]
		var buf := PackedFloat32Array()
		buf.resize(out_n)
		buf.fill(0.0)
		_bufs[l] = buf
	if layer_count > 0:
		input_size = _in_dims[0]
		output_size = _out_dims[layer_count - 1]
		_in_buf.resize(input_size)
		_in_buf.fill(0.0)
	_pack_native()


func _pack_native() -> void:
	if not _native_checked or (not _native_ok and ClassDB.class_exists(&"FleetBroadphase")):
		_native_checked = true
		_native_ok = OS.get_environment("FLIP_NO_NATIVE") != "1" and ClassDB.class_has_method(&"FleetBroadphase", &"mlp_forward")
	if layer_count <= 0:
		_flat_dims.clear()
		_flat_w.clear()
		_flat_b.clear()
		return
	_flat_dims.resize(layer_count + 1)
	_flat_dims[0] = _in_dims[0]
	var w_total := 0
	var b_total := 0
	for l in layer_count:
		_flat_dims[l + 1] = _out_dims[l]
		w_total += _weights[l].size()
		b_total += _biases[l].size()
	_flat_w.resize(w_total)
	_flat_b.resize(b_total)
	var wo := 0
	var bo := 0
	for l in layer_count:
		var w := _weights[l]
		for i in w.size():
			_flat_w[wo + i] = w[i]
		wo += w.size()
		var b := _biases[l]
		for i in b.size():
			_flat_b[bo + i] = b[i]
		bo += b.size()


## Builds a network from flat dimension list, activations, and a single packed
## parameter vector (weights row-major followed by biases per layer).
func setup_flat(dims: PackedInt32Array, acts: PackedInt32Array, params: PackedFloat32Array) -> void:
	var layers: Array = []
	var offset := 0
	var n_layers := dims.size() - 1
	for l in n_layers:
		var in_n := dims[l]
		var out_n := dims[l + 1]
		var w_len := in_n * out_n
		var w := params.slice(offset, offset + w_len)
		offset += w_len
		var b := params.slice(offset, offset + out_n)
		offset += out_n
		layers.append({
			"in": in_n,
			"out": out_n,
			"act": acts[l],
			"w": w,
			"b": b,
		})
	setup(layers)


## Returns a reusable pre-allocated input buffer of size `input_size`.
## Callers can fill this buffer in place before calling forward() for zero allocations.
func get_input_buffer() -> PackedFloat32Array:
	return _in_buf


## Returns a lightweight worker-local clone with independent weight/bias/scratch
## copies so parallel WorkerThreadPool threads never contend on shared Array refcounts.
func clone_buffers() -> NeuralNet:
	var c := NeuralNet.new()
	c.input_size = input_size
	c.output_size = output_size
	c.layer_count = layer_count
	c._in_dims = _in_dims.duplicate()
	c._out_dims = _out_dims.duplicate()
	c._acts = _acts.duplicate()
	c._weights.resize(layer_count)
	c._biases.resize(layer_count)
	c._bufs.resize(layer_count)
	for l in layer_count:
		c._weights[l] = _weights[l].duplicate()
		c._biases[l] = _biases[l].duplicate()
		var buf := PackedFloat32Array()
		buf.resize(_out_dims[l])
		buf.fill(0.0)
		c._bufs[l] = buf
	c._in_buf.resize(input_size)
	c._in_buf.fill(0.0)
	c._flat_dims = _flat_dims.duplicate()
	c._flat_w = _flat_w.duplicate()
	c._flat_b = _flat_b.duplicate()
	# Worker-thread clones run lock-free unrolled forward() to avoid global ClassDB
	# mutex contention and per-call PackedFloat32Array allocations across threads.
	c._allow_native = false
	return c


## Runs a deterministic forward pass across N flattened inputs in one native C++17 SIMD call.
func forward_batch(inputs_flat: PackedFloat32Array) -> PackedFloat32Array:
	if inputs_flat.is_empty() or layer_count <= 0:
		return PackedFloat32Array()
	var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"mlp_forward_batch",
		inputs_flat, _flat_dims, _acts, _flat_w, _flat_b)
	if res is PackedFloat32Array:
		return res
	return PackedFloat32Array()


## Runs a deterministic forward pass with zero heap allocations.
## Returns the internal output buffer (read before the next forward() call on this instance).
func forward(inp: PackedFloat32Array) -> PackedFloat32Array:
	if _allow_native and _native_ok and layer_count > 0:
		var res: Variant = ClassDB.class_call_static(&"FleetBroadphase", &"mlp_forward", inp, _flat_dims, _acts, _flat_w, _flat_b)
		if res is PackedFloat32Array and (res as PackedFloat32Array).size() == output_size:
			return res
	var src := inp
	for l in layer_count:
		var in_n := _in_dims[l]
		var out_n := _out_dims[l]
		var act := _acts[l]
		var w: PackedFloat32Array = _weights[l]
		var b: PackedFloat32Array = _biases[l]
		var dst: PackedFloat32Array = _bufs[l]
		var row := 0
		if act == ACT_TANH and in_n == 16:
			var s0 := src[0]; var s1 := src[1]; var s2 := src[2]; var s3 := src[3]
			var s4 := src[4]; var s5 := src[5]; var s6 := src[6]; var s7 := src[7]
			var s8 := src[8]; var s9 := src[9]; var s10 := src[10]; var s11 := src[11]
			var s12 := src[12]; var s13 := src[13]; var s14 := src[14]; var s15 := src[15]
			for o in out_n:
				var acc := b[o] \
					+ w[row] * s0 + w[row + 1] * s1 + w[row + 2] * s2 + w[row + 3] * s3 \
					+ w[row + 4] * s4 + w[row + 5] * s5 + w[row + 6] * s6 + w[row + 7] * s7 \
					+ w[row + 8] * s8 + w[row + 9] * s9 + w[row + 10] * s10 + w[row + 11] * s11 \
					+ w[row + 12] * s12 + w[row + 13] * s13 + w[row + 14] * s14 + w[row + 15] * s15
				row += 16
				dst[o] = tanh(clampf(acc, -PREACT_CLAMP, PREACT_CLAMP))
		elif act == ACT_TANH and in_n == 20:
			var s0 := src[0]; var s1 := src[1]; var s2 := src[2]; var s3 := src[3]
			var s4 := src[4]; var s5 := src[5]; var s6 := src[6]; var s7 := src[7]
			var s8 := src[8]; var s9 := src[9]; var s10 := src[10]; var s11 := src[11]
			var s12 := src[12]; var s13 := src[13]; var s14 := src[14]; var s15 := src[15]
			var s16 := src[16]; var s17 := src[17]; var s18 := src[18]; var s19 := src[19]
			for o in out_n:
				var acc := b[o] \
					+ w[row] * s0 + w[row + 1] * s1 + w[row + 2] * s2 + w[row + 3] * s3 \
					+ w[row + 4] * s4 + w[row + 5] * s5 + w[row + 6] * s6 + w[row + 7] * s7 \
					+ w[row + 8] * s8 + w[row + 9] * s9 + w[row + 10] * s10 + w[row + 11] * s11 \
					+ w[row + 12] * s12 + w[row + 13] * s13 + w[row + 14] * s14 + w[row + 15] * s15 \
					+ w[row + 16] * s16 + w[row + 17] * s17 + w[row + 18] * s18 + w[row + 19] * s19
				row += 20
				dst[o] = tanh(clampf(acc, -PREACT_CLAMP, PREACT_CLAMP))
		elif act == ACT_TANH and in_n == 12:
			var s0 := src[0]; var s1 := src[1]; var s2 := src[2]; var s3 := src[3]
			var s4 := src[4]; var s5 := src[5]; var s6 := src[6]; var s7 := src[7]
			var s8 := src[8]; var s9 := src[9]; var s10 := src[10]; var s11 := src[11]
			for o in out_n:
				var acc := b[o] \
					+ w[row] * s0 + w[row + 1] * s1 + w[row + 2] * s2 + w[row + 3] * s3 \
					+ w[row + 4] * s4 + w[row + 5] * s5 + w[row + 6] * s6 + w[row + 7] * s7 \
					+ w[row + 8] * s8 + w[row + 9] * s9 + w[row + 10] * s10 + w[row + 11] * s11
				row += 12
				dst[o] = tanh(clampf(acc, -PREACT_CLAMP, PREACT_CLAMP))
		else:
			var end4 := in_n - 3
			for o in out_n:
				var acc := b[o]
				var i := 0
				while i < end4:
					acc += w[row + i] * src[i] + w[row + i + 1] * src[i + 1] + w[row + i + 2] * src[i + 2] + w[row + i + 3] * src[i + 3]
					i += 4
				while i < in_n:
					acc += w[row + i] * src[i]
					i += 1
				row += in_n
				if not is_finite(acc):
					acc = 0.0
				if act == ACT_TANH:
					acc = clampf(acc, -PREACT_CLAMP, PREACT_CLAMP)
					dst[o] = tanh(acc)
				elif act == ACT_RELU:
					dst[o] = acc if acc > 0.0 else 0.0
				elif act == ACT_SIGMOID:
					acc = clampf(acc, -PREACT_CLAMP, PREACT_CLAMP)
					dst[o] = 1.0 / (1.0 + exp(-acc))
				else:
					dst[o] = acc
		src = dst
	return src


## Copies forward() results into caller-owned `out` buffer (zero allocations).
func forward_into(inp: PackedFloat32Array, out: PackedFloat32Array) -> void:
	var res := forward(inp)
	var n := mini(res.size(), out.size())
	for i in n:
		out[i] = res[i]


## Total scalar parameter count (weights + biases).
func param_count() -> int:
	var total := 0
	for l in layer_count:
		total += _weights[l].size() + _biases[l].size()
	return total


# --- Feature normalization & safety helpers ---------------------------------

## Safely clamps a float to [lo, hi], replacing NaN/Inf with `fallback`.
static func safe_clamp(val: float, lo := -1.0, hi := 1.0, fallback := 0.0) -> float:
	if not is_finite(val):
		return fallback
	return clampf(val, lo, hi)


## Normalizes `val / scale` and clamps safely to [lo, hi].
static func safe_norm(val: float, scale: float, lo := -1.0, hi := 1.0) -> float:
	if not is_finite(val) or not is_finite(scale) or absf(scale) < 1e-9:
		return 0.0
	return clampf(val / scale, lo, hi)


## Maps a range value to [0, 1] proximity: 1.0 at 0 m, 0.0 at `max_dist` or beyond.
static func prox_norm(dist: float, max_dist: float) -> float:
	if not is_finite(dist) or max_dist <= 1e-6:
		return 0.0
	return clampf(1.0 - dist / max_dist, 0.0, 1.0)


## Sanitizes an input vector in-place so no NaN/Inf ever enters the network.
static func sanitize(arr: PackedFloat32Array, lo := -4.0, hi := 4.0) -> void:
	for i in arr.size():
		var v := arr[i]
		arr[i] = clampf(v, lo, hi) if is_finite(v) else 0.0


## Maps a tanh output [-1, 1] cleanly into [0, 1].
static func unit(tanh_val: float) -> float:
	if not is_finite(tanh_val):
		return 0.5
	return clampf(0.5 * (tanh_val + 1.0), 0.0, 1.0)
