extends Node
## Body of tests/poke_ease.gd (loaded at runtime so autoloads such as Game and Net exist).

const DISTS := [0.8, 1.2, 1.6, 2.0, 2.4, 2.8]
const ANGLES := [0.0, 30.0, 55.0]          # degrees off directly-behind
const AIM_ERR := [0.0, 25.0]               # degrees the attacker's aim is off the target
const SPEEDS := [0.0, 0.6]                 # target input: standing, or jogging straight away


class FakeBrain:
	extends Node
	var inp := {}
	var once := {}

	func get_input() -> Dictionary:
		var out := inp.duplicate()
		for k in once:
			out[k] = once[k]
		once.clear()
		return out


class FakeArena:
	extends Node3D
	var players: Array = []
	var hud = null
	var level = null
	var server: RoomServer
	var pids := {}           # Player -> transport pid
	var requested := 0

	func get_players() -> Array:
		return players

	func is_playing() -> bool:
		return true

	func input_blocked() -> bool:
		return false

	func check_pickups(_p) -> void:
		pass

	func respawn(_p) -> void:
		pass

	func send_fx(_p, _k, _x) -> void:
		pass

	func request_ult(_a, _v, _vt, _act) -> void:
		pass

	func request_tag(a, v, vt: float, tip: Vector3, act: int) -> void:
		requested += 1
		server.handle(pids[a], {"t": "tag", "a": a.id, "v": v.id, "vt": vt, "ap": a.global_position, "tip": tip, "act": act})

	func _physics_process(_dt: float) -> void:
		# stream every body's state to the server, as Player._send_state does online
		for p in players:
			server.handle(pids[p], {"t": "state", "id": p.id, "p": p.global_position, "y": p.facing_yaw, "v": p.velocity,
				"f": p.flags()})


func _ready() -> void:
	_run()


func _run() -> void:
	await get_tree().process_frame
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	cs.shape = box
	cs.position.y = -0.5
	floor_body.add_child(cs)
	add_child(floor_body)
	var only := OS.get_cmdline_user_args()
	for diff in [0, 1, 2]:
		if not only.is_empty() and not str(diff) in only:
			continue
		var n := 0
		var ok := 0
		var by_dist := {}
		for speed in SPEEDS:
			for dist in DISTS:
				for ang in ANGLES:
					for err in AIM_ERR:
						for side in [-1.0, 1.0]:
							if ang == 0.0 and side > 0.0:
								continue
							var hit: bool = await _attempt(diff, dist, ang * side, err * side, speed)
							n += 1
							ok += 1 if hit else 0
							var key := "%.1f" % dist
							by_dist[key] = by_dist.get(key, [0, 0])
							by_dist[key][0] += 1 if hit else 0
							by_dist[key][1] += 1
		var parts := []
		for k in by_dist:
			parts.append("%sm %d/%d" % [k, by_dist[k][0], by_dist[k][1]])
		print("POKE_EASE difficulty=%d scored %d/%d (%.0f%%)   by distance: %s" % [diff, ok, n, 100.0 * ok / n, ", ".join(parts)])
	get_tree().quit()


## One attempt: returns true if the server scored the poke.
func _attempt(diff: int, dist: float, ang_deg: float, err_deg: float, speed: float) -> bool:
	var server := RoomServer.new()
	server.dedicated = true
	server.send_fn = func(_pid, _m, _r): pass
	for pid in [11, 22]:
		server.handle(pid, {"t": "hello", "ver": RoomServer.PROTOCOL, "name": "P%d" % pid, "token": "tok_%d_xyz" % pid})
	server.handle(11, {"t": "create", "settings": {"bots": 0, "difficulty": diff, "powerups": 0}})
	server.handle(22, {"t": "join", "code": server.rooms.keys()[0]})
	var room = server.rooms.values()[0]
	room.phase = "playing"
	room.phase_end = server.now() + 600.0
	Game.room = {"settings": {"difficulty": diff}}
	var arena := FakeArena.new()
	arena.server = server
	add_child(arena)
	# victim at the origin facing -Z; attacker behind it (+Z side), rotated by ang around the victim
	var victim := _spawn(arena, int(server.peers[22].id), Player.Ctrl.BOT, "gwen")
	var attacker := _spawn(arena, int(server.peers[11].id), Player.Ctrl.LOCAL, "lou")
	arena.pids[victim] = 22
	arena.pids[attacker] = 11
	victim.teleport(Transform3D(Basis(), Vector3.ZERO))
	var a := deg_to_rad(ang_deg)
	var apos := Vector3(sin(a), 0, cos(a)) * dist
	attacker.teleport(Transform3D(Basis(), apos))
	var to_v := -apos.normalized()
	var aim_yaw := atan2(-to_v.x, -to_v.z) + deg_to_rad(err_deg)
	attacker.facing_yaw = aim_yaw
	var vb: FakeBrain = victim.brain
	vb.inp.move = Vector3(0, 0, -1) * speed
	var ab: FakeBrain = attacker.brain
	ab.inp.aim_yaw = aim_yaw
	for i in 12:                      # settle on the floor, let the victim get going
		await get_tree().physics_frame
	ab.once = {"poke": true}
	for i in 60:
		await get_tree().physics_frame
	var scored: bool = int(room.players[attacker.id].score) > 0
	arena.queue_free()
	await get_tree().process_frame
	return scored


func _spawn(arena: FakeArena, id: int, ctrl: int, ch: String) -> Player:
	var p := Player.new()
	p.arena = arena
	p.setup(id, {"name": ch, "char": ch}, ctrl)
	var b := FakeBrain.new()
	b.inp = {"move": Vector3.ZERO, "sprint": false, "jump": false, "crouch": false, "dodge": false, "poke": false,
		"feint": false, "use": false, "interact": false, "emote": -1, "ult": false, "block": false, "block_pressed": false}
	p.brain = b
	p.add_child(b)
	arena.add_child(p)
	arena.players.append(p)
	return p
