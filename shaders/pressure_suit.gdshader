shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D twill : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D textile : filter_linear_mipmap, repeat_enable;
uniform sampler2D tapes : filter_linear_mipmap, repeat_disable;
varying vec3 finish;
varying vec3 local_pos;

void vertex() {
	float exponent = INSTANCE_CUSTOM.x;
	vec3 p = VERTEX;
	vec3 a = max(abs(p), vec3(0.00001));
	VERTEX = sign(p) * pow(a, vec3(exponent));
	NORMAL = normalize(sign(p) * pow(a, vec3(2.0 - exponent)));
	local_pos = VERTEX;
	// Limb links run from proximal (-Y) to distal (+Y). Taper the
	// pressure garment toward the wrist or ankle and bunch the sleeve.
	if (COLOR.a > 0.52 && COLOR.a < 0.61) {
		float y = VERTEX.y;
		float fold = 19.0 * y + 3.7 * VERTEX.x + 4.7 * VERTEX.z + 2.9 * sin(y * 3.7 + VERTEX.x * 3.0);
		float gathered = COLOR.a > 0.57 ? smoothstep(0.06, 0.23, abs(y + 0.15)) : 1.0;
		float scale = 1.01 - 0.104 * y + gathered * (0.056 * sin(fold) + 0.027 * sin(2.2 * fold));
		VERTEX.xz *= scale;
		NORMAL.y += 0.072 - gathered * (0.31 * cos(fold) + 0.12 * cos(2.2 * fold));
		NORMAL = normalize(NORMAL);
	}
	finish = INSTANCE_CUSTOM.yzw;
}

float groove(float x, float width, float pixel) {
	return 1.0 - smoothstep(width, width + pixel, abs(x));
}

void fragment() {
	vec3 p = local_pos;
	vec3 d = fwidth(p);
	float pixel = max(0.001, max(d.x, max(d.y, d.z)));
	float weight = 1.0 - smoothstep(0.05, 0.22, pixel);
	vec2 uv = p.xy + p.z * vec2(0.62, -0.36);
	float grit = texture(textile, uv * 1.33).r - 0.5;
	float stain = texture(textile, uv * 0.27).r - 0.5;
	ALBEDO = COLOR.rgb;
	bool sleeve = COLOR.a > 0.57 && COLOR.a < 0.61;
	if (sleeve) {
		float edge = abs(p.y + 0.15);
		float stripe = 1.0 - smoothstep(0.078, 0.08 + d.y, edge);
		float stitched = groove(edge - 0.065, 0.004, d.y) * weight;
		ALBEDO = mix(ALBEDO, finish * (1.0 - 0.46 * stitched), stripe);
	}
	ROUGHNESS = sleeve ? 0.79 : finish.x;
	METALLIC = finish.y;
	EMISSION = sleeve ? vec3(0.0) : COLOR.rgb * finish.z;
	if (OUTPUT_IS_SRGB) {
		ALBEDO = pow(ALBEDO, vec3(1.0 / 2.2));
		EMISSION = pow(EMISSION, vec3(1.0 / 2.2));
	}
	if (!sleeve && finish.x < 0.2) {
		// The visor reflects the deck radiance indoors and Earth outside.
		float rim = pow(1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0), 3.0);
		CLEARCOAT = 0.87;
		CLEARCOAT_ROUGHNESS = 0.08;
		ALBEDO *= 0.52 + 0.38 * stain;
		ROUGHNESS = clamp(finish.x + 0.13 * grit + 0.07 * stain, 0.055, 0.26);
		EMISSION += vec3(0.023, 0.095, 0.18) * rim;
	} else if (COLOR.a < 0.2) {
		float row = round((COLOR.a - 0.025) / 0.035);
		vec2 word = vec2(p.x, -p.y) * 0.5 + 0.5;
		float ink = texture(tapes, vec2(word.x, (word.y + row) * 0.125)).r;
		float border = groove(max(abs(p.x), abs(p.y)) - 0.92, 0.012, pixel);
		ALBEDO = mix(ALBEDO, vec3(0.69, 0.71, 0.68), max(ink, border * 0.29)) * (0.85 + grit * 0.42);
	} else if (COLOR.a < 0.38) {
		vec2 q = abs(p.xy);
		float edge = max(q.x, q.y);
		float seam = groove(edge - 0.76, 0.014, pixel);
		float lip = groove(edge - 0.81, 0.012, pixel);
		float stud = groove(length(q - vec2(0.59)), 0.027, pixel);
		float worn = smoothstep(0.18, 0.46, grit + 0.4 * stain) * smoothstep(0.76, 0.98, edge);
		ALBEDO *= (0.88 + 0.35 * grit + 0.25 * stain) * (1.0 - weight * (seam * 0.74 - lip * 0.53));
		ALBEDO = mix(ALBEDO, vec3(0.26), (stud + worn * 0.52) * weight);
		METALLIC = 0.27 + 0.51 * (stud + worn) * weight;
		ROUGHNESS = 0.49 + 0.32 * grit + 0.17 * stain + weight * (0.23 * seam - 0.15 * lip);
	} else if (COLOR.a < 0.63 || (COLOR.a > 0.81 && COLOR.a < 0.93)) {
		float seam = groove(abs(p.x) - 0.65, 0.016, pixel);
		float thread = sin(43.0 * p.y) * 0.5 + 0.5;
		vec2 twine = texture(twill, (p.xy + p.z * vec2(-0.42,0.31)) * vec2(0.47,0.77)).rg - 0.5;
		float cloth = dot(twine, vec2(2.8, 1.3));
		vec3 across = normalize(cross(NORMAL, abs(NORMAL.y) < 0.96 ? vec3(0,1,0) : vec3(0,0,1)));
		NORMAL = normalize(NORMAL + (across * twine.x + cross(across,NORMAL) * twine.y) * 1.42);
		float fold = cos(19.0 * p.y + 3.7 * p.x + 4.7 * p.z + 2.9 * sin(p.y * 3.7 + p.x * 3.0));
		ALBEDO *= 0.91 + weight * seam * (thread * 1.8 - 0.55) + 0.47 * grit + 0.24 * stain
			+ 0.3 * cloth * (1.0 - smoothstep(0.008, 0.038, pixel));
		if (COLOR.a > 0.52 && COLOR.a < 0.61) {
			ALBEDO *= 0.92 + 0.24 * fold;
		}
		ROUGHNESS = 0.79 + grit * 0.21;
		METALLIC = 0.0;
	} else if (COLOR.a > 0.90 && COLOR.a < 0.97) {
		// Backlit crash-couch panel, on the pilot-facing side of the bar.
		vec2 q = vec2(-p.x * 2.71, p.y);
		float rings = groove(length(q) - 0.67, 0.014, pixel) + groove(length(q) - 0.37, 0.01, pixel);
		float ticks = groove(min(abs(q.x), abs(q.y)), 0.007, pixel) * step(length(q), 0.84);
		float line = groove(fract(q.y * 4.5) - 0.5, 0.055, pixel);
		float data = line * step(1.12, abs(q.x)) * step(abs(q.x), 2.23 + 0.2 * sin(floor(q.y * 4.5)));
		ALBEDO = vec3(0.014, 0.025, 0.037);
		EMISSION *= 0.09 + weight * (rings + ticks + 0.64 * data);
	} else if (COLOR.a < 0.81) {
		float rib = cos(p.y * 29.0) * weight;
		ALBEDO *= 1.0 + rib * 0.32 + 0.17 * grit;
		ROUGHNESS = 0.68 - rib * 0.12;
		METALLIC = 0.0;
	}
}
