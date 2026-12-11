shader_type spatial;
// Cold-gas nitrogen/steam RCS thruster plume for RcsFx MultiMesh.
// Mesh is a unit-length open cone + crossed axial fins along local +Y
// (y = 0 at nozzle throat, y = 1 at exhaust tip).
// INSTANCE_CUSTOM: r = intensity (0..1), g = nozzle phase seed,
// b = plume length (m), a = plume flare radius (m).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

global uniform float battle_now;

varying float along;
varying float intensity;
varying float seed;
varying vec3 local_pos;

void vertex() {
	intensity = INSTANCE_CUSTOM.r;
	seed = INSTANCE_CUSTOM.g;
	float plen = INSTANCE_CUSTOM.b;
	float prad = INSTANCE_CUSTOM.a;
	along = clamp(VERTEX.y, 0.0, 1.0);
	if (intensity < 0.01) {
		VERTEX = vec3(0.0);
		local_pos = vec3(0.0);
	} else {
		// Nozzle stretches sharply under thrust and puffs slightly wider as it shuts off.
		float len_scale = plen * mix(0.32, 1.05, intensity);
		float puff = mix(1.28, 0.92, intensity);
		float wave = 1.0 + 0.09 * along * sin(along * 16.0 - battle_now * 46.0 + seed * 19.3);
		float rad_scale = prad * puff * wave;
		VERTEX = vec3(VERTEX.x * rad_scale, VERTEX.y * len_scale, VERTEX.z * rad_scale);
		local_pos = vec3(VERTEX.x / max(rad_scale, 1e-4), along, VERTEX.z / max(rad_scale, 1e-4));
	}
}

void fragment() {
	// Idle nozzles collapse to degenerate triangles in vertex(); keeping fragment()
	// free of discard preserves hardware Early-Z culling behind ship hulls.
	float facing = abs(dot(normalize(NORMAL), VIEW));
	float edge = pow(clamp(facing, 0.0, 1.0), 1.35);
	float ang = atan(local_pos.z, local_pos.x + 0.00001);
	float radius = length(local_pos.xz) / (0.14 + along * 0.86);
	float axial = 1.0 - smoothstep(0.0, 0.72, radius);
	float column = max(axial, edge * edge * edge) * (1.0 - smoothstep(0.31, 0.98, radius) * (1.0 - edge));
	// Fast-moving cold-gas vapor streaks shooting out of the nozzle.
	float flow1 = 0.5 + 0.5 * sin(along * 11.0 - battle_now * 34.0 + seed * 23.0 + cos(ang * 3.0 + seed * 7.0) * 1.4);
	float flow2 = 0.5 + 0.5 * sin(along * 21.0 - battle_now * 52.0 - seed * 13.0 + sin(ang * 5.0 - seed * 5.0) * 1.1);
	float mist = mix(0.38, 1.12, flow1 * 0.65 + flow2 * 0.35);
	// Crisp backlit core right at the nozzle orifice, expanding into soft blue-white nitrogen steam.
	float th = along * 7.692308;
	float throat = exp(-th * th);
	float fade = smoothstep(0.0, 0.04, along) * pow(clamp(1.0 - along, 0.0, 1.0), 2.1) * (1.0 - smoothstep(0.82, 1.0, along));
	// Subtle valve flutter for authentic pulsed attitude jets.
	float flutter = 0.88 + 0.12 * sin(battle_now * 37.0 + seed * 41.0);
	vec3 nozzle_col = vec3(0.90, 0.96, 1.0);
	vec3 mist_col = vec3(0.46, 0.72, 0.98);
	vec3 col = mix(mist_col, nozzle_col, clamp(throat * 0.82 + edge * 0.30, 0.0, 1.0));
	float alpha_strength = (fade * column * mist + throat * 0.65 * column) * intensity * flutter;
	ALBEDO = col * alpha_strength * 0.69;
	ALPHA = 1.0;
}
