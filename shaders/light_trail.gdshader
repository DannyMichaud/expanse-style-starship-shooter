shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

global uniform float battle_now;
varying float wake_age;

void vertex() {
	// Subtract before interpolation to retain precision late in a battle.
	wake_age = (battle_now - UV2.y) - UV2.x;
}

// Streaks use -1, arcs run from -2 to -3 and long wakes use metres.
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
		// Unlike the flash, the wake stays in world space. Let the
		// oldest segment go dark first as the hull overtakes it.
		float tail = 1100.0 * t * smoothstep(0.015, 0.225, t);
		energy *= smoothstep(tail, tail + 35.0 + t * (940.0 + 2800.0 * t), z);
	} else if (z < -1.5) {
		float along = -2.0 - z;
		float heat = smoothstep(0.0, 0.18, along) * (1.0 - smoothstep(0.66, 1.0, along));
		float sigma = sqrt(0.0036 + 0.15 * width * width);
		float thread = exp2(-x*x / (sigma * sigma)) * 0.06 / sigma;
		float air = exp2(-x*x * 5.9) * (1.0 - smoothstep(0.65, 1.0, abs(x)));
		light = light * air * 0.28 + mix(light, vec3(1.0), 0.68) * thread * 3.7;
		energy *= heat;
	} else {
		energy *= 1.0 - smoothstep(0.14, 1.0, abs(x));
	}
	// A live ribbon stops beneath the moving core even on frames between
	// ticks. Feather the last half-width, with a one-pixel minimum. Arcs,
	// barrel heat and stationary impact endpoints carry a negative time.
	if (UV2.x >= 0.0) {
		float feather = fwidth(wake_age) / min(width, 1.0);
		energy *= smoothstep(0.0, max(feather, 1e-7), wake_age);
	}
	ALBEDO = light;
	ALPHA = energy;
}
