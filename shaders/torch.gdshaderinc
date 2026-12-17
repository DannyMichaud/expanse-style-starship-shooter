// Epstein drive & torpedo fusion torch plume.
// Mesh is a unit-height cone along local Y (y = +0.5 at the nozzle, -0.5 at the tail).
global uniform float battle_now;

uniform vec3 core_color : source_color = vec3(0.90, 0.96, 1.0);
uniform vec3 edge_color : source_color = vec3(0.24, 0.48, 1.0);

#ifdef INSTANCED_TORCH
uniform sampler2D flow : repeat_enable, filter_linear_mipmap;
// intensity, throttle, damage, seed
#ifdef MULTIMESH_TORCH
varying flat vec4 inst_params;
#elif CURRENT_RENDERER == RENDERER_COMPATIBILITY
uniform vec4 params = vec4(1.0, 1.0, 0.0, 0.0);
#else
instance uniform vec4 params = vec4(1.0, 1.0, 0.0, 0.0);
#endif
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
varying flat vec2 profile; // divergence and strength of the ionized mantle
varying flat vec2 burn; // bright column and residual glow
varying flat float length_in_radii;
varying flat vec3 jet_basis;
#else
varying vec3 radial_view;
varying vec3 axis_view;
#endif

void vertex() {
	along = clamp(0.5 - VERTEX.y, 0.0, 1.0); // 0 at nozzle, 1 at tail
#ifdef INSTANCED_TORCH
#ifdef MULTIMESH_TORCH
	inst_params = INSTANCE_CUSTOM;
	float throttle = INSTANCE_CUSTOM.y;
	float damage = INSTANCE_CUSTOM.z;
	float seed = INSTANCE_CUSTOM.w;
#else
	float throttle = params.y;
	float damage = params.z;
	float seed = params.w;
#endif
	// Use the camera-to-bell angle for this whole cone. Per-pixel VIEW
	// points away from the axis at the frame edges when flying through
	// the exhaust, which would turn the entire viewport into a flare.
	vec3 bell = MODELVIEW_MATRIX[3].xyz + 0.5 * MODELVIEW_MATRIX[1].xyz;
	vec3 axis = normalize(MODELVIEW_MATRIX[1].xyz);
	vec3 across = cross(-bell, axis);
	float off_axis = length(across);
	axis_fade = smoothstep(0.042, 0.25, off_axis / max(length(bell), 0.001));

	// Recover the drive radius at ShipBuilder.plume_mesh's 0.1 m
	// precision. Even tiny variations between rings would accumulate
	// into visible phase jumps in the flow over a long battle.
	float ring = mix(0.52, 1.65, along);
#ifdef MULTIMESH_TORCH
	float radius = max(0.1, 0.1 * round(10.0 * length(MODEL_MATRIX[0].xyz)));
#else
	float radius = max(0.1, 0.1 * round(10.0 * length(VERTEX.xz) / ring));
#endif
	float scale = smoothstep(3.0, 21.0, radius);
	vec3 nozzle = fract(vec3(0.71, 1.33, 2.51) * seed + vec3(0.29, 0.81, 0.42));
	// Each liner has its own pressure threshold. At low flow the hot
	// column breaks up before the diffuse gas and nozzle light die out.
	// The latter share a response curve with drive_flare.gdshader.
	float phase = fract(0.37 + seed * 0.618034);
	burn.x = smoothstep(0.049 + 0.20 * phase, 0.257 + 0.425 * phase, throttle);
	burn.y = smoothstep(0.01, 0.078 + 0.214 * phase, throttle);
	// A shear layer takes longer to cross a large aperture.
	flow_time = battle_now * (0.96 + 0.29 * nozzle.x - 0.52 * scale);
	pressure = nozzle.y - 0.5 + 0.22 * sin(flow_time * 4.1 + seed * 3.1);
	spread = 0.46 + 0.58 * nozzle.z + 0.22 * throttle - 0.19 * pressure;
	// Larger drives hold a hotter central column for longer.
	profile = vec2(0.67 + 0.53 * nozzle.x - 0.10 * scale, 0.56 + 0.89 * nozzle.z);
	// Keep the length independent of the pressure wave so that even
	// the slowest streams continue downstream during a pressure dip.
	float reach = min(1.0, 0.625 + 0.15 * throttle + 0.53 * (nozzle.y - 0.5) - 0.18 * damage);
	reach *= 0.78 + 0.22 * burn.y;
	length_in_radii = reach * length(MODELVIEW_MATRIX[1].xyz) / radius;

	// Project the cross sections onto a plane through the axis. Sampling
	// the near and far walls separately would superimpose two offset
	// images of the throat when looking into the bell. Cull the duplicate
	// half of each ring and integrate the column once, at its centre.
	across /= max(off_axis, 0.001);
	vec2 lateral = vec2(dot(across, normalize(MODELVIEW_MATRIX[0].xyz)),
			dot(across, normalize(MODELVIEW_MATRIX[2].xyz)));
	jet_basis = vec3(lateral, clamp(dot(bell, axis) / max(off_axis, 0.001), -2.8, 2.8));
	float envelope = 1.0 + along * (0.47 + 1.04 * spread);
	float jitter = 1.0 + damage * 0.14 * sin(battle_now * 63.0 + along * 14.0 + seed * 11.0)
			* sin(battle_now * 29.0 + seed * 5.0);
	float x = VERTEX.x * envelope / ring;
#ifdef MULTIMESH_TORCH
	radial = vec2(x, envelope);
#else
	radial = vec2(x / radius, envelope);
#endif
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
#ifdef MULTIMESH_TORCH
	float intensity = inst_params.x;
	float throttle = inst_params.y;
	float damage = inst_params.z;
	float seed = inst_params.w;
#else
	float intensity = params.x;
	float throttle = params.y;
	float damage = params.z;
	float seed = params.w;
#endif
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
	// In nozzle radii, integrate across the line of sight through the jet.
	// The sampling basis turns with the observer, while the eddies remain
	// in the bell's frame and advect down the column. Keep a narrow, smooth
	// core separate so it can be resolved even between integration samples.
	float d = a * length_in_radii;
	// Delay cooling until the gas emerges from the liner so the
	// shortest burns still have a hot core at the mouth.
	float free_jet = max(d - 1.6, 0.0) / max(length_in_radii - 1.6, 0.5);
	float mixing = smoothstep(0.02, 0.46 + 0.13 * pressure, free_jet);
	float age = d / (0.84 + 0.38 * throttle);
	float x = radial.x;
	float feather = 1.0 - smoothstep(0.65, 0.97, abs(offset));
	vec2 cross_dir = jet_basis.xy;
	vec2 depth_dir = vec2(cross_dir.y, -cross_dir.x);
	float footprint = max(fwidth(x), fwidth(d) * 0.16);

	// Advect a parcel along an oblique path through the seamless noise.
	// This avoids replaying the same slice once per texture width.
	vec2 drift = vec2(1.0, 0.28 + profile.x * 0.26);
	vec2 stream = (age - flow_time * 24.0) * drift * (0.008 + 0.007 * profile.x)
			+ seed * vec2(0.34, 1.03);
	float feed = texture(flow, stream).r;
	vec2 sway = vec2(texture(flow, stream * 0.49 + vec2(0.01, 0.08)).r,
			texture(flow, stream * 0.57 + vec2(0.24, 0.35)).r) - 0.5;
	float pulse = smoothstep(0.21, 0.79, feed + 0.14 * pressure);

	// Each bell focuses at a slightly different depth. The hot gas
	// converges inside the liner, then fans out into the faster stream.
	float focus = 1.72 + 0.93 * profile.y + 0.61 * pressure;
	float neck = age / focus;
	float pinch = exp(-neck * neck * 1.59);
	float split = smoothstep(0.012, 0.22 + 0.14 * pressure, free_jet);
	// A tightly collimated stream inside the more mobile mantle.
	// Let pressure fronts pass along it without bending the whole jet.
	vec2 centre = sway * (0.012 + split * (0.19 + 0.49 * spread));
	float wake = smoothstep(0.51, 1.73, neck);
	// Compression fronts brighten and widen as they advect out of
	// the throat. Let them merge into the mantle within a few radii.
	float front = smoothstep(0.24, 0.76, feed + 0.32 * sway.x - 0.47 * sway.y);
	float half_width = (0.049 + 0.19 * pinch + 0.036 * pulse + 0.051 * wake * front)
			* (0.79 + 0.23 * throttle) * profile.x;
	float core_x = x - dot(0.53 * centre + sway * (0.13 * wake), cross_dir);
	float variance = half_width * half_width + 0.11 * footprint * footprint;
	float hot = exp(-core_x * core_x / variance) * half_width * inversesqrt(variance);
	float decay = exp(-(3.65 + 2.4 * profile.x - 1.38 * pressure) * mix(a, free_jet, 0.77));
	hot *= mix(1.0, 0.039 + 0.86 * front * pulse, split);
	hot *= burn.x * (1.0 - smoothstep(0.32, 0.82, free_jet));
	float frost = smoothstep(0.38, 2.12 + 0.62 * pressure, neck - 0.24 * pulse);
	vec3 filament = mix(vec3(0.91, 0.94, 1.0), vec3(0.064, 0.34, 1.0), frost)
			* hot * decay * (2.25 + 6.35 * pulse) * (0.47 + 0.63 * throttle) * tip_kill;
	// At the mouth the white column is wrapped in a translucent skirt.
	// Resolve its two tangent edges as the flow leaves the liner, then
	// let them expand and dissolve into the faster-moving mantle.
	float waist = (0.066 + 0.35 * pinch + 0.084 * feed + 0.123 * wake) * profile.x;
	float lip = abs(core_x - dot(sway, depth_dir) * 0.12) - waist;
	float spread2 = 0.0011 + 0.019 * split + 0.11 * footprint * footprint;
	float rim_light = exp(-lip * lip / spread2) * 0.053 * inversesqrt(spread2);
	float skirt = rim_light * (0.44 + 0.88 * pulse) * throttle * exp(-0.31 * age) * burn.x;
	filament += vec3(0.24, 0.56, 1.0) * skirt * tip_kill;

	// Sample the near and far sides of a sheared jet. The hot gas near
	// the axis is nearly transparent. Narrow folds of the slower outer
	// stream catch the light as they pull clear of the inner column.
	float radius = 0.34 + 0.34 * pinch + (0.33 + 0.89 * spread) * a;
	radius += (1.0 - burn.x) * (0.13 + 0.16 * pulse);
	radius *= 1.0 + split * (0.35 * (feed - 0.5) + 0.24 * pressure);
	float fog = 0.0;
	float light = 0.0;
	for (int i = 0; i < 5; i++) {
		float z = float(i - 2) * 0.48 * radius;
		vec2 p = (cross_dir * x + depth_dir * z - centre) / radius;
		float s = max(0.0, d + z * jet_basis.z);
		vec2 phase = (s - flow_time * (14.0 + 4.8 * profile.x)) * drift * (0.004 + 0.005 * profile.x);
		phase += vec2(0.59, 1.21) * seed;
		float fold = texture(flow, phase + p * vec2(0.06, 0.11)).r - 0.5;
		vec2 q = p + vec2(-p.y, p.x) * fold * (0.14 + 0.47 * mixing);
		phase += drift * (0.012 * dot(p,p) + 0.028 * fold) * split;
		vec2 transverse = mat2(vec2(0.88, 0.47), vec2(-0.47, 0.88)) * q;
		float band = texture(flow, phase * 1.19 + transverse * vec2(0.025, 0.24) + 0.018 * fold).r;
		float streak = texture(flow, phase * 1.97 + vec2(0.029 * q.y, 0.62 * q.x) + 0.034 * fold).r;
		q += vec2(fold, band - 0.5) * (0.13 + 0.24 * mixing);
		float r2p = dot(q, q);
		float gas = exp(-r2p * 2.18);
		float layer = smoothstep(0.47, 0.89, 0.44 * band + 0.56 * streak + 0.39 * fold);
		float sheet = exp(-13.5 * abs(r2p - 0.28 - fold * 0.35));
		fog += (0.41 * gas + 0.27 * sheet) * (0.033 + 1.37 * layer * layer);
		light += gas * (0.23 + 0.53 * layer + 0.30 * streak);
	}
	vec3 throat_glow = mix(edge_color, core_color, 0.025 + 0.36 * pinch) * light
			* exp(-age * 0.54) * (0.33 + 0.42 * front + 0.39 * throttle) * tip_kill;
	// Longer, cooler sheets have gaps between lit parcels. Damp the
	// transverse ripples near the end of a nearly axial view.
	float scatter = mix(0.23, 1.0, axis_fade) * (0.35 + 0.82 * throttle);
	vec3 sheath = mix(vec3(0.045, 0.19, 0.99), vec3(0.37, 0.79, 1.0),
			smoothstep(0.24, 0.97, 0.57 * fog + 0.45 * pulse)) * fog
			* (0.28 + 0.74 * pulse + 0.24 * front) * profile.y * scatter;
	intensity *= burn.y;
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
	float coverage = axis_fade * feather * smoothstep(0.0, 0.58 + 2.37 * abs(radial.x), d);
	col *= coverage;
	// The cooler sheath scatters some of the background light. Keep
	// the hot column additive and bound attenuation in a cluster.
	float depth = fog * fade * scatter * 1.79;
	ALPHA = 0.65 * depth / (1.0 + depth) * coverage * intensity * sputter;
#else
	ALPHA = 1.0;
#endif
	ALBEDO = col * intensity * sputter;
}
