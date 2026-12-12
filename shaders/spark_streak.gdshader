shader_type spatial;
// GPU-flown ballistic spark / ricochet / molten slag streak (GpuPool).
// Instance layout:
//   MODEL_MATRIX[3].xyz = spawn world position
//   MODEL_MATRIX[0].xyz = world velocity (m/s)
//   MODEL_MATRIX[1].xyz = linear base RGB color
//   MODEL_MATRIX[2].xyz = vec3(width_m, length_m, width_per_m)
//   COLOR.rgb = encoded direction of travel relative to emitter
//   INSTANCE_CUSTOM = vec4(spawn_time, duration, peak_energy, cool_shift)
render_mode blend_add, unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

global uniform float battle_now;

varying vec2 q;         // x across (-1..1), y along (0 = tail, 1 = hot head)
varying vec3 tint;
varying float life_t;

void vertex() {
	float dur = INSTANCE_CUSTOM.g;
	float age = battle_now - INSTANCE_CUSTOM.r;
	if (dur <= 0.0 || age < 0.0 || age >= dur) {
		VERTEX = vec3(0.0, 0.0, 1.0);   // behind camera: clipped
		q = vec2(0.0);
		tint = vec3(0.0);
		life_t = 1.0;
	} else {
		float t = clamp(age / dur, 0.0, 1.0);
		life_t = t;
		vec3 v = MODEL_MATRIX[0].xyz;
		vec3 dir = normalize(COLOR.rgb * 2.0 - 1.0);
		vec3 p = MODEL_MATRIX[3].xyz + v * age;
		vec3 cam = INV_VIEW_MATRIX[3].xyz;
		float d = length(p - cam);
		vec3 cfg = MODEL_MATRIX[2].xyz;
		float w = max(cfg.x, d * cfg.z) * (1.0 - 0.45 * t);
		float l = max(cfg.y, d * cfg.z * 7.0) * (1.0 - 0.35 * t);
		vec3 side = cross(dir, p - cam);
		float sl = length(side);
		side = sl > 1e-5 ? side / sl : normalize(cross(dir, abs(dir.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
		// QuadMesh spans [-0.5, 0.5]: y = +0.5 at leading spark head, -0.5 at tail.
		float along = VERTEX.y + 0.5;
		q = vec2(VERTEX.x * 2.0, along);
		vec3 world = p + side * (VERTEX.x * 2.0 * w) + dir * ((VERTEX.y - 0.5) * l);
		VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;

		float fade = pow(clamp(1.0 - t, 0.0, 1.0), 1.65);
		vec3 base = MODEL_MATRIX[1].xyz;
		// Cool toward deeper orange-red as molten droplets/sparks age.
		float cool = clamp(INSTANCE_CUSTOM.a * t, 0.0, 0.85);
		vec3 cooled = mix(base, vec3(base.r, base.g * 0.35, base.b * 0.12), cool);
		tint = cooled * (INSTANCE_CUSTOM.b * fade);
	}
}

void fragment() {
	// Expired instances clip behind the camera in vertex(); avoiding discard
	// preserves hardware Early-Z culling across all 768 streak quads.
	float alive = clamp((1.0 - life_t) * 20.0, 0.0, 1.0);
	float across = clamp(1.0 - abs(q.x), 0.0, 1.0);
	float along = clamp(q.y, 0.0, 1.0);
	float a2 = along * along;
	float core = pow(across, 2.2) * pow(along, 1.25);
	float hot_head = pow(across, 3.5) * (a2 * a2 * along) * (1.0 - life_t * 0.6) * alive;
	// The leading droplet rounds off before the end of the card.
	float cap = 1.0 - smoothstep(0.90, 1.0, along + 0.075*q.x*q.x);
	ALBEDO = (tint * core + vec3(1.0, 0.95, 0.85) * hot_head * 2.4) * cap;
	ALPHA = 1.0;
}
