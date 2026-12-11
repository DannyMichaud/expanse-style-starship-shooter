shader_type spatial;
// Expanding ionized plasma shockwave shell for nuclear warhead & reactor detonations.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 color : source_color = vec3(0.32, 0.66, 1.0);
uniform vec3 core_color : source_color = vec3(0.90, 0.97, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float energy = 4.0;
uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
uniform float seed = 0.0;

varying vec3 local_dir;

void vertex() {
	local_dir = normalize(VERTEX);
}

void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	// Discontinuous sheets and filaments of ejecta, thinning into vacuum.
	vec3 d = normalize(local_dir);
	vec2 uv = d.xy * 0.36 + d.z * vec2(0.19, 0.47) + seed;
	float n = texture(turbulence, uv + progress * 0.05).r;
	float detail = texture(turbulence, uv.yx * 3.5 + n * 0.23 - progress * 0.12).r;
	float plasma = smoothstep(0.39, 0.81, n * 0.72 + detail * 0.28);
	float rim = pow(1.0 - ndv, 2.6);
	float fade = pow(max(1.0 - progress, 0.0), 2.6);
	vec3 col = mix(color, core_color, plasma * (1.0 - progress));
	ALBEDO = col * (rim + 0.08) * (0.07 + plasma) * fade * energy;
	ALPHA = 1.0;
}
