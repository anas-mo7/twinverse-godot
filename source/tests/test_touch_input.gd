extends SceneTree

## Checks that the on-screen stick actually drives the player and that the
## touch look path rotates the camera.

func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    for i in 240:
        await process_frame
    var player: Node3D = get_first_node_in_group("player") as Node3D
    for i in 60:
        await physics_frame
    var start: Vector3 = player.global_position
    player.call("set_touch_move", Vector2(0.0, -1.0))
    for i in 90:
        await physics_frame
    var moved: Vector3 = player.global_position
    player.call("set_touch_move", Vector2.ZERO)
    var yaw_before: float = float(player.get("_yaw"))
    player.call("touch_look", Vector2(40.0, 0.0))
    var yaw_after: float = float(player.get("_yaw"))
    print("start=", start, " after stick=", moved, " distance=", start.distance_to(moved))
    print("yaw before=", yaw_before, " after=", yaw_after)
    print("RESULT moved=", start.distance_to(moved) > 0.5, " looked=", absf(yaw_after - yaw_before) > 0.01)
    quit(0)
