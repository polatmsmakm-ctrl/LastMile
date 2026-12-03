extends Node
## The connection to the relay server (autoload "Net"): presence, private rooms, invites, ready-up,
## and the message relay between the host phone (the authority) and the others.
## In solo play `online` is false and nothing here is used.

signal status_changed
signal room_changed
signal invited(from: String, room: String)
signal start_game(seed: int, host: String, roster: Array)
signal message(from: String, d: Dictionary)
signal voice_in(from: String, data: PackedByteArray, radio: bool, loud: float, rate: int, mc: bool)
signal peer_left(n: String)
signal peer_joined(n: String)
signal host_changed(n: String)
signal presence_changed(online: Dictionary)
signal note(text: String)

var ws := WebSocketPeer.new()
var state := "off"           # off / connecting / online / error
var online := false          # a multiplayer session is running
var in_game := false
var me := ""
var room := {}               # the server's view of my room (empty = none)
var roster: Array = []
var host := ""
var seed := 0
var friends_online := {}
var _retry := 0.0
var _want := false
var _last_state := WebSocketPeer.STATE_CLOSED
var _presence_t := 0.0
var _rejoin_room := {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func is_host() -> bool:
	return not online or host == me

func connect_server() -> void:
	if G.username.strip_edges() == "":
		state = "error"
		status_changed.emit()
		return
	_want = true
	me = G.username.strip_edges()
	if state == "online" or state == "connecting": return
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = 1 << 20
	ws.outbound_buffer_size = 1 << 20
	var err := ws.connect_to_url(G.server_url)
	state = "connecting" if err == OK else "error"
	status_changed.emit()

func disconnect_server() -> void:
	_want = false
	ws.close()
	state = "off"
	room = {}
	online = false
	status_changed.emit()

func _process(dt: float) -> void:
	if state == "off": return
	ws.poll()
	var s := ws.get_ready_state()
	if s != _last_state:
		_last_state = s
		if s == WebSocketPeer.STATE_OPEN:
			state = "online"
			_raw({"t": "hello", "name": me, "ver": G.VERSION})
			_raw({"t": "friends", "list": Array(G.friends)})
			status_changed.emit()
		elif s == WebSocketPeer.STATE_CLOSED:
			state = "error" if _want else "off"
			status_changed.emit()
			_retry = 3.0
	if s == WebSocketPeer.STATE_OPEN:
		while ws.get_available_packet_count() > 0:
			var pkt := ws.get_packet()
			var m = JSON.parse_string(pkt.get_string_from_utf8())
			if typeof(m) == TYPE_DICTIONARY: _handle(m)
		_presence_t -= dt
		if _presence_t <= 0.0:
			_presence_t = 8.0
			if not in_game: _raw({"t": "friends", "list": Array(G.friends)})
	elif s == WebSocketPeer.STATE_CLOSED and _want:
		_retry -= dt
		if _retry <= 0.0:
			_retry = 4.0
			state = "off"
			connect_server()

func _raw(d: Dictionary) -> void:
	if ws.get_ready_state() != WebSocketPeer.STATE_OPEN: return
	ws.send_text(JSON.stringify(d))

func _handle(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"welcome":
			me = str(m.get("name", me))
		"room":
			var r = m.get("room")
			room = r if typeof(r) == TYPE_DICTIONARY else {}
			if not room.is_empty():
				host = str(room.get("host", ""))
				roster = room.get("members", [])
			room_changed.emit()
		"rejoin":
			room = m.get("room", {})
			host = str(room.get("host", ""))
			roster = room.get("members", [])
			room_changed.emit()
			if str(room.get("state", "")) == "game":
				if in_game:
					# the game is still on this phone: ask the host for the latest state
					send_host({"t": "req", "d": {"k": "hello"}})
				else:
					online = true
					in_game = true
					seed = int(room.get("seed", 1))
					start_game.emit(seed, host, roster)
		"invited":
			invited.emit(str(m.get("from", "")), str(m.get("room", "")))
		"start":
			seed = int(m.get("seed", 1))
			host = str(m.get("host", ""))
			roster = m.get("roster", [])
			online = true
			in_game = true
			start_game.emit(seed, host, roster)
		"msg":
			var d = m.get("d")
			if typeof(d) == TYPE_DICTIONARY: message.emit(str(m.get("from", "")), d)
		"v":
			var raw := Marshalls.base64_to_raw(str(m.get("d", "")))
			voice_in.emit(str(m.get("from", "")), raw, bool(m.get("r", false)), float(m.get("l", 0.0)), int(m.get("sr", 11025)), bool(m.get("mc", false)))
		"left":
			peer_left.emit(str(m.get("name", "")))
		"back":
			peer_joined.emit(str(m.get("name", "")))
		"host":
			host = str(m.get("name", ""))
			host_changed.emit(host)
		"presence":
			friends_online = m.get("online", {})
			presence_changed.emit(friends_online)
		"err", "note":
			note.emit(str(m.get("text", "")))

# ---------------- lobby
func create_room() -> void:
	_raw({"t": "create", "char": G.char_id})

func invite(n: String) -> void:
	_raw({"t": "invite", "to": n})

func join(room_id: String, host_name := "") -> void:
	_raw({"t": "join", "room": room_id, "host": host_name, "char": G.char_id})

func leave_room() -> void:
	_raw({"t": "leave"})
	room = {}
	room_changed.emit()

func set_ready(on: bool) -> void:
	_raw({"t": "ready", "on": on})

func set_char(c: String) -> void:
	_raw({"t": "char", "c": c})

func start() -> void:
	_raw({"t": "start"})

func end_game() -> void:
	in_game = false
	online = false
	if host == me: _raw({"t": "end"})

# ---------------- in game
func send_host(d: Dictionary) -> void:
	_raw({"t": "to_host", "d": d})

func broadcast(d: Dictionary) -> void:
	_raw({"t": "bcast", "d": d})

func send_to(n: String, d: Dictionary) -> void:
	_raw({"t": "to", "n": n, "d": d})

func send_voice(data: PackedByteArray, radio: bool, loud: float, rate: int, consent: bool) -> void:
	_raw({"t": "v", "d": Marshalls.raw_to_base64(data), "r": radio, "l": snappedf(loud, 0.01), "sr": rate, "mc": consent})
