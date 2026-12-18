extends SceneTree
# godot --headless --path game -s res://tests/inspect_import.gd

func _dump(n: Node, depth := 0) -> void:
	var extra := ""
	if n is MeshInstance3D:
		var m: Mesh = n.mesh
		var names := []
		for i in m.get_surface_count():
			var mat := m.surface_get_material(i)
			names.append(mat.resource_name if mat else "null")
		extra = " surfaces=%s skin=%s" % [names, n.skin != null]
	elif n is Skeleton3D:
		extra = " bones=%d" % n.get_bone_count()
	print("  ".repeat(depth), n.name, " <", n.get_class(), ">", extra)
	for c in n.get_children():
		_dump(c, depth + 1)

func _init() -> void:
	var ps: PackedScene = load("res://assets/characters/dez.glb")
	var inst := ps.instantiate()
	_dump(inst)
	var lib: AnimationLibrary = load("res://assets/animations/anims.glb")
	print("anims: ", lib.get_animation_list().size(), " ", lib.get_animation_list())
	var a := lib.get_animation("jog")
	print("jog len ", a.length, " tracks ", a.get_track_count())
	for i in min(4, a.get_track_count()):
		print("  ", a.track_get_path(i), " type ", a.track_get_type(i))
	inst.free()
	quit()
