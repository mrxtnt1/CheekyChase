extends SceneTree
## Loads every GDScript in the project and reports the ones that fail to compile.
## Run: godot --headless --path . -s res://tests/compile_all.gd


func _initialize() -> void:
	var files: Array = []
	_walk("res://", files)
	var bad := 0
	for f in files:
		var s = load(f)
		if s == null or (s is GDScript and not (s as GDScript).can_instantiate()):
			bad += 1
			print("COMPILE FAIL ", f)
	print("COMPILE_ALL %s (%d scripts, %d failed)" % ["PASS" if bad == 0 else "FAIL", files.size(), bad])
	quit(0 if bad == 0 else 1)


func _walk(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		if sub.begins_with(".") or sub in ["assets", "addons", "0", "1"]:
			continue
		_walk(dir.path_join(sub), out)
