extends SceneTree
## Prints the dependencies of resources given after "--" (used to decide what an export may leave out).
## Usage: godot --headless --path . --script res://tests/list_deps.gd -- res://a.glb res://b.tscn


func _init() -> void:
	for p in OS.get_cmdline_user_args():
		print("DEPS ", p)
		for d in ResourceLoader.get_dependencies(p):
			print("  ", d.get_slice("::", 2) if d.contains("::") else d)
	quit()
