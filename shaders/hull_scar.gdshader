shader_type spatial;
// A single pooled disc per hit. UV is the undeformed radial coordinate,
// with +X pointing downrange. The custom data rides along on detached hulls.
render_mode blend_mix, depth_draw_never, cull_back;
global uniform float battle_now;
uniform sampler2D damage_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D hull_depth : hint_depth_texture, repeat_disable, filter_nearest;
varying vec4 custom;
varying float diameter;
varying vec3 across;
varying vec3 along;
varying float aspect;
varying float rise;
varying vec2 sheet;
varying vec3 torn;

void vertex() {
	custom = INSTANCE_CUSTOM;
	diameter = length(MODEL_MATRIX[2].xyz);
	across = MODELVIEW_MATRIX[0].xyz / max(0.0001,diameter);
	float width = max(0.0001,length(MODELVIEW_MATRIX[1].xyz));
	along = MODELVIEW_MATRIX[1].xyz / width;
	aspect = diameter / width;
	bool recessed = custom.y > 1.5;
	float seed = fract(custom.y) * 61.0;
	float size = abs(custom.z);
	float r = length(UV);
	float a = atan(UV.y, UV.x + 0.00001);
	// Keep the dominant bends broad on the twenty-sided crest.
	// Perturb the torn corners independently of the broader folds.
	float tooth = sin(8.0*a + seed*0.89 + 1.24*cos(3.0*a + seed*0.35));
	float shear = 0.084*sin(a*2.0+seed) + 0.038*sin(a*5.0-seed) + 0.052*cos(a*3.0+seed);
	shear += tooth*0.052 - 0.036*cos(a + seed*0.79);
	float fold = smoothstep(-0.84, 0.98, 0.69*sin(4.0*a + seed) + 0.5*cos(7.0*a - seed*1.1));
	float wall = smoothstep(0.194, 0.332, r) * (1.0 - smoothstep(0.332, 0.505, r));
	float exit_scale = custom.z < 0.0 ? 0.86 : 0.49;
	// Compress the bore and lip of glancing hits without shrinking the soot.
	float relief = 1.0 - smoothstep(0.39, 0.83, r);
	VERTEX.xy *= 1.0 + relief * (mix(0.42, 1.0 + shear, size) - 1.0);
	// Blowback strips paint well beyond the deformed metal, especially
	// at exits. Only stretch the outer skirt. Leave the bore registered
	// to the real aperture and keep a short edge on the upstream side.
	float fan = 0.47 + 0.24*cos(a) + 0.12*sin(3.0*a + seed) + 0.13*tooth;
	float blown = custom.z < 0.0 ? 1.18 : 0.42;
	VERTEX.xy *= 1.0 + fan * blown * smoothstep(0.332,1.0,r);
	rise = mix(0.011,exit_scale * (0.018 + 0.079 * fold + 0.010 * tooth),size) * (1.0 + 0.22 * cos(a));
	VERTEX.z += wall * rise;
	torn = vec3(0.0);
	if (recessed) {
		// Fractured skin, liner, then the dark pocket. The crease of
		// the actual aperture stands forward of the opaque hull.
		float throat = 1.0 - smoothstep(0.194, 0.258, r);
		VERTEX.z -= throat * (0.042 + 0.019 * tooth + 0.015 * shear);
		VERTEX.z -= 0.106 * (1.0 - smoothstep(0.121, 0.194, r));
		VERTEX.z -= 0.070 * (1.0 - smoothstep(0.0, 0.121, r));
		VERTEX.xy += vec2(0.011, -0.008) * throat;
	}
	if (abs(UV2.y) > 0.5) {
		float t = UV2.x;
		float id = abs(UV2.y);
		float edge = sign(UV2.y);
		float jerk = sin(seed + id * 2.73);
		float kink = sin(seed * 1.21 - id * 4.78);
		vec2 radial = normalize(UV);
		vec2 tangent = vec2(-radial.y, radial.x);
		float reach = t * (0.051 + 0.029 * jerk + 0.016 * edge * kink);
		VERTEX.xy += radial * reach * (0.15 + 0.85 * kink + 0.39 * t);
		VERTEX.xy += tangent * (0.035 * jerk * t - 0.013 * edge * t * t);
		VERTEX.z += reach * (0.86 + 0.43 * exit_scale - 0.21 * t);
		torn = vec3(t, edge, 1.0);
		if (!recessed) {
			VERTEX = vec3(0.0);
		}
	}
	// The second layer sits behind the torn metal. Its coordinates must
	// not stretch with the deformed UVs at the edge of the opening.
	sheet = VERTEX.xy * (2.0/mix(0.42,1.0,size));
}

// Distance down one tapered layer in local aperture coordinates. Use
// the conjugate form of the root to keep the near edge stable on axis.
float wall_depth(vec2 p, vec2 ray, float radius, float taper) {
	float b = dot(p,ray) + radius*taper;
	float c = max(0.0,radius*radius - dot(p,p));
	float disc = max(0.0,b*b + c*(dot(ray,ray) - taper*taper));
	return clamp(c/max(0.00001,b+sqrt(disc)),0.0,1.0);
}

// Keep the integrated brightness of a thin edge when it becomes subpixel.
float filament(float distance_to_edge, float width, float pixel) {
	float aa = max(pixel * 0.60, 0.0001);
	return (1.0 - smoothstep(max(0.0, width-aa), width+aa, abs(distance_to_edge)))
		* min(1.0, width/aa);
}

void fragment() {
	vec2 p = UV;
	float r = length(p);
	bool recessed = custom.y > 1.5;
	float seed = fract(custom.y) * 61.0;
	float size = abs(custom.z);
	float pixel = max(fwidth(r), 0.0001);
	float detail = 1.0 - smoothstep(0.016, 0.10, pixel);
	// Project wear across the deformed sheet. The free strips use
	// distance along their length as they curl away from it.
	vec2 sample_at = mix(sheet, p + vec2(0.12, 0.17)*torn.x, torn.z);
	float patchwork = 2.4 * (texture(damage_noise, sample_at * 0.27 + seed).r - 0.5);
	float flake = 2.4 * (texture(damage_noise, sample_at * 0.96 - seed).r - 0.5);
	float grain = 2.5 * (texture(damage_noise, sample_at * 3.3 + seed).r - 0.5);
	float grit = 2.5 * (texture(damage_noise, sample_at * 7.4 - seed).r - 0.5);
	float edge = r - detail * (0.021 * flake + 0.009 * grain);
	float hole = (1.0 - smoothstep(0.23, 0.252 + pixel, edge)) * smoothstep(0.0, 0.36, size);
	float root = 1.0 - smoothstep(0.0, 0.126, abs(edge - 0.309));
	// Two offset faults in the sheet. The paint peels back on the long
	// side of a split and the dark gap narrows towards the tip.
	vec2 bend = vec2(seed, seed*1.67 + 0.83);
	vec2 fault = sheet.x*cos(bend) + sheet.y*sin(bend) + vec2(0.094,-0.132);
	fault += vec2(0.031,-0.052)*patchwork + 0.014*flake + 0.004*grain;
	float split = abs(fault.x) < abs(fault.y) ? fault.x : fault.y;
	float sweep = dot(sheet, vec2(cos(seed*0.29), sin(seed*0.29)));
	float reach = 1.0 - smoothstep(0.29, 0.655, r + 0.35*sweep + 0.057*patchwork);
	reach *= 1.0 - smoothstep(0.72, 0.86, r);
	float span = max(fwidth(abs(split)), 0.5*pixel);
	float crack = filament(split, 0.0045*reach, span) * size * detail;
	float peel = filament(split - 0.005*reach, 0.006*reach, span) * size * detail;
	// A short fault branches off the larger split through the
	// coating. Keep the branch inside the shattered paint.
	float fork = fault.x - 0.53 * (fault.y - 0.33) + 0.009 * grain;
	float branch = filament(fork, 0.0027 * reach, max(fwidth(fork), pixel));
	branch *= smoothstep(0.31, 0.35, fault.y) * (1.0 - smoothstep(0.36, 0.53, fault.y));
	crack = max(crack, branch * size * detail);
	float bare = r + 0.052*patchwork + 0.038*flake + 0.014*grain - 0.067*peel;
	float chip = smoothstep(0.56, 0.95, grain + grit*0.20 - 0.44*flake) * reach * detail;
	// Shallow marks retain a patch of rough blackened coating inside.
	float blister = smoothstep(0.11, 0.28, r + 0.09*patchwork + 0.064*flake);
	float skin = (1.0 - smoothstep(0.301, 0.343 + pixel, bare)) * mix(blister, 1.0, size);
	float glint = peel * smoothstep(-0.47,0.28,grain - 0.57*flake);
	float metal = max(max(skin, glint), chip) * (1.0-crack);
	// Ragged coating, a narrow oxide film on the exposed stock, then
	// polished folds. The steel stays visible between glowing edges.
	// A broad stain follows the skirt, with narrow streaks through the
	// oxide where spall swept past. Sample along the projected hit axis
	// and fade high frequencies with the same footprint as the cracks.
	// Spall spreads around a straight-on strike. Glancing strikes drag
	// it into a fan along the flight path instead.
	vec2 radial_uv = p * (0.25 + 0.69 / max(0.31, r));
	vec2 swept_uv = vec2(p.x*0.47, p.y*1.43 / (0.82 + 0.39*p.x));
	vec2 streak_uv = mix(radial_uv, swept_uv, smoothstep(1.01,1.67,aspect));
	streak_uv += seed + patchwork*0.023 + flake*0.011;
	float drag = (texture(damage_noise,streak_uv).r - 0.5) * 2.0;
	float ash = length(p - vec2(0.063,0.0)) + 0.16*patchwork + 0.058*flake + 0.024*grain;
	ash += detail * (0.034*grit - 0.11*drag);
	float outer = 1.0 - smoothstep(0.79,0.976,r);
	float soot = (1.0 - smoothstep(0.38, 0.96, ash)) * outer;
	float abrasion = smoothstep(0.37,0.77,drag + 0.24*grain + 0.16*flake);
	abrasion *= smoothstep(0.31,0.42,r) * (1.0 - smoothstep(0.42,0.89,ash)) * detail * outer;
	// Small nearby grazes expose intermittent flecks and gouges. An
	// intact coating never acquires the continuous lip of a bore.
	float intact = 1.0 - smoothstep(0.12,0.42,size);
	float islands = smoothstep(-0.12,0.57,0.57*patchwork + flake - 0.32*grain);
	metal *= 1.0 - intact * (1.0 - islands);
	metal = max(metal, abrasion * (1.0 - crack) * (0.86 - 0.48*size));
	float oxide = smoothstep(0.253, 0.336, bare);
	float shine = smoothstep(-0.47,0.64,flake + 0.58*grain - 0.28*patchwork);
	vec3 steel = mix(vec3(0.076,0.082,0.093), vec3(0.34,0.36,0.38), shine);
	steel *= mix(vec3(1.0), mix(vec3(0.68,0.75,0.91), vec3(0.92,0.60,0.39), oxide), oxide);
	float elapsed = battle_now - custom.x;
	float fraction = clamp(elapsed / max(abs(custom.w), 0.001), 0.0, 1.0);
	float heat = max(0.0, 1.0 - fraction * (1.42 + 0.17*grain - 0.25*patchwork));
	float molten = smoothstep(-0.31, 0.49, patchwork + 0.51*flake + 0.21*grain - 0.42*fraction);
	float bead = filament(edge-0.279 + 0.012*patchwork, 0.008, pixel);
	bead *= 0.55 + 0.52*shine + 0.23*grit;
	float glow = molten * (bead * (0.68 + 2.37*molten) + root*root * (0.009 + 0.28*molten));
	glow *= (1.0 - 0.88*crack) * (1.0 - intact * (1.0 - islands));
	// Clip the mark where its supporting opaque plate ends. Account for
	// both the raised lip and the longer sight line at grazing angles.
	float depth = texture(hull_depth, SCREEN_UV).r;
	float ndc = mix(CLIP_SPACE_FAR, 1.0, depth);
	vec4 support = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, ndc, 1.0);
	float gap = VERTEX.z - support.z / max(support.w, 0.0000001);
	float plane = max(0.06, abs(dot(VIEW, NORMAL)));
	float limit = max(0.04, diameter * (0.057 + 0.14 * root));
	float backed = 1.0 - smoothstep(limit, limit * 1.4, gap * plane);
	if (recessed) {
		backed = max(backed, 1.0 - smoothstep(0.47, 0.58, r));
	}
	vec3 plate = NORMAL;
	vec3 normal = cross(dFdx(VERTEX), dFdy(VERTEX));
	float sign_z = dot(normal, NORMAL) < 0.0 ? -1.0 : 1.0;
	NORMAL = normalize(NORMAL * 0.000001 + normal * sign_z);
	// Small curls in the bright torn edge break up broad specular facets.
	vec3 radial = (across*p.x + along*p.y) / max(0.001,r);
	vec3 curl = cross(radial,plate) * (flake+0.6*grit) + radial * grain;
	// Blend the face normals with the slope of the actual raised profile.
	// Keep a sharp crease at a split, a rolled edge on the intact lip.
	float inside = clamp((r-0.194)/0.138,0.0,1.0);
	float outside = clamp((r-0.332)/0.173,0.0,1.0);
	float slope = rise*12.0*(inside*(1.0-inside)/0.138 - outside*(1.0-outside)/0.173);
	vec3 rolled = normalize(plate - radial*slope);
	NORMAL = normalize(mix(NORMAL,rolled,detail*0.64*(1.0-crack)) + 0.22*detail*root*curl);
	vec3 charred = mix(vec3(0.004,0.005,0.007),vec3(0.024,0.013,0.008),shine);
	charred *= 0.78 + 0.35*flake + 0.19*grain;
	ALBEDO = mix(charred, steel * (0.31 + 0.24*shine + 0.13*grit), metal) * (1.0-crack);
	ROUGHNESS = mix(0.94, 0.72 - 0.27*shine, metal);
	SPECULAR = mix(0.10, 0.50, metal);
	METALLIC = metal * 0.84;
	ALPHA = backed * clamp(soot * (0.99 + 0.17*grain) + hole + crack + 0.56*peel + metal, 0.0, 1.0);
	if (recessed) {
		ALPHA = max(ALPHA, 1.0 - smoothstep(0.39, 0.49, r));
	}
	vec3 hot = mix(vec3(1.0, 0.018, 0.002), vec3(1.0, 0.17, 0.016), pow(heat, 5.0) * molten);
	EMISSION = hot * glow * heat * heat * (0.18 + 1.56 * size);
	if (torn.z > 0.5) {
		// Roll the reflection around the strip and expose a hairline of
		// brighter material along its ragged edges.
		float ragged = min(1.0 - abs(torn.y), (1.0 - torn.x) * 3.0);
		ragged -= 0.24 * (grain + 0.53 * flake);
		if (ragged < -0.025) {
			discard;
		}
		float edge_glow = 1.0 - smoothstep(0.0, 0.11 + pixel, ragged);
		NORMAL = normalize(normal + 1e-9 * plate);
		if (dot(NORMAL,VIEW) < 0.0) {
			NORMAL *= -1.0;
		}
		vec3 across_strip = cross(radial, plate);
		NORMAL = normalize(NORMAL + 0.17*curl + across_strip*torn.y*(0.24 + 0.46*edge_glow));
		ALBEDO = steel * (0.22 + 0.14 * grain + 0.19 * torn.x + 0.43 * edge_glow);
		METALLIC = 0.76;
		ROUGHNESS = 0.56 - 0.19 * grain;
		ALPHA = 1.0;
		EMISSION = hot * heat * heat * (0.038*torn.x + edge_glow * (0.075 + 1.24 * molten));
	} else if (recessed && r < 0.287) {
		float wall = 1.0 - smoothstep(0.258, 0.287, r);
		// Unwrap the laminations around the cut. Whole repeats hide
		// the angular seam. Take the mip level from the radial footprint.
		vec2 strip = vec2(atan(p.y,p.x+0.00001)/TAU, r*1.74);
		float lod = log2(max(1.0, pixel*float(textureSize(damage_noise,0).x)));
		float scale = textureLod(damage_noise, strip + seed, lod).r - 0.5;
		float grit_wall = textureLod(damage_noise, strip*3.0 - seed, lod+1.6).r - 0.5;
		float layer = r + 0.012*scale + 0.005*grit_wall;
		float backing = smoothstep(0.12, 0.235, layer);
		float groove = filament(layer-0.192, 0.004, pixel);
		float lip = filament(layer-0.198, 0.0026, pixel) + filament(layer-0.237+0.008*flake, 0.0017, pixel);
		lip *= smoothstep(-0.39, 0.16, scale + 0.75*grit_wall);
		float facing = smoothstep(0.044, 0.24, r);
		float carbon = clamp(0.19 + 0.71*scale + 0.37*grit_wall + 0.36*lip, 0.0, 1.0) * backing;
		vec3 exposed = mix(vec3(0.008, 0.011, 0.015), vec3(0.20,0.215,0.24), carbon);
		exposed *= (1.0 - 0.76*groove) * (1.0 - 0.89*crack*backing);
		vec3 face = normalize(normal * sign_z + 1e-9 * plate);
		vec3 bevel = normalize(plate * (0.39 + 0.55 * lip) - radial);
		NORMAL = normalize(mix(NORMAL, mix(face, bevel, 0.67) + curl * 0.19 * detail, wall));
		ALBEDO = mix(ALBEDO, exposed * (0.13 + 0.87 * backing) * facing, wall);
		METALLIC = mix(METALLIC, 0.81 * carbon, wall);
		ROUGHNESS = mix(ROUGHNESS, 0.87 - 0.40 * carbon, wall);
		SPECULAR = 0.5 * (1.0 - wall + wall * carbon);
		float pools = smoothstep(-0.17,0.22, scale + 0.41*grit_wall);
		vec3 ember = hot * heat * heat * (0.023 * backing + molten * pools *
			(lip * (0.38 + 1.35*molten) + backing * (0.035 + 0.37*pools)));
		if (custom.w < 0.0 && elapsed > 0.2 && elapsed < 0.8) {
			float pulse = smoothstep(0.2, 0.28, elapsed) * (1.0 - smoothstep(0.26, 0.8, elapsed));
			ember += vec3(0.027, 0.089, 0.23) * pulse * facing * (1.0 - backing) * (0.48 + 0.71*pools);
		}
		EMISSION = mix(EMISSION, ember, wall);
		ALPHA = 1.0;
	} else if (hole > 0.0 && !recessed) {
		// The outer skin and a smaller, offset pressure liner expose an
		// intermediate step. Solve both wall intersections analytically.
		vec2 ray = -vec2(dot(VIEW,across),dot(VIEW,along)*aspect) * (0.275/plane);
		float radius = 0.248 + 0.62*(r-edge);
		float front = wall_depth(p,ray,radius,0.073);
		vec2 shift = vec2(0.022, 0.017*sin(seed));
		vec2 at_liner = sheet + ray*0.31 - shift;
		// Measure the tooth angle at the wall. Reading it at the ray
		// origin would make every tooth converge on the centre in profile.
		vec2 wall_uv = at_liner + ray*0.69*wall_depth(at_liner,ray*0.69,0.166,0.023);
		float phi = atan(wall_uv.y,wall_uv.x + 0.00001);
		float throat = 0.166 + 0.016*sin(3.0*phi+seed) + 0.011*sin(7.0*phi-seed);
		throat += detail*(0.006*cos(17.0*phi+seed) + 0.003*sin(31.0*phi));
		float bevel = clamp(pixel*2.0,0.003,0.02);
		float liner = smoothstep(0.30-bevel,0.31+bevel,front);
		float inner = 1.0-smoothstep(throat-bevel,throat+bevel,length(at_liner));
		float lip = liner*(1.0-inner);
		float back = wall_depth(at_liner,ray*0.69,throat,0.023);
		float z = mix(front,0.31 + 0.69*inner*back,liner);
		vec2 wall = mix(p,sheet-shift,liner) + ray*z;
		vec2 inward = -wall/max(0.001,length(wall));
		float side = 1.0 - smoothstep(0.87,1.0,z);
		// Anchor scoring to the visible cut, not the front of the plate.
		float lod = max(0.0,log2(pixel*1.57*float(textureSize(damage_noise,0).x)));
		float wear = textureLod(damage_noise, wall*1.57 + vec2(seed+z*0.29,z*0.72),lod).r;
		float wear_mask = smoothstep(0.23,0.75,wear);
		float stratum = z + 0.085*(wear-0.5);
		float inset = 1.0-smoothstep(0.0,0.044,abs(length(at_liner)-throat));
		float scratch = smoothstep(0.45,0.71,wear) * detail;
		float band = min(abs(stratum-0.095), min(abs(stratum-0.238),abs(stratum-0.54)));
		float seam_light = (1.0-smoothstep(0.005,0.027+pixel,band))*detail*(0.32+0.68*scratch);
		float occlusion = side * (1.0-0.81*z) * (1.0-0.36*liner*inner);
		vec3 edge_normal = across*inward.x + along*inward.y + plate*(0.18 + 0.4*wear);
		edge_normal = mix(edge_normal,plate,lip*(0.52 + 0.45*scratch));
		NORMAL = normalize(mix(NORMAL,normalize(edge_normal),hole*side));
		vec3 cut = mix(vec3(0.024,0.020,0.018), steel, 0.16*wear_mask + 0.44*seam_light + 0.09*lip + 0.13*scratch);
		cut *= 1.0 - 0.58*lip*inset;
		ALBEDO = mix(ALBEDO,cut*occlusion,hole);
		SPECULAR = 0.5 * (1.0-hole + hole*occlusion*0.54);
		METALLIC = mix(METALLIC,0.74*occlusion,hole);
		ROUGHNESS = mix(ROUGHNESS,0.91-0.41*occlusion,hole);
		float embers = occlusion*(0.058 + 1.46*seam_light + lip*(0.045 + 0.88*inset*scratch))*wear_mask;
		EMISSION = mix(EMISSION,hot*embers*heat*heat*size*(0.22 + 0.78*molten),hole);
		// Keep the brief electrical bloom inside the cavity. The far wall
		// masks its core, while exposed seams catch some light at a slant.
		if (custom.w < 0.0 && elapsed > 0.2 && elapsed < 0.8) {
			float pulse = smoothstep(0.2,0.28,elapsed) * (1.0-smoothstep(0.26,0.8,elapsed));
			float core = (1.0-side) * (1.0-smoothstep(0.02,0.18,length(wall)));
			float spill = occlusion * (0.13 + 0.24*seam_light + 0.11*wear_mask);
			EMISSION += vec3(0.18,0.49,0.71) * (0.53*core + spill) * pulse * hole;
		}
	}
	// Compatibility shades in sRGB. Lift dark metal into that space
	// and compress highlights so individual hot flecks remain visible.
	if (OUTPUT_IS_SRGB) {
		ALBEDO = sqrt(max(vec3(0.0), ALBEDO));
		EMISSION = sqrt(EMISSION / (1.0 + EMISSION)) * vec3(1.0, 0.85, 0.79);
	}
}
