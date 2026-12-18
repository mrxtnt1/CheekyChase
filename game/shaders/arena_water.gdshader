shader_type spatial;
// Fountain water: rippling pool surface, or a falling sheet (flow = 1) scrolling down the curtain.
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/arena_common.gdshaderinc"

uniform vec3 deep : source_color = vec3(0.07, 0.3, 0.36);
uniform vec3 shallow : source_color = vec3(0.4, 0.78, 0.78);
uniform float alpha = 0.8;
uniform float flow = 0.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float h;
	vec3 c;
	float a = alpha;
	if (flow > 0.5) {
		vec2 p = vec2(UV.x * 2.5, UV.y * 1.2 + TIME * 1.7);
		float streak = vnoise(vec2(p.x * 3.0, p.y)) * 0.6 + vnoise(vec2(p.x * 9.0, p.y * 2.2)) * 0.4;
		h = streak * 0.004;
		c = mix(shallow, vec3(0.92, 0.97, 1.0), streak * 0.6);
		a = alpha * (0.35 + streak * 0.55);
	} else {
		vec2 p = wpos.xz;
		h = (sin(p.x * 7.0 + TIME * 2.2) + sin(p.y * 6.3 - TIME * 1.9) + sin((p.x + p.y) * 9.0 + TIME * 3.1) * 0.6) * 0.0012
			+ vnoise(p * 5.0 + vec2(TIME * 0.4, TIME * 0.25)) * 0.0025;
		float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		c = mix(deep, shallow, 0.35 + fres * 0.5);
		a = mix(alpha, 0.95, fres);
	}
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	NORMAL = bump_normal(NORMAL, VERTEX, h, 1.0);
	ALBEDO = c;
	ROUGHNESS = 0.04;
	METALLIC = 0.0;
	SPECULAR = 0.8;
	ALPHA = a;
}
