shader_type spatial;
// An individual folded strip travels in the inertial frame. Spawn transform
// stores velocity, half extents, and spin axis in its three basis columns.
// The debris pool handles larger opaque, persistent pieces separately.
render_mode skip_vertex_transform, shadows_disabled, cull_disabled;
global uniform float battle_now;
varying vec3 radiant;
varying float oxide;

void vertex() {
	float age = battle_now - INSTANCE_CUSTOM.x;
	float span = INSTANCE_CUSTOM.y;
	if (age < 0.0 || age >= span || span <= 0.0) {
		VERTEX = vec3(0.0,0.0,1.0);
	} else {
		vec3 motion = MODEL_MATRIX[0].xyz;
		vec3 extent = MODEL_MATRIX[1].xyz;
		vec3 spin = MODEL_MATRIX[2].xyz;
		vec3 axis = normalize(spin);
		float u = age / span;
		float angle = age * length(spin) + INSTANCE_CUSTOM.z;
		float co = cos(angle);
		float si = sin(angle);
		vec3 p = VERTEX * extent;
		// Pinch opposite ends of the subdivided foil into sheared points.
		// The same twist is applied to every duplicate vertex on an edge.
		float skew = fract(INSTANCE_CUSTOM.z * 9.47) - 0.5;
		float fold = 0.14 + 0.33 * skew;
		float taper = 1.0 - abs(VERTEX.z) * (1.08 + skew * VERTEX.z);
		p.y += abs(VERTEX.z) * extent.z * fold;
		p.x = p.x * taper + VERTEX.z * extent.x * (0.4 + skew);
		p.z += VERTEX.x * extent.x * (0.37 - skew);
		vec3 turn = p * co + cross(axis,p) * si + axis * dot(axis,p) * (1.0 - co);
		vec3 n = NORMAL;
		n.z -= sign(VERTEX.z) * fold * n.y;
		n = n * co + cross(axis,n) * si + axis * dot(axis,n) * (1.0 - co);
		vec3 origin = MODEL_MATRIX[3].xyz + motion * age;
		vec3 world = origin + turn * (1.0 - smoothstep(0.79,1.0,u));
		VERTEX = (VIEW_MATRIX * vec4(world,1.0)).xyz;
		NORMAL = normalize(mat3(VIEW_MATRIX) * n);
		oxide = fract(INSTANCE_CUSTOM.z * 4.3);
		float heat = INSTANCE_CUSTOM.w * exp(-age * (2.7 + 6.0 * oxide));
		radiant = vec3(1.0, 0.068 + 0.64 * heat, 0.011 + 0.28 * heat * heat) * heat * heat * 14.0;
	}
}

void fragment() {
	ALBEDO = mix(vec3(0.023,0.029,0.035), vec3(0.32,0.35,0.38), oxide);
	ROUGHNESS = 0.35 + 0.26 * oxide;
	METALLIC = 0.68;
	EMISSION = radiant;
}
