shader_type spatial;
// GPU-pooled additive glow billboard & anamorphic lens flare (Effects).
// Matches Sprite3D + glow_sprite_material and billboard_keep_scale QuadMesh streaks
// in a single draw call with zero per-tick CPU updates.
// Instance layout:
//   MODEL_MATRIX[3].xyz = spawn world position
//   MODEL_MATRIX[0].xyz = world velocity (0 for static, ship.velocity for muzzle flashes)
//   MODEL_MATRIX[1].xyz = sRGB base color
//   MODEL_MATRIX[2].xyz = vec3(width_m, height_m, impact_radius_m)
//   INSTANCE_CUSTOM = vec4(spawn_time, duration, peak_energy, fade_power)
render_mode blend_add, unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

global uniform float battle_now;
uniform sampler2D glow : source_color, filter_linear, repeat_disable;

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
varying vec3 tint;
varying vec2 impact;

vec3 srgb_to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void vertex() {
	impact = vec2(0.0);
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
		float radius = MODEL_MATRIX[2].z;
		if (radius > 0.0 && center.z < 0.0) {
			// Cover the front of the luminous volume. Preserve its projected
			// center and size, and keep opaque foreground depth testing.
			// A camera within the luminous gas sees the volume itself.
			// Ease out the optical halo as its source fills the frame.
			float angular = radius * abs(PROJECTION_MATRIX[1][1]) / -center.z;
			tint *= 1.0 - smoothstep(0.30, 1.2, angular);
			// At fleet distances let the optical point spread cover a few
			// pixels. Physical cloud size and the depth test stay in metres.
			float pixels = MODEL_MATRIX[2].x * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y / (-2.0 * center.z);
			if (radius > 5.0 && pixels < 38.0) {
				float spread = min(2.7, 38.0 / max(pixels, 0.01));
				VERTEX.xy = center.xy + (VERTEX.xy - center.xy) * spread;
				tint /= spread;
			}
			impact = vec2(-center.z, radius);
			VERTEX *= max(0.12, 1.0 + radius / center.z);
		}
	}
}

void fragment() {
	if (impact.y > 0.0) {
		float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, depth));
		vec4 scene = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
		// Fraction of the flash in front of the hull. This also softens
		// the silhouette when the aperture is viewed at a grazing angle.
		float dz = (-scene.z / max(0.000001,scene.w) - impact.x) / impact.y;
		vec2 q = 2.0 * UV - 1.0;
		float r2 = dot(q,q);
		float flare = exp(-48.0*r2) + 0.071*exp(-8.0*r2);
		ALBEDO = tint;
		ALPHA = flare * (1.0 - smoothstep(0.52,1.0,r2)) * smoothstep(-1.0,0.31,dz);
	} else {
		vec4 g = texture(glow, UV);
		ALBEDO = tint * g.rgb;
		ALPHA = g.a;
	}
}
