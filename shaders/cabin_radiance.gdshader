shader_type sky;
// Incident light from the enclosed side of the longitudinal cutaway.
// Used only for reflection, so it need not be redrawn when the camera moves.
void sky() {
	vec3 v = normalize(EYEDIR);
	// Project onto the inside of the deck bay, Z toward the drive.
	vec3 p = v / max(max(abs(v.x), abs(v.y)), 1.25 * abs(v.z));
	vec3 light = mix(vec3(0.026, 0.032, 0.044), vec3(0.12, 0.15, 0.19), 0.5 - 0.5 * v.z);
	if (p.z < -0.795) {
		float rail = abs(abs(p.y) - 0.59);
		light += vec3(3.7, 4.3, 5.0) * (1.0 - smoothstep(0.042, 0.070, rail)) * step(abs(p.x), 0.91);
	} else if (abs(p.x) > 0.99) {
		float console = step(abs(p.z - 0.14), 0.24) * step(abs(p.y), 0.83);
		float divider = step(0.025, abs(fract(p.y * 2.45) - 0.5));
		light += vec3(0.12, 0.54, 0.87) * console * divider;
		light += vec3(1.8, 0.74, 0.27) * step(abs(p.z + 0.51), 0.025);
	} else {
		light += vec3(0.64, 0.85, 1.1) * step(abs(abs(p.x) - 0.62), 0.043);
	}
	COLOR = light;
}
