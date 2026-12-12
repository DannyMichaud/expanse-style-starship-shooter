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
	vec2 shift = vec2(bed, mantle) * 0.094;
	float shell = texture(grain, p.zx * 0.0088 + shift).r;
	float crystal = texture(grain, p.xy * 0.019 - shift).r;
	float flake = texture(grain, p.yz * 0.029 + shift).r;
	float pores = texture(grain, p.xz * 0.096).r;
	float dust = texture(grain, p.zy * 0.153).r;

	// Short, broken stress marks at the margins of mineral deposits.
	// Broaden a fissure to its pixel footprint as the camera pulls away,
	// reducing its strength to keep the area of the mark constant.
	float depth = 0.32 * bed + 0.33 * mantle + 0.35 * shell;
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
	float relief = 0.095 * depth + 0.038 * crystal + 0.024 * flake + 0.013 * pores
			+ 0.006 * dust - 0.010 * (1.0 - smoothstep(0.0, 0.04, abs(joint))) * stress
			- 0.007 * pit + 0.014 * gem + 0.008 * laminate;

	// Surface gradients give the rotated lofts a physical bump scale
	// without UV tangents. Fade the relief at grazing angles.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 a = cross(dy, NORMAL);
	vec3 b = cross(NORMAL, dx);
	float det = dot(dx, a);
	vec3 grad = (a * dFdx(relief) + b * dFdy(relief)) * sign(det) / max(abs(det), 0.0001);
	float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	NORMAL = normalize(NORMAL - grad * (1.0 - edge * edge));

	// Translucent platelets lie under the polished surface. The tint
	// depends on the thickness of the laminate and the viewing angle.
	float film = smoothstep(0.28, 0.75, depth + 0.13 * (crystal - 0.5));
	float rim = smoothstep(0.05, 0.89, edge);
	vec3 pearl = mix(vec3(0.015, 0.064, 0.098), vec3(0.066, 0.057, 0.090),
			smoothstep(0.18, 0.87, 0.56 * film + 0.42 * rim));
	float luster = smoothstep(0.36, 0.73, 0.45 * shell + 0.35 * flake + 0.20 * bed);
	float inclusion = mix(0.60 * film, 0.24, enamel) * (0.30 + 0.62 * luster);
	float silver = (0.12 * lip + 0.19 * fleck + 0.017 * laminate) * (1.0 - 0.57 * enamel);
	vec3 carbon = mix(vec3(0.004, 0.008, 0.016), vec3(0.024, 0.037, 0.052), 0.56 * depth + 0.44 * enamel);
	vec3 mineral = mix(carbon, pearl, inclusion + 0.22 * rim + 0.09 * gem);
	mineral = mix(mineral, vec3(0.089, 0.152, 0.172), silver);
	mineral *= 0.78 + 0.18 * pores + 0.17 * dust + 0.070 * laminate - 0.43 * fissure - 0.17 * pit;

	// A cover with enamel is a recessed ligament. The bare mineral
	// covers form the beds of the luminous veins. Let a little blue
	// light diffuse through that layer, attenuated by its inclusions.
	// Vertex alpha keeps both finishes on the same batch after a tear.
	float root = enamel * (1.0 - COLOR.a);
	float bed_light = (1.0 - enamel) * (1.0 - COLOR.a);
	// Most of the light emerges at the crest of each rolled bed.
	float transmission = smoothstep(0.65, 1.0, abs(surface_normal.x));
	vec3 scatter = vec3(0.002, 0.018, 0.043) * (bed_light * transmission)
			* (0.49 + 0.65 * film + 0.32 * gem - 0.41 * fissure) * (1.0 - 0.64 * rim);
	EMISSION = OUTPUT_IS_SRGB ? pow(scatter, vec3(1.0 / 2.2)) : scatter;
	mineral *= 1.0 - root * 0.69 - bed_light * 0.43;
	ALBEDO = OUTPUT_IS_SRGB ? pow(mineral, vec3(1.0 / 2.2)) : mineral;
	METALLIC = 0.33 + 0.12 * enamel + 0.06 * gem;
	SPECULAR = 0.34;
	ROUGHNESS = min(1.0, 0.48 - 0.066 * enamel + 0.064 * (pores - 0.5) + 0.066 * (crystal - 0.5)
			+ 0.082 * fissure + 0.11 * pit - 0.069 * gem - 0.18 * silver + 0.17 * root + 0.092 * rim
			+ 0.16 * smoothstep(0.45, 0.90, edge));
	CLEARCOAT = (0.19 + 0.16 * luster) * (1.0 - 0.64 * root) * (1.0 - 0.65 * rim);
	CLEARCOAT_ROUGHNESS = 0.46 + 0.14 * rim - 0.063 * gem;
	AO = sky_access(point, surface_normal);
	AO_LIGHT_AFFECT = 0.62;
}
