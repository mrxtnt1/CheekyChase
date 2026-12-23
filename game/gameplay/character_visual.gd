class_name CharacterVisual
extends Node3D
## Loads a character model, applies clothing colours, drives animations and the ragdoll.

signal ragdoll_finished

const ANIM_LIB := "res://assets/animations/anims.glb"
const LOOPING := ["idle", "walk", "jog", "sprint", "fall", "crouch_idle", "crouch_walk", "dance", "idle_talk",
	"sit_idle", "sit_talk", "push", "slide", "fold_arms", "taunt_no", "dazed", "flip_air", "phone", "ouch_hop", "flex", "cheer", "rocket_air"]

const FABRIC := {
	"Top": "cotton_jersey", "TopTrim": "jersey_melange", "Bottom": "denim_fabric", "BottomTrim": "denim_fabric",
	"Shoes": "leather_white", "ShoesTrim": "fabric_leather_02", "Socks": "knitted_fleece", "SocksTrim": "knitted_fleece",
	"Vest": "waffle_pique_cotton", "VestTrim": "waffle_pique_cotton", "Hat": "polar_fleece", "HatTrim": "polar_fleece",
	"Belt": "fabric_leather_02",
}
## (bone, tip bone or "" , radius, length scale)
const RAGDOLL_BONES := [
	["pelvis", "spine_02", 0.13, 1.0],
	["spine_02", "neck_01", 0.14, 1.0],
	["Head", "", 0.11, 1.0],
	["upperarm_l", "lowerarm_l", 0.055, 1.0],
	["lowerarm_l", "hand_l", 0.045, 1.25],
	["upperarm_r", "lowerarm_r", 0.055, 1.0],
	["lowerarm_r", "hand_r", 0.045, 1.25],
	["thigh_l", "calf_l", 0.075, 1.0],
	["calf_l", "foot_l", 0.06, 1.1],
	["thigh_r", "calf_r", 0.075, 1.0],
	["calf_r", "foot_r", 0.06, 1.1],
]

static var _lib: AnimationLibrary
static var _scene_cache := {}
static var _fabric_cache := {}
static var _shader: Shader

var character_id := ""
var model: Node3D
var skeleton: Skeleton3D
var head_scaler: HeadScaler
var mesh: MeshInstance3D
var anim: AnimationPlayer
var simulator: PhysicalBoneSimulator3D
var ragdoll_active := false
var current := ""
var _cloth_mats: Array[ShaderMaterial] = []
var _shoe_mats: Array[ShaderMaterial] = []
var _phys_bones: Array[PhysicalBone3D] = []
var _ragdoll_tween: Tween
var _blink_time := 0.0
## 0..1: how far the seat of the pants is puffed up (a blend shape in the model, see tools/add_swell_shape.py)
var swell_target := 0.0
var _swell := 0.0
var _swell_speed := 0.0
var _swell_shape := -1
var _swell_last_y := 0.0


static func get_library() -> AnimationLibrary:
	if _lib == null:
		_lib = load(ANIM_LIB)
		for n in _lib.get_animation_list():
			var a := _lib.get_animation(n)
			a.loop_mode = Animation.LOOP_LINEAR if String(n) in LOOPING else Animation.LOOP_NONE
	return _lib


func build(id: String, colors: Dictionary, with_ragdoll := true) -> void:
	character_id = id
	if model:
		model.queue_free()
	var path := "res://assets/characters/%s.glb" % id
	if not _scene_cache.has(path):
		_scene_cache[path] = load(path)
	model = (_scene_cache[path] as PackedScene).instantiate()
	model.rotate_y(PI)  # glTF characters face +Z, gameplay forward is -Z
	add_child(model)
	skeleton = model.find_child("Skeleton3D", true, false)
	mesh = model.find_child("Character", true, false)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_swell_shape = mesh.find_blend_shape_by_name("swell")
	_setup_materials(colors)
	anim = AnimationPlayer.new()
	anim.name = "AnimationPlayer"
	model.add_child(anim)
	anim.root_node = NodePath("..")
	anim.add_animation_library("", get_library())
	anim.playback_default_blend_time = 0.15
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	play("idle", 0.0)
	if with_ragdoll:
		_setup_ragdoll()
	head_scaler = HeadScaler.new()
	head_scaler.name = "HeadScaler"
	skeleton.add_child(head_scaler)    # after the ragdoll simulator: modifiers run in child order


# ---------------------------------------------------------------- materials

func _fabric(name: String, kind: String) -> Texture2D:
	var key := name + kind
	if not _fabric_cache.has(key):
		var p := "res://assets/third_party/polyhaven/textures/%s/%s_%s_1k.jpg" % [name, name, kind]
		_fabric_cache[key] = load(p) if ResourceLoader.exists(p) else null
	return _fabric_cache[key]


func _setup_materials(colors: Dictionary) -> void:
	if _shader == null:
		_shader = load("res://shaders/cloth.gdshader")
	var sc := CharacterDB.surface_colors(colors)
	_cloth_mats.clear()
	_shoe_mats.clear()
	_face_surfaces.clear()
	var m := mesh.mesh
	for i in m.get_surface_count():
		var src := m.surface_get_material(i)
		var sname := src.resource_name if src else ""
		if sname.get_slice(".", 0) in FACE_SURFACES:
			_face_surfaces.append(i)
		if sname.begins_with("Cloth_"):
			var key := sname.substr(6).get_slice(".", 0)
			if key in ["Glasses", "Metal"]:
				var sm := StandardMaterial3D.new()
				sm.albedo_color = sc.get(key, Color.GRAY)
				sm.metallic = 0.9 if key == "Metal" else 0.2
				sm.roughness = 0.25 if key == "Metal" else 0.35
				mesh.set_surface_override_material(i, sm)
				continue
			var mat := ShaderMaterial.new()
			mat.shader = _shader
			var trim_key := key + "Trim"
			mat.set_shader_parameter("main_color", sc.get(key, Color.GRAY))
			mat.set_shader_parameter("trim_color", sc.get(trim_key, sc.get(key, Color.GRAY)))
			var fab: String = FABRIC.get(key, "cotton_jersey")
			mat.set_shader_parameter("detail_normal", _fabric(fab, "nor_gl"))
			mat.set_shader_parameter("detail_arm", _fabric(fab, "arm"))
			var scale := 7.0
			if key.begins_with("Bottom"):
				scale = 5.0
			elif key.begins_with("Shoes"):
				scale = 3.0
			mat.set_shader_parameter("detail_scale", scale)
			mat.set_shader_parameter("roughness_base", 0.62 if key.begins_with("Shoes") else 0.88)
			mat.set_meta("slot", key)
			mesh.set_surface_override_material(i, mat)
			_cloth_mats.append(mat)
			if key.begins_with("Shoes"):
				_shoe_mats.append(mat)
		elif sname == "Skin" and src is BaseMaterial3D:
			var s := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
			if s.albedo_texture:
				# realistic skin (v3 cast): the baked skin map + pore normal + roughness map from the
				# model, a rosy nose / cheeks / ears from the vertex colour, soft sheen and a light rim
				s.vertex_color_use_as_albedo = true
				s.vertex_color_is_srgb = true
				s.metallic_specular = 0.42
				s.roughness = 1.0
				if s.normal_enabled:
					s.normal_scale = 0.8
				s.rim_enabled = true
				s.rim = 0.12
				s.rim_tint = 0.7
			else:
				# flat, soft cartoon skin (v2): matte with a gentle rim so silhouettes pop against the set
				s.vertex_color_use_as_albedo = false
				s.roughness = 0.78
				s.metallic_specular = 0.3
				s.rim_enabled = true
				s.rim = 0.25
				s.rim_tint = 0.5
			mesh.set_surface_override_material(i, s)
		elif sname == "Eyes" and src is BaseMaterial3D:
			# real glossy eyeballs (v3)
			var e := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
			e.vertex_color_use_as_albedo = false
			e.roughness = 0.08
			e.metallic_specular = 0.7
			e.clearcoat_enabled = true
			e.clearcoat = 0.6
			mesh.set_surface_override_material(i, e)
		elif (sname.begins_with("Hair") or sname == "Brows") and src is BaseMaterial3D:
			var h := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
			h.vertex_color_use_as_albedo = false
			if h.albedo_texture:
				# textured strands, already tinted to the character's hair colour at build time (v3)
				h.albedo_color = Color.WHITE
				h.roughness = 0.6
				h.metallic_specular = 0.45
				if h.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					h.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					h.alpha_scissor_threshold = 0.4
				h.cull_mode = BaseMaterial3D.CULL_DISABLED
			else:
				var hc: Color = CharacterDB.INFO.get(character_id, {}).get("hair", Color(0.15, 0.12, 0.1))
				h.albedo_color = hc.darkened(0.3) if sname == "Brows" else hc
				h.normal_enabled = false
				h.roughness = 0.82
				h.metallic_specular = 0.25
			mesh.set_surface_override_material(i, h)
		elif sname == "Mouth" and src is BaseMaterial3D:
			var mo := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
			mo.vertex_color_use_as_albedo = false
			mo.roughness = 0.6
			mesh.set_surface_override_material(i, mo)


func set_colors(colors: Dictionary) -> void:
	var sc := CharacterDB.surface_colors(colors)
	for mat in _cloth_mats:
		var key: String = mat.get_meta("slot")
		mat.set_shader_parameter("main_color", sc.get(key, Color.GRAY))
		mat.set_shader_parameter("trim_color", sc.get(key + "Trim", sc.get(key, Color.GRAY)))


func set_fx(amount: float, color := Color(1, 0.78, 0.2), shoes_only := false) -> void:
	for mat in (_shoe_mats if shoes_only else _cloth_mats):
		mat.set_shader_parameter("fx_amount", amount)
		mat.set_shader_parameter("fx_color", color)


func set_blink(active: bool, dt: float) -> void:
	if not mesh:
		return
	if active:
		_blink_time += dt
		mesh.visible = fmod(_blink_time, 0.18) < 0.12
	else:
		_blink_time = 0.0
		mesh.visible = true


# ---------------------------------------------------------------- animation

func play(name: String, blend := 0.15, speed := 1.0, restart := false) -> void:
	if not anim:
		return
	if current == name and not restart:
		anim.speed_scale = speed
		return
	if not anim.has_animation(name):
		push_warning("missing anim " + name)
		return
	current = name
	anim.speed_scale = speed
	if restart and anim.current_animation == name:
		anim.stop()
	anim.play(name, blend)


func set_speed(speed: float) -> void:
	if anim:
		anim.speed_scale = speed


func anim_progress() -> float:
	if not anim or anim.current_animation == "":
		return 1.0
	return anim.current_animation_position / max(0.001, anim.current_animation_length)


func anim_length(name: String) -> float:
	return get_library().get_animation(name).length if get_library().has_animation(name) else 0.5


func bone_global_position(bone: String) -> Vector3:
	if not skeleton:
		return global_position
	var idx := skeleton.find_bone(bone)
	if idx < 0:
		return global_position
	return skeleton.global_transform * skeleton.get_bone_global_pose(idx).origin


# ---------------------------------------------------------------- tag volumes / expressions

const REAR_LAYER := 64          # physics layer 7: rear target zones
const REAR_RADIUS := 0.17
const HAND_RADIUS := 0.06
var hand_hitbox: Area3D
var rear_zone: Area3D
var _face_decal: Decal
var _expr_tween: Tween
static var _face_tex := {}
## Painted eye / mouth surfaces of the v2 cast: hidden while an expression decal draws the face.
const FACE_SURFACES := ["EyeWhite", "Iris", "Pupil", "EyeShine", "Mouth"]
var _face_surfaces: Array[int] = []
var _face_saved := {}
static var _cutout: StandardMaterial3D


func _show_painted_face(show: bool) -> void:
	if mesh == null or _face_surfaces.is_empty():
		return
	if _cutout == null:
		_cutout = StandardMaterial3D.new()
		_cutout.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		_cutout.alpha_scissor_threshold = 0.5
		_cutout.albedo_color = Color(1, 1, 1, 0)
		_cutout.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in _face_surfaces:
		if show:
			if _face_saved.has(i):
				mesh.set_surface_override_material(i, _face_saved[i])
		else:
			if not _face_saved.has(i):
				_face_saved[i] = mesh.get_surface_override_material(i)
			mesh.set_surface_override_material(i, _cutout)
	if show:
		_face_saved.clear()


## Hand hitbox follows the right index fingertip bone; the rear target zone sits behind the pelvis,
## on the clothed seat of the pants. Both are real Area3D nodes so hits are physics shape queries.
func setup_tag_volumes() -> void:
	var tip_bone := "index_04_leaf_r" if skeleton.find_bone("index_04_leaf_r") >= 0 else "index_03_r"
	var ba := BoneAttachment3D.new()
	ba.name = "IndexTip"
	ba.bone_name = tip_bone
	skeleton.add_child(ba)
	hand_hitbox = Area3D.new()
	hand_hitbox.name = "PokeHitbox"
	hand_hitbox.collision_layer = 0
	hand_hitbox.collision_mask = REAR_LAYER
	hand_hitbox.monitoring = false
	hand_hitbox.monitorable = false
	var hs := CollisionShape3D.new()
	var hsph := SphereShape3D.new()
	hsph.radius = HAND_RADIUS
	hs.shape = hsph
	hand_hitbox.add_child(hs)
	ba.add_child(hand_hitbox)
	rear_zone = Area3D.new()
	rear_zone.name = "RearZone"
	rear_zone.collision_layer = REAR_LAYER
	rear_zone.collision_mask = 0
	rear_zone.monitoring = false
	rear_zone.monitorable = true
	var rs := CollisionShape3D.new()
	var rsph := SphereShape3D.new()
	rsph.radius = REAR_RADIUS
	rs.shape = rsph
	rear_zone.add_child(rs)
	add_child(rear_zone)
	rear_zone.top_level = true
	_update_rear_zone()


func _update_rear_zone() -> void:
	if rear_zone and is_inside_tree():
		rear_zone.global_position = rear_zone_center()


## Clothed backside target: behind and slightly below the pelvis bone, opposite the facing direction.
func rear_zone_center() -> Vector3:
	if not is_inside_tree():
		return position
	var back := global_basis.z.normalized()
	return bone_global_position("pelvis") + back * 0.13 + Vector3.DOWN * 0.07


func fingertip() -> Vector3:
	if hand_hitbox:
		return hand_hitbox.global_position
	return bone_global_position("index_03_r")


## Overlapping rear zones (other characters) for the hand hitbox right now.
func hand_overlaps(radius_override := 0.0) -> Array:
	if hand_hitbox == null or not is_inside_tree():
		return []
	var q := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	sph.radius = radius_override if radius_override > 0.0 else HAND_RADIUS
	q.shape = sph
	q.transform = Transform3D(Basis(), fingertip())
	q.collision_mask = REAR_LAYER
	q.collide_with_areas = true
	q.collide_with_bodies = false
	q.exclude = [rear_zone.get_rid()] if rear_zone else []
	var out := []
	for h in get_world_3d().direct_space_state.intersect_shape(q, 8):
		out.append(h.collider)
	return out


## The balloon is on a loose spring: it overshoots when it grows, and wobbles on every step and landing.
func _process(dt: float) -> void:
	if _swell_shape < 0 or (swell_target == 0.0 and _swell == 0.0):
		return
	dt = minf(dt, 0.05)
	var y := bone_global_position("pelvis").y
	var bump := clampf((y - _swell_last_y) / maxf(dt, 0.001), -4.0, 4.0)
	_swell_last_y = y
	_swell_speed += ((swell_target - _swell) * 190.0 - _swell_speed * 9.0 - bump * 2.2 * swell_target) * dt
	_swell += _swell_speed * dt
	if swell_target == 0.0 and absf(_swell) < 0.004 and absf(_swell_speed) < 0.05:
		_swell = 0.0
		_swell_speed = 0.0
	mesh.set_blend_shape_value(_swell_shape, clampf(_swell, 0.0, 1.3))


func _physics_process(_dt: float) -> void:
	_update_rear_zone()
	if _face_decal and _face_decal.visible:
		_place_face_decal()


func set_expression(kind: String, on: bool, duration := 0.0) -> void:
	if skeleton == null:
		return
	if _face_decal == null:
		_face_decal = Decal.new()
		_face_decal.name = "FaceExpression"
		_face_decal.size = Vector3(0.21, 0.26, 0.23)
		_face_decal.upper_fade = 0.0
		_face_decal.lower_fade = 0.15
		_face_decal.normal_fade = 0.35
		_face_decal.cull_mask = 1
		_face_decal.top_level = true
		add_child(_face_decal)
	if not _face_tex.has(kind):
		_face_tex[kind] = load("res://assets/textures/generated/face_%s.png" % kind)
	_face_decal.texture_albedo = _face_tex[kind]
	_face_decal.visible = on
	_show_painted_face(not on)
	if on:
		_place_face_decal()
		if _expr_tween:
			_expr_tween.kill()
		if duration > 0.0:
			_expr_tween = create_tween()
			_expr_tween.tween_interval(duration)
			_expr_tween.tween_callback(func():
				_face_decal.visible = false
				_show_painted_face(true))


func _place_face_decal() -> void:
	var hi := skeleton.find_bone("Head")
	var head_t: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(hi)
	# head bone: +Y runs up the skull; the face is on the character's forward side (-Z of this node)
	var up := head_t.basis.y.normalized()
	var fwd := -global_basis.z.normalized()
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var right := up.cross(-fwd).normalized()
	var hs: float = CharacterDB.INFO.get(character_id, {}).get("head", 1.0)
	if head_scaler:
		hs *= head_scaler.current
	_face_decal.size = Vector3(0.21, 0.26, 0.23) * hs
	var center := head_t.origin + up * 0.085 * hs + fwd * 0.06 * hs
	# Decal projects along its -Y: point -Y backwards into the face, texture +Z = down the face
	_face_decal.global_transform = Transform3D(Basis(right, fwd, -up), center)


# ---------------------------------------------------------------- ragdoll

func _setup_ragdoll() -> void:
	simulator = PhysicalBoneSimulator3D.new()
	simulator.name = "Ragdoll"
	skeleton.add_child(simulator)
	for spec in RAGDOLL_BONES:
		var bi := skeleton.find_bone(spec[0])
		if bi < 0:
			continue
		var rest := skeleton.get_bone_global_rest(bi)
		var tip_local := Vector3(0, 0.2, 0)
		if spec[1] != "":
			var ti := skeleton.find_bone(spec[1])
			if ti >= 0:
				tip_local = rest.affine_inverse() * skeleton.get_bone_global_rest(ti).origin
		tip_local *= float(spec[3])
		var half := tip_local.length() * 0.5
		var pb := PhysicalBone3D.new()
		pb.name = "PB_" + spec[0]
		pb.bone_name = spec[0]
		var body := Transform3D(Basis.looking_at(tip_local.normalized(), Vector3.UP if abs(tip_local.normalized().y) < 0.95 else Vector3.FORWARD), Vector3.ZERO)
		body.origin = body.basis * Vector3(0, 0, -half)
		pb.body_offset = body
		pb.joint_offset = Transform3D(Basis(), Vector3(0, 0, half))
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_CONE if spec[0] != "pelvis" else PhysicalBone3D.JOINT_TYPE_NONE
		if pb.joint_type == PhysicalBone3D.JOINT_TYPE_CONE:
			var limb: bool = spec[0].begins_with("calf") or spec[0].begins_with("lowerarm")
			pb.set("joint_constraints/swing_span", 35.0 if limb else 50.0)
			pb.set("joint_constraints/twist_span", 15.0 if limb else 30.0)
		pb.mass = 8.0 if spec[0] in ["pelvis", "spine_02"] else 3.0
		pb.friction = 0.8
		pb.bounce = 0.05
		pb.linear_damp = 0.15
		pb.angular_damp = 0.8
		pb.collision_layer = 1 << 5
		pb.collision_mask = 1 | (1 << 2)
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = float(spec[2])
		cap.height = max(half * 2.0, cap.radius * 2.0 + 0.01)
		cs.shape = cap
		var ct := Transform3D()
		ct.basis = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
		cs.transform = ct
		pb.add_child(cs)
		simulator.add_child(pb)
		_phys_bones.append(pb)
	simulator.active = false


func start_ragdoll(velocity: Vector3, impulse: Vector3 = Vector3.ZERO) -> void:
	if simulator == null or ragdoll_active:
		return
	ragdoll_active = true
	if _ragdoll_tween:
		_ragdoll_tween.kill()
	simulator.influence = 1.0
	simulator.active = true
	simulator.physical_bones_start_simulation()
	await get_tree().physics_frame
	if not ragdoll_active:
		return
	for pb in _phys_bones:
		pb.linear_velocity = velocity
		var extra := impulse
		if pb.bone_name in ["pelvis", "spine_02"]:
			extra *= 1.4
		pb.apply_central_impulse(extra * pb.mass)
		pb.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-2, 2), randf_range(-4, 4))


## Returns the ragdoll pelvis world position (for snapping the body when getting up).
func ragdoll_pelvis() -> Vector3:
	for pb in _phys_bones:
		if pb.bone_name == "pelvis":
			return pb.global_position
	return global_position


func ragdoll_facing_up() -> bool:
	for pb in _phys_bones:
		if pb.bone_name == "pelvis":
			# pelvis body -Z runs along the spine; its local Y points out of the belly/back
			return pb.global_transform.basis.y.y > 0.0
	return true


func stop_ragdoll(blend := 0.3) -> void:
	if simulator == null or not ragdoll_active:
		return
	ragdoll_active = false
	_ragdoll_tween = create_tween()
	_ragdoll_tween.tween_property(simulator, "influence", 0.0, blend)
	_ragdoll_tween.tween_callback(func():
		simulator.physical_bones_stop_simulation()
		simulator.active = false
		ragdoll_finished.emit())
