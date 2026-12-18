shader_type spatial;
// Stylised blobby foliage (tree canopies, bushes, hedges): soft height/normal gradient, wind sway,
// baked AO from vertex colour R. No textures.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert_wrap, specular_schlick_ggx;

#include "res://shaders/arena_common.gdshaderinc"

uniform vec3 color_top : source_color = vec3(0.45, 0.62, 0.22);
uniform vec3 color_bottom : source_color = vec3(0.16, 0.3, 0.12);
uniform float wind = 0.05;
uniform float variation = 0.18;
uniform float clump = 2.2;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = smoothstep(1.0, 4.0, w.y);
	float s = sin(TIME * 1.3 + w.x * 0.31 + w.z * 0.23) + 0.45 * sin(TIME * 2.7 + w.x * 0.9 + w.y);
	VERTEX.x += s * wind * h;
	VERTEX.z += cos(TIME * 1.05 + w.z * 0.29 + w.y * 0.5) * wind * 0.7 * h;
	wpos = w;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float up = wnrm.y * 0.5 + 0.5;
	float n = fbm(wpos.xz * 0.9 + vec2(wpos.y * 0.6));
	float leaf = vnoise(vec2(wpos.x + wpos.z, wpos.y) * clump * 4.0) * 0.6 + vnoise(wpos.xz * clump * 7.0 + wpos.y) * 0.4;
	float t = clamp(up * 0.85 + (n - 0.5) * 0.7 + (COLOR.r - 0.6) * 0.8, 0.0, 1.0);
	vec3 c = mix(color_bottom, color_top, t);
	c *= 1.0 + (leaf - 0.5) * variation * 2.0;
	ALBEDO = c * mix(1.0, COLOR.r, 0.35);
	ROUGHNESS = 0.8;
	SPECULAR = 0.25;
	AO = COLOR.r;
	AO_LIGHT_AFFECT = 0.35;
	NORMAL = bump_normal(NORMAL, VERTEX, leaf * 0.035, 1.0);
	BACKLIGHT = c * 0.3;
}
