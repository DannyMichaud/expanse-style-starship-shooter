shader_type spatial;
// Torpedo wake segments in a GpuPool (Effects.torpedo_wake), written once and
// faded on the GPU. Instance data: origin = newer end `b` at battle time
// INSTANCE_CUSTOM.r, basis x = older end `a` - `b` at that time, basis y = the
// wake's drift velocity, INSTANCE_CUSTOM.g = how much older `a` is (s).
#include "res://shaders/torp_wake.gdshaderinc"

void vertex() {
	float t = INSTANCE_CUSTOM.r;
	float age_b = max(battle_now - t, 0.0);
	if (INSTANCE_CUSTOM.b < 0.5 || age_b >= life) {
		VERTEX = vec3(0.0, 0.0, 1.0);   // behind the camera: clipped
	} else {
		vec3 b = MODEL_MATRIX[3].xyz + MODEL_MATRIX[1].xyz * (battle_now - t);
		float k;
		float x;
		VERTEX = wake_vertex(b + MODEL_MATRIX[0].xyz, age_b + INSTANCE_CUSTOM.g, b, age_b, VERTEX.xy, INV_VIEW_MATRIX[3].xyz, VIEW_MATRIX, k, x);
		wake_age = k;
		across = x;
	}
}
