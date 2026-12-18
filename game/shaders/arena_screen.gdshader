shader_type spatial;
// Glowing screens / signs: animated colour blocks + scanlines (arcade games, TVs, menu boards).
render_mode unshaded, cull_back;

#include "res://shaders/arena_common.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.4, 0.8, 1.0);
uniform float energy = 1.6;
uniform float animate = 1.0;
uniform float blocks = 8.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = UV * vec2(blocks, blocks * 0.7);
	float t = floor(TIME * 2.0 * animate);
	float b = h21(floor(p) + vec2(t * 0.37, floor(wpos.x * 3.0 + wpos.z * 5.0)));
	float scan = 0.85 + 0.15 * sin(UV.y * 260.0 + TIME * 6.0 * animate);
	vec3 c = mix(tint * 0.45, tint, b) * scan;
	c += vec3(0.08) * step(0.92, b);
	ALBEDO = c * energy;
}
