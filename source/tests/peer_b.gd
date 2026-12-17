extends SceneTree

## Player B: joins the same room and checks what it received from A.

func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    for i in 120:
        await process_frame
    ProjectSettings.set_setting("twinverse/multiplayer/relay_url", "ws://127.0.0.1:9080")
    var net: Node = root.get_node_or_null("Net")
    var profile: Node = root.get_node_or_null("PerfProfile")
    net.call("join", "DUO1", OS.get_environment("PEER_ID") if OS.get_environment("PEER_ID") != "" else String(profile.get("player_id")))
    for i in 300:
        await process_frame
        if bool(net.get("is_joined")):
            break
    var world: Node = get_first_node_in_group("voxel_world")
    var pos := Vector3i(2, 40, 2)
    var seen_type: String = ""
    var peers: int = 0
    for i in 400:
        await process_frame
        seen_type = String(world.get("_edits").get(pos, "")) if world.get("_edits") != null else ""
        peers = int(get_first_node_in_group("remote_peers").call("peer_count"))
        if seen_type != "" and peers > 0:
            break
    print("B joined=", bool(net.get("is_joined")), " seed=", int(net.get("room_seed")))
    print("B sees block at ", pos, " = '", seen_type, "'")
    print("B sees avatars=", peers)
    print("RESULT block_from_A=", seen_type != "", " avatar_from_A=", peers > 0)
    quit(0)
