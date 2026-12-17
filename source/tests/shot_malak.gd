extends SceneTree
## Renders her world on a real GPU-less display (xvfb) and saves two frames:
## the station carrying her name with the message at its foot, and the same view
## with the chat panel open.

func _init() -> void:
	var story: Node = load("res://scripts/twinverse_story.gd").new()
	story.name = "Story"
	root.add_child(story)
	var profile: Node = load("res://scripts/perf_profile.gd").new()
	profile.name = "PerfProfile"
	root.add_child(profile)
	root.size = Vector2i(540, 1170)
	ProjectSettings.set_setting("game/runtime_world_seed", 240906)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await create_timer(7.0).timeout
	var world: Node = get_first_node_in_group("world")
	var player: Node3D = get_first_node_in_group("player")
	if player == null or world == null:
		print("SHOT_FAIL no player or world")
		quit()
		return
	# A free camera, so the frame is framed rather than fallen into: her view as
	# she comes up the path, looking at the station from a few steps back.
	var station: Node3D = world.get_node_or_null("StationName")
	var base_y: float = float(world.call("get_spawn_height"))
	if station != null:
		base_y = station.global_position.y - 6.0
	var cam: Camera3D = Camera3D.new()
	root.add_child(cam)
	cam.current = true
	cam.fov = 70.0
	cam.global_position = Vector3(6.0, base_y + 4.2, -4.5)
	cam.look_at(Vector3(4.2, base_y + 4.4, 6.0), Vector3.UP)
	# The desktop-only dev hint has no business in a phone frame.
	for panel: Node in get_nodes_in_group("debug_panel"):
		if panel is CanvasItem:
			(panel as CanvasItem).visible = false
		elif panel is CanvasLayer:
			(panel as CanvasLayer).visible = false
	await create_timer(2.5).timeout
	var img: Image = root.get_texture().get_image()
	img.save_png("/tmp/herworld.png")
	print("SHOT1 %dx%d" % [img.get_width(), img.get_height()])
	player.call("toggle_chat")
	await create_timer(1.5).timeout
	img = root.get_texture().get_image()
	img.save_png("/tmp/herchat.png")
	print("SHOT2 %dx%d" % [img.get_width(), img.get_height()])
	quit()
