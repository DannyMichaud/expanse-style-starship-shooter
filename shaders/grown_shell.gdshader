shader_type spatial;
#include "res://shaders/hull_visibility.gdshaderinc"
#include "res://shaders/hull_dents.gdshaderinc"
// Carbon-silicate, sampled in untransformed metres. A fracture keeps the
// same grain and flow direction as the attached hull from which it came.
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 point;
varying vec3 surface_normal;
varying float enamel;

#ifdef SHEARING_SKIN
#include "res://shaders/shearing_skin.gdshaderinc"
#endif

void vertex() {
	// The articulated shells have no tint and are instanced at unit
	// size. Recover their scale without letting the grain slide as they
	// turn. Hull sections are already in metres, including after a break.
	vec3 scale = mix(vec3(1.0), vec3(length(MODEL_MATRIX[0].xyz),
			length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)), step(0.97, COLOR.r));
	point = VERTEX * scale;
	surface_normal = NORMAL / max(scale, vec3(0.001));
	apply_hull_dents_vertex(VERTEX);
	// The Magnetar's enamel and its raised lips share the same batch
	// as the bare carbon-silicate used on smaller ships.
	enamel = smoothstep(0.082, 0.112, COLOR.r);
#ifdef SHEARING_SKIN
	seam_point = point;
	seam_bits = shear_vertex(VERTEX, VERTEX_ID);
#endif
}

// Project in the local tangent planes. Giving the least foreshortened
// projection the most weight keeps pores round, even along a curved tip.
float grain_at(vec3 p, vec3 weights) {
	return dot(vec3(texture(grain, p.yz).r, texture(grain, p.zx).r, texture(grain, p.xy).r), weights);
}

void fragment() {
#ifdef SHEARING_SKIN
	float hot_lip = shear_lip();
#endif
	vec3 face = normalize(surface_normal);
	vec3 w = face * face;
	w *= w;
	w /= dot(w, vec3(1.0));

	// Growth lines follow the sweep of the shell. Sheets of the same
	// mineral share a grain field. The outer enamel grows over them.
	vec2 drift = sin(point.xy * vec2(0.039, 0.055) + point.z * vec2(-0.020, 0.027));
	vec3 flow = vec3(point.xy + drift * 6.2, point.z);
	float strata = length(flow.xy * vec2(0.77, 1.11)) - 0.24 * point.z + 3.8 * sin(0.051 * point.z + drift.x);
	vec2 axis = vec2(dot(point, vec3(0.8, 0.0, -0.6)), dot(point, vec3(-0.36, 0.8, -0.48)));
	float bed = texture(grain, axis * 0.0024).r;
	// Older mineral outcrops deflect the next layer around them. Warp
	// the contour across the entire shell and tighten it at the waist.
	float aft = smoothstep(96.0, 260.0, point.z);
	float pocket = sin(0.087 * flow.x - 0.034 * flow.z + 4.8 * bed)
			* sin(0.059 * flow.y + 0.048 * flow.z + 1.3 * drift.x);
	strata += (0.46 + 0.54 * aft) * (4.6 * pocket + 8.8 * (bed - 0.5));
	float crystal = grain_at(flow * vec3(0.047, 0.039, 0.008) + vec3(0.19, 0.43, 0.63), w);
	float pores = grain_at(point * 0.168, w);
	// Between the large outcrops and individual flakes, bundles of
	// fibres sweep aft for tens of metres. Deflect them around the
	// older growth so a fault can fork and rejoin along the shell.
	vec2 path = point.xy + 3.3 * drift + 1.4 * pocket + 2.2 * (bed - 0.5);
	vec2 strips = vec2(texture(grain, vec2(flow.z * 0.0043, path.y * 0.033)).r,
			texture(grain, vec2(path.x * 0.033, flow.z * 0.0043)).r);
	float fibre = mix(strips.x, strips.y, w.y + 0.5 * w.z);
	float split = fibre + 0.13 * (crystal - 0.5) + 0.054 * drift.x;
	float peel = smoothstep(0.51, 0.66, split);
	float weather = smoothstep(0.32, 0.71, bed + 0.28 * (crystal - 0.5));
	// Fade fine threads first. Filter the edges over a pixel while
	// retaining the broader layer undulations at middle distances.
	// Growth slows around dense inclusions. Pinch the contours together
	// locally and let them open up again along the exposed flanks.
	float inclusion = sin(0.41 * strata + 0.13 * flow.z + 3.2 * bed);
	float layer = strata * 0.32 + 1.64 * bed + 0.33 * crystal + 0.27 * enamel + 0.62 * inclusion;
	float width = max(fwidth(layer), 0.001);
	float visible = 1.0 - smoothstep(0.17, 0.62, width);
	float growth = abs(fract(layer) - 0.5);
	float lip = (1.0 - smoothstep(0.0, max(0.064, width), growth)) * min(1.0, 0.064 / width) * visible;
	float band = smoothstep(0.07, 0.37, growth);
	float thread = (0.5 + 0.5 * cos(23.7 * layer + 0.7 * crystal)) * (1.0 - smoothstep(0.015, 0.16, width));
	float flake = smoothstep(0.47, 0.67, crystal + 0.21 * (pores - 0.5));
	float pit = smoothstep(0.61, 0.83, pores) * (1.0 - 0.64 * flake);
	float fleck = smoothstep(0.63, 0.84, pores + 0.42 * (crystal - 0.5));
	float root = enamel * (1.0 - COLOR.a);
	float bed_light = (1.0 - enamel) * (1.0 - COLOR.a);
	// Broad fronts of deposition continue across adjacent folds. The
	// irregular transition to thin shell exposes darker, older laminate.
	float deposit = sin(0.073 * strata + 0.052 * flow.z + 2.6 * bed + drift.y);
	float front = 0.82 * (bed - 0.5) + 0.16 * deposit + 0.093 * pocket
			+ 0.14 * (crystal - 0.5) + 0.06 * face.z;
	front += 0.27 * (fibre - 0.5);
	float chalk = smoothstep(-0.15, 0.27, front);
	// A broken line of pale calcite separates the old graphite from a
	// newly grown lobe. Filter the line independently of the relief.
	float edge_width = max(fwidth(front), 0.014);
	float fault = (1.0 - smoothstep(0.0, edge_width, abs(front - 0.094))) * (0.014 / edge_width);
	float rind = smoothstep(0.34, 0.75, 0.75 * crystal + bed * 0.25);
	// Bands of old enamel have shed their vitreous skin. Streak the
	// exposed mineral along the grain and let chips cross the boundary.
	float scuff = smoothstep(0.46, 0.63, 0.54 * crystal + 0.35 * bed + 0.11 * pores
			+ 0.095 * inclusion - 0.045 * face.z);
	// Flaking enamel exposes a dark seam on one lip and fresh, pale
	// mineral on the other. Attenuate both as they fall below a pixel.
	float lip_width = max(fwidth(split), 0.018);
	vec2 lips = 1.0 - smoothstep(vec2(0.0), vec2(lip_width), abs(split - vec2(0.51, 0.56)));
	lips *= (0.018 / lip_width) * smoothstep(0.33, 0.72, crystal + 0.29 * pocket);

	// Keep the physical scale of the seam as the camera pulls back.
	// Filter its albedo separately from the height field so derivatives
	// of the pixel footprint never enter the surface normal.
	float seam = crystal + 0.16 * pores - 0.57;
	float span = max(0.022, fwidth(seam));
	float crack = (1.0 - smoothstep(0.0, span, abs(seam))) * (0.022 / span);
	crack *= smoothstep(0.46, 0.72, bed + 0.22 * (pores - 0.5));
	float relief = 0.038 * crystal + 0.006 * pores + 0.011 * flake
			- 0.009 * pit - 0.011 * (1.0 - smoothstep(0.0, 0.054, abs(seam)))
			+ 0.027 * band * (0.35 + 0.65 * weather) * (1.0 - 0.44 * aft)
			+ 0.095 * smoothstep(0.052, 0.115, front)
			+ (0.035 + 0.053 * enamel) * peel + 0.067 * fibre;

	// The mobile shell grows out in two layers. The upper lip curls
	// back into the thick end, leaving a graphite seam between layers.
	float underside = 0.0;
	float cleft = 0.0;
	float ridge = 0.0;
	if (COLOR.r > 0.97) {
		float curl = sin(point.z * 0.096 + 0.71);
		float gap = point.y + 0.14 * abs(point.x) + 0.2 * curl + 0.36 * (crystal - 0.5)
				- smoothstep(-67.0, 16.0, point.z) * (3.5 + 1.3 * curl) + 0.1;
		float footprint = max(0.005, fwidth(gap));
		float thickness = 0.23 + 0.49 * smoothstep(-46.0, 14.0, point.z);
		underside = 1.0 - smoothstep(-footprint, footprint, gap);
		cleft = 1.0 - smoothstep(0.0, max(thickness, footprint), abs(gap));
		cleft *= min(1.0, thickness / footprint);
		ridge = 1.0 - smoothstep(0.0, max(0.33, footprint), abs(gap - thickness));
		ridge *= min(1.0, 0.33 / footprint);
		relief += 0.22 * smoothstep(0.0, thickness, abs(gap)) + 0.11 * smoothstep(0.0, thickness, gap);
	}

	// Surface gradients give the rotated lofts a physical bump scale
	// without UV tangents. Fade the relief at grazing angles.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 a = cross(dy, NORMAL);
	vec3 b = cross(NORMAL, dx);
	float det = dot(dx, a);
	vec3 grad = (a * dFdx(relief) + b * dFdy(relief)) * sign(det) / max(abs(det), 0.0001);
	float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// Once the footprint is wider than the fine crystal bands, turn the
	// variation in slope into a broader highlight instead of sparkling.
	float unresolved = smoothstep(0.012, 0.18, abs(det));
	NORMAL = normalize(NORMAL - grad * (1.0 - edge * edge) * (1.0 - 0.59 * unresolved));

	// Old growth is porous graphite. Successive leaves accumulate a
	// skin of pale silicate interrupted by narrow seams of exposed ore.
	// The shell stays diffuse except where a flake has come away to
	// reveal the smooth, glassy material underneath.
	float rim = smoothstep(0.06, 0.91, edge);
	float glaze = enamel * COLOR.a;
	float polish = (0.08 + 0.85 * peel * rind) * (1.0 - 0.62 * scuff);
	float ore = smoothstep(0.32, 0.69, 0.31 * bed + 0.69 * crystal + 0.14 * pocket);
	vec3 slate = mix(vec3(0.012, 0.021, 0.033), vec3(0.038, 0.052, 0.063), chalk);
	vec3 carbon = mix(vec3(0.003, 0.006, 0.011) + vec3(0.010, 0.014, 0.017) * ore, slate, glaze);
	vec3 nacre = mix(vec3(0.011, 0.075, 0.099), vec3(0.089, 0.068, 0.103),
			clamp(rim + 0.23 * inclusion * flake, 0.0, 1.0));
	vec3 mineral = mix(carbon, nacre, 0.018 + glaze * (0.20 * polish + 0.15 * rim));
	mineral += vec3(0.034, 0.017, 0.006) * glaze * ore * rind;
	mineral = mix(mineral, mineral * vec3(0.49, 0.59, 0.69) + vec3(0.001, 0.002, 0.003), scuff);
	mineral += vec3(0.071, 0.064, 0.047) * fault * (0.21 + 0.79 * glaze) * (1.0 - scuff);
	// The exposed edges reveal a warmer substrate in thin broken lines.
	float wear = (1.0 - weather) * glaze * smoothstep(0.41, 0.67, crystal);
	mineral += vec3(0.041, 0.023, 0.008) * wear * (0.04 + 0.32 * thread + 0.83 * lip)
			+ vec3(0.014, 0.015, 0.015) * fleck * (0.52 + 0.48 * enamel);
	float striation = ((band - 0.52) * visible - 0.93 * lip + 0.42 * thread)
			* (1.0 - aft * (0.31 - 0.21 * pocket));
	mineral *= (0.74 + 0.29 * crystal + 0.23 * pores - 0.29 * pit - 0.37 * crack)
			* (1.0 + striation * (0.05 + 0.18 * weather));
	mineral *= 0.81 + 0.46 * peel - 0.69 * lips.x;
	mineral += vec3(0.036, 0.055, 0.062) * (0.26 + 0.74 * glaze) * lips.y;
	mineral *= 1.0 - root * 0.69 - bed_light * 0.59;
	mineral *= 1.0 - 0.67 * underside;
	mineral = mineral * (1.0 - 0.94 * cleft) + ridge * vec3(0.030, 0.056, 0.064);

	// The luminous mineral shows its pale interior through the thickest
	// part of a curved lens. The thin edges retain a blue absorption tint
	// and the dark growth seams remain visible below the glassy surface.
	float column = 1.0 - edge;
	float vein = smoothstep(0.43, 0.74, crystal + 0.2 * (pores - 0.5));
	float leak = 0.34 + 0.57 * weather + 0.34 * vein - 0.22 * crack;
	float lumen = column * (0.4 + 1.75 * column) * leak * leak;
	vec3 scatter = vec3(0.022, 0.24, 0.49) * (0.12 + lumen);
	scatter += vec3(0.65, 1.1, 1.35) * lumen * lumen * 0.44;
	scatter *= bed_light;
	// A small fraction of the vein light escapes through the outer
	// enamel along the roll of each scale. Opaque roots and occluded
	// valleys stay dark even on the unlit side of the ship.
	float access = sky_access(point, surface_normal) * (1.0 - 0.71 * cleft);
	// Deep folds retain more graphite dust. Fade the stripes and
	// colour contrast toward a common blue-black along parting lines.
	float shelter = 1.0 - smoothstep(0.36, 0.95, access);
	mineral = mix(mineral, mineral * 0.31 + vec3(0.0007, 0.001, 0.002), shelter * COLOR.a);
	float escape = (0.46 + 0.54 * glaze) * access * access * (0.035 + 0.083 * rim)
			* (0.52 + 0.48 * rind) * COLOR.a;
	scatter += mineral * vec3(0.52, 0.84, 1.04) * escape;
	EMISSION = OUTPUT_IS_SRGB ? pow(scatter, vec3(1.0 / 2.2)) : scatter;
	ALBEDO = OUTPUT_IS_SRGB ? pow(mineral, vec3(1.0 / 2.2)) : mineral;
	// Exposed calcified layers are diffuse, so Earthlight can still
	// pick out the edges of the folds on the side away from the Sun.
	METALLIC = (0.25 + 0.28 * ore + 0.27 * polish + 0.08 * fleck) * (1.0 - 0.56 * glaze * chalk);
	SPECULAR = 0.23;
	ROUGHNESS = clamp(0.74 - 0.25 * polish + 0.14 * (pores - 0.5) + 0.12 * pit
			+ 0.10 * crack + 0.12 * root + 0.072 * rim + 0.038 * unresolved - 0.06 * striation
			- 0.38 * bed_light + glaze * (0.04 * chalk - 0.09 * rind - 0.04)
			+ 0.13 * underside + 0.17 * cleft - 0.12 * ridge + 0.12 * shelter
			- 0.074 * peel + 0.11 * lips.x, 0.37, 0.94);
	CLEARCOAT = 0.23 * polish * polish * (1.0 - root) * (1.0 - 0.67 * rim);
	CLEARCOAT_ROUGHNESS = 0.56 + 0.12 * rim - 0.18 * polish;
	AO = access;
	AO_LIGHT_AFFECT = 0.62;
	apply_hull_dents_fragment(point, face, mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX),
			crystal, pores, OUTPUT_IS_SRGB, NORMAL, TANGENT, BINORMAL,
			ALBEDO, ROUGHNESS, METALLIC, SPECULAR, AO, CLEARCOAT, EMISSION);
#ifdef SHEARING_SKIN
	ALBEDO *= 1.0 - 0.89 * hot_lip;
	EMISSION += vec3(0.49, 0.05, 0.006) * hot_lip * hot_lip * hot_lip;
#endif
}
