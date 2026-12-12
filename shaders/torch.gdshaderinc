// Epstein drive & torpedo fusion torch plume.
// Mesh is a unit-height cone along local Y (y = +0.5 at the nozzle, -0.5 at the tail).
global uniform float battle_now;

uniform vec3 core_color : source_color = vec3(0.90, 0.96, 1.0);
uniform vec3 edge_color : source_color = vec3(0.24, 0.48, 1.0);

#ifdef INSTANCED_TORCH
uniform sampler2D flow : repeat_enable, filter_linear_mipmap;
// intensity, throttle, damage, seed
instance uniform vec4 params = vec4(1.0, 1.0, 0.0, 0.0);
#else
uniform float pinch_strength = 0.38;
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
#ifdef INSTANCED_TORCH
varying flat float axis_fade;
varying flat float flow_time;
varying flat float pressure;
varying flat float spread;
varying flat float length_in_radii;
#else
varying vec3 radial_view;
varying vec3 axis_view;
#endif

void vertex() {
	along = clamp(0.5 - VERTEX.y, 0.0, 1.0); // 0 at nozzle, 1 at tail
#ifdef INSTANCED_TORCH
	float throttle = params.y;
	float damage = params.z;
	float seed = params.w;
	// Use the camera-to-bell angle for this whole cone. Per-pixel VIEW
	// points away from the axis at the frame edges when flying through
	// the exhaust, which would turn the entire viewport into a flare.
	vec3 bell = MODELVIEW_MATRIX[3].xyz + 0.5 * MODELVIEW_MATRIX[1].xyz;
	vec3 axis = normalize(MODELVIEW_MATRIX[1].xyz);
	vec3 across = cross(-bell, axis);
	float off_axis = length(across);
	axis_fade = smoothstep(0.062, 0.325, off_axis / max(length(bell), 0.001));

	// Recover the drive radius at ShipBuilder.plume_mesh's 0.1 m
	// precision. Even tiny variations between rings would accumulate
	// into visible phase jumps in the flow over a long battle.
	float ring = mix(0.52, 1.65, along);
	float radius = max(0.1, 0.1 * round(10.0 * length(VERTEX.xz) / ring));
	float scale = smoothstep(3.0, 21.0, radius);
	vec3 nozzle = fract(vec3(0.71, 1.33, 2.51) * seed + vec3(0.29, 0.81, 0.42));
	flow_time = battle_now * (0.91 + 0.35 * nozzle.x - 0.29 * scale);
	pressure = nozzle.y - 0.5 + 0.22 * sin(flow_time * 4.1 + seed * 3.1);
	spread = 0.46 + 0.71 * nozzle.z + 0.34 * throttle - 0.27 * pressure;
	// Keep the length independent of the pressure wave so that even
	// the slowest streams continue downstream during a pressure dip.
	float reach = min(1.0, 0.64 + 0.17 * throttle + 0.61 * (nozzle.y - 0.5) - 0.18 * damage);
	length_in_radii = reach * length(MODELVIEW_MATRIX[1].xyz) / radius;

	// Project the cross sections onto a plane through the axis. Sampling
	// the near and far walls separately would superimpose two offset
	// images of the throat when looking into the bell. Cull the duplicate
	// half of each ring and integrate the column once, at its centre.
	across /= max(off_axis, 0.001);
	vec2 lateral = vec2(dot(across, normalize(MODELVIEW_MATRIX[0].xyz)),
			dot(across, normalize(MODELVIEW_MATRIX[2].xyz)));
	float envelope = 1.0 + along * (0.62 + 1.29 * spread);
	float jitter = 1.0 + damage * 0.14 * sin(battle_now * 63.0 + along * 14.0 + seed * 11.0)
			* sin(battle_now * 29.0 + seed * 5.0);
	float x = VERTEX.x * envelope / ring;
	radial = vec2(x / radius, envelope);
	VERTEX.xz = x * jitter * lateral;
	VERTEX.y = 0.5 - along * reach;
#else
	radial = VERTEX.xz;
	axis_view = normalize(MODELVIEW_MATRIX[1].xyz);
	radial_view = normalize(MODELVIEW_MATRIX[0].xyz) * VERTEX.x + normalize(MODELVIEW_MATRIX[2].xyz) * VERTEX.z;
	// Subtle magnetic-bottle pinch shimmer & shock diamonds along the cone.
	float t = battle_now;
	float pinch_wave = sin(along * 26.0 - t * 52.0 + seed * 17.0) * 0.045
		+ sin(along * 44.0 - t * 88.0 + seed * 31.0) * 0.02;
	float neck = mix(0.86, 1.04, smoothstep(0.0, 0.24, along));
	float dmg_jitter = damage * 0.14 * sin(t * 63.0 + along * 14.0 + seed * 11.0) * sin(t * 29.0 + seed * 5.0);
	float rad_mod = neck * (1.0 + pinch_wave * pinch_strength * (0.4 + 0.6 * throttle) * (1.0 - along * 0.45) + dmg_jitter);
	VERTEX.x *= rad_mod;
	VERTEX.z *= rad_mod;
#endif
}

void fragment() {
	float t = battle_now;
#ifdef INSTANCED_TORCH
	float intensity = params.x;
	float throttle = params.y;
	float damage = params.z;
	float seed = params.w;
	float offset = radial.x / radial.y;
#else
	// Integrate a hot filament and a cooler envelope across the projected
	// cone. The distance from the projected axis is independent of the
	// mesh's longitudinal scale and continuous around the circumference.
	vec3 across = cross(VIEW, axis_view);
	float width = max(length(across), 0.001);
	float offset = dot(normalize(radial_view), across) / width;
#endif
	float a = clamp(along, 0.0, 1.0);
	float roll = sin(a * 25.0 - t * 19.0 + seed) * 0.025;
	float r2 = (offset + roll) * (offset + roll);
	float f2 = max(0.0, 1.0 - r2);
	float core_tight = exp(-r2 * (12.0 + 28.0 * a));
	float core_mid = exp(-r2 * 5.4);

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

#ifdef INSTANCED_TORCH
	// Approximate the projected column with layers moving at different
	// speeds. Large eddies deform the faster hot streams and their
	// slower, partially detached boundary layer.
	float d = a * length_in_radii;
	float mixing = smoothstep(0.012, 0.31, a);
	float bell = fract(seed * 3.793 + 0.42);
	// Keep the eddies elongated when the jet shortens at low throttle.
	float travel = a * (0.78 + 0.51 * bell) * min(1.0, 0.31 + throttle);
	float pulse = texture(flow, vec2(travel * 1.14 - flow_time * 0.48, seed * 0.71)).r;
	float curl = texture(flow, vec2(travel * 0.67 - flow_time * 0.28, seed * 1.81)).r - 0.5;
	float flux = smoothstep(0.19, 0.81, pulse + 0.21 * pressure);
	float x = radial.x + curl * (0.018 + 0.31 * a);
	// A pressure front broadens the brilliant inner gas locally.
	float wake = x / (0.71 + 2.98 * spread * a + 0.06 * flux);
	vec2 path = vec2(travel * 0.82 - flow_time * 0.36, seed + 0.147 * wake);
	float coarse = texture(flow, path).r;
	float fold = coarse - 0.5;
	float fine = texture(flow, vec2(2.23 * travel - flow_time * 0.82 + 0.026 * fold,
			seed * 1.47 + 0.43 * wake + 0.044 * fold)).r;
	float wisps = texture(flow, vec2(1.32 * travel - flow_time * 0.33,
			seed + 1.17 * wake + 0.13 * fold + 0.034 * fine)).r;
	float veil = texture(flow, vec2(travel * 1.32 - flow_time * 0.59 + 0.06 * fold,
			seed * 0.87 + wake * 0.26)).r;
	float wind = texture(flow, vec2(0.51 * travel - flow_time * 0.19 + 0.018 * fine,
			seed + 0.67 * wake + 0.049 * veil)).r;
	float gas = smoothstep(0.22, 0.78, 0.43 * coarse + 0.36 * fine + 0.21 * veil);
	float strands = smoothstep(0.27, 0.76, wisps + 0.23 * fold);
	float feather = 1.0 - smoothstep(0.64, 0.98, abs(offset));

	// The liner lights a broad, slightly hollow skirt. It converges
	// just outside the nozzle and is rapidly stripped into filaments.
	float neck = d / (1.17 + 0.97 * bell + 0.45 * pressure);
	float funnel = exp(-neck * neck);
	float skin = abs(x + 0.075 * fold) - (0.124 + (0.31 + 0.10 * flux) * funnel);
	float shell = exp(-skin * skin * 92.0 - neck * 0.52);
	vec3 throat_glow = mix(edge_color, core_color, 0.062 + 0.24 * funnel)
			* (0.52 * funnel * exp(-x * x * 4.3) + 1.58 * shell)
			* (0.29 + 0.58 * gas + 0.78 * strands) * (0.61 + 0.51 * throttle) * tip_kill;

	// Local pressure controls the width and brightness of the hot
	// column. Different cooling rates across the flow break the core
	// into hot knots separated by pockets of transparent gas.
	float centre = x + fold * (0.055 + 0.18 * a);
	float width_hot = 0.032 + 0.13 * funnel + 0.15 * flux + 0.036 * gas;
	float hot = exp(-centre * centre / (width_hot * width_hot));
	float heat = clamp(0.063 + 0.68 * bell + 0.59 * pressure + 0.61 * flux, 0.0, 1.0);
	float age = a * (1.43 - 0.43 * strands - 0.48 * gas + 0.68 * abs(centre));
	float cooling = smoothstep(0.0, 0.082 + 0.24 * heat, age);
	vec3 filament = mix(core_color, vec3(0.076, 0.40, 1.0), cooling)
			* hot * exp(-age * (18.1 - 11.5 * heat))
			* (2.6 + 2.7 * throttle) * (0.37 + 0.69 * gas + 0.33 * strands)
			* (0.30 + 1.15 * flux) * tip_kill;

	// Cooler gas expands outwards. Let the brightest strands retain
	// their colour and momentum as the diffuse wake becomes transparent.
	float shroud = wake + (veil - 0.5) * (0.08 + 0.30 * mixing);
	float density = exp(-shroud * shroud * (6.4 - 2.6 * mixing) / spread);
	float lace = gas * gas * (0.24 + 1.21 * strands) * (0.64 + 0.93 * flux);
	float reach = clamp(0.58 + 0.31 * pressure + 0.17 * flux + 0.27 * strands
			- 0.35 * abs(shroud), 0.42, 1.0);
	fade *= 1.0 - smoothstep(0.17, reach, a);
	float braid = smoothstep(0.48, 0.82, wind + 0.39 * fold + 0.27 * (wisps - 0.5));
	vec3 cool = mix(vec3(0.097, 0.142, 0.68), vec3(0.036, 0.37, 0.97),
			0.51 * gas + 0.24 * flux + 0.25 * heat);
	vec3 sheath = mix(cool, core_color, 0.093 * strands * (1.0 - mixing) + 0.061 * braid)
			* density * (0.027 + 0.22 * veil * veil + 0.57 * lace + (0.25 + 0.77 * lace) * braid * braid)
			* (0.42 + 0.58 * throttle);
#else
	float th = a * 23.0;
	float throat = exp(-th * th);
	vec3 throat_glow = mix(edge_color, vec3(1.0, 0.99, 1.0), 0.78) * throat * f2 * (0.6 + 0.75 * core_mid) * (0.7 + 0.5 * throttle);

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
	// Compatibility blends into an sRGB buffer. Lift the dim gas
	// there without blowing out the liner where several jets overlap.
	if (OUTPUT_IS_SRGB) {
		col = mix(col, sqrt(max(col, vec3(0.0))), 0.41);
	}
	// Round the upstream edge inside the liner. The separate nozzle
	// glow remains visible when looking straight down the drive.
	col *= axis_fade * feather * smoothstep(0.0, 0.36 + 2.37 * abs(radial.x), d);
#endif
	ALBEDO = col * intensity * sputter;
	ALPHA = 1.0;
}
