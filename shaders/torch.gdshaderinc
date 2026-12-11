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
#ifdef INSTANCED_TORCH
varying float axis_fade;
varying float flow_time;
varying float pressure;
varying float spread;
#endif

void vertex() {
	along = clamp(0.5 - VERTEX.y, 0.0, 1.0); // 0 at nozzle, 1 at tail
	radial = VERTEX.xz;
	axis_view = normalize(MODELVIEW_MATRIX[1].xyz);
	radial_view = normalize(MODELVIEW_MATRIX[0].xyz) * VERTEX.x + normalize(MODELVIEW_MATRIX[2].xyz) * VERTEX.z;
#ifdef INSTANCED_TORCH
	float throttle = params.y;
	float damage = params.z;
	float seed = params.w;
	// Use the camera-to-bell angle for this whole cone. Per-pixel VIEW
	// points away from the axis at the frame edges when flying through
	// the exhaust, which would turn the entire viewport into a flare.
	vec3 bell = MODELVIEW_MATRIX[3].xyz + 0.5 * MODELVIEW_MATRIX[1].xyz;
	float off_axis = length(cross(bell, axis_view));
	axis_fade = smoothstep(0.062, 0.325, off_axis / max(length(bell), 0.001));
	// Recover the bell radius from the unscaled mesh at this ring.
	// Larger bells carry larger, slower features. Keep the flow clock
	// independent of throttle so a change in power never jumps the phase.
	float radius = length(radial) / mix(0.52, 1.65, along);
	float scale = smoothstep(3.0, 21.0, radius);
	vec3 nozzle = fract(vec3(0.71, 1.33, 2.51) * seed + vec3(0.29, 0.81, 0.42));
	flow_time = battle_now * (0.91 + 0.35 * nozzle.x - 0.29 * scale);
	float phase = flow_time - along * 0.87;
	float ripple = sin(phase * 5.7 + seed * 3.1) * sin(phase * 2.1 - seed * 8.3);
	pressure = nozzle.y - 0.5 + 0.36 * ripple;
	// A cooler, shorter jet loses its visible outer sheath first.
	spread = 0.47 + 0.51 * nozzle.z + 0.38 * throttle - 0.15 * pressure;
	// Scale about the nozzle plane, inside the original culling volume.
	float reach = 0.70 + 0.17 * throttle + 0.36 * pressure - 0.18 * damage;
	VERTEX.y = 0.5 - along * min(1.0, reach);
#endif
	// Subtle magnetic-bottle pinch shimmer & shock diamonds along the cone.
	float t = battle_now;
	float pinch_wave = sin(along * 26.0 - t * 52.0 + seed * 17.0) * 0.045
		+ sin(along * 44.0 - t * 88.0 + seed * 31.0) * 0.02;
	float neck = mix(0.86, 1.04, smoothstep(0.0, 0.24, along));
	float dmg_jitter = damage * 0.14 * sin(t * 63.0 + along * 14.0 + seed * 11.0) * sin(t * 29.0 + seed * 5.0);
	float rad_mod = neck * (1.0 + pinch_wave * pinch_strength * (0.4 + 0.6 * throttle) * (1.0 - along * 0.45) + dmg_jitter);
#ifdef INSTANCED_TORCH
	// The collimated jet gradually expands into a diffuse outer wake.
	rad_mod *= 0.89 + 0.15 * smoothstep(0.0, 0.09, along)
		+ (spread - 0.36) * smoothstep(0.06, 0.68, along);
#endif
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

	// Incandescent nozzle throat glow right at the bell exit lip.
	float th = a * 23.0;
	float throat = exp(-th * th);
	// Smoothly zero out before the geometric cone end so no cut-off edge ever shows.
	float tip_kill = (1.0 - smoothstep(0.72, 1.0, a));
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

	vec3 throat_glow = mix(edge_color, vec3(1.0, 0.99, 1.0), 0.78) * throat * f2 * (0.6 + 0.75 * core_mid) * (0.7 + 0.5 * throttle);

#ifdef INSTANCED_TORCH
	// Two different advection speeds pull the outer gas into long
	// streamers. Coarse eddies bend the finer filaments. The two sides
	// of the envelope sample independent slices of the same flow.
	vec2 section = normalize(radial + vec2(0.00001));
	vec2 path = vec2(a * 0.79 - flow_time * 0.63, seed + 0.18 * offset) + section * vec2(0.04, 0.14);
	float coarse = texture(flow, path).r;
	float fine = texture(flow, path * vec2(2.76, 3.11) + vec2(flow_time * 0.84, coarse * 0.08)).r;
	float wisps = texture(flow, vec2(a * 0.81 - flow_time * 0.83, seed + offset * 0.74 + 0.09 * coarse)).r;
	float gas = clamp(0.68 * coarse + 0.32 * fine, 0.0, 1.0);
	// The wind leaves the collimated core at different speeds around
	// the lip. Carry each high-density patch downstream as a streak,
	// then let it diffuse into the broader wake. Sample the axial path
	// separately so the whole cross section responds to a pressure dip.
	float pulse = texture(flow, vec2(a * 0.34 - flow_time * 0.36, seed * 0.71)).r;
	float mixing = smoothstep(0.018, 0.32, a);
	// Confined flow stays on the thrust axis. The cooler skin rolls
	// away from it in asymmetric eddies, with a different phase per bell.
	float curl = texture(flow, vec2(0.97 * a - 0.49 * flow_time, seed * 1.81)).r - 0.5;
	float wake = smoothstep(0.059, 0.64, a);
	float shroud = offset + (gas - 0.5) * (0.12 + 0.95 * a) + curl * wake * 1.21;
	float density = exp(-shroud * shroud * (5.5 - 2.8 * mixing) / spread);
	float feather = 1.0 - smoothstep(0.58, 0.96, abs(offset));
	float strands = smoothstep(0.26, 0.90, 0.73 * wisps + 0.27 * fine);
	float flux = smoothstep(0.17, 0.83, pulse + 0.24 * pressure);
	// The outer, slower strands cool first. Break the shared end plane
	// into tongues of different lengths using the advected density field.
	float reach = clamp(0.67 + 0.23 * pressure + 0.24 * flux + 0.26 * strands
		- 0.35 * abs(shroud), 0.43, 1.0);
	fade *= 1.0 - smoothstep(0.17, reach, a);
	float ion = 1.0 - smoothstep(0.017, 0.23, a);
	float lace = gas * gas * (0.35 + 2.74 * strands) * (0.52 + 1.17 * flux);
	// Dense streaks linger as the fine spray fades. Expose the dark
	// gaps between them preferentially on the cool side of the jet.
	float stream = smoothstep(0.36, 0.71, wisps + 0.26 * (coarse - 0.5));
	lace *= mix(1.0, 0.60 + 0.63 * stream, mixing);
	vec3 cool = mix(edge_color, vec3(0.064, 0.30, 0.73), 0.28 + 0.29 * flux);
	vec3 sheath = mix(cool, core_color, 0.17 * ion + 0.08 * strands) * density * feather
		* (0.070 + 0.55 * lace) * (0.42 + 0.58 * throttle);
	// A narrow hot boundary follows the edge of the confined flow.
	// Its two lines merge as soon as the jet starts to spread.
	float skin = abs(shroud) - (0.27 - 0.11 * mixing + 0.07 * (pulse - 0.5));
	sheath += mix(edge_color, core_color, 0.3) * exp(-skin * skin * 380.0)
		* (0.5 + 0.5 * strands) * ion * throttle;
	// The boundary of the white core breaks up well before the wake.
	// Keep one steady axial strand as the surrounding gas cools unevenly.
	float bell = fract(seed * 3.793 + 0.42);
	float erosion = smoothstep(0.012, 0.17, a);
	float centre = offset + (coarse - 0.5) * (0.049 + a * 0.23) + 0.16 * curl * erosion;
	float hot = exp(-centre * centre * (32.0 + 69.0 * a - 12.0 * flux + 14.0 * (1.0 - bell)));
	float heat = clamp(0.11 + 0.55 * bell + 0.36 * pressure + 0.29 * flux, 0.0, 1.0);
	float age = a * (1.0 + erosion * (0.49 - 0.75 * strands + 0.42 * abs(centre)));
	float cooling = smoothstep(0.008, 0.096 + 0.19 * heat, age);
	vec3 filament = mix(core_color, edge_color, cooling) * hot * exp(-age * (16.0 - 1.7 * throttle - 7.6 * heat))
		* (1.32 + throttle * 1.06) * (0.56 + 0.91 * fine) * mix(1.0, 0.19 + flux, mixing) * tip_kill;
	throat_glow *= (0.29 + 0.44 * fine) * density;
#else
	float angle_rad = atan(radial.y, radial.x + 1e-6);
	float core_len = exp(-a * 4.7) * (1.0 - smoothstep(0.43, 1.0, a));
	// Seamless angular + axial plasma turbulence streaming out of the magnetic nozzle.
	float s1 = sin(a * 18.0 - t * 40.0 + seed * 13.0 + cos(angle_rad * 3.0 + seed) * 1.25);
	float s2 = sin(a * 34.0 - t * 72.0 - seed * 7.0 + sin(angle_rad * 5.0 - seed * 2.0) * 1.0);
	float turb = mix(0.72, 1.32, (0.5 + 0.5 * s1) * 0.6 + (0.5 + 0.5 * s2) * 0.4);
	// Magnetic pinch shock diamonds strongest in the first half of the plume.
	float diamond = 1.0 + 0.28 * pinch_strength * exp(-a * 3.8) * cos(a * 34.0 - t * 32.0 + seed * 9.0);

	// Fade the grazing edge of both faces. Keep the white filament much
	// narrower than the blue halo so the bell reads even at full burn.
	float streams = 0.8 + 0.2 * sin(angle_rad * 21.0 + s1 + a * 8.0 - t * 17.0);
	vec3 sheath = mix(edge_color, core_color, 0.18 * core_mid) * f2 * f2 * (0.17 + 0.57 * core_mid) * turb * streams;
	vec3 filament = mix(core_color, edge_color, smoothstep(0.05, 0.72, a)) *
		(core_tight * core_len * (1.7 + 1.25 * throttle) * diamond);
#endif
	vec3 col = (sheath * fade + filament + throat_glow);
#ifndef INSTANCED_TORCH
	col *= mix(0.16 + 0.84 * throat, 1.0, smoothstep(0.0, 0.17, width));
	if (tail_mix > 0.001) {
		vec3 cooled = tail_color * f2 * (0.65 + 1.5 * core_mid) * fade * turb;
		col = mix(col, cooled, clamp(a * tail_mix, 0.0, 1.0));
	}
#endif
	if (dmg_amber > 0.001) {
		col = mix(col, vec3(1.0, 0.48, 0.14) * (1.2 + core_mid) * f2 * fade, clamp(dmg_amber * 0.65, 0.0, 0.75));
	}

#ifdef INSTANCED_TORCH
	// Bury the upstream edge in the liner and keep the camera-facing
	// nozzle glow visible when looking straight down a damaged drive.
	col *= axis_fade * smoothstep(0.0, 0.11, a * (7.0 + 26.0 * throttle));
#endif
	ALBEDO = col * intensity * sputter;
	ALPHA = 1.0;
}
