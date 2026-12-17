extends SceneTree

## Renders one real frame with the ghost highlight and the crack overlay on,
## so the block feel can be inspected as pixels and not only as state.

func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    for i in 300:
        await process_frame
    var player: Node3D = get_first_node_in_group("player") as Node3D
    Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
    player.set("_pitch", -0.95)
    player.get_node("CameraPivot").rotation.x = -0.95
    for i in 90:
        await physics_frame
        await process_frame
    player.call("_set_crack_alpha", 0.62)
    for i in 12:
        await process_frame
    var img: Image = root.get_texture().get_image()
    img.save_png("/tmp/proof.png")
    print("saved proof.png size=", img.get_size())
    quit(0)
