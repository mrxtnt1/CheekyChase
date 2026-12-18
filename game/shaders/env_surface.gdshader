shader_type spatial;
// World surface shader for the level geometry: PBR (albedo/normal/ARM) + world-space macro variation
// to hide tiling + vertex-colour driven grime at wall bases (authored in Blender, COLOR.r).
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float uv_scale = 0.5;
uniform float normal_strength = 1.0;
uniform float roughness_mul = 1.0;
uniform float roughness_add = 0.0;
uniform float macro_strength = 0.14;
uniform float grime_strength = 1.0;
uniform vec3 grime_color : source_color = vec3(0.22, 0.19, 0.15);
uniform float saturation = 0.92;
uniform float ao_strength = 1.0;
uniform bool use_vertex_grime = true;
uniform float wetness = 0.0;
uniform float metallic_mul = 1.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv = UV * uv_scale;
	vec3 alb = texture(tex_albedo, uv).rgb * tint;
	vec3 arm = texture(tex_arm, uv).rgb;
	// world-space macro noise sampled on the dominant plane
	vec2 mp = abs(wnrm.y) > 0.6 ? wpos.xz : (abs(wnrm.x) > abs(wnrm.z) ? wpos.zy : wpos.xy);
	vec3 mn = texture(macro_noise, mp * 0.031).rgb;
	vec3 mn2 = texture(macro_noise, mp * 0.13 + vec2(0.37, 0.11)).rgb;
	float macro = (mn.r - 0.5) * 2.0 * macro_strength + (mn2.g - 0.5) * macro_strength * 0.6;
	alb *= 1.0 + macro;
	float lum = dot(alb, vec3(0.299, 0.587, 0.114));
	alb = mix(vec3(lum), alb, saturation);
	float g = 0.0;
	if (use_vertex_grime) {
		g = COLOR.r * grime_strength;
		float breakup = smoothstep(0.15, 0.85, mn2.b * 0.9 + mn.g * 0.4);
		g = clamp(g * (0.45 + breakup), 0.0, 1.0);
		alb = mix(alb, alb * grime_color * 2.4, g * 0.8);
	}
	ALBEDO = alb;
	AO = mix(1.0, arm.r, ao_strength);
	AO_LIGHT_AFFECT = 0.25;
	ROUGHNESS = clamp(arm.g * roughness_mul + roughness_add + g * 0.08 - wetness * 0.5, 0.04, 1.0);
	METALLIC = arm.b * metallic_mul;
	NORMAL_MAP = texture(tex_normal, uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
}
