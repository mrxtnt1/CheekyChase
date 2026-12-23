extends Node
## Lightweight one-shot particle effects (CPU particles: cheap, deterministic, work on all presets).

var _mats := {}
var _quad: QuadMesh
var _star: QuadMesh
var _ring_keep: Material        # the last ring's material: while one exists, its shader need not be built again
var enabled := true


func _ready() -> void:
	_quad = QuadMesh.new()
	_quad.size = Vector2(0.4, 0.4)
	_star = QuadMesh.new()
	_star.size = Vector2(0.18, 0.18)
	if DisplayServer.get_name() == "headless":
		enabled = false


func _mat(kind: String, color: Color) -> StandardMaterial3D:
	var key := kind + color.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if kind != "dust" else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	m.albedo_texture = _soft_tex() if kind != "star" else _star_tex()
	m.disable_receive_shadows = true
	if kind == "star" or kind == "spark":
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mats[key] = m
	return m


var _soft: Texture2D
var _star_t: Texture2D


func _soft_tex() -> Texture2D:
	if _soft == null:
		var g := GradientTexture2D.new()
		g.fill = GradientTexture2D.FILL_RADIAL
		g.fill_from = Vector2(0.5, 0.5)
		g.fill_to = Vector2(0.5, 0.0)
		var gr := Gradient.new()
		gr.set_color(0, Color(1, 1, 1, 1))
		gr.set_color(1, Color(1, 1, 1, 0))
		gr.add_point(0.5, Color(1, 1, 1, 0.55))
		g.gradient = gr
		g.width = 64
		g.height = 64
		_soft = g
	return _soft


func _star_tex() -> Texture2D:
	if _star_t == null:
		var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 64:
				var dx := absf(x - 31.5) / 31.5
				var dy := absf(y - 31.5) / 31.5
				var v := clampf(1.0 - (sqrt(dx) + sqrt(dy)), 0.0, 1.0)
				v = maxf(v * 1.6, clampf(1.0 - Vector2(dx, dy).length() * 2.5, 0.0, 1.0))
				img.set_pixel(x, y, Color(1, 1, 1, clampf(v, 0.0, 1.0)))
		_star_t = ImageTexture.create_from_image(img)
	return _star_t


func _burst(parent: Node, pos: Vector3, kind: String, color: Color, amount: int, life: float, vel: Vector2,
		spread: float, gravity: Vector3, scale_range: Vector2, mesh: Mesh = null) -> void:
	if not enabled or parent == null or not parent.is_inside_tree():
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = maxi(1, int(amount * _density()))
	p.lifetime = life
	p.mesh = mesh if mesh else _quad
	p.material_override = _mat(kind, color)
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = vel.x
	p.initial_velocity_max = vel.y
	p.gravity = gravity
	p.damping_min = 1.5
	p.damping_max = 3.0
	p.scale_amount_min = scale_range.x
	p.scale_amount_max = scale_range.y
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(0.25, 1.0))
	curve.add_point(Vector2(1, 0.0))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0.9))
	ramp.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = ramp
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.2
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(life + 0.2, false).timeout.connect(p.queue_free)


func _density() -> float:
	return 0.5 if Settings.data.graphics.preset == "low" else 1.0


func dust(parent: Node, pos: Vector3, strength := 1.0) -> void:
	_burst(parent, pos + Vector3.UP * 0.1, "dust", Color(0.62, 0.57, 0.5, 0.55), int(8 * strength), 0.7,
		Vector2(0.6, 1.8 * strength), 70.0, Vector3(0, 0.6, 0), Vector2(0.6, 1.4 * strength))


func impact(parent: Node, pos: Vector3, color := Color(1.0, 0.85, 0.3)) -> void:
	_burst(parent, pos, "star", color, 14, 0.55, Vector2(3.0, 6.0), 180.0, Vector3(0, -6, 0), Vector2(0.8, 1.6), _star)
	_burst(parent, pos, "dust", Color(1, 1, 1, 0.6), 6, 0.35, Vector2(0.5, 1.5), 180.0, Vector3.ZERO, Vector2(1.2, 2.0))


func sparkle(parent: Node, pos: Vector3, color: Color) -> void:
	_burst(parent, pos, "star", color, 2, 0.6, Vector2(0.3, 1.0), 60.0, Vector3(0, 1.0, 0), Vector2(0.5, 1.0), _star)


func speed_puff(parent: Node, pos: Vector3, color: Color) -> void:
	_burst(parent, pos, "spark", color, 2, 0.35, Vector2(0.2, 0.6), 40.0, Vector3(0, 1.5, 0), Vector2(0.4, 0.8))


func pickup(parent: Node, pos: Vector3, color: Color) -> void:
	_burst(parent, pos, "star", color, 20, 0.7, Vector2(2.0, 4.5), 180.0, Vector3(0, -3, 0), Vector2(0.8, 1.4), _star)


func confetti(parent: Node, pos: Vector3) -> void:
	for c in [Color(1, 0.3, 0.3), Color(0.3, 0.7, 1), Color(1, 0.85, 0.2), Color(0.4, 1, 0.5)]:
		_burst(parent, pos, "star", c, 12, 2.2, Vector2(4.0, 8.0), 40.0, Vector3(0, -4, 0), Vector2(0.6, 1.2), _star)


func frost_burst(parent: Node, pos: Vector3, radius: float) -> void:
	_burst(parent, pos, "star", Color(0.7, 0.92, 1.0), 40, 0.9, Vector2(radius * 0.6, radius * 1.1), 90.0, Vector3(0, -2, 0), Vector2(0.8, 1.6), _star)
	_burst(parent, pos, "dust", Color(0.85, 0.95, 1.0, 0.5), 16, 0.8, Vector2(1.0, 3.0), 180.0, Vector3.ZERO, Vector2(1.5, 2.5))
	shockwave(parent, pos - Vector3.UP * 0.45, Color(0.6, 0.9, 1.0), radius, 0.45)


## Expanding ground ring (golden finger impact, ice burst).
func shockwave(parent: Node, pos: Vector3, color: Color, radius: float, time := 0.5) -> void:
	if not enabled or parent == null or not parent.is_inside_tree():
		return
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.86
	tm.outer_radius = 1.0
	tm.rings = 48
	tm.ring_segments = 4
	mi.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = color
	mi.material_override = m
	_ring_keep = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3(0.2, 0.05, 0.2)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(radius, 0.05, radius), time).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(m, "albedo_color:a", 0.0, time).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


## Big golden impact for the Golden Finger.
func golden_impact(parent: Node, pos: Vector3) -> void:
	var gold := Color(1.0, 0.8, 0.2)
	_burst(parent, pos, "star", gold, 46, 1.1, Vector2(4.0, 9.0), 180.0, Vector3(0, -5, 0), Vector2(1.0, 2.2), _star)
	_burst(parent, pos, "star", Color(1, 1, 0.85), 18, 0.6, Vector2(1.0, 3.0), 180.0, Vector3.ZERO, Vector2(1.6, 2.6), _star)
	_burst(parent, pos, "dust", Color(1, 0.95, 0.8, 0.6), 12, 0.6, Vector2(1.0, 3.0), 180.0, Vector3.ZERO, Vector2(1.8, 3.0))


## Golden Finger "lick" scene: a few glistening spit droplets flicked off the fingertip.
func spit(parent: Node, pos: Vector3) -> void:
	_burst(parent, pos, "spark", Color(0.75, 0.92, 1.0, 0.85), 6, 0.45, Vector2(0.6, 1.6), 70.0, Vector3(0, -7, 0), Vector2(0.2, 0.4), _star)


## Golden Finger "finger gun" scene: the launched victim's smoky, sparkly rocket trail.
func rocket_trail(parent: Node, pos: Vector3) -> void:
	_burst(parent, pos, "dust", Color(0.95, 0.9, 0.8, 0.6), 3, 0.7, Vector2(0.2, 0.8), 40.0, Vector3(0, -0.5, 0), Vector2(0.8, 1.5))
	_burst(parent, pos, "star", Color(1.0, 0.7, 0.25), 2, 0.4, Vector2(0.5, 1.6), 50.0, Vector3(0, -4, 0), Vector2(0.4, 0.8), _star)
