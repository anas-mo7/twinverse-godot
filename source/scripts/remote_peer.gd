class_name RemotePeers
extends Node3D

## Avatars for the other player(s) in the room, driven by relay state packets.

const CHARACTER_SCENE: PackedScene = preload("res://scenes/character.tscn")
const LERP_RATE: float = 12.0

var _avatars: Dictionary = {}  # peer id -> {node, target_pos, target_yaw}


func _ready() -> void:
	add_to_group("remote_peers")
	var net: Node = get_node_or_null("/root/Net")
	if net == null:
		return
	net.connect("peer_joined", _on_peer_joined)
	net.connect("peer_left", _on_peer_left)
	net.connect("peer_state", _on_peer_state)


func _on_peer_joined(peer_id: String) -> void:
	if _avatars.has(peer_id):
		return
	var node: Node3D = CHARACTER_SCENE.instantiate()
	add_child(node)
	AvatarSkin.apply_outfit(node, "anas", "explorer")
	AvatarSkin.dress(node, "anas")
	var label: Label3D = Label3D.new()
	label.text = peer_id
	label.fixed_size = true
	label.font_size = 24
	label.pixel_size = 0.0012
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0.0, 2.15, 0.0)
	node.add_child(label)
	_avatars[peer_id] = {"node": node, "target_pos": Vector3.ZERO, "target_yaw": 0.0, "has_state": false}


func _on_peer_left(peer_id: String) -> void:
	if not _avatars.has(peer_id):
		return
	var entry: Dictionary = _avatars[peer_id] as Dictionary
	var node: Node3D = entry["node"] as Node3D
	if is_instance_valid(node):
		node.queue_free()
	_avatars.erase(peer_id)


func _on_peer_state(peer_id: String, position: Vector3, yaw: float) -> void:
	if not _avatars.has(peer_id):
		_on_peer_joined(peer_id)
	var entry: Dictionary = _avatars[peer_id] as Dictionary
	entry["target_pos"] = position
	entry["target_yaw"] = yaw
	entry["has_state"] = true


func _process(delta: float) -> void:
	for entry_variant: Variant in _avatars.values():
		var entry: Dictionary = entry_variant as Dictionary
		if not bool(entry.get("has_state", false)):
			continue
		var node: Node3D = entry["node"] as Node3D
		if not is_instance_valid(node):
			continue
		node.global_position = node.global_position.lerp(
			entry["target_pos"] as Vector3, clampf(LERP_RATE * delta, 0.0, 1.0))
		node.rotation.y = lerp_angle(node.rotation.y, float(entry["target_yaw"]), clampf(LERP_RATE * delta, 0.0, 1.0))


func peer_count() -> int:
	return _avatars.size()
