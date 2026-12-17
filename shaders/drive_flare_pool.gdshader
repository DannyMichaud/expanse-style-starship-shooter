shader_type spatial;
// MultiMesh-batched nozzle glow and lens flare (identical to drive_flare.gdshader,
// using INSTANCE_CUSTOM = vec4(tint.rgb, source_phase) so all ships batch into 1 draw).
render_mode blend_add, unshaded, cull_disabled, shadows_disabled, depth_draw_never, skip_vertex_transform;

global uniform float battle_now;
uniform sampler2D glow : source_color, filter_linear, repeat_disable;
uniform sampler2D flow : repeat_enable, filter_linear_mipmap;

varying flat vec4 inst_tint_phase;
varying flat float transmission;
varying flat float streak;
varying flat float aperture;
varying flat float field;
varying flat float pulse;
varying flat vec2 projected_axis;

void vertex() {
	vec3 tint = INSTANCE_CUSTOM.rgb;
	float source_phase = INSTANCE_CUSTOM.a;
	inst_tint_phase = INSTANCE_CUSTOM;
	vec2 sz = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	vec3 aft = normalize(MODELVIEW_MATRIX[2].xyz);
	float distance_to_eye = max(0.01, length(center));
	vec3 to_eye = -center / distance_to_eye;
	float cosine = dot(aft, to_eye);
	vec3 tangent = aft - cosine * to_eye;
	projected_axis = vec2(tangent.x, -tangent.y);
	streak = step(2.0 * sz.y, sz.x);
	aperture = smoothstep(0.82, 0.995, cosine) * smoothstep(2.0, 6.15, tint.b);
	transmission = mix(0.74 * smoothstep(-0.05, 0.73, cosine),
		0.34 * smoothstep(0.67, 0.99, cosine), streak);
	if (streak < 0.5) {
		float throttle = (tint.b / 6.1908 - 0.45) / 0.85;
		float phase = fract(0.37 + source_phase * 0.618034);
		transmission *= smoothstep(0.01, 0.078 + 0.214 * phase, throttle);
	}
	float diameter = sz.x;
	field = 1.0 + (1.0 - streak) * 1.11 * aperture;
	sz *= field;
	if (streak > 0.5) {
		diameter = 15.0 * sz.y;
		sz *= vec2(0.72, 4.7);
	}
	float shift = min(0.8, 1.21 * smoothstep(0.89, 0.978, cosine) * diameter / distance_to_eye);
	center *= 1.0 - shift;
	sz *= 1.0 - shift;
	pulse = 1.0 + 0.097 * sin(battle_now * 14.9 + source_phase * 4.2)
			+ 0.064 * sin(battle_now * 23.1 + source_phase * 13.4 + to_eye.y * 41.0);
	if (transmission <= 0.0) {
		sz = vec2(0.0);
	}
	VERTEX = center + vec3(VERTEX.xy * sz, 0.0);
}

void fragment() {
	vec3 tint = inst_tint_phase.rgb;
	float source_phase = inst_tint_phase.a;
	vec2 p = 2.0 * UV - 1.0;
	vec3 light;
	if (streak > 0.5) {
		float x = abs(p.x);
		float y2 = p.y * p.y;
		float fan = exp(-x * x * 26.0 - y2 * 6.3);
		float ghost = exp(-y2 * 79.0 - x * 7.2) * (1.0 - smoothstep(0.44, 0.78, x));
		float glint = exp(-y2 * 242.0 - x * 13.0);
		light = vec3(0.63, 0.49, 0.34) * fan + vec3(0.18, 0.32, 0.41) * ghost
				+ vec3(2.7, 1.9, 1.3) * glint;
	} else {
		p *= field;
		float r2 = dot(p, p);
		float core = exp(-r2 * 334.0);
		float scatter = texture(glow, 0.5 * p + 0.5).a;
		float halo = scatter * (0.17 + 0.29 * scatter);
		light = vec3(0.44, 0.72, 1.0) * halo
				+ vec3(1.14, 0.97, 0.79) * core * (0.39 + 0.60 * aperture);
		if (aperture > 0.0) {
			float detail = 1.0 - smoothstep(0.009, 0.040, fwidth(p.x));
			vec2 plume = p - 2.94 * projected_axis;
			vec2 path = plume * inversesqrt(0.056 + dot(plume, plume));
			float age = log(1.0 + 13.0 * r2);
			vec2 stream = vec2(source_phase, age * 0.037) - battle_now * vec2(0.023, 0.105);
			float drift = texture(flow, path * 0.11 + stream).r - 0.5;
			float wisp = texture(flow, path * 0.41 + 0.07 * drift + stream * 1.39).r - 0.5;
			float eddy = clamp(1.0 + detail * (1.86 * drift + 1.11 * wisp), 0.16, 2.05);
			float flare = 1.0 / (1.0 + 34.0 * r2);
			float column = 0.0;
			for (int i = 0; i < 4; ++i) {
				float d = float(i) * 0.56;
				vec2 q = p - d * projected_axis;
				column += exp(-dot(q,q) * (78.0 - 34.0 * d)) * (1.0 - 0.38 * d);
			}
			float port = smoothstep(-0.028, 0.072, dot(p, projected_axis));
			float inner = 1.0 - smoothstep(0.0, 0.17, r2);
			column = (0.56 * column + 0.62 * flare * flare) * eddy;
			float lobe = texture(flow, vec2(source_phase, 0.12) + plume * 0.057 + stream * 0.42).r;
			float veil = exp(-dot(plume, plume) * 2.23);
			vec2 downstream = p - 5.7 * projected_axis;
			float spill = exp(-dot(downstream, downstream) * 4.25);
			column += (0.007 + 0.117 * smoothstep(0.19, 0.82, lobe) * eddy * eddy)
					* (0.39 * veil + 1.65 * spill);
			column *= mix(0.52 + port * 0.67, 1.0, inner);
			column *= 1.0 - smoothstep(0.61, 0.98, r2 / (field * field));
			vec3 cross_distance = vec3(dot(p, vec2(0.34, 0.94)), dot(p, vec2(0.98, 0.20)),
					dot(p, vec2(0.67, -0.74)));
			vec3 rays = exp(-cross_distance * cross_distance * 970.0);
			float glints = dot(rays, vec3(0.12, 0.065, 0.045)) * detail * exp(-r2 * 6.1)
					* (1.0 - smoothstep(0.69, 0.98, r2));
			light += aperture * (vec3(1.08, 1.63, 2.48) * column + vec3(0.41, 0.72, 1.0) * glints);
		}
	}
	vec3 radiance = tint * light * pulse * transmission;
	if (OUTPUT_IS_SRGB) {
		radiance /= 1.0 + 0.22 * radiance;
	}
	ALBEDO = radiance;
	ALPHA = 1.0;
}
