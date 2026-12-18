class_name CameraRig
extends Node3D
## Third-person orbit camera: smooth follow, mouse/gamepad look, collision (SpringArm), sprint FOV,
## trauma-based shake, adjustable distance, subtle motion sway.

var target: Player
var camera: Camera3D
var arm: SpringArm3D
var yaw := 0.0
var pitch := -0.28
var distance := 4.2
var zoom := 4.2
var trauma := 0.0
var input_enabled := true
var _fov_base := 72.0
var _fov := 72.0
var _follow := Vector3.ZERO
var _time := 0.0
var _shoulder := 0.45
var _noise := FastNoiseLite.new()
# cinematic override (Golden Finger): blended in/out over ~0.35 s
var _cine_on := false
var _cine_w := 0.0
var _cine_focus := Vector3.ZERO
var _cine_yaw := 0.0
var _cine_pitch := -0.2
var _cine_dist := 3.5
var _cine_fov := 60.0


func _ready() -> void:
	top_level = true
	arm = SpringArm3D.new()
	arm.collision_mask = 16 | 1
	arm.margin = 0.18
	var sph := SphereShape3D.new()
	sph.radius = 0.22
	arm.shape = sph
	add_child(arm)
	camera = Camera3D.new()
	camera.near = 0.06
	camera.far = 400.0
	arm.add_child(camera)
	_noise.seed = randi()
	_noise.frequency = 0.9
	_apply_settings()
	Settings.changed.connect(func(_s): _apply_settings())


func _apply_settings() -> void:
	distance = float(Settings.data.controls.camera_distance)
	zoom = distance
	_fov_base = float(Settings.data.graphics.fov)


func attach(p: Player) -> void:
	target = p
	yaw = p.facing_yaw
	_follow = p.global_position + Vector3.UP * 1.45
	global_position = _follow
	if p.get("excluded") == null:
		arm.add_excluded_object(p.get_rid())
	camera.current = true


func get_yaw() -> float:
	return yaw


func add_trauma(a: float) -> void:
	if Settings.data.controls.camera_shake:
		trauma = minf(1.0, trauma + a)


func _unhandled_input(e: InputEvent) -> void:
	if not input_enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if e is InputEventMouseMotion:
		var s: float = Settings.data.controls.mouse_sensitivity * 0.01
		yaw -= e.relative.x * s
		pitch -= e.relative.y * s * (-1.0 if Settings.data.controls.invert_y else 1.0)
		pitch = clampf(pitch, -1.25, 0.75)
	elif e.is_action_pressed("camera_zoom_in"):
		zoom = clampf(zoom - 0.4, 2.2, 7.5)
	elif e.is_action_pressed("camera_zoom_out"):
		zoom = clampf(zoom + 0.4, 2.2, 7.5)


func _process(dt: float) -> void:
	_time += dt
	if target == null or not is_instance_valid(target):
		return
	if input_enabled:
		var look := Input.get_vector("look_left", "look_right", "look_up", "look_down") if InputMap.has_action("look_left") else Vector2.ZERO
		var gs: float = Settings.data.controls.gamepad_sensitivity
		yaw -= look.x * gs * dt
		pitch -= look.y * gs * dt * 0.7 * (-1.0 if Settings.data.controls.invert_y else 1.0)
		pitch = clampf(pitch, -1.25, 0.75)
	# follow: smooth, but tighter horizontally so fast sprints don't lag behind
	var focus := target.global_position + Vector3.UP * (1.05 if target.crouching else 1.45)
	if target.state == Player.St.RAGDOLL:
		focus = target.visual.ragdoll_pelvis() + Vector3.UP * 0.6
	var k := 1.0 - exp(-dt * 14.0)
	var kv := 1.0 - exp(-dt * 7.0)
	_follow.x = lerpf(_follow.x, focus.x, k)
	_follow.z = lerpf(_follow.z, focus.z, k)
	_follow.y = lerpf(_follow.y, focus.y, kv)
	var hv := Vector3(target.velocity.x, 0, target.velocity.z).length()
	# sprint FOV + slight pull-back
	var sprint_k := clampf((hv - 5.5) / 3.0, 0.0, 1.0)
	var fov_t := _fov_base + sprint_k * 9.0 + (6.0 if target.state == Player.St.SLIDE else 0.0)
	_fov = lerpf(_fov, fov_t, 1.0 - exp(-dt * 5.0))
	distance = lerpf(distance, zoom + sprint_k * 0.5, 1.0 - exp(-dt * 6.0))
	# subtle motion sway (head-bob-like) when moving
	var bob := Vector3.ZERO
	if Settings.data.controls.head_bob and target.is_on_floor():
		bob.y = sin(_time * (9.0 + hv)) * 0.025 * clampf(hv / 6.0, 0.0, 1.0)
	global_position = _follow + bob
	rotation = Vector3(pitch, yaw, 0)
	arm.spring_length = distance
	arm.position = Vector3(_shoulder, 0, 0)
	# shake
	trauma = maxf(0.0, trauma - dt * 1.6)
	var sh := trauma * trauma
	camera.rotation = Vector3(
		_noise.get_noise_2d(_time * 30.0, 0.0) * 0.06 * sh,
		_noise.get_noise_2d(0.0, _time * 30.0) * 0.06 * sh,
		_noise.get_noise_2d(_time * 30.0, 50.0) * 0.08 * sh)
	camera.fov = _fov
	_apply_cine(dt)


func cine_begin() -> void:
	_cine_on = true
	_cine_focus = global_position
	_cine_yaw = yaw
	_cine_pitch = pitch
	_cine_dist = distance
	_cine_fov = _fov


func cine_set(focus: Vector3, c_yaw: float, c_pitch: float, dist: float, fov: float) -> void:
	_cine_focus = focus
	_cine_yaw = c_yaw
	_cine_pitch = c_pitch
	_cine_dist = dist
	_cine_fov = fov


func cine_end() -> void:
	_cine_on = false


func _apply_cine(dt: float) -> void:
	_cine_w = move_toward(_cine_w, 1.0 if _cine_on else 0.0, dt / 0.35)
	if _cine_w <= 0.0:
		return
	var w := smoothstep(0.0, 1.0, _cine_w)
	global_position = global_position.lerp(_cine_focus, w)
	rotation = Vector3(lerp_angle(pitch, _cine_pitch, w), lerp_angle(yaw, _cine_yaw, w), 0)
	arm.spring_length = lerpf(distance, _cine_dist, w)
	arm.position = Vector3(_shoulder * (1.0 - w), 0, 0)
	camera.fov = lerpf(_fov, _cine_fov, w)
