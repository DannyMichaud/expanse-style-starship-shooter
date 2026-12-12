shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

// One surface also holds thin streaks (negative distance) and electrical
// arcs (zero UV). Their falloff comes from the profile and vertex alpha.
void fragment() {
	float x = UV.x;
	float z = UV.y;
	float energy = COLOR.a;
	vec3 light = COLOR.rgb;
	float width = max(fwidth(x), 0.001);
	if (z > 0.0) {
		// The narrow white trace dies first. The remaining violet light
		// disperses unevenly, especially near the beginning of the path.
		float t = 1.0 - energy;
		float phase = z * 0.013 - 4.3 * t;
		float ripple = sin(phase * 0.43) * 0.52 + sin(phase + 1.3) * 0.3
			+ sin(phase * 2.71 - 1.7 * t) * 0.18;
		float r = x - ripple * t * 0.22;
		float mist = exp2(-8.5 * r*r) * (0.83 + 0.17 * ripple);
		float strand = r + (0.13 + 0.08 * ripple) * sin(phase * 0.71);
		float fringe = exp2(-160.0 * strand*strand);
		// Conserve the flux of a core narrower than a screen pixel.
		float sigma = 0.052 + 0.031 * t;
		float blur = sqrt(sigma*sigma + 0.16 * width*width);
		float core = exp2(-x*x / (blur*blur)) * sigma / blur;
		light *= mist * 0.76 + fringe * 0.19 + 1.32 * exp2(-53.0 * r*r);
		light += vec3(1.5, 1.84, 2.05) * core * (0.7 + energy * 3.0);
		energy *= energy * (1.0 - smoothstep(0.72, 1.0, abs(x)));
		energy *= smoothstep(0.0, 35.0 + t*t * 4200.0, z);
	} else {
		energy *= 1.0 - smoothstep(0.14, 1.0, abs(x));
	}
	ALBEDO = light;
	ALPHA = energy;
}
