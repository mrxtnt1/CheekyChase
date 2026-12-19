extends SceneTree
## How easy is a human poke? Puts an attacker at many distances / angles / aim errors behind a target
## (standing still or jogging away), presses Poke once, and runs the request through the real server
## validation. Prints the share of attempts that score, per difficulty.
## Run: godot --headless --path . -s res://tests/poke_ease.gd

func _initialize() -> void:
	# the test logic uses autoloads (Game, Net), which only exist once the tree runs: load it then
	root.add_child.call_deferred(load("res://tests/poke_ease_runner.gd").new())
