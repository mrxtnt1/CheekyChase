class_name RoomServer
extends RefCounted
## Authoritative game server logic: rooms, lobby, match flow, tag validation (lag compensated),
## scoring, power-ups, the Golden Finger ultimate, game modes, reconnection and anti-cheat.
## Transport-agnostic: Net forwards messages here and provides send callbacks. Runs inside a
## dedicated server (WebSocket, many rooms), a desktop listen-server host or offline training.
##
## Identity: every connection has a transport peer id (pid). Every player inside a room has a
## stable room-local player id (id, small integers) that survives reconnection; bots get ids too.

const PROTOCOL := 6
const MAX_PLAYERS := 5
const CODE_CHARS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const SNAP_RATE := 20.0
const HISTORY_SEC := 1.0
const COUNTDOWN := 4.0
const RESULTS_TIME := 14.0
const RECONNECT_GRACE := 45.0       # seconds a disconnected player's slot (score, meter) is kept
const LOBBY_IDLE_TIMEOUT := 1800.0
const TAG_TOLERANCE := 0.25        # extra metres allowed for latency between fingertip and rear zone
const TAG_COOLDOWN := 0.45
const INVULN_AFTER_TAG := 1.8
const STUN_AFTER_TAG := 0.55
## poke geometry, measured from the poke animation (tests/poke_test.gd): fingertip at contact sits
## ~0.42 m ahead of the attacker at ~0.9 m height; the victim's rear zone is 0.22 m behind its origin.
const POKE_TIP_FWD := 0.42
const POKE_TIP_UP := 0.9
const POKE_TIP_TOL := 0.45
const REAR_BACK := 0.22
const REAR_UP := 0.81
const REAR_ZONE_R := 0.17
const HAND_R := 0.06
const REWIND_MAX := 0.4
## How forgiving the poke is, by the room's difficulty (0 easy, 1 medium, 2 hard). Shared by the
## client (aim assist, hit check) and the server (validation), so both always agree.
##   assist  lock-on search range (m)        cone   how far off-centre a target can be (dot)
##   hand    extra fingertip hit radius (m)   window contact window end (poke animation seconds)
##   rear    "behind" if the victim's facing . (victim -> attacker) is below this (0 = exactly side-on)
##   face    the attacker must face the victim at least this much (dot)
##   lunge   lock-on glide speed (x sprint)   dist   server: furthest attacker -> victim distance (m)
##   whiff_stumble  a poke that hits nobody makes you stumble
## Humans use the room's row. Bots always use the hard row: their skill is scaled by BotBrain instead,
## so an easy room is easy for people without making the bots land more pokes.
const POKE_TUNING := [
	{"assist": 3.0, "cone": 0.0, "hand": 0.30, "window": 0.48, "rear": 0.25, "face": 0.0, "lunge": 1.6, "dist": 1.7, "whiff_stumble": false},
	{"assist": 2.6, "cone": 0.15, "hand": 0.22, "window": 0.44, "rear": -0.05, "face": 0.15, "lunge": 1.45, "dist": 1.5, "whiff_stumble": false},
	{"assist": 2.2, "cone": 0.25, "hand": 0.14, "window": 0.40, "rear": -0.12, "face": 0.25, "lunge": 1.3, "dist": 1.35, "whiff_stumble": true},
]
const REAR_MARGIN := 0.05           # server leeway on the rear / facing checks for latency
## ---- guard (hold Block to cover your seat): the client drains stamina and caps the hold; the server
## ignores a guard flag held longer than this, so a modified client cannot guard forever
const GUARD_MAX_SERVER := 4.5
const COMBO_WINDOW := 6.0
const BASE_SPEED_LIMIT := 11.5
const DOUBLE_TIME_LAST := 30.0      # final seconds where every poke scores double
const OVERTIME_MAX := 45.0          # sudden death length when the lead is tied at the buzzer

## ---- Golden Finger ultimate
const ULT_GAIN_PTS := 15           # the attacker scores +15
const ULT_LOSS_PTS := 10           # the victim loses 10 (never below 0)
const ULT_RANGE := 4.0
const ULT_DURATION := 3.0
## Two finisher cinematics, picked at random by the server so every client plays the same one:
## 0 "lick": licks the finger, then a jab at the seat of the pants; 1 "fingergun": both hands clasped
## finger-gun style, a lunge at the seat, and the victim rockets into the air (a longer cinematic).
## The impact moment is the same in both, so the block timing does not depend on the scene.
const ULT_SCENES := 2
const ULT_SCENE_DURATION := [3.0, 3.6]
## Test hook only (tests/autoplay.gd --ultcine=N): force the scene. -1 = random (always in real play).
static var debug_scene := -1
## Test hook only (tests/autoplay.gd --wild=KIND): force the Wild Card kind and start it within seconds.
static var debug_wild := ""
## Tests: people start the match this many sizes swollen, thanks to the first two bots.
static var debug_swell := 0
const ULT_IMPACT := 1.9            # seconds into the cinematic where the poke lands
## The victim can block the Golden Finger by pressing Block inside a short window just before the
## impact (by difficulty). One try only: pressing too early uses it up.
const ULT_BLOCK_WINDOW := [0.40, 0.30, 0.22]
## ...and every Golden Finger a player has already faced this match shrinks their next window
## (window = start * decay^faced, never below the floor). Harder rooms shrink it faster.
const ULT_BLOCK_DECAY := [0.88, 0.80, 0.72]
const ULT_BLOCK_FLOOR := [0.15, 0.10, 0.07]
## Every Golden Finger that lands puffs the victim's seat up one size. It never goes down by itself:
## only revenge on whoever did it helps (a poke takes one size off, a Golden Finger all of theirs).
const SWELL_MAX := 4
const ULT_BLOCK_LATE := 0.04       # grace after the impact moment
const ULT_RESOLVE_GRACE := 0.3     # if the victim's client never answers, the hit lands this long after impact
const ULT_BLOCK_LOCK := 0.9        # how long both stay locked after a block
const ULT_BLOCK_STUN := 1.6        # the blocked attacker is knocked down this long
const ULT_GAIN := {"tag": 18.0, "style": 4.0, "tagged": 6.0, "dodge": 9.0, "combo": 6.0, "streak": 10.0,
	"star": 40.0, "chocolate": 10.0, "passive": 0.25, "guard": 8.0, "ult_block": 30.0}

const MODES := ["brawl", "golden", "bounty", "finger", "chaos"]
const ITEMS := ["banana", "drink", "chili", "shield", "sneakers", "chocolate", "ice", "star"]
const ITEM_WEIGHT := {"banana": 1.0, "drink": 1.0, "chili": 0.9, "shield": 0.8, "sneakers": 1.0, "chocolate": 0.9, "ice": 0.7, "star": 0.5}
const ITEM_DURATION := {"banana": 6.0, "drink": 8.0, "chili": 10.0, "shield": 8.0, "sneakers": 10.0, "chocolate": 6.0}
## ---- Wild Card events: every so often the whole arena gets a short silly rule change (lobby option)
const WILD_KINDS := ["bighead", "moon", "turbo"]
const WILD_DURATION := 15.0
const WILD_FIRST := [30.0, 40.0]    # seconds into the match before the first one
const WILD_GAP := [40.0, 55.0]      # quiet time between events
const WILD_TURBO_SPEED := 1.35      # everyone's speed (the anti-cheat limit allows for it)
const WILD_MOON_GRAVITY := 0.45
const WILD_BIGHEAD_SCALE := 1.9
const ICE_RADIUS := 9.0
const ICE_SLOW := 4.0
## power-up frequency setting 0..3 -> [active pickups, respawn min, respawn max]
const PICKUP_RATES := [[0, 0.0, 0.0], [4, 22.0, 30.0], [6, 14.0, 22.0], [9, 7.0, 12.0]]
const SPAWN_COUNT := 12
const PICKUP_SPOT_COUNT := 16
const BOT_NAMES := ["Barry (bot)", "Brenda (bot)", "Boris (bot)", "Bea (bot)", "Bubba (bot)", "Bonnie (bot)"]

## flags bitfield shared with Player
const F_CROUCH := 1
const F_SLIDE := 2
const F_AIR := 4
const F_DODGE := 8
const F_SPRINT := 16
const F_STUN := 32
const F_RAGDOLL := 64
const F_INVULN := 128
const F_POKE := 256
const F_EMOTE := 512
const F_ULT := 1024
const F_GUARD := 2048

var send_fn: Callable        # (pid:int, msg:Dictionary, reliable:bool)
var drop_fn: Callable        # (pid:int) disconnect a misbehaving peer
## poke validation counters (diagnostics / tests): requests, accepted, and each rejection reason
var tag_stats := {"req": 0, "ok": 0, "dup_act": 0, "cooldown": 0, "not_poking": 0, "too_far": 0, "invuln": 0, "front": 0,
	"no_contact": 0, "tip_fixed": 0, "shielded": 0, "in_ult": 0, "guarded": 0}
var ult_stats := {"req": 0, "ok": 0, "not_ready": 0, "busy": 0, "too_far": 0, "dup_act": 0, "self": 0,
	"hit": 0, "blocked": 0, "block_miss": 0}
var rooms := {}              # code -> Room
var peers := {}              # pid -> {name, char, colors, room, id, token, rate, rate_t, hello, rtt}
var dedicated := false
var single_room_code := ""   # listen-server/offline host: only this room exists
var _snap_accum := 0.0
var _rng := RandomNumberGenerator.new()


class Room:
	var code := ""
	var host_pid := 0
	var players := {}        # id -> Dictionary
	var next_id := 1
	var order := 0
	var settings := {"mode": "brawl", "duration": 180, "bots": 0, "difficulty": 1, "powerups": 2, "max": 5, "public": false, "wild": true}
	var phase := "lobby"
	var phase_end := 0.0
	var match_start := 0.0
	var pickups := {}        # id -> {spot, kind, active, respawn_at}
	var next_pickup_id := 1
	var bananas := {}        # id -> {pos, owner, time}
	var next_banana_id := 1
	var golden_holder := -1
	var golden_tick := 0.0
	var bounty_leader := -1
	var last_results := []
	var match_number := 0
	var last_activity := 0.0
	var double_time := false
	var overtime := false
	var ults := []           # Golden Fingers waiting for their impact: {a, v, start, window, answered, missed}
	var wild_kind := ""      # Wild Card event running now ("" = none)
	var wild_until := 0.0
	var wild_next := 0.0
	var wild_last := ""


func _init() -> void:
	_rng.randomize()


## The poke tuning row for a room difficulty; bots always get the hard row (see POKE_TUNING).
static func poke_tuning(difficulty: int, bot := false) -> Dictionary:
	return POKE_TUNING[2 if bot else clampi(difficulty, 0, 2)]


## Block window for a victim who has already faced `faced` Golden Fingers this match.
static func ult_block_window(difficulty: int, faced := 0) -> float:
	var d := clampi(difficulty, 0, 2)
	return maxf(ULT_BLOCK_FLOOR[d], ULT_BLOCK_WINDOW[d] * pow(ULT_BLOCK_DECAY[d], maxi(faced, 0)))


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


# ================================================================ peers

func peer_connected(pid: int) -> void:
	peers[pid] = {"name": "Player", "char": CharacterDB.ORDER[0], "colors": {}, "room": "", "id": -1, "token": "", "rate": 0,
		"rate_t": now(), "hello": false, "rtt": 0.0}


func peer_disconnected(pid: int) -> void:
	if not peers.has(pid):
		return
	var pr: Dictionary = peers[pid]
	peers.erase(pid)
	var room: Room = rooms.get(pr.room, null)
	if room == null or not room.players.has(int(pr.id)):
		return
	var p: Dictionary = room.players[int(pr.id)]
	if p.pid != pid:
		return
	if pr.token != "" and not (room.code == single_room_code and not dedicated and pid == 1):
		# keep the slot: the player may come back with the same session token
		p.away = true
		p.away_t = now()
		p.pid = 0
		p.ready = false
		_broadcast(room, {"t": "away", "id": p.id, "name": p.name})
		_migrate_host_if_needed(room)
		_broadcast_room(room)
	else:
		_remove_player(room, p.id, "left")


func _send(pid: int, msg: Dictionary, reliable := true) -> void:
	if pid != 0 and send_fn.is_valid():
		send_fn.call(pid, msg, reliable)


func _broadcast(room: Room, msg: Dictionary, reliable := true, except := -1) -> void:
	var sent := {}
	for p in room.players.values():
		if p.bot or p.away:
			continue
		var pid: int = p.pid
		if pid == 0 or pid == except or sent.has(pid):
			continue
		sent[pid] = true
		_send(pid, msg, reliable)


func _error(pid: int, text: String, code := "") -> void:
	_send(pid, {"t": "error", "msg": text, "code": code})


# ================================================================ message entry

func handle(pid: int, msg) -> void:
	if typeof(msg) != TYPE_DICTIONARY or not msg.has("t") or typeof(msg.t) != TYPE_STRING:
		return
	if not peers.has(pid):
		peer_connected(pid)
	var pr: Dictionary = peers[pid]
	# rate limiting (a host sends its own state plus up to 4 bots at 20 Hz)
	var t := now()
	if t - pr.rate_t > 1.0:
		pr.rate_t = t
		pr.rate = 0
	pr.rate += 1
	if pr.rate > 400:
		if drop_fn.is_valid():
			drop_fn.call(pid)
		return
	if msg.t != "hello" and msg.t != "ping" and not pr.hello:
		return
	match msg.t:
		"hello": _on_hello(pid, msg)
		"ping":
			pr.rtt = clampf(float(msg.get("rtt", 0.0)), 0.0, 5.0)
			_send(pid, {"t": "pong", "ct": msg.get("ct", 0.0), "st": now()}, false)
		"create": _on_create(pid, msg)
		"join": _on_join(pid, msg)
		"quick": _on_quick(pid)
		"leave": _on_leave(pid)
		"profile": _on_profile(pid, msg)
		"ready": _on_ready(pid, msg)
		"settings": _on_settings(pid, msg)
		"start": _on_start(pid)
		"kick": _on_kick(pid, msg)
		"state": _on_state(pid, msg)
		"tag": _on_tag(pid, msg)
		"ult": _on_ult(pid, msg)
		"ult_block": _on_ult_block(pid, msg)
		"pickup": _on_pickup(pid, msg)
		"use": _on_use(pid, msg)
		"trip": _on_trip(pid, msg)
		"fx": _on_fx(pid, msg)
		"to_lobby": _on_to_lobby(pid)


func _room_of(pid: int) -> Room:
	if not peers.has(pid):
		return null
	return rooms.get(str(peers[pid].room), null)


## The player record this connection plays as (not bots), or {}.
func _self_player(room: Room, pid: int) -> Dictionary:
	if room == null or not peers.has(pid):
		return {}
	var id := int(peers[pid].id)
	if room.players.has(id) and room.players[id].pid == pid and not room.players[id].bot:
		return room.players[id]
	return {}


func _sanitize_name(n) -> String:
	var s := str(n).strip_edges().strip_escapes()
	var out := ""
	for ch in s:
		if ch.unicode_at(0) >= 32 and out.length() < 16:
			out += ch
	return out.strip_edges() if out.strip_edges() != "" else "Player"


## Display names are unique inside a room: a second "BigTater" becomes "BigTater 2".
func _unique_name(room: Room, base: String, self_id: int) -> String:
	var taken := {}
	for p in room.players.values():
		if p.id != self_id:
			taken[str(p.name).to_lower()] = true
	if not taken.has(base.to_lower()):
		return base
	var n := 2
	while true:
		var suffix := " %d" % n
		var cand := base.substr(0, 16 - suffix.length()) + suffix
		if not taken.has(cand.to_lower()):
			return cand
		n += 1
	return base


func _on_hello(pid: int, msg: Dictionary) -> void:
	var pr: Dictionary = peers[pid]
	if int(msg.get("ver", 0)) != PROTOCOL:
		_error(pid, "Version mismatch: server protocol %d, yours %d. Please refresh / update the game." % [PROTOCOL, int(msg.get("ver", 0))], "version")
		return
	pr.hello = true
	pr.name = _sanitize_name(msg.get("name", "Player"))
	pr.char = CharacterDB.resolve(str(msg.get("char", "")))
	pr.colors = _clean_colors(msg.get("colors", {}))
	pr.outfit = _clean_outfit(msg.get("outfit", {}))
	var tok := str(msg.get("token", ""))
	pr.token = tok.substr(0, 40) if tok.length() >= 8 else ""
	# reconnection: an away player with the same session token gets its slot back
	if pr.token != "":
		for room in rooms.values():
			for p in room.players.values():
				if p.away and str(p.token) == pr.token:
					_resume(pid, room, p)
					return
	_send(pid, {"t": "welcome", "pid": pid, "dedicated": dedicated, "st": now(), "room": single_room_code})


func _resume(pid: int, room: Room, p: Dictionary) -> void:
	var pr: Dictionary = peers[pid]
	p.pid = pid
	p.away = false
	pr.room = room.code
	pr.id = p.id
	p.last_state = 0.0
	p.history.clear()
	_send(pid, {"t": "welcome", "pid": pid, "dedicated": dedicated, "st": now(), "room": room.code, "resumed": true, "you": p.id})
	if room.host_pid == 0:
		room.host_pid = pid
	_sync_bots(room)
	_broadcast_room(room)
	_broadcast(room, {"t": "back", "id": p.id, "name": p.name}, true, pid)
	if room.phase in ["countdown", "playing"]:
		var m := _match_start_msg(room)
		m["resume"] = true
		m["resume_pos"] = p.pos
		m["resume_item"] = p.item
		_send(pid, m)


func _clean_colors(c) -> Dictionary:
	var out := {}
	if typeof(c) != TYPE_DICTIONARY:
		return out
	for k in ["top", "trim", "bottom", "shoes", "extra", "hair", "hat", "jacket", "skin"]:
		if c.has(k) and typeof(c[k]) == TYPE_STRING and Color.html_is_valid(c[k]):
			out[k] = c[k]
	return out


func _clean_outfit(o) -> Dictionary:
	var out := {}
	if typeof(o) != TYPE_DICTIONARY:
		return out
	for k in ["hat", "hair", "top", "jacket", "bottom", "shoes", "acc"]:
		if o.has(k):
			out[k] = clampi(int(o[k]), -1, 31)
	return out


func _new_code() -> String:
	while true:
		var s := ""
		for i in 4:
			s += CODE_CHARS[_rng.randi() % CODE_CHARS.length()]
		if not rooms.has(s):
			return s
	return "XXXX"


func _on_create(pid: int, msg: Dictionary) -> void:
	if _room_of(pid) != null:
		_on_leave(pid)
	if single_room_code != "" and rooms.has(single_room_code):
		_join_room(pid, rooms[single_room_code])
		return
	var room := Room.new()
	room.code = _new_code() if single_room_code == "" else single_room_code
	if single_room_code == "" and not dedicated:
		single_room_code = room.code
	room.host_pid = pid
	room.last_activity = now()
	_apply_settings(room, msg.get("settings", {}))
	room.settings.public = bool(msg.get("public", false)) and dedicated
	rooms[room.code] = room
	_join_room(pid, room)


func _on_join(pid: int, msg: Dictionary) -> void:
	var code := str(msg.get("code", "")).to_upper().strip_edges()
	if code == "" and single_room_code != "":
		code = single_room_code
	if not rooms.has(code):
		_error(pid, "Room %s not found. Check the code and try again." % code, "not_found")
		return
	var room: Room = rooms[code]
	if _humans(room, true).size() >= int(room.settings.max):
		_error(pid, "Room %s is full (%d/%d)." % [code, _humans(room, true).size(), room.settings.max], "full")
		return
	if _room_of(pid) == room:
		return
	if _room_of(pid) != null:
		_on_leave(pid)
	_join_room(pid, room)


## Play Online: join any public room with space, or open a new public one.
func _on_quick(pid: int) -> void:
	if not dedicated:
		_on_join(pid, {"code": single_room_code})
		return
	var best: Room = null
	for room in rooms.values():
		if room.settings.public and room.phase in ["lobby", "countdown", "playing"] and _humans(room, true).size() < int(room.settings.max):
			if best == null or _humans(room, true).size() > _humans(best, true).size():
				best = room
	if best:
		if _room_of(pid) != null:
			_on_leave(pid)
		_join_room(pid, best)
	else:
		_on_create(pid, {"settings": {"bots": 2}, "public": true})


func _join_room(pid: int, room: Room) -> void:
	var pr: Dictionary = peers[pid]
	pr.room = room.code
	room.order += 1
	var id := room.next_id
	room.next_id += 1
	var p := _new_player(id, pid, _unique_name(room, pr.name, id), pr.char, pr.colors, false, room.order)
	p.outfit = pr.get("outfit", {})
	p.token = pr.token
	room.players[id] = p
	pr.id = id
	if room.host_pid == 0 or not peers.has(room.host_pid):
		room.host_pid = pid
	room.last_activity = now()
	_send(pid, {"t": "you", "id": id})
	_sync_bots(room)
	_broadcast_room(room)
	if room.phase in ["countdown", "playing"]:
		# late join: spawn straight into the running match
		p.spawn = _rng.randi() % SPAWN_COUNT
		_send(pid, _match_start_msg(room))
		_broadcast(room, {"t": "late_join", "id": id, "spawn": p.spawn}, true, pid)


func _new_player(id: int, pid: int, name: String, ch: String, colors: Dictionary, bot: bool, order: int) -> Dictionary:
	return {
		"id": id, "pid": pid, "name": name, "char": ch, "colors": colors, "outfit": {}, "bot": bot, "ready": bot, "order": order,
		"token": "", "away": false, "away_t": 0.0,
		"score": 0, "tags": 0, "tagged": 0, "best_combo": 0, "combo": 0, "streak": 0, "last_tag": -99.0, "last_tagger": -1,
		"dodges": 0, "ults": 0, "blocks": 0, "ult_faced": 0, "swell": [], "guarding": false, "guard_since": 0.0, "items_used": 0, "meter": 0.0, "ult_until": 0.0, "ult_ready_sent": false,
		"invuln_until": 0.0, "stun_until": 0.0, "cooldown_until": 0.0, "item": "", "power": {},
		"pos": Vector3.ZERO, "yaw": 0.0, "vel": Vector3.ZERO, "flags": 0, "anim": 0, "seq": 0, "act": 0,
		"history": [], "last_state": 0.0, "violations": 0, "spawn": 0, "golden_time": 0.0, "styles": 0,
	}


func _humans(room: Room, include_away := false) -> Array:
	return room.players.values().filter(func(p): return not p.bot and (include_away or not p.away))


func _bots(room: Room) -> Array:
	return room.players.values().filter(func(p): return p.bot)


func _sync_bots(room: Room) -> void:
	# keep humans + bots <= MAX_PLAYERS, matching the requested bot count
	var want := clampi(int(room.settings.bots), 0, MAX_PLAYERS - 1)
	want = mini(want, MAX_PLAYERS - _humans(room, true).size())
	var bots := _bots(room)
	while bots.size() > want:
		var b: Dictionary = bots.pop_back()
		room.players.erase(b.id)
		_broadcast(room, {"t": "left", "id": b.id, "reason": "removed", "name": b.name})
		_swell_forget(room, b.id)
	var used := room.players.values().map(func(b): return str(b.name))
	while bots.size() < want:
		var name := ""
		for n in BOT_NAMES:
			if not n in used:
				name = n
				break
		used.append(name)
		var ch: String = CharacterDB.ORDER[_rng.randi() % CharacterDB.ORDER.size()]
		room.order += 1
		var id := room.next_id
		room.next_id += 1
		var b := _new_player(id, room.host_pid, name, ch, {}, true, room.order)
		room.players[id] = b
		bots.append(b)
	for b in bots:
		b.pid = room.host_pid


func _remove_player(room: Room, id: int, reason: String) -> void:
	if not room.players.has(id):
		return
	var pname: String = room.players[id].name
	var ppid: int = room.players[id].pid
	room.players.erase(id)
	if peers.has(ppid) and int(peers[ppid].id) == id:
		peers[ppid].room = ""
		peers[ppid].id = -1
	_broadcast(room, {"t": "left", "id": id, "reason": reason, "name": pname})
	_swell_forget(room, id)
	if room.golden_holder == id:
		room.golden_holder = -1
		_assign_golden(room)
	if _humans(room, true).is_empty():
		rooms.erase(room.code)
		return
	_migrate_host_if_needed(room)
	_sync_bots(room)
	_broadcast_room(room)
	if room.phase in ["countdown", "playing"] and room.players.size() < 2:
		_end_match(room, "not_enough_players")


## Host migration: the longest-standing connected human becomes host and adopts the bots.
func _migrate_host_if_needed(room: Room) -> void:
	var host_ok := false
	for p in _humans(room):
		if p.pid == room.host_pid:
			host_ok = true
	if host_ok:
		return
	var humans := _humans(room)
	if humans.is_empty():
		room.host_pid = 0
		_sync_bots(room)
		return
	humans.sort_custom(func(a, b): return a.order < b.order)
	room.host_pid = humans[0].pid
	_sync_bots(room)
	_broadcast(room, {"t": "host", "pid": room.host_pid, "id": humans[0].id})


func _on_leave(pid: int) -> void:
	var room := _room_of(pid)
	if room == null:
		return
	var p := _self_player(room, pid)
	peers[pid].room = ""
	peers[pid].id = -1
	if not p.is_empty():
		_remove_player(room, p.id, "left")


func _on_kick(pid: int, msg: Dictionary) -> void:
	var room := _room_of(pid)
	if room == null or room.host_pid != pid:
		return
	var id := int(msg.get("id", -1))
	if not room.players.has(id) or room.players[id].bot or room.players[id].pid == pid:
		return
	var kpid: int = room.players[id].pid
	_send(kpid, {"t": "kicked"})
	_remove_player(room, id, "kicked")


func _on_profile(pid: int, msg: Dictionary) -> void:
	var pr: Dictionary = peers[pid]
	if msg.has("name"):
		pr.name = _sanitize_name(msg.name)
	if msg.has("char") and str(msg.char) in CharacterDB.ORDER:
		pr.char = str(msg.char)
	if msg.has("colors"):
		pr.colors = _clean_colors(msg.colors)
	if msg.has("outfit"):
		pr.outfit = _clean_outfit(msg.outfit)
	var room := _room_of(pid)
	var p := _self_player(room, pid)
	if not p.is_empty() and room.phase in ["lobby", "results"]:
		p.name = _unique_name(room, pr.name, p.id)
		p.char = pr.char
		p.colors = pr.colors
		p.outfit = pr.get("outfit", {})
		_broadcast_room(room)


func _on_ready(pid: int, msg: Dictionary) -> void:
	var room := _room_of(pid)
	var p := _self_player(room, pid)
	if not p.is_empty():
		p.ready = bool(msg.get("v", true))
		_broadcast_room(room)


func _apply_settings(room: Room, s) -> void:
	if typeof(s) != TYPE_DICTIONARY:
		return
	if s.has("mode") and str(s.mode) in MODES:
		room.settings.mode = str(s.mode)
	if s.has("duration"):
		room.settings.duration = clampi(int(s.duration), 60, 600)
	if s.has("bots"):
		room.settings.bots = clampi(int(s.bots), 0, MAX_PLAYERS - 1)
	if s.has("difficulty"):
		room.settings.difficulty = clampi(int(s.difficulty), 0, 2)
	if s.has("wild"):
		room.settings.wild = bool(s.wild)
	if s.has("powerups"):
		# accepts the legacy bool or a 0..3 frequency (off / low / normal / high)
		room.settings.powerups = (2 if s.powerups else 0) if typeof(s.powerups) == TYPE_BOOL else clampi(int(s.powerups), 0, 3)
	if s.has("max"):
		room.settings.max = clampi(int(s.max), 2, MAX_PLAYERS)


func _on_settings(pid: int, msg: Dictionary) -> void:
	var room := _room_of(pid)
	if room == null or room.host_pid != pid or room.phase != "lobby":
		return
	_apply_settings(room, msg.get("settings", {}))
	_sync_bots(room)
	_broadcast_room(room)


func room_info(room: Room) -> Dictionary:
	var ps := []
	for p in room.players.values():
		var ping := 0
		if peers.has(p.pid) and not p.bot:
			ping = int(float(peers[p.pid].rtt) * 1000.0)
		ps.append({"id": p.id, "pid": p.pid, "name": p.name, "char": p.char, "colors": p.colors, "outfit": p.outfit, "bot": p.bot,
			"ready": p.ready, "score": p.score, "tags": p.tags, "tagged": p.tagged, "order": p.order, "away": p.away,
			"ping": ping, "meter": int(p.meter), "swell": p.swell.duplicate()})
	ps.sort_custom(func(a, b): return a.order < b.order)
	var host_id := -1
	for p in room.players.values():
		if not p.bot and p.pid == room.host_pid:
			host_id = p.id
	return {"t": "room", "code": room.code, "host": room.host_pid, "host_id": host_id, "players": ps, "settings": room.settings,
		"phase": room.phase, "phase_end": room.phase_end, "golden": room.golden_holder, "bounty": room.bounty_leader,
		"dedicated": dedicated}


func _broadcast_room(room: Room) -> void:
	_broadcast(room, room_info(room))


# ================================================================ match flow

func _on_start(pid: int) -> void:
	var room := _room_of(pid)
	if room == null or room.host_pid != pid:
		return
	if room.phase != "lobby" and room.phase != "results":
		return
	if room.players.values().filter(func(p): return not p.away).size() < 2:
		_error(pid, "You need at least 2 players. Add a bot or invite a friend!", "players")
		return
	for p in _humans(room):
		if p.pid != room.host_pid and not p.ready:
			_error(pid, "Waiting for everyone to be ready.", "ready")
			return
	_start_match(room)


func _start_match(room: Room) -> void:
	room.match_number += 1
	room.phase = "countdown"
	room.match_start = now() + COUNTDOWN
	room.phase_end = room.match_start
	room.pickups.clear()
	room.bananas.clear()
	room.golden_holder = -1
	room.bounty_leader = -1
	room.double_time = false
	room.overtime = false
	room.ults.clear()
	room.wild_kind = ""
	room.wild_until = 0.0
	room.wild_last = ""
	var spawns := range(SPAWN_COUNT)
	spawns.shuffle()
	var i := 0
	for p in room.players.values():
		for k in ["score", "tags", "tagged", "combo", "best_combo", "styles", "streak", "dodges", "ults", "blocks", "items_used", "ult_faced"]:
			p[k] = 0
		p.swell = []
		p.guarding = false
		p.meter = 0.0
		p.ult_until = 0.0
		p.ult_ready_sent = false
		p.last_tag = -99.0
		p.last_tagger = -1
		p.item = ""
		p.power = {}
		p.invuln_until = 0.0
		p.stun_until = 0.0
		p.golden_time = 0.0
		p.history.clear()
		p.last_state = 0.0
		p.spawn = spawns[i % spawns.size()]
		i += 1
	if debug_swell > 0:
		var bots: Array = room.players.values().filter(func(q): return q.bot).map(func(q): return q.id)
		for p in room.players.values():
			for n in (mini(debug_swell, SWELL_MAX) if not p.bot and not bots.is_empty() else 0):
				p.swell.append(bots[n % mini(2, bots.size())])
	_broadcast(room, _match_start_msg(room))
	_broadcast_room(room)


func _match_start_msg(room: Room) -> Dictionary:
	var sp := {}
	for p in room.players.values():
		sp[p.id] = p.spawn
	# active pickups and peels, so a late joiner or a reconnecting player sees the same arena
	var pk := []
	for id in room.pickups:
		if room.pickups[id].active:
			pk.append({"id": id, "spot": room.pickups[id].spot, "kind": room.pickups[id].kind})
	var bn := []
	for id in room.bananas:
		bn.append({"id": id, "pos": room.bananas[id].pos, "owner": room.bananas[id].owner})
	return {"t": "match_start", "spawns": sp, "mode": room.settings.mode, "duration": room.settings.duration,
		"start": room.match_start, "end": room.phase_end if room.phase == "playing" else room.match_start + float(room.settings.duration),
		"match": room.match_number, "phase": room.phase, "double_time": room.double_time, "overtime": room.overtime,
		"pickups": pk, "bananas": bn, "wild": room.wild_kind, "wild_until": room.wild_until}


func _pickup_rate(room: Room) -> Array:
	var f: int = 3 if room.settings.mode == "chaos" else int(room.settings.powerups)
	return PICKUP_RATES[clampi(f, 0, 3)]


func _begin_play(room: Room) -> void:
	room.phase = "playing"
	room.phase_end = room.match_start + float(room.settings.duration)
	_broadcast(room, {"t": "phase", "phase": "playing", "end": room.phase_end})
	var rate := _pickup_rate(room)
	if int(rate[0]) > 0:
		var spots := range(PICKUP_SPOT_COUNT)
		spots.shuffle()
		for k in mini(int(rate[0]), spots.size()):
			_spawn_pickup(room, spots[k])
	if room.settings.mode == "golden":
		_assign_golden(room)
	room.wild_next = now() + (3.0 if debug_wild != "" else _rng.randf_range(WILD_FIRST[0], WILD_FIRST[1]))


func _pick_item_kind() -> String:
	var total := 0.0
	for k in ITEMS:
		total += float(ITEM_WEIGHT[k])
	var r := _rng.randf() * total
	for k in ITEMS:
		r -= float(ITEM_WEIGHT[k])
		if r <= 0.0:
			return k
	return ITEMS[0]


func _spawn_pickup(room: Room, spot: int) -> void:
	var id := room.next_pickup_id
	room.next_pickup_id += 1
	var kind := _pick_item_kind()
	room.pickups[id] = {"spot": spot, "kind": kind, "active": true, "respawn_at": 0.0}
	_broadcast(room, {"t": "pickup_spawn", "id": id, "spot": spot, "kind": kind})


func _assign_golden(room: Room) -> void:
	if room.settings.mode != "golden" or room.phase != "playing" or room.players.is_empty():
		return
	# give the golden sneakers to the lowest scorer (comeback mechanic)
	var ps := room.players.values().filter(func(p): return not p.away)
	if ps.is_empty():
		return
	ps.sort_custom(func(a, b): return a.score < b.score)
	room.golden_holder = ps[0].id
	room.golden_tick = now()
	_broadcast(room, {"t": "golden", "holder": room.golden_holder, "from": -1})


## Returns [leader_id, tied] for the current top score.
func _leader(room: Room) -> Array:
	var best := -1
	var best_score := -1
	var tie := false
	for p in room.players.values():
		if p.score > best_score:
			best_score = p.score
			best = p.id
			tie = false
		elif p.score == best_score:
			tie = true
	return [best, tie]


func _end_match(room: Room, reason := "time") -> void:
	if room.phase == "results" or room.phase == "lobby":
		return
	# a Golden Finger already on its way when the buzzer goes still lands (unless it was blocked)
	for u in room.ults.duplicate():
		_resolve_ult_hit(room, u, false)
	room.phase = "results"
	room.phase_end = now() + RESULTS_TIME
	var standings := []
	for p in room.players.values():
		standings.append({"id": p.id, "name": p.name, "char": p.char, "score": p.score, "tags": p.tags, "tagged": p.tagged,
			"best_combo": p.best_combo, "styles": p.styles, "bot": p.bot, "golden_time": snappedf(p.golden_time, 0.1),
			"dodges": p.dodges, "ults": p.ults, "blocks": p.blocks, "items": p.items_used})
	standings.sort_custom(func(a, b): return a.score > b.score or (a.score == b.score and a.tags > b.tags))
	room.last_results = standings
	for p in room.players.values():
		if not p.bot:
			p.ready = false
	_broadcast(room, {"t": "results", "standings": standings, "reason": reason, "end": room.phase_end})
	_broadcast_room(room)


func _on_to_lobby(pid: int) -> void:
	var room := _room_of(pid)
	if room and room.host_pid == pid and room.phase == "results":
		room.phase = "lobby"
		_broadcast_room(room)


# ================================================================ gameplay messages

## The player (own or a bot this connection simulates) addressed by a gameplay message.
func _controlled(room: Room, pid: int, id: int) -> Dictionary:
	if not room.players.has(id):
		return {}
	var p: Dictionary = room.players[id]
	if p.pid != pid or p.away:
		return {}
	return p


func _speed_limit(p: Dictionary, t: float, room: Room = null) -> float:
	var lim := BASE_SPEED_LIMIT
	if room and room.wild_kind == "turbo":
		lim *= WILD_TURBO_SPEED
	if p.power.get("sneakers", 0.0) > t:
		lim *= 1.35
	if p.power.get("banana", 0.0) > t:
		lim *= 1.18
	if p.power.get("drink", 0.0) > t:
		lim *= 1.05
	return lim


func _on_state(pid: int, msg: Dictionary) -> void:
	var room := _room_of(pid)
	if room == null:
		return
	var p := _controlled(room, pid, int(msg.get("id", -1)))
	if p.is_empty():
		return
	var pos = msg.get("p", Vector3.ZERO)
	if typeof(pos) != TYPE_VECTOR3 or not pos.is_finite():
		return
	var t := now()
	# --- anti-cheat: horizontal speed sanity check (teleports / speed hacks). The Golden Finger
	# cinematic legitimately snaps the attacker behind the victim, so it is exempt while active.
	if p.last_state > 0.0 and room.phase == "playing" and not msg.get("respawn", false) and t > float(p.ult_until) + 0.3:
		var dt := clampf(t - p.last_state, 0.02, 1.0)
		var d := Vector2(pos.x - p.pos.x, pos.z - p.pos.z).length()
		var allowed := _speed_limit(p, t, room) * dt * 1.6 + 1.2
		if p.flags & F_RAGDOLL or int(msg.get("f", 0)) & F_RAGDOLL:
			allowed += 6.0
		if d > allowed:
			p.violations += 1
			_send(pid, {"t": "correct", "id": p.id, "p": p.pos})
			if p.violations > 40 and not p.bot and drop_fn.is_valid():
				drop_fn.call(pid)
			return
		p.violations = maxi(0, p.violations - 1) if d < allowed * 0.5 else p.violations
	if pos.y < -30.0:
		pos = p.pos
	p.pos = pos
	p.yaw = float(msg.get("y", 0.0))
	var v = msg.get("v", Vector3.ZERO)
	p.vel = v if typeof(v) == TYPE_VECTOR3 and v.is_finite() else Vector3.ZERO
	p.flags = int(msg.get("f", 0))
	# guard: honoured only for one continuous hold of GUARD_MAX_SERVER seconds (the client caps it lower)
	if p.flags & F_GUARD:
		if not p.guarding:
			p.guarding = true
			p.guard_since = t
		elif t - float(p.guard_since) > GUARD_MAX_SERVER:
			p.flags &= ~F_GUARD
	else:
		p.guarding = false
	p.anim = int(msg.get("a", 0))
	p.seq = int(msg.get("q", 0))
	p.act = int(msg.get("qa", 0))
	p.last_state = t
	if p.flags & F_POKE:
		p.poke_flag_time = t
	if p.flags & F_CROUCH:
		p.crouch_time = t
	p.history.append([t, pos, p.yaw, p.flags])
	while p.history.size() > 0 and t - p.history[0][0] > HISTORY_SEC:
		p.history.pop_front()


func _rewind(p: Dictionary, t: float) -> Array:
	var h: Array = p.history
	if h.is_empty():
		return [p.pos, p.yaw, p.flags]
	if t <= h[0][0]:
		return [h[0][1], h[0][2], h[0][3]]
	for i in range(h.size() - 1, -1, -1):
		if h[i][0] <= t:
			if i == h.size() - 1:
				return [h[i][1], h[i][2], h[i][3]]
			var a: Array = h[i]
			var b: Array = h[i + 1]
			var k: float = (t - float(a[0])) / maxf(0.0001, float(b[0]) - float(a[0]))
			return [(a[1] as Vector3).lerp(b[1], k), lerp_angle(a[2], b[2], k), a[3]]
	return [p.pos, p.yaw, p.flags]


func _meter_mult(room: Room) -> float:
	return 2.5 if room.settings.mode == "finger" else 1.0


func _add_meter(room: Room, p: Dictionary, amount: float) -> void:
	if p.away or room.phase != "playing":
		return
	p.meter = clampf(float(p.meter) + amount * _meter_mult(room), 0.0, 100.0)
	if p.meter >= 100.0 and not p.ult_ready_sent:
		p.ult_ready_sent = true
		_broadcast(room, {"t": "ult_ready", "id": p.id})


func _on_tag(pid: int, msg: Dictionary) -> void:
	var room := _room_of(pid)
	if room == null or room.phase != "playing":
		return
	var t := now()
	var a := _controlled(room, pid, int(msg.get("a", -1)))
	var vid := int(msg.get("v", -1))
	if a.is_empty() or not room.players.has(vid) or vid == a.id:
		return
	var v: Dictionary = room.players[vid]
	# one scoring attempt per poke action: the client's action id must be new
	var act := int(msg.get("act", -1))
	if act == int(a.get("last_poke_act", -2)):
		tag_stats.dup_act += 1
		return
	a.last_poke_act = act
	tag_stats.req += 1
	if t < a.cooldown_until or t < a.stun_until:
		tag_stats.cooldown += 1
		return
	if t < float(a.ult_until) or t < float(v.ult_until) or v.away:
		tag_stats.in_ult += 1
		return
	a.cooldown_until = t + TAG_COOLDOWN
	# the attacker must actually be performing the poke (flag seen in its recent state stream)
	if t - float(a.get("poke_flag_time", -99.0)) > 1.0:
		tag_stats.not_poking += 1
		return
	# lag compensation: evaluate the victim where the attacker saw it
	var vt := clampf(float(msg.get("vt", t)), t - REWIND_MAX, t)
	var rw := _rewind(v, vt)
	var vpos: Vector3 = rw[0]
	var vyaw: float = rw[1]
	var vflags: int = rw[2]
	var ap = msg.get("ap", a.pos)
	if typeof(ap) != TYPE_VECTOR3 or not ap.is_finite() or ap.distance_to(a.pos) > 2.5:
		ap = a.pos
	var ayaw: float = a.yaw
	var afwd := Vector3(-sin(ayaw), 0, -cos(ayaw))
	var vfwd := Vector3(-sin(vyaw), 0, -cos(vyaw))
	var ext: bool = a.power.get("chili", 0.0) > t
	var tune := poke_tuning(int(room.settings.difficulty), bool(a.bot))
	# fingertip sanity: it must be near where the poke animation puts the hand (anti-cheat)
	var expected_tip: Vector3 = ap + afwd * POKE_TIP_FWD + Vector3.UP * POKE_TIP_UP
	var tip = msg.get("tip", expected_tip)
	if typeof(tip) != TYPE_VECTOR3 or not tip.is_finite() or tip.distance_to(expected_tip) > POKE_TIP_TOL + (0.4 if ext else 0.0):
		tag_stats.tip_fixed += 1
		tip = expected_tip
	var to_v := Vector3(vpos.x - ap.x, 0, vpos.z - ap.z)
	var dist := to_v.length()
	to_v = to_v.normalized() if dist > 0.001 else afwd
	if dist > float(tune.dist) + (0.45 if ext else 0.0) or absf(vpos.y - ap.y) > 1.2:
		tag_stats.too_far += 1
		return
	if t < v.invuln_until or t < v.stun_until or (vflags & (F_DODGE | F_RAGDOLL | F_INVULN)) != 0:
		tag_stats.invuln += 1
		if vflags & F_DODGE:
			v.dodges += 1
			_add_meter(room, v, ULT_GAIN.dodge)
		_broadcast(room, {"t": "dodged", "a": a.id, "v": vid})
		return
	if v.power.get("shield", 0.0) > t:
		tag_stats.shielded += 1
		_broadcast(room, {"t": "shielded", "a": a.id, "v": vid, "dir": to_v})
		a.stun_until = t + 0.6
		return
	# position: the attacker must be in the victim's rear arc and facing the victim
	var behind := vfwd.dot(-to_v) < float(tune.rear) + REAR_MARGIN
	var facing := afwd.dot(to_v) > float(tune.face) - REAR_MARGIN
	if not behind or not facing:
		tag_stats.front += 1
		_broadcast(room, {"t": "blocked", "a": a.id, "v": vid, "dir": to_v})
		a.stun_until = t + 0.5
		return
	# contact: fingertip inside the victim's (rewound) rear target zone, with a lag tolerance
	var rear_center: Vector3 = vpos - vfwd * REAR_BACK + Vector3.UP * REAR_UP
	if tip.distance_to(rear_center) > REAR_ZONE_R + HAND_R + float(tune.hand) + TAG_TOLERANCE + (0.15 if ext else 0.0):
		tag_stats.no_contact += 1
		return
	# guard: the victim was covering their seat (as the attacker saw it) -> the poke bounces off
	if vflags & F_GUARD:
		tag_stats.guarded += 1
		v.blocks += 1
		a.stun_until = t + 0.6
		_add_meter(room, v, ULT_GAIN.guard)
		_broadcast(room, {"t": "guarded", "a": a.id, "v": vid, "dir": to_v})
		return
	tag_stats.ok += 1
	_score_tag(room, a, v, to_v, t)


func _score_tag(room: Room, a: Dictionary, v: Dictionary, dir: Vector3, t: float) -> void:
	var styles := []
	var pts := 1
	if t - float(a.get("crouch_time", -99.0)) < 1.2:
		styles.append("sneaky")
	if int(v.flags) & F_SPRINT:
		styles.append("runner")
	if a.last_tagger == v.id and t - float(a.get("last_tagged_time", -99.0)) < 10.0:
		styles.append("revenge")
	pts += styles.size()
	# combo: consecutive tags within the window; streak: tags without being tagged
	if t - a.last_tag < COMBO_WINDOW:
		a.combo += 1
	else:
		a.combo = 1
	a.best_combo = maxi(a.best_combo, a.combo)
	if a.combo >= 3:
		pts += 1
		styles.append("combo")
	a.streak += 1
	v.streak = 0
	var mult := 1
	if room.double_time:
		mult *= 2
	var mode: String = room.settings.mode
	var golden_steal := false
	if mode == "golden":
		if room.golden_holder == a.id:
			mult *= 2
		elif room.golden_holder == v.id:
			golden_steal = true
			pts += 1
	elif mode == "bounty":
		if room.bounty_leader == v.id and v.score > 0:
			pts += 2
			styles.append("bounty")
	var total := pts * mult
	a.score += total
	a.tags += 1
	a.styles += styles.size()
	a.last_tag = t
	v.tagged += 1
	v.combo = 0
	v.last_tagger = a.id
	v.last_tagged_time = t
	var big: bool = a.combo >= 3 or styles.size() > 0 or golden_steal
	v.invuln_until = t + INVULN_AFTER_TAG
	v.stun_until = t + STUN_AFTER_TAG
	_add_meter(room, a, ULT_GAIN.tag + ULT_GAIN.style * styles.size() + (ULT_GAIN.combo if a.combo >= 2 else 0.0)
		+ (ULT_GAIN.streak if a.streak >= 3 else 0.0))
	_add_meter(room, v, ULT_GAIN.tagged)
	_broadcast(room, {"t": "tagged", "a": a.id, "v": v.id, "pts": total, "mult": mult, "styles": styles, "combo": a.combo,
		"streak": a.streak, "dir": dir, "big": big, "score": a.score, "vscore": v.score, "tags": a.tags})
	_swell_revenge(room, a, v.id, false)
	if golden_steal:
		room.golden_holder = a.id
		room.golden_tick = t
		_broadcast(room, {"t": "golden", "holder": a.id, "from": v.id})
	_after_score(room)


func _after_score(room: Room) -> void:
	_update_bounty(room)
	if room.overtime:
		var l := _leader(room)
		if not l[1]:
			_end_match(room, "sudden_death")


func _update_bounty(room: Room) -> void:
	if room.settings.mode != "bounty":
		return
	var l := _leader(room)
	var leader: int = -1 if l[1] or room.players.get(l[0], {}).get("score", 0) <= 0 else int(l[0])
	if leader != room.bounty_leader:
		room.bounty_leader = leader
		_broadcast(room, {"t": "bounty", "leader": leader})


## THE GOLDEN FINGER. Server-validated per activation: the meter is spent and both players are
## locked into the 3 s cinematic at once (no other finisher or poke can involve either of them).
## The points (attacker +15, victim -10, never below 0) land at the impact moment, unless the victim
## blocks it with a well-timed press inside the block window just before the impact.
func _on_ult(pid: int, msg: Dictionary) -> void:
	var room := _room_of(pid)
	if room == null or room.phase != "playing":
		return
	var t := now()
	var a := _controlled(room, pid, int(msg.get("a", -1)))
	if a.is_empty():
		return
	ult_stats.req += 1
	var act := int(msg.get("act", -1))
	if act == int(a.get("last_ult_act", -2)):
		ult_stats.dup_act += 1
		return
	a.last_ult_act = act
	var vid := int(msg.get("v", -1))
	if vid == a.id:
		ult_stats.self += 1
		_send(pid, {"t": "ult_denied", "a": a.id, "why": "self"})
		return
	if float(a.meter) < 100.0:
		ult_stats.not_ready += 1
		_send(pid, {"t": "ult_denied", "a": a.id, "why": "meter"})
		return
	if not room.players.has(vid):
		return
	var v: Dictionary = room.players[vid]
	if v.away or t < float(v.ult_until) or t < float(a.ult_until) or t < a.stun_until or (int(v.flags) & F_RAGDOLL):
		ult_stats.busy += 1
		_send(pid, {"t": "ult_denied", "a": a.id, "why": "busy"})
		return
	var vt := clampf(float(msg.get("vt", t)), t - REWIND_MAX, t)
	var rw := _rewind(v, vt)
	var vpos: Vector3 = rw[0]
	var vyaw: float = rw[1]
	if Vector2(vpos.x - a.pos.x, vpos.z - a.pos.z).length() > ULT_RANGE or absf(vpos.y - a.pos.y) > 1.6:
		ult_stats.too_far += 1
		_send(pid, {"t": "ult_denied", "a": a.id, "why": "range"})
		return
	ult_stats.ok += 1
	a.meter = 0.0
	a.ult_ready_sent = false
	var scene := debug_scene if debug_scene >= 0 else randi() % ULT_SCENES
	var dur: float = ULT_SCENE_DURATION[scene]
	a.ult_until = t + dur
	v.ult_until = t + dur
	v.invuln_until = t + dur + 1.5
	v.stun_until = t + dur
	a.cooldown_until = t + dur
	# every Golden Finger this victim has already faced makes this one harder to block
	var faced := int(v.get("ult_faced", 0))
	var window := ult_block_window(int(room.settings.difficulty), faced)
	v.ult_faced = faced + 1
	room.ults.append({"a": a.id, "v": v.id, "start": t, "window": window, "answered": false, "missed": false})
	_broadcast(room, {"t": "ult", "a": a.id, "v": v.id, "start": t, "dur": dur, "impact": ULT_IMPACT,
		"pos": vpos, "yaw": vyaw, "gain": ULT_GAIN_PTS, "loss": ult_transaction(a.score, v.score)[2], "window": window,
		"faced": faced, "scene": scene})


## The victim's answer to a Golden Finger: "pt" is when Block was pressed (server clock), or a negative
## number when the block window passed without a press. One answer per finisher.
func _on_ult_block(pid: int, msg: Dictionary) -> void:
	var room := _room_of(pid)
	if room == null or room.phase != "playing":
		return
	var v := _controlled(room, pid, int(msg.get("v", -1)))
	if v.is_empty():
		return
	var u: Dictionary = {}
	for x in room.ults:
		if int(x.v) == v.id:
			u = x
			break
	if u.is_empty() or u.answered:
		return
	u.answered = true
	var t := now()
	var impact_t: float = float(u.start) + ULT_IMPACT
	var pt := float(msg.get("pt", -1.0))
	if pt >= 0.0:
		# the press time cannot be in the future, nor much older than the message; a press that arrives
		# well after the impact (beyond the sender's latency) is too late whatever it claims
		pt = clampf(pt, t - 0.5, t)
		var rtt: float = float(peers[pid].get("rtt", 0.0)) if peers.has(pid) else 0.0
		var arrived_in_time := t <= impact_t + ULT_BLOCK_LATE + clampf(rtt * 0.5, 0.0, 0.2) + 0.08
		if arrived_in_time and pt >= impact_t - float(u.window) and pt <= impact_t + ULT_BLOCK_LATE:
			_resolve_ult_block(room, u, t)
			return
		u.missed = true
		ult_stats.block_miss += 1
	# no (valid) block: the hit lands at the impact moment
	if t >= impact_t:
		_resolve_ult_hit(room, u, true)


func _resolve_ult_hit(room: Room, u: Dictionary, after_score: bool) -> void:
	room.ults.erase(u)
	if not room.players.has(int(u.a)) or not room.players.has(int(u.v)):
		_broadcast(room, {"t": "ult_cancel", "a": int(u.a), "v": int(u.v)})
		return
	ult_stats.hit += 1
	var a: Dictionary = room.players[int(u.a)]
	var v: Dictionary = room.players[int(u.v)]
	var t := now()
	var res := ult_transaction(a.score, v.score)
	a.score = res[0]
	v.score = res[1]
	a.ults += 1
	a.tags += 1
	v.tagged += 1
	v.streak = 0
	v.last_tagger = a.id
	v.last_tagged_time = t
	_broadcast(room, {"t": "ult_hit", "a": a.id, "v": v.id, "score": a.score, "vscore": v.score, "gain": ULT_GAIN_PTS,
		"loss": res[2]})
	_swell_revenge(room, a, v.id, true)
	_swell_grow(room, v, a.id)
	if room.settings.mode == "golden" and room.golden_holder == v.id:
		room.golden_holder = a.id
		room.golden_tick = t
		_broadcast(room, {"t": "golden", "holder": a.id, "from": v.id})
	if after_score:
		_after_score(room)


## "swell" is the list of players who caused it, oldest first; its length is the size.
func _swell_grow(room: Room, v: Dictionary, by: int) -> void:
	# already at the maximum: the newest culprit takes the oldest one's place, so there is always
	# somebody fresh to take revenge on
	if v.swell.size() >= SWELL_MAX:
		v.swell.pop_front()
	v.swell.append(by)
	_swell_send(room, v, by, "hit")


func _swell_revenge(room: Room, a: Dictionary, on: int, all: bool) -> void:
	if not a.swell.has(on):
		return
	if all:
		a.swell = a.swell.filter(func(x): return x != on)
	else:
		a.swell.remove_at(a.swell.rfind(on))
	_swell_send(room, a, on, "revenge")


## Someone left for good: nobody can take revenge on them any more, so what they caused goes away.
func _swell_forget(room: Room, id: int) -> void:
	for p in room.players.values():
		if p.swell.has(id):
			p.swell = p.swell.filter(func(x): return x != id)
			_swell_send(room, p, id, "left")


func _swell_send(room: Room, p: Dictionary, other: int, why: String) -> void:
	_broadcast(room, {"t": "swell", "id": p.id, "by": p.swell.duplicate(), "other": other, "why": why})


func _resolve_ult_block(room: Room, u: Dictionary, t: float) -> void:
	room.ults.erase(u)
	if not room.players.has(int(u.a)) or not room.players.has(int(u.v)):
		_broadcast(room, {"t": "ult_cancel", "a": int(u.a), "v": int(u.v)})
		return
	ult_stats.blocked += 1
	var a: Dictionary = room.players[int(u.a)]
	var v: Dictionary = room.players[int(u.v)]
	# both are released early; the attacker is knocked down, the victim gets a burst of meter
	a.ult_until = t + ULT_BLOCK_LOCK
	v.ult_until = t + ULT_BLOCK_LOCK
	v.stun_until = t + ULT_BLOCK_LOCK
	v.invuln_until = t + ULT_BLOCK_LOCK + 1.2
	a.stun_until = t + ULT_BLOCK_STUN
	a.cooldown_until = t + ULT_BLOCK_STUN
	v.blocks += 1
	_add_meter(room, v, ULT_GAIN.ult_block)
	var dir := Vector3(v.pos.x - a.pos.x, 0, v.pos.z - a.pos.z)
	dir = dir.normalized() if dir.length() > 0.01 else Vector3.FORWARD
	_broadcast(room, {"t": "ult_blocked", "a": a.id, "v": v.id, "dir": dir, "meter": int(v.meter)})


## Golden Fingers whose impact moment has come: answered without a valid block, or never answered
## (the victim's client went quiet) after a short grace.
func _tick_ults(room: Room, t: float) -> void:
	for u in room.ults.duplicate():
		var impact_t: float = float(u.start) + ULT_IMPACT
		if (u.answered and t >= impact_t) or t >= impact_t + ULT_RESOLVE_GRACE:
			_resolve_ult_hit(room, u, true)
			if room.phase != "playing":
				return


## Pure scoring rule (unit tested): returns [attacker_after, victim_after, victim_points_lost].
static func ult_transaction(attacker_score: int, victim_score: int) -> Array:
	var after_v := maxi(0, victim_score - ULT_LOSS_PTS)
	return [attacker_score + ULT_GAIN_PTS, after_v, victim_score - after_v]


func _on_pickup(pid: int, msg: Dictionary) -> void:
	var room := _room_of(pid)
	if room == null or room.phase != "playing":
		return
	var a := _controlled(room, pid, int(msg.get("a", -1)))
	var id := int(msg.get("id", -1))
	if a.is_empty() or not room.pickups.has(id):
		return
	var pk: Dictionary = room.pickups[id]
	if not pk.active or a.item != "":
		return
	var spot_pos = msg.get("sp", a.pos)
	if typeof(spot_pos) != TYPE_VECTOR3 or a.pos.distance_to(spot_pos) > 2.6:
		return
	pk.active = false
	var rate := _pickup_rate(room)
	pk.respawn_at = now() + _rng.randf_range(float(rate[1]), float(rate[2]))
	a.item = pk.kind
	_broadcast(room, {"t": "picked", "a": a.id, "id": id, "kind": pk.kind})


func _on_use(pid: int, msg: Dictionary) -> void:
	var room := _room_of(pid)
	if room == null or room.phase != "playing":
		return
	var a := _controlled(room, pid, int(msg.get("a", -1)))
	if a.is_empty() or a.item == "":
		return
	var kind: String = a.item
	a.item = ""
	a.items_used += 1
	var t := now()
	match kind:
		"ice":
			# frost burst: everyone else nearby is slowed
			var hit := []
			for o in room.players.values():
				if o.id != a.id and not o.away and o.pos.distance_to(a.pos) <= ICE_RADIUS and o.power.get("shield", 0.0) <= t:
					o.power["slowed"] = t + ICE_SLOW
					hit.append(o.id)
			_broadcast(room, {"t": "used", "a": a.id, "kind": kind, "until": t, "hit": hit, "slow_until": t + ICE_SLOW})
		"star":
			_add_meter(room, a, ULT_GAIN.star)
			_broadcast(room, {"t": "used", "a": a.id, "kind": kind, "until": t, "meter": int(a.meter)})
		_:
			if kind == "chocolate":
				_add_meter(room, a, ULT_GAIN.chocolate)
				a.power.erase("slowed")
			var until: float = t + float(ITEM_DURATION.get(kind, 8.0))
			a.power[kind] = until
			_broadcast(room, {"t": "used", "a": a.id, "kind": kind, "until": until, "meter": int(a.meter)})
			if kind == "banana":
				# eating the banana drops its peel behind you: a slippery trap for chasers
				var pos = msg.get("pos", a.pos)
				if typeof(pos) != TYPE_VECTOR3 or not pos.is_finite() or pos.distance_to(a.pos) > 3.0:
					pos = a.pos
				var bid := room.next_banana_id
				room.next_banana_id += 1
				room.bananas[bid] = {"pos": pos, "owner": a.id, "time": t}
				_broadcast(room, {"t": "banana", "id": bid, "pos": pos, "owner": a.id})
				while room.bananas.size() > 6:
					var oldest: int = room.bananas.keys()[0]
					room.bananas.erase(oldest)
					_broadcast(room, {"t": "banana_gone", "id": oldest})


func _on_trip(pid: int, msg: Dictionary) -> void:
	var room := _room_of(pid)
	if room == null or room.phase != "playing":
		return
	var v := _controlled(room, pid, int(msg.get("a", -1)))
	var bid := int(msg.get("id", -1))
	if v.is_empty() or not room.bananas.has(bid):
		return
	var b: Dictionary = room.bananas[bid]
	if b.owner == v.id and now() - b.time < 1.5:
		return
	if v.pos.distance_to(b.pos) > 2.5:
		return
	room.bananas.erase(bid)
	var t := now()
	if t < float(v.ult_until):
		return
	v.stun_until = t + 2.0
	v.invuln_until = t + 2.8
	_broadcast(room, {"t": "tripped", "v": v.id, "id": bid, "owner": b.owner})


func _on_fx(pid: int, msg: Dictionary) -> void:
	# cosmetic events relayed to others (big fall splat, prop bonk, feint shout)
	var room := _room_of(pid)
	if room == null:
		return
	var a := _controlled(room, pid, int(msg.get("a", -1)))
	if a.is_empty():
		return
	var kind := str(msg.get("k", ""))
	if not kind in ["splat", "feint", "whiff", "emote", "bonk", "door"]:
		return
	_broadcast(room, {"t": "fx", "a": a.id, "k": kind, "x": int(msg.get("x", 0))}, true, pid)


# ================================================================ tick

func tick(dt: float) -> void:
	var t := now()
	_snap_accum += dt
	var do_snap := false
	if _snap_accum >= 1.0 / SNAP_RATE:
		_snap_accum = 0.0
		do_snap = true
	for room in rooms.values():
		_expire_away(room, t)
		if not rooms.has(room.code):
			continue
		match room.phase:
			"countdown":
				if t >= room.match_start:
					_begin_play(room)
			"playing":
				if t >= room.phase_end:
					_on_time_up(room, t)
				else:
					_tick_playing(room, t, dt)
			"results":
				if t >= room.phase_end:
					room.phase = "lobby"
					_broadcast_room(room)
			"lobby":
				if dedicated and t - room.last_activity > LOBBY_IDLE_TIMEOUT:
					for p in _humans(room, true):
						_send(p.pid, {"t": "error", "msg": "Room closed after 30 minutes of inactivity.", "code": "idle"})
					rooms.erase(room.code)
					continue
		if do_snap and room.phase in ["countdown", "playing", "results"]:
			var ps := {}
			for p in room.players.values():
				if p.last_state > 0.0 and not p.away:
					ps[p.id] = [p.pos, p.yaw, p.vel, p.flags, p.anim, p.seq, p.act, int(p.meter)]
			_broadcast(room, {"t": "snap", "st": t, "ps": ps}, false)


func _expire_away(room: Room, t: float) -> void:
	for p in room.players.values():
		if p.away and t - float(p.away_t) > RECONNECT_GRACE:
			_remove_player(room, p.id, "timeout")
			if not rooms.has(room.code):
				return


func _on_time_up(room: Room, t: float) -> void:
	var l := _leader(room)
	if l[1] and not room.overtime and room.players.size() >= 2:
		# sudden death: the next score that breaks the tie wins
		room.overtime = true
		room.phase_end = t + OVERTIME_MAX
		_broadcast(room, {"t": "overtime", "end": room.phase_end})
		return
	_end_match(room, "time")


## Wild Card events: one at a time, never into double time or sudden death (it must end before them).
func _tick_wild(room: Room, t: float) -> void:
	if room.wild_kind != "":
		if t >= room.wild_until or room.overtime:
			room.wild_kind = ""
			room.wild_next = t + _rng.randf_range(WILD_GAP[0], WILD_GAP[1])
			_broadcast(room, {"t": "wild", "kind": "", "until": 0.0})
		return
	if not bool(room.settings.get("wild", true)) or room.overtime or room.wild_next <= 0.0 or t < room.wild_next:
		return
	if room.phase_end - t < DOUBLE_TIME_LAST + WILD_DURATION + 2.0:
		room.wild_next = 0.0     # too close to the end: no more events this match
		return
	var kinds := WILD_KINDS.filter(func(k): return k != room.wild_last)
	room.wild_kind = debug_wild if debug_wild in WILD_KINDS else kinds[_rng.randi() % kinds.size()]
	room.wild_last = room.wild_kind
	room.wild_until = t + WILD_DURATION
	_broadcast(room, {"t": "wild", "kind": room.wild_kind, "until": room.wild_until})


func _tick_playing(room: Room, t: float, dt: float) -> void:
	room.last_activity = t
	_tick_ults(room, t)
	if room.phase != "playing":
		return
	if not room.double_time and not room.overtime and room.phase_end - t <= DOUBLE_TIME_LAST:
		room.double_time = true
		_broadcast(room, {"t": "double_time", "until": room.phase_end})
	_tick_wild(room, t)
	var rate := _pickup_rate(room)
	for id in room.pickups.keys():
		var pk: Dictionary = room.pickups[id]
		if not pk.active and pk.respawn_at > 0.0 and t >= pk.respawn_at:
			room.pickups.erase(id)
			# respawn somewhere else, avoiding currently active spots
			var used := room.pickups.values().filter(func(x): return x.active).map(func(x): return x.spot)
			var free := range(PICKUP_SPOT_COUNT).filter(func(s): return not s in used)
			if not free.is_empty() and room.pickups.size() < int(rate[0]) + 2:
				_spawn_pickup(room, free[_rng.randi() % free.size()])
			break
	for p in room.players.values():
		for k in p.power.keys():
			if p.power[k] < t:
				p.power.erase(k)
		if not p.away:
			_add_meter(room, p, ULT_GAIN.passive * dt)
	if room.settings.mode == "golden" and room.golden_holder != -1 and room.players.has(room.golden_holder):
		var h: Dictionary = room.players[room.golden_holder]
		h.golden_time += dt
		if t - room.golden_tick >= 6.0:
			room.golden_tick = t
			h.score += 1
			_broadcast(room, {"t": "golden_point", "id": h.id, "score": h.score})
			_after_score(room)
