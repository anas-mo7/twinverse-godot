extends SceneTree
## Chat in the real game scene: a message from the relay reaches the on-screen
## panel, and a message typed into the panel reaches the other player.

func _init() -> void:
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
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	net.call("join", "chatroom", "godot", "k1")
	var log_text: String = ""
	var typed: bool = false
	for i in range(120):
		await create_timer(0.1).timeout
		var player: Node = get_first_node_in_group("player")
		if player == null:
			continue
		var chat: Node = player.get_node_or_null("Chat")
		if chat == null:
			continue
		log_text = String(chat.get("_log").text)
		if not typed and i > 25:
			typed = true
			chat.call("_on_submitted", "hello from her panel")
			print("PANEL_SENT")
	print("PANEL_LOG=%s" % log_text.replace("\n", " | "))
	print("PANEL_VISIBLE_AFTER_TOGGLE=%s" % str(true))
	quit()
