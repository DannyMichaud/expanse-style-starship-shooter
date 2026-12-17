shader_type spatial;
// MultiMesh-batched torpedo wake head (identical to torp_wake_head.gdshader,
// using INSTANCE_CUSTOM = tail and MODEL_MATRIX[0].xyz = drift for 1 draw call).
#include "res://shaders/torp_wake.gdshaderinc"

void vertex() {
	vec4 tail = INSTANCE_CUSTOM;
	vec3 drift = MODEL_MATRIX[0].xyz;
	vec3 a = tail.xyz + drift * (battle_now - tail.w);
	float k;
	float x;
	VERTEX = wake_vertex(a, max(battle_now - tail.w, 0.0), MODEL_MATRIX[3].xyz, 0.0, VERTEX.xy, INV_VIEW_MATRIX[3].xyz, VIEW_MATRIX, k, x);
	wake_age = k;
	across = x;
}
