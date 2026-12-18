class_name PickupVisual
extends Node3D
## A real 3D power-up on the arena floor: the item model floating and spinning above a soft ground
## shadow, with a coloured halo, ground ring and light. Pops in when it (re)spawns and does a
## spin-and-shrink "collected" animation. Models come from assets/items/items.glb (build_items.py).

const ITEMS_GLB := "res://assets/items/items.glb"
const ICON_DIR := "res://assets/items/icons/"
const DISPLAY_SIZE := 0.62           # largest dimension of the floating model, metres
const HOVER := 0.85

static var _items_root: Node3D
static var _norm_cache := {}
static var _shadow_tex: Texture2D
static var _halo_tex: Texture2D

var kind := ""
var collected := false
var _body: Node3D
var _model: Node3D
var _halo: MeshInstance3D
var _ring: MeshInstance3D
var _light: OmniLight3D
var _t := randf() * 10.0


## A fresh copy of one item model (root node of items.glb), at the origin.
static func item_model(item: String) -> Node3D:
	if _items_root == null:
		var ps: PackedScene = load(ITEMS_GLB) if ResourceLoader.exists(ITEMS_GLB) else null
		if ps == null:
			return null
		_items_root = ps.instantiate()
	var src: Node3D = _items_root.find_child(item, false, false)
	if src == null:
		return null
	var m: Node3D = src.duplicate()
	m.position = Vector3.ZERO
	return m


static func icon(item: String) -> Texture2D:
	var p := ICON_DIR + item + ".png"
	return load(p) if ResourceLoader.exists(p) else null


static func _aabb_of(n: Node3D) -> AABB:
	var first := true
	var box := AABB()
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var xf := Transform3D()
		var cur: Node = mi
		while cur != n and cur != null:
			xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		xf = n.transform * xf
		var b: AABB = xf * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


static func _soft_shadow() -> Texture2D:
	if _shadow_tex == null:
		var g := GradientTexture2D.new()
		g.fill = GradientTexture2D.FILL_RADIAL
		g.fill_from = Vector2(0.5, 0.5)
		g.fill_to = Vector2(0.5, 0.0)
		var gr := Gradient.new()
		gr.set_color(0, Color(0, 0, 0, 0.55))
		gr.set_color(1, Color(0, 0, 0, 0))
		g.gradient = gr
		g.width = 64
		g.height = 64
		_shadow_tex = g
	return _shadow_tex


static func _soft_halo() -> Texture2D:
	if _halo_tex == null:
		var g := GradientTexture2D.new()
		g.fill = GradientTexture2D.FILL_RADIAL
		g.fill_from = Vector2(0.5, 0.5)
		g.fill_to = Vector2(0.5, 0.0)
		var gr := Gradient.new()
		gr.set_color(0, Color(1, 1, 1, 0.8))
		gr.add_point(0.35, Color(1, 1, 1, 0.3))
		gr.set_color(gr.get_point_count() - 1, Color(1, 1, 1, 0))
		g.gradient = gr
		g.width = 64
		g.height = 64
		_halo_tex = g
	return _halo_tex


func setup(p_kind: String, color: Color, fresh := true) -> void:
	kind = p_kind
	name = "Pickup_" + kind
	_body = Node3D.new()
	add_child(_body)
	_body.position.y = HOVER
	_model = PickupVisual.item_model(kind)
	if _model:
		var box := _aabb_of(_model)
		var s := DISPLAY_SIZE / maxf(0.05, maxf(box.size.x, maxf(box.size.y, box.size.z)))
		var holder := Node3D.new()
		holder.scale = Vector3.ONE * s
		holder.position = -box.get_center() * s
		holder.add_child(_model)
		_body.add_child(holder)
		for mi in _model.find_children("*", "MeshInstance3D", true, false):
			(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# halo behind the item (additive billboard)
	_halo = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.25, 1.25)
	_halo.mesh = q
	var hm := StandardMaterial3D.new()
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	hm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	hm.albedo_texture = _soft_halo()
	hm.albedo_color = Color(color.r, color.g, color.b, 0.45)
	hm.no_depth_test = false
	_halo.material_override = hm
	_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_halo.position.y = HOVER
	add_child(_halo)
	# soft contact shadow on the ground (works in every renderer, unlike decals)
	var sh := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.95, 0.95)
	sh.mesh = pm
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_texture = _soft_shadow()
	sm.albedo_color = Color(1, 1, 1, 0.8)
	sh.material_override = sm
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sh.position.y = 0.02
	add_child(sh)
	# glowing ground ring
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.44
	tm.outer_radius = 0.5
	tm.rings = 40
	tm.ring_segments = 4
	_ring.mesh = tm
	_ring.scale = Vector3(1, 0.12, 1)
	_ring.position.y = 0.03
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(color.r, color.g, color.b, 0.75)
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_ring.material_override = rmat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	if Settings.data.graphics.preset != "low":
		_light = OmniLight3D.new()
		_light.light_color = color
		_light.light_energy = 0.7
		_light.omni_range = 2.4
		_light.position.y = HOVER
		_light.shadow_enabled = false
		_light.distance_fade_enabled = true
		_light.distance_fade_begin = 30.0
		_light.distance_fade_length = 8.0
		add_child(_light)
	if fresh:
		# respawn: pop out of the ground with a little sparkle
		scale = Vector3.ONE * 0.01
		var tw := create_tween()
		tw.tween_property(self, "scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if is_inside_tree():
			Vfx.sparkle(get_parent(), global_position + Vector3.UP * HOVER, color)


## Collected: quick spin-up and shrink toward the collector, then free.
func collect() -> void:
	if collected:
		return
	collected = true
	if _light:
		_light.light_energy = 2.5
	if is_inside_tree():
		Vfx.pickup(get_parent(), global_position + Vector3.UP * HOVER, _ring.material_override.albedo_color)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_body, "position:y", HOVER + 0.9, 0.3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(_body, "scale", Vector3.ONE * 1.4, 0.12)
	tw.tween_property(_ring, "scale", Vector3(2.2, 0.12, 2.2), 0.3)
	tw.tween_property(_ring.material_override, "albedo_color:a", 0.0, 0.3)
	tw.tween_property(_halo.material_override, "albedo_color:a", 0.0, 0.3)
	tw.chain().tween_property(_body, "scale", Vector3.ONE * 0.01, 0.14).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(queue_free)


func _process(dt: float) -> void:
	_t += dt
	if not collected:
		_body.position.y = HOVER + sin(_t * 2.4) * 0.09
		_halo.position.y = _body.position.y
		var pulse := 1.0 + 0.08 * sin(_t * 4.0)
		_halo.scale = Vector3(pulse, pulse, pulse)
	_body.rotation.y += dt * (1.6 if not collected else 14.0)
