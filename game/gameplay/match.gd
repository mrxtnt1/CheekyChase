class_name Match
extends Node3D
## Client-side match: spawns player bodies, applies server events, renders pickups/banana peels,
## runs the Golden Finger cinematics, owns the local camera and HUD. Works the same offline, as the
## LAN host and as a client of a dedicated (browser-reachable) server.

signal match_finished(msg: Dictionary)

const ITEM_INFO := {
	"banana": {"name": "Banana", "desc": "Speed boost - and the peel becomes a trap", "color": Color(1.0, 0.86, 0.22)},
	"drink": {"name": "Fizz Energy Drink", "desc": "Full stamina that doesn't drain", "color": Color(0.25, 0.95, 0.75)},
	"chili": {"name": "Ghost Chili", "desc": "Longer, faster pokes", "color": Color(1.0, 0.25, 0.12)},
	"shield": {"name": "Bubble Shield", "desc": "Blocks every poke for a while", "color": Color(0.35, 0.65, 1.0)},
	"sneakers": {"name": "Rocket Sneakers", "desc": "Much faster running", "color": Color(1.0, 0.5, 0.12)},
	"chocolate": {"name": "Choco Bar", "desc": "Refill stamina, shake off slows, +meter", "color": Color(0.62, 0.38, 0.22)},
	"ice": {"name": "Ice Cube", "desc": "Chills every rival near you", "color": Color(0.6, 0.88, 1.0)},
	"star": {"name": "Golden Star", "desc": "+40% Golden Finger meter", "color": Color(1.0, 0.8, 0.15)},
}
const USE_SOUND := {"banana": "chomp", "drink": "fizz", "chili": "sizzle", "shield": "shield_up", "sneakers": "zap",
	"chocolate": "chomp", "ice": "ice_burst", "star": "star_chime"}

var level: Level
var players := {}            # id -> Player
var local_player: Player
var camera_rig: CameraRig
var hud: Node
var pickups := {}            # id -> {node, spot, kind, pos}
var bananas := {}            # id -> Node3D
var mode := "brawl"
var _pickup_req := {}
var _celebrating := false
var _cinematics: Array = []
var wild_kind := ""          # Wild Card event running now (server-announced): "" | bighead | moon | turbo
var wild_until := 0.0


func setup(p_level: Level) -> void:
	level = p_level
	name = "Match"


func _ready() -> void:
	camera_rig = CameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)
	Game.event.connect(_on_event)
	Game.room_updated.connect(_reconcile_players)
	Game.phase_changed.connect(_on_phase)
	Game.match_started.connect(_on_match_start)
	if not Game.match_info.is_empty():
		_on_match_start(Game.match_info)


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func get_players() -> Array:
	return players.values().filter(func(p): return p.visible)


func is_playing() -> bool:
	return Game.phase == "playing"


func input_blocked() -> bool:
	return Game.phase != "playing" or (hud and hud.has_method("is_blocking") and hud.is_blocking())


# ================================================================ spawning

func _on_match_start(msg: Dictionary) -> void:
	mode = str(msg.get("mode", "brawl"))
	_celebrating = false
	for id in pickups.keys():
		pickups[id].node.queue_free()
	pickups.clear()
	for id in bananas.keys():
		bananas[id].queue_free()
	bananas.clear()
	_reconcile_players()
	var spawns: Dictionary = msg.get("spawns", {})
	var resume: bool = msg.get("resume", false)
	for id in players:
		var p: Player = players[id]
		if not resume:
			p.item = ""
			p.powers.clear()
			p.golden = false
			p.bounty = false
			p.meter = 0
		if p.is_owned():
			if resume and int(id) == Game.my_id and msg.has("resume_pos"):
				p.teleport(Transform3D(Basis(), msg.resume_pos))
				p.item = str(msg.get("resume_item", ""))
			else:
				var si := int(spawns.get(id, spawns.get(str(id), 0)))
				p.teleport(level.spawn_points[si % level.spawn_points.size()])
			p.stamina = Player.STAMINA_MAX
			_send_respawn(p)
		p.set_frozen(Game.phase == "countdown")
	for pk in msg.get("pickups", []):
		_spawn_pickup(int(pk.id), int(pk.spot), str(pk.kind), false)
	for b in msg.get("bananas", []):
		_spawn_banana(int(b.id), b.pos, int(b.owner))
	wild_kind = str(msg.get("wild", ""))
	wild_until = float(msg.get("wild_until", 0.0))
	if hud:
		hud.on_match_start(msg)
		if wild_kind != "":
			hud.wild(wild_kind, wild_until)


func _reconcile_players() -> void:
	var seen := {}
	for info in Game.players.values():
		var id := int(info.id)
		seen[id] = true
		var owned: bool = int(info.pid) == Net.local_pid and Net.mode != "dedicated" and not info.get("away", false)
		var want_ctrl := Player.Ctrl.REMOTE
		if owned:
			want_ctrl = Player.Ctrl.BOT if info.bot else Player.Ctrl.LOCAL
		if players.has(id):
			var p: Player = players[id]
			if p.ctrl != want_ctrl:
				_set_ctrl(p, want_ctrl)
			_set_away(p, info.get("away", false))
			continue
		var np := _spawn_player(id, info, want_ctrl)
		_set_away(np, info.get("away", false))
	for id in players.keys():
		if not seen.has(id):
			if players[id] == local_player:
				local_player = null
			players[id].queue_free()
			players.erase(id)


func _set_away(p: Player, away: bool) -> void:
	# a disconnected player keeps their slot for a while (reconnection) but leaves the arena
	if p.visible == (not away):
		return
	p.visible = not away
	p.collision_layer = 0 if away else 2
	p.visual.rear_zone.monitorable = not away
	if not away and p.ctrl == Player.Ctrl.REMOTE:
		p._snapshots.clear()


func _spawn_player(id: int, info: Dictionary, ctrl: int) -> Player:
	var p := Player.new()
	p.arena = self
	p.setup(id, info, ctrl)
	add_child(p)
	players[id] = p
	if ctrl == Player.Ctrl.LOCAL:
		_make_local(p)
	elif ctrl == Player.Ctrl.BOT:
		p.brain = BotBrain.new(p, int(Game.room.get("settings", {}).get("difficulty", 1)))
		p.add_child(p.brain)
	var t: Transform3D = level.spawn_points[(id * 7) % level.spawn_points.size()]
	p.teleport(t)
	if ctrl != Player.Ctrl.REMOTE:
		_send_respawn(p)
	p.set_frozen(Game.phase != "playing")
	return p


func _make_local(p: Player) -> void:
	local_player = p
	p.camera_rig = camera_rig
	p._name_tag.visible = false
	camera_rig.attach(p)


func _set_ctrl(p: Player, ctrl: int) -> void:
	# host migration / reconnection: this machine adopts (or hands over) a body
	p.ctrl = ctrl
	if p.brain:
		p.brain.queue_free()
		p.brain = null
	if ctrl == Player.Ctrl.BOT:
		p.brain = BotBrain.new(p, int(Game.room.get("settings", {}).get("difficulty", 1)))
		p.add_child(p.brain)
		p.collision_mask = 1 | 4
		p._snapshots.clear()
	elif ctrl == Player.Ctrl.LOCAL:
		p.collision_mask = 1 | 4
		p._snapshots.clear()
		_make_local(p)
	elif ctrl == Player.Ctrl.REMOTE:
		p.collision_mask = 0
		if p == local_player:
			local_player = null


func respawn(p: Player) -> void:
	var t: Transform3D = level.spawn_points[randi() % level.spawn_points.size()]
	p.teleport(t)
	_send_respawn(p)
	Audio.play_at("slide_whistle_down", t.origin, -6.0)


func _send_respawn(p: Player) -> void:
	Net.send({"t": "state", "id": p.id, "p": p.global_position, "y": p.facing_yaw, "v": Vector3.ZERO, "f": 0, "a": 0,
		"q": p.action_seq, "qa": 0, "respawn": true})


## Teleport a stuck bot (last resort of the bot unstuck logic) and tell the server it was a respawn.
func unstick(p: Player, pos: Vector3) -> void:
	p.teleport(Transform3D(Basis(Vector3.UP, p.facing_yaw), pos))
	_send_respawn(p)
	Vfx.dust(self, pos, 1.0)


# ================================================================ player -> server requests

func request_tag(attacker: Player, victim: Player, vt: float, tip: Vector3, act: int) -> void:
	Net.send({"t": "tag", "a": attacker.id, "v": victim.id, "vt": vt, "ap": attacker.global_position, "tip": tip, "act": act})


func request_ult(attacker: Player, victim: Player, vt: float, act: int) -> void:
	Net.send({"t": "ult", "a": attacker.id, "v": victim.id, "vt": vt, "act": act})


## Golden Finger victim's answer: when Block was pressed (server clock), or -1 for "no block".
func request_ult_block(victim: Player, press_time: float) -> void:
	Net.send({"t": "ult_block", "v": victim.id, "pt": press_time})


func use_item(p: Player, _kind: String, pos: Vector3) -> void:
	Net.send({"t": "use", "a": p.id, "pos": pos})


func send_fx(p: Player, kind: String, x: int) -> void:
	if p.is_owned():
		Net.send({"t": "fx", "a": p.id, "k": kind, "x": x})


func check_pickups(p: Player) -> void:
	if p.item != "":
		return
	var t := Time.get_ticks_msec()
	for id in pickups:
		var pk: Dictionary = pickups[id]
		if not pk.node.collected and p.global_position.distance_to(pk.pos) < 1.3:
			if _pickup_req.get(id, 0) > t:
				continue
			_pickup_req[id] = t + 500
			Net.send({"t": "pickup", "a": p.id, "id": id, "sp": pk.pos})


func nearest_pickup(pos: Vector3, max_d: float):
	var best = null
	var bd := max_d
	for pk in pickups.values():
		if pk.node.collected:
			continue
		var d: float = pos.distance_to(pk.pos)
		if d < bd:
			bd = d
			best = pk.pos
	return best


## Wild Card event started ("" = it ended). Movement effects are read by Player each tick.
const WILD_TEXT := {
	"bighead": ["BIG HEAD MODE!", "Everyone's noggin just got huge"],
	"moon": ["MOON GRAVITY!", "Floaty jumps for everyone"],
	"turbo": ["TURBO TIME!", "Everybody's zooming"],
}


func _on_wild(kind: String, until: float) -> void:
	var was := wild_kind
	wild_kind = kind
	wild_until = until
	if kind != "":
		Audio.play("honk", -1.0)
		Audio.play("slide_whistle_up" if kind != "moon" else "whoosh_big", -3.0)
		if hud:
			hud.banner(WILD_TEXT[kind][0], "WILD CARD - " + WILD_TEXT[kind][1], Color(0.45, 0.85, 1.0))
			hud.feed("Wild card: %s" % WILD_TEXT[kind][0])
			hud.wild(kind, until)
	elif was != "":
		Audio.play("slide_whistle_down", -4.0)
		if hud:
			hud.wild("", 0.0)


## Gravity multiplier and extra speed while a Wild Card event runs (used by Player's movement).
func wild_gravity() -> float:
	return RoomServer.WILD_MOON_GRAVITY if wild_kind == "moon" else 1.0


func wild_speed() -> float:
	return RoomServer.WILD_TURBO_SPEED if wild_kind == "turbo" else 1.0


func _process(_dt: float) -> void:
	var hs := RoomServer.WILD_BIGHEAD_SCALE if wild_kind == "bighead" and Game.phase == "playing" else 1.0
	for p in players.values():
		if p.visual and p.visual.head_scaler:
			p.visual.head_scaler.target = hs
		if p.visual:
			p.visual.swell_target = float(Game.swell_by(p.id).size()) / RoomServer.SWELL_MAX


func _physics_process(_dt: float) -> void:
	# banana-peel trip detection for bodies this machine simulates
	if Game.phase != "playing":
		return
	for bid in bananas:
		var b: Node3D = bananas[bid]
		if b.get_meta("tripped", false):
			continue
		for p in players.values():
			if not p.is_owned() or not p.visible or p.state in [Player.St.RAGDOLL, Player.St.GETUP, Player.St.ULT]:
				continue
			if p.global_position.distance_to(b.global_position) < 0.75 and p.is_on_floor():
				if p.id == int(b.get_meta("owner")) and Time.get_ticks_msec() - int(b.get_meta("t")) < 1500:
					continue
				b.set_meta("tripped", true)
				Net.send({"t": "trip", "a": p.id, "id": bid})
				break


# ================================================================ server events

func _player(id) -> Player:
	return players.get(int(id), null)


func _is_local(p: Player) -> bool:
	return p != null and p == local_player


func _on_event(msg: Dictionary) -> void:
	match msg.t:
		"snap":
			var st := float(msg.st)
			for id in msg.ps:
				var p := _player(id)
				if p == null:
					continue
				var d: Array = msg.ps[id]
				if p.ctrl == Player.Ctrl.REMOTE:
					p.push_snapshot(st, d)
				elif d.size() > 7:
					p.meter = int(d[7])
		"tagged":
			_on_tagged(msg)
		"ult":
			_on_ult(msg)
		"ult_hit":
			_on_ult_result("hit", msg)
		"ult_blocked":
			_on_ult_result("blocked", msg)
		"ult_cancel":
			_on_ult_result("cancel", msg)
		"swell":
			_on_swell(msg)
		"guarded":
			var ga := _player(msg.a)
			var gv := _player(msg.v)
			if ga and ga.is_owned():
				ga.on_blocked(msg.dir)
			if gv:
				var seat := gv.visual.rear_zone_center()
				Vfx.impact(self, seat, Color(1.0, 0.6, 0.2))
				Audio.play_at("bonk", seat, -2.0, 1.1)
				Audio.play_at("boing", seat, -8.0, 1.2)
			if hud and _is_local(ga):
				hud.popup("GUARDED! They covered their behind!", Color(1.0, 0.6, 0.3))
			elif hud and _is_local(gv):
				hud.popup("BLOCKED! Nice guard!", Color(1.0, 0.75, 0.3))
		"ult_ready":
			var r := _player(msg.id)
			if r:
				r.meter = 100
				Vfx.pickup(self, r.global_position + Vector3.UP * 1.2, Color(1, 0.82, 0.2))
			if _is_local(r) and hud:
				hud.ult_ready()
		"ult_denied":
			var d := _player(msg.a)
			if _is_local(d) and hud:
				var why := {"meter": "Golden Finger isn't charged yet", "range": "Too far! Get within 4 m", "busy": "They're busy - try again in a moment",
					"self": "Pick someone else!"}
				hud.popup(str(why.get(str(msg.why), "Can't do that now")), Color(1, 0.6, 0.35), 1.0)
		"blocked":
			var a := _player(msg.a)
			if a and a.is_owned():
				a.on_blocked(msg.dir)
			if a:
				Audio.play_at("poke_blocked", a.global_position + Vector3.UP, -4.0)
				Audio.play_at("honk", a.global_position + Vector3.UP, -8.0, 0.9)
				if hud and _is_local(a):
					hud.popup("BLOCKED! Get behind them!", Color(1, 0.5, 0.4))
		"shielded":
			var a5 := _player(msg.a)
			var v5 := _player(msg.v)
			if a5 and a5.is_owned():
				a5.on_blocked(msg.dir)
			if v5:
				Vfx.impact(self, v5.global_position + Vector3.UP, Color(0.4, 0.7, 1.0))
				Audio.play_at("shield_block", v5.global_position + Vector3.UP, -2.0)
			if hud and _is_local(a5):
				hud.popup("BOUNCED off a Bubble Shield!", Color(0.5, 0.75, 1.0))
			elif hud and _is_local(v5):
				hud.popup("Shield saved you!", Color(0.5, 0.75, 1.0))
		"dodged":
			var v := _player(msg.v)
			if v:
				Audio.play_at("whoosh", v.global_position, -6.0, 1.3)
				if hud and _is_local(v):
					hud.popup("DODGED!", Color(0.5, 0.9, 1.0))
		"pickup_spawn":
			_spawn_pickup(int(msg.id), int(msg.spot), str(msg.kind), true)
		"picked":
			var id := int(msg.id)
			if pickups.has(id):
				var pk: Dictionary = pickups[id]
				pk.node.collect()
				Audio.play_at("powerup", pk.pos, -2.0)
				pickups.erase(id)
			var a2 := _player(msg.a)
			if a2 and a2.is_owned():
				a2.item = str(msg.kind)
			if hud and _is_local(a2):
				var info: Dictionary = ITEM_INFO.get(str(msg.kind), {"name": "?", "color": Color.WHITE})
				hud.popup("Got %s!  [%s] to use" % [info.name, Settings.binding_text("use_item")], info.color)
				Audio.play("vo_power_up", -4.0)
		"used":
			_on_used(msg)
		"banana":
			_spawn_banana(int(msg.id), msg.pos, int(msg.owner))
		"banana_gone":
			if bananas.has(int(msg.id)):
				bananas[int(msg.id)].queue_free()
				bananas.erase(int(msg.id))
		"tripped":
			var v2 := _player(msg.v)
			if bananas.has(int(msg.id)):
				bananas[int(msg.id)].queue_free()
				bananas.erase(int(msg.id))
			if v2:
				if v2.is_owned():
					v2.on_tripped()
				else:
					Audio.play_at("slide_whistle_up", v2.global_position, -2.0)
				if hud:
					hud.feed("%s slipped on %s's banana peel!" % [v2.display_name, Game.player_name(int(msg.owner))])
		"golden":
			for p in players.values():
				p.golden = p.id == int(msg.holder)
			var h := _player(msg.holder)
			if h:
				Audio.play_at("jingle_golden", h.global_position, -2.0)
				Vfx.pickup(self, h.global_position + Vector3.UP, Color(1, 0.8, 0.2))
				if hud:
					hud.feed("%s %s the Golden Sneakers!" % [h.display_name, "stole" if int(msg.get("from", -1)) >= 0 else "has"])
		"golden_point":
			if hud:
				hud.refresh_scores()
		"bounty":
			for p in players.values():
				p.bounty = p.id == int(msg.leader)
			var l := _player(msg.leader)
			if l and hud:
				hud.feed("%s now carries the bounty!" % l.display_name)
		"wild":
			_on_wild(str(msg.kind), float(msg.until))
		"double_time":
			Audio.play("vo_combo", -2.0)
			if hud:
				hud.banner("DOUBLE POINTS!", "Final 30 seconds - every poke counts twice", Color(1.0, 0.45, 0.75))
		"overtime":
			Audio.play("whistle", -2.0)
			if hud:
				hud.banner("SUDDEN DEATH!", "It's a tie - the next point wins", Color(1.0, 0.35, 0.25))
		"correct":
			var c := _player(msg.id)
			if c and c.is_owned():
				c.correct_position(msg.p)
		"late_join":
			_reconcile_players()
		"left":
			if hud:
				var reason := str(msg.get("reason", "left"))
				if reason == "timeout":
					hud.feed("%s lost connection" % str(msg.get("name", "A player")))
				elif reason != "removed":
					hud.feed("%s left the game" % str(msg.get("name", "A player")))
		"away":
			if hud:
				hud.feed("%s disconnected - holding their spot" % str(msg.get("name", "A player")))
		"back":
			if hud:
				hud.feed("%s reconnected" % str(msg.get("name", "A player")))
		"host":
			if hud and int(msg.pid) == Net.local_pid:
				hud.feed("You are now the room host")
		"fx":
			var a4 := _player(msg.a)
			if a4 == null or a4.is_owned():
				return
			match str(msg.k):
				"splat":
					Audio.play_at("wah_wah", a4.global_position, -6.0)
				"feint":
					Audio.play_at("whoosh", a4.global_position, -10.0, 1.3)
				"whiff":
					Audio.play_at("whoosh", a4.global_position, -12.0, 0.8)
				"emote":
					a4.visual.play(Player.EMOTES[clampi(int(msg.x), 0, Player.EMOTES.size() - 1)], 0.2)


func _on_used(msg: Dictionary) -> void:
	var a := _player(msg.a)
	var kind := str(msg.kind)
	var info: Dictionary = ITEM_INFO.get(kind, {"name": kind, "color": Color.WHITE})
	if a == null:
		return
	if a.is_owned():
		a.item = ""
	if msg.has("meter"):
		a.meter = int(msg.meter)
	var snd: String = USE_SOUND.get(kind, "pop")
	Audio.play_at(snd if Audio.BANK.has(snd) else "pop", a.global_position + Vector3.UP, 0.0)
	Vfx.pickup(self, a.global_position + Vector3.UP, info.color)
	match kind:
		"ice":
			Vfx.frost_burst(self, a.global_position + Vector3.UP * 0.5, Player.ULT_RANGE * 2.4)
			var hits: Array = msg.get("hit", [])
			for vid in hits:
				var v := _player(vid)
				if v:
					v.powers["slowed"] = float(msg.slow_until)
					if _is_local(v) and hud:
						hud.popup("BRRR! %s froze you!" % a.display_name, Color(0.6, 0.88, 1.0))
			if _is_local(a) and hud:
				hud.popup("Froze %d rival%s!" % [hits.size(), "" if hits.size() == 1 else "s"], info.color)
		"star":
			if _is_local(a) and hud:
				hud.popup("+40% Golden Finger!", info.color)
		"drink", "chocolate":
			a.powers[kind] = float(msg.until)
			if a.is_owned():
				a.stamina = Player.STAMINA_MAX
				a.exhausted = false
			if kind == "chocolate":
				a.powers.erase("slowed")
		_:
			a.powers[kind] = float(msg.until)
	if hud and _is_local(a) and not kind in ["ice", "star"]:
		hud.popup(str(info.name).to_upper() + "!", info.color, 0.8)


func _on_tagged(msg: Dictionary) -> void:
	var a := _player(msg.a)
	var v := _player(msg.v)
	if v == null or a == null:
		return
	var dir: Vector3 = msg.dir
	var big: bool = msg.get("big", false)
	if v.is_owned():
		v.on_tagged(dir, big, RoomServer.INVULN_AFTER_TAG)
	# the same reaction on every client: surprised face, "!" pop, funny sound, tiny poof at the seat
	v.visual.set_expression("surprised", true, 1.4)
	_exclaim(v)
	var seat := v.visual.rear_zone_center()
	Vfx.impact(self, seat, Color(1.0, 0.9, 0.45))
	Audio.play_at("poke_hit", seat, -2.0, 1.1)
	Audio.play_at(["slide_whistle_up", "honk", "yoink", "boing"][randi() % 4], v.global_position + Vector3.UP * 1.5, -1.0)
	if big:
		Audio.play_at("whoosh_big", v.global_position, -6.0)
	var pts := int(msg.pts)
	if a == local_player or v == local_player:
		camera_rig.add_trauma(0.3 if big else 0.2)
	if hud:
		var styles: Array = msg.get("styles", [])
		if a == local_player:
			var txt := "+%d  GOTCHA!" % pts
			if styles.has("sneaky"):
				txt = "+%d  SNEAK ATTACK!" % pts
			elif styles.has("runner"):
				txt = "+%d  CAUGHT 'EM RUNNING!" % pts
			elif styles.has("revenge"):
				txt = "+%d  REVENGE!" % pts
			elif styles.has("bounty"):
				txt = "+%d  BOUNTY CLAIMED!" % pts
			if int(msg.combo) >= 3:
				txt += "   COMBO x%d" % int(msg.combo)
				Audio.play("vo_combo", -4.0)
			if int(msg.mult) > 1:
				txt += "  (x%d)" % int(msg.mult)
			hud.popup(txt, Color(1, 0.85, 0.25), 1.3)
			Audio.play("ding_%d" % clampi(int(msg.combo), 1, 3), -4.0)
		elif v == local_player:
			hud.popup("YEEP! %s got you!" % a.display_name, Color(1, 0.45, 0.4))
		var streak := int(msg.get("streak", 0))
		var extra := "  (%d in a row!)" % streak if streak >= 3 else ""
		hud.feed("%s poked %s  +%d%s" % [a.display_name, v.display_name, pts, extra])
		hud.refresh_scores()


## A seat grew one size (a Golden Finger landed) or shrank (its owner got revenge).
func _on_swell(msg: Dictionary) -> void:
	var p := _player(msg.id)
	if p == null:
		return
	var n: int = msg.by.size()
	var other := Game.player_name(int(msg.other))
	var seat := p.visual.rear_zone_center()
	if msg.why == "hit":
		Audio.play_at("slide_whistle_up", seat, -3.0, 1.15 - 0.12 * n, 0.02)
		Audio.play_at("boing", seat, -6.0, 1.2 - 0.12 * n)
	else:
		Audio.play_at("slide_whistle_down", seat, -3.0, 1.0, 0.04)
		Vfx.impact(self, seat, Color(0.75, 0.95, 1.0))
	if hud == null:
		return
	if msg.why == "revenge":
		hud.feed("%s got revenge on %s and shrank %s" % [p.display_name, other, "back to normal" if n == 0 else "a size"])
	elif msg.why == "hit" and n == RoomServer.SWELL_MAX:
		hud.feed("%s's behind has reached maximum size!" % p.display_name)
	if _is_local(p):
		if msg.why == "hit":
			hud.popup("YOUR BEHIND IS HUGE!" if n == RoomServer.SWELL_MAX else "YOUR BEHIND IS SWELLING!", Color(1, 0.6, 0.35), 1.6)
		elif n == 0:
			hud.popup("REVENGE! Back to normal size!", Color(0.6, 1.0, 0.7), 1.4)
		else:
			hud.popup("REVENGE! One size smaller!", Color(0.6, 1.0, 0.7), 1.4)


func _on_ult(msg: Dictionary) -> void:
	var a := _player(msg.a)
	var v := _player(msg.v)
	if a == null or v == null:
		return
	var vpos: Vector3 = msg.pos
	var vyaw := float(msg.yaw)
	var window := float(msg.get("window", 0.3))
	var scene := int(msg.get("scene", 0))
	var faced := int(msg.get("faced", 0))
	if a.is_owned():
		a.begin_ult("a", float(msg.start), float(msg.dur), float(msg.impact), vpos, vyaw, window, scene)
	if v.is_owned():
		v.begin_ult("v", float(msg.start), float(msg.dur), float(msg.impact), vpos, vyaw, window, scene)
	# remote players' animation is driven by the network, but the cinematic scene picks their clips
	a.ult_scene = scene
	v.ult_scene = scene
	a.meter = 0
	var cine := UltCinematic.new()
	cine.setup(self, a, v, msg)
	add_child(cine)
	_cinematics = _cinematics.filter(func(c): return is_instance_valid(c))
	_cinematics.append(cine)
	if hud:
		hud.feed("%s unleashed the GOLDEN FINGER on %s!" % [a.display_name, v.display_name])
		if _is_local(v):
			hud.ult_qte_begin(float(msg.start), float(msg.impact), window, faced)


## Server ruling on a Golden Finger: "hit" (points land), "blocked" (the victim shoved it away) or
## "cancel" (someone left mid-finisher).
func _on_ult_result(outcome: String, msg: Dictionary) -> void:
	var a := _player(msg.a)
	var v := _player(msg.v)
	var dir: Vector3 = msg.get("dir", Vector3.ZERO)
	for p in [a, v]:
		if p and p.is_owned():
			p.ult_resolved(outcome, dir)
	if v and msg.has("meter"):
		v.meter = int(msg.meter)
	for c in _cinematics:
		if is_instance_valid(c) and c.a == a and c.v == v:
			c.resolve(outcome, msg)
	if hud == null:
		return
	if _is_local(v):
		hud.ult_qte_end(outcome)
	if a == null or v == null:
		return
	match outcome:
		"hit":
			hud.feed("%s GOLDEN FINGERED %s!  +%d / -%d" % [a.display_name, v.display_name, int(msg.gain), int(msg.loss)])
			hud.refresh_scores()
		"blocked":
			hud.feed("%s BLOCKED %s's Golden Finger!" % [v.display_name, a.display_name])


## Cartoon "!" that pops above a surprised character's head.
func _exclaim(p: Player) -> void:
	var l := Label3D.new()
	l.text = "!"
	l.font = load("res://assets/fonts/Bungee-Regular.ttf")
	l.font_size = 140
	l.pixel_size = 0.004
	l.outline_size = 28
	l.modulate = Color(1.0, 0.85, 0.2)
	l.outline_modulate = Color(0.1, 0.08, 0.08)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.position = Vector3(0.18, 2.25, 0)
	l.scale = Vector3.ONE * 0.2
	p.add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector3.ONE * 1.15, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector3.ONE, 0.08)
	tw.tween_interval(0.7)
	tw.tween_property(l, "modulate:a", 0.0, 0.25)
	tw.tween_callback(l.queue_free)


func _on_phase(phase: String) -> void:
	match phase:
		"countdown":
			for p in players.values():
				p.set_frozen(true)
		"playing":
			for p in players.values():
				p.set_frozen(false)
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if local_player and not (hud and hud.is_blocking()) else Input.mouse_mode
		"results":
			for p in players.values():
				p.set_frozen(true)
			_celebrate()


func _celebrate() -> void:
	if _celebrating:
		return
	_celebrating = true
	var res: Array = Game.last_results.get("standings", [])
	for i in res.size():
		var p := _player(res[i].id)
		if p == null:
			continue
		if i == 0:
			p.celebrate("dance")
			Vfx.confetti(self, p.global_position + Vector3.UP * 2.0)
		elif i == res.size() - 1 and res.size() > 2:
			p.celebrate("taunt_no")
		else:
			p.celebrate(["cheer", "flex", "fold_arms"][i % 3])
	if res.size() > 0 and local_player:
		var winner := _player(res[0].id)
		if winner:
			camera_rig.target = winner
			camera_rig.yaw = winner.facing_yaw + PI
			camera_rig.pitch = -0.15
			camera_rig.zoom = 3.4


# ================================================================ world objects

func _spawn_pickup(id: int, spot: int, kind: String, fresh: bool) -> void:
	if spot < 0 or spot >= level.pickup_spots.size() or not ITEM_INFO.has(kind):
		return
	if pickups.has(id):
		pickups[id].node.queue_free()
	var pos: Vector3 = level.pickup_spots[spot]
	var n := PickupVisual.new()
	add_child(n)
	n.global_position = pos
	n.setup(kind, ITEM_INFO[kind].color, fresh)
	pickups[id] = {"node": n, "spot": spot, "kind": kind, "pos": pos}
	if fresh:
		Audio.play_at("pop", pos + Vector3.UP * 0.6, -10.0, 1.3)


func _spawn_banana(id: int, pos: Vector3, owner: int) -> void:
	var b := Node3D.new()
	var model := PickupVisual.item_model("banana_peel")
	if model:
		b.add_child(model)
	add_child(b)
	# drop onto the ground
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP, pos - Vector3.UP * 4.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	b.global_position = hit.position if not hit.is_empty() else pos
	b.rotation.y = randf() * TAU
	b.scale = Vector3.ONE * 0.2
	b.create_tween().tween_property(b, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	b.set_meta("owner", owner)
	b.set_meta("t", Time.get_ticks_msec())
	bananas[id] = b
	Audio.play_at("splat_small" if Audio.BANK.has("splat_small") else "pop", b.global_position, -4.0)
