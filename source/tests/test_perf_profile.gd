extends SceneTree

func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    for i in 120:
        await process_frame
    var profile: Node = root.get_node_or_null("PerfProfile")
    var world: Node = get_first_node_in_group("voxel_world")
    print("phone_class=", profile.call("is_phone_class"),
        " profile_distance=", profile.get("render_distance"),
        " world_distance=", world.get("render_distance"),
        " render_scale=", root.scaling_3d_scale)
    quit(0)
