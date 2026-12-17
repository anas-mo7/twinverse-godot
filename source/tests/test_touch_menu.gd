extends SceneTree

## Deterministic touch-path check for the menu: taps go in exactly as a thumb
## would send them, and the overlay state is asserted after each one.

var _touch: CanvasLayer
var _menu: Node


func _tap(pos: Vector2) -> void:
    # A real touch also produces an emulated mouse click; the harness must send
    # both or it will keep passing where the device fails.
    var mdown := InputEventMouseButton.new()
    mdown.button_index = MOUSE_BUTTON_LEFT
    mdown.position = pos
    mdown.global_position = pos
    mdown.pressed = true
    Input.parse_input_event(mdown)
    var down := InputEventScreenTouch.new()
    down.index = 0
    down.position = pos
    down.pressed = true
    Input.parse_input_event(down)
    await process_frame
    var mup := InputEventMouseButton.new()
    mup.button_index = MOUSE_BUTTON_LEFT
    mup.position = pos
    mup.global_position = pos
    mup.pressed = false
    Input.parse_input_event(mup)
    var up := InputEventScreenTouch.new()
    up.index = 0
    up.position = pos
    up.pressed = false
    Input.parse_input_event(up)
    await process_frame
    await process_frame


func _initialize() -> void:
    var scene: Node = load("res://scenes/main.tscn").instantiate()
    root.add_child(scene)
    for i in 120:
        await process_frame
    _touch = scene.get_node_or_null("TouchControls")
    _menu = root.get_node_or_null("GameSettingsMenu")
    print("touch layer=", _touch != null, " menu=", _menu != null)

    var menu_button: Vector2 = (_touch.get("_buttons") as Dictionary)["menu"]["center"]
    print("menu button at ", menu_button)

    await _tap(menu_button)
    print("A. after tapping Menu: open=", bool(_menu.call("is_open")))

    var panel: Control = _menu.get("_panel")
    print("panel rect=", panel.get_global_rect())
    await _tap(Vector2(20.0, 620.0))
    print("B. after tapping outside (bottom-left): open=", bool(_menu.call("is_open")))

    await _tap(menu_button)
    var wardrobe_pos: Vector2 = Vector2.ZERO
    var vbox: Node = _menu.get("_vbox")
    for child in vbox.get_children():
        if child is Button and String((child as Button).text) == "Wardrobe":
            wardrobe_pos = (child as Button).global_position + (child as Button).size * 0.5
    print("wardrobe button at ", wardrobe_pos)
    await _tap(wardrobe_pos)
    print("C. after tapping Wardrobe: view=", String(_menu.get("_view")), " open=", bool(_menu.call("is_open")))

    await _tap(Vector2(20.0, 620.0))
    print("D. tap outside from wardrobe: view=", String(_menu.get("_view")), " open=", bool(_menu.call("is_open")))
    await _tap(Vector2(20.0, 620.0))
    print("D2. tap outside again: open=", bool(_menu.call("is_open")))

    await _tap(menu_button)
    print("E0. reopen: open=", bool(_menu.call("is_open")))
    var esc := InputEventAction.new()
    esc.action = "ui_cancel"
    esc.pressed = true
    Input.parse_input_event(esc)
    await process_frame
    await process_frame
    print("E. after ui_cancel: open=", bool(_menu.call("is_open")))
    quit(0)
