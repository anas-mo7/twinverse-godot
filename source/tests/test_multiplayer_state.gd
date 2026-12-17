extends SceneTree

## What the two multiplayer buttons actually do today.

func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    for i in 60:
        await process_frame
    var mgr: Node = root.get_node_or_null("MpManager")
    print("settings: relay_url='", ProjectSettings.get_setting("ziva/multiplayer/relay_url", "<missing>"),
        "' user_id='", ProjectSettings.get_setting("ziva/multiplayer/user_id", "<missing>"),
        "' game_id='", ProjectSettings.get_setting("ziva/multiplayer/game_id", "<missing>"), "'")
    var code: String = String(mgr.call("create_room"))
    print("create_room returned '", code, "'")
    print("join_room('1234') returned ", bool(mgr.call("join_room", "1234")))
    print("is_active=", bool(mgr.call("is_active")))
    print("debug: ", String(mgr.call("get_last_connection_debug")))
    quit(0)
