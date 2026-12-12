shader_type spatial;
#include "res://shaders/hull_visibility.gdshaderinc"
// Carbon-silicate, sampled in untransformed metres. A fracture keeps the
// same grain and flow direction as the attached hull from which it came.
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 point;
varying vec3 surface_normal;
varying float enamel;

void vertex() {
	point = VERTEX;
	surface_normal = NORMAL;
	// The Magnetar's enamel and its raised lips share the same batch
	// as the bare carbon-silicate used on smaller ships.
	enamel = smoothstep(0.082, 0.112, COLOR.r);
}

void fragment() {
	// Orthogonal planes in a frame tilted off the hull axes. Each scale
	// combines independent projections, so even a fin seen edge-on has a
	// granular surface. All distances are in the original hull's metres.
	vec3 p = vec3(dot(point, vec3(0.8, 0.0, -0.6)),
			dot(point, vec3(-0.36, 0.8, -0.48)),
			dot(point, vec3(0.48, 0.6, 0.64)));
	float bed = texture(grain, p.xy * 0.0014).r;
	float mantle = texture(grain, p.yz * 0.0021).r;
	vec2 shift = vec2(bed, mantle) * 0.056;
	// Successive sheets are laid down along the long axis. Bend the
	// growth lines at the throat and draw them back over the arch tips.
	// Both flanks have the same sweep but independent flaws.
	vec2 across = sqrt(point.xy * point.xy + vec2(64.0));
	float arch = smoothstep(110.0, 216.0, max(across.x, across.y));
	float rake = point.z * 0.063 + sin(0.015 * point.z + across.x * 0.037) * 6.8;
	float throat = smoothstep(-302.0, -142.0, point.z) * smoothstep(18.0, 66.0, across.y);
	float cut = 0.43 * across.x + 0.82 * across.y + 0.26 * rake + 19.0 * throat;
	cut += arch * (100.0 - 0.53 * point.z);
	// Fine fibres follow the slope of the carapace, curving down from
	// the habitat deck into the long crease. Modulate the slope slowly
	// so that a deposit bends as one sheet instead of breaking into curls.
	float flank = smoothstep(65.0, 106.0, across.x) * (1.0 - arch)
			* smoothstep(-170.0, -87.0, point.z) * (1.0 - smoothstep(161.0, 249.0, point.z));
	float fibre = 0.26 * across.x + 0.96 * across.y + 0.16 * point.z;
	fibre += 4.1 * sin(point.z * 0.024 + point.y * 0.052);
	float band = mix(cut, fibre, flank) + 2.2 * bed + 1.6 * mantle;
	float shell = texture(grain, p.zx * 0.0051 + shift).r;
	float crystal = texture(grain, vec2(band * 0.037, p.z * 0.0037) + shift).r;
	float flake = texture(grain, vec2(band * 0.142, point.z * 0.008) - shift).r;
	float pores = texture(grain, p.xz * 0.096).r;
	float dust = texture(grain, p.zy * 0.153).r;

	// Short, broken stress marks at the margins of mineral deposits.
	// Broaden a fissure to its pixel footprint as the camera pulls away,
	// reducing its strength to keep the area of the mark constant.
	float depth = 0.41 * bed + 0.41 * mantle + 0.18 * shell;
	float layer = 0.33 * crystal + 0.31 * shell + 0.21 * flake + 0.15 * mantle;
	float laminate = smoothstep(0.39, 0.61, layer);
	float boundary = max(0.026, fwidth(layer));
	float lip = (1.0 - smoothstep(0.0, boundary, abs(layer - 0.52))) * (0.026 / boundary);
	lip *= smoothstep(0.40, 0.72, flake + 0.23 * (pores - 0.5));
	float joint = shell + 0.51 * (crystal - 0.5) - 0.47;
	float footprint = max(0.018, fwidth(joint));
	float stress = smoothstep(0.47, 0.74, flake + 0.18 * (bed - 0.5));
	float fissure = (1.0 - smoothstep(0.0, footprint, abs(joint))) * (0.018 / footprint) * stress;
	float gem = smoothstep(0.50, 0.73, crystal * 0.47 + flake * 0.53);
	float fleck = smoothstep(0.58, 0.78, 0.55 * pores + 0.45 * dust) * smoothstep(0.42, 0.68, flake);
	float pit = smoothstep(0.64, 0.82, pores + 0.38 * (dust - 0.5));
	// Keep filtered widths out of relief. Its derivatives drive the normal.
	float relief = 0.059 * depth + 0.031 * crystal + 0.014 * flake + 0.007 * pores
			+ 0.004 * dust - 0.010 * (1.0 - smoothstep(0.0, 0.04, abs(joint))) * stress
			- 0.007 * pit + 0.009 * gem + 0.006 * laminate;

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

	// Translucent platelets lie under the polished surface. The tint
	// depends on the thickness of the laminate and the viewing angle.
	float film = smoothstep(0.28, 0.75, depth + 0.13 * (crystal - 0.5));
	float rim = smoothstep(0.05, 0.89, edge);
	vec3 pearl = mix(vec3(0.008, 0.072, 0.085), vec3(0.062, 0.062, 0.123),
			smoothstep(0.08, 0.85, 0.35 * film + 0.56 * rim));
	float luster = smoothstep(0.36, 0.73, 0.45 * shell + 0.35 * flake + 0.20 * bed);
	float inclusion = mix(0.34 * film, 0.19, enamel) * (0.33 + 0.56 * luster);
	float silver = (0.062 * lip + 0.14 * fleck + 0.012 * laminate) * (1.0 - 0.36 * enamel);
	vec3 carbon = mix(vec3(0.002, 0.006, 0.012), vec3(0.015, 0.025, 0.041), 0.49 * depth + 0.51 * enamel);
	vec3 mineral = mix(carbon, pearl, inclusion + 0.21 * rim + 0.04 * gem);
	mineral = mix(mineral, vec3(0.10, 0.19, 0.20), silver);
	mineral *= 0.83 + 0.15 * pores + 0.11 * dust + 0.11 * laminate - 0.28 * fissure - 0.20 * pit;

	// A cover with enamel is a recessed ligament. The bare mineral
	// covers form the beds of the luminous veins. Let a little blue
	// light diffuse through that layer, attenuated by its inclusions.
	// Vertex alpha keeps both finishes on the same batch after a tear.
	float root = enamel * (1.0 - COLOR.a);
	float bed_light = (1.0 - enamel) * (1.0 - COLOR.a);
	// Blue light diffuses through the rolled lip on either side of the
	// narrow emitter. The pressure hull rolls outward, then turns aft
	// between the six bells. Measure the taper in that local orientation.
	float aperture = abs(surface_normal.x);
	if (bed_light > 0.0 && point.z > 290.0 && dot(point.xy, point.xy) < 96.0 * 96.0) {
		vec2 radial = point.xy * inversesqrt(max(0.001, dot(point.xy, point.xy)));
		float axial = abs(dot(surface_normal.xy, radial));
		aperture = point.z > 378.0 ? length(vec2(axial, surface_normal.z)) : axial;
	}
	float transmission = smoothstep(0.68, 1.0, aperture);
	float leak = 0.33 + 0.61 * film + 0.27 * gem - 0.26 * fissure;
	vec3 scatter = mix(vec3(0.003, 0.030, 0.081), vec3(0.021, 0.156, 0.347), transmission * transmission)
			* (bed_light * transmission) * leak * (1.0 - 0.47 * rim);
	EMISSION = OUTPUT_IS_SRGB ? pow(scatter, vec3(1.0 / 2.2)) : scatter;
	mineral *= 1.0 - root * 0.69 - bed_light * 0.43;
	ALBEDO = OUTPUT_IS_SRGB ? pow(mineral, vec3(1.0 / 2.2)) : mineral;
	METALLIC = 0.42 + 0.14 * enamel + 0.08 * gem;
	SPECULAR = 0.34;
	ROUGHNESS = min(1.0, 0.43 - 0.041 * enamel + 0.061 * (pores - 0.5) + 0.12 * (crystal - 0.5)
			+ 0.082 * fissure + 0.11 * pit - 0.069 * gem - 0.18 * silver + 0.17 * root + 0.092 * rim
			+ 0.16 * smoothstep(0.45, 0.90, edge) + 0.022 * unresolved);
	CLEARCOAT = (0.19 + 0.16 * luster) * (1.0 - 0.64 * root) * (1.0 - 0.65 * rim);
	CLEARCOAT_ROUGHNESS = 0.46 + 0.14 * rim - 0.063 * gem;
	AO = sky_access(point, surface_normal);
	AO_LIGHT_AFFECT = 0.62;
}
