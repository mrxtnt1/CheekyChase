class_name SwingDoor
extends Node3D
## Push-through swing door. Opens away from whoever runs into it, closes by itself after a while.
## E (interact) toggles it. State is derived locally from player positions on every client, so it
## needs no network sync; slams are purely cosmetic.

const OPEN_ANGLE := 100.0

var width := 1.0
var height := 2.2
var leaf: AnimatableBody3D
var target := 0.0
var angle := 0.0
var close_timer := 0.0
var held_open := false
var _sensor: Area3D
static var _mat: Material
static var _handle_mat: Material


func setup(w: float, h := 2.2) -> void:
	width = w
	height = h
	leaf = AnimatableBody3D.new()
	leaf.collision_layer = 1
	leaf.collision_mask = 0
	leaf.sync_to_physics = false
	add_child(leaf)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w - 0.04, h - 0.02, 0.05)
	mi.mesh = bm
	mi.position = Vector3(w / 2.0, h / 2.0, 0)
	if _mat == null:
		var m := StandardMaterial3D.new()
		m.albedo_texture = MaterialLibrary.tex("wood_peeling_paint_weathered", "diff")
		m.normal_enabled = true
		m.normal_texture = MaterialLibrary.tex("wood_peeling_paint_weathered", "nor_gl")
		m.albedo_color = Color(0.55, 0.62, 0.66)
		m.roughness = 0.8
		m.uv1_triplanar = true
		m.uv1_world_triplanar = false
		m.uv1_scale = Vector3(0.6, 0.6, 0.6)
		_mat = m
		var hm := StandardMaterial3D.new()
		hm.albedo_color = Color(0.7, 0.7, 0.68)
		hm.metallic = 0.9
		hm.roughness = 0.3
		_handle_mat = hm
	mi.material_override = _mat
	leaf.add_child(mi)
	# small window + handles
	for side in [-1.0, 1.0]:
		var hmi := MeshInstance3D.new()
		var hb := BoxMesh.new()
		hb.size = Vector3(0.14, 0.03, 0.03)
		hmi.mesh = hb
		hmi.material_override = _handle_mat
		hmi.position = Vector3(w - 0.12, 1.0, side * 0.05)
		leaf.add_child(hmi)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(w - 0.04, h - 0.02, 0.06)
	cs.shape = shape
	cs.position = mi.position
	leaf.add_child(cs)
	_sensor = Area3D.new()
	_sensor.collision_layer = 0
	_sensor.collision_mask = 2
	_sensor.monitoring = true
	var scs := CollisionShape3D.new()
	var sshape := BoxShape3D.new()
	sshape.size = Vector3(w + 0.4, h, 1.6)
	scs.shape = sshape
	scs.position = Vector3(w / 2.0, h / 2.0, 0)
	_sensor.add_child(scs)
	add_child(_sensor)
	add_to_group("doors")


func _physics_process(dt: float) -> void:
	var bodies := _sensor.get_overlapping_bodies()
	if bodies.size() > 0:
		close_timer = 2.5
		if abs(target) < 1.0:
			# open away from the first body approaching
			var b: Node3D = bodies[0]
			var local := to_local(b.global_position)
			target = -OPEN_ANGLE if local.z > 0.0 else OPEN_ANGLE
			Audio.play_at("door_open", global_position + global_basis.x * width * 0.5, -6.0)
	elif not held_open:
		close_timer -= dt
		if close_timer <= 0.0 and abs(target) > 1.0:
			target = 0.0
			Audio.play_at("door_close", global_position + global_basis.x * width * 0.5, -8.0)
	var prev := angle
	angle = move_toward(angle, target, dt * (420.0 if abs(target) > abs(angle) else 160.0))
	if not is_equal_approx(prev, angle):
		leaf.rotation_degrees.y = angle


func interact(from_pos: Vector3) -> void:
	if abs(target) > 1.0:
		target = 0.0
		held_open = false
		Audio.play_at("door_close", global_position, -4.0)
	else:
		var local := to_local(from_pos)
		target = -OPEN_ANGLE if local.z > 0.0 else OPEN_ANGLE
		held_open = true
		close_timer = 6.0
		Audio.play_at("door_open", global_position, -4.0)
