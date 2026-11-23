shader_type spatial;
// GPU-pooled additive glow billboard & anamorphic lens flare (Effects).
// Matches Sprite3D + glow_sprite_material and billboard_keep_scale QuadMesh streaks
// in a single draw call with zero per-tick CPU updates.
// Instance layout:
//   MODEL_MATRIX[3].xyz = spawn world position
//   MODEL_MATRIX[0].xyz = world velocity (0 for static, ship.velocity for muzzle flashes)
//   MODEL_MATRIX[1].xyz = sRGB base color
//   MODEL_MATRIX[2].xyz = vec3(width_m, height_m, 0.0)
//   INSTANCE_CUSTOM = vec4(spawn_time, duration, peak_energy, fade_power)
render_mode blend_add, unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

global uniform float battle_now;
uniform sampler2D glow : source_color, filter_linear, repeat_disable;

varying vec3 tint;

vec3 srgb_to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void vertex() {
	float dur = INSTANCE_CUSTOM.g;
	float age = battle_now - INSTANCE_CUSTOM.r;
	if (dur <= 0.0 || age < 0.0 || age >= dur) {
		VERTEX = vec3(0.0, 0.0, 1.0);   // behind the camera: clipped
		tint = vec3(0.0);
	} else {
		float rem = clamp(1.0 - age / dur, 0.0, 1.0);
		float p = INSTANCE_CUSTOM.a;
		float fade = p > 1.01 ? pow(max(rem, 1e-5), p) : rem;
		tint = srgb_to_linear(MODEL_MATRIX[1].xyz * (INSTANCE_CUSTOM.b * fade));
		vec3 world_pos = MODEL_MATRIX[3].xyz + MODEL_MATRIX[0].xyz * age;
		vec3 center = (VIEW_MATRIX * vec4(world_pos, 1.0)).xyz;
		VERTEX = center + vec3(VERTEX.x * MODEL_MATRIX[2].x, VERTEX.y * MODEL_MATRIX[2].y, 0.0);
	}
}

void fragment() {
	vec4 g = texture(glow, UV);
	ALBEDO = tint * g.rgb;
	ALPHA = g.a;
}
