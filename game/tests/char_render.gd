extends SceneTree
# Renders all characters lined up in a given animation, saves a screenshot.
# godot --path game -s res://tests/char_render.gd -- <anim> <out.png> [ragdoll|close]
# env: CC_SEEK=<seconds> (pose time, default 35% of the clip), CC_YAW=<degrees> (all characters face this way),
#      CC_ONLY=id[,id] (just these characters, centred), CC_CAM=head|body (tight portrait framing)

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var anim_name := args[0] if args.size() > 0 else "idle"
	var out := args[1] if args.size() > 1 else "C:/Users/ASUS/CheekyChase/_work/previews/godot_chars.png"
	var do_ragdoll := args.size() > 2 and args[2] == "ragdoll"
	var root := Node3D.new()
	get_root().add_child(root)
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
	env.glow_enabled = true
	env.glow_intensity = 0.3
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -140, 0)
	sun.light_energy = 1.6
	sun.light_color = Color(1.0, 0.9, 0.78)
	sun.shadow_enabled = true
	root.add_child(sun)
	var floor := MeshInstance3D.new()
	var pmesh := PlaneMesh.new()
	pmesh.size = Vector2(30, 30)
	floor.mesh = pmesh
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = load("res://assets/third_party/polyhaven/textures/concrete_pavement/concrete_pavement_diff_2k.jpg")
	fm.uv1_scale = Vector3(10, 10, 1)
	fm.roughness = 0.9
	floor.mesh.material = fm
	root.add_child(floor)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = WorldBoundaryShape3D.new()
	sb.add_child(cs)
	root.add_child(sb)
	var visuals := []
	var i := 0
	var ids: Array = CharacterDB.ORDER
	if OS.get_environment("CC_ONLY") != "":
		ids = Array(OS.get_environment("CC_ONLY").split(","))
	for id in ids:
		var v := CharacterVisual.new()
		root.add_child(v)
		v.position = Vector3((i - (ids.size() - 1) / 2.0) * 1.1, 0, 0)
		v.build(id, CharacterDB.colors_for(id))
		v.rotation_degrees.y = (200 if i % 2 == 0 else 155) + (180 if OS.get_environment("CC_BACK") == "1" else 0)
		if OS.get_environment("CC_YAW") != "":
			v.rotation_degrees.y = float(OS.get_environment("CC_YAW"))
		v.play(anim_name, 0.0)
		visuals.append(v)
		i += 1
	var cam := Camera3D.new()
	cam.fov = 40
	root.add_child(cam)
	if OS.get_environment("CC_CAM") == "head":
		cam.fov = 16
		cam.look_at_from_position(Vector3(0, 1.68, 2.6), Vector3(0, 1.62, 0))
	elif OS.get_environment("CC_CAM") == "body":
		cam.fov = 30
		cam.look_at_from_position(Vector3(0, 1.2, 4.2), Vector3(0, 1.0, 0))
	elif args.size() > 2 and args[2] == "close":
		# faces: tight shot on the head height of the line-up
		cam.fov = 22
		cam.look_at_from_position(Vector3(0, 1.62, 6.2), Vector3(0, 1.5, 0))
	else:
		cam.look_at_from_position(Vector3(0, 1.35, 7.5), Vector3(0, 0.95, 0))
	for f in 20:
		await process_frame
	if do_ragdoll:
		for v in visuals:
			v.start_ragdoll(Vector3(0, 2, -3), Vector3(0, 3, 0))
		for f in 90:
			await physics_frame
	else:
		for v in visuals:
			var t: float = v.anim.current_animation_length * 0.35
			if OS.get_environment("CC_SEEK") != "":
				t = minf(float(OS.get_environment("CC_SEEK")), v.anim.current_animation_length)
			v.anim.seek(t, true)
	for f in 5:
		await process_frame
	var img := get_root().get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	quit()
