shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_back, depth_draw_never, shadows_disabled;

#define INSTANCED_TORCH
#define MULTIMESH_TORCH
#include "res://shaders/torch.gdshaderinc"
