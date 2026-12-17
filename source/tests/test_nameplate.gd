extends SceneTree

## Nameplate at three distances: 1.0 m (should be hidden), 5 m and 18 m.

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
    cam.fov = 55.0
    var head: Vector3 = companion.global_position + Vector3(0.0, 1.4, 0.0)
    for entry: Array in [[1.0, "/tmp/np_near.png"], [5.0, "/tmp/np_mid.png"], [18.0, "/tmp/np_far.png"]]:
        var dist: float = float(entry[0])
        cam.global_position = head + Vector3(0.0, 0.2, -dist)
        cam.look_at(head, Vector3.UP)
        for i in 8:
            await process_frame
        root.get_texture().get_image().save_png(String(entry[1]))
        print("saved ", entry[1])
    quit(0)
