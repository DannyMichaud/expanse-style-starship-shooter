shader_type spatial;
// Back faces bound the far end of the cloud even with the camera inside it.
// Integrate only up to the opaque scene, so hulls occlude the far side and
// wreckage remains visible through the cooling, optically thin outer layers.
render_mode unshaded, blend_add, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
uniform vec3 color : source_color = vec3(1.0, 0.64, 0.28);
uniform float progress;
uniform float seed;
uniform vec3 jet_axis = vec3(0.0);
varying vec3 center;
varying float radius;

void vertex() {
	center = MODELVIEW_MATRIX[3].xyz;
	radius = length(MODELVIEW_MATRIX[0].xyz);
}

void fragment() {
	vec3 ray = -VIEW;
	vec3 offset = (VERTEX - center) / radius;
	float chord = max(dot(ray, offset), 0.0);
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, depth));
	vec4 scene = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float limit = -scene.z / max(scene.w * VIEW.z, 0.000001);
	float far_t = length(VERTEX);
	float start = max(0.0, far_t - 2.0 * chord * radius);
	float extent = (min(far_t, limit) - start) / radius;
	if (extent <= 0.0) { discard; }
	vec3 p = offset + ray * ((start - far_t) / radius);
	float t = progress;
	float fade = (1.0 - t) * (1.0 - t);
	vec3 flux = vec3(0.0);
	bool directed = dot(jet_axis, jet_axis) > 0.5;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	const int STEPS = 5;
	#else
	const int STEPS = 10;
	#endif
	vec3 step_v = ray * (extent / float(STEPS));
	p += step_v * 0.5;
	for (int i = 0; i < STEPS; i++) {
		float r = length(p);
		vec3 q = mat3(INV_VIEW_MATRIX) * p;
		if (directed) {
			// Compress the tail against the ruptured surface. The spray
			// opens downstream and cools much faster than a reactor flash.
			float z = dot(q, jet_axis);
			float radius_scale = 0.26 + 0.23 * smoothstep(-0.35, 0.49, z) + 0.24 * t;
			vec3 lateral = (q - z * jet_axis) / radius_scale;
			float trail = (z + 0.16) * (z < -0.16 ? 2.4 : 1.0);
			r = length(vec2(length(lateral), trail));
			q = lateral + jet_axis * (z - 0.38 * t);
		}
		q *= 0.35 / (0.65 + r);
		float f = textureLod(turbulence, q.xy + q.z * vec2(0.44, -0.88) + seed + t * 0.09, 0.5).r;
		float g = textureLod(turbulence, q.yz * 2.7 + q.x + f * 0.16 - seed - t * 0.15, 0.0).r;
		float plume = 0.72 * f + 0.28 * g;
		float heat = clamp(0.97 - r * 1.32 + (plume - 0.5) * 1.95 - t * 0.78, 0.0, 1.0);
		if (directed) {
			heat *= 1.0 - smoothstep(0.16, 0.79, t);
		}
		float density = smoothstep(0.035, 0.44, heat) * (1.0 - smoothstep(0.72, 0.98, r));
		vec3 plasma = mix(color * vec3(1.0, 0.16, 0.028), color, smoothstep(0.4, 0.9, heat));
		plasma = mix(plasma, vec3(1.0, 0.95, 0.84), smoothstep(0.62, 1.0, heat));
		flux += plasma * density * (0.19 + 5.0 * heat * heat);
		p += step_v;
	}
	ALBEDO = flux * extent / float(STEPS) * fade * 1.18;
	ALPHA = 1.0;
}
