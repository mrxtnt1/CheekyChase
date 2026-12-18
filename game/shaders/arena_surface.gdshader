shader_type spatial;
// Stylised, texture-free surface shader for the arena (brick, tiles, planks, pavers, grass...).
// Patterns are computed from metre-scale UVs authored in Blender. Vertex colour: R = baked AO,
// G = grime, B = interior flag (less sky ambient indoors).
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/arena_common.gdshaderinc"

uniform vec3 color_a : source_color = vec3(0.8);
uniform vec3 color_b : source_color = vec3(0.55);
// 0 plain, 1 brick, 2 tiles, 3 planks, 4 ribs, 5 grass, 6 speckle, 7 turf, 8 checker, 9 radial pavers, 10 stucco
uniform int pattern = 0;
uniform vec2 cell = vec2(0.4, 0.15);
uniform float joint = 0.012;
uniform float variation = 0.08;
uniform float macro = 0.07;
uniform float roughness : hint_range(0.0, 1.0) = 0.85;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.5;
uniform float bump = 1.0;
uniform float grime = 0.6;
uniform vec3 grime_color : source_color = vec3(0.34, 0.29, 0.23);
uniform float ao_amount = 1.0;
uniform float interior_ambient = 0.55;
uniform vec2 radial_center = vec2(0.0, -2.5);
uniform float emission_energy = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// distance-to-joint -> joint mask (1 = joint), anti-aliased by the pixel footprint
float jmask(float d, float fw) {
	return 1.0 - smoothstep(joint * 0.5 - fw, joint * 0.5 + fw, d);
}

void fragment() {
	vec2 uv = UV;
	float fw = max(max(fwidth(uv.x), fwidth(uv.y)), 1e-5);
	vec3 alb = color_a;
	float hgt = 0.0;
	float jm = 0.0;
	float id = 0.5;
	float rough = roughness;
	if (pattern == 1 || pattern == 2 || pattern == 8) {
		float row = floor(uv.y / cell.y);
		float off = pattern == 1 ? mod(row, 2.0) * 0.5 : 0.0;
		float colm = floor(uv.x / cell.x + off);
		vec2 f = vec2(fract(uv.x / cell.x + off) * cell.x, fract(uv.y / cell.y) * cell.y);
		float d = min(min(f.x, cell.x - f.x), min(f.y, cell.y - f.y));
		id = h21(vec2(colm, row) + 0.37);
		if (pattern == 8) {
			float par = mod(colm + row, 2.0);
			alb = mix(color_a, color_b, par);
			jm = jmask(d, fw) * 0.6;
			alb = mix(alb, alb * 0.75, jm);
		} else {
			alb = color_a * (1.0 + (id - 0.5) * 2.0 * variation);
			jm = jmask(d, fw);
			alb = mix(alb, color_b, jm);
		}
		hgt = (1.0 - jm) * 0.004;
	} else if (pattern == 3) {
		float row = floor(uv.y / cell.y);
		float off = h21(vec2(row, 3.1));
		float colm = floor(uv.x / cell.x + off);
		vec2 f = vec2(fract(uv.x / cell.x + off) * cell.x, fract(uv.y / cell.y) * cell.y);
		id = h21(vec2(colm, row) + 1.7);
		float grain = vnoise(vec2(uv.x * 3.0, uv.y * 60.0 + id * 13.0));
		alb = color_a * (1.0 + (id - 0.5) * 2.0 * variation) * (0.92 + grain * 0.16);
		float d = min(f.y, cell.y - f.y);
		float de = min(f.x, cell.x - f.x);
		jm = max(jmask(d, fw), jmask(de, fw) * 0.7);
		alb = mix(alb, color_b, jm);
		hgt = (1.0 - jm) * 0.003 + grain * 0.0004;
	} else if (pattern == 4) {
		float per = cell.x > 0.0 ? cell.x : cell.y;
		float t = cell.x > 0.0 ? uv.x : uv.y;
		float s = 0.5 + 0.5 * cos(t / per * 6.2831853);
		alb = mix(color_b, color_a, smoothstep(0.0, 1.0, s));
		hgt = s * per * 0.06;
	} else if (pattern == 5 || pattern == 7) {
		vec2 gp = wpos.xz;
		float n1 = fbm(gp * 0.35);
		float n2 = vnoise(gp * 6.0);
		float n3 = vnoise(gp * 23.0);
		alb = mix(color_b, color_a, smoothstep(0.25, 0.75, n1));
		alb *= 0.9 + n2 * 0.12 + n3 * 0.1;
		if (pattern == 7) {
			float stripe = mod(floor(wpos.x / cell.x), 2.0);
			alb *= 1.0 + (stripe - 0.5) * 2.0 * variation;
		}
		hgt = n3 * 0.004;
		rough = 0.95;
	} else if (pattern == 6) {
		vec2 g = uv / cell.x;
		float hsh = h21(floor(g));
		float dot_m = step(1.0 - cell.y, hsh);
		vec2 fc = fract(g) - 0.5;
		float r = length(fc);
		float spk = dot_m * (1.0 - smoothstep(0.25, 0.25 + fw / cell.x * 1.5, r));
		float n1 = fbm(uv * 1.3);
		alb = color_a * (0.9 + n1 * 0.2);
		alb = mix(alb, color_b, spk);
		hgt = vnoise(uv * 18.0) * 0.0015;
	} else if (pattern == 9) {
		vec2 p = vec2(wpos.x, wpos.z) - radial_center;
		float r = length(p);
		float ring = floor(r / cell.y);
		float circ = 6.2831853 * max(r, 0.5);
		float nseg = max(6.0, floor(circ / cell.x));
		float a = (atan(p.y, p.x) / 6.2831853 + 0.5) * nseg + h21(vec2(ring, 1.0)) * 3.0;
		float seg = floor(a);
		float dr = min(fract(r / cell.y), 1.0 - fract(r / cell.y)) * cell.y;
		float da = min(fract(a), 1.0 - fract(a)) * circ / nseg;
		id = h21(vec2(seg, ring));
		alb = color_a * (1.0 + (id - 0.5) * 2.0 * variation);
		float fwr = max(fwidth(r), 1e-5);
		jm = max(1.0 - smoothstep(joint * 0.5 - fwr, joint * 0.5 + fwr, dr), 1.0 - smoothstep(joint * 0.5 - fwr, joint * 0.5 + fwr, da));
		alb = mix(alb, color_b, jm);
		hgt = (1.0 - jm) * 0.004;
	} else {
		// plain / stucco
		float n = vnoise(uv * 9.0) * 0.6 + vnoise(uv * 31.0) * 0.4;
		alb = color_a * (1.0 + (n - 0.5) * variation);
		hgt = n * (pattern == 10 ? 0.0012 : 0.0003);
	}
	// world-scale macro variation
	vec2 mp = abs(wnrm.y) > 0.6 ? wpos.xz : (abs(wnrm.x) > abs(wnrm.z) ? wpos.zy : wpos.xy);
	float mn = fbm(mp * 0.11);
	alb *= 1.0 + (mn - 0.5) * 2.0 * macro;
	// grime (vertex G) broken up by noise
	float g = COLOR.g * grime * smoothstep(0.2, 0.8, fbm(mp * 0.9) * 0.8 + 0.35);
	alb = mix(alb, alb * grime_color * 1.9, clamp(g, 0.0, 1.0));
	float ao = mix(1.0, COLOR.r, ao_amount);
	ALBEDO = alb * mix(1.0, ao, 0.3);
	AO = ao * mix(1.0, interior_ambient, COLOR.b);
	AO_LIGHT_AFFECT = mix(0.25, 0.05, COLOR.b);
	ROUGHNESS = clamp(rough + g * 0.05 + jm * 0.05, 0.03, 1.0);
	METALLIC = metallic;
	SPECULAR = specular_amount;
	float bf = clamp(1.0 - fw * 25.0, 0.0, 1.0) * bump;
	if (bf > 0.001) {
		NORMAL = bump_normal(NORMAL, VERTEX, hgt, bf);
	}
	EMISSION = alb * emission_energy;
}
