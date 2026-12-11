// Epstein drive & torpedo fusion torch plume.
// Mesh is a unit-height cone along local Y (y = +0.5 at the nozzle, -0.5 at the tail).
global uniform float battle_now;

uniform vec3 core_color : source_color = vec3(0.90, 0.96, 1.0);
uniform vec3 edge_color : source_color = vec3(0.24, 0.48, 1.0);
uniform float pinch_strength = 0.38;

#ifdef INSTANCED_TORCH
uniform sampler2D flow : repeat_enable, filter_linear_mipmap;
// intensity, throttle, damage, seed
instance uniform vec4 params = vec4(1.0, 1.0, 0.0, 0.0);
#else
uniform float intensity = 1.0;
// Colour the plume cools to toward its tail, blended in by tail_mix (0 = off).
uniform vec3 tail_color : source_color = vec3(0.24, 0.48, 1.0);
uniform float tail_mix = 0.0;
uniform float throttle : hint_range(0.0, 1.5) = 1.0;
uniform float damage : hint_range(0.0, 1.0) = 0.0;
uniform float seed = 0.0;
#endif

varying float along;
varying vec2 radial;
varying vec3 radial_view;
varying vec3 axis_view;

void vertex() {
	along = clamp(0.5 - VERTEX.y, 0.0, 1.0); // 0 at nozzle, 1 at tail
	radial = VERTEX.xz;
	axis_view = normalize(MODELVIEW_MATRIX[1].xyz);
	radial_view = normalize(MODELVIEW_MATRIX[0].xyz) * VERTEX.x + normalize(MODELVIEW_MATRIX[2].xyz) * VERTEX.z;
#ifdef INSTANCED_TORCH
	float throttle = params.y;
	float damage = params.z;
	float seed = params.w;
#endif
	// Subtle magnetic-bottle pinch shimmer & shock diamonds along the cone.
	float t = battle_now;
	float pinch_wave = sin(along * 26.0 - t * 52.0 + seed * 17.0) * 0.045
		+ sin(along * 44.0 - t * 88.0 + seed * 31.0) * 0.02;
	float neck = mix(0.86, 1.04, smoothstep(0.0, 0.24, along));
	float dmg_jitter = damage * 0.14 * sin(t * 63.0 + along * 14.0 + seed * 11.0) * sin(t * 29.0 + seed * 5.0);
	float rad_mod = neck * (1.0 + pinch_wave * pinch_strength * (0.4 + 0.6 * throttle) * (1.0 - along * 0.45) + dmg_jitter);
	VERTEX.x *= rad_mod;
	VERTEX.z *= rad_mod;
}

void fragment() {
#ifdef INSTANCED_TORCH
	float intensity = params.x;
	float throttle = params.y;
	float damage = params.z;
	float seed = params.w;
#endif
	float angle_rad = atan(radial.y, radial.x + 1e-6);
	float t = battle_now;
	// Integrate a hot filament and a cooler envelope across the projected
	// cone. The distance from the projected axis is independent of the
	// mesh's longitudinal scale and continuous around the circumference.
	vec3 across = cross(VIEW, axis_view);
	float width = max(length(across), 0.001);
	float offset = dot(normalize(radial_view), across) / width;
	float a = clamp(along, 0.0, 1.0);
	float roll = sin(a * 25.0 - t * 19.0 + seed) * 0.025;
	float r2 = (offset + roll) * (offset + roll);
	float f2 = max(0.0, 1.0 - r2);
	float core_tight = exp(-r2 * (12.0 + 28.0 * a));
	float core_mid = exp(-r2 * 5.4);

	// Seamless angular + axial plasma turbulence streaming out of the magnetic nozzle.
	float s1 = sin(a * 18.0 - t * 40.0 + seed * 13.0 + cos(angle_rad * 3.0 + seed) * 1.25);
	float s2 = sin(a * 34.0 - t * 72.0 - seed * 7.0 + sin(angle_rad * 5.0 - seed * 2.0) * 1.0);
	float turb = mix(0.72, 1.32, (0.5 + 0.5 * s1) * 0.6 + (0.5 + 0.5 * s2) * 0.4);
	// Magnetic pinch shock diamonds strongest in the first half of the plume.
	float diamond = 1.0 + 0.28 * pinch_strength * exp(-a * 3.8) * cos(a * 34.0 - t * 32.0 + seed * 9.0);

	// Incandescent nozzle throat glow right at the bell exit lip.
	float th = a * 23.0;
	float throat = exp(-th * th);
	// Smoothly zero out before the geometric cone end so no cut-off edge ever shows.
	float tip_kill = (1.0 - smoothstep(0.72, 1.0, a));
	float core_len = exp(-a * 4.7) * (1.0 - smoothstep(0.43, 1.0, a));
	float fade = pow(max(1.0 - a, 1e-5), 2.15) * tip_kill;

	// Drive damage sputtering: erratic magnetic containment dips + hot liner orange-amber flashes.
	float sputter = 1.0;
	float dmg_amber = 0.0;
	if (damage > 0.02) {
		float w1 = sin(t * 23.0 + seed * 19.0) * sin(t * 41.0 + seed * 7.0);
		float w2 = sin(t * 71.0 + a * 9.0 + seed * 3.0);
		float dip = smoothstep(0.15, 0.85, (w1 * 0.6 + w2 * 0.4) * 0.5 + 0.5);
		sputter = mix(1.0, mix(0.18, 1.25, dip), clamp(damage * 1.15, 0.0, 1.0));
		dmg_amber = damage * clamp(0.5 + 0.5 * sin(a * 14.0 - t * 47.0 + seed * 29.0), 0.0, 1.0) * (1.0 - core_tight);
	}

	// Fade the grazing edge of both faces. Keep the white filament much
	// narrower than the blue halo so the bell reads even at full burn.
	float streams = 0.8 + 0.2 * sin(angle_rad * 21.0 + s1 + a * 8.0 - t * 17.0);
	vec3 sheath = mix(edge_color, core_color, 0.18 * core_mid) * f2 * f2 * (0.17 + 0.57 * core_mid) * turb * streams;
	vec3 filament = mix(core_color, edge_color, smoothstep(0.05, 0.72, a)) *
		(core_tight * core_len * (1.7 + 1.25 * throttle) * diamond);
	vec3 throat_glow = mix(edge_color, vec3(1.0, 0.99, 1.0), 0.78) * throat * f2 * (0.6 + 0.75 * core_mid) * (0.7 + 0.5 * throttle);

#ifdef INSTANCED_TORCH
	// A fast internal stream and a slower, streaked shear layer. The two
	// surfaces of the cone sample different parcels of the same field.
	vec2 section = normalize(radial + vec2(0.00001));
	vec2 path = vec2(a * 0.88 - t * 0.71, a * 0.13 + seed) + section * vec2(0.027, 0.13);
	float coarse = texture(flow, path).r;
	float fine = texture(flow, path * 2.4 + vec2(t * 0.73, coarse * 0.068)).r;
	float gas = clamp(0.67 * coarse + 0.33 * fine, 0.0, 1.0);
	float mixing = smoothstep(0.012, 0.19, a);
	float curl = abs(offset) + (gas - 0.5) * (0.12 + 0.36 * a);
	float tendril = exp(-pow(abs(curl - 0.53) * 7.0, 2.0));
	sheath *= mix(0.8, 0.18 + gas * gas * 3.9, mixing);
	sheath += edge_color * tendril * (0.09 + gas * gas) * f2 * mixing;
	filament *= (0.64 + 0.6 * gas) * mix(1.0, 0.48, mixing);
	throat_glow *= 0.75 + 0.48 * fine;
#endif
	vec3 col = (sheath * fade + filament + throat_glow);
	// When looking straight down the axis the near wall hides the far
	// side. Prevent the entire expanding cylinder turning white.
	col *= mix(0.16 + 0.84 * throat, 1.0, smoothstep(0.0, 0.17, width));
#ifndef INSTANCED_TORCH
	if (tail_mix > 0.001) {
		vec3 cooled = tail_color * f2 * (0.65 + 1.5 * core_mid) * fade * turb;
		col = mix(col, cooled, clamp(a * tail_mix, 0.0, 1.0));
	}
#endif
	if (dmg_amber > 0.001) {
		col = mix(col, vec3(1.0, 0.48, 0.14) * (1.2 + core_mid) * f2 * fade, clamp(dmg_amber * 0.65, 0.0, 0.75));
	}

	ALBEDO = col * intensity * sputter;
	ALPHA = 1.0;
}
