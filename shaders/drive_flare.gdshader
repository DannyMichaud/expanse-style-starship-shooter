shader_type spatial;
// Hardware-instanced nozzle glow and lens flare. Both use the same
// camera-facing unit quad and material so the renderer can batch them.
render_mode blend_add, unshaded, cull_disabled, shadows_disabled, depth_draw_never, skip_vertex_transform;

global uniform float battle_now;
uniform sampler2D glow : source_color, filter_linear, repeat_disable;
instance uniform vec3 tint = vec3(1.0);

varying flat float transmission;
varying flat float streak;
varying flat float aperture;
varying flat float pulse;

void vertex() {
	vec2 sz = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	vec3 aft = normalize(MODELVIEW_MATRIX[2].xyz);
	float distance_to_eye = max(0.01, length(center));
	vec3 to_eye = -center / distance_to_eye;
	float cosine = dot(aft, to_eye);
	streak = step(2.0 * sz.y, sz.x);
	// The glow tint carries throttle, from idle blue 2.8 to 6.2 at
	// full brightness. Leave the liner visible during a low burn.
	aperture = smoothstep(0.80, 1.0, cosine) * smoothstep(2.0, 6.15, tint.b);
	transmission = mix(0.74 * smoothstep(-0.05, 0.73, cosine),
		0.34 * smoothstep(0.67, 0.99, cosine), streak);
	// Project the throat onto both billboards. Their centres start
	// at different depths on the bell, most noticeable at oblique angles.
	vec2 tilt = aft.xy - cosine * to_eye.xy;
	if (streak > 0.5) {
		center.xy -= 5.2 * sz.y * tilt;
		sz *= vec2(0.72, 4.7);
	} else {
		center.xy -= 0.24 * sz.x * aperture * tilt;
		// Bring the light just clear of the rim along the sightline,
		// keeping its projected size. Retain depth testing for occluders.
		float shift = min(0.8, 0.32 * aperture * sz.x / distance_to_eye);
		center *= 1.0 - shift;
		sz *= 1.0 - shift;
	}
	// Modulate the glints independently for a cluster of drives.
	pulse = 1.0 + 0.065 * sin(battle_now * 14.9 + to_eye.x * 26.0)
			+ 0.043 * sin(battle_now * 23.1 + to_eye.y * 41.0);
	if (transmission <= 0.0) {
		sz = vec2(0.0);
	}
	VERTEX = center + vec3(VERTEX.xy * sz, 0.0);
}

void fragment() {
	vec2 p = 2.0 * UV - 1.0;
	vec3 light;
	if (streak > 0.5) {
		// The broad flare falls off faster than the thin blue ghost.
		// Let each die away well before the edge of the billboard.
		float x = abs(p.x);
		float y2 = p.y * p.y;
		float fan = exp(-x * x * 26.0 - y2 * 6.3);
		float ghost = exp(-y2 * 79.0 - x * 7.2) * (1.0 - smoothstep(0.44, 0.78, x));
		float glint = exp(-y2 * 242.0 - x * 13.0);
		light = vec3(0.63, 0.49, 0.34) * fan + vec3(0.18, 0.32, 0.41) * ghost
				+ vec3(2.7, 1.9, 1.3) * glint;
	} else {
		// Looking up the column, its light fills the throat and makes
		// the hot core broader than when seen from the side.
		float r2 = dot(p, p);
		float core = exp(-r2 * 79.0);
		float scatter = texture(glow, UV).a;
		float halo = scatter * (0.22 + 0.41 * scatter);
		light = vec3(0.44, 0.72, 1.0) * halo
				+ vec3(1.14, 0.97, 0.79) * core * (0.39 + 0.60 * aperture);
		if (aperture > 0.0) {
			// A trace of radial gas structure for resolved nozzles.
			vec2 dir = p * inversesqrt(0.004 + r2);
			float detail = 1.0 - smoothstep(0.009, 0.040, fwidth(p.x));
			float drift = sin(9.7 * dir.x + 6.8 * dir.y + 2.3 * pulse);
			float striae = sin(41.0 * dir.x - 19.0 * dir.y + 3.3 * drift)
					* sin(53.0 * dir.y + 27.0 * dir.x + 3.9 * pulse);
			float column = exp(-r2 * (11.5 + detail * (0.77 * striae + 0.48 * drift)));
			// Three pairs of short diffraction rays, fixed to the camera.
			vec3 cross_distance = vec3(dot(p, vec2(0.34, 0.94)), dot(p, vec2(0.98, 0.20)),
					dot(p, vec2(0.67, -0.74)));
			vec3 rays = exp(-cross_distance * cross_distance * 476.0);
			float glints = dot(rays, vec3(0.49, 0.27, 0.19)) * detail * exp(-r2 * 4.6)
					* (1.0 - smoothstep(0.69, 0.98, r2));
			light += aperture * (vec3(1.04, 1.22, 1.91) * column + vec3(0.31, 0.61, 1.0) * glints);
		}
	}
	// Compatibility blends in sRGB without a subsequent HDR shoulder.
	// Compress the brightest colours before they clip to a flat disc.
	vec3 radiance = tint * light * pulse * transmission;
	if (OUTPUT_IS_SRGB) {
		radiance /= 1.0 + 0.22 * radiance;
	}
	ALBEDO = radiance;
	ALPHA = 1.0;
}
