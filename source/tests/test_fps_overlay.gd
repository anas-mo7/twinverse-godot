extends SceneTree

func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    for i in 60:
        await process_frame
    var profile: Node = root.get_node_or_null("PerfProfile")
    profile.call("set_show_fps", true)
    for i in 90:
        await process_frame
    var overlay: CanvasLayer = scene.get_node_or_null("FpsOverlay")
    var label: Label = overlay.get_child(0) if overlay != null else null
    print("visible=", overlay.visible, " text='", label.text, "'")
    quit(0)
