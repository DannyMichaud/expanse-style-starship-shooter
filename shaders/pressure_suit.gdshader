shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Exponents below one give the shared unit sphere a rounded box profile.
varying vec3 finish;
varying vec3 local_pos;

void vertex() {
	float exponent = INSTANCE_CUSTOM.x;
	vec3 p = VERTEX;
	vec3 a = max(abs(p), vec3(0.00001));
	VERTEX = sign(p) * pow(a, vec3(exponent));
	NORMAL = normalize(sign(p) * pow(a, vec3(2.0 - exponent)));
	local_pos = VERTEX;
	finish = INSTANCE_CUSTOM.yzw;
}

// Fade details smaller than a pixel as the camera leaves the deck.
float groove(float distance_to_line, float width, float pixel) {
	return 1.0 - smoothstep(width, width + pixel, abs(distance_to_line));
}

void fragment() {
	vec3 p = local_pos;
	vec3 d = fwidth(p);
	float pixel = max(0.001, max(d.x, max(d.y, d.z)));
	float weight = 1.0 - smoothstep(0.05, 0.22, pixel);
	ALBEDO = COLOR.rgb;
	ROUGHNESS = finish.x;
	METALLIC = finish.y;
	EMISSION = COLOR.rgb * finish.z;
	if (finish.x < 0.2) {
		vec3 reflection = reflect(-VIEW, NORMAL);
		float rim = pow(1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0), 3.0);
		float strip = smoothstep(0.955, 1.0, dot(reflection, normalize(vec3(0.44, 0.62, 0.65))));
		float horizon = groove(reflection.y - 0.25, 0.015, 0.1);
		EMISSION += vec3(0.22, 0.58, 0.85) * (rim * 0.22 + strip * 0.55 + horizon * 0.16);
		EMISSION += vec3(0.21, 0.083, 0.02) * smoothstep(0.42, 0.94, -reflection.y);
	} else if (COLOR.a < 0.38) {
		// Recessed edges, bare fasteners and highlights on hard plates.
		vec2 q = abs(p.xy);
		float edge = max(q.x, q.y);
		float seam = groove(edge - 0.76, 0.014, pixel);
		float lip = groove(edge - 0.81, 0.012, pixel);
		float stud = groove(length(q - vec2(0.59)), 0.027, pixel);
		ALBEDO *= 1.0 - weight * (seam * 0.74 - lip * 0.53);
		ALBEDO = mix(ALBEDO, vec3(0.27), stud * weight);
		METALLIC = 0.37 + 0.4 * stud * weight;
		ROUGHNESS = 0.46 + weight * (0.35 * seam - 0.15 * lip);
	} else if (COLOR.a < 0.63) {
		// Perimeter stitching and two directions of fabric weave.
		float seam = groove(abs(p.x) - 0.65, 0.016, pixel);
		float thread = sin(43.0 * p.y) * 0.5 + 0.5;
		float cloth = sin((p.x + p.z) * 83.0) * sin(p.y * 83.0);
		ALBEDO *= 1.0 + weight * seam * (thread * 1.8 - 0.55)
			+ 0.25 * cloth * (1.0 - smoothstep(0.008, 0.042, pixel));
		ROUGHNESS = 0.86;
		METALLIC = 0.0;
	} else if (COLOR.a < 0.88) {
		float rib = cos(p.y * 29.0) * weight;
		ALBEDO *= 1.0 + rib * 0.32;
		ROUGHNESS = 0.68 - rib * 0.12;
		METALLIC = 0.0;
	}
}
