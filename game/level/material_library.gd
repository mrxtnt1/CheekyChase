class_name MaterialLibrary
extends RefCounted
## Maps the material names authored by blender/scripts/build_environment.py to real PBR materials.

const PH := "res://assets/third_party/polyhaven/textures/"
const GEN := "res://assets/textures/generated/"

## name: [polyhaven id, tiles per metre, tint, roughness_mul, normal_strength, grime, extra]
const ENV := {
	"brick": ["red_brick", 0.42, Color(0.95, 0.9, 0.88), 1.0, 1.2, 1.0],
	"brick_worn": ["worn_brick_wall", 0.42, Color(0.92, 0.9, 0.88), 1.0, 1.2, 1.0],
	"concrete": ["concrete_wall_008", 0.3, Color(0.92, 0.91, 0.88), 1.0, 1.0, 1.0],
	"concrete_precast": ["precast_concrete_wall", 0.3, Color(0.95, 0.94, 0.9), 1.0, 1.0, 1.0],
	"plaster_ext": ["worn_plaster_wall", 0.35, Color(1, 0.97, 0.9), 1.0, 1.0, 1.0],
	"plaster_int": ["painted_plaster_wall", 0.4, Color(0.9, 0.9, 0.84), 1.0, 0.8, 0.7],
	"plaster_lower": ["painted_plaster_wall", 0.4, Color(0.42, 0.6, 0.56), 0.9, 0.8, 0.7],
	"plaster_peel": ["peeling_painted_wall", 0.4, Color(0.88, 0.9, 0.86), 1.0, 1.0, 0.8],
	"ceiling": ["painted_plaster_wall", 0.5, Color(0.86, 0.86, 0.83), 1.0, 0.5, 0.0],
	"floor_lino": ["old_linoleum_flooring_01", 0.45, Color(0.95, 0.92, 0.85), 0.85, 0.7, 0.0],
	"floor_tile": ["worn_tile_floor", 0.5, Color(0.9, 0.9, 0.88), 0.8, 0.8, 0.0],
	"floor_concrete": ["worn_concrete_floor", 0.3, Color(0.9, 0.9, 0.88), 1.0, 0.8, 0.0],
	"roof_gravel": ["tarred_gravel", 0.4, Color(0.8, 0.8, 0.8), 1.0, 1.2, 0.0],
	"asphalt": ["worn_asphalt", 0.2, Color(0.85, 0.85, 0.85), 1.0, 1.0, 0.0],
	"asphalt_court": ["clean_asphalt", 0.25, Color(0.72, 0.78, 0.84), 1.0, 0.8, 0.0],
	"paving": ["concrete_pavement", 0.3, Color(0.92, 0.9, 0.86), 1.0, 1.0, 0.0],
	"cracked_concrete": ["cracked_concrete", 0.22, Color(0.9, 0.89, 0.86), 1.0, 1.0, 0.0],
	"dirty_concrete": ["dirty_concrete", 0.25, Color(0.9, 0.88, 0.84), 1.0, 1.0, 0.0],
	"grass": ["leafy_grass", 0.35, Color(0.86, 0.9, 0.72), 1.0, 1.0, 0.0],
	"grass_dry": ["withered_grass", 0.3, Color(0.55, 0.56, 0.46), 1.0, 1.0, 0.0],
	"dirt": ["park_dirt", 0.35, Color(0.9, 0.88, 0.85), 1.0, 1.0, 0.0],
	"sand": ["playground_sand", 0.4, Color(0.95, 0.93, 0.88), 1.0, 1.0, 0.0],
	"corrugated": ["rusty_corrugated_iron", 0.25, Color(0.95, 0.92, 0.9), 1.0, 1.2, 0.8],
	"corrugated_2": ["corrugated_iron_02", 0.25, Color(0.85, 0.88, 0.9), 1.0, 1.2, 0.8],
	"metal_painted": ["rusty_painted_metal", 0.8, Color(0.62, 0.72, 0.74), 1.0, 1.0, 0.3],
	"metal_green": ["green_metal_rust", 0.7, Color(0.9, 0.95, 0.9), 1.0, 1.0, 0.3],
	"metal_plate": ["metal_plate", 0.6, Color(0.8, 0.8, 0.8), 1.0, 1.0, 0.3],
	"shutter": ["painted_metal_shutter", 0.45, Color(0.85, 0.88, 0.85), 1.0, 1.0, 0.8],
	"wood_painted": ["wood_peeling_paint_weathered", 0.5, Color(0.95, 0.95, 0.92), 1.0, 1.0, 0.6],
	"planks": ["distressed_painted_planks", 0.5, Color(0.9, 0.88, 0.85), 1.0, 1.0, 0.0],
	"rubber": ["rubber_tiles", 0.6, Color(0.75, 0.55, 0.5), 1.0, 0.8, 0.0],
	"trim": ["brushed_concrete", 0.6, Color(0.92, 0.92, 0.9), 1.0, 0.7, 0.0],
	"tile_wall": ["dirty_tiles", 0.8, Color(0.95, 0.97, 0.95), 0.8, 0.8, 0.6],
	"frame_wood": ["wood_peeling_paint_weathered", 1.0, Color(0.6, 0.45, 0.35), 1.0, 0.8, 0.0],
	"locker": ["painted_metal_shutter", 1.0, Color(0.42, 0.58, 0.68), 0.8, 0.6, 0.6],
}

static var _cache := {}
static var _shader: Shader
static var _noise: Texture2D


static func tex(id: String, kind: String) -> Texture2D:
	for res in ["2k", "1k"]:
		var p := "%s%s/%s_%s_%s.jpg" % [PH, id, id, kind, res]
		if ResourceLoader.exists(p):
			return load(p)
	return null


static func get_material(name: String) -> Material:
	var key := name.get_slice(".", 0)
	if _cache.has(key):
		return _cache[key]
	var m := _make(key)
	_cache[key] = m
	return m


static func _make(name: String) -> Material:
	if ENV.has(name):
		if _shader == null:
			_shader = load("res://shaders/env_surface.gdshader")
			_noise = load(GEN + "macro_noise.png")
		var e: Array = ENV[name]
		var m := ShaderMaterial.new()
		m.shader = _shader
		m.set_shader_parameter("tex_albedo", tex(e[0], "diff"))
		m.set_shader_parameter("tex_normal", tex(e[0], "nor_gl"))
		m.set_shader_parameter("tex_arm", tex(e[0], "arm"))
		m.set_shader_parameter("macro_noise", _noise)
		m.set_shader_parameter("uv_scale", e[1])
		m.set_shader_parameter("tint", e[2])
		m.set_shader_parameter("roughness_mul", e[3])
		m.set_shader_parameter("normal_strength", e[4])
		m.set_shader_parameter("grime_strength", e[5])
		m.set_shader_parameter("use_vertex_grime", e[5] > 0.0)
		m.set_shader_parameter("metallic_mul", 1.0 if name.begins_with("metal") or name in ["corrugated", "corrugated_2", "shutter"] else 0.0)
		return m
	var s := StandardMaterial3D.new()
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	match name:
		"glass":
			s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			s.albedo_color = Color(0.32, 0.38, 0.4, 0.42)
			s.metallic = 0.6
			s.roughness = 0.08
			s.metallic_specular = 0.9
			s.cull_mode = BaseMaterial3D.CULL_DISABLED
			s.albedo_texture = tex("dirty_tiles", "arm")
			s.uv1_scale = Vector3(0.6, 0.6, 1)
		"chainlink":
			s.albedo_texture = load(GEN + "chainlink.png")
			s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			s.alpha_scissor_threshold = 0.35
			s.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
			s.metallic = 0.7
			s.roughness = 0.45
			s.cull_mode = BaseMaterial3D.CULL_DISABLED
			s.uv1_scale = Vector3(1.0, 1.0, 1)
		"net":
			s.albedo_texture = load(GEN + "net.png")
			s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			s.alpha_scissor_threshold = 0.4
			s.cull_mode = BaseMaterial3D.CULL_DISABLED
			s.roughness = 0.9
		"court_lines":
			s.albedo_texture = load(GEN + "court_lines.png")
			s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			s.roughness = 0.75
			s.render_priority = 1
			s.shadow_to_opacity = false
		"backboard":
			s.albedo_color = Color(0.88, 0.88, 0.85)
			s.roughness = 0.45
			s.normal_enabled = true
			s.normal_texture = tex("rusty_painted_metal", "nor_gl")
			s.normal_scale = 0.4
		"frame":
			s.albedo_color = Color(0.78, 0.79, 0.76)
			s.roughness = 0.55
			s.metallic = 0.3
			s.normal_enabled = true
			s.normal_texture = tex("rusty_painted_metal", "nor_gl")
			s.normal_scale = 0.3
			s.uv1_scale = Vector3(2, 2, 1)
		"hoop_orange":
			s.albedo_color = Color(0.78, 0.28, 0.08)
			s.metallic = 0.6
			s.roughness = 0.4
		"metal_dark":
			s.albedo_color = Color(0.12, 0.12, 0.12)
			s.metallic = 0.8
			s.roughness = 0.5
		"rail_yellow":
			s.albedo_color = Color(0.8, 0.6, 0.1)
			s.roughness = 0.5
		"chalk_green":
			s.albedo_color = Color(0.12, 0.2, 0.16)
			s.roughness = 0.9
		_:
			s.albedo_color = Color(1, 0, 1)
			push_warning("MaterialLibrary: unknown material " + name)
	return s


## Replace imported placeholder materials on every MeshInstance under root.
static func apply_to(root: Node) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		if mesh == null:
			continue
		for i in mesh.get_surface_count():
			var src := mesh.surface_get_material(i)
			if src == null:
				continue
			mi.set_surface_override_material(i, get_material(src.resource_name))
