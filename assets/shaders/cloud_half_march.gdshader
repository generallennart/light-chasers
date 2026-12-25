shader_type spatial;
// A cloud worked out at half size into the sheet (scripts/galaxy/cloud_half.gd).
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, blend_premul_alpha, fog_disabled;
#define HALF
#include "res://assets/shaders/cloud_volume.gdshaderinc"
