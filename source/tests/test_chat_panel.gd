extends SceneTree

func _init() -> void:
	var panel: Node = load("res://scripts/chat_panel.gd").new()
	root.add_child(panel)
	await process_frame
	var got: Array[String] = []
	panel.submitted.connect(func(t: String) -> void: got.append(t))
	panel.add_message("Malak", "look at the arch")
	panel.add_message("Anas", "coming")
	var log_text: String = panel._log.text
	print("LOG=%s" % log_text.replace("\n", " | "))
	print("LINES=%d" % panel._lines.size())
	panel._field.text = "  hello there  "
	panel._on_submitted(panel._field.text)
	print("SUBMITTED=%s" % str(got))
	panel.set_link(false, "No relay host is configured yet, so rooms are offline.")
	print("OFFLINE editable=%s status=%s field_text=%s" % [panel._field.editable, panel._status.visible, panel._field.placeholder_text])
	panel.set_link(true, "joined room x")
	print("ONLINE editable=%s status=%s" % [panel._field.editable, panel._status.visible])
	panel.set_open(true)
	print("OPEN=%s visible=%s" % [panel.is_open(), panel._panel.visible])
	var story: Node = load("res://scripts/twinverse_story.gd").new()
	print("STORY seed=%d room=%s name=%s msg=%s" % [story.MALAK_WORLD_SEED, story.MALAK_ROOM_CODE, story.MALAK_STATION_NAME, story.MALAK_MESSAGE])
	quit()
