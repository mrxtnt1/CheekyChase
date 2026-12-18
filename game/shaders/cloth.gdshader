shader_type spatial;
// Fabric shader for the generated garments.
// Vertex colour G < 0.5 marks trim bands (cuffs, hems, collars) authored in Blender.
render_mode cull_disabled, depth_draw_opaque;

uniform vec3 main_color : source_color = vec3(0.4);
uniform vec3 trim_color : source_color = vec3(0.85);
uniform bool use_trim = true;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.86;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 7.0;
uniform float detail_strength : hint_range(0.0, 2.0) = 0.28;
uniform float rim_amount : hint_range(0.0, 1.0) = 0.25;
uniform float wear : hint_range(0.0, 1.0) = 0.06;
// highlight for "golden boot" / invulnerability effects
uniform vec3 fx_color : source_color = vec3(1.0, 0.8, 0.2);
uniform float fx_amount : hint_range(0.0, 1.0) = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	bool is_trim = use_trim && COLOR.g < 0.5;
	vec3 c = is_trim ? trim_color : main_color;
	vec2 duv = UV * detail_scale;
	vec3 arm = texture(detail_arm, duv).rgb;
	// weave variation + faint large-scale fading so flat colours never look plastic
	float fade = mix(0.96, 1.02, hash12(floor(UV * 24.0)) * 0.3 + arm.r * 0.7);
	vec3 albedo = c * fade;
	albedo = mix(albedo, albedo * vec3(1.06, 1.03, 0.97) + 0.03, wear * (1.0 - arm.r));
	if (!FRONT_FACING) {
		albedo *= 0.35;
	}
	ALBEDO = albedo;
	ROUGHNESS = clamp(roughness_base + (arm.g - 0.5) * 0.25, 0.4, 1.0);
	METALLIC = 0.0;
	SPECULAR = 0.35;
	AO = mix(1.0, arm.r, 0.6);
	NORMAL_MAP = texture(detail_normal, duv).rgb;
	NORMAL_MAP_DEPTH = detail_strength;
	RIM = rim_amount;
	RIM_TINT = 0.6;
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	EMISSION = fx_color * fx_amount * (0.25 + f * 1.5);
}
