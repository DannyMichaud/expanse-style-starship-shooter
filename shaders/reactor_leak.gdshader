shader_type spatial;
// A small local volume at each failing face. Stop the integration
// at opaque geometry, including the near side of the same ship.
render_mode unshaded, blend_add, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled;

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
uniform float progress;
uniform float age;
uniform float surge;
varying vec3 center;
varying float radius;
varying vec3 across;
varying vec3 axis;

void vertex() {
	center = MODELVIEW_MATRIX[3].xyz;
	radius = length(MODELVIEW_MATRIX[0].xyz);
	across = MODELVIEW_MATRIX[0].xyz / radius;
	axis = MODELVIEW_MATRIX[2].xyz / radius;
}

void fragment() {
	vec3 ray = -VIEW;
	float chord = max(0.0, dot(ray,VERTEX - center));
	float far_t = length(VERTEX);
	float start = max(0.0, far_t - 2.0 * chord);
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, depth));
	vec4 scene = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float limit = -scene.z / max(scene.w * VIEW.z, 0.000001);
	float extent = (min(far_t, limit) - start) / radius;
	if (extent <= 0.0) { discard; }
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	const int STEPS = 7;
	#else
	const int STEPS = 11;
	#endif
	mat3 to_local = transpose(mat3(across, cross(axis,across), axis));
	vec3 stride = to_local * ray * (extent / float(STEPS));
	vec3 p = to_local * (start * ray - center) / radius + 0.5 * stride;
	vec3 sum = vec3(0.0);
	float load = progress * progress;
	for (int i = 0; i < STEPS; i++) {
		// Advect fine filaments out from a narrow, hotter slit.
		// Both spatial frequency and phase stay in the ship's frame.
		vec3 q = p;
		p += stride;
		float z = max(q.z,0.0);
		float falloff = smoothstep(-0.075,0.045,q.z) *
			(1.0 - smoothstep(0.08,0.45+0.44*load,z));
		vec2 crosswise = q.xy / (vec2(0.21,0.096) + z*0.30);
		float edge = dot(crosswise,crosswise);
		if (edge > 4.0 || falloff <= 0.0) { continue; }
		vec2 uv = 0.27 * crosswise + vec2(0.18,-0.37)*(z-age*0.7);
		float f = textureLod(turbulence, uv + radius*0.129, 0.7).r;
		float g = textureLod(turbulence, 2.25*uv.yx + f*0.24 - age*0.13, 0.5).r;
		float strands = smoothstep(0.28,0.73,0.69*f + 0.31*g);
		float density = exp(-1.73*edge) * falloff * (0.12 + strands*1.61);
		float core = exp(-5.0*edge - 8.0*z) * falloff;
		sum += vec3(0.085,0.37,0.91)*density + vec3(0.85,0.96,1.0)*core*3.2;
	}
	ALBEDO = sum * (extent / float(STEPS)) * (0.48 + 7.3*load) * (0.81 + 0.34*surge);
	ALPHA = 1.0;
}
