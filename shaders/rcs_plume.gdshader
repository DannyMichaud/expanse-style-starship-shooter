shader_type spatial;
// Cold-gas RCS. One sleeve per port, local +Y from throat to exhaust.
// INSTANCE_CUSTOM: intensity, port seed, rated length and flare radius (m).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

global uniform float battle_now;
uniform sampler2D flow : repeat_enable, filter_linear_mipmap;

varying float along;
varying vec3 axis_view;
varying vec3 radial_view;
varying vec3 jet;

void vertex() {
	float power = INSTANCE_CUSTOM.r;
	float seed = INSTANCE_CUSTOM.g;
	float reach = INSTANCE_CUSTOM.b;
	float flare = INSTANCE_CUSTOM.a;
	along = VERTEX.y;
	axis_view = MODELVIEW_MATRIX[1].xyz;
	radial_view = MODELVIEW_MATRIX[0].xyz * VERTEX.x + MODELVIEW_MATRIX[2].xyz * VERTEX.z;
	// Collapse idle ports without fragment discard or separate draw calls.
	if (power < 0.01) {
		VERTEX = vec3(0.0);
		jet = vec3(0.0);
	} else {
		float rate = 1.19 + 0.43 * fract(seed * 1.09) - 0.45 * smoothstep(3.0, 24.0, reach);
		float clock = battle_now * rate;
		float pulse = sin(clock * 18.0 + seed * 23.0) * sin(clock * 5.0 - seed);
		// Under lighter demand the jet opens sooner and loses coherence.
		float extension = 1.14 + 0.13 * fract(seed * 0.47) + 0.05 * pulse;
		VERTEX.y *= reach * mix(0.30, extension, power);
		VERTEX.xz *= flare * mix(1.34, 1.06, power) * (0.94 + 0.14 * fract(seed * 1.8));
		jet = vec3(power * (1.0 + 0.08 * pulse), seed, clock);
	}
}

void fragment() {
	// Project perpendicular to the jet. At end-on angles the projected
	// width collapses, so resolve the round throat and its expanding rim.
	vec3 across = cross(axis_view, VIEW);
	float width = length(across);
	float radius = mix(0.12, 1.0, along);
	float offset = dot(radial_view, across) / max(width * radius, 0.0001);
	float end_on = 1.0 - smoothstep(0.025, 0.32, width);
	float r = mix(abs(offset), length(radial_view), end_on);
	float edge = 1.0 - smoothstep(0.58, 0.92, r);
	vec2 path = vec2(along * 0.42 - jet.z * 0.36, jet.y + offset * 0.34);
	float gas = texture(flow, path).r;
	float threads = texture(flow, path * vec2(1.83, 2.56) + vec2(jet.z * 0.24, gas * 0.08)).r;
	float mist = gas * (0.51 + 1.31 * threads);
	float density = exp(-r * r * (3.2 + jet.x * 1.6));
	float fade = (1.0 - along) * (1.0 - along);
	float throat = exp(-along * 13.0 - r * r * 9.0);
	vec3 vapor = vec3(0.46, 0.61, 0.78) * density * (0.18 + 0.59 * mist);
	vec3 core = vec3(0.87, 0.94, 1.0) * throat * (0.52 + 0.33 * gas);
	// Across the jet the near wall represents the whole column. The
	// far wall can pass behind a curved hull, leaving a triangular
	// shadow if both walls contribute the same light. End-on, retain
	// both sides as the camera looks into the open end of the sleeve.
	float column = mix(FRONT_FACING ? 2.0 : 0.0, 1.0, end_on);
	ALBEDO = (vapor + core) * edge * fade * jet.x * column;
	ALPHA = 1.0;
}
