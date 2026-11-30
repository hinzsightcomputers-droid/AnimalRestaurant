// Melted chocolate in a bowl: a round, glossy pool on a finely divided plane,
// with rings spreading out from where things go in or drip on it (up to four
// at once: `ripples` are x, z in the plane, the start time, and strength).
shader_type spatial;
render_mode specular_schlick_ggx;

uniform vec4 color : source_color = vec4(0.24, 0.12, 0.06, 1.0);
uniform float radius = 0.067;
uniform float now = 0.0;
uniform vec4 ripples[4];
uniform float swirl = 0.0;          // Slowly turns the faint streaks on top.

varying vec2 spot;

float height_at(vec2 p) {
	float h = 0.0;
	for (int i = 0; i < 4; i++) {
		vec4 r = ripples[i];
		float t = now - r.z;
		if (t > 0.0 && t < 2.5 && r.w > 0.0) {
			float d = distance(p, r.xy);
			float front = t * 0.09;   // Thick: the rings go out slowly...
			float behind = smoothstep(front + 0.006, front - 0.002, d);
			h += r.w * 0.0016 * sin((d - front) * 260.0) * exp(-t * 2.2) * exp(-d * 18.0) * behind;
		}
	}
	// ...and settle against the bowl's side.
	return h * smoothstep(radius, radius * 0.8, length(p));
}

void vertex() {
	spot = VERTEX.xz;
	float e = 0.0015;
	float h = height_at(spot);
	VERTEX.y += h;
	vec3 dx = vec3(2.0 * e, height_at(spot + vec2(e, 0.0)) - height_at(spot - vec2(e, 0.0)), 0.0);
	vec3 dz = vec3(0.0, height_at(spot + vec2(0.0, e)) - height_at(spot - vec2(0.0, e)), 2.0 * e);
	NORMAL = normalize(cross(dz, dx));
}

void fragment() {
	float d = length(spot);
	if (d > radius) {
		discard;
	}
	// Faint streaks swirled into it, and a darker edge where it meets the bowl.
	float a = atan(spot.y, spot.x) + swirl + d * 40.0;
	float streak = 0.5 + 0.5 * sin(a * 3.0 + sin(d * 90.0) * 1.5);
	vec3 base = color.rgb * mix(0.92, 1.08, streak);
	base *= mix(1.0, 0.7, smoothstep(radius * 0.8, radius, d));
	ALBEDO = base;
	ROUGHNESS = 0.14;
	SPECULAR = 0.75;
	// The meniscus catching light right at the rim.
	EMISSION = color.rgb * 0.15 * smoothstep(radius * 0.93, radius, d);
}
