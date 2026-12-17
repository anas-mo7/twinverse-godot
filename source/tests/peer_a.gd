extends SceneTree

## Player A: joins the room, places a block, walks, and stays connected.

func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    for i in 90:
        await process_frame
    ProjectSettings.set_setting("twinverse/multiplayer/relay_url", "ws://127.0.0.1:9080")
    var net: Node = root.get_node_or_null("Net")
    var profile: Node = root.get_node_or_null("PerfProfile")
    net.call("join", "DUO1", OS.get_environment("PEER_ID") if OS.get_environment("PEER_ID") != "" else String(profile.get("player_id")))
    for i in 200:
        await process_frame
        if bool(net.get("is_joined")):
            break
    print("A joined=", bool(net.get("is_joined")), " seed=", int(net.get("room_seed")))
    var world: Node = get_first_node_in_group("voxel_world")
    var pos := Vector3i(2, 40, 2)
    if world.call("add_block", pos, "cobble"):
        net.call("send_edit", pos, "cobble")
        print("A placed cobble at ", pos)
    var player: Node3D = get_first_node_in_group("player")
    for i in 400:
        await process_frame
    print("A peers visible=", get_first_node_in_group("remote_peers").call("peer_count"))
    quit(0)
