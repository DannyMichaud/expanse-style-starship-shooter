shader_type spatial;
// An individual folded strip travels in the inertial frame. Spawn transform
// stores velocity, half extents, and spin axis in its three basis columns.
// The debris pool handles larger opaque, persistent pieces separately.
render_mode skip_vertex_transform, shadows_disabled, cull_disabled;
global uniform float battle_now;
varying vec3 radiant;
varying float oxide;
varying vec3 plate;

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
		plate = VERTEX;
		vec3 p = VERTEX * extent;
		// Pinch opposite ends of the subdivided foil into sheared points.
		// The same twist is applied to every duplicate vertex on an edge.
		float skew = fract(INSTANCE_CUSTOM.z * 9.47) - 0.5;
		float fold = 0.15 + 0.38 * skew;
		float curl = fract(INSTANCE_CUSTOM.z * 23.68) - 0.5;
		float taper = 1.0 - abs(plate.z) * (0.77 + skew * plate.z);
		// Two creases lift different corners. Keep perimeter vertices
		// shared between the faces and the narrow return edges.
		p.y += abs(plate.z) * extent.z * fold;
		p.y += extent.x * (abs(plate.x) * 0.32 + plate.x * plate.z * curl * 2.1);
		p.x = p.x * taper + plate.z * extent.x * (0.4 + skew);
		p.z += (plate.x * (0.31 - skew) + abs(plate.x) * curl) * extent.x;
		vec3 turn = p * co + cross(axis,p) * si + axis * dot(axis,p) * (1.0 - co);
		vec3 origin = MODEL_MATRIX[3].xyz + motion * age;
		vec3 world = origin + turn * (1.0 - smoothstep(0.79,1.0,u));
		VERTEX = (VIEW_MATRIX * vec4(world,1.0)).xyz;
		oxide = fract(INSTANCE_CUSTOM.z * 4.3);
		float heat = INSTANCE_CUSTOM.w * exp(-age * (3.7 + 6.0 * oxide));
		radiant = vec3(1.0, 0.068 + 0.64 * heat, 0.011 + 0.28 * heat * heat) * heat * heat * 14.0;
	}
}

void fragment() {
	// Use the angular faces of the bent strip for intermittent glints.
	vec3 face = cross(dFdx(VERTEX), dFdy(VERTEX));
	face *= inversesqrt(max(dot(face,face), 1e-24));
	NORMAL = dot(face, VIEW) < 0.0 ? -face : face;
	float footprint = length(fwidth(plate.xz));
	float fine = 1.0 - smoothstep(0.13, 0.68, footprint);
	float edge = max(abs(plate.x), abs(plate.z));
	float backing = smoothstep(0.40, 0.49, edge);
	float seam = (1.0 - smoothstep(0.015, 0.046, abs(plate.x))) * fine;
	float scratch = abs(fract(plate.x * 6.0 + plate.z * 1.39 + 7.5 * oxide) - 0.5);
	float chip = (1.0 - smoothstep(0.0, 0.085, scratch)) * fine;
	vec3 skin = mix(vec3(0.016,0.021,0.027), vec3(0.17,0.19,0.21), oxide);
	if (oxide < 0.23) {
		skin = vec3(0.17,0.046,0.012) * (0.32 + oxide * 2.6);
	}
	float bare = clamp(0.65 * backing + chip * 0.39 + 0.34 * seam, 0.0, 1.0);
	ALBEDO = mix(skin, vec3(0.26,0.24,0.21), bare) * (1.0 - 0.47 * seam);
	ROUGHNESS = 0.54 + 0.19 * oxide - 0.27 * bare;
	METALLIC = 0.48 + 0.41 * bare;
	EMISSION = radiant * (0.38 + 0.68 * backing + 0.22 * chip);
}
