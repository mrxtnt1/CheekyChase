class_name Level
extends Node3D
## Builds the playable "Old Campus Rec Club" arena from the Blender-authored GLB
## (blender/scripts/build_arena.py): stylised materials, collision surfaces, signs, sliding doors,
## interior lights, kickable props, lighting/environment and navigation.

signal built

const LEVEL_GLB := "res://assets/level/arena.glb"
const NAV_RES := "res://assets/level/arena_nav.res"

## footstep sound per collision surface
const SURFACE_SOUND := {
	"concrete": "concrete", "tile": "concrete", "court": "concrete", "wood": "wood", "metal": "metal",
	"plastic": "wood", "fabric": "carpet", "grass": "grass", "turf": "grass", "water": "concrete",
}

## sign key: [text, height (m), colour, outline colour]
const SIGNS := {
	"club": ["OLD CAMPUS REC CLUB", 0.46, Color(0.13, 0.45, 0.45), Color(1, 1, 1, 0)],
	"cafeteria": ["CAFETERIA", 0.24, Color(0.2, 0.17, 0.14), Color(1, 1, 1, 0)],
	"lobby": ["WELCOME  -  GROWN-UPS ONLY", 0.2, Color(0.2, 0.17, 0.14), Color(1, 1, 1, 0)],
	"recroom": ["REC ROOM", 0.24, Color(0.2, 0.17, 0.14), Color(1, 1, 1, 0)],
	"storage": ["STORAGE", 0.16, Color(0.2, 0.17, 0.14), Color(1, 1, 1, 0)],
	"lounge": ["LOUNGE", 0.24, Color(0.98, 0.95, 0.88), Color(0.3, 0.15, 0.1, 0.6)],
	"menu": ["TODAY'S SPECIALS\nMystery Lasagne ...... 4.50\nSad Little Salad ..... 3.00\nDecaf (we're sorry) .. 1.20", 0.1, Color(0.98, 0.96, 0.85), Color(0, 0, 0, 0)],
	"rules": ["CLUB NOTICES\n- Ping pong league Tuesday\n- LOST: one dignity\n- No pokes near the buffet", 0.07, Color(0.15, 0.12, 0.1), Color(0, 0, 0, 0)],
	"pingpong": ["PING PONG LEAGUE\nsign up, lose gracefully", 0.08, Color(0.15, 0.12, 0.1), Color(0, 0, 0, 0)],
	"house_rules": ["HOUSE RULES\n1. Grown-ups only\n2. Pokes from behind only\n3. No crying on the courts\n4. Golden Finger = respect", 0.085, Color(0.97, 0.96, 0.9), Color(0, 0, 0, 0)],
	"karaoke": ["KARAOKE THURSDAYS", 0.2, Color(1.0, 0.55, 0.85), Color(0.5, 0.0, 0.3, 0.8)],
	"snacks": ["SNACKS", 0.36, Color(0.85, 0.2, 0.15), Color(1, 1, 1, 0)],
	"amphi": ["SUNSET STRETCH 6PM\nbring your own mat", 0.14, Color(0.97, 0.96, 0.9), Color(0, 0, 0, 0)],
	"court": ["COURT 1", 0.34, Color(0.98, 0.96, 0.9), Color(0.6, 0.25, 0.05, 0.5)],
	"pitch": ["PITCH 2\nno slide tackles. we mean it.", 0.13, Color(0.97, 0.96, 0.9), Color(0, 0, 0, 0)],
}

## kickable props: [radius, mass, bounce]
const PROPS := {
	"basketball": [0.12, 0.6, 0.65],
	"football": [0.11, 0.43, 0.55],
	"beachball": [0.3, 0.12, 0.7],
	"cone": [0.16, 0.5, 0.1],
}

var spawn_points: Array[Transform3D] = []
var pickup_spots: Array[Vector3] = []
var camera_shots := {}
var nav_region: NavigationRegion3D
var world_env: WorldEnvironment
var sun: DirectionalLight3D
var doors: Array = []
var flicker_lights: Array = []
var interior_lights: Array = []
var probes: Array = []
var props: Array[RigidBody3D] = []
var with_navigation := true
var play_bounds := AABB(Vector3(-34.5, -1.0, -30.5), Vector3(69.0, 10.0, 59.0))
var _static_root: Node3D
var _props_root: Node3D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 1337


func build(nav := true) -> void:
	with_navigation = nav
	_setup_environment()
	_static_root = Node3D.new()
	_static_root.name = "Static"
	add_child(_static_root)
	_props_root = Node3D.new()
	_props_root.name = "Props"
	add_child(_props_root)
	var scene: Node3D = (load(LEVEL_GLB) as PackedScene).instantiate()
	_static_root.add_child(scene)
	ArenaMaterials.apply_to(scene)
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var n := String(mi.name)
		var g := mi as GeometryInstance3D
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if n.begins_with("ground") or n.begins_with("backdrop") or n == "glass":
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if n.begins_with("furn") or n == "arcade":
			g.visibility_range_end = 90.0
		if n == "backdrop_trees":
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for sb in scene.find_children("*", "StaticBody3D", true, false):
		var sname := String(sb.name).replace("-colonly", "")
		var surf := sname.trim_prefix("col_")
		if surf == "bounds":
			sb.collision_layer = 4
		else:
			sb.collision_layer = 1 | 16
		sb.collision_mask = 0
		sb.set_meta("surface", SURFACE_SOUND.get(surf, "concrete"))
	var markers: Array[Node3D] = []
	for n in scene.find_children("*", "Node3D", true, false):
		if n.get_class() == "Node3D" and String(n.name).contains("__"):
			markers.append(n)
	for m in markers:
		_handle_marker(m)
	_occluders()
	await get_tree().physics_frame
	await get_tree().physics_frame
	if with_navigation:
		await _setup_navigation()
	for m in markers:
		m.queue_free()
	Settings.apply_graphics(get_viewport(), world_env.environment, sun)
	apply_quality()
	built.emit()


# ---------------------------------------------------------------- environment / lighting

func _setup_environment() -> void:
	world_env = WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.56, 0.86)
	sm.sky_horizon_color = Color(0.86, 0.84, 0.8)
	sm.sky_curve = 0.12
	sm.sky_energy_multiplier = 1.0
	sm.ground_bottom_color = Color(0.34, 0.36, 0.3)
	sm.ground_horizon_color = Color(0.82, 0.8, 0.76)
	sm.sun_angle_max = 18.0
	sm.sun_curve = 0.08
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.ambient_light_sky_contribution = 0.85
	env.ambient_light_color = Color(0.9, 0.86, 0.8)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 5.0
	env.ssao_enabled = true
	env.ssao_radius = 1.0
	env.ssao_intensity = 1.2
	env.ssao_power = 1.3
	env.ssao_detail = 0.5
	env.ssao_light_affect = 0.1
	env.ssil_enabled = false
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_strength = 0.9
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.15
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.86, 0.82, 0.76)
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.2
	env.fog_density = 0.5
	env.fog_depth_begin = 55.0
	env.fog_depth_end = 300.0
	env.fog_depth_curve = 1.4
	env.fog_aerial_perspective = 0.25
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.02
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.1
	world_env.environment = env
	add_child(world_env)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	# golden afternoon sun from the south-west: warm light across the club house facade
	sun.rotation_degrees = Vector3(-38.0, -32.0, 0.0)
	sun.light_color = Color(1.0, 0.88, 0.72)
	sun.light_energy = 2.2
	sun.light_indirect_energy = 1.0
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.0
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 90.0
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.85
	sun.light_angular_distance = 1.2
	if Settings.is_compat():
		# the Compatibility (WebGL 2) renderer has no HDR 3D buffer: the same values blow out the pale pavers
		sun.light_energy = 1.55
		sun.shadow_bias = 0.12
		sun.shadow_normal_bias = 2.0
		env.tonemap_exposure = 0.86
		env.ambient_light_energy = 0.65
		env.adjustment_contrast = 1.12
		env.adjustment_saturation = 1.16
	add_child(sun)


## Per-preset extras on top of Settings.apply_graphics (interior lights, probes, prop counts).
func apply_quality() -> void:
	var preset := str(Settings.get_value("graphics", "preset", "high"))
	var compat := Settings.is_compat()
	for l in interior_lights:
		(l as Light3D).visible = preset != "low"
		(l as OmniLight3D).shadow_enabled = preset == "ultra" and not compat
	# box-projected interior reflection probes cost ~3 ms on a GTX 1050 Ti: ultra only
	if compat or preset != "ultra":
		for p in probes:
			(p as Node).queue_free()
		probes.clear()


# ---------------------------------------------------------------- markers

func _handle_marker(m: Node3D) -> void:
	var parts := String(m.name).split("__")
	var kind := parts[0]
	var args: Array = []
	if parts.size() > 2:
		args = parts.slice(1, parts.size() - 1)
	var t: Transform3D = m.global_transform
	match kind:
		"S":
			spawn_points.append(Transform3D(Basis(Vector3.UP, t.basis.get_euler().y), t.origin))
		"K":
			pickup_spots.append(t.origin)
		"C":
			var fwd := -t.basis.y.normalized()
			var up := -t.basis.z.normalized()
			camera_shots[args[0]] = Transform3D(Basis.looking_at(fwd, up), t.origin)
		"L":
			_light(args[0], t.origin)
		"D":
			_door(args, t)
		"N":
			_sign(args[0], t)
		"R":
			_probe(t)
		"X":
			_prop(args[0], t.origin)


func _num(s: String) -> float:
	return float(s.replace("_", "."))


func _light(kind: String, p: Vector3) -> void:
	var l := OmniLight3D.new()
	l.position = p
	match kind:
		"cool":
			l.light_color = Color(0.86, 0.93, 1.0)
			l.light_energy = 1.0
			l.omni_range = 5.5
		"lounge":
			l.light_color = Color(1.0, 0.78, 0.82)
			l.light_energy = 1.2
			l.omni_range = 7.5
		_:
			l.light_color = Color(1.0, 0.87, 0.7)
			l.light_energy = 1.25
			l.omni_range = 7.5
	l.omni_attenuation = 1.1
	l.light_specular = 0.35
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = 40.0
	l.distance_fade_length = 10.0
	add_child(l)
	interior_lights.append(l)


func _door(args: Array, t: Transform3D) -> void:
	var w := _num(str(args[1])) if args.size() > 1 else 2.0
	var h := _num(str(args[2])) if args.size() > 2 else 2.4
	var d := AutoDoor.new()
	add_child(d)
	d.global_transform = t
	d.setup(w, h)
	doors.append(d)


func _sign(key: String, t: Transform3D) -> void:
	if not SIGNS.has(key):
		return
	var s: Array = SIGNS[key]
	var l := Label3D.new()
	l.text = s[0]
	l.font = UIKit.font("BarlowCondensed-ExtraBold")
	l.font_size = 96
	l.pixel_size = float(s[1]) / 96.0 * 1.25
	l.modulate = s[2]
	l.outline_modulate = s[3]
	l.outline_size = 10 if (s[3] as Color).a > 0.0 else 0
	l.shaded = true
	l.double_sided = false
	l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.line_spacing = -8.0
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if key in ["karaoke", "menu"]:
		l.shaded = false
	l.transform = Transform3D(Basis(Vector3.UP, t.basis.get_euler().y), t.origin)
	l.visibility_range_end = 60.0
	add_child(l)


func _probe(t: Transform3D) -> void:
	var p := ReflectionProbe.new()
	var sz := t.basis.get_scale()
	p.position = t.origin
	p.size = Vector3(absf(sz.x), absf(sz.y), absf(sz.z)) + Vector3(0.4, 0.4, 0.4)
	p.interior = true
	p.box_projection = true
	p.update_mode = ReflectionProbe.UPDATE_ONCE
	p.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	p.ambient_color = Color(0.42, 0.4, 0.37)
	p.ambient_color_energy = 0.8
	p.intensity = 0.7
	p.blend_distance = 0.6
	p.max_distance = 30.0
	add_child(p)
	probes.append(p)


func _prop(kind: String, p: Vector3) -> void:
	if not PROPS.has(kind):
		return
	var spec: Array = PROPS[kind]
	var rb := RigidBody3D.new()
	rb.name = "Prop_" + kind
	rb.mass = spec[1]
	rb.collision_layer = 8
	rb.collision_mask = 1 | 4 | 8
	rb.can_sleep = true
	rb.continuous_cd = kind != "cone"
	var pm := PhysicsMaterial.new()
	pm.bounce = spec[2]
	pm.friction = 0.7
	rb.physics_material_override = pm
	rb.linear_damp = 0.25 if kind != "beachball" else 0.9
	rb.angular_damp = 0.6
	var mi := MeshInstance3D.new()
	var cs := CollisionShape3D.new()
	var r: float = spec[0]
	if kind == "cone":
		var cm := CylinderMesh.new()
		cm.top_radius = 0.025
		cm.bottom_radius = r
		cm.height = 0.46
		cm.radial_segments = 14
		mi.mesh = cm
		mi.position.y = 0.23
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.98, 0.45, 0.1)
		mat.roughness = 0.6
		mi.material_override = mat
		var base := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.36, 0.03, 0.36)
		base.mesh = bm
		base.position.y = 0.015
		base.material_override = mat
		rb.add_child(base)
		var shape := CylinderShape3D.new()
		shape.radius = r
		shape.height = 0.46
		cs.shape = shape
		cs.position.y = 0.23
	else:
		var sm := SphereMesh.new()
		sm.radius = r
		sm.height = r * 2.0
		sm.radial_segments = 20
		sm.rings = 10
		mi.mesh = sm
		mi.material_override = _ball_material(kind)
		var ss := SphereShape3D.new()
		ss.radius = r
		cs.shape = ss
	rb.add_child(mi)
	rb.add_child(cs)
	rb.position = p + Vector3.UP * (0.0 if kind == "cone" else r + 0.02)
	rb.set_meta("radius", r)
	_props_root.add_child(rb)
	props.append(rb)


func _ball_material(kind: String) -> Material:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/arena_surface.gdshader")
	match kind:
		"basketball":
			m.set_shader_parameter("pattern", 4)
			m.set_shader_parameter("color_a", Color(0.92, 0.45, 0.13))
			m.set_shader_parameter("color_b", Color(0.15, 0.08, 0.05))
			m.set_shader_parameter("cell", Vector2(0.25, 0))
			m.set_shader_parameter("roughness", 0.75)
		"football":
			m.set_shader_parameter("pattern", 8)
			m.set_shader_parameter("color_a", Color(0.96, 0.96, 0.95))
			m.set_shader_parameter("color_b", Color(0.1, 0.1, 0.12))
			m.set_shader_parameter("cell", Vector2(0.125, 0.2))
			m.set_shader_parameter("roughness", 0.5)
		_:
			m.set_shader_parameter("pattern", 4)
			m.set_shader_parameter("color_a", Color(0.98, 0.9, 0.3))
			m.set_shader_parameter("color_b", Color(0.2, 0.55, 0.95))
			m.set_shader_parameter("cell", Vector2(0.166, 0))
			m.set_shader_parameter("roughness", 0.35)
	m.set_shader_parameter("bump", 0.0)
	m.set_shader_parameter("ao_amount", 0.0)
	m.set_shader_parameter("macro", 0.0)
	return m


func _occluders() -> void:
	# club house block (both storeys) as a coarse occluder for occlusion culling
	if not ProjectSettings.get_setting("rendering/occlusion_culling/use_occlusion_culling", false):
		return  # web builds are compiled without occlusion culling
	var oi := OccluderInstance3D.new()
	var bo := BoxOccluder3D.new()
	bo.size = Vector3(67.0, 6.6, 10.6)
	oi.occluder = bo
	oi.position = Vector3(0.0, 3.6, -24.0)
	add_child(oi)


# ---------------------------------------------------------------- navigation

func _setup_navigation() -> void:
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Navigation"
	add_child(nav_region)
	var nm: NavigationMesh
	if ResourceLoader.exists(NAV_RES):
		nm = load(NAV_RES)
	else:
		nm = await bake_navmesh()
		if not OS.has_feature("template"):
			ResourceSaver.save(nm, NAV_RES)
			print("[level] navmesh baked and saved: ", nm.get_polygon_count(), " polys")
	nav_region.navigation_mesh = nm


func bake_navmesh() -> NavigationMesh:
	var nm := NavigationMesh.new()
	nm.cell_size = 0.2
	nm.cell_height = 0.1
	nm.agent_height = 1.7
	nm.agent_radius = 0.4
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 42.0
	nm.region_min_size = 4.0
	nm.edge_max_error = 1.3
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 16
	nm.filter_baking_aabb = AABB(Vector3(-34.5, -1.0, -30.5), Vector3(69.0, 9.0, 59.0))
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, self)
	var done := [false]
	NavigationServer3D.bake_from_source_geometry_data_async(nm, src, func(): done[0] = true)
	while not done[0]:
		await get_tree().process_frame
	return nm


# ---------------------------------------------------------------- runtime: kickable props

func _physics_process(_dt: float) -> void:
	if props.is_empty():
		return
	var bodies := get_tree().get_nodes_in_group("player_bodies")
	var now := Time.get_ticks_msec()
	for rb in props:
		var r: float = rb.get_meta("radius", 0.15)
		if now - int(rb.get_meta("kick_ms", 0)) < 300:
			continue
		for b in bodies:
			var pb := b as CharacterBody3D
			if pb == null or not pb.visible:
				continue
			var d := rb.global_position - pb.global_position
			if d.y < -0.4 or d.y > 1.2:
				continue
			var hd := Vector2(d.x, d.z)
			if hd.length() > r + 0.42:
				continue
			var v := Vector2(pb.velocity.x, pb.velocity.z)
			var dir := hd.normalized() if hd.length() > 0.01 else v.normalized()
			var spd := maxf(v.length(), 1.5)
			var imp := Vector3(dir.x, 0.0, dir.y) * spd * rb.mass * 0.75 + Vector3.UP * rb.mass * (1.2 if r < 0.2 else 2.2)
			rb.set_meta("kick_ms", now)
			rb.sleeping = false
			rb.linear_velocity = rb.linear_velocity * 0.3
			rb.apply_central_impulse(imp)
			if spd > 2.0:
				Audio.play_at("boing" if r > 0.2 else "light_hit", rb.global_position, -10.0, randf_range(0.9, 1.15), 0.0, 25.0)
		if rb.global_position.y < -5.0:
			rb.global_position = Vector3(0, 1, 0)
			rb.linear_velocity = Vector3.ZERO
