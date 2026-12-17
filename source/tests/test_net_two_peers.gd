extends SceneTree

## Two clients, one relay, in one process: proves the join handshake, the shared
## seed, block-edit sync, and a rejoin picking the world back up.

func _make_client(id: String, room: String) -> Node:
    var c: Node = load("res://scripts/net_client.gd").new()
    c.name = "Net_" + id
    root.add_child(c)
    c.call("join", room, id)
    return c


func _initialize() -> void:
    var a: Node = _make_client("anas", "TEST1")
    var b: Node = _make_client("malak", "TEST1")
    for i in 200:
        await process_frame
        if bool(a.get("is_joined")) and bool(b.get("is_joined")):
            break
    print("A joined=", bool(a.get("is_joined")), " seed=", int(a.get("room_seed")))
    print("B joined=", bool(b.get("is_joined")), " seed=", int(b.get("room_seed")))
    print("same seed=", int(a.get("room_seed")) == int(b.get("room_seed")))

    var got_edit: Array = []
    b.connect("edit_received", func(pos: Vector3i, t: String): got_edit.append([pos, t]))
    var got_peer: Array = []
    b.connect("peer_state", func(id: String, pos: Vector3, yaw: float): got_peer.append([id, pos, yaw]))

    a.call("send_edit", Vector3i(3, 40, 5), "cobble")
    a.call("send_state", Vector3(1.5, 41.0, -2.0), 0.7)
    for i in 60:
        await process_frame
    print("B received edit=", got_edit)
    print("B received peer state=", got_peer)

    # Rejoin: A leaves and comes back; the relay must hand the world back.
    a.call("leave")
    for i in 30:
        await process_frame
    var c: Node = _make_client("anas", "TEST1")
    var rejoin_edits: Array = []
    c.connect("joined", func(seed_value: int, edits: Array): rejoin_edits.append_array(edits))
    for i in 150:
        await process_frame
        if not rejoin_edits.is_empty():
            break
    print("rejoin seed=", int(c.get("room_seed")), " edits restored=", rejoin_edits)
    print("RESULT handshake=", bool(a.get("is_joined")), " seed_sync=", int(a.get("room_seed")) == int(b.get("room_seed")),
        " edit_sync=", not got_edit.is_empty(), " state_sync=", not got_peer.is_empty(),
        " rejoin=", not rejoin_edits.is_empty())
    quit(0)
