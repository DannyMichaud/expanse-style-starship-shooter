extends CompositorEffect
## A short shutter and optical spread in linear scene light. This runs
## before tone mapping and canvas drawing, so the HUD stays untouched.

const CONTEXT := &"OrbitalLens"
const IMAGE := &"exposure"
static var _suppress_shutter := 0
var _rd: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _sampler := RID()
var _point := RID()
var _sun: Vector3
# Main and free-drift cameras share a world and its compositor.
var _previous: Dictionary[RID, Transform3D] = {}


func _init(sun := Vector3.ZERO) -> void:
	_sun = sun.normalized()
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	needs_motion_vectors = true
	RenderingServer.call_on_render_thread(_initialize)


func _initialize() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	var source := RDShaderSource.new()
	source.source_compute = OPTICS
	var spirv := _rd.shader_compile_spirv_from_source(source)
	if not spirv.compile_error_compute.is_empty():
		push_error(spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	_pipeline = _rd.compute_pipeline_create(_shader)
	var sampler := RDSamplerState.new()
	_point = _rd.sampler_create(sampler)
	sampler.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	sampler.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	sampler.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	sampler.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_sampler = _rd.sampler_create(sampler)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		if _shader.is_valid():
			_rd.free_rid(_shader)
		if _sampler.is_valid():
			_rd.free_rid(_sampler)
		if _point.is_valid():
			_rd.free_rid(_point)


func _binding(slot: int, rid: RID, sampler := RID()) -> RDUniform:
	var u := RDUniform.new()
	u.binding = slot
	if sampler.is_valid():
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u.add_id(sampler)
	else:
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.add_id(rid)
	return u


static func suppress_shutter(frames := 1) -> void:
	if RenderingServer.get_rendering_device() != null:
		RenderingServer.call_on_render_thread(_mark_suppress_shutter.bind(frames))


static func _mark_suppress_shutter(frames: int) -> void:
	if frames > _suppress_shutter:
		_suppress_shutter = frames


func _render_callback(_type: int, data: RenderData) -> void:
	if not _pipeline.is_valid():
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	var size := buffers.get_internal_size()
	if size.x < 1 or size.y < 1 or buffers.get_view_count() != 1:
		return
	var color := buffers.get_color_layer(0)
	var motion := buffers.get_velocity_layer(0)
	if not color.is_valid() or not motion.is_valid():
		return
	var xf := data.get_render_scene_data().get_cam_transform()
	var sun := xf.basis.transposed() * _sun
	var proj := data.get_render_scene_data().get_cam_projection()
	var focal := 0.0 if proj.is_orthogonal() else 0.5 * size.y * absf(proj.y.y)
	var key := buffers.get_render_target()
	var cut := not _previous.has(key)
	if not cut:
		var last := _previous[key]
		cut = xf.basis.z.dot(last.basis.z) < 0.985 or xf.origin.distance_squared_to(last.origin) > 160000.0
	_previous[key] = xf
	if cut:
		# Also suppress the 1st post-cut frame so newly LOD-promoted Node3D hulls
		# seed valid GPU prev_model_matrix history before shutter blur resumes.
		_suppress_shutter = maxi(_suppress_shutter, 2)
	if _suppress_shutter > 0:
		cut = true
		_suppress_shutter -= 1
	if not buffers.has_texture(CONTEXT, IMAGE):
		var flags := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		buffers.create_texture(CONTEXT, IMAGE, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
				flags, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	var interim := buffers.get_texture(CONTEXT, IMAGE)
	var velocity := _binding(1, motion, _sampler)
	var depth := _binding(3, buffers.get_depth_layer(0), _point)
	var cmd := _rd.compute_list_begin()
	for pass_id in 2:
		var source := color if pass_id == 0 else interim
		var target := interim if pass_id == 0 else color
		var set_id := UniformSetCacheRD.get_cache(_shader, 0, [_binding(0, source, _sampler), velocity, _binding(2, target), depth])
		var params := PackedFloat32Array([float(pass_id), 0.0 if cut else 0.235, size.x, size.y,
				focal, sun.x, -sun.y, sun.z]).to_byte_array()
		_rd.compute_list_bind_compute_pipeline(cmd, _pipeline)
		_rd.compute_list_bind_uniform_set(cmd, set_id, 0)
		_rd.compute_list_set_push_constant(cmd, params, params.size())
		_rd.compute_list_dispatch(cmd, (size.x + 7) >> 3, (size.y + 7) >> 3, 1)
		if pass_id == 0:
			_rd.compute_list_add_barrier(cmd)
	_rd.compute_list_end()


const OPTICS := """
#version 450
layout(local_size_x = 8, local_size_y = 8) in;
layout(set=0, binding=0) uniform sampler2D source;
layout(set=0, binding=1) uniform sampler2D velocity;
layout(set=0, binding=2, rgba16f) uniform writeonly image2D result;
layout(set=0, binding=3) uniform sampler2D depth_map;
layout(push_constant, std430) uniform Params {
	float finish;
	float shutter;
	vec2 size;
	float focal;
	float sun_x, sun_y, sun_z;
} p;

// Measure the angle blocked by adjacent fittings. The slopes on
// either side of a flat plate cancel, including on a grazing pass.
// Discard pairs across deep gaps to avoid halos around silhouettes.
float obstruction(ivec2 at, ivec2 delta, float z, float scale) {
	ivec2 limit = ivec2(p.size) - 1;
	vec2 h = vec2(texelFetch(depth_map, clamp(at+delta, ivec2(0), limit), 0).r,
			texelFetch(depth_map, clamp(at-delta, ivec2(0), limit), 0).r);
	vec2 slope = (h - z) * (scale / length(vec2(delta)));
	float near = 1.0 - smoothstep(2.2, 5.2, max(abs(slope.x), abs(slope.y)));
	vec2 sine = slope * inversesqrt(1.0 + slope * slope);
	return max(0.0, sine.x + sine.y - 0.05) * near;
}

float cavity(ivec2 at, float z) {
	if (z <= 0.0 || p.focal <= 0.0) return 0.0;
	// Forward+ reverse depth is proportional to inverse view distance
	// over this camera's 0.5 to 400,000 metre range.
	float scale = p.focal / z;
	float inner = obstruction(at, ivec2(1,0), z, scale) + obstruction(at, ivec2(0,1), z, scale);
	float mid = obstruction(at, ivec2(2,2), z, scale) + obstruction(at, ivec2(-2,2), z, scale);
	float outer = obstruction(at, ivec2(5,1), z, scale) + obstruction(at, ivec2(-1,5), z, scale);
	return min(0.74, inner * 0.21 + mid * 0.19 + outer * 0.11);
}

// At a depth discontinuity take the derivative on the receiving plate.
float slope_at(ivec2 at, ivec2 dir, float z) {
	ivec2 limit = ivec2(p.size) - 1;
	float a = texelFetch(depth_map, clamp(at+dir, ivec2(0), limit), 0).r - z;
	float b = z - texelFetch(depth_map, clamp(at-dir, ivec2(0), limit), 0).r;
	return abs(a) < abs(b) ? a : b;
}

// Recover short shadows under lips too small for the directional map.
// Follow the projected sunlight, including its change in depth. Along
// a line in screen space, reciprocal eye depth is linear in pixels.
float contact(ivec2 at, float z) {
	if (z <= 0.0 || p.focal <= 0.0) return 0.0;
	vec2 offset = vec2(at) + 0.5 - 0.5 * p.size;
	vec2 dir = vec2(p.sun_x, p.sun_y) + offset * (p.sun_z / p.focal);
	float width = length(dir);
	if (width < 0.14) return 0.0;
	dir /= width;
	float slope = p.sun_z / width;
	float scale = p.focal / z;
	vec2 grad = vec2(slope_at(at, ivec2(1,0), z), slope_at(at, ivec2(0,1), z)) * scale;
	float incidence = slope - dot(grad, dir);
	if (incidence <= 0.0) return 0.0;
	float shadow = 0.0;
	for (int i = 1; i <= 8; ++i) {
		float d = float(i) * (0.84 + 0.076 * float(i));
		ivec2 step_px = ivec2(round(dir*d));
		ivec2 pos = at + step_px;
		if (any(lessThan(pos,ivec2(0))) || any(greaterThanEqual(pos,ivec2(p.size)))) break;
		float h = texelFetch(depth_map, pos, 0).r;
		float height = (h-z) * scale - dot(vec2(step_px), grad) - d * incidence;
		// Ignore the receiving face and distant foreground silhouettes.
		float block = smoothstep(0.68, 1.76, height) * (1.0 - smoothstep(3.2, 7.2, height));
		shadow = max(shadow, block * (1.0 - smoothstep(2.4, 12.0, d)));
	}
	return shadow * smoothstep(0.14, 0.39, width) * smoothstep(0.0, 0.13, incidence);
}

vec3 expose(vec2 uv, vec3 center) {
	vec2 v = textureLod(velocity, uv, 0.0).rg;
	float travel = length(v * p.size);
	float active_motion = smoothstep(0.50, 1.80, travel * p.shutter) * (1.0 - smoothstep(0.10, 0.16, travel / p.size.y));
	if (active_motion <= 0.0) return center;
	vec2 step_uv = v * min(0.5 * p.shutter, p.size.y * 0.008 / travel);
	vec3 total = center;
	float mass = 1.0;
	// Reject a background sample moving independently of the subject.
	// Use a symmetric shutter so no image history survives a cut.
	for (int j = 1; j <= 6; ++j) {
		vec2 d = step_uv * (float(j) / 6.5);
		for (int sign = -1; sign <= 1; sign += 2) {
			vec2 t = uv + d * float(sign);
			vec2 diff = (textureLod(velocity, t, 0.0).xy - v) * p.size;
			float w = 1.0 - smoothstep(0.18, 0.67, length(diff) / travel);
			total += textureLod(source, t, 0.0).rgb * w;
			mass += w;
		}
	}
	return mix(center, total / mass, active_motion);
}

vec3 develop(vec2 uv, vec3 center) {
	// Small-angle scatter broadens hot reflections before the engine's
	// wider bloom. Weight the inner ring more than the outer one.
	vec3 halo = vec3(0.0);
	const vec2 taps[4] = vec2[4](vec2(1.0, 0.0), vec2(0.0, 1.0),
			vec2(1.4, 1.4), vec2(-1.4, 1.4));
	for (int i = 0; i < 4; ++i) {
		vec2 extent = taps[i] * max(1.24, p.size.y * 0.00157) / p.size;
		vec3 a = textureLod(source, uv + extent, 0.0).rgb;
		vec3 b = textureLod(source, uv - extent, 0.0).rgb;
		halo += (min(a, vec3(12.0)) + min(b, vec3(12.0))) * (i < 2 ? 0.17 : 0.08);
	}
	ivec2 at = ivec2(uv*p.size);
	float z = texelFetch(depth_map, at, 0).r;
	float shade = cavity(at, z);
	shade += (1.0 - shade) * 0.42 * contact(at, z);
	// Keep self-luminous exhaust and impact flashes bright where they
	// cross a dark occluded patch of metal.
	vec3 diffuse = min(center, vec3(1.6));
	vec3 light = mix(center - shade * diffuse, halo, 0.055);
	// Roll off toward the image circle. Preserve the separation between
	// close black levels without raising empty space above black.
	vec2 d = (uv - 0.5) * p.size;
	float r2 = dot(d,d) / dot(p.size,p.size);
	float y = dot(light, vec3(0.2126, 0.7152, 0.0722));
	float gain = 0.94 + 1.06 / (1.0 + 47.0 * y);
	// Give dim material returns more room below middle grey. Keep
	// this toe monotonic even below the glow threshold, and leave the
	// sky and stars (zero reverse depth) at their original exposure.
	float toe = 1.0 / (1.0 + 158.0 * y);
	gain += z > 0.0 ? 4.30 * toe * toe : 0.0;
	return light * gain / (1.0 + 1.40 * r2);
}

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(at, ivec2(p.size)))) return;
	vec2 uv = (vec2(at) + 0.5) / p.size;
	vec4 color = texelFetch(source, at, 0);
	// A grazing MSAA sample on a newly exposed edge can resolve below
	// black. Keep it out of the halo and the exposure denominators,
	// which otherwise turn one dark pixel into a frame of bright bloom.
	vec3 e = p.finish < 0.5 ? max(expose(uv, color.rgb), vec3(0.0)) : develop(uv, color.rgb);
	imageStore(result, at, vec4(e, color.a));
}
"""
