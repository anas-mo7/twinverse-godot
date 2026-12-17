class_name NetClient
extends Node

## Room client for TWINVERSE.
##
## Talks plain JSON over a WebSocket to a relay we control. The relay endpoint
## comes from a project setting, so nothing is baked into the game: point
## `twinverse/multiplayer/relay_url` at whatever host we end up paying for.
##
## The relay owns the room's world state (seed and block edits), which is what
## lets a player drop off a flaky phone network and come back into the same
## world instead of a fresh one.

signal joined(seed_value: int, edits: Array)
signal peer_joined(peer_id: String)
signal peer_left(peer_id: String)
signal peer_state(peer_id: String, position: Vector3, yaw: float)
signal edit_received(pos: Vector3i, block_type: String)
signal chat_received(peer_id: String, text: String)
signal link_changed(connected: bool, detail: String)

const RELAY_URL_SETTING: String = "twinverse/multiplayer/relay_url"
const DEFAULT_RELAY_URL: String = ""  # set when we have a host we can pay for

var room_code: String = ""
var player_id: String = ""
var room_seed: int = 0
var is_joined: bool = false
var last_detail: String = ""

var room_secret: String = ""
var _socket: WebSocketPeer = null
var _want_join: bool = false
var _join_sent: bool = false


func relay_url() -> String:
	var configured: String = String(ProjectSettings.get_setting(RELAY_URL_SETTING, DEFAULT_RELAY_URL))
	if OS.has_feature("web"):
		# A ?relay= override makes local testing and any future host a URL away.
		var bridge: Object = Engine.get_singleton("JavaScriptBridge") if Engine.has_singleton("JavaScriptBridge") else null
		if bridge != null:
			var override: String = String(bridge.call("eval", "new URLSearchParams(location.search).get('relay') || ''", true))
			if not override.is_empty():
				return override
	return configured


## Joins (or rejoins) a room. Calling it again with the same id reconnects into
## the same seat and pulls the current world state back from the relay.
func join(room: String, id: String, secret: String = "") -> void:
	room_secret = secret
	room_code = room
	player_id = id
	var story: Node = get_node_or_null("/root/Story")
	if story != null:
		# The room code alone pins the world, with or without a relay to ask.
		var pinned: int = int(story.call("seed_for_room", room))
		if pinned != 0:
			ProjectSettings.set_setting("twinverse/forced_world_seed", pinned)
	if relay_url().is_empty():
		last_detail = "No relay host is configured yet, so rooms are offline."
		link_changed.emit(false, last_detail)
		return
	_want_join = true
	_socket = WebSocketPeer.new()
	_join_sent = false
	var err: int = _socket.connect_to_url(relay_url())
	if err != OK:
		last_detail = "connect_to_url failed: %s" % error_string(err)
		link_changed.emit(false, last_detail)
		_want_join = false
		return
	last_detail = "connecting to %s" % relay_url()


func leave() -> void:
	_want_join = false
	is_joined = false
	if _socket != null:
		_socket.close()
		_socket = null


func send_state(position: Vector3, yaw: float) -> void:
	_send({"t": "state", "pos": [position.x, position.y, position.z], "yaw": yaw})


func send_edit(pos: Vector3i, block_type: String) -> void:
	_send({"t": "edit", "pos": [pos.x, pos.y, pos.z], "type": block_type})


## In-game chat. Returns false when the room is offline, so the caller can say so
## instead of pretending the message went anywhere.
func send_chat(text: String) -> bool:
	var trimmed: String = text.strip_edges()
	if trimmed.is_empty():
		return false
	if _socket == null or _socket.get_ready_state() != WebSocketPeer.STATE_OPEN or not is_joined:
		return false
	_send({"t": "chat", "text": trimmed.left(200)})
	return true


func _send(payload: Dictionary) -> void:
	if _socket == null or _socket.get_ready_state() != WebSocketPeer.STATE_OPEN or not is_joined:
		return
	_socket.send_text(JSON.stringify(payload))


## On the web build, ?room=CODE&k=SECRET in the URL joins that room at start:
## one link is all the other player needs, and the key keeps the room private.
func join_from_url_if_present() -> bool:
	if not OS.has_feature("web"):
		return false
	var code: String = ""
	var bridge: Object = Engine.get_singleton("JavaScriptBridge") if Engine.has_singleton("JavaScriptBridge") else null
	if bridge == null:
		return false
	code = String(bridge.call("eval", "new URLSearchParams(location.search).get('room') || ''", true))
	var key: String = String(bridge.call("eval", "new URLSearchParams(location.search).get('k') || ''", true))
	if code.is_empty():
		return false
	var profile: Node = get_node_or_null("/root/PerfProfile")
	var id: String = String(profile.get("player_id")) if profile != null else "player"
	var bridge2: Object = Engine.get_singleton("JavaScriptBridge") if Engine.has_singleton("JavaScriptBridge") else null
	if bridge2 != null:
		var named: String = String(bridge2.call("eval", "new URLSearchParams(location.search).get('player') || ''", true))
		if not named.is_empty():
			id = named
	join(code, id, key)
	return true


func _process(_delta: float) -> void:
	if _socket == null:
		return
	_socket.poll()
	var state: int = _socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN and _want_join and not is_joined and not _join_sent:
		_join_sent = true
		_send_join()
	elif state == WebSocketPeer.STATE_CLOSED:
		if is_joined:
			is_joined = false
			link_changed.emit(false, "relay closed the connection")
		_socket = null
		return
	while _socket != null and _socket.get_available_packet_count() > 0:
		_handle(_socket.get_packet().get_string_from_utf8())


func _send_join() -> void:
	var story: Node = get_node_or_null("/root/Story")
	if story != null and room_seed == 0:
		# Her room always opens her world, whoever walks into it.
		room_seed = int(story.call("seed_for_room", room_code))
	if room_seed != 0:
		# A story room pins the world, so the menu cannot override it on Play.
		ProjectSettings.set_setting("twinverse/forced_world_seed", room_seed)
	var payload: Dictionary = {"t": "join", "room": room_code, "id": player_id, "k": room_secret}
	if room_seed != 0:
		payload["seed"] = room_seed
	_socket.send_text(JSON.stringify(payload))


func _handle(text: String) -> void:
	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		return
	var msg: Dictionary = data
	match String(msg.get("t", "")):
		"joined":
			is_joined = true
			room_seed = int(msg.get("seed", 0))
			last_detail = "joined room %s" % room_code
			var edits: Array = msg.get("edits", [])
			link_changed.emit(true, last_detail)
			joined.emit(room_seed, edits)
			# Players already in the room are peers too, not only the ones who
			# arrive after us.
			for peer_id: Variant in msg.get("peers", []):
				if String(peer_id) != player_id:
					peer_joined.emit(String(peer_id))
		"rejected":
			is_joined = false
			last_detail = String(msg.get("reason", "The room refused the connection."))
			link_changed.emit(false, last_detail)
			if _socket != null:
				_socket.close()
				_socket = null
		"peer_joined":
			peer_joined.emit(String(msg.get("id", "")))
		"peer_left":
			peer_left.emit(String(msg.get("id", "")))
		"peer":
			var pos: Array = msg.get("pos", [0.0, 0.0, 0.0])
			peer_state.emit(
				String(msg.get("id", "")),
				Vector3(float(pos[0]), float(pos[1]), float(pos[2])),
				float(msg.get("yaw", 0.0))
			)
		"chat":
			chat_received.emit(String(msg.get("id", "")), String(msg.get("text", "")))
		"edit":
			var p: Array = msg.get("pos", [0, 0, 0])
			edit_received.emit(
				Vector3i(int(p[0]), int(p[1]), int(p[2])),
				String(msg.get("type", ""))
			)


func _ready() -> void:
	join_from_url_if_present()


## The link to hand to the other player: room code plus the room's key.
func invite_link() -> String:
	var base: String = ""
	if OS.has_feature("web"):
		var bridge: Object = Engine.get_singleton("JavaScriptBridge") if Engine.has_singleton("JavaScriptBridge") else null
		if bridge != null:
			base = String(bridge.call("eval", "location.origin + location.pathname", true))
	if base.is_empty():
		base = "https://anas-mo7.github.io/twinverse-godot/"
	return "%s?room=%s&k=%s" % [base, room_code, room_secret]
