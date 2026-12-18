extends Node
## Networking transport: WebSockets through Godot's high-level multiplayer, so the same server can
## be reached from the desktop game and from the browser build (browsers cannot use UDP/ENet).
## Modes:
##   offline   - training vs bots, OfflineMultiplayerPeer, server logic runs locally
##   lan_host  - this desktop game hosts one room (listen server) on ws://<this-pc>:<port>
##   client    - connected to a desktop host or to the dedicated server (ws:// or wss://)
##   dedicated - headless server, many rooms, no local player (started with --server)
## Reconnection: every app run has a random session token sent in "hello". If the connection drops
## mid-session the client retries automatically and the server hands back the same player slot.

signal connected
signal connection_failed(reason: String)
signal disconnected(reason: String)
signal reconnecting(attempt: int, max_attempts: int)
signal message(msg: Dictionary)

const DEFAULT_PORT := 7350
const MAX_LAN_CLIENTS := 4
const RECONNECT_ATTEMPTS := 8
const RECONNECT_DELAY := 2.0
const CONNECT_TIMEOUT := 9.0

var mode := "none"
var server: RoomServer
var local_pid := 0
var rtt := 0.0
var session_token := ""
var last_url := ""
var last_code := ""
var is_reconnecting := false
var _clock_offset := 0.0
var _offset_samples: Array[float] = []
var _ping_timer := 0.0
var _connecting := false
var _connect_timeout := 0.0
var _pending_hello := {}
var _pending_action := {}
var _peer: MultiplayerPeer
var _reconnect_left := 0
var _reconnect_timer := 0.0
var _last_profile := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in 4:
		session_token += "%08x" % rng.randi()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func is_active() -> bool:
	return mode != "none"


func is_host() -> bool:
	return mode in ["offline", "lan_host", "dedicated"]


func is_web() -> bool:
	return OS.has_feature("web")


# ---------------------------------------------------------------- start / stop

func host_offline(profile: Dictionary, settings: Dictionary) -> void:
	stop()
	mode = "offline"
	_peer = OfflineMultiplayerPeer.new()
	multiplayer.multiplayer_peer = _peer
	_make_server(false)
	local_pid = 1
	server.peer_connected(1)
	_begin_session(profile, {"t": "create", "settings": settings})


func _new_ws_peer() -> WebSocketMultiplayerPeer:
	var p := WebSocketMultiplayerPeer.new()
	p.inbound_buffer_size = 1 << 18
	p.outbound_buffer_size = 1 << 18
	p.max_queued_packets = 4096
	p.handshake_timeout = 8.0
	return p


func host_lan(port: int, profile: Dictionary, settings: Dictionary) -> String:
	if is_web():
		return "Browsers cannot host rooms. Create a room on the online server instead."
	stop()
	var p := _new_ws_peer()
	var err := p.create_server(port)
	if err != OK:
		return "Could not open port %d (error %d). Is another game already hosting on it?" % [port, err]
	_peer = p
	multiplayer.multiplayer_peer = p
	mode = "lan_host"
	last_url = "ws://%s:%d" % [_first_lan_ip(), port]
	_make_server(false)
	local_pid = 1
	server.peer_connected(1)
	_begin_session(profile, {"t": "create", "settings": settings})
	return ""


func start_dedicated(port: int, tls_key := "", tls_cert := "") -> String:
	stop()
	var p := _new_ws_peer()
	var tls: TLSOptions = null
	if tls_key != "" and tls_cert != "":
		var key := CryptoKey.new()
		var cert := X509Certificate.new()
		if key.load(tls_key) != OK or cert.load(tls_cert) != OK:
			return "Could not load TLS key/certificate (%s, %s)" % [tls_key, tls_cert]
		tls = TLSOptions.server(key, cert)
	var err := p.create_server(port, "*", tls)
	if err != OK:
		return "Could not bind TCP port %d (error %d)" % [port, err]
	_peer = p
	multiplayer.multiplayer_peer = p
	mode = "dedicated"
	_make_server(true)
	local_pid = 1
	return ""


## Accepts "1.2.3.4", "1.2.3.4:7350", "ws://..", "wss://..", "http(s)://.." and returns a ws(s) URL.
static func normalize_url(address: String, port: int = DEFAULT_PORT) -> String:
	var a := address.strip_edges()
	if a.begins_with("ws://") or a.begins_with("wss://"):
		return a
	if a.begins_with("https://"):
		return "wss://" + a.substr(8)
	if a.begins_with("http://"):
		return "ws://" + a.substr(7)
	if a == "":
		a = "127.0.0.1"
	var colon := a.rfind(":")
	if colon > 0 and a.substr(colon + 1).is_valid_int():
		return "ws://" + a
	return "ws://%s:%d" % [a, port]


## action: {"t":"join","code":..} | {"t":"create","settings":..} | {"t":"quick"}
func join(address: String, port: int, profile: Dictionary, action: Dictionary) -> String:
	return connect_url(normalize_url(address, port), profile, action)


func connect_url(url: String, profile: Dictionary, action: Dictionary) -> String:
	stop()
	var p := _new_ws_peer()
	var err := p.create_client(url)
	if err != OK:
		return "Could not start connection to %s (error %d)" % [url, err]
	_peer = p
	multiplayer.multiplayer_peer = p
	mode = "client"
	last_url = url
	_last_profile = profile
	if action.get("t", "") == "join":
		last_code = str(action.get("code", ""))
	_connecting = true
	_connect_timeout = CONNECT_TIMEOUT
	_pending_hello = _hello(profile)
	_pending_action = action
	return ""


func stop(reason := "") -> void:
	var was := mode
	if _peer:
		if mode == "client" or mode == "lan_host" or mode == "dedicated":
			_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_peer = null
	server = null
	mode = "none"
	local_pid = 0
	_connecting = false
	_offset_samples.clear()
	_clock_offset = 0.0
	if not is_reconnecting:
		_reconnect_left = 0
	if was != "none" and reason != "":
		disconnected.emit(reason)


func _make_server(dedicated: bool) -> void:
	server = RoomServer.new()
	server.dedicated = dedicated
	server.send_fn = _server_send
	server.drop_fn = _server_drop


func _hello(profile: Dictionary) -> Dictionary:
	return {"t": "hello", "ver": RoomServer.PROTOCOL, "name": profile.get("name", "Player"), "char": CharacterDB.resolve(str(profile.get("char", ""))),
		"colors": profile.get("colors", {}), "outfit": profile.get("outfit", {}), "token": session_token}


func _begin_session(profile: Dictionary, action: Dictionary) -> void:
	connected.emit()
	send(_hello(profile))
	send(action)


# ---------------------------------------------------------------- sending

## Client -> server
func send(msg: Dictionary, reliable := true) -> void:
	if mode == "none":
		return
	if is_host():
		# local client of the in-process server: deliver directly (same frame ordering)
		if server:
			server.handle(1, msg)
	elif multiplayer.multiplayer_peer and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		if reliable:
			_c2s.rpc_id(1, msg)
		else:
			_c2s_u.rpc_id(1, msg)


## Server -> client (called by RoomServer)
func _server_send(pid: int, msg: Dictionary, reliable: bool) -> void:
	if pid == 1:
		if mode != "dedicated":
			_deliver.call_deferred(msg)
		return
	if not multiplayer.get_peers().has(pid):
		return
	# a peer whose socket is already closing (it left in the same frame) would make the engine log errors
	if _peer is WebSocketMultiplayerPeer:
		var ws: WebSocketPeer = (_peer as WebSocketMultiplayerPeer).get_peer(pid)
		if ws == null or ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
			return
	if reliable:
		_s2c.rpc_id(pid, msg)
	else:
		_s2c_u.rpc_id(pid, msg)


func _server_drop(pid: int) -> void:
	if _peer is WebSocketMultiplayerPeer and pid != 1:
		(_peer as WebSocketMultiplayerPeer).disconnect_peer(pid)


@rpc("any_peer", "call_remote", "reliable", 0)
func _c2s(msg: Dictionary) -> void:
	if server:
		server.handle(multiplayer.get_remote_sender_id(), msg)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _c2s_u(msg: Dictionary) -> void:
	if server:
		server.handle(multiplayer.get_remote_sender_id(), msg)


@rpc("authority", "call_remote", "reliable", 0)
func _s2c(msg: Dictionary) -> void:
	_deliver(msg)


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _s2c_u(msg: Dictionary) -> void:
	_deliver(msg)


func _deliver(msg: Dictionary) -> void:
	match msg.get("t", ""):
		"pong":
			_on_pong(msg)
			return
		"welcome":
			local_pid = int(msg.pid)
			_add_offset_sample(float(msg.get("st", 0.0)) - local_time(), 0.0)
		"room":
			last_code = str(msg.get("code", last_code))
	message.emit(msg)


# ---------------------------------------------------------------- time sync

func local_time() -> float:
	return Time.get_ticks_msec() / 1000.0


## Estimated server clock (seconds). Equal to local time on the host.
func server_time() -> float:
	if is_host():
		return local_time()
	return local_time() + _clock_offset


func _on_pong(msg: Dictionary) -> void:
	var ct := float(msg.get("ct", 0.0))
	var now := local_time()
	var sample_rtt := now - ct
	rtt = sample_rtt if rtt == 0.0 else lerpf(rtt, sample_rtt, 0.2)
	_add_offset_sample(float(msg.st) + sample_rtt * 0.5 - now, sample_rtt)


func _add_offset_sample(off: float, _rtt: float) -> void:
	_offset_samples.append(off)
	if _offset_samples.size() > 9:
		_offset_samples.pop_front()
	var s := _offset_samples.duplicate()
	s.sort()
	_clock_offset = s[s.size() / 2]


func _process(dt: float) -> void:
	if server:
		server.tick(dt)
	if _reconnect_left > 0 and mode == "none":
		_reconnect_timer -= dt
		if _reconnect_timer <= 0.0:
			_try_reconnect()
		return
	if mode == "client":
		if _connecting:
			_connect_timeout -= dt
			if _connect_timeout <= 0.0:
				_on_connection_failed()
			return
		_ping_timer -= dt
		if _ping_timer <= 0.0:
			_ping_timer = 1.0 if _offset_samples.size() > 5 else 0.25
			send({"t": "ping", "ct": local_time(), "rtt": rtt}, false)


# ---------------------------------------------------------------- reconnection

func _start_reconnect() -> void:
	is_reconnecting = true
	_reconnect_left = RECONNECT_ATTEMPTS
	_reconnect_timer = 0.5
	var url := last_url
	stop()
	last_url = url


func _try_reconnect() -> void:
	var attempt := RECONNECT_ATTEMPTS - _reconnect_left + 1
	_reconnect_left -= 1
	reconnecting.emit(attempt, RECONNECT_ATTEMPTS)
	var action := {"t": "join", "code": last_code} if last_code != "" else {"t": "quick"}
	var err := connect_url(last_url, _last_profile, action)
	if err != "":
		_reconnect_failed_step()


func _reconnect_failed_step() -> void:
	if _reconnect_left > 0:
		_reconnect_timer = RECONNECT_DELAY
		var url := last_url
		mode = "none"
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		_peer = null
		last_url = url
	else:
		is_reconnecting = false
		mode = "none"
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		_peer = null
		disconnected.emit("Lost connection to the server and could not reconnect.")


func cancel_reconnect() -> void:
	_reconnect_left = 0
	is_reconnecting = false


# ---------------------------------------------------------------- multiplayer callbacks

func _on_peer_connected(pid: int) -> void:
	if server:
		server.peer_connected(pid)


func _on_peer_disconnected(pid: int) -> void:
	if server:
		server.peer_disconnected(pid)


func _on_connected_to_server() -> void:
	_connecting = false
	local_pid = multiplayer.get_unique_id()
	var was_reconnect := is_reconnecting
	is_reconnecting = false
	_reconnect_left = 0
	connected.emit()
	send(_pending_hello)
	send({"t": "ping", "ct": local_time(), "rtt": rtt}, false)
	send(_pending_action)
	if was_reconnect:
		message.emit({"t": "reconnected"})


func _on_connection_failed() -> void:
	if is_reconnecting:
		_reconnect_failed_step()
		return
	var url := last_url
	stop()
	connection_failed.emit("Could not reach %s. Check the address and that the server is running (TCP port, firewall)." % url)


func _on_server_disconnected() -> void:
	if mode == "client" and Game.in_session and last_url != "":
		_start_reconnect()
		reconnecting.emit(0, RECONNECT_ATTEMPTS)
		return
	stop("The host closed the session or the connection was lost.")


# ---------------------------------------------------------------- invite links & browser URL

## Address friends can connect to (desktop host: this PC's LAN address; client: the server URL).
func share_url() -> String:
	return last_url


## Invite link. With a web build URL configured (or when running in a browser) it is a normal
## https link that opens the game in the browser and joins the room directly; otherwise a
## cheeky:// link the desktop game's Join box understands.
func make_invite(code: String) -> String:
	var web := web_page_url()
	var srv := share_url()
	if web != "":
		var link := "%s?room=%s" % [web, code]
		if srv != "" and srv != default_server_url():
			link += "&server=%s" % srv.uri_encode()
		return link
	return "cheeky://join/%s/%s" % [srv, code]


func web_page_url() -> String:
	if is_web():
		var v = JavaScriptBridge.eval("window.location.origin + window.location.pathname", true)
		return str(v) if v != null else ""
	return str(ProjectSettings.get_setting("cheeky/web_url", ""))


## Server the game connects to by default ("Play Online"). In a browser build it can be
## overridden with ?server=wss://... in the page URL.
func default_server_url() -> String:
	var q := web_query()
	if q.has("server"):
		return str(q.server)
	var s := str(ProjectSettings.get_setting("cheeky/server_url", ""))
	if s == "" and is_web():
		# same host as the page, standard path behind a reverse proxy
		var host = JavaScriptBridge.eval("window.location.host", true)
		var proto = JavaScriptBridge.eval("window.location.protocol", true)
		if host != null and str(host) != "":
			return ("wss://" if str(proto) == "https:" else "ws://") + str(host) + "/ws"
	return s


## Query parameters of the page URL in a browser build ({} on desktop).
func web_query() -> Dictionary:
	var out := {}
	if not is_web():
		return out
	var search = JavaScriptBridge.eval("window.location.search", true)
	if search == null:
		return out
	var s := str(search)
	if s.begins_with("?"):
		s = s.substr(1)
	for part in s.split("&", false):
		var kv := part.split("=", true, 1)
		if kv.size() == 2:
			out[kv[0].uri_decode()] = kv[1].uri_decode()
	return out


static func parse_invite(text: String) -> Dictionary:
	var s := text.strip_edges()
	if s.begins_with("cheeky://"):
		s = s.substr(9)
		if s.begins_with("join/"):
			s = s.substr(5)
		# cheeky://join/<ws-url-or-host:port>/<CODE>
		var slash := s.rfind("/")
		if slash <= 0:
			return {"url": normalize_url(s)}
		var srv := s.substr(0, slash)
		return {"url": normalize_url(srv), "code": s.substr(slash + 1).to_upper()}
	if s.begins_with("http://") or s.begins_with("https://"):
		var q := s.get_slice("?", 1)
		var out := {}
		for part in q.split("&", false):
			var kv := part.split("=", true, 1)
			if kv.size() == 2:
				if kv[0] == "room":
					out["code"] = kv[1].to_upper()
				elif kv[0] == "server":
					out["url"] = kv[1].uri_decode()
		return out
	if s.length() == 4:
		return {"code": s.to_upper()}
	return {}


static func local_ip_addresses() -> Array:
	var out := []
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	return out


func _first_lan_ip() -> String:
	var ips := local_ip_addresses()
	for a in ips:
		if a.begins_with("192.168.") or a.begins_with("10."):
			return a
	return ips[0] if not ips.is_empty() else "127.0.0.1"
