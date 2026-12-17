extends SceneTree

## Headless check of the block-feel pieces that milestone 1 depends on:
## the aim ray, the ghost highlight on the looked-at face, the crack-overlay
## stages, and block removal/placement in the world.

func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    var player: Node3D = null
    for i in 240:
        await process_frame
        player = get_first_node_in_group("player") as Node3D
        if player != null:
            break
    var world: Node = player.get("_world")
    Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
    player.set("_pitch", -1.35)
    player.get_node("CameraPivot").rotation.x = -1.35
    for i in 60:
        await physics_frame
    var hit: Dictionary = player.call("_camera_ray_hit")
    print("1. aim ray hit=", hit.get("position"), " normal=", hit.get("normal"))
    var target: Vector3i = Vector3i((hit["position"] - (hit["normal"] as Vector3) * 0.5).round())
    print("   target block=", target, " type=", world.call("get_block_type", target))
    var highlight: Node3D = player.get("_block_highlight")
    print("2. ghost highlight visible=", highlight.visible, " at=", highlight.global_position,
        " (target centre=", Vector3(target) + Vector3(0.5, 0.5, 0.5), ")")
    # Crack overlay: the mining path drives it with a 0..1 progress value.
    player.call("_set_crack_alpha", 0.35)
    var overlay: MeshInstance3D = player.get("_crack_overlay")
    print("3. crack overlay at 35%: visible=", overlay.visible, " stage=", player.get("_current_crack_stage"))
    player.call("_set_crack_alpha", 0.9)
    print("   at 90%: stage=", player.get("_current_crack_stage"))
    player.call("_set_crack_alpha", 0.0)
    print("   at 0%: visible=", overlay.visible)
    # World edit: break the aimed block, then put one back on the face.
    world.call("set_block", target, "")
    await physics_frame
    print("4. after break, block type=", "'", world.call("get_block_type", target), "'")
    world.call("set_block", target + Vector3i(0, 1, 0), "cobble")
    await physics_frame
    print("   after place, block above=", "'", world.call("get_block_type", target + Vector3i(0, 1, 0)), "'")
    quit(0)
