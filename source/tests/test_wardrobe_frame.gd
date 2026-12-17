extends SceneTree

## Renders the wardrobe screen at native resolution for inspection.

func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    for i in 90:
        await process_frame
    var menu: Node = root.get_node_or_null("GameSettingsMenu")
    menu.call("open")
    menu.call("_show_wardrobe")
    for i in 20:
        await process_frame
    var img: Image = root.get_texture().get_image()
    img.save_png("/tmp/wardrobe.png")
    print("saved ", img.get_size())
    quit(0)
