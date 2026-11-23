shader_type spatial;
// Projectile tracer streak flown on the GPU. Each MultiMesh instance holds a
// round's launch data: origin = position at time t0, basis x = velocity,
// basis y = velocity relative to the shooter, INSTANCE_CUSTOM.r = t0 and .g = 1
// while the round lives (0 = free slot).
// Rounds fly straight, so the CPU writes an instance only when a round is
// fired or removed; the streak is stretched and thickened with camera
// distance so it stays visible at any range. A streak trails its round along
// the barrel's direction (velocity relative to the shooter): that is the line
// a burst's rounds form at any instant, while their velocity in the battle
// frame points well off it whenever the shooter is moving.
render_mode blend_add, unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

global uniform float battle_now;   // battle time of the rendered frame
uniform vec4 color : source_color = vec4(1.0);
uniform float min_width = 0.35;
uniform float width_per_m = 0.0011;
uniform float min_length = 18.0;
uniform float length_per_m = 0.012;

varying vec3 local_p;

void vertex() {
	vec3 v = MODEL_MATRIX[0].xyz;
	float sp = length(v);
	if (INSTANCE_CUSTOM.g < 0.5 || sp < 1.0) {
		VERTEX = vec3(0.0, 0.0, 1.0);   // behind the camera: clipped
		local_p = vec3(0.0);
	} else {
		vec3 p = MODEL_MATRIX[3].xyz + v * (battle_now - INSTANCE_CUSTOM.r);
		vec3 cam = INV_VIEW_MATRIX[3].xyz;
		float d = length(p - cam);
		float w = max(min_width, d * width_per_m);
		float l = max(min_length, d * length_per_m);
		vec3 u = MODEL_MATRIX[1].xyz;
		float su = length(u);
		vec3 dir = su > 1.0 ? u / su : v / sp;
		vec3 up = abs(dir.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
		vec3 x = normalize(cross(up, dir));
		vec3 y = cross(dir, x);
		local_p = VERTEX;
		// The unit box spans z in [-0.5, 0.5]: head at the round, tail behind.
		vec3 world = p + x * (VERTEX.x * w) + y * (VERTEX.y * w) + dir * ((VERTEX.z - 0.5) * l);
		VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	}
}

void fragment() {
	// Incandescent Expanse PDC tracer: blinding white-gold nose tapering cleanly to fiery amber tail.
	float along = clamp(local_p.z + 0.5, 0.0, 1.0);   // 1 at head, 0 at tail
	float radial = clamp(1.0 - length(local_p.xy) * 1.4, 0.0, 1.0);
	float tail_fade = pow(along, 1.35);
	float a2 = along * along;
	float core_tip = a2 * a2 * sqrt(along) * (0.45 + 0.55 * radial);
	vec3 tail_col = color.rgb * vec3(1.0, 0.62, 0.26);
	vec3 head_col = vec3(1.0, 0.96, 0.84) * 2.1;
	vec3 col = mix(tail_col, color.rgb * 1.35, along) * (0.35 + 0.95 * radial) * tail_fade + head_col * core_tip;
	ALBEDO = col;
	ALPHA = color.a;
}
