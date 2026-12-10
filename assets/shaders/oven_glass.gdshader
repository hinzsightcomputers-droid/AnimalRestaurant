// The window in an oven door (OvenDoor): smoky see-through glass with two
// broad diagonal streaks of shine, like the oven model's own window, warming
// to an orange glow as the oven heats (hot, 0 to 1). On a QuadMesh, its UV
// across the window; aspect is the window's width over its height.
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque;

uniform vec4 tint : source_color = vec4(0.16, 0.19, 0.22, 0.55);
uniform vec4 heat_color : source_color = vec4(1.0, 0.45, 0.12, 1.0);
uniform float hot : hint_range(0.0, 1.0) = 0.0;
uniform float aspect = 2.1;

void fragment() {
	float along = UV.x * aspect + UV.y;  // Streaks running up to the right.
	float streak = smoothstep(0.02, 0.06, abs(along - 0.95) - 0.12) ;
	float streak2 = smoothstep(0.02, 0.06, abs(along - 1.75) - 0.1);
	float shine = (1.0 - streak) + (1.0 - streak2);
	vec3 color = mix(tint.rgb, vec3(0.32, 0.17, 0.08), hot * 0.6);
	ALBEDO = mix(color, vec3(0.85, 0.88, 0.9), shine * 0.22);
	ALPHA = clamp(mix(tint.a, 0.42, hot) + shine * 0.08, 0.0, 1.0);
	EMISSION = heat_color.rgb * hot * 0.35;
	ROUGHNESS = 0.08;
	SPECULAR = 0.6;
}
