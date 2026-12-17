shader_type spatial;
// Projectile tracer streak flown on the GPU. Each MultiMesh instance holds a
// round's launch data: origin = position at time t0, basis x = velocity,
// basis y = velocity relative to the shooter, INSTANCE_CUSTOM.r = t0 and .g = 1
// while the round lives (0 = free slot).
// Rounds fly straight, so the CPU writes an instance only when a round is
// fired or removed; the streak is stretched and thickened with camera
// distance so it stays visible at any range. A streak trails its round along
// the barrel's direction (velocity relative to the shooter): that is the line
// a burst's rounds form at any instant, while their velocity in the battle
// frame points well off it whenever the shooter is moving.
render_mode blend_add, unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

global uniform float battle_now;   // battle time of the rendered frame
uniform vec4 color : source_color = vec4(1.0);
uniform float min_width = 0.35;
uniform float width_per_m = 0.0011;
uniform float min_length = 18.0;
uniform float length_per_m = 0.012;
uniform float far_fade_start = 0.0;
uniform float far_fade_end = 0.0;

// One quad covers the line and its two caps. Distances in the fragment
// shader are in apparent radii, so a head-on view resolves to a round spot.
varying vec2 q;
varying vec2 profile;

void vertex() {
	vec3 v = MODEL_MATRIX[0].xyz;
	if (INSTANCE_CUSTOM.g < 0.5 || dot(v, v) < 1.0) {
		VERTEX = vec3(0.0, 0.0, 1.0);
		q = vec2(0.0);
		profile = vec2(0.0);
	} else {
		vec3 p = MODEL_MATRIX[3].xyz + v * (battle_now - INSTANCE_CUSTOM.r);
		vec3 c = (VIEW_MATRIX * vec4(p, 1.0)).xyz;
		float d = length(c);
		vec3 eye = d > 0.001 ? c / d : vec3(0.0, 0.0, -1.0);
		vec3 u = MODEL_MATRIX[1].xyz;
		vec3 dir = mat3(VIEW_MATRIX) * normalize(dot(u, u) > 1.0 ? u : v);
		vec3 side = cross(eye, dir);
		float projected = length(side);
		if (projected > 0.0001) {
			side /= projected;
		} else {
			vec3 up = abs(eye.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
			side = normalize(cross(eye, up));
		}
		// A small, stable spread in exposure breaks up repeated dashes
		// in crossfire. No frame noise and no new per-instance uploads.
		vec3 seed = fract(vec3(float(INSTANCE_ID), INSTANCE_CUSTOM.r, float(INSTANCE_ID)) * vec3(0.1031, 0.11369, 0.13787));
		seed += dot(seed, seed.yzx + 19.19);
		vec3 variation = fract((seed.xxy + seed.yzz) * seed.zyx);
		float heat = variation.x * variation.x;
		float r = max(min_width, d * width_per_m) * (0.65 + 0.31 * variation.y + 0.17 * heat);
		float l = max(min_length, d * length_per_m) * mix(0.68, 1.90, variation.z);
		vec2 corner = VERTEX.xy * 2.0;
		float offset = (VERTEX.y - 0.5) * l;
		float dist_fade = far_fade_end > 0.0 ? (1.0 - smoothstep(far_fade_start, far_fade_end, d)) : 1.0;
		q = vec2(corner.x, corner.y + offset * projected / r);
		profile = vec2(l * projected / r, (0.017 + 1.32 * heat * heat) * dist_fade);
		VERTEX = c + dir * offset + (side * corner.x + cross(side, eye) * corner.y) * r;
	}
}

void fragment() {
	float along = clamp(1.0 + min(q.y, 0.0) / max(1.0, profile.x), 0.0, 1.0);
	float cap = max(0.0, max(q.y, -q.y - profile.x));
	float r2 = q.x * q.x + cap * cap;
	float footprint = fwidth(q.x);
	float blur = 0.055 + 0.09 * footprint * footprint;
	float filament = exp2(-r2 / blur) * sqrt(0.055 / blur);
	float glow = exp2(-4.8 * r2);
	float nose = exp2(-9.0 * q.x * q.x - 5.0 * q.y * q.y);
	float fade = along * (0.46 + 0.54 * along);
	vec3 amber = color.rgb * mix(vec3(1.0, 0.58, 0.21), vec3(1.0), along);
	ALBEDO = (amber * (1.95 * filament + 0.42 * glow) * fade
			+ vec3(2.92, 2.64, 2.18) * (0.12 + 0.88 * profile.y) * nose) * profile.y;
	ALPHA = color.a * (1.0 - smoothstep(0.63, 1.0, r2));
}
