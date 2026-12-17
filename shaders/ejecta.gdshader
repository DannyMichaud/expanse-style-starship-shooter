shader_type spatial;
// Back faces remain visible from inside a blast. Stop at the first opaque
// surface so a hull only intercepts the material behind it.
render_mode unshaded, blend_add, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler3D plasma_noise : repeat_enable, filter_linear;
uniform vec3 color : source_color = vec3(1.0, 0.64, 0.28);
uniform float progress;
uniform float seed;
uniform vec3 jet_axis = vec3(0.0);
uniform vec3 secondary = vec3(0.0);
// Fraction of the burn with a blue plasma core. Negative for small impact jets.
uniform float ion_time = -1.0;
varying vec3 center;
varying float radius;

void vertex() {
	center = MODELVIEW_MATRIX[3].xyz;
	radius = length(MODELVIEW_MATRIX[0].xyz);
}

// Gas escapes a narrow opening with a spread of velocities. The base
// empties first and the fast, dilute tip gets progressively cooler.
float jet_distance(vec3 p, vec3 axis, float t) {
	float z = dot(p, axis);
	float width = 0.115 + 0.26 * max(z, 0.0) + 0.09*t;
	vec3 side = (p - z*axis) / width;
	float axial = (z - 0.36 - t*0.42) * 1.54;
	return dot(side,side) + axial*axial;
}

void fragment() {
	vec3 ray = -VIEW;
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, depth));
	vec4 scene = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float limit = -scene.z / max(scene.w * VIEW.z, 0.000001);
	// Analytic chord keeps the sampling lattice independent of the
	// triangles on the low-poly sphere used for rasterization.
	float mid = dot(center, ray);
	vec3 foot = (mid * ray - center) / radius;
	float chord = radius * sqrt(max(0.0, 1.0 - dot(foot,foot)));
	float start = max(0.0, mid - chord);
	float extent = (min(mid + chord, limit) - start) / radius;
	if (extent <= 0.0) { discard; }

	float t = progress;
	bool impact = ion_time < 0.0;
	bool jets = dot(jet_axis, jet_axis) > 0.5;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	int steps = impact ? 5 : 10;
	#else
	int steps = impact ? 8 : 18;
	#endif
	// Distant events only span a few pixels. Keep the same optical depth.
	if (radius * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y < mid * 48.0) {
		steps = min(steps, 7);
	}
	float ds = extent / float(steps);
	vec3 stride = mat3(INV_VIEW_MATRIX) * ray * ds;
	vec3 p = mat3(INV_VIEW_MATRIX) * ((start * ray - center) / radius) + stride * 0.5;
	vec3 flux = vec3(0.0);
	float transmission = 1.0;
	float ion = 1.0 - smoothstep(0.44 * ion_time, max(ion_time, 0.001), t);
	float cooling = smoothstep(0.14, 0.94, t);
	for (int i = 0; i < steps; i++) {
		vec3 v = p;
		p += stride;
		float boundary = length(v);
		float r = boundary * (jets ? 1.48 : 1.22);
		vec3 q = v;
		if (jets) {
			float a = jet_distance(v, jet_axis, t);
			float b = impact ? 8.0 : jet_distance(v, secondary, t) * 1.35;
			float jet = sqrt(min(a,b));
			vec3 axis = a < b ? jet_axis : secondary;
			float stream = impact ? 1.0 : smoothstep(-0.12, 0.18, r - jet);
			q += stream * (v * 1.1 - axis * (dot(v,axis) * 1.47 + t * 0.38));
			r = impact ? jet : min(r, jet);
		}
		if (r > 1.28 || boundary > 0.96) { continue; }

		// Sample in the expanding material frame. Stretch outer eddies along
		// their flight paths, then advect the finer curls through those folds.
		q *= 0.93 / (0.65 + 0.56 * boundary + 0.14 * t);
		q += vec3(seed, 2.7 * seed, seed - t * 0.12);
		float f = textureLod(plasma_noise, q, 0.0).r - 0.5;
		float g = textureLod(plasma_noise, q.yzx * 2.83 + 0.31*f + t * 0.11, 0.0).r - 0.5;
		float folds = 1.31*f + 0.63*g;
		// As the gas thins, the last glowing material collects along
		// stretched sheets instead of fading as a uniformly lit sphere.
		float ridge = 1.0 - smoothstep(0.0, 0.115, abs(g + 0.57*f));
		folds += cooling * (0.32*ridge - 0.12);
		float heat = clamp(1.08 - r + folds - 0.52*cooling, 0.0, 1.0);
		float density = smoothstep(0.035, 0.44, heat) * (1.0 - smoothstep(0.68, 0.96, boundary));
		density *= 1.0 - smoothstep(0.95, 1.28, r);
		// Hotter pockets remain incandescent after the surrounding gas has
		// dispersed. A thin outer layer absorbs some of the core emission.
		float white = smoothstep(0.58, 1.0, heat) * (1.0 - cooling);
		vec3 steel = mix(vec3(1.0, 0.019, 0.001), color, smoothstep(0.18, 0.77, heat) * (1.0 - cooling));
		steel = mix(steel, vec3(1.0, 0.82, 0.45), white);
		float plasma = ion * smoothstep(0.20, 0.63, heat + 0.13 - boundary * 0.39);
		vec3 blue = mix(vec3(0.009, 0.235, 1.0), vec3(0.72, 0.93, 1.0), white * white * white * 0.67);
		float emission = 0.18 + heat * heat * (4.1 + 6.8*white + plasma * 3.2);
		flux += mix(steel, blue, plasma) * (emission * density * ds * transmission);
		transmission *= max(0.0, 1.0 - density * ds * 0.87);
	}
	float fade = (1.0 - t) * (1.0 - 0.77*t);
	// When engulfed, compensate exposure for a frame full of hot gas.
	float exposure = mix(0.23, 1.0, smoothstep(0.36, 1.62, length(center) / radius));
	flux *= fade * (impact ? 1.3 : 2.45) * exposure;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// Compatibility blends into a display-referred buffer.
	flux = pow(flux / (1.0 + flux), vec3(0.66));
	#endif
	ALBEDO = flux;
	ALPHA = 1.0;
}
