extends SceneTree
## What a player sees when the room link dies and comes back: the banner text,
## second by second, plus a chat line after the reconnect to prove it works.

var banner: Node = null
var net: Node = null
var last_text: String = ""


func _init() -> void:
	var story: Node = load("res://scripts/twinverse_story.gd").new()
	story.name = "Story"
	root.add_child(story)
	var profile: Node = load("res://scripts/perf_profile.gd").new()
	profile.name = "PerfProfile"
	root.add_child(profile)
	net = load("res://scripts/net_client.gd").new()
	net.name = "Net"
	root.add_child(net)
	ProjectSettings.set_setting("twinverse/multiplayer/relay_url", "ws://127.0.0.1:9080")
	net.call("join", "duo", "anas", OS.get_environment("ROOM_KEY"))
	var seed_value: int = 0
	for i in range(50):
		if int(net.get("room_seed")) != 0:
			seed_value = int(net.get("room_seed"))
			break
		await create_timer(0.2).timeout
	if seed_value != 0:
		ProjectSettings.set_setting("game/runtime_world_seed", seed_value)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await create_timer(6.0).timeout
	var player: Node = get_first_node_in_group("player")
	if player != null:
		banner = player.get_node_or_null("LinkBanner")
	print("BANNER_PRESENT=%s" % str(banner != null))
	var started: int = Time.get_ticks_msec()
	for i in range(30):
		await create_timer(0.5).timeout
		var elapsed: int = int((Time.get_ticks_msec() - started) / 1000.0)
		var text: String = String(banner.call("current_text")) if banner != null else ""
		var showing: bool = bool(banner.call("is_showing")) if banner != null else false
		if text != last_text:
			last_text = text
			print("t=%ds showing=%s text=[%s]" % [elapsed, str(showing), text])
		if elapsed == 45 and net != null:
			net.call("send_chat", "after reconnect")
			print("t=%ds sent chat, joined=%s" % [elapsed, str(net.get("is_joined"))])
	print("FINAL joined=%s banner=[%s]" % [str(net.get("is_joined")), last_text])
	quit()
