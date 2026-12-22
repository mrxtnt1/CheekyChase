extends Node
# Photo studio for the opening screen, menu and web loader: renders the game's own characters as
# transparent side-on cutouts (one shared scale and ground line) and staged photos in the arena.
#   godot --path game res://tests/promo_shots.tscn -- survey <out_dir>
#   godot --path game res://tests/promo_shots.tscn -- cutouts <out_dir>
#   godot --path game res://tests/promo_shots.tscn -- photos <out_dir>
# tools/make_ui_art.py turns the raw PNGs into game/assets/ui/*.webp.

const PX := 1200                 # cutout frame, FRAME_M metres on a side
const FRAME_M := 2.8
const GROUND_M := 0.3            # ground line above the frame's bottom edge

# name: [character, animation, time (s), yaw (deg, 0 = facing right, negative = towards camera)]
const CUTOUTS := {
	"jojo_poke": ["jojo", "poke", 0.30, -16], "gwen_poke": ["gwen", "poke", 0.30, -16], "rico_poke": ["rico", "poke", 0.30, -16],
	"dana_poke": ["dana", "poke", 0.30, -16], "lou_poke": ["lou", "poke", 0.30, -16],
	"jojo_hop": ["jojo", "surprised_jump", 0.24, -24], "gwen_hop": ["gwen", "surprised_jump", 0.24, -24], "rico_hop": ["rico", "surprised_jump", 0.24, -24],
	"dana_hop": ["dana", "surprised_jump", 0.24, -24], "lou_hop": ["lou", "surprised_jump", 0.24, -24], "benny_hop": ["benny", "surprised_jump", 0.24, -24],
	"benny_phone": ["benny", "phone", 0.7, -24], "rico_run": ["rico", "sprint", 0.48, -20], "jojo_jog": ["jojo", "jog", 0.1, -24],
	"dana_flex": ["dana", "flex", 0.66, -42], "lou_arms": ["lou", "fold_arms", 1.0, -36], "gwen_talk": ["gwen", "idle_talk", 1.2, -34],
}

# name: [arena camera, metres ahead of it, metres right, camera distance, camera height, look height, cast]
# cast: [character, animation, time, metres right, metres away, yaw relative to the camera (0 = facing right)]
const PHOTOS := {
	"online": ["fountain", 5.5, 4.6, 5.2, 1.5, 1.35, [["lou", "sprint", 0.48, 1.0, 0.0, -8], ["dana", "sprint", 0.2, -0.7, 0.3, -8], ["gwen", "jog", 0.3, -2.0, 1.4, -8]]],
	"create": ["lounge", 7.0, 0.8, 4.4, 1.5, 1.2, [["gwen", "idle_talk", 1.2, -0.75, 0.0, -25], ["rico", "fold_arms", 1.0, 0.45, 0.4, 200], ["jojo", "cheer", 1.0, 1.3, 0.9, 215]]],
	"join": ["menu", 6.0, 3.0, 5.0, 1.3, 1.7, [["lou", "idle_talk", 1.0, 0.75, 0.0, 200], ["dana", "walk", 0.3, -0.7, 0.2, -15]]],
	"training": ["court", 13.0, 0.5, 4.6, 1.6, 1.0, [["jojo", "poke", 0.30, -0.62, 0.0, -10], ["lou", "phone", 0.7, 0.35, 0.0, -10]]],
	"customize": ["rec", 6.0, -0.4, 4.4, 1.45, 1.15, [["dana", "fold_arms", 1.0, -1.0, 0.2, 75], ["benny", "flex", 0.6, 0.0, 0.0, 90], ["gwen", "idle", 0.5, 1.0, 0.2, 105]]],
	"howto": ["pitch", 13.0, 0.0, 3.6, 1.2, 0.95, [["rico", "poke", 0.30, -0.65, 0.0, -10], ["dana", "surprised_jump", 0.24, 0.35, 0.0, -20]]],
}

var vp: SubViewport
var cam: Camera3D
var holder: Node3D


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var out: String = a[1]
	DirAccess.make_dir_recursive_absolute(out)
	await get_tree().process_frame
	match a[0]:
		"survey": await _survey(out)
		"arm": await _arm(out)
		"cutouts": await _cutouts(out)
		"photos": await _photos(out)
	get_tree().quit()


func _studio() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(PX, PX)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_8X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.80, 0.86, 1.0)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	vp.add_child(we)
	for l in [[Vector3(-38, 62, 0), 1.7, Color(1.0, 0.93, 0.82), true], [Vector3(-12, 150, 0), 0.7, Color(0.7, 0.82, 1.0), false]]:
		var d := DirectionalLight3D.new()
		d.rotation_degrees = l[0]
		d.light_energy = l[1]
		d.light_color = l[2]
		d.shadow_enabled = l[3]
		vp.add_child(d)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = FRAME_M
	cam.near = 0.1
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(8, FRAME_M / 2 - GROUND_M, 0), Vector3(0, FRAME_M / 2 - GROUND_M, 0))
	cam.make_current()
	holder = Node3D.new()
	vp.add_child(holder)


func _pose(id: String, anim: String, t: float, yaw: float) -> CharacterVisual:
	for c in holder.get_children():
		c.free()
	var v := CharacterVisual.new()
	holder.add_child(v)
	v.build(id, CharacterDB.colors_for(id), false)
	v.rotation_degrees.y = yaw
	v.play(anim, 0.0)
	v.anim.seek(t, true)
	v.anim.pause()
	return v


func _snap() -> Image:
	for f in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()


func _survey(out: String) -> void:
	_studio()
	for an in ["poke", "phone", "surprised_jump", "rocket_air", "ouch_hop", "ult_gun_aim", "sprint", "cheer", "dance", "flex", "fold_arms", "idle_talk", "taunt_no"]:
		var sheet := Image.create(300 * 5, 300, false, Image.FORMAT_RGBA8)
		var ln := 0.0
		for i in 5:
			var v := _pose("benny" if i % 2 == 0 else "dana", an, 0.0, -14.0)
			ln = v.anim.current_animation_length
			v.anim.seek(ln * (i + 0.5) / 5.0, true)
			var img := await _snap()
			img.resize(300, 300, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(img, Rect2i(0, 0, 300, 300), Vector2i(300 * i, 0))
		sheet.save_png("%s/%s_%.2fs.png" % [out, an, ln])
	print("survey done")


# The golden arm: a character's own poking hand with the arm straightened to point level, seen from
# the thumb side (camera on the character's left, so the picture is mirrored to point right).
func _arm(out: String) -> void:
	_studio()
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color("ffae1c")
	gold.metallic = 0.2
	gold.roughness = 0.4
	gold.emission_enabled = true
	gold.emission = Color("7a4300")
	gold.emission_energy_multiplier = 0.35
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-58, -70, 0)
	key.light_energy = 0.5
	vp.add_child(key)
	for roll in [0]:
		var v := _pose("dana", "poke", 0.30, 0.0)
		v.set_colors({"top": Color("e2dfd8"), "trim": Color("e0561c"), "bottom": Color.BLACK, "shoes": Color.BLACK, "extra": Color.BLACK})
		var m := v.mesh.mesh
		for i in m.get_surface_count():
			if m.surface_get_material(i).resource_name == "Skin":
				v.mesh.set_surface_override_material(i, gold)
		await get_tree().process_frame
		v.anim.active = false
		_aim(v, "upperarm_r", "lowerarm_r")
		_aim(v, "lowerarm_r", "hand_r")
		_aim(v, "hand_r", "index_03_r")
		_aim(v, "index_01_r", "index_03_r")
		_spin(v, "upperarm_r", deg_to_rad(roll))
		await get_tree().process_frame
		var elbow := v.bone_global_position("lowerarm_r")
		var tip := v.bone_global_position("index_03_r")
		var mid := elbow.lerp(tip, 0.55)
		cam.size = 0.56
		cam.near = 0.1
		cam.far = 3.0
		cam.look_at_from_position(mid + Vector3.LEFT, mid, Vector3.UP)
		var img := await _snap()
		img.flip_x()
		img.save_png("%s/arm_roll%d.png" % [out, roll])
	print("arm done")


## Rotates `bone` so that the direction to `child` points straight ahead (-Z in the world).
func _aim(v: CharacterVisual, bone: String, child: String) -> void:
	var dir := (v.bone_global_position(child) - v.bone_global_position(bone)).normalized()
	_turn(v, bone, Quaternion(dir, Vector3.FORWARD))


func _spin(v: CharacterVisual, bone: String, angle: float) -> void:
	_turn(v, bone, Quaternion(Vector3.FORWARD, angle))


func _turn(v: CharacterVisual, bone: String, world_rot: Quaternion) -> void:
	var sk := v.skeleton
	var b := sk.find_bone(bone)
	var to_world := sk.global_basis.get_rotation_quaternion()
	var g := to_world.inverse() * world_rot * to_world * sk.get_bone_global_pose(b).basis.get_rotation_quaternion()
	var parent := sk.get_bone_global_pose(sk.get_bone_parent(b)).basis.get_rotation_quaternion()
	sk.set_bone_pose_rotation(b, parent.inverse() * g)


func _cutouts(out: String) -> void:
	_studio()
	for k in CUTOUTS:
		var c: Array = CUTOUTS[k]
		var v := _pose(c[0], c[1], c[2], c[3])
		if String(k).ends_with("_hop"):
			v.set_expression("surprised", true)
			for f in 20:
				await get_tree().process_frame
		var img := await _snap()
		img.save_png("%s/%s.png" % [out, k])
	print("cutouts done")


func _photos(out: String) -> void:
	Settings.apply_preset_values("high")
	var level := Level.new()
	get_tree().root.add_child(level)
	level.build(false)
	await level.built
	level.world_env.environment.volumetric_fog_enabled = false
	level.world_env.environment.fog_enabled = false
	var c := Camera3D.new()
	c.fov = 42
	c.far = 600
	get_tree().root.add_child(c)
	c.make_current()
	holder = Node3D.new()
	get_tree().root.add_child(holder)
	for k in PHOTOS:
		var p: Array = PHOTOS[k]
		var shot: Transform3D = level.camera_shots[p[0]]
		var f := -shot.basis.z
		f.y = 0.0
		f = f.normalized()
		var r := f.cross(Vector3.UP)
		var centre := _ground(shot.origin + f * float(p[1]) + r * float(p[2]))
		for ch in holder.get_children():
			ch.free()
		for a in p[6]:
			var v := CharacterVisual.new()
			holder.add_child(v)
			v.build(a[0], CharacterDB.colors_for(a[0]), false)
			v.global_position = _ground(centre + Vector3.UP + r * float(a[3]) + f * float(a[4]))
			v.rotation.y = atan2(-r.x, -r.z) + deg_to_rad(-float(a[5]))
			v.play(a[1], 0.0)
			v.anim.seek(a[2], true)
			v.anim.pause()
		c.look_at_from_position(centre - f * float(p[3]) + Vector3.UP * float(p[4]), centre + Vector3.UP * float(p[5]), Vector3.UP)
		for i in 40:
			await get_tree().process_frame
		get_tree().root.get_texture().get_image().save_png("%s/%s.png" % [out, k])
	print("photos done")


func _ground(p: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.6, p + Vector3.DOWN * 12.0, 1)
	var hit := get_viewport().get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position if not hit.is_empty() else p
