shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

#define INSTANCED_TORCH
#include "res://shaders/torch.gdshaderinc"
