// Space backdrop shared by space_sky.gdshader (the sky) and earth_bake.gdshader
// (bakes the Earth's disc once, see SpaceSky): procedural starfield, sun and
// an analytic Earth seen from high orbit. Everything is a function of the view
// direction alone, with no TIME, so the radiance cubemap stays static too.

uniform vec3 sun_dir = vec3(0.6, 0.35, -0.72);
uniform vec3 earth_dir = vec3(0.0, -1.0, 0.0);
uniform float earth_ang_radius = 0.94;
uniform float star_intensity = 0.27;
uniform mat3 earth_rot = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0));
uniform sampler2D surface_map : filter_linear, repeat_enable;
uniform sampler2D cloud_map : filter_linear, repeat_enable;
uniform sampler2D thermal_map : filter_linear_mipmap, repeat_enable;
uniform bool thermal_available = false;
uniform sampler2D night_map : filter_linear, repeat_enable;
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

vec3 star_layer(vec3 d, float scale, float density, float bright, float pixel) {
	vec3 p = d * scale;
	vec3 cell = floor(p);
	vec3 f = fract(p);
	vec3 col = vec3(0.0);
	float h = hash13(cell + 17.0);
	if (h < density) {
		vec3 o = hash33(cell) * 0.7 + 0.15;
		// Integrate the point spread across the pixel footprint. Only
		// broaden the tangent plane. Broadening the depth would bring
		// invisible stars into view as the camera zooms out.
		vec3 delta = f - o;
		float along = dot(delta, d);
		float radial = max(0.0, dot(delta, delta) - along * along);
		float footprint = scale * pixel;
		float blur = 1.0 + 52.5 * footprint * footprint;
		float mag = pow(hash13(cell + 5.3), 6.0);
		float core = exp(-315.0 * (along * along + radial / blur)) / blur;
		// Stars smaller than the sampling grid merge into the background.
		core *= 1.0 - smoothstep(0.25, 0.58, footprint);
		float t = hash13(cell + 11.7);
		vec3 tint = mix(vec3(1.0, 0.72, 0.5), vec3(0.7, 0.82, 1.0), t);
		tint = mix(tint, vec3(1.0), 0.45);
		col = tint * core * (0.5 + mag * 8.0) * bright;
	}
	return col;
}

vec3 starfield(vec3 d, float pixel) {
	vec3 col = vec3(0.0);
	col += star_layer(d, 180.0, 0.35, 0.7, pixel);
	col += star_layer(d, 420.0, 0.30, 0.35, pixel);
	col += star_layer(d, 90.0, 0.10, 1.2, pixel);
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
		col += star_layer(d, 700.0, 0.35 * b, 0.4 * b, pixel);
	}
	return col * star_intensity;
}

// Earth-fixed frame. The camera starts over the North Atlantic. One set
// of coordinates keeps the coastlines in registration at the terminator.
vec2 atlas_uv(vec3 n) {
	vec3 q = earth_rot * n;
	return vec2(0.5 + atan(q.x, q.z + 1e-8) / TAU,
			clamp(0.5 - asin(clamp(q.y, -1.0, 1.0)) / PI, 0.0005, 0.9995));
}

// Intersect a ray leaving the ground with the cloud shell. Looking up the
// view ray yields parallax. Looking into the sun gives the shadow footprint.
vec3 cloud_point(vec3 n, vec3 ray, float height) {
	float h = max(dot(n, ray), 0.0);
	return normalize(n + ray * (sqrt(h * h + height * (2.0 + height)) - h));
}

// The thermal image also sees cold ground. Raise the threshold with
// latitude and fade into the global visible composite towards the poles.
float cover(vec3 n, float level) {
	vec2 uv = atlas_uv(n);
	float lat = abs(uv.y - 0.5);
	if (thermal_available && lat < 0.32) {
		float ir = textureLod(thermal_map, uv, level).r;
		// In a cold front the small cells run into each other. In a
		// warm pocket the same brightness describes an isolated tower.
		// Use the surrounding weather for the threshold, keeping holes
		// in the low deck in register with the satellite image.
		float regional = textureLod(thermal_map, uv, 5.4).r;
		float base = 0.21 + 0.41 * smoothstep(0.055, 0.30, lat);
		float bank = smoothstep(-0.08, 0.32, regional - base);
		base += 0.093 - 0.164 * bank;
		ir = mix(ir, max(ir, regional), 0.28 * bank);
		float front = pow(clamp((ir - base) / (1.0 - base), 0.0, 1.0), 1.32);
		if (lat < 0.21) {
			return front;
		}
		float pole = textureLod(cloud_map, uv, 0.0).r;
		return mix(front, pole, smoothstep(0.21, 0.32, lat));
	}
	return textureLod(cloud_map, uv, 0.0).r;
}

// Optical path in vertical air columns. At the horizon the curvature of
// Earth limits the path to roughly sqrt(pi * radius / (2 * scale_height)).
// Use the same source and extinction on both sides of the silhouette.
const float HORIZON_PATH = 35.0;
vec3 through_air(vec3 behind, float path, float sun_height, float phase, float air_light) {
	vec3 transmittance = exp(-path * vec3(0.046, 0.093, 0.188));
	float daylight = smoothstep(-0.115, 0.29, sun_height);
	float sunset = smoothstep(-0.16, -0.015, sun_height) * (1.0 - smoothstep(0.0, 0.19, sun_height));
	float grazing = smoothstep(1.0, HORIZON_PATH, path);
	vec3 source = mix(vec3(0.22, 0.45, 0.87), vec3(0.54, 0.83, 1.19), grazing);
	source *= air_light * daylight * (0.21 + 0.77 * max(sun_height, 0.0)) * (0.96 + 0.13 * phase * phase);
	source += vec3(0.75, 0.205, 0.047) * sunset * (0.085 + 0.24 * grazing);
	// A thin, much dimmer night layer remains visible past sunset.
	float night = (1.0 - daylight) * sqrt(grazing);
	source += vec3(0.0064, 0.021, 0.048) * night;
	return behind * transmittance + source * (1.0 - transmittance);
}

// Resolve broken banks within the satellite footprint. Wind the
// small cells around the larger ones in Earth space so that lighting,
// ground shadow and the sky bake all see the same cloud edges.
float cell_height(vec3 n) {
	// Shear two different scales of cloud along a front. A changing
	// mixture of the two avoids scaling world coordinates by noise,
	// which would stretch streaks across the edges of weather systems.
	float regime = smoothstep(0.24, 0.78, vnoise(n * 36.0));
	vec3 wind = cross(vec3(0.19, 1.0, 0.43), n);
	vec3 q = n * 274.0;
	float roll = vnoise(q * 0.34) - 0.5;
	q += wind * roll * (0.96 + 1.74 * regime);
	float bank = vnoise(q) - 0.5;
	vec3 curl = cross(wind, n) * bank + wind * roll;
	float tower = vnoise(q.zxy * 3.19 + curl.zxy * 1.45) - 0.5;
	float cap = vnoise(q.yzx * 6.27 + 2.18 * curl.yzx + tower) - 0.5;
	return mix(0.68 * bank + 0.32 * tower, 0.28 * bank + 0.72 * tower, regime)
			+ cap * (0.25 + 0.15 * regime);
}

// The deep Atlantic in the source is almost uniformly RGB(2,5,20).
// Compression desaturates the narrow band of water beside bright land.
float water_mask(vec3 rgb) {
	float land = max(rgb.r, rgb.g);
	return max(1.0 - smoothstep(0.036, 0.11, land), smoothstep(0.018, 0.084, rgb.b - land));
}

vec3 earth_surface(vec3 n, vec3 sd, vec3 view) {
	vec2 uv = atlas_uv(n);
	float nl = dot(n, sd);
	float nv = max(0.0, dot(n, view));
	float day = smoothstep(-0.085, 0.125, nl);
	// Sample the maps as raw data so the canvas bake and linear sky
	// shader see the same values even on compatibility renderers.
	vec3 rgb = textureLod(surface_map, uv, 0.0).rgb;
	float ocean = water_mask(rgb);
	// Follow the atlas resolution, correcting for converging meridians.
	vec2 step_uv = vec2(1.52 / max(sin(PI * uv.y), 0.33), 1.52) / vec2(textureSize(surface_map, 0));
	vec3 east = textureLod(surface_map, uv + vec2(step_uv.x, 0.0), 0.0).rgb;
	vec3 west = textureLod(surface_map, uv - vec2(step_uv.x, 0.0), 0.0).rgb;
	vec3 north = textureLod(surface_map, uv - vec2(0.0, step_uv.y), 0.0).rgb;
	vec3 south = textureLod(surface_map, uv + vec2(0.0, step_uv.y), 0.0).rgb;
	float bank = 1.0 - 0.25 * (water_mask(east) + water_mask(west) + water_mask(north) + water_mask(south));
	vec3 local = 0.25 * (east + west + north + south);
	vec3 terrain = rgb + 0.62 * (rgb - local) * smoothstep(0.72, 1.0, bank);
	terrain = mix(terrain, local, 0.49 * (1.0 - smoothstep(0.46, 0.82, bank)));
	vec3 albedo = pow(clamp(terrain, vec3(0.0), vec3(1.0)), vec3(2.2)) * 1.07;
	// Sample the near and far parts of a column at separate ray
	// intersections. Towering banks occlude the lower deck and project
	// longer shadows, particularly at sunrise and near the limb.
	const float LOW = 0.00044;
	const float HIGH = 0.00165;
	vec3 lower = cloud_point(n, view, LOW);
	vec3 upper = cloud_point(n, view, HIGH);
	// The surface footprint of a texel stretches at the limb. Filter
	// the grazing samples to keep distant cloud cover stable in orbit.
	float level = clamp(-log2(max(0.01, nv) * 2.0), 0.0, 3.0);
	float low = cover(lower, level);
	float high = cover(upper, level);
	vec3 shade_foot = cloud_point(n, sd, LOW);
	float detail = smoothstep(0.14, 0.50, nv);
	float micro = cell_height(lower);
	float shadow = cover(shade_foot, level + 0.55);
	shadow = clamp(shadow + 1.99 * detail * cell_height(shade_foot) * shadow * (1.0 - shadow), 0.0, 1.0);
	float anvil = cover(cloud_point(n, sd, HIGH), level + 0.55);
	float sunlit = exp(-2.08 * (shadow * shadow + smoothstep(0.38, 0.92, anvil)));
	vec3 white = vec3(1.0, 0.975, 0.94);
	vec3 sun = mix(vec3(1.0, 0.39, 0.19), white, smoothstep(-0.025, 0.28, nl));
	vec3 direct = sun * max(nl, 0.0) * 1.42;
	vec3 skylight = vec3(0.032, 0.058, 0.105) * day;
	// Wind streaks modulate the breadth of the specular lobe. Preserve
	// integrated energy as the lobe narrows in calm water.
	float swell = fbm(n * 38.0 + 1.9 * vnoise(n * 9.0), 3);
	float rough = clamp(1.95 * swell - 0.23, 0.0, 1.0);
	float exponent = mix(178.0, 49.0, rough);
	// Surface roughness breaks up the return from the sky. Confine the
	// stronger green backscatter to shallow water inferred from the shoreline.
	float streak = vnoise(n * vec3(113.0, 492.0, 87.0) + 13.5 * swell);
	float sea_state = smoothstep(0.29, 0.67, swell + 0.24 * (streak - 0.5));
	vec3 water = mix(vec3(0.001, 0.004, 0.018), vec3(0.003, 0.049, 0.088), sea_state);
	float shelf = smoothstep(0.03, 0.80, bank) * (0.22 + 0.96 * streak) * (0.46 + 0.72 * rough);
	water += shelf * vec3(0.014, 0.087, 0.065);
	albedo = mix(albedo, water, ocean);
	vec3 color = albedo * (direct * sunlit + skylight);
	float glint = max(dot(reflect(-sd, n), view), 0.0);
	float fresnel = 0.023 + 0.94 * pow(1.0 - nv, 5.0);
	color += sun * (pow(glint, exponent) * (exponent + 2.0) * 0.096 + pow(glint, 14.0) * 0.42) * fresnel * ocean * day * sunlit;
	// Water also reflects the weather in the opposite direction. Filter
	// across more of the cloud bank where the waves broaden the return.
	if (ocean * day > 0.001) {
		vec3 reflected = cloud_point(n, reflect(-view, n), 0.0012);
		float sky_cover = cover(reflected, level + 2.8 + 2.6 * rough);
		color += ocean * min(0.26, fresnel) * day * (0.11 + 0.88 * nl)
				* mix(vec3(0.028, 0.085, 0.19), white, sky_cover * sky_cover);
	}
	float skyglow = 0.0;
	float nocturnal = 1.0 - smoothstep(-0.14, 0.038, nl);
	if (nocturnal > 0.0) {
		vec3 night = textureLod(night_map, uv, 0.0).rgb;
		float city = max(0.0, night.r - night.b * 0.48 - 0.049);
		// The underside of the bank sees a wider pool of ground lights
		// than the line of sight to the surface, especially near the limb.
		vec2 below = atlas_uv(lower);
		vec2 radius = 0.8 / vec2(textureSize(night_map, 0));
		vec3 halo = 0.25 * (textureLod(night_map, below + radius, 0.0).rgb
				+ textureLod(night_map, below - radius, 0.0).rgb
				+ textureLod(night_map, below + vec2(radius.x, -radius.y), 0.0).rgb
				+ textureLod(night_map, below - vec2(radius.x, -radius.y), 0.0).rgb);
		skyglow = max(0.0, halo.r - 0.48 * halo.b - 0.049);
		color += nocturnal * (vec3(1.0, 0.54, 0.19) * city * city * 1.76 + albedo * 0.013);
	}
	// The wind stretches the upper layers over the more compact
	// convective cells. Vary direction and shear over each weather
	// system. Suppress fine billows over continuous cold cloud.
	float front = cover(upper, 4.1);
	float overcast = smoothstep(0.33, 0.78, front);
	vec3 wind = cross(vec3(0.19, 1.0, 0.43), upper);
	wind += (vnoise(upper * 19.0) - 0.5) * cross(upper, wind);
	float ahead = cover(normalize(upper - 0.007 * wind), level + 1.0);
	float cirrus = vnoise(upper * 282.0 - wind * (14.0 * vnoise(upper * 28.0)));
	// Thin, advected ice spreads past the upwind edge. Weight it by
	// the neighbouring bank rather than repeating the same noisy rim.
	float downwind = cover(normalize(upper - 0.015 * wind), level + 1.8);
	float overhang = smoothstep(0.31, 0.72, 0.58 * ahead + 0.42 * downwind)
			* (0.10 + 0.65 * cirrus) * (1.0 - 0.43 * overcast);
	float crest_height = cell_height(upper) * (1.0 - overcast * 0.74);
	float windward = cell_height(cloud_point(lower, sd, 0.00031));
	float wind_density = cover(normalize(lower + sd * 0.00084), level);
	float fine_shadow = (micro - windward + 1.65 * (low - wind_density)) * detail;
	micro *= mix(0.31, 1.0, detail) * (1.0 - 0.56 * overcast);
	float thick = 1.0 / (nv * 0.72 + 0.28);
	float base = clamp(low + micro * 2.08 * low * (1.0 - low), 0.0, 1.0);
	float top = smoothstep(0.4, 0.89, high + (0.08 + 0.29 * detail) * crest_height);
	float veil = 1.0 - exp(-base * base * 2.35 * thick);
	float canopy = 1.0 - exp(-(top * 2.55 + overhang) * thick);
	vec3 diffuse = skylight + vec3(0.0018, 0.0032, 0.0064);
	// Trace sunlight down to the low bank and compare optical depths
	// along the tangent. At low sun even a shallow bank has a bright
	// up-sun face while its opposite slope sees mainly blue sky.
	float over = cover(cloud_point(lower, sd, HIGH - LOW), level + 0.42);
	float rim = cover(normalize(upper + sd * 0.0012), level);
	float incidence = max(dot(upper, sd) + 0.025, 0.0);
	float slope = detail * smoothstep(-0.01, 0.12, nl) * (1.0 - max(nl, 0.0));
	float lee = cover(normalize(upper - sd * 0.0012), level);
	float relief = clamp(1.66 * (lee - rim) + 0.50 * crest_height, -0.41, 0.58);
	float shade = 1.0 - 0.69 * smoothstep(0.39, 0.91, over);
	float low_light = max(0.0, incidence * (0.55 + 0.71 * low + 0.54 * micro)
			+ slope * clamp(fine_shadow * 1.24, -0.44, 0.46));
	float high_light = max(0.0, incidence * (0.95 + 0.64 * high + 0.73 * crest_height) + slope * relief);
	vec3 deck = sun * low_light * shade + diffuse;
	vec3 crest = sun * high_light + diffuse;
	color = mix(mix(color, deck, veil), crest, canopy);
	// The lower air column lies in the same shadow as the ground.
	// About 29% lies below 2.8 km and 72% below the 10.5 km deck.
	float dark = 0.29 * (1.0 - sunlit) + 0.43 * smoothstep(0.35, 0.88, anvil);
	float air_light = 1.0 - detail * dark * (1.0 - veil) * (1.0 - canopy);
	color += vec3(1.0, 0.48, 0.16) * (nocturnal * skyglow * (0.026 + 0.41 * veil) * (1.0 - 0.9 * canopy));
	float path = inversesqrt(nv * nv + 1.0 / (HORIZON_PATH * HORIZON_PATH));
	return through_air(color, path, nl, dot(view, sd), air_light);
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
	vec3 n = normalize(d * (b - sqrt(disc)) - C);
	return earth_surface(n, sd, -d);
}

// Stars and sun along a view ray d that misses the Earth.
vec3 space_color(vec3 d, float pixel) {
	vec3 sd = normalize(sun_dir);
	float sa = acos(clamp(dot(d, sd), -1.0, 1.0));
	// Contrast drops around the sun and the sunlit edge of the planet.
	// Evaluate the illumination of the nearest point on the limb, so
	// faint stars remain visible over the night side in the same shot.
	vec3 c = normalize(earth_dir);
	float b = dot(c, d);
	vec3 lateral = (d - c * b) * inversesqrt(max(1.0 - b * b, 1e-5));
	float horizon = cos(earth_ang_radius);
	vec3 limb_normal = lateral * horizon - c * sin(earth_ang_radius);
	float daylight = smoothstep(-0.16, 0.53, dot(limb_normal, sd));
	float glare = smoothstep(horizon - 0.53, horizon, b) * daylight;
	vec3 col = starfield(d, pixel) * (1.0 - 0.982 * glare) * smoothstep(0.025, 0.51, sa);
	float disk = 1.0 - smoothstep(sun_size * 0.85, sun_size, sa);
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
	// Exponential molecular density above a tangent ray, with an
	// 8.2 km scale height on a 6371 km sphere. Skip empty outer space.
	if (above > 0.026) {
		return col;
	}
	vec3 limb_p = normalize(d * b - C);
	// A shallow upper-atmosphere tail softens the falloff beyond
	// the optically dense layer, sharing its horizon boundary.
	float path = HORIZON_PATH * (0.973 * exp(-above * 777.0) + 0.027 * exp(-above * 250.0));
	float sun = dot(limb_p, sd);
	vec3 air = through_air(col, path, sun, dot(d, sd), 1.0);
	// Extend the twilight high above the unlit ground. The visible
	// horizon of a high layer reaches further into the night side.
	float lift = sqrt(2.0 * above);
	float grazing = smoothstep(-0.075, 0.05, sun + lift) * (1.0 - smoothstep(-0.07, 0.12, sun));
	air += vec3(0.126, 0.056, 0.019) * grazing * (1.0 - exp(-0.31 * path)) * smoothstep(0.0, 0.002, above);
	// Approximate the tangent path through a thin emitting layer.
	// A sharp outer falloff and a longer inner tail keep the faint
	// night glow distinct from the blue daylight scattering below.
	float night = 1.0 - smoothstep(-0.22, 0.06, sun);
	if (night > 0.0 && above > 0.003 && above < 0.020) {
		float wave = vnoise(36.0 * limb_p + 2.4 * vnoise(10.0 * limb_p));
		float h = above - 0.0137 - 0.0015 * (wave - 0.5);
		float distance_to_layer = h * (h > 0.0 ? 604.0 : 192.0);
		float airglow = exp(-distance_to_layer * distance_to_layer);
		airglow *= night * (0.12 + wave) * smoothstep(0.003, 0.008, above);
		air += vec3(0.0015, 0.0039, 0.0033) * airglow;
	}
	return air;
}

vec3 sky_color(vec3 d) {
	return limb_halo(earth_hit(d) ? earth_color(d) : space_color(d, 0.0), d);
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
	float theta = min(r * earth_ang_radius * EARTH_MAP_REACH, earth_ang_radius * 0.999998);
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
