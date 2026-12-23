class_name WarmUp
extends RefCounted
## Browsers compile each kind of surface the first time it is drawn, and drawing the whole arena at
## once freezes the page for most of a minute on a first visit. This draws one kind per frame behind
## the loading screen instead, so the finger keeps moving and the first match does not stutter.


static func run(roots: Array, on_progress: Callable) -> void:
	var tree := (roots[0] as Node).get_tree()
	var kinds := {}               # kind -> every node of that kind
	var saved := {}
	var probes: Array = []
	for root in roots:
		for p in root.find_children("*", "ReflectionProbe", true, false):
			if p.visible:
				probes.append(p)
		for g: GeometryInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
			saved[g] = [g.layers, g.extra_cull_margin, g.visibility_range_end]
			var key := _kind_of(g)
			if not kinds.has(key):
				kinds[key] = []
			kinds[key].append(g)
			g.layers = 0
	var count := [0, 2 + kinds.size() * 2 + probes.size()]
	var step := func():
		await tree.process_frame
		count[0] += 1
		on_progress.call(float(count[0]) / count[1])
	await step.call()             # sky and screen effects
	await step.call()
	for key in kinds:
		var g: GeometryInstance3D = kinds[key][0]
		# once within reach of every light, drawn wherever the camera looks...
		g.extra_cull_margin = 16384.0
		g.visibility_range_end = 0.0
		g.layers = saved[g][0]
		await step.call()
		# ...and once as it really stands in the arena, with all the others of its kind
		for n in kinds[key]:
			if is_instance_valid(n):
				n.layers = saved[n][0]
				n.extra_cull_margin = saved[n][1]
				n.visibility_range_end = saved[n][2]
		await step.call()
	# the reflections were captured while the arena was still hidden: take them again
	for p in probes:
		p.visible = false
		await tree.process_frame
		p.visible = true
		await step.call()


## The same for effects that are not in the arena yet: without this, the first Golden Finger of a session
## froze for seconds, right when it has to be blocked.
static func effects(cam: Camera3D, on_progress: Callable) -> void:
	var tree := cam.get_tree()
	var parent := cam.get_parent()
	var at := cam.global_position - cam.global_basis.z * 3.0
	var gold := Color(1.0, 0.8, 0.2)
	var words := Label3D.new()
	words.text = "+15!"
	words.font = load("res://assets/fonts/Bungee-Regular.ttf")
	words.outline_size = 24
	words.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	words.no_depth_test = true
	var show: Array[Callable] = [
		func(): Vfx.sparkle(parent, at, gold),
		func(): Vfx.dust(parent, at),
		func(): Vfx.speed_puff(parent, at, gold),
		func(): Vfx.shockwave(parent, at, gold, 1.0),
		func():
			parent.add_child(words)
			words.global_position = at,
	]
	for i in show.size():
		show[i].call()
		for k in 3:
			await tree.process_frame
		on_progress.call(float(i + 1) / show.size())
	words.queue_free()


## What decides which shader a surface needs: the node type and the material's switches, not its colours.
static func _kind_of(g: GeometryInstance3D) -> String:
	var mesh: Mesh = null
	if g is MeshInstance3D:
		mesh = g.mesh
	elif g is MultiMeshInstance3D and g.multimesh:
		mesh = g.multimesh.mesh
	if mesh == null:
		return g.get_class()
	var out := "%s %s" % [g.get_class(), g.cast_shadow]
	for s in mesh.get_surface_count():
		var m: Material = g.material_override
		if m == null and g is MeshInstance3D:
			m = g.get_active_material(s)
		if m == null:
			m = mesh.surface_get_material(s)
		out += " " + _switches(m)
	return out


static func _switches(m: Material) -> String:
	if m == null:
		return "none"
	if m is ShaderMaterial:
		return str((m as ShaderMaterial).shader.get_rid().get_id())
	var key := ""
	for p in m.get_property_list():
		if not p.usage & PROPERTY_USAGE_STORAGE:
			continue
		match p.type:
			TYPE_BOOL, TYPE_INT: key += "%d," % int(m.get(p.name))
			TYPE_OBJECT: key += "t," if m.get(p.name) != null else "-,"
	return key + ("+" + _switches(m.next_pass) if m.next_pass else "")
