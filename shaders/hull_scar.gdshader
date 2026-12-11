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

void vertex() {
	custom = INSTANCE_CUSTOM;
	diameter = length(MODEL_MATRIX[2].xyz);
	across = MODELVIEW_MATRIX[0].xyz / max(0.0001,diameter);
	float width = max(0.0001,length(MODELVIEW_MATRIX[1].xyz));
	along = MODELVIEW_MATRIX[1].xyz / width;
	aspect = diameter / width;
	float seed = custom.y * 61.0;
	float size = abs(custom.z);
	float r = length(UV);
	float a = atan(UV.y, UV.x + 0.00001);
	// Buckle adjacent pieces unevenly. Perturb the torn edge independently
	// of the broader folds to keep a rolled corner from looking stamped.
	float tooth = sin(13.0*a + seed*0.89 + 1.24*cos(5.0*a + seed*0.35));
	float shear = 0.067*sin(a*5.0+seed) + 0.053*sin(a*9.0-seed) + 0.074*cos(a*3.0+seed);
	shear += tooth*0.092 - 0.047*cos(a + seed*0.79);
	float fold = 0.5 + 0.5 * sin(7.0 * a + 1.9 * sin(a * 3.0) + seed);
	float wall = smoothstep(0.194, 0.332, r) * (1.0 - smoothstep(0.332, 0.505, r));
	float exit_scale = custom.z < 0.0 ? 1.0 : 0.64;
	// Compress the bore and lip of glancing hits without shrinking the soot.
	float relief = 1.0 - smoothstep(0.39, 0.83, r);
	VERTEX.xy *= 1.0 + relief * (mix(0.42, 1.0 + shear, size) - 1.0);
	rise = mix(0.011,exit_scale * (0.028 + 0.100 * fold + 0.012 * tooth),size) * (1.0 + 0.22 * cos(a));
	VERTEX.z += wall * rise;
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

void fragment() {
	vec2 p = UV;
	float r = length(p);
	float a = atan(p.y, p.x + 0.00001);
	float seed = custom.y * 61.0;
	float size = abs(custom.z);
	float pixel = max(fwidth(r), 0.0001);
	float detail = 1.0 - smoothstep(0.016, 0.10, pixel);
	float grain = 3.1 * (texture(damage_noise, p * 2.7 + seed).r - 0.5);
	grain += 1.6 * (texture(damage_noise, p * 6.4 - seed).r - 0.5);
	grain = clamp(grain, -1.0, 1.0);
	// Suppress polar aliasing where every angular ridge meets at the centre.
	float ripple = sin(31.0 * a + seed + 1.2 * sin(23.0 * a)) * smoothstep(0.025,0.13,r);
	float edge = r - 0.012 * detail * (grain + ripple);
	float hole = (1.0 - smoothstep(0.23, 0.252 + pixel, edge)) * smoothstep(0.0, 0.36, size);
	// Follow individual splits from the folded rim out into the paint.
	float turn = 7.0 * a + seed + 1.9 * sin(3.0 * a) + 0.18 * grain;
	float split = fract(turn / 6.283185 + 0.75) - 0.5;
	float fork = abs(split - 0.64 * max(0.0, edge - 0.44));
	float seam = min(abs(split), fork + 0.007);
	float jag = 0.09 * sin(3.0 * a + seed) + 0.09 * grain;
	float reach = 1.0 - smoothstep(0.49 + jag, 0.72 + jag, r);
	float crack = (1.0 - smoothstep(0.004, 0.025 + pixel, seam)) * reach * size * detail;
	float root = 1.0 - smoothstep(0.0, 0.153, abs(edge - 0.324));
	float chip = smoothstep(0.48, 0.88, grain + ripple * 0.18) * reach * detail;
	float metal = clamp((root + chip * 0.37) * (1.0 - crack), 0.0, 1.0);
	float soot = 1.0 - smoothstep(0.43, 0.89 + 0.06 * sin(a * 11.0 + seed) + 0.04 * grain, r);
	float elapsed = battle_now - custom.x;
	float fraction = clamp(elapsed / max(abs(custom.w), 0.001), 0.0, 1.0);
	float heat = max(0.0, 1.0 - fraction * (1.34 + 0.26 * grain + 0.22 * cos(turn)));
	float glow = root * root * (0.042 + 0.96 * smoothstep(-0.29, 0.63, grain + 0.54 * sin(turn)));
	vec3 steel = mix(vec3(0.17,0.082,0.041), vec3(0.24,0.25,0.27), smoothstep(0.12, 0.81, fraction));
	// Clip the mark where its supporting opaque plate ends. Account for
	// both the raised lip and the longer sight line at grazing angles.
	float depth = texture(hull_depth, SCREEN_UV).r;
	float ndc = mix(CLIP_SPACE_FAR, 1.0, depth);
	vec4 support = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, ndc, 1.0);
	float gap = VERTEX.z - support.z / max(support.w, 0.0000001);
	float plane = max(0.06, abs(dot(VIEW, NORMAL)));
	float limit = max(0.04, diameter * (0.057 + 0.14 * root));
	float backed = 1.0 - smoothstep(limit, limit * 1.4, gap * plane);
	vec3 plate = NORMAL;
	vec3 normal = cross(dFdx(VERTEX), dFdy(VERTEX));
	float sign_z = dot(normal, NORMAL) < 0.0 ? -1.0 : 1.0;
	NORMAL = normalize(NORMAL * 0.000001 + normal * sign_z);
	// Small curls in the bright torn edge break up broad specular facets.
	vec3 radial = (across*p.x + along*p.y) / max(0.001,r);
	vec3 curl = cross(radial,plate) * ripple + radial * grain;
	// Blend the face normals with the slope of the actual raised profile.
	// Keep a sharp crease at a split, a rolled edge on the intact lip.
	float inside = clamp((r-0.194)/0.138,0.0,1.0);
	float outside = clamp((r-0.332)/0.173,0.0,1.0);
	float slope = rise*12.0*(inside*(1.0-inside)/0.138 - outside*(1.0-outside)/0.173);
	vec3 rolled = normalize(plate - radial*slope);
	NORMAL = normalize(mix(NORMAL,rolled,detail*0.64*(1.0-crack)) + 0.22*detail*root*curl);
	ALBEDO = mix(vec3(0.008,0.006,0.005), steel * (0.75 + grain*0.30), metal) * (1.0 - crack);
	ROUGHNESS = 0.93 - 0.46 * metal;
	METALLIC = metal;
	ALPHA = backed * clamp(soot * 0.9 + hole + crack + chip, 0.0, 1.0);
	vec3 hot = mix(vec3(1.0, 0.045, 0.003), vec3(1.0, 0.44, 0.12), pow(heat, 5.0));
	EMISSION = hot * (glow + 0.24 * crack) * heat * heat * (0.24 + 3.25 * size);
	if (hole > 0.0) {
		// The outer skin and a smaller, offset pressure liner expose an
		// intermediate step. Solve both wall intersections analytically.
		vec2 ray = -vec2(dot(VIEW,across),dot(VIEW,along)*aspect) * (0.275/plane);
		float radius = 0.248 + 0.011*detail*(grain+ripple);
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
		float oxide = smoothstep(0.23,0.75,wear);
		float stratum = z + 0.085*(wear-0.5);
		float inset = 1.0-smoothstep(0.0,0.044,abs(length(at_liner)-throat));
		float flake = smoothstep(0.45,0.71,wear) * detail;
		float band = min(abs(stratum-0.095), min(abs(stratum-0.238),abs(stratum-0.54)));
		float seam_light = (1.0-smoothstep(0.005,0.027+pixel,band))*detail*(0.32+0.68*flake);
		float occlusion = side * (1.0-0.81*z) * (1.0-0.36*liner*inner);
		vec3 edge_normal = across*inward.x + along*inward.y + plate*(0.18 + 0.4*wear);
		edge_normal = mix(edge_normal,plate,lip*(0.52 + 0.45*flake));
		NORMAL = normalize(mix(NORMAL,normalize(edge_normal),hole*side));
		vec3 cut = mix(vec3(0.041,0.025,0.019),steel,0.22*oxide + 0.48*seam_light + 0.11*lip + 0.18*flake);
		ALBEDO = mix(ALBEDO,cut*occlusion,hole);
		SPECULAR = 0.5 * (1.0-hole + hole*occlusion*0.54);
		METALLIC = mix(METALLIC,0.74*occlusion,hole);
		ROUGHNESS = mix(ROUGHNESS,0.91-0.41*occlusion,hole);
		float embers = occlusion*(0.058 + 1.46*seam_light + lip*(0.045 + 0.88*inset*flake))*oxide;
		EMISSION = mix(EMISSION,hot*embers*heat*heat*size,hole);
		// Keep the brief electrical bloom inside the cavity. The far wall
		// masks its core, while exposed seams catch some light at a slant.
		if (custom.w < 0.0 && elapsed > 0.2 && elapsed < 0.8) {
			float pulse = smoothstep(0.2,0.28,elapsed) * (1.0-smoothstep(0.26,0.8,elapsed));
			float core = (1.0-side) * (1.0-smoothstep(0.02,0.18,length(wall)));
			float spill = occlusion * (0.13 + 0.24*seam_light + 0.11*oxide);
			EMISSION += vec3(0.18,0.49,0.71) * (0.53*core + spill) * pulse * hole;
		}
	}
}
