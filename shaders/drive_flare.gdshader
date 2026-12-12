shader_type spatial;
// Hardware-instanced nozzle glow and lens flare. Both use the same
// camera-facing unit quad and material so the renderer can batch them.
render_mode blend_add, unshaded, cull_disabled, shadows_disabled, depth_draw_never, skip_vertex_transform;

global uniform float battle_now;
uniform sampler2D glow : source_color, filter_linear, repeat_disable;
uniform sampler2D flow : repeat_enable, filter_linear_mipmap;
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
	// Both images start at the column root. Slide along the sightline,
	// with the same angular size, to clear the rim when looking into it.
	float diameter = sz.x;
	if (streak > 0.5) {
		diameter = 15.0 * sz.y;
		sz *= vec2(0.72, 4.7);
	}
	float shift = min(0.8, 0.32 * smoothstep(0.75, 0.97, cosine) * diameter / distance_to_eye);
	center *= 1.0 - shift;
	sz *= 1.0 - shift;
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
		float core = exp(-r2 * 192.0);
		float scatter = texture(glow, UV).a;
		float halo = scatter * (0.35 + 0.45 * scatter);
		light = vec3(0.44, 0.72, 1.0) * halo
				+ vec3(1.14, 0.97, 0.79) * core * (0.39 + 0.60 * aperture);
		if (aperture > 0.0) {
			// Carry the turbulent edge of the plume across the end view.
			// Shear the two layers independently to avoid fixed sunbursts.
			float detail = 1.0 - smoothstep(0.009, 0.040, fwidth(p.x));
			vec2 path = p * inversesqrt(0.24 + 0.62 * r2);
			float drift = texture(flow, path * 0.27 + battle_now * vec2(0.16, -0.10)).r - 0.5;
			float wisp = texture(flow, path * 0.83 + 0.11 * drift - battle_now * vec2(0.19, 0.12)).r - 0.5;
			// A compact aperture and a long low-energy scattering tail.
			// The broad component falls continuously across the liner
			// even when the source itself is smaller than a pixel.
			float flare = 1.0 / (1.0 + 37.0 * r2);
			float column = 0.82 * exp(-r2 * (72.0 + detail * (25.0 * drift + 15.0 * wisp)))
					+ 0.85 * flare * flare * (1.0 + detail * (0.75 * drift + 0.26 * wisp))
					* (1.0 - smoothstep(0.53, 0.99, r2));
			// Three pairs of short diffraction rays, fixed to the camera.
			vec3 cross_distance = vec3(dot(p, vec2(0.34, 0.94)), dot(p, vec2(0.98, 0.20)),
					dot(p, vec2(0.67, -0.74)));
			vec3 rays = exp(-cross_distance * cross_distance * 970.0);
			float glints = dot(rays, vec3(0.12, 0.065, 0.045)) * detail * exp(-r2 * 6.1)
					* (1.0 - smoothstep(0.69, 0.98, r2));
			light += aperture * (vec3(1.57, 1.73, 2.32) * column + vec3(0.31, 0.61, 1.0) * glints);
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
