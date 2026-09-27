// A torpedo's drive wake: the glowing exhaust it leaves along its path, laid
// in straight segments between samples of its position (Torpedo.WAKE_STEP
// apart). A sample drifts with the launching ship's velocity, so the wake
// traces the path as seen from the fleets rather than streaming off along
// their common motion. Each segment is a camera-facing ribbon thickened with
// camera distance (like the tracers), white-hot where fresh and cooling to
// orange as it fades out over its life.
render_mode blend_add, unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

global uniform float battle_now;   // battle time of the rendered frame
uniform vec3 hot : source_color = vec3(1.0, 0.95, 0.8);
uniform vec3 cool : source_color = vec3(1.0, 0.5, 0.12);
uniform float energy = 3.0;
uniform float min_width = 0.8;       // m, half-width of a fresh wake
uniform float width_per_m = 0.0016;  // of camera distance
uniform float life = 1.2;            // s: Torpedo.WAKE_LIFE

varying float wake_age;   // 0..1 of its life
varying float across;     // -1..1

// View-space position of a unit-quad corner (x across, y along: +0.5 at `b`)
// of the ribbon from `a` to `b`, whose exhaust is `age_a` / `age_b` s old;
// `k` and `x` are the corner's wake_age and across.
vec3 wake_vertex(vec3 a, float age_a, vec3 b, float age_b, vec2 corner, vec3 cam, mat4 view, out float k, out float x) {
	bool at_b = corner.y > 0.0;
	vec3 p = at_b ? b : a;
	k = clamp((at_b ? age_b : age_a) / life, 0.0, 1.0);
	x = corner.x * 2.0;
	vec3 side = cross(b - a, p - cam);
	float sl = length(side);
	side = sl > 1e-6 ? side / sl : vec3(0.0);   // degenerate (end-on or zero length): no area
	float w = max(min_width, length(p - cam) * width_per_m) * (1.0 - 0.7 * k);
	return (view * vec4(p + side * (x * w), 1.0)).xyz;
}

void fragment() {
	// Clamped: interpolation can overshoot the vertex values by an ulp, and
	// pow() of a negative is NaN, which the glow blooms into a white disc.
	float core = clamp(1.0 - abs(across), 0.0, 1.0);
	float fresh = clamp(1.0 - wake_age, 0.0, 1.0);
	vec3 col = mix(cool, hot, fresh * fresh * fresh * core);
	ALBEDO = col * (energy * pow(fresh, 1.6) * core * core);
	ALPHA = 1.0;
}
