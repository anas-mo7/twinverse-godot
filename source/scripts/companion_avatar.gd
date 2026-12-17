class_name CompanionAvatar
extends Node3D

## A second character standing in the world with its own skin.
##
## Milestone 1 needs both characters present before the server exists, so this
## node drops one avatar next to the spawn point, snaps it to the ground with a
## downward ray, and faces it at the player. When the real second player joins
## over the network, the remote-player path replaces this node.

const CHARACTER_SCENE: PackedScene = preload("res://scenes/character.tscn")

@export var display_name: String = "Malak"
@export var palette_id: String = "malak"
## Which character this avatar is, for skin and wardrobe lookups.
@export var character_id: String = "malak"
## Where the character stands, relative to the player's spawn point.
@export var spawn_offset: Vector3 = Vector3(2.4, 0.0, -2.2)
## Set false to leave the character exactly where the scene placed it.
@export var snap_to_ground: bool = true

var _character: Node3D
var _placed: bool = false
var _frames_waited: int = 0


func _ready() -> void:
    _character = CHARACTER_SCENE.instantiate()
    add_child(_character)
    var outfit: String = "classic"
    var profile: Node = get_node_or_null("/root/PerfProfile")
    if profile != null:
        outfit = String(profile.call("outfit_for", character_id))
    AvatarSkin.apply_outfit(_character, character_id, outfit)
    AvatarSkin.dress(_character, character_id)
    if snap_to_ground:
        position = spawn_offset
    _add_name_tag()
    add_to_group("companion")


func apply_outfit(outfit_id: String) -> void:
    if _character != null:
        AvatarSkin.apply_outfit(_character, character_id, outfit_id)


func _physics_process(_delta: float) -> void:
    if not snap_to_ground or _placed:
        return
    _frames_waited += 1
    var ground: Variant = _ground_below()
    if ground != null:
        global_position.y = float(ground)
        _placed = true
        _face_player()
    elif _frames_waited > 240:
        # Terrain colliders never appeared (should not happen near spawn), so
        # fall back to the player's own height rather than hovering forever.
        var player: Node3D = get_tree().get_first_node_in_group("player") as Node3D
        if player != null:
            global_position.y = player.global_position.y
        _placed = true
        _face_player()


func _ground_below() -> Variant:
    var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
    if space == null:
        return null
    var from: Vector3 = global_position + Vector3(0.0, 40.0, 0.0)
    var to: Vector3 = global_position + Vector3(0.0, -40.0, 0.0)
    var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to)
    var hit: Dictionary = space.intersect_ray(query)
    if hit.is_empty():
        return null
    return (hit["position"] as Vector3).y


func _face_player() -> void:
    var player: Node3D = get_tree().get_first_node_in_group("player") as Node3D
    if player == null:
        return
    var flat: Vector3 = player.global_position - global_position
    flat.y = 0.0
    if flat.length() > 0.01:
        rotation.y = atan2(-flat.x, -flat.z)


func _add_name_tag() -> void:
    var label: Label3D = Label3D.new()
    label.text = display_name
    # Constant screen size at any distance: a nameplate must not swell to fill
    # the screen when the camera is close.
    label.fixed_size = true
    label.font_size = 26
    label.pixel_size = 0.0012
    label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    label.no_depth_test = true
    label.position = Vector3(0.0, 2.15, 0.0)
    label.modulate = Color(1.0, 1.0, 1.0, 0.92)
    label.outline_size = 10
    label.outline_modulate = Color(0.05, 0.05, 0.08, 0.85)
    # Fade out when the camera is right on top of her or far away.
    label.visibility_range_begin = 1.6
    label.visibility_range_end = 26.0
    label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
    add_child(label)
