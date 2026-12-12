shader_type spatial;
// The newest stretch of a burning torpedo's wake (see torp_wake.gdshaderinc):
// from its last wake sample up to the nozzle, on a unit QuadMesh at the
// nozzle. The torpedo sets `tail` (the sample's position and battle time) and
// `drift` whenever it lays a sample.
#include "res://shaders/torp_wake.gdshaderinc"

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
uniform vec4 tail;
uniform vec3 drift;
#else
instance uniform vec4 tail;
instance uniform vec3 drift;
#endif

void vertex() {
	vec3 a = tail.xyz + drift * (battle_now - tail.w);
	float k;
	float x;
	VERTEX = wake_vertex(a, max(battle_now - tail.w, 0.0), MODEL_MATRIX[3].xyz, 0.0, VERTEX.xy, INV_VIEW_MATRIX[3].xyz, VIEW_MATRIX, k, x);
	wake_age = k;
	across = x;
}
