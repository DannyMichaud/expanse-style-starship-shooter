shader_type canvas_item;

// Expanse G-LOC & hull impact vignette:
// - Progressive peripheral retinal desaturation (grey-out) before tunnel blackout
// - Accelerated lub-dub vascular heartbeat pulse under severe g-stress
// - Crisp directional-feeling crimson shock flash on heavy hull hits
uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float g_amount : hint_range(0.0, 1.0) = 0.0;
uniform float damage : hint_range(0.0, 1.0) = 0.0;
// Optional normalized screen-space direction toward impact (0,0 = omnidirectional shock).
uniform vec2 hit_dir = vec2(0.0);

void fragment() {
	float g = clamp(g_amount, 0.0, 1.0);
	float dmg = clamp(damage, 0.0, 1.0);
	if (g <= 0.001 && dmg <= 0.001) {
		discard;
	}
	vec3 scene = texture(screen_texture, SCREEN_UV).rgb;
	vec2 uv = UV - 0.5;
	vec2 asp = vec2(uv.x * 1.6, uv.y);
	float r = length(asp);
	vec3 out_col = scene;

	if (g > 0.001) {
		// Double-beat cardiac waveform (systolic lub + diastolic dub), accelerating with g-stress.
		float bpm_hz = mix(1.25, 2.45, g);
		float phase = fract(TIME * bpm_hz);
		float dp1 = (phase - 0.12) * 18.181818;
		float dp2 = (phase - 0.30) * 13.333333;
		float lub = exp(-dp1 * dp1);
		float dub = 0.62 * exp(-dp2 * dp2);
		float pulse = (lub + dub) * smoothstep(0.22, 0.85, g);

		// 1. Peripheral desaturation / grey-out (sets in well before full blackout).
		float desat_inner = mix(0.82, 0.08, g);
		float desat_outer = desat_inner + mix(0.55, 0.32, g);
		float periph = smoothstep(desat_inner, desat_outer, r);
		float desat = clamp((periph * 0.88 + g * 0.38) * smoothstep(0.02, 0.55, g), 0.0, 0.96);
		float lum = dot(scene, vec3(0.299, 0.587, 0.114));
		vec3 grey_col = vec3(lum * 0.90, lum * 0.94, lum * 1.02) * mix(1.0, 0.72, g * periph);
		out_col = mix(scene, grey_col, desat);

		// 2. Tunnel vision narrowing to blackout with subtle vascular heartbeat contraction.
		float inner = mix(0.96, 0.02, g) - pulse * 0.055 * g;
		float outer = inner + mix(0.52, 0.24, g);
		float tunnel = smoothstep(inner, outer, r) * min(1.0, g * 2.35);
		// Fine retinal grain at the blackout boundary for organic physiological feel.
		float grain = fract(sin(dot(floor(FRAGCOORD.xy * 0.5) + floor(TIME * 24.0), vec2(12.9898, 78.233))) * 43758.5453);
		float dark_a = clamp(tunnel + g * g * 0.62 + (grain - 0.5) * 0.04 * tunnel * (1.0 - tunnel), 0.0, 1.0);
		// Faint dark-crimson vascular pressure tint pulsing in the tunnel rim under extreme g.
		vec3 blackout_col = vec3(0.09, 0.008, 0.012) * pulse * (1.0 - g * 0.45);
		out_col = mix(out_col, blackout_col, dark_a);
	}

	// 3. Crisp directional-feeling red shock flash on heavy hull hits.
	if (dmg > 0.001) {
		float dir_len = length(hit_dir);
		vec2 dir_n = dir_len > 0.01 ? hit_dir / dir_len : vec2(0.0);
		vec2 uv_n = r > 1e-4 ? asp / r : vec2(0.0);
		// Directional bias if hit_dir given; subtle shock-wave asymmetry if omni.
		float dir_bias = dir_len > 0.01
			? mix(0.45, 1.45, smoothstep(-0.35, 0.85, dot(uv_n, dir_n)))
			: (0.88 + 0.16 * sin(atan(uv.y, uv.x) * 3.0 + TIME * 12.0));
		float rim_flash = smoothstep(0.32, 1.05, r) * dir_bias;
		float dr = (r - mix(0.42, 0.92, 1.0 - dmg)) * 7.142857;
		float shock_ring = exp(-dr * dr) * dmg * 0.45;
		float d_alpha = clamp((rim_flash * 0.58 + shock_ring) * dmg, 0.0, 0.88);
		vec3 hit_col = mix(vec3(0.68, 0.03, 0.02), vec3(1.0, 0.22, 0.10), clamp(dmg * 0.85 + shock_ring, 0.0, 1.0));
		// Brief sharp red-tinted contrast jolt at the moment of impact.
		out_col = mix(out_col * (1.0 + 0.18 * dmg * (1.0 - rim_flash)), hit_col, d_alpha);
	}

	COLOR = vec4(out_col, 1.0);
}
