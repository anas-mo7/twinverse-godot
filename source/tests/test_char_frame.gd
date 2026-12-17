extends SceneTree

## Native close-up of Malak's face, then the wardrobe screen at a short height.

func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    for i in 90:
        await process_frame
    var player: Node3D = get_first_node_in_group("player")
    var companion: Node3D = get_first_node_in_group("companion")
    player.set_physics_process(false)
    player.visible = false
    companion.rotation.y = 0.0
    var cam: Camera3D = player.get_node("CameraPivot/Camera3D")
    cam.fov = 38.0
    var target: Vector3 = companion.global_position + Vector3(0.0, 1.45, 0.0)
    cam.global_position = target + Vector3(0.0, 0.12, -1.6)
    cam.look_at(target, Vector3.UP)
    for i in 20:
        await process_frame
    root.get_texture().get_image().save_png("/tmp/chars.png")
    # Wardrobe at a deliberately short window height.
    DisplayServer.window_set_size(Vector2i(960, 420))
    await process_frame
    var menu: Node = root.get_node_or_null("GameSettingsMenu")
    menu.call("open")
    menu.call("_show_wardrobe")
    for i in 20:
        await process_frame
    root.get_texture().get_image().save_png("/tmp/wardrobe_short.png")
    print("saved")
    quit(0)
