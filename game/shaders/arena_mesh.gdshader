shader_type spatial;
// See-through wire meshes (chain-link fence, sports nets) drawn procedurally; anti-aliased so the
// fence becomes a soft veil at distance instead of shimmering.
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 color : source_color = vec3(0.6, 0.62, 0.64);
uniform int kind = 0;          // 0 diamond chain-link, 1 square net
uniform float cell = 0.06;     // mesh opening in metres
uniform float wire = 0.006;    // wire thickness
uniform float metallic = 0.6;
uniform float roughness = 0.45;
uniform float min_alpha = 0.0;

void fragment() {
	vec2 uv = UV;
	vec2 q = kind == 0 ? vec2(uv.x + uv.y, uv.x - uv.y) * 0.70710678 / cell : uv / cell;
	vec2 f = abs(fract(q) - 0.5);
	float d = (0.5 - max(f.x, f.y)) * cell;
	float fw = max(fwidth(q.x), fwidth(q.y)) * cell;
	float a = 1.0 - smoothstep(wire * 0.5 - fw * 0.5, wire * 0.5 + fw * 0.5, d);
	float cov = clamp(2.0 * wire / cell, 0.0, 1.0);
	float far = smoothstep(cell * 0.25, cell * 0.9, fw);
	a = mix(a, cov * 1.6, far);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ALBEDO = color;
	METALLIC = metallic;
	ROUGHNESS = roughness;
	ALPHA = clamp(max(a, min_alpha), 0.0, 1.0);
}
