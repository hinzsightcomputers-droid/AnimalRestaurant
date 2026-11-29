// soft_toon_double.gdshader that dithers away near the camera (NEAR_FADE in
// soft_toon_surface): for trees outdoors (WoodPiece.fade_near_camera).
shader_type spatial;
render_mode cull_disabled;

#define NEAR_FADE
#include "res://assets/shaders/soft_toon_surface.gdshaderinc"
