shader_type spatial;
// The arena floor: flagstones laid in rings round the centre, a bronze crescent medallion,
// bronze inlay rings and eight spokes, all worked out from world position, so no textures to
// author. Grout lines sit a touch lower in the normals and darker.

uniform vec3 stone_a : source_color = vec3(0.47, 0.45, 0.42);
uniform vec3 stone_b : source_color = vec3(0.37, 0.355, 0.335);
uniform vec3 grout : source_color = vec3(0.13, 0.125, 0.12);
uniform vec3 bronze : source_color = vec3(0.6, 0.42, 0.2);
uniform vec3 medallion : source_color = vec3(0.2, 0.19, 0.18);
uniform float ring_width = 1.7;
uniform float slab_length = 1.9;
uniform sampler2D detail : hint_default_white;
uniform sampler2D detail_normal : hint_normal;

varying vec3 wpos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float band(float d, float half_width, float soft) {
	return 1.0 - smoothstep(half_width, half_width + soft, abs(d));
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float r = length(p);
	float a = atan(p.y, p.x);

	// flagstones in rings, staggered from ring to ring
	float ring = floor(r / ring_width);
	float rf = fract(r / ring_width);
	float circ = 6.28318 * (ring + 0.5) * ring_width;
	float segs = max(6.0, floor(circ / slab_length));
	float s = (a / 6.28318 + 0.5 + hash(vec2(ring, 3.0))) * segs;
	float seg = floor(s);
	float sf = fract(s);
	float gap = min(min(rf, 1.0 - rf) * ring_width, min(sf, 1.0 - sf) * circ / segs);
	float line = 1.0 - smoothstep(0.018, 0.04, gap);

	float n = texture(detail, p * 0.11).r;
	float h = hash(vec2(ring, seg));
	vec3 col = mix(stone_a, stone_b, h * 0.8 + n * 0.2);
	col *= 0.86 + 0.28 * n;

	// the centre: a dark disc with a bronze crescent
	float disc = 1.0 - smoothstep(2.95, 3.0, r);
	col = mix(col, medallion * (0.9 + 0.2 * n), disc);
	line *= 1.0 - disc;
	float moon = (1.0 - smoothstep(1.55, 1.58, r)) * smoothstep(1.3, 1.33, length(p - vec2(0.55, 0.25)));

	// bronze inlay: rings and eight spokes
	float inlay = band(r - 3.1, 0.05, 0.02);
	inlay = max(inlay, band(r - 12.0, 0.035, 0.015));
	inlay = max(inlay, band(r - 21.75, 0.07, 0.02));
	float step_a = 3.14159 / 4.0;
	float da = abs(fract(a / step_a + 0.5) - 0.5) * step_a * r;
	inlay = max(inlay, band(da, 0.03, 0.012) * step(3.1, r) * step(r, 12.0));
	inlay = max(inlay, moon);

	col = mix(col, grout, line * (1.0 - inlay));
	ALBEDO = mix(col, bronze * (0.85 + 0.3 * n), inlay);
	METALLIC = inlay * 0.8;
	ROUGHNESS = mix(0.8 + 0.12 * n + line * 0.1, 0.32, inlay);
	NORMAL_MAP = texture(detail_normal, p * 0.23).xyz;
	NORMAL_MAP_DEPTH = 0.6 + line * 0.8;
}
