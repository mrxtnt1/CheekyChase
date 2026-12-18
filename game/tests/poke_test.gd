extends Node
## Visual + geometric verification of the poke tag:
##  - attacker stands behind the victim, plays "poke"; frames around the contact frame are rendered
##    from several camera angles; fingertip vs rear-zone distance is printed per frame
##  - victim plays "surprised_jump" with the surprised face; close-ups are rendered
## godot --path game --resolution 1280x720 res://tests/poke_test.tscn -- <out_dir>

var out_dir := "C:/Users/ASUS/CheekyChase/_work/previews/poke"
var cam: Camera3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_env()
	var victim := CharacterVisual.new()
	add_child(victim)
	victim.build("gwen", CharacterDB.colors_for("gwen"), false)
	victim.setup_tag_volumes()
	victim.position = Vector3.ZERO
	victim.rotation.y = 0.0                      # faces -Z
	victim.play("idle", 0.0)
	var attacker := CharacterVisual.new()
	add_child(attacker)
	attacker.build("lou", CharacterDB.colors_for("lou"), false)
	attacker.setup_tag_volumes()
	attacker.position = Vector3(0.0, 0, Player.POKE_STANDOFF)   # behind the victim
	attacker.rotation.y = 0.0                    # also faces -Z (toward victim's back)
	attacker.play("poke", 0.0)
	attacker.anim.pause()
	cam = Camera3D.new()
	cam.fov = 38
	add_child(cam)
	cam.make_current()
	for f in 10:
		await get_tree().process_frame
	# --- contact geometry sweep
	var best := 99.0
	var best_t := 0.0
	for i in 23:
		var t := i / 30.0
		attacker.anim.seek(t, true)
		await get_tree().process_frame
		var tip := attacker.fingertip()
		var d := tip.distance_to(victim.rear_zone_center())
		var rel := attacker.to_local(tip)
		var rr := attacker.to_local(victim.rear_zone_center())
		if i == 0:
			print("POKE rear zone in attacker space (%.2f, %.2f, %.2f)" % [rr.x, rr.y, rr.z])
		print("POKE t=%.3f tip_local=(%.2f, %.2f, %.2f) dist_to_rear=%.3f" % [t, rel.x, rel.y, rel.z, d])
		if d < best:
			best = d
			best_t = t
	print("POKE closest approach %.3f m at t=%.3f (contact constant %.3f)" % [best, best_t, Player.POKE_CONTACT])
	# --- multi-angle shots at wind-up, contact, follow-through
	var mid := Vector3(0, 0.9, Player.POKE_STANDOFF * 0.5)
	var angles := {
		"side": [Vector3(3.2, 1.2, mid.z), mid],
		"side_left": [Vector3(-3.2, 1.1, mid.z), mid],
		"behind": [Vector3(1.4, 1.7, 3.6), mid],
		"front34": [Vector3(-2.0, 1.4, -2.6), mid],
		"hand_close": [Vector3(0.9, 1.05, 0.15), Vector3(0, 0.85, 0.12)],
	}
	for t in [0.13, Player.POKE_CONTACT, 0.5]:
		attacker.anim.seek(t, true)
		await get_tree().process_frame
		for n in angles:
			cam.look_at_from_position(angles[n][0], angles[n][1])
			await _shot("poke_%s_t%03d" % [n, int(t * 100)])
	# --- victim reaction: surprised jump + face
	attacker.anim.seek(0.6, true)
	victim.play("surprised_jump", 0.0)
	victim.set_expression("surprised", true)
	victim.anim.pause()
	for t in [0.1, 0.25, 0.4]:
		victim.anim.seek(t, true)
		victim.position.y = 0.95 * sin(clampf((t - 0.05) / 0.55, 0.0, 1.0) * PI)
		await get_tree().process_frame
		cam.look_at_from_position(Vector3(3.4, 1.4, -0.6), Vector3(0, 1.0 + victim.position.y * 0.6, 0))
		await _shot("react_side_t%03d" % int(t * 100))
		cam.look_at_from_position(Vector3(-1.2, 1.3 + victim.position.y, -2.8), Vector3(0, 1.0 + victim.position.y, 0))
		await _shot("react_front_t%03d" % int(t * 100))
	var head := victim.bone_global_position("Head")
	cam.fov = 22
	cam.look_at_from_position(head + Vector3(0.25, 0.08, -1.1), head + Vector3(0, 0.08, 0))
	await _shot("face_surprised")
	victim.set_expression("surprised", false)
	await _shot("face_neutral")
	get_tree().quit()


func _shot(name: String) -> void:
	for f in 3:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _env() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var pm := PanoramaSkyMaterial.new()
	pm.panorama = load("res://assets/third_party/polyhaven/hdri/qwantani_late_afternoon_puresky_2k.exr")
	sky.sky_material = pm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -130, 0)
	sun.light_energy = 1.6
	sun.light_color = Color(1.0, 0.92, 0.8)
	sun.shadow_enabled = true
	add_child(sun)
	var floor := MeshInstance3D.new()
	var pmesh := PlaneMesh.new()
	pmesh.size = Vector2(30, 30)
	floor.mesh = pmesh
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = load("res://assets/third_party/polyhaven/textures/concrete_pavement/concrete_pavement_diff_2k.jpg")
	fm.uv1_scale = Vector3(10, 10, 1)
	fm.roughness = 0.9
	floor.material_override = fm
	add_child(floor)
