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
	float split = 0.43*z/depth + 0.22 + warp*0.32 + dust*0.063 + uv.y*0.18;
	float seam = split - age*1.08;
	if (seam < 0.0 || age >= 1.0) {
		discard;
	}
	float lip = 1.0 - smoothstep(0.0,0.068,seam);
	vec3 stock = min(vec3(0.18), COLOR.rgb * COLOR.rgb);
	float casing = smoothstep(0.65,0.98,abs(face.z));
	float scorch = max(0.64+0.33*lip,0.97*casing);
	ALBEDO = mix(stock,vec3(0.009,0.008,0.007),scorch) * (0.81+0.63*dust);
	ROUGHNESS = 0.69 + dust*0.18;
	METALLIC = 0.61;
	SPECULAR = 0.32 - 0.25*casing;
	EMISSION = vec3(0.91,0.16,0.026)*lip*lip*smoothstep(0.08,0.42,warp+dust*0.65);
}
