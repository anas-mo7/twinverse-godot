extends SceneTree
## Two real game clients in one room. Each one joins first so the room's seed is
## known before the world loads, then walks, mines a block and types into the
## chat panel. Everything printed is what that client actually saw.

var my_id: String = ""
var room_seed: int = 0
var world: Node = null
var player: Node = null
var chat: Node = null
var edits_seen: Array[String] = []
var chat_seen: Array[String] = []


func _init() -> void:
	my_id = OS.get_environment("PEER_ID")
	if my_id.is_empty():
		my_id = "peer"
	var story: Node = load("res://scripts/twinverse_story.gd").new()
	story.name = "Story"
	root.add_child(story)
	var profile: Node = load("res://scripts/perf_profile.gd").new()
	profile.name = "PerfProfile"
	root.add_child(profile)
	var net: Node = load("res://scripts/net_client.gd").new()
	net.name = "Net"
	root.add_child(net)
	ProjectSettings.set_setting("twinverse/multiplayer/relay_url", "ws://127.0.0.1:9080")
	net.connect("joined", _on_joined)
	net.connect("edit_received", _on_edit)
	net.connect("chat_received", _on_chat)
	net.call("join", "duo", my_id, "k1")
	print("%s: joining" % my_id)
	await create_timer(1.0).timeout
	# Wait for the room, then build the world on the room's seed.
	for i in range(60):
		if room_seed != 0:
			break
		await create_timer(0.2).timeout
	print("%s: room seed %d" % [my_id, room_seed])
	if room_seed != 0:
		ProjectSettings.set_setting("game/runtime_world_seed", room_seed)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await create_timer(8.0).timeout
	world = get_first_node_in_group("world")
	player = get_first_node_in_group("player")
	if player != null:
		chat = player.get_node_or_null("Chat")
	print("%s: world up, seed %d" % [my_id, int(world.call("get_world_seed")) if world != null else -1])

	# Walk forward for a moment, then look down and hold break on what is underfoot.
	if player != null:
		player.call("set_touch_move", Vector2(0.0, -1.0))
		await create_timer(1.5).timeout
		player.call("set_touch_move", Vector2.ZERO)
		var pivot: Node3D = player.get_node_or_null("CameraPivot")
		if pivot != null:
			pivot.rotation.x = -1.25
		await create_timer(0.6).timeout
		player.call("set_touch_mining", true)
		await create_timer(2.5).timeout
		player.call("set_touch_mining", false)
		await create_timer(1.0).timeout
		if chat != null:
			chat.call("_on_submitted", "hello from %s" % my_id)
	await create_timer(4.0).timeout
	if chat != null:
		print("%s: panel says [%s]" % [my_id, String(chat.get("_log").text).replace("\n", " | ")])
	if world != null:
		var now: Array[String] = []
		for entry in edits_seen:
			var spot_text: String = entry.split("->")[0]
			var bits: PackedStringArray = spot_text.trim_prefix("(").trim_suffix(")").split(", ")
			var pos: Vector3i = Vector3i(int(bits[0]), int(bits[1]), int(bits[2]))
			var held: String = String(world.call("get_block_type", pos))
			now.append("%s holds %s" % [spot_text, held if not held.is_empty() else "air"])
		print("%s: settled %s" % [my_id, str(now)])
	print("%s: edits seen %s" % [my_id, str(edits_seen)])
	print("%s: chat seen %s" % [my_id, str(chat_seen)])
	var img: Image = root.get_texture().get_image()
	img.save_png("/tmp/client_%s.png" % my_id)
	print("%s: frame saved %dx%d" % [my_id, img.get_width(), img.get_height()])
	quit()


func _on_joined(seed_value: int, _edits: Array) -> void:
	room_seed = seed_value


func _on_edit(pos: Vector3i, block_type: String) -> void:
	edits_seen.append("%s->%s" % [str(pos), block_type if not block_type.is_empty() else "air"])
	# What the world holds at that spot now, which is the thing that matters.
	if world != null:
		var held: String = String(world.call("get_block_type", pos))
		edits_seen[-1] += " (world holds %s)" % (held if not held.is_empty() else "air")


func _on_chat(peer_id: String, text: String) -> void:
	chat_seen.append("%s: %s" % [peer_id, text])
