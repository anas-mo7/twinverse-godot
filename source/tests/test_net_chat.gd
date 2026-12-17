extends SceneTree
## Headless check of the chat path: joins a room, sends one message, and prints
## whatever comes back from the other side. Run with the local relay up.

func _init() -> void:
	var net: Node = load("res://scripts/net_client.gd").new()
	net.name = "Net"
	root.add_child(net)
	net.chat_received.connect(func(peer_id: String, text: String) -> void:
		print("CHAT_IN from=%s text=%s" % [peer_id, text]))
	net.link_changed.connect(func(ok: bool, detail: String) -> void:
		print("LINK ok=%s detail=%s" % [ok, detail]))
	ProjectSettings.set_setting("twinverse/multiplayer/relay_url", "ws://127.0.0.1:9080")
	net.join("chatroom", "godot", "k1")
	var sent: bool = false
	for i in range(120):
		await create_timer(0.1).timeout
		if net.is_joined and not sent:
			sent = net.send_chat("hello from godot")
			print("CHAT_OUT sent=%s" % sent)
		if i == 60:
			break
	print("DONE")
	quit()
