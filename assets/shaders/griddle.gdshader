// The griddle's cooking top, made to read like a real, well-used flat-top:
// seasoned steel that's near black where it's cooked on most (the middle) and
// browner, bronze toward the edges where the seasoning's thinner; bright
// polished scrape lines running front to back where the spatula and scraper
// go; patches of oil that catch the light while the rest stays satin; specks
// of carbon; a faint straw-and-blue temper tint round the edge from the heat;
// and a low warm glow from the burners underneath, strongest in the middle.
// The surface isn't mirror flat either: a fine pitting in the light.
// Food stays the brightest thing on it (the style guide). Made for
// CookSurface's "griddle" look.
shader_type spatial;

uniform vec3 seasoned : source_color = vec3(0.055, 0.052, 0.05);   // The black of years of oil.
uniform vec3 bronze : source_color = vec3(0.2, 0.14, 0.09);        // Thinner seasoning.
uniform vec3 bare : source_color = vec3(0.55, 0.53, 0.5);           // Steel scraped back to shine.
uniform vec3 straw : source_color = vec3(0.62, 0.48, 0.25);         // Temper colors at the edge.
uniform vec3 temper_blue : source_color = vec3(0.22, 0.27, 0.42);
uniform vec3 heat_color : source_color = vec3(1.0, 0.42, 0.1);
uniform float heat : hint_range(0.0, 1.0) = 0.6;
uniform float wear : hint_range(0.0, 1.0) = 0.3;   // How many scrape lines.
uniform vec2 size = vec2(1.14, 0.6);  // The top's width and depth (m), so nothing stretches.

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

// No sin(): that loses precision on big numbers on some cards and shows as blocks.
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
	vec2 c = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(c), hash(c + vec2(1.0, 0.0)), f.x), mix(hash(c + vec2(0.0, 1.0)), hash(c + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float total = 0.0;
	float amount = 0.5;
	for (int i = 0; i < 5; i++) {
		total += noise(p) * amount;
		p = p * 2.03 + vec2(17.1, 9.3);
		amount *= 0.5;
	}
	return total;
}

// Scrape lines: thin, running front to back (z), each its own length and
// brightness, broken up so they come and go like real ones.
float scrapes(vec2 p) {
	float lane = p.x * 420.0;                       // ~2.4 mm lanes across.
	float id = floor(lane);
	float across = abs(fract(lane) - 0.5) * 2.0;    // 0 in the middle of a lane.
	float thin = 1.0 - smoothstep(0.0, 0.2 + hash(vec2(id, 3.0)) * 0.25, across);
	float run = noise(vec2(id * 0.73, p.y * (5.0 + hash(vec2(id, 1.0)) * 9.0)));  // Where along it, it shows.
	float on = step(1.0 - wear * 0.55, hash(vec2(id, 7.0)));                     // Only some lanes.
	return thin * smoothstep(0.45, 0.8, run) * on * (0.4 + hash(vec2(id, 5.0)) * 0.6);
}

// Ridges of the brushed finish, very fine, for the shine to break on.
float brushed(vec2 p) {
	return noise(vec2(p.x * 1400.0, p.y * 18.0));
}

float height_at(vec2 p) {
	return fbm(p * 90.0) * 0.6 + brushed(p) * 0.25;
}

void fragment() {
	vec2 p = local_pos.xz;
	vec2 uv = p / size;                              // -0.5..0.5 across the top.
	float from_middle = length(uv * vec2(1.0, 1.35));
	float edge = max(abs(uv.x) * 2.0, abs(uv.y) * 2.0);  // 1 at the edge.

	// Seasoning: blackest in the middle where it's cooked on most, patchy
	// bronze toward the edges and in blotches.
	float blotch = fbm(p * 6.0);
	float thin_seasoning = smoothstep(0.35, 0.95, from_middle + (blotch - 0.5) * 0.7);
	thin_seasoning = max(thin_seasoning, smoothstep(0.66, 0.8, fbm(p * 14.0 + 3.0)) * 0.6);
	vec3 base = mix(seasoned, bronze, thin_seasoning * 0.6);

	// A faint rainbow of temper colors in a band just inside the edge.
	float band = smoothstep(0.78, 0.9, edge) * (1.0 - smoothstep(0.94, 1.0, edge));
	vec3 temper = mix(straw, temper_blue, smoothstep(0.35, 0.65, fbm(p * 9.0 + 11.0)));
	base = mix(base, temper, band * 0.14);

	// Polished scrape lines (fewer where it's thick with seasoning).
	float scrape = scrapes(p) * (0.55 + thin_seasoning * 0.45);
	base = mix(base, bare, scrape * 0.35);

	// Carbon specks: little black dots.
	vec2 cell = floor(p * 160.0);
	vec2 in_cell = fract(p * 160.0) - 0.5;
	float speck_on = step(0.965, hash(cell + 31.0));
	float speck = speck_on * (1.0 - smoothstep(0.08, 0.22 + hash(cell) * 0.12, length(in_cell)));
	base = mix(base, vec3(0.02, 0.018, 0.016), speck);

	// Oil: patches that shine; the rest is satin.
	float oil = smoothstep(0.5, 0.68, fbm(p * 4.5 + 5.0)) * (1.0 - thin_seasoning * 0.5);

	// Fine pitting and brushing, as a bump in the light.
	float e = 0.0015;
	float h = height_at(p);
	vec2 slope = vec2(height_at(p + vec2(e, 0.0)) - h, height_at(p + vec2(0.0, e)) - h);
	float bump = 0.15 * (1.0 - oil * 0.7);           // Oil fills the pits in.
	NORMAL_MAP = normalize(vec3(-slope.x * bump, -slope.y * bump, 1.0)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	ALBEDO = base;
	METALLIC = mix(0.4, 0.85, scrape) * (1.0 - speck);
	ROUGHNESS = clamp(mix(0.62, 0.34, oil) - scrape * 0.15 + speck * 0.3, 0.2, 0.9);
	SPECULAR = 0.5;
	// Heat: a low glow from underneath, in the middle.
	float middle = 1.0 - smoothstep(0.05, 0.6, from_middle);
	EMISSION = heat_color * middle * heat * 0.035 * (0.7 + blotch * 0.6);
}
