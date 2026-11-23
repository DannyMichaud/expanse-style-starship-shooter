shader_type spatial;
// Expanding ionized plasma shockwave shell for nuclear warhead & reactor detonations.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 color : source_color = vec3(0.32, 0.66, 1.0);
uniform vec3 core_color : source_color = vec3(0.90, 0.97, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float energy = 4.0;
uniform float seed = 0.0;

varying vec3 local_dir;

void vertex() {
	local_dir = normalize(VERTEX);
}

void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	// Crisp glowing Fresnel shell that gets thinner as the shockwave expands.
	float rim_pow = mix(1.6, 3.8, progress);
	float rim = pow(1.0 - ndv, rim_pow);
	// Subtle spherical ionization filament pattern.
	vec3 d = normalize(local_dir);
	float n1 = sin(d.x * 11.0 + d.y * 7.0 + progress * 10.0 + seed * 13.0);
	float n2 = cos(d.y * 13.0 - d.z * 9.0 - progress * 14.0 + seed * 7.0);
	float n3 = sin(d.z * 17.0 + d.x * 6.0 + seed * 21.0);
	float plasma = 0.72 + 0.28 * (n1 * 0.4 + n2 * 0.35 + n3 * 0.25);

	float fade = pow(clamp(1.0 - progress, 0.0, 1.0), 1.85);
	float inner_fill = pow(1.0 - ndv, 1.2) * (1.0 - progress) * 0.22;
	vec3 col = mix(color, core_color, clamp(rim * 0.75 + (1.0 - progress) * 0.35, 0.0, 1.0));
	ALBEDO = col * (rim * plasma + inner_fill) * fade * energy;
	ALPHA = 1.0;
}
