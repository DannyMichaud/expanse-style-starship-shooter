shader_type spatial;
// Short-lived glow billboard (hull-impact sparks) faded on the GPU. Each
// MultiMesh instance holds its spawn data: origin = position, basis scale =
// quad size in meters, INSTANCE_CUSTOM.r = spawn time, .g = duration (0 = free).
// Matches the look of a Sprite3D with ShipBuilder.glow_sprite_material whose
// albedo is set to `color` * (1 - age / duration) * `peak` every frame.
render_mode blend_add, unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

global uniform float battle_now;
uniform vec3 color = vec3(1.0);   // sRGB, like a StandardMaterial3D albedo
uniform bool moving = false;
uniform float peak = 4.0;
uniform sampler2D glow : source_color, filter_linear, repeat_disable;

varying vec3 tint;

vec3 srgb_to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void vertex() {
	float dur = INSTANCE_CUSTOM.g;
	float age = max(battle_now - INSTANCE_CUSTOM.r, 0.0);
	if (dur <= 0.0 || age >= dur) {
		VERTEX = vec3(0.0, 0.0, 1.0);   // behind the camera: clipped
	} else {
		// Albedo colors are converted to linear after scaling, as a material's are.
		tint = srgb_to_linear(color * (peak * (1.0 - age / dur)));
		float size = length(MODEL_MATRIX[0].xyz);
		vec3 position = MODEL_MATRIX[3].xyz;
		if (moving) {
			position += MODEL_MATRIX[1].xyz * age;
		}
		vec3 center = (VIEW_MATRIX * vec4(position, 1.0)).xyz;
		VERTEX = center + vec3(VERTEX.xy * size, 0.0);   // camera-facing
	}
}

void fragment() {
	vec4 g = texture(glow, UV);
	ALBEDO = tint * g.rgb;
	ALPHA = g.a;
}
