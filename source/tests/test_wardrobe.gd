extends SceneTree

func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    for i in 120:
        await process_frame
    var profile: Node = root.get_node_or_null("PerfProfile")
    var companion: Node = get_first_node_in_group("companion")
    var player: Node = get_first_node_in_group("player")
    print("companion=", companion != null, " player=", player != null)
    var torso: MeshInstance3D = companion.get_node("Character/Torso")
    companion.call("apply_outfit", "classic")
    var before: Color = (torso.material_override as StandardMaterial3D).albedo_color
    companion.call("apply_outfit", "forest")
    var after: Color = (torso.material_override as StandardMaterial3D).albedo_color
    print("malak torso before=", before, " after=", after)
    profile.call("set_outfit", "malak", "sky")
    print("saved outfit=", profile.call("outfit_for", "malak"))
    var menu: Node = root.get_node_or_null("GameSettingsMenu")
    menu.call("_show_wardrobe")
    var buttons: int = 0
    var vbox: Node = menu.get("_vbox")
    for child in vbox.get_children():
        if child is Button:
            buttons += 1
    print("wardrobe buttons=", buttons)
    quit(0)
