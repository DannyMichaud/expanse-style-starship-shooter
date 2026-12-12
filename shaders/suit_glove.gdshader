shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 trim : source_color;
uniform sampler2D twill : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear : filter_linear_mipmap, repeat_enable;

void vertex() {
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = pow(COLOR.rgb,vec3(2.2));
	}
}

// Soften the thread as it becomes smaller than a pixel.
float band(float distance_to_line, float radius, float pixel) {
	float half_pixel = max(0.5 * pixel, 0.00001);
	return (1.0 - smoothstep(radius - half_pixel, radius + half_pixel, abs(distance_to_line)))
		* min(1.0, radius / half_pixel);
}

void fragment() {
	float kind = COLOR.a;
	bool finger = kind > 0.35 && kind < 0.55;
	// Material coordinates stay on the glove as the fingers curl.
	vec2 cloth = finger ? vec2(UV.x * 0.076, UV.y) : UV * vec2(0.31, 0.125);
	vec2 weave = texture(twill, cloth * 4.5).rg - 0.5;
	float rub = texture(wear, cloth * 18.0).r - 0.5;
	float abrasion = smoothstep(0.06,0.31,rub+0.28*weave.x);
	ALBEDO = COLOR.rgb * (1.0 + 0.57 * rub);
	ROUGHNESS = 0.73 + 0.14 * rub;
	SPECULAR = 0.32;
	if (finger) {
		float side = abs(fract(UV.x * 2.0 + 0.5) - 0.5) * 0.038;
		vec2 pixel = fwidth(cloth);
		float welt = band(side, 0.0018, pixel.x);
		float thread = band(side - 0.002, 0.00046, pixel.x);
		float stitch = cos(cloth.y * TAU / 0.0036) * (1.0 - smoothstep(0.0008, 0.0021, pixel.y));
		ALBEDO *= 1.0 - 0.49 * welt + 0.72 * weave.x;
		ALBEDO += vec3(0.16, 0.125, 0.086) * thread * (0.6 + 0.4 * stitch);

		// The index has a contrasting locator on its outer cover. The
		// softer grip side has shallow diagonal ribs, right up to the tip.
		float marker = band(UV.y - 0.023, 0.0031, pixel.y) * step(0.45, kind)
			* band(UV.x - 0.75, 0.115, fwidth(UV.x));
		ALBEDO = mix(ALBEDO, trim.rgb * (0.85 + rub), marker);
		float cover = band(UV.x-0.75,0.116,fwidth(UV.x));
		float edging = band(abs(UV.x-0.75)-0.117,0.009,fwidth(UV.x));
		ALBEDO *= 1.0-0.49*edging;
		ALBEDO += vec3(0.038,0.032,0.024)*cover*smoothstep(0.03,0.28,rub);
		// The binding and high points at the knuckles take the wear.
		float joint = band(UV.y-0.038,0.006,pixel.y)+band(UV.y-0.065,0.004,pixel.y);
		float exposed = (0.43*cover+0.52*joint+0.36*thread)*abrasion;
		ALBEDO += vec3(0.091,0.075,0.056)*exposed;
		ROUGHNESS -= 0.14*cover+0.09*exposed;
		float tread = smoothstep(0.002, 0.006, side) * step(UV.x, 0.5);
		float course = cloth.y + abs(cloth.x - 0.019) * 0.41;
		float rib = cos(course * TAU / 0.0044) * (1.0 - smoothstep(0.001, 0.0024, fwidth(course)));
		ALBEDO *= 1.0 - tread * (0.22 + 0.25 * rib);
		ROUGHNESS += tread * (0.066 * rib - 0.1) - 0.15 * marker;

		// Recover the fibre direction on the deformed surface.
		vec3 across = dFdx(VERTEX) * dFdy(UV.y) - dFdy(VERTEX) * dFdx(UV.y);
		across *= inversesqrt(max(dot(across, across), 1e-20));
		NORMAL = normalize(NORMAL + 1.8 * (weave.x * across + weave.y * cross(NORMAL, across)));
	} else if (kind > 0.85) {
		ALBEDO = trim.rgb;
		ROUGHNESS = 0.52;
	} else if (kind > 0.65) {
		float patch = band(UV.x - 0.25, 0.113, fwidth(UV.x));
		float seam = band(abs(UV.x - 0.25) - 0.105, 0.002, fwidth(UV.x));
		ALBEDO *= 1.0 + 0.73 * patch + 0.86 * weave.x;
		ALBEDO += vec3(0.083, 0.068, 0.047) * seam;
	} else if (kind > 0.55) {
		// Flexible rubber ribs over a stitched knuckle gusset. Abrasion
		// exposes the lighter binding around the loaded edge.
		vec2 flap = abs(UV - 0.5);
		float edge = length(max(flap - vec2(0.20,0.24),vec2(0.0)));
		float border = band(edge-0.15,0.024,fwidth(edge));
		float slot = band(abs(UV.y - 0.5) - 0.133, 0.052, fwidth(UV.y));
		float lip = band(abs(UV.y - 0.52) - 0.133, 0.057, fwidth(UV.y));
		float mask = band(UV.x - 0.5, 0.299, fwidth(UV.x));
		ALBEDO *= 0.86 + (0.61*lip-1.14*slot) * mask + 0.53*weave.x;
		ALBEDO += vec3(0.061,0.046,0.031)*border*(0.65+rub);
		float scraped = smoothstep(0.08,0.17,edge)*abrasion;
		ALBEDO += vec3(0.105,0.087,0.065)*scraped;
		ALBEDO *= 1.0-0.51*smoothstep(0.17,0.22,edge);
		ROUGHNESS = 0.55 + 0.28 * rub + 0.17*slot*mask;
	} else if (kind < 0.15) {
		METALLIC = kind < 0.05 ? 0.31 : 0.81;
		ROUGHNESS = 0.39 + 0.28 * rub;
	}
}
