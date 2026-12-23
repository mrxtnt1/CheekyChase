class_name BotBrain
extends Node
## Navmesh-driven AI for bots. Produces the same input dictionary a human produces, so bots obey the
## same movement rules and server validation as players.
##
## Navigation: paths are replanned on a timer, whenever the goal moves, and whenever progress stalls.
## Steering adds separation from nearby bodies (congestion) and corner look-ahead. Stuck recovery is
## staged: (1) jump + sidestep, (2) replan to a fresh goal, (3) walk back to the last good navmesh
## point, (4) only then teleport to the nearest navmesh point (last resort, logged in stats).

const REPATH := 0.4
const ARRIVE := 0.55
static var stats := {"replans": 0, "sidesteps": 0, "fresh_goals": 0, "backtracks": 0, "teleports": 0}

var me: Player
var difficulty := 1          # 0 easy, 1 normal, 2 hard
var target: Player
var goal := Vector3.ZERO
var mode := "wander"         # wander | chase | flee | item
var _path := PackedVector3Array()
var _path_i := 0
var _path_goal := Vector3.INF
var _repath := 0.0
var _think := 0.0
var _poke_delay := 0.0
var _item_goal_t := 0.0
var _bad_items: Array = []              # [pos, until] pickups we failed to reach
var _dodge_cd := 0.0
var _feint_cd := 0.0
var _guard_t := 0.0                    # seconds left holding the guard
var _seen_poke := ""                    # "<id>:<action>" of the last incoming poke we reacted to
var _rng := RandomNumberGenerator.new()
var _wander_t := 0.0
var _item_t := 0.0
var _emote_cd := 6.0
var _ult_cd := 0.0
# progress / stuck tracking
var _progress_pos := Vector3.ZERO
var _progress_t := 0.0
var _stuck_level := 0
var _stuck_total := 0.0
var _sidestep_t := 0.0
var _sidestep_dir := Vector3.ZERO
var _last_good := Vector3.INF          # last position that was on the navmesh
var _off_mesh_t := 0.0


func _init(p: Player, diff: int) -> void:
	me = p
	difficulty = diff
	_rng.randomize()


func _reaction() -> float:
	return [0.45, 0.25, 0.12][difficulty]


func _map() -> RID:
	return me.get_world_3d().navigation_map


func _nav_ready() -> bool:
	return NavigationServer3D.map_get_iteration_id(_map()) > 0


func get_input() -> Dictionary:
	var inp := {"move": Vector3.ZERO, "sprint": false, "jump": false, "crouch": false, "dodge": false, "poke": false,
		"feint": false, "use": false, "interact": false, "emote": -1, "ult": false, "block": false, "block_pressed": false}
	if me.frozen or me.arena == null or not me.arena.is_playing() or me.state == Player.St.ULT:
		return inp
	var dt := me.get_physics_process_delta_time()
	_think -= dt
	_repath -= dt
	_poke_delay -= dt
	_dodge_cd -= dt
	_feint_cd -= dt
	_wander_t -= dt
	_item_t -= dt
	_emote_cd -= dt
	_ult_cd -= dt
	_guard_t -= dt
	if _think <= 0.0:
		_think = _reaction()
		_decide()
	var pos := me.global_position
	# --- threats: someone close winding up a poke -> dodge, or cover up if they are behind us.
	# Decided ONCE per incoming poke (rolling every frame made every bot dodge almost every poke).
	var threat := _closest_threat()
	if threat and threat.state in [Player.St.POKE, Player.St.FEINT] and threat.global_position.distance_to(pos) < 2.1:
		var key := "%d:%d" % [threat.id, threat.action_seq]
		if key != _seen_poke:
			_seen_poke = key
			var r := _rng.randf()
			var to_t := threat.global_position - pos
			to_t.y = 0
			var from_behind := me.forward().dot(to_t.normalized()) < 0.0
			if r < [0.15, 0.3, 0.45][difficulty] and _dodge_cd <= 0.0:
				inp.dodge = true
				_dodge_cd = 1.2
			elif r < [0.25, 0.5, 0.75][difficulty] and from_behind and me.stamina > Player.GUARD_MIN_STAMINA + 8.0:
				_guard_t = _rng.randf_range(0.5, 0.9)
	if _guard_t > 0.0:
		inp.block = true
	# --- goal & path
	var dest := goal
	if mode == "chase" and _valid(target):
		dest = _behind_point(target)
	if _repath <= 0.0 or dest.distance_to(_path_goal) > 1.5:
		_repath = REPATH
		_compute_path(dest)
	var move := _follow_path()
	# --- chase behaviour
	if mode == "chase" and _valid(target):
		var to_t := target.global_position - pos
		to_t.y = 0
		var dist := to_t.length()
		if dist < 3.0 and absf(target.global_position.y - pos.y) < 1.2:
			var aim := _behind_point(target) - pos
			aim.y = 0
			move = aim.normalized() if aim.length() > 0.6 else to_t.normalized()
		var behind := me._behind(target)
		if dist < Player.POKE_REACH * me._range_mult() and _poke_delay <= 0.0 and me.poke_cooldown <= 0.0 and me.is_on_floor() \
				and _guard_t <= 0.0:
			if behind or _rng.randf() < [0.12, 0.05, 0.0][difficulty]:
				inp.poke = true
				_poke_delay = [0.9, 0.55, 0.35][difficulty]
			elif _feint_cd <= 0.0 and _rng.randf() < 0.25:
				inp.feint = true
				_feint_cd = 2.5
		inp.sprint = dist > 2.5 and me.stamina > [45.0, 30.0, 20.0][difficulty]
		if dist > 5.0 and dist < 8.0 and me.stamina > 60 and difficulty > 0 and _rng.randf() < 0.01 and target.global_position.y - pos.y < 0.3:
			inp.crouch = true    # slide in
		# Golden Finger when charged and someone is in range
		if me.meter >= 100 and _ult_cd <= 0.0 and dist < Player.ULT_RANGE - 0.4 and target.state != Player.St.ULT:
			inp.ult = true
			_ult_cd = 1.5
	elif mode == "flee":
		inp.sprint = me.stamina > 15.0
	elif mode == "item":
		inp.sprint = me.stamina > 50.0
		_item_goal_t += dt
		if _item_goal_t > 7.0:
			_bad_items.append([goal, Time.get_ticks_msec() + 25000])
			mode = "wander"
			goal = _random_point()
			_item_goal_t = 0.0
	if me.meter >= 100 and _ult_cd <= 0.0 and not inp.ult:
		var near := me._find_target(me.forward(), Player.ULT_RANGE - 0.4, -1.0)
		if near and near.state != Player.St.ULT:
			inp.ult = true
			_ult_cd = 1.5
	# --- held items
	if me.item != "" and _item_t <= 0.0:
		_item_t = 0.5
		inp.use = _want_use(me.item, threat)
	# --- congestion: steer away from bodies we are not chasing
	move = _separate(move)
	# --- stuck recovery
	move = _unstuck(move, inp, dt)
	# step up onto ledges the path climbs
	if _path_i < _path.size() and _path[_path_i].y - pos.y > 0.55 and Vector2(_path[_path_i].x - pos.x, _path[_path_i].z - pos.z).length() < 2.2:
		inp.jump = true
	if mode == "wander" and me.velocity.length() < 0.2 and _emote_cd <= 0.0 and _rng.randf() < 0.02:
		inp.emote = _rng.randi() % Player.EMOTES.size()
		_emote_cd = 12.0
	inp.move = move.limit_length(1.0)
	return inp


func _valid(p: Player) -> bool:
	return p != null and is_instance_valid(p) and p.visible


func _want_use(item: String, threat: Player) -> bool:
	var pos := me.global_position
	var chasing := mode == "chase" and _valid(target)
	var tdist := target.global_position.distance_to(pos) if chasing else INF
	match item:
		"banana", "sneakers":
			return (chasing and tdist > 4.0 and tdist < 14.0) or mode == "flee"
		"drink":
			return me.stamina < 45.0 or (chasing and tdist < 10.0)
		"chocolate":
			return me.stamina < 40.0 or me.has_power("slowed") or me.meter > 55
		"chili":
			return chasing and tdist < 7.0
		"shield":
			return threat != null and threat.global_position.distance_to(pos) < 4.0
		"ice":
			var n := 0
			for p in me.arena.get_players():
				if p != me and p.global_position.distance_to(pos) < 8.0:
					n += 1
			return n >= 1 and (chasing or mode == "flee")
		"star":
			return true
	return false


func _decide() -> void:
	var players: Array = me.arena.get_players()
	var pos := me.global_position
	# item seeking when empty-handed and something is near
	if me.item == "":
		var pk = me.arena.nearest_pickup(pos, 14.0)
		if pk != null and not _is_bad_item(pk):
			if mode != "item" or Vector3(pk).distance_to(goal) > 0.5:
				_item_goal_t = 0.0
			mode = "item"
			goal = pk
			return
	# flee if a pursuer is right behind and we're not the hunter at the moment
	var threat := _closest_threat()
	if threat and threat.global_position.distance_to(pos) < 3.5 and not _is_behind(threat) and _rng.randf() < 0.55:
		mode = "flee"
		goal = _flee_point(threat)
		return
	# choose target: closest vulnerable player, preferring golden holder / bounty leader / facing away
	var best: Player = null
	var best_s := INF
	for p in players:
		if p == me or p.is_invulnerable():
			continue
		var d: float = p.global_position.distance_to(pos)
		var s := d
		if p.golden or p.bounty:
			s *= 0.55
		if _is_behind(p):
			s *= 0.8
		# whoever made our behind swell is the one to get
		if Game.swell_by(me.id).has(p.id):
			s *= 0.6
		if absf(p.global_position.y - pos.y) > 2.5:
			s *= 1.8
		# congestion: avoid piling onto someone two others already chase
		var chasers := 0
		for o in players:
			if o != me and o != p and o.brain and o.brain.target == p and o.brain.mode == "chase":
				chasers += 1
		s *= 1.0 + 0.35 * chasers
		if s < best_s:
			best_s = s
			best = p
	if best and best_s < [22.0, 32.0, 60.0][difficulty]:
		target = best
		mode = "chase"
		return
	mode = "wander"
	if _wander_t <= 0.0 or pos.distance_to(goal) < 2.0:
		_wander_t = _rng.randf_range(4.0, 8.0)
		goal = _random_point()


func _flee_point(threat: Player) -> Vector3:
	# pick the reachable navmesh point that is farthest from the threat among a few candidates
	var pos := me.global_position
	var best := pos
	var best_d := -INF
	var away := pos - threat.global_position
	away.y = 0
	away = away.normalized() if away.length() > 0.01 else Vector3.FORWARD
	for i in 6:
		var dir := away.rotated(Vector3.UP, _rng.randf_range(-1.2, 1.2))
		var c := pos + dir * _rng.randf_range(7.0, 13.0)
		var p := NavigationServer3D.map_get_closest_point(_map(), c) if _nav_ready() else c
		var d := p.distance_to(threat.global_position)
		if d > best_d:
			best_d = d
			best = p
	return best


func _is_bad_item(pk: Vector3) -> bool:
	var now_ms := Time.get_ticks_msec()
	for b in _bad_items.duplicate():
		if int(b[1]) < now_ms:
			_bad_items.erase(b)
		elif Vector3(b[0]).distance_to(pk) < 1.0:
			return true
	return false


func _closest_threat() -> Player:
	var best: Player = null
	var bd := 6.0
	for p in me.arena.get_players():
		if p == me or p.state in [Player.St.RAGDOLL, Player.St.HIT, Player.St.ULT]:
			continue
		var d: float = p.global_position.distance_to(me.global_position)
		if d < bd:
			bd = d
			best = p
	return best


func _is_behind(p: Player) -> bool:
	var to_me := me.global_position - p.global_position
	to_me.y = 0
	return p.forward().dot(to_me.normalized()) < -0.15


func _behind_point(p: Player) -> Vector3:
	return p.global_position - p.forward() * Player.POKE_STANDOFF + p.velocity * 0.25


func _random_point() -> Vector3:
	var lvl: Level = me.arena.level
	var b: AABB = lvl.play_bounds if lvl else AABB(Vector3(-30, 0, -30), Vector3(60, 8, 60))
	for i in 10:
		var c := Vector3(_rng.randf_range(b.position.x, b.end.x), _rng.randf_range(b.position.y, b.end.y),
			_rng.randf_range(b.position.z, b.end.z))
		if not _nav_ready():
			return c
		var p := NavigationServer3D.map_get_closest_point(_map(), c)
		if p.distance_to(c) < 4.0:
			return p
	return me.global_position


func _compute_path(dest: Vector3) -> void:
	_path_goal = dest
	BotBrain.stats.replans += 1
	if not _nav_ready():
		_path = PackedVector3Array([dest])
		_path_i = 0
		return
	_path = NavigationServer3D.map_get_path(_map(), me.global_position, dest, true)
	_path_i = 1 if _path.size() > 1 else 0


func _follow_path() -> Vector3:
	var pos := me.global_position
	while _path_i < _path.size():
		var p := _path[_path_i]
		var d := Vector2(p.x - pos.x, p.z - pos.z).length()
		if d < ARRIVE and absf(p.y - pos.y) < 1.2:
			_path_i += 1
			continue
		var v := Vector3(p.x - pos.x, 0, p.z - pos.z).normalized()
		# corner look-ahead: blend toward the next corner when close to this one
		if d < 1.4 and _path_i + 1 < _path.size():
			var n := _path[_path_i + 1]
			var v2 := Vector3(n.x - pos.x, 0, n.z - pos.z).normalized()
			v = v.lerp(v2, clampf(1.0 - d / 1.4, 0.0, 0.6)).normalized()
		return v
	var g := goal - pos
	if mode == "chase" and _valid(target):
		g = _behind_point(target) - pos
	g.y = 0
	return g.normalized() if g.length() > 0.8 else Vector3.ZERO


func _separate(move: Vector3) -> Vector3:
	if move.length() < 0.1:
		return move
	var push := Vector3.ZERO
	for p in me.arena.get_players():
		if p == me or p == target:
			continue
		var d: Vector3 = me.global_position - p.global_position
		d.y = 0
		var l := d.length()
		if l > 0.01 and l < 1.3:
			push += d / l * (1.3 - l)
	if push.length() < 0.01:
		return move
	return (move + push * 0.9).normalized()


func _unstuck(move: Vector3, inp: Dictionary, dt: float) -> Vector3:
	var pos := me.global_position
	# remember the last spot that was on the navmesh (for backtracking)
	if _nav_ready():
		var np := NavigationServer3D.map_get_closest_point(_map(), pos)
		if Vector2(np.x - pos.x, np.z - pos.z).length() < 0.6 and absf(np.y - pos.y) < 0.6:
			_last_good = np
			_off_mesh_t = 0.0
		elif me.is_on_floor():
			_off_mesh_t += dt
	if _sidestep_t > 0.0:
		_sidestep_t -= dt
		return _sidestep_dir
	var trying: bool = move.length() > 0.5 and me.state == Player.St.NORMAL
	_progress_t += dt
	if _progress_t >= 0.8:
		var moved := Vector2(pos.x - _progress_pos.x, pos.z - _progress_pos.z).length()
		_progress_pos = pos
		_progress_t = 0.0
		if trying and moved < 0.45:
			_stuck_level += 1
			_stuck_total += 0.8
		else:
			_stuck_level = 0
			_stuck_total = 0.0
		match _stuck_level:
			1:
				# small obstacle: hop and sidestep
				inp.jump = true
				_sidestep_dir = move.cross(Vector3.UP).normalized() * (1.0 if _rng.randf() < 0.5 else -1.0)
				_sidestep_t = 0.45
				BotBrain.stats.sidesteps += 1
				_repath = 0.0
			2:
				# replan toward a fresh goal
				goal = _random_point()
				mode = "wander"
				_wander_t = 3.0
				_compute_path(goal)
				BotBrain.stats.fresh_goals += 1
			3, 4:
				# walk back to the last navmesh point we stood on
				if _last_good != Vector3.INF:
					_compute_path(_last_good)
					BotBrain.stats.backtracks += 1
	# last resort: no progress for ~5 s, or standing off the navmesh for 3 s
	if (_stuck_total >= 5.0 or _off_mesh_t > 3.0) and _nav_ready():
		var dest := _last_good if _last_good != Vector3.INF else NavigationServer3D.map_get_closest_point(_map(), pos)
		if dest.distance_to(pos) > 0.3 or _stuck_total >= 5.0:
			if _stuck_total >= 5.0:
				dest = _random_point()
			BotBrain.stats.teleports += 1
			me.arena.unstick(me, dest + Vector3.UP * 0.1)
		_stuck_level = 0
		_stuck_total = 0.0
		_off_mesh_t = 0.0
		_path = PackedVector3Array()
	return move
