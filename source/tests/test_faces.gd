extends SceneTree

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
    companion.apply_outfit("classic")
    var cam: Camera3D = player.get_node("CameraPivot/Camera3D")
    cam.fov = 45.0
    var head: Vector3 = companion.global_position + Vector3(0.0, 1.45, 0.0)
    cam.global_position = head + Vector3(0.15, 0.1, -1.9)
    cam.look_at(head, Vector3.UP)
    for i in 10:
        await process_frame
    root.get_texture().get_image().save_png("/tmp/face_malak.png")
    print("saved")
    quit(0)
