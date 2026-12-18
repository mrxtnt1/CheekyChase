class_name AutoDoor
extends Node3D
## Automatic sliding glass doors. Purely visual: the leaves have NO collision, so a door can never
## trap a player or a bot and never affects the navigation mesh. They slide open into the wall when
## anyone approaches; E (interact) holds them open for a while.

var width := 2.0
var height := 2.4
var open_t := 0.0
var hold := 0.0
var _leaves: Array[Node3D] = []
var _sensor: Area3D
var _was_open := false
static var _glass: Material
static var _frame: Material


func setup(w: float, h: float) -> void:
	width = w
	height = h
	if _glass == null:
		var g := StandardMaterial3D.new()
		g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		g.albedo_color = Color(0.7, 0.85, 0.88, 0.28)
		g.roughness = 0.05
		g.metallic = 0.3
		g.metallic_specular = 0.8
		g.cull_mode = BaseMaterial3D.CULL_DISABLED
		_glass = g
		var f := StandardMaterial3D.new()
		f.albedo_color = Color(0.78, 0.8, 0.82)
		f.metallic = 0.85
		f.roughness = 0.3
		_frame = f
	var lw := w / 2.0
	for side in [-1.0, 1.0]:
		var leaf := Node3D.new()
		add_child(leaf)
		var pane := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(lw - 0.1, h - 0.14, 0.012)
		pane.mesh = pm
		pane.material_override = _glass
		pane.position = Vector3(0, h / 2.0, 0)
		pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		leaf.add_child(pane)
		for spec in [[Vector3(lw, 0.07, 0.05), Vector3(0, 0.035, 0)], [Vector3(lw, 0.07, 0.05), Vector3(0, h - 0.035, 0)],
				[Vector3(0.05, h, 0.05), Vector3(-lw / 2.0 + 0.025, h / 2.0, 0)], [Vector3(0.05, h, 0.05), Vector3(lw / 2.0 - 0.025, h / 2.0, 0)],
				[Vector3(0.03, 0.5, 0.07), Vector3(-side * (lw / 2.0 - 0.1), 1.05, 0)]]:
			var fm := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = spec[0]
			fm.mesh = bm
			fm.material_override = _frame
			fm.position = spec[1]
			leaf.add_child(fm)
		leaf.set_meta("side", side)
		_leaves.append(leaf)
	_sensor = Area3D.new()
	_sensor.collision_layer = 0
	_sensor.collision_mask = 2
	_sensor.monitoring = true
	_sensor.monitorable = false
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(w + 1.4, h, 3.6)
	cs.shape = shape
	cs.position = Vector3(0, h / 2.0, 0)
	_sensor.add_child(cs)
	add_child(_sensor)
	add_to_group("doors")
	_apply()


func _physics_process(dt: float) -> void:
	if _sensor == null:
		return
	hold = maxf(0.0, hold - dt)
	var want := hold > 0.0 or _sensor.has_overlapping_bodies()
	open_t = move_toward(open_t, 1.0 if want else 0.0, dt * (3.2 if want else 1.4))
	var is_open := open_t > 0.5
	if is_open != _was_open:
		_was_open = is_open
		Audio.play_at("door_slide" if Audio.BANK.has("door_slide") else "whoosh", global_position + Vector3.UP, -16.0, 0.8 if is_open else 0.65, 0.05, 18.0)
	_apply()


func _apply() -> void:
	var e := open_t * open_t * (3.0 - 2.0 * open_t)
	var lw := width / 2.0
	for leaf in _leaves:
		var side: float = leaf.get_meta("side")
		leaf.position = Vector3(side * (lw / 2.0 + e * (lw - 0.08)), 0, 0)


func interact(_from_pos: Vector3) -> void:
	hold = 6.0
