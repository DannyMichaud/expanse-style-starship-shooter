shader_type spatial;
// Cold-gas RCS. One sleeve per port, local +Y from throat to exhaust.
// INSTANCE_CUSTOM: intensity, port seed, rated length and flare radius (m).
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled;

global uniform float battle_now;
uniform sampler2D flow : repeat_enable, filter_linear_mipmap;

varying float along;
varying vec3 axis_view;
varying vec3 radial_view;
varying flat vec3 jet;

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
		float extension = 0.95 + 0.28 * fract(seed * 0.47) + 0.04 * pulse;
		VERTEX.y *= reach * mix(0.33, extension, power);
		VERTEX.xz *= flare * mix(1.83, 1.48, power) * (0.92 + 0.18 * fract(seed * 1.8));
		jet = vec3(power * (1.0 + 0.12 * pulse), seed, clock);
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
	float edge = 1.0 - smoothstep(0.63, 0.94, mix(abs(offset), length(radial_view), end_on));
	// Short packets expand as they leave the port. The leading edge
	// and turbulent flanks travel together, with a slower outer mist.
	float drift = along * 0.19 - jet.z * 0.52;
	float spread = smoothstep(0.03, 0.48, along);
	float packet = texture(flow, vec2(drift, jet.y)).r - 0.5;
	vec2 path = vec2(drift + 0.024 * offset * offset, jet.y + 0.18 * offset);
	float gas = texture(flow, path).r - 0.5;
	float threads = texture(flow, path * vec2(1.86, 2.17) + vec2(jet.z * 0.19, gas * 0.09)).r;
	float shift = spread * (0.27 * packet + 0.16 * gas);
	float r = mix(abs(offset - shift), length(radial_view), end_on);
	float mist = smoothstep(0.04, 0.92, threads + 0.61 * gas + 0.44 * packet);
	float density = exp(-r * r * (5.6 - 1.9 * spread + jet.x));
	float fade = (1.0 - along) * (1.0 - along);
	float throat = exp(-along * 17.0 - r * r * 12.0);
	float vapor = density * mix(0.43 + 0.34 * gas, 0.11 + 0.65 * mist * mist, spread);
	// Across the jet the near wall represents the whole column. The
	// far wall can pass behind a curved hull, leaving a triangular
	// shadow if both walls contribute the same light. End-on, retain
	// both sides as the camera looks into the open end of the sleeve.
	float column = mix(FRONT_FACING ? 2.0 : 0.0, 1.0, end_on);
	float weight = edge * fade * jet.x * column;
	vec3 scatter = vec3(0.54, 0.63, 0.72) * vapor + vec3(0.78, 0.88, 1.0) * throat;
	ALBEDO = scatter * weight;
	ALPHA = min(0.65, (0.61 * vapor + 0.12 * throat) * weight);
}
