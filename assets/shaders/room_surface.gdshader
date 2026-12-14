// The room's own surfaces (see RoomPanel): walls, floors and counters, painted
// from the room textures by where they are in the world, so the texture runs on
// unbroken from one piece to the next and over a stage's new strip. The floor
// is at y 0 everywhere.
// Walls: wainscot up to lower_height, a trim rail, plaster above, the top in
// wainscot wood. The face looking outdoors (outside_dir, per panel) is a
// woodland cottage's: a stone footing, cream plaster, and dark timber beams
// (posts every timber_spacing, a sill beam, a top beam, and a brace in every
// third bay), all painted here so no extra pieces are drawn.
// Inside, the plaster has the cottage's timber frame too (like the concept
// art): a beam along the top, and on the side walls a post between each pair
// of windows (every inside_post_spacing along z, from the trim rail up).
// Floors: the floor texture on every face.
// Counters: a cream stone slab on top (its edge showing down the sides), and
// cupboard doors below it, fitted to the counter's own box (box_height), over a
// dark kick board.
// With the soft toon lighting, like everything else.
shader_type spatial;

const int WALL = 0;
const int FLOOR = 1;
const int COUNTER = 2;

uniform int kind = 0;
uniform sampler2D upper_texture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;  // Plaster; the floor; the counter top.
uniform sampler2D lower_texture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;  // Wainscot; cupboard doors.
uniform sampler2D trim_texture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D outside_texture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float upper_tile = 2.0;    // Meters one copy of upper_texture covers.
uniform float lower_tile = 1.0;    // Meters across one copy of the wainscot (it spans lower_height tall).
uniform float lower_height = 1.0;  // Top of the wainscot.
uniform float trim_height = 0.12;  // The rail over it.
uniform float trim_aspect = 6.4;   // trim_texture's width over its height.
uniform float outside_tile = 1.2;  // The footing's stone (outside_texture).
uniform float footing = 0.7;       // Top of the stone footing, outdoors.
uniform float wall_top = 3.0;      // The walls' height, for the top beam.
uniform float timber_spacing = 1.8;
uniform float timber_width = 0.15;
uniform vec3 plaster_tint : source_color = vec3(1.08, 1.02, 0.9);
uniform vec3 timber_tint : source_color = vec3(0.5, 0.36, 0.28);
uniform float inside_beam = 0.0;          // The top beam's depth inside (0: none).
uniform float inside_post_spacing = 0.0;  // Side walls' posts (0: none). Windows are every 2.5 m from z 1.25.
uniform float inside_post_width = 0.16;
uniform float door_aspect = 1.0;   // Cupboard texture's width over its height (a pair of doors, square).
uniform float saturation = 1.0;    // Under 1 calms the colour (the room's warm light already adds plenty).
uniform float brightness = 1.0;
uniform vec3 tint = vec3(1.0);  // Multiplies the finished colour (stage 5's makeover: Makeover).
uniform vec4 wall_paint = vec4(1.0, 1.0, 1.0, 0.0);  // The inside plaster painted rgb, by a (the makeover).
uniform vec4 wood_paint = vec4(1.0, 1.0, 1.0, 0.0);  // The inside wainscot, rail, beams and posts painted rgb, by a.
uniform float roughness : hint_range(0.0, 1.0) = 0.9;
instance uniform vec3 outside_dir = vec3(0.0);  // The wall face that looks outdoors (none: zero).
instance uniform float box_height = 1.0;        // A counter's height (its box), for its cupboard doors.
uniform vec3 stone_color : source_color = vec3(0.93, 0.88, 0.79);  // The counter top.
uniform vec3 kick_color : source_color = vec3(0.30, 0.34, 0.26);   // The strip under the cupboards.
uniform float slab = 0.045;        // The stone top's thickness, shown down the sides.
uniform float kick = 0.07;         // The kick board's height.

varying vec3 world_pos;
varying vec3 world_normal;
varying float from_top;  // Down from the box's top (counters).

// A soft speckle for the stone.
float speckle(vec2 p) {
	vec2 cell = floor(p);
	float h = fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
	return step(0.93, h);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	from_top = box_height * 0.5 - VERTEX.y;
}

vec3 stone(vec2 p) {
	float fine = speckle(p * 140.0) * 0.08 + speckle(p * 61.0 + 3.0) * 0.05;
	float cloud = sin(p.x * 3.1 + sin(p.y * 2.3)) * 0.02;
	return stone_color * (1.0 - fine + cloud);
}

// `c` painted `paint`.rgb by `paint`.a, keeping a little of its light and dark.
vec3 painted(vec3 c, vec4 paint) {
	if (paint.a <= 0.0) {
		return c;
	}
	float g = dot(c, vec3(0.299, 0.587, 0.114));
	return mix(c, paint.rgb * (0.85 + 0.35 * (g - 0.5)), paint.a);
}

// The outdoor face: stone footing, then plaster framed by timber.
vec3 cottage(float along, float y) {
	if (y < footing) {
		return texture(outside_texture, vec2(along, -y) / outside_tile).rgb * vec3(0.92, 0.86, 0.8);
	}
	vec3 timber = texture(lower_texture, vec2(along / lower_tile, y)).rgb * timber_tint;
	float half_beam = timber_width * 0.5;
	if (y < footing + timber_width || y > wall_top - timber_width) {
		return timber;  // Sill beam and top beam.
	}
	float bay = along / timber_spacing;
	float across = fract(bay) * timber_spacing;  // Meters into this bay.
	if (across < half_beam || across > timber_spacing - half_beam) {
		return timber;  // A post.
	}
	float up = (y - footing - timber_width) / (wall_top - footing - 2.0 * timber_width);
	if (mod(floor(bay), 3.0) == 1.0 && abs(across / timber_spacing - up) * timber_spacing < half_beam * 0.8) {
		return timber;  // A brace.
	}
	return texture(upper_texture, vec2(along, -y) / upper_tile).rgb * plaster_tint;
}

void fragment() {
	vec3 n = world_normal;
	bool flat_face = abs(n.y) > 0.5;
	float along = abs(n.x) > abs(n.z) ? -world_pos.z * sign(n.x) : world_pos.x * sign(n.z);  // Left to right, seen from in front.
	float y = world_pos.y;
	vec3 color;
	if (kind == COUNTER && flat_face) {
		color = stone(world_pos.xz);
	} else if (kind == FLOOR) {
		color = texture(upper_texture, world_pos.xz / upper_tile).rgb;
	} else if (kind == COUNTER) {
		float doors = max(box_height - slab - kick, 0.1);
		if (from_top < slab) {
			color = stone(vec2(along, y)) * (from_top > slab - 0.008 ? 0.82 : 0.95);  // The slab's edge, a line under it.
		} else if (from_top > box_height - kick) {
			color = kick_color;
		} else {
			color = texture(lower_texture, vec2(along / (doors * door_aspect), (from_top - slab) / doors)).rgb;
		}
	} else if (flat_face) {
		color = texture(lower_texture, world_pos.xz / lower_tile).rgb;
	} else if (dot(n, outside_dir) > 0.5) {
		color = cottage(along, y);
	} else if (y < lower_height) {
		color = painted(texture(lower_texture, vec2(along / lower_tile, (lower_height - y) / lower_height)).rgb, wood_paint);
	} else if (y < lower_height + trim_height) {
		color = painted(texture(trim_texture, vec2(along / (trim_height * trim_aspect), (lower_height + trim_height - y) / trim_height)).rgb, wood_paint);
	} else {
		color = painted(texture(upper_texture, vec2(along, -y) / upper_tile).rgb, wall_paint);
		vec3 timber = painted(texture(lower_texture, vec2(along / lower_tile, y)).rgb * timber_tint * 1.15, wood_paint);
		float post_at = inside_post_spacing > 0.0 && abs(n.x) > abs(n.z) ? abs(fract(world_pos.z / inside_post_spacing + 0.5) - 0.5) * inside_post_spacing : 1e6;
		if (y > wall_top - inside_beam || post_at < inside_post_width * 0.5) {
			color = timber;
		} else if (y > wall_top - inside_beam - 0.025 || post_at < inside_post_width * 0.5 + 0.02) {
			color *= 0.78;  // A soft shadow line beside the wood.
		}
	}
	float grey = dot(color, vec3(0.299, 0.587, 0.114));
	ALBEDO = mix(vec3(grey), color, saturation) * brightness * tint;
	ROUGHNESS = roughness;
	SPECULAR = 0.5;
}

#include "res://assets/shaders/soft_toon_light.gdshaderinc"
