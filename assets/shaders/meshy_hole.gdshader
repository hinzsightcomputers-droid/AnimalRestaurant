// A Meshy model with a box-shaped hole in it (OvenDoor): nothing inside the box
// hole_min..hole_max is drawn, so the oven's own door can be cut away and a
// door that opens put in its place, with the oven's inside showing behind.
// Otherwise the model's own look, as meshy_surface.gdshader (its texture, its
// blur capped far off). to_fit turns the mesh's own vertex into the space of
// the ModelFit it's part of, so the hole moves with the model.
shader_type spatial;

uniform vec4 base_color : source_color = vec4(1.0);
uniform sampler2D base_texture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float roughness : hint_range(0.0, 1.0) = 0.8;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float max_blur = 1.0;
uniform mat4 to_fit = mat4(1.0);
uniform vec3 hole_min = vec3(0.0);
uniform vec3 hole_max = vec3(0.0);

varying vec3 fit_pos;

void vertex() {
	fit_pos = (to_fit * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (all(greaterThan(fit_pos, hole_min)) && all(lessThan(fit_pos, hole_max))) {
		discard;
	}
	vec2 texels = UV * vec2(textureSize(base_texture, 0));
	float blur = 0.5 * log2(max(dot(dFdx(texels), dFdx(texels)), dot(dFdy(texels), dFdy(texels))));
	ALBEDO = base_color.rgb * textureLod(base_texture, UV, clamp(blur, 0.0, max_blur)).rgb;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	SPECULAR = 0.5;
}
