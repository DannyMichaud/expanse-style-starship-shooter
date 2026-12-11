// Space backdrop shared by space_sky.gdshader (the sky) and earth_bake.gdshader
// (bakes the Earth's disc once, see SpaceSky): procedural starfield, sun and
// an analytic Earth seen from high orbit. Everything is a function of the view
// direction alone, with no TIME, so the radiance cubemap stays static too.

uniform vec3 sun_dir = vec3(0.6, 0.35, -0.72);
uniform vec3 earth_dir = vec3(0.0, -1.0, 0.0);
uniform float earth_ang_radius = 0.94;
uniform float star_intensity = 0.68;
uniform mat3 earth_rot = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0));
uniform float sun_size = 0.006;

// Earth map: azimuthal equidistant projection around earth_dir whose edge
// lies EARTH_MAP_REACH x the disc's angular radius out. HDR colour is stored
// RGBM-encoded in an 8-bit texture.
const float EARTH_MAP_REACH = 1.02;
const float RGBM_RANGE = 8.0;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
			mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

float fbm(vec3 p, int octaves) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 7; i++) {
		if (i >= octaves) {
			break;
		}
		v += a * vnoise(p);
		p = p * 2.03 + vec3(1.7, 9.2, 3.1);
		a *= 0.5;
	}
	return v;
}

vec3 star_layer(vec3 d, float scale, float density, float bright) {
	vec3 p = d * scale;
	vec3 cell = floor(p);
	vec3 f = fract(p);
	vec3 col = vec3(0.0);
	float h = hash13(cell + 17.0);
	if (h < density) {
		vec3 o = hash33(cell) * 0.7 + 0.15;
		float dist = length(f - o);
		float mag = pow(hash13(cell + 5.3), 6.0);
		float core = smoothstep(0.09, 0.0, dist);
		float t = hash13(cell + 11.7);
		vec3 tint = mix(vec3(1.0, 0.72, 0.5), vec3(0.7, 0.82, 1.0), t);
		tint = mix(tint, vec3(1.0), 0.45);
		col = tint * core * (0.5 + mag * 8.0) * bright;
	}
	return col;
}

vec3 starfield(vec3 d) {
	vec3 col = vec3(0.0);
	col += star_layer(d, 180.0, 0.35, 0.7);
	col += star_layer(d, 420.0, 0.30, 0.35);
	col += star_layer(d, 90.0, 0.10, 1.2);
	// Milky Way band along a tilted great circle.
	vec3 gal_n = normalize(vec3(0.35, 0.6, -0.72));
	float band = 1.0 - abs(dot(d, gal_n));
	float b2 = band * band;
	float b4 = b2 * b2;
	float b = b4 * b4 * b2;
	if (b > 0.002) {
		float neb = fbm(d * 6.0, 5);
		float dust = fbm(d * 14.0 + 3.0, 4);
		vec3 mw = mix(vec3(0.35, 0.33, 0.42), vec3(0.55, 0.45, 0.35), neb) * b * (0.3 + 0.9 * neb);
		mw *= smoothstep(0.25, 0.65, dust + 0.2);
		col += mw * 0.072;
		col += star_layer(d, 700.0, 0.35 * b, 0.4 * b);
	}
	return col * star_intensity;
}

vec3 earth_surface(vec3 n, vec3 sd, vec3 view) {
	vec3 q = n;
	if (abs(determinant(earth_rot)) > 0.5) {
		q = earth_rot * n;
	}
	// Continents via warped fbm.
	vec3 warp = vec3(fbm(q * 1.5 + 4.1, 4), fbm(q * 1.5 + 9.7, 4), fbm(q * 1.5 + 1.3, 4));
	float land_n = fbm(q * 2.1 + warp * 1.4, 6);
	float land = smoothstep(0.55, 0.565, land_n);
	float coast = smoothstep(0.515, 0.55, land_n) * (1.0 - land);
	// Polar axis roughly perpendicular to the default nadir so the view is mid-latitudes.
	float lat = abs(dot(q, normalize(vec3(0.0, 0.35, 0.94))));

	// Ocean (skip noise when solid land)
	vec3 ocean = vec3(0.005, 0.03, 0.09);
	if (land < 0.999) {
		ocean = mix(vec3(0.005, 0.03, 0.09), vec3(0.01, 0.07, 0.16), fbm(q * 8.0, 3));
		ocean = mix(ocean, vec3(0.02, 0.16, 0.22), coast * 0.8);
	}

	// Land biomes (skip 13 noise octaves over open ocean unless near polar cap)
	float detail = 0.5;
	vec3 landc = vec3(0.08, 0.13, 0.05);
	if (land > 0.001 || lat > 0.72) {
		detail = fbm(q * 18.0, 5);
		if (land > 0.001) {
			float dry = smoothstep(0.35, 0.65, fbm(q * 3.0 + 7.0, 4) + (0.3 - abs(lat - 0.35)) * 0.8);
			vec3 green = mix(vec3(0.05, 0.11, 0.035), vec3(0.11, 0.15, 0.06), detail);
			vec3 desert = mix(vec3(0.36, 0.27, 0.16), vec3(0.5, 0.4, 0.26), detail);
			vec3 tundra = vec3(0.22, 0.22, 0.18);
			landc = mix(green, desert, dry);
			landc = mix(landc, tundra, smoothstep(0.62, 0.75, lat));
			float fine = fbm(q * 70.0 + 2.0, 4);
			landc *= (0.8 + 0.4 * detail) * (0.65 + 0.7 * fine);
			landc = mix(landc, vec3(0.3, 0.26, 0.2), smoothstep(0.62, 0.75, fine) * 0.5);
		}
	}

	vec3 albedo = mix(ocean, landc, land);
	float ice = smoothstep(0.80, 0.86, lat + (detail - 0.5) * 0.12);
	albedo = mix(albedo, vec3(0.8, 0.84, 0.88), ice);

	// Sheared frontal systems at several scales. Sample the turbulent
	// detail in the same warped coordinates so it follows the weather.
	vec3 flow = q * 6.7 + (warp - 0.5) * 2.8;
	float shear = fbm(flow * 0.77 + 8.1, 4);
	flow += vec3(1.1, -1.65, 0.72) * shear;
	float front = fbm(flow, 6);
	float fine_cloud = fbm(flow * 12.0 + vec3(front * 6.0), 5);
	float cl = front + (fine_cloud - 0.5) * 0.54;
	float clouds = smoothstep(0.47, 0.67, cl);
	clouds *= mix(0.58, 1.0, smoothstep(0.32, 0.68, fine_cloud));
	float cirrus = fbm(flow * vec3(4.0, 17.0, 5.0) + 4.0, 4);
	clouds = min(0.98, clouds + smoothstep(0.53, 0.75, cirrus) * 0.28);

	float ndl = dot(n, sd);
	float day = smoothstep(-0.08, 0.2, ndl);
	float lambert = max(ndl, 0.0);
	vec3 sun_col = vec3(1.0, 0.97, 0.92) * 2.2;
	// Warm terminator tint
	vec3 term = mix(vec3(1.0, 0.45, 0.2), vec3(1.0), smoothstep(0.0, 0.25, ndl));

	vec3 surf = albedo * sun_col * term * (lambert * 0.95 + 0.02 * day);
	// Ocean glint
	if (day > 0.001 && land < 0.999 && clouds < 0.999) {
		vec3 h = normalize(sd + view);
		float spec = pow(max(dot(n, h), 0.0), 120.0) * (1.0 - land) * (1.0 - ice) * (1.0 - clouds);
		surf += vec3(1.0, 0.9, 0.75) * spec * 3.0 * day;
	}

	vec3 cloud_col = vec3(0.95, 0.96, 1.0) * sun_col * term * (lambert * 0.9 + 0.03 * day);
	surf *= 1.0 - smoothstep(0.42, 0.61, front) * 0.36;
	cloud_col *= 0.58 + fine_cloud * 0.72;
	surf = mix(surf, cloud_col, clouds);

	// City lights on the night side (skip entirely on day side, oceans, and polar ice)
	float night = smoothstep(0.05, -0.15, ndl);
	if (night > 0.001) {
		if (land > 0.01 && ice < 0.99) {
			float city_n = fbm(q * 9.0 + 21.0, 4);
			float city_mask = land * (1.0 - ice) * smoothstep(0.55, 0.7, city_n);
			float city_mask2 = land * (1.0 - ice) * smoothstep(0.45, 0.62, city_n);
			float pts = smoothstep(0.55, 0.85, vnoise(q * 260.0)) + 0.35 * smoothstep(0.45, 0.75, vnoise(q * 70.0));
			surf += vec3(1.0, 0.62, 0.25) * (city_mask * 1.2 + city_mask2 * 0.3) * pts * night * (1.0 - clouds * 0.7) * 1.2;
		}
		// Faint earthshine / moonlight so the night side isn't pure black.
		surf += albedo * vec3(0.5, 0.6, 1.0) * 0.012 * night;
		surf += vec3(0.6, 0.65, 0.8) * clouds * 0.006 * night;
	}

	return surf;
}

// Earth sphere: centre at distance 1 along earth_dir, radius sin(earth_ang_radius).
bool earth_hit(vec3 d) {
	float R = sin(earth_ang_radius);
	float b = dot(d, normalize(earth_dir));
	return b > 0.0 && b * b - (1.0 - R * R) > 0.0;
}

// Surface plus atmosphere along a view ray d that hits the Earth.
vec3 earth_color(vec3 d) {
	vec3 sd = normalize(sun_dir);
	vec3 C = normalize(earth_dir);
	float R = sin(earth_ang_radius);
	float b = dot(d, C);
	float disc = max(b * b - (1.0 - R * R), 0.0);
	// Impact parameter (closest distance of view ray to centre), normalised to R.
	float closest = sqrt(max(1.0 - b * b, 0.0)) / R;
	float t = b - sqrt(disc);
	vec3 p = d * t;
	vec3 n = normalize(p - C);
	vec3 view = -d;
	vec3 col = earth_surface(n, sd, view);
	// Atmospheric scattering: thin shell hugging the limb.
	float inward = max(1.0 - closest, 0.0); // 0 at limb, grows toward disk centre
	float mu = clamp(dot(n, view), 0.0, 1.0);
	float rim = exp(-inward / 0.012);
	float haze = exp(-inward / 0.12) * 0.21 + (1.0 - mu) * 0.05;
	float ndl = dot(n, sd);
	float lit = smoothstep(-0.2, 0.35, ndl);
	vec3 atmo = mix(vec3(0.12, 0.3, 0.85), vec3(0.45, 0.7, 1.0), rim);
	col = mix(col, atmo * 1.4 * lit, clamp(rim * 0.85 * lit, 0.0, 1.0));
	col += vec3(0.06, 0.14, 0.38) * haze * lit;
	// Night-side airglow so the horizon still reads in darkness.
	col += vec3(0.016, 0.06, 0.14) * exp(-inward / 0.004) * (1.0 - lit) * 0.6;
	// Twilight band
	col += vec3(0.74, 0.25, 0.055) * rim * smoothstep(0.25, 0.0, abs(ndl)) * 0.4;
	return col;
}

// Stars and sun along a view ray d that misses the Earth.
vec3 space_color(vec3 d) {
	vec3 sd = normalize(sun_dir);
	vec3 col = starfield(d);
	float sa = acos(clamp(dot(d, sd), -1.0, 1.0));
	float disk = smoothstep(sun_size, sun_size * 0.85, sa);
	col += vec3(1.0, 0.96, 0.9) * disk * 60.0;
	col += vec3(1.0, 0.85, 0.65) * exp(-sa / (sun_size * 1.6)) * 2.0;
	col += vec3(1.0, 0.8, 0.6) * exp(-sa * 6.0) * 0.12;
	return col;
}

// Halo above the limb (in space), brighter on the sun side, over col.
vec3 limb_halo(vec3 col, vec3 d) {
	vec3 sd = normalize(sun_dir);
	vec3 C = normalize(earth_dir);
	float b = dot(d, C);
	if (b <= 0.0) {
		return col;
	}
	float above = sqrt(max(1.0 - b * b, 0.0)) / sin(earth_ang_radius) - 1.0;
	if (above <= 0.0) {
		return col;
	}
	vec3 limb_p = normalize(d * b - C); // horizon direction from Earth centre
	float ndl = dot(limb_p, sd);
	float lit = smoothstep(-0.3, 0.35, ndl);
	float halo = exp(-above / 0.0038) * 1.1 + exp(-above / 0.017) * 0.14;
	vec3 hc = mix(vec3(0.25, 0.5, 1.0), vec3(0.45, 0.7, 1.0), exp(-above / 0.01));
	hc += vec3(0.8, 0.3, 0.08) * smoothstep(0.3, 0.0, abs(ndl)) * 0.5;
	return col * (1.0 - clamp(halo * lit, 0.0, 0.9)) + hc * halo * (0.04 + lit * 1.2);
}

vec3 sky_color(vec3 d) {
	return limb_halo(earth_hit(d) ? earth_color(d) : space_color(d), d);
}

// --- Earth map ---

void earth_map_frame(out vec3 c, out vec3 e1, out vec3 e2) {
	c = normalize(earth_dir);
	e1 = normalize(cross(c, abs(c.x) < 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0)));
	e2 = cross(c, e1);
}

// Angular size of one map texel (radians) for a map `size` texels across.
float earth_map_texel(float size) {
	return earth_ang_radius * EARTH_MAP_REACH / (size * 0.5);
}

vec2 earth_map_uv(vec3 d) {
	vec3 c, e1, e2;
	earth_map_frame(c, e1, e2);
	float theta = acos(clamp(dot(d, c), -1.0, 1.0));
	vec2 p = vec2(dot(d, e1), dot(d, e2));
	float s = length(p);
	vec2 dir = s > 1e-7 ? p / s : vec2(0.0);
	return vec2(0.5) + dir * (0.5 * theta / (earth_ang_radius * EARTH_MAP_REACH));
}

// Direction for a map uv, clamped just inside the disc so texels past the
// limb repeat its edge (filtering at the limb then mixes nothing else in).
vec3 earth_map_dir(vec2 uv) {
	vec3 c, e1, e2;
	earth_map_frame(c, e1, e2);
	vec2 q = uv * 2.0 - 1.0;
	float r = length(q);
	float theta = min(r * earth_ang_radius * EARTH_MAP_REACH, earth_ang_radius * 0.999);
	vec2 dir = r > 1e-7 ? q / r : vec2(1.0, 0.0);
	return normalize(c * cos(theta) + (e1 * dir.x + e2 * dir.y) * sin(theta));
}

vec4 rgbm_encode(vec3 col) {
	float m = clamp(max(max(col.r, col.g), max(col.b, 1e-6)) / RGBM_RANGE, 1.0 / 255.0, 1.0);
	m = ceil(m * 255.0) / 255.0;
	return vec4(clamp(col / (m * RGBM_RANGE), 0.0, 1.0), m);
}

vec3 rgbm_decode(vec4 e) {
	return e.rgb * (e.a * RGBM_RANGE);
}
