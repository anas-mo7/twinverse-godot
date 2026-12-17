extends SceneTree
## Her world in the real game scene: the travel station carries her name and the
## message node holds the story text. Autoloads are added by hand because
## --script mode does not load them.

func _init() -> void:
	var story: Node = load("res://scripts/twinverse_story.gd").new()
	story.name = "Story"
	root.add_child(story)
	var profile: Node = load("res://scripts/perf_profile.gd").new()
	profile.name = "PerfProfile"
	root.add_child(profile)
	print("STORY seed=%d room=%s name=%s malak_build=%s seed_for_malak_room=%d" % [
		int(story.get("MALAK_WORLD_SEED")), String(story.get("MALAK_ROOM_CODE")),
		String(story.get("MALAK_STATION_NAME")), story.call("is_malak_build"),
		int(story.call("seed_for_room", "malak"))])
	ProjectSettings.set_setting("game/runtime_world_seed", 240906)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	var station_text: String = "<none>"
	var message_text: String = "<none>"
	var message_visible: String = "<none>"
	for i in range(90):
		await create_timer(0.1).timeout
		var world: Node = get_first_node_in_group("world")
		if world != null:
			var station: Node = world.get_node_or_null("StationName")
			var message: Node = world.get_node_or_null("MessageForMalak")
			if station != null:
				station_text = "%s at %s" % [station.text, str(station.global_position.round())]
			if message != null:
				message_text = message.text
				message_visible = str(message.visible)
			if station != null and message != null and i > 20:
				break
	print("STATION=%s" % station_text)
	print("MESSAGE=%s visible=%s" % [message_text, message_visible])
	quit()
