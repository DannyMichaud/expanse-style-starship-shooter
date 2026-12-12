shader_type spatial;
// Only the stock between the old joint and the cut survives in this
// draw. A raked split rolls across it, revealing the permanent mesh.
render_mode shadows_disabled;
global uniform float battle_now;
uniform float start;
uniform float duration;
uniform vec3 center;
uniform vec2 extent;
uniform float side;
uniform float depth;
uniform sampler2D profile : filter_linear, repeat_disable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
varying vec3 local;
varying vec3 face;
varying float age;

void vertex() {
	age = clamp((battle_now - start) / duration, 0.0, 1.0);
	local = VERTEX - center;
	face = NORMAL;
	// The last edge yields first while the plating further aft stays
	// attached. Stop short of driving the cover through its backing.
	float inward = clamp(1.0 + local.z*side/depth, 0.0, 1.0);
	float buckle = smoothstep(0.01,0.77,age) * inward * inward;
	VERTEX.z -= side * depth * 0.31 * buckle;
}

void fragment() {
	vec2 uv = local.xy / extent;
	float z = -side * local.z;
	float limit = texture(profile, 0.5 + uv * 0.5).r;
	if (z < -0.01 || z > limit || max(abs(uv.x), abs(uv.y)) > 1.0) {
		discard;
	}
	vec3 q = local / depth;
	vec2 plate = abs(face.z) > 0.62 ? q.xy : vec2(q.x + q.y,q.z);
	float warp = texture(grain, plate * 0.42).r - 0.5;
	float dust = texture(grain, plate * 1.31).r - 0.5;
	// Measure the remaining strip from the actual edge of the finished
	// cut. Each column has one release time across its full depth, so
	// noise on the surface cannot leave islands hanging in the opening.
	float shear = texture(grain, uv * 0.26 + 0.38).r - 0.5;
	float release = clamp(0.84 + uv.y * 0.12 + 0.19 * shear, 0.58, 0.99);
	float front = smoothstep(0.0, release, age);
	float seam = (z - front * limit) / depth;
	if (seam < 0.0 || age >= release) {
		discard;
	}
	float lip = 1.0 - smoothstep(0.0,0.024,seam);
	vec3 stock = min(vec3(0.18), COLOR.rgb * COLOR.rgb);
	float casing = smoothstep(0.65,0.98,abs(face.z));
	float scorch = max(0.64+0.33*lip,0.97*casing);
	ALBEDO = mix(stock,vec3(0.009,0.008,0.007),scorch) * (0.81+0.63*dust);
	ROUGHNESS = 0.69 + dust*0.18;
	METALLIC = 0.61;
	SPECULAR = 0.32 - 0.25*casing;
	// Only the pinched edge flashes. Cool it before it meets the exposed
	// laminate, where the permanent mesh takes over the residual glow.
	float oxide = texture(grain, plate * 4.7).r - 0.5;
	float hot = smoothstep(0.15,0.51,warp + 0.49*dust + 0.48*oxide);
	EMISSION = vec3(0.68,0.065,0.009)*lip*lip*hot*(1.0-smoothstep(0.42,0.94,front));
}
