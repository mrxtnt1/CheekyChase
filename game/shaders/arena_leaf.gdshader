shader_type spatial;
// Palm fronds: procedural leaflet cut-out along each frond strip (UV.x along, UV.y across), two-sided.
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;

#include "res://shaders/arena_common.gdshaderinc"

uniform vec3 color_a : source_color = vec3(0.32, 0.55, 0.18);
uniform vec3 color_b : source_color = vec3(0.16, 0.34, 0.1);
uniform float leaflets = 34.0;
uniform float wind = 0.06;

varying vec3 wpos;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float tip = UV.x * UV.x;
	VERTEX.y += sin(TIME * 2.1 + w.x * 0.5 + w.z * 0.4) * wind * tip;
	VERTEX.x += cos(TIME * 1.6 + w.z * 0.6) * wind * 0.6 * tip;
	wpos = w;
}

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float s = fract(u * leaflets + v * 1.4);
	float gap = 0.18 + 0.2 * v;
	float edge = smoothstep(gap - 0.06, gap + 0.06, s) * (1.0 - smoothstep(0.92, 1.0, v));
	float a = max(edge, 1.0 - smoothstep(0.05, 0.1, v));
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	float n = vnoise(wpos.xz * 3.0);
	vec3 c = mix(color_b, color_a, clamp(0.35 + v * 0.5 + (n - 0.5) * 0.4 - u * 0.2, 0.0, 1.0));
	c = mix(c, color_b * 0.7, 1.0 - smoothstep(0.03, 0.08, v));
	ALBEDO = c * mix(0.75, 1.0, COLOR.r);
	ROUGHNESS = 0.7;
	SPECULAR = 0.3;
	BACKLIGHT = c * 0.4;
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
