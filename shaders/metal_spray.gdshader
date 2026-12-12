shader_type spatial;
// A folded strip releases four smaller chips. All travel inertially.
// Spawn transform stores velocity, extents and spin in its basis columns.
// The debris pool handles larger opaque, persistent pieces separately.
render_mode skip_vertex_transform, shadows_disabled, cull_disabled;
global uniform float battle_now;
uniform sampler2D weather : filter_linear_mipmap, repeat_enable;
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
		float phase = INSTANCE_CUSTOM.z;
		float speed = length(spin);
		if (UV.x > 0.5) {
			// Smaller splinters inherit the same drift, with additional
			// separation relative to the parent. No world-space drag.
			phase += UV.x * 2.481;
			vec3 seed = fract(phase * vec3(7.157, 11.741, 17.327)) - 0.5;
			vec3 spread = normalize(seed + 0.93 * axis);
			motion += spread * (4.3 + 7.6 * seed.x) * sqrt(extent.z);
			axis = normalize(axis + spread * 1.33);
			speed *= 1.73 + 1.19 * seed.y;
			// Narrow torn straps, clipped corners and small flakes.
			vec3 profile = UV.x < 1.5 ? vec3(0.13, 0.0, 1.12) :
				(UV.x < 2.5 ? vec3(0.76, 0.0, 0.28) : vec3(0.37, 0.0, 0.53));
			extent *= profile * (0.84 + seed.z);
		}
		// Keep the ballistic origin and spin of each particle. Vary the
		// surviving cross section from crumpled foil to a heavy lip.
		float gauge = fract(phase * 5.83);
		float stock = gauge * gauge;
		float width = fract(phase * 16.17);
		extent *= vec3(0.35 + 1.39 * width * width, 0.19 + 1.48 * stock,
			0.55 + 0.78 * gauge + 0.31 * width);
		float angle = age * speed + phase;
		float co = cos(angle);
		float si = sin(angle);
		plate = VERTEX;
		vec3 p = VERTEX * extent;
		// Opposite edges share each bend and the thickness survives
		// the curl. Shear and notches differ for each release.
		float skew = fract(phase * 9.47) - 0.5;
		float curl = fract(phase * 23.68) - 0.5;
		float bite = fract(plate.x*4.37 + plate.z*3.13 + phase*8.24);
		float taper = 0.92 - abs(plate.z) * (0.39 + skew*plate.z) - 0.28*bite*bite;
		float toe = max(0.0, plate.z - 0.21);
		float heel = max(0.0, -plate.z - 0.13);
		p.y += extent.z * (toe * (0.42 + curl) + heel * (0.19 - skew*0.73));
		p.y += extent.x * plate.x * (plate.z * curl*1.42 + skew*0.47);
		p.x = p.x * taper + plate.z * extent.x * skew;
		p.z += (plate.x * (0.12 - skew*0.57) + bite*0.16 - 0.08) * extent.x;
		vec3 turn = p * co + cross(axis,p) * si + axis * dot(axis,p) * (1.0 - co);
		vec3 origin = MODEL_MATRIX[3].xyz + motion * age;
		vec3 world = origin + turn * (1.0 - smoothstep(0.79,1.0,u));
		VERTEX = (VIEW_MATRIX * vec4(world,1.0)).xyz;
		oxide = fract(phase * 4.3);
		float heat = INSTANCE_CUSTOM.w * exp(-age * (2.71 + 5.3 * oxide + 4.5 * (1.0 - stock)));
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
	// The rolled face keeps its paint. On the torn perimeter the
	// liner is recessed between two brighter shear lips.
	vec2 uv = plate.xz + vec2(oxide, 2.47*oxide);
	float grit = texture(weather, uv*1.43).r - 0.5;
	float scale = texture(weather, uv*0.43).r - 0.5;
	float edge = max(abs(plate.x),abs(plate.z));
	float backing = 1.0 - smoothstep(0.32,0.49,abs(plate.y));
	float seam = abs(plate.x - 0.26 + oxide*0.44);
	float rail = (1.0 - smoothstep(0.028,0.049,seam)) * fine;
	float groove = (1.0 - smoothstep(0.001,0.012,abs(seam-0.043))) * fine;
	float bolt = length(vec2(seam,(fract(plate.z*5.0)-0.5)*0.2));
	float hole = (1.0 - smoothstep(0.009,0.023,bolt)) * fine;
	float chip = smoothstep(0.406,0.50,edge + 0.14*grit + 0.08*scale);
	vec3 skin = mix(vec3(0.016,0.021,0.027), vec3(0.17,0.19,0.22), oxide * oxide);
	if (oxide < 0.23) {
		skin = vec3(0.17,0.046,0.012) * (0.32 + oxide * 2.6);
	}
	float bare = clamp(0.74*chip + 0.52*rail + smoothstep(0.27,0.52,grit+scale),0.0,1.0);
	float cavity = max(max(0.82*groove,hole),0.84*backing);
	ALBEDO = mix(skin,vec3(0.26,0.24,0.21),bare) * (1.0 - cavity) * (0.78 + 0.54*grit + 0.64*scale);
	ROUGHNESS = 0.61 + 0.12 * oxide - 0.26 * bare + 0.16 * cavity;
	METALLIC = 0.31 + 0.55 * bare;
	SPECULAR = 0.48 * (1.0 - cavity);
	EMISSION = radiant * (0.38 + 0.68 * backing + 0.22 * chip);
}
