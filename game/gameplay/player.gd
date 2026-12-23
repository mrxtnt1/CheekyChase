class_name Player
extends CharacterBody3D
## Third-person chase-and-tag character. Simulated locally for the local player and for bots the
## local machine owns; remote players are interpolated from server snapshots.

signal tag_attempt(victim: Player)
signal state_changed(state: int)

enum Ctrl { LOCAL, BOT, REMOTE }
enum St { NORMAL, DODGE, SLIDE, POKE, FEINT, STUMBLE, HIT, RAGDOLL, GETUP, EMOTE, FROZEN, CELEBRATE, ULT, GUARD }

## Network animation table (index is sent over the wire)
const ANIMS := ["idle", "walk", "jog", "sprint", "jump_start", "fall", "land", "crouch_idle", "crouch_walk", "roll",
	"slide_start", "slide", "slide_exit", "poke", "feint", "surprised_jump", "knockdown", "get_up", "dazed", "dance", "cheer",
	"flex", "taunt_no", "fold_arms", "hit_front", "hit_knockback", "flip_air", "idle_talk", "phone", "push", "hit_head",
	"ult_lick", "ult_jab", "ult_gun_aim", "ult_gun_thrust", "rocket_air", "ouch_hop"]
const EMOTES := ["dance", "flex", "taunt_no", "cheer"]

const RUN_SPEED := 5.2
const SPRINT_SPEED := 7.9
const CROUCH_SPEED := 2.3
const AIR_ACCEL := 9.0
const GROUND_ACCEL := 42.0
const GROUND_DECEL := 30.0
const JUMP_VELOCITY := 5.7
const GRAVITY := 16.5
const FALL_GRAVITY_MULT := 1.2
const COYOTE := 0.12
const JUMP_BUFFER := 0.14
const STAMINA_MAX := 100.0
const SPRINT_DRAIN := 19.0
const STAMINA_REGEN := 20.0
const STAMINA_DELAY := 0.7
const DODGE_COST := 22.0
const DODGE_TIME := 0.46
const DODGE_IFRAMES := 0.34
const DODGE_SPEED := 10.0
const DODGE_COOLDOWN := 0.85
const SLIDE_TIME := 0.85
const SLIDE_SPEED := 10.8
const POKE_CONTACT := 0.30          # seconds into "poke" = contact frame 9 @30fps (build_animations.py)
const GUN_CONTACT := 5.0 / 30.0     # seconds into "ult_gun_thrust" = contact frame 5 (build_animations.py)
const LICK_LEN := 39.0 / 30.0        # length of "ult_lick"
const GUN_AIM_LEN := 45.0 / 30.0     # length of "ult_gun_aim"
const POKE_STANDOFF := 0.64         # ideal attacker->victim distance for the hand to reach the seat
const POKE_TIME := 0.62            # clip is 0.733 s; control returns a little before the end
const POKE_ACTIVE_START := 0.22    # anim time the contact window opens (it closes at the tuning's "window")
const POKE_COOLDOWN := 0.75
const POKE_REACH := 1.5            # distance bots start a poke from (lock-on closes the gap during wind-up)
const HAND_RADIUS_EXT := 0.2         # Ghost Chili power-up: larger hand hitbox
## guard: hold Block to cover your seat. Slow, drains stamina, and can only be held so long.
const GUARD_SPEED := 0.5
const GUARD_DRAIN := 20.0
const GUARD_MIN_STAMINA := 12.0
const GUARD_MAX_HOLD := 3.5
const GUARD_COOLDOWN := 0.45
const ULT_RANGE := 3.8               # client-side pick range (server allows 4.0)
const SURPRISE_TIME := 0.55
const FEINT_TIME := 0.34
const RAGDOLL_TIME := 1.5
const GETUP_TIME := 1.05
const INTERP_DELAY := 0.1
const STAND_HEIGHT := 1.75
const CROUCH_HEIGHT := 1.0
const RADIUS := 0.3

var id := 0
var display_name := "Player"
var char_id := "benny"
var colors := {}
var ctrl := Ctrl.LOCAL
var visual: CharacterVisual
var brain: Node                      # BotBrain when ctrl == BOT
var camera_rig: Node                 # CameraRig for the local player
var arena: Node                      # Match controller (players list, level)

var state := St.NORMAL
var state_time := 0.0
var facing_yaw := 0.0
var stamina := STAMINA_MAX
var exhausted := false
var stamina_delay := 0.0
var crouching := false
var coyote := 0.0
var jump_buffer := 0.0
var dodge_cooldown := 0.0
var dodge_dir := Vector3.ZERO
var poke_cooldown := 0.0
var poke_resolved := false
var poke_result := ""
var poke_target: Player
var guard_cooldown := 0.0
var sprinting_now := false
var slide_dir := Vector3.ZERO
var knock_dir := Vector3.ZERO
var invuln_until := 0.0
var item := ""
var powers := {}                     # kind -> server time until
var emote_anim := ""
var last_floor_y := 0.0
var air_peak_speed := 0.0
var was_on_floor := true
var step_accum := 0.0
var golden := false
var bounty := false
var frozen := false
var action_seq := 0
var _net_timer := 0.0
var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _name_tag: Label3D
var _snapshots: Array = []           # [server_time, pos, yaw, vel, flags, anim, seq]
var _remote_anim := ""
var _remote_seq := -1
var _remote_flags := 0
var _last_anim_time := 0.0
var _anim_hold := ""
var _trail_timer := 0.0
var input := {}
# Golden Finger cinematic (St.ULT)
var ult_role := ""                   # "a" attacker | "v" victim
var ult_start := 0.0
var ult_dur := 3.0
var ult_impact := 1.9
var ult_anchor := Vector3.ZERO
var ult_from := Vector3.ZERO
var ult_yaw := 0.0
var _ult_launched := false
var _ult_req_t := -10.0
var ult_outcome := ""                # "" until the server rules: "hit" | "blocked" | "cancel"
var ult_window := 0.3                # victim's block window before the impact (seconds)
var ult_scene := 0                   # which finisher cinematic (RoomServer.ULT_SCENES): 0 lick, 1 finger gun
var cine_spin := 0.0                 # extra visual yaw while a cinematic tumbles this player (set by UltCinematic)
var ult_block_at := -1.0             # cinematic time the victim pressed Block (-1 = not yet)
var _ult_outcome_t := 0.0
var _ult_answered := false
var _ult_bot_press := -1.0           # bot victims: cinematic time they will press Block (-1 = never)
var _surface_cache := "concrete"
var meter := 0                       # Golden Finger meter 0..100 (server value)


func setup(p_id: int, info: Dictionary, p_ctrl: int) -> void:
	id = p_id
	display_name = str(info.get("name", "Player"))
	char_id = CharacterDB.resolve(str(info.get("char", "")))
	colors = CharacterDB.colors_for(char_id, info.get("colors", {}))
	ctrl = p_ctrl
	name = "Player_%d" % id
	add_to_group("player_bodies")
	collision_layer = 2
	collision_mask = 1 | 4
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.35
	floor_constant_speed = true
	floor_block_on_wall = false
	wall_min_slide_angle = deg_to_rad(10.0)
	safe_margin = 0.02
	_capsule = CapsuleShape3D.new()
	_capsule.radius = RADIUS
	_capsule.height = STAND_HEIGHT
	_shape = CollisionShape3D.new()
	_shape.shape = _capsule
	_shape.position.y = STAND_HEIGHT / 2.0
	add_child(_shape)
	visual = CharacterVisual.new()
	visual.name = "Visual"
	add_child(visual)
	visual.build(char_id, colors, true)
	visual.setup_tag_volumes()
	visual.rear_zone.set_meta("player", self)
	_name_tag = Label3D.new()
	_name_tag.text = display_name
	_name_tag.position.y = 2.15
	_name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_tag.font_size = 44
	_name_tag.outline_size = 10
	_name_tag.pixel_size = 0.004
	_name_tag.no_depth_test = false
	_name_tag.fixed_size = false
	_name_tag.modulate = Color(1, 1, 1, 0.92)
	_name_tag.font = load("res://assets/fonts/BarlowCondensed-Bold.ttf")
	_name_tag.visibility_range_end = 32.0
	add_child(_name_tag)
	_name_tag.visible = ctrl != Ctrl.LOCAL
	if ctrl == Ctrl.REMOTE:
		# remote bodies are moved kinematically; they still shove physics props
		collision_mask = 0


func is_owned() -> bool:
	return ctrl != Ctrl.REMOTE


func now() -> float:
	return Net.server_time()


func has_power(kind: String) -> bool:
	return powers.get(kind, 0.0) > now()


func is_invulnerable() -> bool:
	return now() < invuln_until or state in [St.RAGDOLL, St.GETUP, St.HIT, St.ULT] or (state == St.DODGE and state_time < DODGE_IFRAMES)


func forward() -> Vector3:
	return Vector3(-sin(facing_yaw), 0, -cos(facing_yaw))


## Room difficulty: 0 easy, 1 medium, 2 hard.
static func difficulty() -> int:
	return clampi(int(Game.room.get("settings", {}).get("difficulty", 1)), 0, 2)


## How forgiving this player's poke is (shared with the server's validation).
func poke_tune() -> Dictionary:
	return RoomServer.poke_tuning(Player.difficulty(), ctrl == Ctrl.BOT)


# ================================================================ main loop

func _physics_process(dt: float) -> void:
	if ctrl == Ctrl.REMOTE:
		_remote_update(dt)
		return
	input = _gather_input()
	_simulate(dt)
	_net_timer -= dt
	if _net_timer <= 0.0:
		_net_timer = 0.05
		_send_state()


func _gather_input() -> Dictionary:
	if brain:
		return brain.get_input()
	var inp := {"move": Vector3.ZERO, "sprint": false, "jump": false, "crouch": false, "dodge": false, "poke": false,
		"feint": false, "use": false, "interact": false, "emote": -1, "block": false, "block_pressed": false}
	if frozen or (arena and arena.has_method("input_blocked") and arena.input_blocked()):
		return inp
	var v := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var yaw: float = camera_rig.get_yaw() if camera_rig else 0.0
	var dir := Vector3(v.x, 0, v.y).rotated(Vector3.UP, yaw)
	inp.move = dir.limit_length(1.0)
	inp.sprint = Input.is_action_pressed("sprint")
	inp.jump = Input.is_action_just_pressed("jump")
	inp.crouch = Input.is_action_pressed("crouch")
	inp.dodge = Input.is_action_just_pressed("dodge")
	inp.poke = Input.is_action_just_pressed("poke")
	inp.feint = Input.is_action_just_pressed("feint")
	inp.use = Input.is_action_just_pressed("use_item")
	inp.ult = Input.is_action_just_pressed("ultimate")
	inp.block = Input.is_action_pressed("block")
	inp.block_pressed = Input.is_action_just_pressed("block")
	inp.interact = Input.is_action_just_pressed("interact")
	for i in 4:
		if Input.is_action_just_pressed("emote_%d" % (i + 1)):
			inp.emote = i
	inp.aim_yaw = yaw
	return inp


func _set_state(s: int) -> void:
	if state == s:
		return
	var prev := state
	state = s
	state_time = 0.0
	if prev == St.SLIDE or prev == St.DODGE:
		_set_crouch_shape(crouching)
	state_changed.emit(s)


func _simulate(dt: float) -> void:
	state_time += dt
	var t := now()
	dodge_cooldown = maxf(0.0, dodge_cooldown - dt)
	poke_cooldown = maxf(0.0, poke_cooldown - dt)
	guard_cooldown = maxf(0.0, guard_cooldown - dt)
	jump_buffer = maxf(0.0, jump_buffer - dt)
	if input.jump:
		jump_buffer = JUMP_BUFFER
	var on_floor := is_on_floor()
	coyote = COYOTE if on_floor else maxf(0.0, coyote - dt)
	var move: Vector3 = input.move
	var speed_mult := 1.0
	if arena and arena.has_method("wild_speed"):
		speed_mult *= arena.wild_speed()
	if has_power("sneakers"):
		speed_mult *= 1.3
	if has_power("banana"):
		speed_mult *= 1.15
	if has_power("slowed"):
		speed_mult *= 0.6
	if golden:
		speed_mult *= 0.96
	# ---------------- stamina
	var sprinting := false
	var wants_sprint: bool = input.sprint and move.length() > 0.2 and not crouching and state == St.NORMAL
	if wants_sprint and not exhausted:
		sprinting = true
		if not has_power("drink"):
			stamina -= SPRINT_DRAIN * dt
			stamina_delay = STAMINA_DELAY
		if stamina <= 0.0:
			stamina = 0.0
			exhausted = true
	else:
		stamina_delay = maxf(0.0, stamina_delay - dt)
		if stamina_delay <= 0.0:
			stamina = minf(STAMINA_MAX, stamina + STAMINA_REGEN * dt * (1.35 if move.length() < 0.1 else 1.0))
	if exhausted and stamina >= 30.0:
		exhausted = false
	sprinting_now = sprinting
	# ---------------- state machine
	var target_vel := Vector3.ZERO
	var control := 1.0
	match state:
		St.FROZEN:
			control = 0.0
			if not frozen:
				_set_state(St.NORMAL)
		St.NORMAL:
			# crouch / slide
			var want_crouch: bool = input.crouch
			if want_crouch and sprinting and on_floor and Vector2(velocity.x, velocity.z).length() > 6.0:
				_start_slide()
			elif want_crouch != crouching:
				if want_crouch or _can_stand():
					crouching = want_crouch
					_set_crouch_shape(crouching)
			var spd := (CROUCH_SPEED if crouching else (SPRINT_SPEED if sprinting else RUN_SPEED)) * speed_mult
			target_vel = move * spd
			if jump_buffer > 0.0 and coyote > 0.0 and not crouching:
				_jump()
			if input.get("ult", false):
				_try_ult()
			elif input.dodge and dodge_cooldown <= 0.0 and stamina >= DODGE_COST * 0.5 and on_floor:
				_start_dodge(move)
			elif input.poke and poke_cooldown <= 0.0 and (on_floor or coyote > 0.0):
				_start_poke()
			elif input.get("block", false) and guard_cooldown <= 0.0 and on_floor and not exhausted and stamina >= GUARD_MIN_STAMINA:
				_start_guard()
			elif input.feint:
				_start_feint()
			elif input.use and item != "":
				_use_item()
			elif input.interact:
				_interact()
			elif input.emote >= 0 and on_floor and move.length() < 0.1:
				emote_anim = EMOTES[input.emote]
				_set_state(St.EMOTE)
				action_seq += 1
				if arena:
					arena.send_fx(self, "emote", input.emote)
		St.EMOTE:
			if move.length() > 0.1 or input.jump or input.poke or input.dodge or input.get("block", false):
				_set_state(St.NORMAL)
			elif state_time > 3.2:
				_set_state(St.NORMAL)
		St.GUARD:
			# covering the seat: slow shuffle, stamina drains; poke or dodge straight out of it
			target_vel = move * RUN_SPEED * GUARD_SPEED * speed_mult
			if not has_power("drink"):
				stamina = maxf(0.0, stamina - GUARD_DRAIN * dt)
			stamina_delay = STAMINA_DELAY
			if input.poke and poke_cooldown <= 0.0:
				_end_guard()
				_start_poke()
			elif input.dodge and dodge_cooldown <= 0.0 and stamina >= DODGE_COST * 0.5 and on_floor:
				_end_guard()
				_start_dodge(move)
			elif not input.get("block", false) or stamina <= 0.0 or state_time >= GUARD_MAX_HOLD or not on_floor:
				if stamina <= 0.0:
					exhausted = true
				_end_guard()
		St.DODGE:
			control = 0.0
			var k := clampf(state_time / DODGE_TIME, 0.0, 1.0)
			var s := DODGE_SPEED * (1.0 - k * k) * speed_mult + 1.5
			velocity.x = dodge_dir.x * s
			velocity.z = dodge_dir.z * s
			if state_time >= DODGE_TIME:
				_set_state(St.NORMAL)
		St.SLIDE:
			control = 0.0
			var k2 := clampf(state_time / SLIDE_TIME, 0.0, 1.0)
			var s2 := lerpf(SLIDE_SPEED * speed_mult, 3.0, k2 * k2)
			# slight steering
			if move.length() > 0.1:
				slide_dir = slide_dir.slerp(move.normalized(), dt * 1.5).normalized()
			velocity.x = slide_dir.x * s2
			velocity.z = slide_dir.z * s2
			facing_yaw = atan2(-slide_dir.x, -slide_dir.z)
			if input.poke and poke_cooldown <= 0.0:
				_start_poke()
			elif input.jump and on_floor and _can_stand():
				_set_crouch_shape(false)
				crouching = false
				_set_state(St.NORMAL)
				_jump()
			elif state_time >= SLIDE_TIME or not on_floor and state_time > 0.3:
				crouching = not _can_stand() or input.crouch
				_set_crouch_shape(crouching)
				_set_state(St.NORMAL)
		St.POKE:
			control = 0.12
			target_vel = move * RUN_SPEED * 0.2
			# lock on to the targeted opponent until the contact window closes: carry their velocity and
			# close to the standoff distance behind their seat, so a poke can land on a running target
			# (the pose keeps both feet planted; the body glides with its momentum)
			if poke_resolved or not poke_target or not is_instance_valid(poke_target) or poke_target.state == St.RAGDOLL:
				pass
			else:
				var seat := poke_target.global_position
				var off := Vector3(seat.x - global_position.x, 0, seat.z - global_position.z)
				var gap := off.length() - POKE_STANDOFF
				var tv := Vector3(poke_target.velocity.x, 0, poke_target.velocity.z)
				var t_left := maxf(0.06, POKE_CONTACT - state_time)
				var lunge: float = SPRINT_SPEED * float(poke_tune().lunge)
				var want := tv + (off.normalized() * clampf(gap / t_left, -3.0, lunge) if off.length() > 0.01 else Vector3.ZERO)
				if want.length() > lunge:
					want = want.normalized() * lunge
				velocity.x = want.x
				velocity.z = want.z
				facing_yaw = lerp_angle(facing_yaw, atan2(-off.x, -off.z), minf(1.0, dt * 18.0))
				control = 0.0
			# contact window, synchronised with the animation's contact frame (anim time, not wall time)
			var at := visual.anim.current_animation_position if visual.current == "poke" else state_time
			if not poke_resolved and at >= POKE_ACTIVE_START:
				_poke_contact_check(at)
			if state_time >= POKE_TIME:
				_set_state(St.STUMBLE if poke_result == "whiff" and poke_tune().whiff_stumble else St.NORMAL)
		St.FEINT:
			control = 0.5
			target_vel = move * RUN_SPEED * 0.6
			if state_time >= FEINT_TIME:
				_set_state(St.NORMAL)
		St.STUMBLE:
			control = 0.3
			target_vel = move * RUN_SPEED * 0.35
			if state_time >= 0.42:
				_set_state(St.NORMAL)
		St.HIT:
			# surprised jump: launched straight up with a little forward scoot, no control until landing
			control = 0.0
			var k3 := clampf(state_time / SURPRISE_TIME, 0.0, 1.0)
			velocity.x = knock_dir.x * lerpf(2.6, 0.6, k3)
			velocity.z = knock_dir.z * lerpf(2.6, 0.6, k3)
			if state_time >= SURPRISE_TIME and (is_on_floor() or state_time > SURPRISE_TIME + 0.4):
				# quick recovery: straight back into running in whatever direction the player holds
				_set_state(St.NORMAL)
				var mv: Vector3 = input.move
				if mv.length() > 0.1:
					velocity.x = mv.x * RUN_SPEED
					velocity.z = mv.z * RUN_SPEED
		St.RAGDOLL:
			control = 0.0
			velocity = Vector3.ZERO
			var pel := visual.ragdoll_pelvis()
			_follow_ragdoll(pel)
			if state_time >= RAGDOLL_TIME:
				_get_up()
		St.GETUP:
			control = 0.0
			velocity.x = 0.0
			velocity.z = 0.0
			if state_time >= GETUP_TIME:
				_set_state(St.NORMAL)
		St.CELEBRATE:
			control = 0.0
			velocity.x = 0.0
			velocity.z = 0.0
		St.ULT:
			control = 0.0
			_ult_step(t)
	# ---------------- horizontal movement
	if control > 0.0:
		var hv := Vector3(velocity.x, 0, velocity.z)
		var accel := GROUND_ACCEL if on_floor else AIR_ACCEL
		if target_vel.length() < hv.length() and on_floor:
			accel = GROUND_DECEL
		hv = hv.move_toward(target_vel, accel * control * dt)
		velocity.x = hv.x
		velocity.z = hv.z
		if move.length() > 0.1 and state in [St.NORMAL, St.FEINT, St.STUMBLE, St.GUARD]:
			var ty := atan2(-move.x, -move.z)
			facing_yaw = lerp_angle(facing_yaw, ty, clampf(dt * (14.0 if on_floor else 6.0), 0.0, 1.0))
	# ---------------- vertical
	if state != St.RAGDOLL:
		var g := GRAVITY * (FALL_GRAVITY_MULT if velocity.y < 0.0 else 1.0)
		if arena and arena.has_method("wild_gravity") and state != St.ULT:
			g *= arena.wild_gravity()
		if state == St.ULT and ult_role == "v" and _ult_launched:
			g *= 0.42          # slow-motion hang time after the golden poke
		velocity.y -= g * dt
		velocity.y = maxf(velocity.y, -30.0)
		if not on_floor:
			air_peak_speed = maxf(air_peak_speed, -velocity.y)
		move_and_slide()
		_push_props()
	# ---------------- landing
	var nf := is_on_floor()
	if nf and not was_on_floor:
		_on_land(air_peak_speed)
		air_peak_speed = 0.0
	was_on_floor = nf
	if global_position.y < -20.0 and arena:
		arena.respawn(self)
	# ---------------- presentation
	visual.rotation.y = facing_yaw + cine_spin
	_footsteps(dt, nf)
	_update_anim(sprinting)
	visual.set_blink(is_invulnerable() and state in [St.NORMAL, St.POKE, St.FEINT, St.STUMBLE, St.DODGE, St.SLIDE] and now() < invuln_until, dt)
	_update_power_fx(dt)
	if ctrl == Ctrl.LOCAL and arena:
		arena.check_pickups(self)


# ================================================================ actions

func _jump() -> void:
	velocity.y = JUMP_VELOCITY
	jump_buffer = 0.0
	coyote = 0.0
	Audio.play_at("cloth", global_position, -12.0)
	Vfx.dust(get_parent(), global_position, 0.6)


func _start_dodge(move: Vector3) -> void:
	dodge_dir = move.normalized() if move.length() > 0.1 else -forward()
	if move.length() > 0.1:
		facing_yaw = atan2(-dodge_dir.x, -dodge_dir.z)
	stamina = maxf(0.0, stamina - DODGE_COST)
	stamina_delay = STAMINA_DELAY
	dodge_cooldown = DODGE_COOLDOWN
	action_seq += 1
	_set_state(St.DODGE)
	_set_crouch_shape(true)
	Audio.play_at("whoosh", global_position, -6.0, 1.1)
	Vfx.dust(get_parent(), global_position, 0.8)


func _start_slide() -> void:
	slide_dir = Vector3(velocity.x, 0, velocity.z).normalized()
	crouching = true
	_set_crouch_shape(true)
	action_seq += 1
	_set_state(St.SLIDE)
	Audio.play_at("slide_scrape", global_position, -4.0)
	Vfx.dust(get_parent(), global_position, 1.0)


## Primary action: the one-finger "gotcha" poke at an opponent's clothed seat of the pants.
func _start_poke() -> void:
	poke_cooldown = POKE_COOLDOWN * (0.6 if has_power("chili") else 1.0)
	poke_resolved = false
	poke_result = ""
	poke_target = null
	# aim assist: square up behind the best target in a forward cone, aiming at its rear zone
	# (how far and how wide it searches depends on the difficulty)
	var tune := poke_tune()
	var aim_dir := forward()
	if input.has("aim_yaw") and Vector3(input.move).length() < 0.1:
		var y: float = input.aim_yaw
		aim_dir = Vector3(-sin(y), 0, -cos(y))
	var tgt := _find_poke_target(aim_dir, float(tune.assist) * _range_mult(), float(tune.cone))
	if tgt:
		poke_target = tgt
		var aim_pt := tgt.global_position - tgt.forward() * 0.22
		var d := aim_pt - global_position
		facing_yaw = atan2(-d.x, -d.z)
	else:
		facing_yaw = atan2(-aim_dir.x, -aim_dir.z)
	action_seq += 1
	if crouching or state == St.SLIDE:
		crouching = false
		_set_crouch_shape(false)
	_set_state(St.POKE)
	visual.play("poke", 0.06, 1.0, true)
	Audio.play_at("whoosh", global_position, -10.0, 1.35)


## Runs every physics frame inside the poke's contact window until the action is resolved once.
## A hit needs the hand hitbox (index fingertip) to overlap a rear target zone AND the attacker to be
## behind that opponent, facing them. One request per action (action_seq), validated by the server.
func _poke_contact_check(anim_t: float) -> void:
	var tune := poke_tune()
	var radius: float = CharacterVisual.HAND_RADIUS + float(tune.hand) + (HAND_RADIUS_EXT if has_power("chili") else 0.0)
	var hits: Array = visual.hand_overlaps(radius)
	# the locked-on target first, so a crowd behind it cannot steal the poke
	if poke_target != null:
		hits.sort_custom(func(x, y): return x.get_meta("player", null) == poke_target and y.get_meta("player", null) != poke_target)
	for area in hits:
		var victim: Player = area.get_meta("player", null)
		if victim == null or victim == self or not is_instance_valid(victim):
			continue
		if not _behind(victim):
			continue
		poke_resolved = true
		poke_result = "hit"
		var vt := now() if victim.is_owned() else now() - INTERP_DELAY
		if arena:
			arena.request_tag(self, victim, vt, visual.fingertip(), action_seq)
		return
	if anim_t >= float(tune.window):
		poke_resolved = true
		poke_result = "whiff"
		# poked at someone's front? let the server rule it a block (feedback + stumble)
		var front := _find_target(forward(), 1.1, 0.5)
		if front and not _behind(front) and arena:
			arena.request_tag(self, front, now() - (0.0 if front.is_owned() else INTERP_DELAY), visual.fingertip(), action_seq)
		elif arena:
			arena.send_fx(self, "whiff", 0)
			Audio.play_at("whoosh", global_position, -14.0, 0.8)


## True if this player stands in the rear arc of p and faces it (arc width by difficulty).
func _behind(p: Player) -> bool:
	var to_me := global_position - p.global_position
	to_me.y = 0
	if to_me.length() < 0.01:
		return false
	var tune := poke_tune()
	var rear := p.forward().dot(to_me.normalized()) < float(tune.rear)
	var facing := forward().dot(-to_me.normalized()) > float(tune.face)
	return rear and facing


## Poke lock-on target: like _find_target, but strongly prefers someone whose back is to us.
func _find_poke_target(dir: Vector3, max_dist: float, min_dot: float) -> Player:
	if arena == null:
		return null
	var rear_t := float(poke_tune().rear)
	var best: Player = null
	var best_score := -INF
	for p in arena.get_players():
		if p == self or p.state in [St.RAGDOLL, St.ULT]:
			continue
		var d: Vector3 = p.global_position - global_position
		if absf(d.y) > 1.6:
			continue
		d.y = 0
		var dist := d.length()
		if dist > max_dist or dist < 0.01:
			continue
		var dot := dir.dot(d / dist)
		if dot < min_dot:
			continue
		var score := dot * 2.0 - dist / max_dist
		if p.forward().dot(-d / dist) < rear_t:
			score += 1.0
		if score > best_score:
			best_score = score
			best = p
	return best


func _start_guard() -> void:
	action_seq += 1
	_set_state(St.GUARD)
	Audio.play_at("cloth", global_position, -8.0, 1.2)


func _end_guard() -> void:
	guard_cooldown = GUARD_COOLDOWN
	_set_state(St.NORMAL)


func _start_feint() -> void:
	action_seq += 1
	_set_state(St.FEINT)
	stamina = maxf(0.0, stamina - 4.0)
	Audio.play_at("whoosh", global_position, -10.0, 1.3)
	if arena:
		arena.send_fx(self, "feint", 0)


func _range_mult() -> float:
	return 1.6 if has_power("chili") else 1.0


func _find_target(dir: Vector3, max_dist: float, min_dot: float) -> Player:
	if arena == null:
		return null
	var best: Player = null
	var best_score := -INF
	for p in arena.get_players():
		if p == self or p.state == St.RAGDOLL:
			continue
		var d: Vector3 = p.global_position - global_position
		if absf(d.y) > 1.6:
			continue
		d.y = 0
		var dist := d.length()
		if dist > max_dist or dist < 0.01:
			continue
		var dot := dir.dot(d / dist)
		if dot < min_dot:
			continue
		var score := dot * 2.0 - dist / max_dist
		if score > best_score:
			best_score = score
			best = p
	return best


func _use_item() -> void:
	if arena == null or item == "":
		return
	var pos := global_position - forward() * 0.9
	arena.use_item(self, item, pos)
	item = ""


func _interact() -> void:
	for d in get_tree().get_nodes_in_group("doors"):
		if (d as Node3D).global_position.distance_to(global_position) < 2.2:
			d.interact(global_position)
			return


func _on_land(speed: float) -> void:
	if speed > 15.5 and state in [St.NORMAL, St.POKE, St.FEINT, St.STUMBLE]:
		# big drop: comedic splat
		start_ragdoll(Vector3(velocity.x, -2, velocity.z), Vector3.ZERO)
		Audio.play_at("land_heavy", global_position, 0.0)
		Audio.play_at("wah_wah", global_position, -6.0)
		if arena:
			arena.send_fx(self, "splat", 0)
	elif speed > 9.0:
		Audio.play_at("land_heavy", global_position, -6.0)
		Vfx.dust(get_parent(), global_position, 1.2)
		if ctrl == Ctrl.LOCAL and camera_rig:
			camera_rig.add_trauma(0.25)
	elif speed > 3.0:
		Audio.play_at("land", global_position, -12.0)


func _set_crouch_shape(c: bool) -> void:
	var h := CROUCH_HEIGHT if c else STAND_HEIGHT
	_capsule.height = h
	_shape.position.y = h / 2.0


func _can_stand() -> bool:
	var params := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS * 0.95
	cap.height = STAND_HEIGHT - 0.1
	params.shape = cap
	params.transform = Transform3D(Basis(), global_position + Vector3(0, STAND_HEIGHT / 2.0 + 0.05, 0))
	params.collision_mask = 1
	params.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(params, 1).is_empty()


func _push_props() -> void:
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var rb := c.get_collider() as RigidBody3D
		if rb == null:
			continue
		var n := c.get_normal()
		var spd := Vector3(velocity.x, 0, velocity.z).length()
		var push := -n * clampf(spd, 1.0, 9.0) * 0.35 * clampf(rb.mass, 0.5, 15.0) * 0.35
		push.y = maxf(push.y, 0.0) + 0.3
		rb.apply_impulse(push, c.get_position() - rb.global_position)
		if spd > 4.0 and rb.get_meta("last_bonk", 0.0) < now() - 0.4:
			rb.set_meta("last_bonk", now())
			var prop: String = rb.get_meta("prop", "")
			var snd := "metal_hit" if prop in ["trash_can", "barrel", "can_rusted"] else ("plank" if prop in ["school_chair", "plastic_crate"] else "soft_heavy" if prop == "trashbag" else "light_hit")
			Audio.play_at(snd if Audio.BANK.has(snd) else "light_hit", rb.global_position, -4.0)


func _follow_ragdoll(pel: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pel + Vector3.UP * 0.5, pel - Vector3.UP * 3.0, 1)
	var hit := space.intersect_ray(q)
	var target := Vector3(pel.x, hit.position.y if not hit.is_empty() else pel.y - 0.2, pel.z)
	global_position = global_position.lerp(target, 0.5)


# ================================================================ being tagged / ragdoll

## Server confirmed we were poked (owned players only): sudden exaggerated surprised jump, brief loss
## of control, then straight back to running. `big` (style/combo tags) jumps higher.
func on_tagged(dir: Vector3, big: bool, invuln: float) -> void:
	invuln_until = now() + invuln
	knock_dir = Vector3(dir.x, 0, dir.z).normalized()
	if knock_dir.length() < 0.1:
		knock_dir = forward()
	if state == St.RAGDOLL:
		return
	crouching = false
	_set_crouch_shape(false)
	action_seq += 1
	_set_state(St.HIT)
	velocity.y = 6.4 if big else 5.4
	visual.play("surprised_jump", 0.04, 1.0, true)


func start_ragdoll(vel: Vector3, impulse: Vector3) -> void:
	if state == St.RAGDOLL:
		return
	_set_state(St.RAGDOLL)
	visual.start_ragdoll(vel, impulse)
	_shape.disabled = true


func _get_up() -> void:
	_shape.disabled = false
	var pel := visual.ragdoll_pelvis()
	_follow_ragdoll(pel)
	global_position.y += 0.05
	velocity = Vector3.ZERO
	visual.stop_ragdoll(0.35)
	invuln_until = maxf(invuln_until, now() + 1.6)
	_set_state(St.GETUP)
	visual.play("get_up", 0.3, 1.0, true)


func on_tripped() -> void:
	start_ragdoll(forward() * 5.0 + Vector3.UP * 4.0, Vector3.UP * 3.0 + forward() * 2.0)
	Audio.play_at("slide_whistle_up", global_position, -2.0)


func on_blocked(dir: Vector3) -> void:
	_set_state(St.STUMBLE)
	velocity.x = -dir.x * 4.0
	velocity.z = -dir.z * 4.0
	velocity.y = 2.0


func correct_position(p: Vector3) -> void:
	global_position = p
	velocity = Vector3.ZERO


func set_frozen(f: bool) -> void:
	frozen = f
	if f and ctrl != Ctrl.REMOTE:
		velocity = Vector3.ZERO
		_set_state(St.FROZEN)


func celebrate(anim_name: String) -> void:
	if ctrl == Ctrl.REMOTE:
		visual.play(anim_name, 0.3)
		_anim_hold = anim_name
		return
	emote_anim = anim_name
	_set_state(St.CELEBRATE)


func teleport(t: Transform3D) -> void:
	global_transform = Transform3D(Basis(), t.origin + Vector3.UP * 0.05)
	facing_yaw = t.basis.get_euler().y
	velocity = Vector3.ZERO
	_snapshots.clear()
	if state == St.RAGDOLL:
		visual.stop_ragdoll(0.0)
		_shape.disabled = false
	_set_state(St.NORMAL)
	visual.rotation.y = facing_yaw + cine_spin


# ================================================================ animation

func _anim_for_state(sprinting: bool) -> Array:
	var hv := Vector3(velocity.x, 0, velocity.z).length()
	match state:
		St.DODGE: return ["roll", 1.25]
		St.SLIDE: return ["slide", 1.0]
		St.POKE: return ["poke", 1.0]
		St.FEINT: return ["feint", 1.2]
		St.STUMBLE: return ["dazed", 1.6]
		St.HIT: return ["surprised_jump", 1.0]
		St.RAGDOLL: return ["knockdown", 1.0]
		St.GETUP: return ["get_up", 1.15]
		St.EMOTE, St.CELEBRATE: return [emote_anim, 1.0]
		St.ULT: return _ult_anim()
		St.FROZEN: return ["idle", 1.0]
		St.GUARD: return ["crouch_walk", clampf(hv / 1.6, 0.6, 1.6)] if hv > 0.3 else ["crouch_idle", 1.0]
	if not is_on_floor() and coyote <= 0.0:
		return ["jump_start" if velocity.y > 1.5 else "fall", 1.0]
	if crouching:
		return ["crouch_walk", clampf(hv / 1.6, 0.6, 1.6)] if hv > 0.3 else ["crouch_idle", 1.0]
	if hv < 0.35:
		return ["idle", 1.0]
	if hv < 3.0:
		return ["walk", clampf(hv / 1.45, 0.6, 1.6)]
	if hv < 6.6 and not sprinting:
		return ["jog", clampf(hv / 4.6, 0.7, 1.5)]
	return ["sprint", clampf(hv / 7.4, 0.8, 1.5)]


func _update_anim(sprinting: bool) -> void:
	var a := _anim_for_state(sprinting)
	var blend := 0.12
	if a[0] in ["poke", "feint", "roll", "surprised_jump"]:
		blend = 0.05
	var restart: bool = a[0] in ["feint", "roll", "surprised_jump", "slide"] and state_time < 0.02
	if state == St.ULT:
		restart = false
	visual.play(a[0], blend, a[1], restart)


# ================================================================ footsteps & fx

func _footsteps(dt: float, on_floor: bool) -> void:
	if not on_floor or state in [St.RAGDOLL, St.SLIDE, St.DODGE, St.GETUP]:
		return
	var hv := Vector3(velocity.x, 0, velocity.z).length()
	if hv < 0.5:
		return
	step_accum += hv * dt
	var stride := 0.75 if hv < 3.0 else (1.05 if hv < 6.5 else 1.35)
	if step_accum >= stride:
		step_accum = 0.0
		var vol := -18.0 if crouching else (-10.0 if hv > 6.5 else -13.0)
		Audio.play_at("step_" + _surface(), global_position, vol, 1.0, 0.1, 25.0)


func _surface() -> String:
	# footstep surface from the floor collider's "surface" meta (set by Level per chunk)
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.3, global_position - Vector3.UP * 0.6, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.collider:
		_surface_cache = str(hit.collider.get_meta("surface", "concrete"))
	return _surface_cache


var _shield_fx: MeshInstance3D
var _frost_t := 0.0

func _update_power_fx(dt: float) -> void:
	_trail_timer -= dt
	var hv := Vector3(velocity.x, 0, velocity.z).length()
	if _trail_timer <= 0.0:
		_trail_timer = 0.06
		if (has_power("sneakers") or has_power("banana")) and hv > 4.0 and is_on_floor():
			Vfx.speed_puff(get_parent(), global_position + Vector3.UP * 0.1,
				Color(1.0, 0.55, 0.15) if has_power("sneakers") else Color(1.0, 0.9, 0.3))
		if golden and hv > 1.0:
			Vfx.sparkle(get_parent(), global_position + Vector3.UP * 0.2, Color(1.0, 0.8, 0.2))
		if has_power("slowed") and randf() < 0.5:
			Vfx.sparkle(get_parent(), global_position + Vector3(randf_range(-0.3, 0.3), randf_range(0.3, 1.6), randf_range(-0.3, 0.3)), Color(0.7, 0.9, 1.0))
		if has_power("chili") and randf() < 0.35:
			Vfx.sparkle(get_parent(), visual.fingertip(), Color(1.0, 0.3, 0.1))
	var fx := 0.0
	var col := Color(1, 0.8, 0.2)
	var shoes := false
	var tms := Time.get_ticks_msec()
	if state == St.ULT and ult_role == "a":
		fx = 0.55 + 0.25 * sin(tms / 70.0)
	elif golden:
		fx = 0.35 + 0.15 * sin(tms / 150.0)
		shoes = true
	elif has_power("slowed"):
		fx = 0.35
		col = Color(0.55, 0.8, 1.0)
	elif has_power("chili"):
		fx = 0.22 + 0.1 * sin(tms / 90.0)
		col = Color(1.0, 0.25, 0.08)
	elif has_power("sneakers"):
		fx = 0.4
		col = Color(1.0, 0.5, 0.1)
		shoes = true
	elif has_power("drink"):
		fx = 0.18
		col = Color(0.3, 1.0, 0.6)
	elif meter >= 100:
		fx = 0.12 + 0.08 * sin(tms / 200.0)
	visual.set_fx(fx, col, shoes)
	_update_shield(has_power("shield"))
	_update_guard_fx(state == St.GUARD if is_owned() else (_remote_flags & RoomServer.F_GUARD) != 0)
	_name_tag.modulate = Color(1, 0.85, 0.3) if golden or bounty else Color(1, 1, 1, 0.92)
	_name_tag.text = display_name + ("  [BOUNTY]" if bounty else "")
	# the local player owes this one a poke
	if arena and arena.local_player and arena.local_player != self and Game.swell_by(arena.local_player.id).has(id):
		_name_tag.modulate = Color(1.0, 0.45, 0.35)
		_name_tag.text += "  [REVENGE]"


func _update_shield(on: bool) -> void:
	if on and _shield_fx == null:
		_shield_fx = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.95
		sm.height = 1.9
		sm.radial_segments = 32
		sm.rings = 16
		_shield_fx.mesh = sm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.cull_mode = BaseMaterial3D.CULL_BACK
		mat.albedo_color = Color(0.3, 0.65, 1.0, 0.16)
		mat.rim_enabled = false
		_shield_fx.material_override = mat
		_shield_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_shield_fx.position.y = 0.95
		add_child(_shield_fx)
		_shield_fx.scale = Vector3.ONE * 0.2
		_shield_fx.create_tween().tween_property(_shield_fx, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	elif not on and _shield_fx != null:
		var s := _shield_fx
		_shield_fx = null
		var tw := s.create_tween()
		tw.tween_property(s, "scale", Vector3.ONE * 1.3, 0.15)
		tw.tween_callback(s.queue_free)
	if _shield_fx:
		var k := 1.0 + 0.03 * sin(Time.get_ticks_msec() / 120.0)
		_shield_fx.scale = Vector3(k, k, k) if _shield_fx.scale.x > 0.95 else _shield_fx.scale
		_shield_fx.rotation.y += 0.02


var _guard_fx: MeshInstance3D

## Guard glow: a flattened orange bubble over the seat while the player is covering up (seen by all).
func _update_guard_fx(on: bool) -> void:
	if on and _guard_fx == null:
		_guard_fx = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.3
		sm.height = 0.6
		sm.radial_segments = 24
		sm.rings = 12
		_guard_fx.mesh = sm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(1.0, 0.6, 0.18, 0.32)
		_guard_fx.material_override = mat
		_guard_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_guard_fx.top_level = true
		add_child(_guard_fx)
	elif not on and _guard_fx != null:
		var g := _guard_fx
		_guard_fx = null
		var tw := g.create_tween()
		tw.tween_property(g, "scale", Vector3.ONE * 0.01, 0.12)
		tw.tween_callback(g.queue_free)
	if _guard_fx:
		var b := visual.global_basis.orthonormalized()
		var k := 1.0 + 0.06 * sin(Time.get_ticks_msec() / 90.0)
		_guard_fx.global_transform = Transform3D(b * Basis.from_scale(Vector3(1.15, 0.95, 0.4) * k),
			visual.rear_zone_center() + b.z * 0.08)


# ================================================================ Golden Finger

## Ask the server to start the Golden Finger on the best opponent in range (meter must be full).
func _try_ult() -> void:
	if arena == null or now() - _ult_req_t < 0.6:
		return
	if meter < 100:
		if ctrl == Ctrl.LOCAL and arena.hud:
			arena.hud.popup("Golden Finger not charged yet (%d%%)" % meter, Color(1, 0.7, 0.3), 0.8)
		return
	var tgt := _find_target(forward(), ULT_RANGE, -0.1)
	if tgt == null:
		tgt = _find_target(forward(), ULT_RANGE, -1.0)
	if tgt == null or tgt.state == St.ULT:
		if ctrl == Ctrl.LOCAL and arena.hud:
			arena.hud.popup("Get closer to someone to use the Golden Finger!", Color(1, 0.8, 0.3), 1.0)
		return
	_ult_req_t = now()
	action_seq += 1
	var vt := now() if tgt.is_owned() else now() - INTERP_DELAY
	arena.request_ult(self, tgt, vt, action_seq)


## Where the attacker and victim stand during the finisher: the attacker right behind the victim's seat.
## Deterministic from the server's victim pose, so both owners compute the same spots. If the spot
## behind the victim is inside a wall, both are shifted forward along the victim's facing.
static func ult_poses(space: PhysicsDirectSpaceState3D, vpos: Vector3, vyaw: float) -> Array:
	var f := Vector3(-sin(vyaw), 0, -cos(vyaw))
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS
	cap.height = STAND_HEIGHT - 0.3
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1
	for k in [0.0, 0.35, 0.7, 1.05, 1.4]:
		var vp: Vector3 = vpos + f * k
		var ap: Vector3 = vp - f * POKE_STANDOFF
		var ok := true
		for pt in [vp, ap]:
			q.transform = Transform3D(Basis(), pt + Vector3.UP * (STAND_HEIGHT / 2.0 + 0.12))
			if not space.intersect_shape(q, 1).is_empty():
				ok = false
				break
		if ok:
			return [ap, vp]
	return [vpos - f * POKE_STANDOFF, vpos]


func begin_ult(role: String, start: float, dur: float, impact: float, vpos: Vector3, vyaw: float, window := 0.3, scene := 0) -> void:
	var poses := Player.ult_poses(get_world_3d().direct_space_state, vpos, vyaw)
	ult_role = role
	ult_scene = scene
	ult_start = start
	ult_dur = dur
	ult_impact = impact
	ult_yaw = vyaw
	ult_window = window
	ult_anchor = poses[0] if role == "a" else poses[1]
	ult_from = global_position
	_ult_launched = false
	ult_outcome = ""
	ult_block_at = -1.0
	_ult_answered = false
	_ult_bot_press = -1.0
	if role == "v" and ctrl == Ctrl.BOT:
		# bots sometimes read it: a timed press inside the window, by difficulty; otherwise they panic early.
		# The narrower the window (it shrinks with every Golden Finger faced), the less often they read it.
		var roll := randf()
		var d := Player.difficulty()
		var read_chance: float = [0.1, 0.2, 0.3][d] * clampf(window / RoomServer.ULT_BLOCK_WINDOW[d], 0.0, 1.0)
		if roll < read_chance:
			_ult_bot_press = impact - window * randf_range(0.15, 0.85)
		elif roll < 0.6:
			_ult_bot_press = impact - window - randf_range(0.1, 0.7)
	if state == St.RAGDOLL:
		visual.stop_ragdoll(0.0)
		_shape.disabled = false
	crouching = false
	_set_crouch_shape(false)
	poke_resolved = true
	action_seq += 1
	_set_state(St.ULT)


func _ult_step(t: float) -> void:
	var ut := t - ult_start
	velocity.x = 0.0
	velocity.z = 0.0
	if ult_outcome == "blocked":
		# the victim shoved the golden finger away: the attacker stands BEHIND the victim, so the victim
		# spins round to face them first (the shove used to go out the front, into thin air), holds the
		# push pose briefly, then carries on
		if ult_role == "v":
			facing_yaw = lerp_angle(facing_yaw, ult_yaw + PI, minf(1.0, get_physics_process_delta_time() * 22.0))
		if t - _ult_outcome_t > RoomServer.ULT_BLOCK_LOCK:
			_end_ult()
		return
	if ult_outcome == "cancel" or (ult_outcome == "" and ut > ult_impact + 1.5):
		_end_ult()
		return
	if ult_role == "v":
		_ult_block_input(ut)
	if ult_role == "a":
		# golden dash to the spot behind the victim, then hold the pose
		var k := clampf(ut / 0.28, 0.0, 1.0)
		var p := ult_from.lerp(ult_anchor, 1.0 - pow(1.0 - k, 3.0))
		global_position.x = p.x
		global_position.z = p.z
		facing_yaw = lerp_angle(facing_yaw, ult_yaw, minf(1.0, get_physics_process_delta_time() * 14.0))
	else:
		if ut < ult_impact or ult_outcome == "":
			# (waits at the impact pose until the server rules hit or block)
			var p2 := global_position.lerp(ult_anchor, 0.35)
			global_position.x = p2.x
			global_position.z = p2.z
			facing_yaw = lerp_angle(facing_yaw, ult_yaw, minf(1.0, get_physics_process_delta_time() * 10.0))
		elif not _ult_launched:
			_ult_launched = true
			knock_dir = forward()
			# scene 1 (finger gun) rockets the victim much higher, for the tumbling mid-air yelp
			velocity.y = 12.5 if ult_scene == 1 else 8.2
			visual.set_expression("surprised", true, 2.4)
		else:
			var drift := 2.2 if ult_scene == 1 else 1.4
			velocity.x = knock_dir.x * drift
			velocity.z = knock_dir.z * drift
	if ut >= ult_dur and (is_on_floor() or ut > ult_dur + 1.2):
		_end_ult()


## The two finisher scenes share one timeline (dash, wind-up, contact exactly at ult_impact, payoff),
## so the block timing is identical whichever scene the server picked.
func _ult_anim() -> Array:
	var ut := now() - ult_start
	if ult_role == "a":
		if ut < 0.28:
			return ["sprint", 1.4]
		if ult_scene == 1:
			# finger gun: sneak up in a crouch with both hands clasped, then lunge
			var lunge := ult_impact - GUN_CONTACT
			if ut < lunge:
				return ["ult_gun_aim", GUN_AIM_LEN / maxf(lunge - 0.28, 0.3)]
			if ut < ult_impact + 0.7 or ult_outcome == "":
				return ["ult_gun_thrust", 1.0]
			return ["flex", 1.0]
		# lick: lick the finger (twice, with relish), then the jab
		var jab := ult_impact - POKE_CONTACT
		if ut < jab:
			return ["ult_lick", LICK_LEN / maxf(jab - 0.28, 0.3)]
		if ut < ult_impact + 0.5 or ult_outcome == "":
			return ["ult_jab", 1.0]
		return ["cheer", 1.0]
	if ult_outcome == "blocked":
		return ["push", 1.0]
	if ut < ult_impact or ult_outcome == "":
		return ["phone", 1.0]
	if ult_scene == 1:
		return ["rocket_air", 1.7] if not is_on_floor() or ut < ult_impact + 0.2 else ["ouch_hop", 1.3]
	return ["surprised_jump", 0.55]


## Victim side of the Golden Finger: one Block press is allowed (the HUD shows the timing); when the
## window has passed without one, tell the server so the hit lands right on time.
func _ult_block_input(ut: float) -> void:
	if _ult_answered or arena == null:
		return
	var press := false
	if ctrl == Ctrl.LOCAL:
		press = input.get("block_pressed", false)
	elif ctrl == Ctrl.BOT:
		press = _ult_bot_press >= 0.0 and ut >= _ult_bot_press
	if press:
		_ult_answered = true
		ult_block_at = ut
		arena.request_ult_block(self, now())
		if ctrl == Ctrl.LOCAL and arena.hud and arena.hud.has_method("ult_qte_pressed"):
			arena.hud.ult_qte_pressed(ut >= ult_impact - ult_window and ut <= ult_impact + RoomServer.ULT_BLOCK_LATE)
	elif ut > ult_impact + RoomServer.ULT_BLOCK_LATE:
		_ult_answered = true
		arena.request_ult_block(self, -1.0)


## The server ruled on this Golden Finger: "hit", "blocked" or "cancel".
func ult_resolved(outcome: String, dir: Vector3) -> void:
	if state != St.ULT:
		return
	ult_outcome = outcome
	_ult_outcome_t = now()
	_ult_answered = true
	if outcome == "blocked" and ult_role == "a":
		# shoved off: the golden finger bounces and the attacker goes flying backwards
		_end_ult()
		var back := Vector3(dir.x, 0, dir.z).normalized() * -1.0 if dir.length() > 0.01 else -forward()
		start_ragdoll(back * 5.5 + Vector3.UP * 3.5, back * 3.0 + Vector3.UP * 2.0)
		Audio.play_at("boing", global_position + Vector3.UP, -2.0)
	elif outcome == "blocked" and ult_role == "v":
		invuln_until = maxf(invuln_until, now() + RoomServer.ULT_BLOCK_LOCK + 1.2)


func _end_ult() -> void:
	if ult_role == "v":
		invuln_until = maxf(invuln_until, now() + 1.5)
	ult_role = ""
	ult_outcome = ""
	cine_spin = 0.0
	_set_state(St.NORMAL)

# ================================================================ networking

func flags() -> int:
	var f := 0
	if crouching or state == St.SLIDE:
		f |= RoomServer.F_CROUCH
	if state == St.SLIDE:
		f |= RoomServer.F_SLIDE
	if not is_on_floor():
		f |= RoomServer.F_AIR
	if state == St.DODGE and state_time < DODGE_IFRAMES:
		f |= RoomServer.F_DODGE
	if state in [St.HIT, St.STUMBLE, St.GETUP]:
		f |= RoomServer.F_STUN
	if state == St.RAGDOLL:
		f |= RoomServer.F_RAGDOLL
	if now() < invuln_until:
		f |= RoomServer.F_INVULN
	if state == St.POKE:
		f |= RoomServer.F_POKE
	if sprinting_now:
		f |= RoomServer.F_SPRINT
	if state in [St.EMOTE, St.CELEBRATE]:
		f |= RoomServer.F_EMOTE
	if state == St.ULT:
		f |= RoomServer.F_ULT
	if state == St.GUARD:
		f |= RoomServer.F_GUARD
	return f


func _send_state() -> void:
	if not Net.is_active():
		return
	var anim_idx := ANIMS.find(visual.current)
	Net.send({"t": "state", "id": id, "p": global_position, "y": facing_yaw, "v": velocity, "f": flags(),
		"a": maxi(anim_idx, 0), "q": action_seq, "qa": 0}, false)


func push_snapshot(st: float, data: Array) -> void:
	_snapshots.append([st, data[0], data[1], data[2], data[3], data[4], data[5]])
	if data.size() > 7:
		meter = int(data[7])
	while _snapshots.size() > 30:
		_snapshots.pop_front()


func _remote_update(dt: float) -> void:
	if _snapshots.is_empty():
		return
	var rt := now() - INTERP_DELAY
	var a: Array = _snapshots[0]
	var b: Array = a
	for i in range(_snapshots.size() - 1, -1, -1):
		if _snapshots[i][0] <= rt:
			a = _snapshots[i]
			b = _snapshots[mini(i + 1, _snapshots.size() - 1)]
			break
	while _snapshots.size() > 2 and _snapshots[1][0] < rt - 0.5:
		_snapshots.pop_front()
	var k := 0.0
	if b[0] > a[0]:
		k = clampf((rt - a[0]) / (b[0] - a[0]), 0.0, 1.0)
	var pos: Vector3 = (a[1] as Vector3).lerp(b[1], k)
	if rt > b[0] and b == _snapshots[-1]:
		# brief extrapolation when packets are late
		pos = b[1] + (b[3] as Vector3) * clampf(rt - b[0], 0.0, 0.2)
	var prev := global_position
	if prev.distance_to(pos) > 6.0:
		global_position = pos
	else:
		global_position = pos
	facing_yaw = lerp_angle(a[2], b[2], k)
	velocity = (b[3] as Vector3)
	visual.rotation.y = facing_yaw + cine_spin
	var fl: int = b[4]
	var anim_name: String = ANIMS[clampi(int(b[5]), 0, ANIMS.size() - 1)]
	var seq: int = b[6]
	# ragdoll transitions
	if fl & RoomServer.F_RAGDOLL and not (_remote_flags & RoomServer.F_RAGDOLL):
		visual.start_ragdoll(velocity + Vector3.UP * 2.0, Vector3.ZERO)
	elif not (fl & RoomServer.F_RAGDOLL) and (_remote_flags & RoomServer.F_RAGDOLL):
		visual.stop_ragdoll(0.3)
	_remote_flags = fl
	crouching = fl & RoomServer.F_CROUCH != 0
	if _anim_hold != "":
		return
	if not (fl & RoomServer.F_RAGDOLL):
		var hv := Vector3(velocity.x, 0, velocity.z).length()
		var spd := 1.0
		match anim_name:
			"walk": spd = clampf(hv / 1.45, 0.6, 1.6)
			"jog": spd = clampf(hv / 4.6, 0.7, 1.5)
			"sprint": spd = clampf(hv / 7.4, 0.8, 1.5)
			"crouch_walk": spd = clampf(hv / 1.6, 0.6, 1.6)
			"poke": spd = 0.5 if fl & RoomServer.F_ULT else 1.0
			"surprised_jump": spd = 0.55 if fl & RoomServer.F_ULT else 1.0
			"roll": spd = 1.25
		var restart := seq != _remote_seq and anim_name in ["poke", "feint", "roll", "surprised_jump", "slide"] and not (fl & RoomServer.F_ULT)
		visual.play(anim_name, 0.12, spd, restart)
	_remote_seq = seq
	visual.set_blink(fl & RoomServer.F_INVULN != 0 and not (fl & RoomServer.F_RAGDOLL), dt)
	if hv_remote_step(dt):
		pass
	_update_power_fx(dt)


func hv_remote_step(dt: float) -> bool:
	var hv := Vector3(velocity.x, 0, velocity.z).length()
	if hv < 0.5 or _remote_flags & (RoomServer.F_AIR | RoomServer.F_RAGDOLL):
		return false
	step_accum += hv * dt
	var stride := 0.75 if hv < 3.0 else (1.05 if hv < 6.5 else 1.35)
	if step_accum >= stride:
		step_accum = 0.0
		Audio.play_at("step_" + _surface(), global_position, -13.0, 1.0, 0.1, 25.0)
	return true
