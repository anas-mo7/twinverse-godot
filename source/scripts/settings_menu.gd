class_name SettingsMenu
extends CanvasLayer

## Pause / settings overlay. Opens when the player presses Esc. Surfaces three
## actions: Back to Game, Create Multiplayer Room, Join Multiplayer Room.
##
## - Create generates a fresh 4-digit code via MultiplayerManager and displays
##   it so the host can share it.
## - Join prompts for a code and connects to that room.

signal opened
signal closed

const PANEL_WIDTH: float = 380.0
const BTN_HEIGHT: float = 46.0
const MAIN_MENU_SCENE: String = "res://scenes/main_menu.tscn"

const VIEW_MAIN: String = "main"
const VIEW_CODE: String = "code"
const VIEW_JOIN: String = "join"
const VIEW_STATUS: String = "status"

var _overlay: ColorRect
var _panel: PanelContainer
var _vbox: VBoxContainer
var _multiplayer_mgr: Node
var _is_open: bool = false
var _view: String = VIEW_MAIN
# What we were attempting when the relay handshake started — drives the
# message shown on connection_failed. "" = no pending action.
var _pending_action: String = ""
var _wardrobe_list: VBoxContainer


func _enter_tree() -> void:
    add_to_group("settings_menu")



func _ready() -> void:
    layer = 50
    _build_ui()
    visible = false
    var mgrs: Array = get_tree().get_nodes_in_group("multiplayer_manager")
    if not mgrs.is_empty():
        _multiplayer_mgr = mgrs[0]
        _multiplayer_mgr.room_created.connect(_on_room_created)
        _multiplayer_mgr.room_joined.connect(_on_room_joined)
        _multiplayer_mgr.connection_failed.connect(_on_connection_failed)
        _multiplayer_mgr.disconnected.connect(_on_disconnected)


# ------------------------- public API -------------------------

func is_open() -> bool:
    return _is_open


func open() -> void:
    if _is_open:
        return
    _is_open = true
    visible = true
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    _show_main()
    opened.emit()


func close() -> void:
    if not _is_open:
        return
    _is_open = false
    visible = false
    Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
    closed.emit()


# ------------------------- UI construction -------------------------

func _build_ui() -> void:
    _overlay = ColorRect.new()
    _overlay.color = Color(0.0, 0.0, 0.0, 0.55)
    _overlay.set_anchors_preset(Control.PRESET_FULL_RECT, true)
    _overlay.mouse_filter = Control.MOUSE_FILTER_STOP
    _overlay.gui_input.connect(_on_overlay_input)
    add_child(_overlay)

    var center: CenterContainer = CenterContainer.new()
    center.set_anchors_preset(Control.PRESET_FULL_RECT, true)
    center.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(center)

    _panel = PanelContainer.new()
    _panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
    var style: StyleBoxFlat = StyleBoxFlat.new()
    style.bg_color = Color(0.72, 0.72, 0.72, 0.96)
    style.border_color = Color(0.18, 0.18, 0.18, 1.0)
    style.border_width_left = 4
    style.border_width_right = 4
    style.border_width_top = 4
    style.border_width_bottom = 4
    style.content_margin_left = 22
    style.content_margin_right = 22
    style.content_margin_top = 20
    style.content_margin_bottom = 20
    _panel.add_theme_stylebox_override("panel", style)
    center.add_child(_panel)

    _vbox = VBoxContainer.new()
    _vbox.add_theme_constant_override("separation", 12)
    _panel.add_child(_vbox)


func _clear_vbox() -> void:
    for child in _vbox.get_children():
        _vbox.remove_child(child)
        child.queue_free()


func _make_title(text: String, size: int = 24) -> Label:
    var l: Label = Label.new()
    l.text = text
    l.add_theme_font_size_override("font_size", size)
    l.add_theme_color_override("font_color", Color(0.08, 0.08, 0.08, 1))
    l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    return l


func _make_subtle(text: String) -> Label:
    var l: Label = Label.new()
    l.text = text
    l.add_theme_font_size_override("font_size", 14)
    l.add_theme_color_override("font_color", Color(0.18, 0.18, 0.18, 1))
    l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    l.custom_minimum_size = Vector2(PANEL_WIDTH - 60.0, 0.0)
    return l


func _make_button(text: String, callable: Callable) -> Button:
    var btn: Button = Button.new()
    btn.text = text
    btn.custom_minimum_size = Vector2(0.0, BTN_HEIGHT)
    btn.add_theme_font_size_override("font_size", 16)
    btn.pressed.connect(callable)
    return btn


# ------------------------- views -------------------------

func _show_main() -> void:
    _view = VIEW_MAIN
    _clear_vbox()
    _vbox.add_child(_make_title("Settings"))

    if _multiplayer_mgr != null and _multiplayer_mgr.is_active():
        var code: String = _multiplayer_mgr.get_room_code()
        var status_text: String = "In room: %s" % code if code != "" else "Connected"
        var status: Label = Label.new()
        status.text = status_text
        status.add_theme_font_size_override("font_size", 14)
        status.add_theme_color_override("font_color", Color(0.12, 0.32, 0.12, 1))
        status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        _vbox.add_child(status)

    _vbox.add_child(_make_button("Wardrobe", _show_wardrobe))
    _vbox.add_child(_make_button(_profile_button_text(), _on_cycle_profile))
    _vbox.add_child(_make_button(_fps_button_text(), _on_toggle_fps))
    _vbox.add_child(_make_button(_distance_button_text(), _on_cycle_distance))
    _vbox.add_child(_make_button("Back to Game", _on_back_to_game))
    _vbox.add_child(_make_button("Create Room", _on_create_room))
    _vbox.add_child(_make_button("Join Room", _on_show_join_input))

    if _multiplayer_mgr != null and _multiplayer_mgr.is_active():
        _vbox.add_child(_make_button("Leave Room", _on_leave_room))

    _vbox.add_child(_make_button("Return to Main Menu", _on_return_to_main_menu))


func _show_code(code: String) -> void:
    _view = VIEW_CODE
    _clear_vbox()
    _vbox.add_child(_make_title("Room Created"))
    _vbox.add_child(_make_subtle("Share this 4-digit code with friends:"))

    var code_label: Label = Label.new()
    code_label.text = code
    code_label.add_theme_font_size_override("font_size", 56)
    code_label.add_theme_color_override("font_color", Color(0.05, 0.05, 0.05, 1))
    code_label.add_theme_color_override("font_outline_color", Color(0.95, 0.95, 0.95, 0.7))
    code_label.add_theme_constant_override("outline_size", 3)
    code_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _vbox.add_child(code_label)

    _vbox.add_child(_make_button("Back to Game", _on_back_to_game))


func _show_join_input() -> void:
    _view = VIEW_JOIN
    _clear_vbox()
    _vbox.add_child(_make_title("Join Room"))
    _vbox.add_child(_make_subtle("Enter the 4-digit room code:"))

    var input: LineEdit = LineEdit.new()
    input.name = "CodeInput"
    input.placeholder_text = "1234"
    input.max_length = 4
    input.alignment = HORIZONTAL_ALIGNMENT_CENTER
    input.add_theme_font_size_override("font_size", 32)
    input.custom_minimum_size = Vector2(0.0, 56.0)
    input.text_submitted.connect(_on_join_submit_text)
    _vbox.add_child(input)
    input.grab_focus.call_deferred()

    _vbox.add_child(_make_button("Join", _on_join_submit_pressed))
    _vbox.add_child(_make_button("Cancel", _on_show_main))


func _show_status(message: String) -> void:
    _view = VIEW_STATUS
    _clear_vbox()
    _vbox.add_child(_make_title("Multiplayer", 22))
    _vbox.add_child(_make_subtle(message))
    _vbox.add_child(_make_button("Back to Game", _on_back_to_game))
    _vbox.add_child(_make_button("Back to Menu", _on_show_main))


# ------------------------- button handlers -------------------------

func _on_back_to_game() -> void:
    close()


func _on_return_to_main_menu() -> void:
    if _multiplayer_mgr != null and _multiplayer_mgr.is_active():
        _multiplayer_mgr.leave_room()
    _is_open = false
    visible = false
    _pending_action = ""
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    closed.emit()
    var transition: SceneTransitionManager = get_node("/root/SceneTransition") as SceneTransitionManager
    transition.transition_to(MAIN_MENU_SCENE)


func _on_show_main() -> void:
    _show_main()


func _net() -> Node:
    return get_node_or_null("/root/Net")


func _player_id() -> String:
    var profile: Node = _profile()
    if profile == null:
        return "player"
    return String(profile.get("player_id"))


func _on_create_room() -> void:
    var net: Node = _net()
    if net != null:
        var code: String = "%04d" % randi_range(0, 9999)
        net.call("join", code, _player_id())
        _show_code(code)
        return
    if _multiplayer_mgr == null:
        _show_status("Multiplayer manager unavailable.")
        return
    if _multiplayer_mgr.is_active():
        var existing: String = _multiplayer_mgr.get_room_code()
        if existing != "":
            _show_code(existing)
            return
    var code: String = _multiplayer_mgr.create_room()
    if code == "":
        _show_status(
            "Failed to create room.\n%s" % _multiplayer_mgr.get_last_connection_debug()
        )
        return
    # Show the code immediately; room_created will re-show it once the relay
    # confirms our connection, but the value is already known locally.
    _pending_action = "create"
    _show_code(code)


func _on_show_join_input() -> void:
    _show_join_input()


func _on_join_submit_pressed() -> void:
    var input: LineEdit = _vbox.get_node_or_null("CodeInput")
    if input == null:
        return
    _on_join_submit_text(input.text)


func _on_join_submit_text(text: String) -> void:
    var code: String = text.strip_edges()
    if code.length() != 4 or not code.is_valid_int():
        _show_status("Invalid code. Enter exactly 4 digits.")
        return
    var net: Node = _net()
    if net != null:
        net.call("join", code, _player_id())
        _show_status("Joining room %s..." % code)
        return
    if _multiplayer_mgr == null:
        _show_status("Multiplayer manager unavailable.")
        return
    var ok: bool = _multiplayer_mgr.join_room(code)
    if not ok:
        _show_status(
            "Failed to join room.\n%s" % _multiplayer_mgr.get_last_connection_debug()
        )
        return
    _pending_action = "join"
    _show_status("Connecting to room %s…" % code)


func _on_leave_room() -> void:
    if _multiplayer_mgr != null:
        _multiplayer_mgr.leave_room()
    _show_main()


# ------------------------- multiplayer-manager signals -------------------------

func _on_room_created(code: String) -> void:
    _pending_action = ""
    if _is_open and _view in [VIEW_STATUS, VIEW_MAIN]:
        _show_code(code)


func _on_room_joined(code: String) -> void:
    _pending_action = ""
    if _is_open and _view == VIEW_STATUS:
        _show_status("Joined room %s. Press Back to Game." % code)


func _on_connection_failed(details: String) -> void:
    var msg: String
    match _pending_action:
        "create":
            msg = "Couldn't reach the multiplayer relay.\n%s" % details
        "join":
            msg = "Couldn't join the room.\n%s" % details
        _:
            msg = "Connection failed.\n%s" % details
    _pending_action = ""
    if _is_open:
        _show_status(msg)


func _on_disconnected() -> void:
    _pending_action = ""
    if _is_open:
        _show_status("Disconnected from room.")


# ------------------------- input -------------------------

func _input_key_handler(event: InputEvent) -> void:
    # Esc closes the menu when open. The Player script opens it on Esc when
    # nothing else (inventory, this menu) is consuming the event. Android's back
    # gesture arrives as ui_cancel and must always get out of the menu.
    if not _is_open:
        return
    var wants_close: bool = false
    if event is InputEventKey and event.pressed and not event.echo:
        wants_close = event.keycode == KEY_ESCAPE
    elif event.is_action_pressed("ui_cancel"):
        wants_close = true
    if wants_close:
        _leave_current_view()
        get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
    if _is_open and _handle_outside_press(event):
        return
    _input_key_handler(event)


func _handle_outside_press(event: InputEvent) -> bool:
    # A press outside the panel closes the menu (or leaves the wardrobe). This
    # runs in _input, before the GUI: a touch also produces an emulated mouse
    # click that some full-screen HUD control can swallow, and a thumb that
    # misses the panel must still get out.
    if not _is_open:
        return false
    var pos: Vector2 = Vector2(-1.0, -1.0)
    if event is InputEventScreenTouch and event.pressed:
        pos = event.position
    elif event is InputEventMouseButton and event.pressed:
        pos = event.position
    if pos.x < 0.0:
        return false
    if _panel != null and _panel.get_global_rect().has_point(pos):
        return false
    _leave_current_view()
    get_viewport().set_input_as_handled()
    return true


var _leave_locked: bool = false


func _process(_delta: float) -> void:
    # One physical tap produces a touch event and an emulated mouse event in the
    # same frame; only the first of the pair may change the screen.
    _leave_locked = false


func _leave_current_view() -> void:
    if _leave_locked:
        return
    _leave_locked = true
    if _view == "wardrobe":
        _show_main()
    else:
        close()


func _profile() -> Node:
    return get_node_or_null("/root/PerfProfile")


func _profile_button_text() -> String:
    var profile: Node = _profile()
    if profile == null:
        return "Render scale"
    return "Render scale: %.2fx" % float(profile.get("render_scale"))


func _fps_button_text() -> String:
    var profile: Node = _profile()
    if profile == null:
        return "FPS counter"
    return "FPS counter: %s" % ("On" if bool(profile.get("show_fps")) else "Off")


func _distance_button_text() -> String:
    var profile: Node = _profile()
    if profile == null:
        return "Draw distance"
    return "Draw distance: %d chunks" % int(profile.get("render_distance"))


func _on_cycle_profile() -> void:
    var profile: Node = _profile()
    if profile == null:
        return
    var current: float = float(profile.get("render_scale"))
    var next: float = 1.0 if current >= 0.99 else (0.8 if current < 0.7 else 0.6)
    profile.call("set_render_scale", next)
    _show_main()


func _on_toggle_fps() -> void:
    var profile: Node = _profile()
    if profile == null:
        return
    profile.call("set_show_fps", not bool(profile.get("show_fps")))
    _show_main()


func _on_cycle_distance() -> void:
    var profile: Node = _profile()
    if profile == null:
        return
    var current: int = int(profile.get("render_distance"))
    var next: int = current + 1 if current < 5 else 2
    profile.call("set_render_distance", next)
    _show_main()


# ------------------------- wardrobe -------------------------

const CHARACTERS: Array = [
    {"id": "anas", "label": "Anas"},
    {"id": "malak", "label": "Malak"},
]
const OUTFIT_LABELS: Dictionary = {
    "classic": "Classic",
    "explorer": "Explorer",
    "night": "Night",
    "ice": "Ice",
    "rose": "Rose",
    "sky": "Sky",
    "forest": "Forest",
}


func _show_wardrobe() -> void:
    _view = "wardrobe"
    _clear_vbox()
    _vbox.add_child(_make_title("Wardrobe"))
    var scroll: ScrollContainer = ScrollContainer.new()
    # Size the list from the actual viewport so a short screen still shows Back.
    var view_h: float = float(get_viewport().get_visible_rect().size.y)
    scroll.custom_minimum_size = Vector2(0.0, clampf(view_h * 0.52, 150.0, 360.0))
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    var list: VBoxContainer = VBoxContainer.new()
    list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    list.add_theme_constant_override("separation", 6)
    scroll.add_child(list)
    _wardrobe_list = list
    for entry: Dictionary in CHARACTERS:
        var character_id: String = String(entry["id"])
        var subtitle: Label = _make_subtitle(String(entry["label"]))
        list.add_child(subtitle)
        var current: String = ""
        var profile: Node = _profile()
        if profile != null:
            current = String(profile.call("outfit_for", character_id))
        for outfit_id: String in AvatarSkin.outfit_ids(character_id):
            var label: String = String(OUTFIT_LABELS.get(outfit_id, outfit_id))
            if outfit_id == current:
                label = "> " + label
            list.add_child(_make_button(label, _on_pick_outfit.bind(character_id, outfit_id)))
    _vbox.add_child(scroll)
    _vbox.add_child(_make_button("Back", _show_main))


func _make_subtitle(text: String) -> Label:
    var l: Label = Label.new()
    l.text = text
    l.add_theme_font_size_override("font_size", 18)
    return l


func _on_pick_outfit(character_id: String, outfit_id: String) -> void:
    var profile: Node = _profile()
    if profile != null:
        profile.call("set_outfit", character_id, outfit_id)
    _apply_outfit_live(character_id, outfit_id)
    _show_wardrobe()


func _apply_outfit_live(character_id: String, outfit_id: String) -> void:
    var group: String = "player" if character_id == "anas" else "companion"
    for node: Node in get_tree().get_nodes_in_group(group):
        if node.has_method("apply_outfit"):
            node.call("apply_outfit", outfit_id)


func _on_overlay_input(event: InputEvent) -> void:
    # Tapping the dim area outside the panel closes the menu.
    if event is InputEventMouseButton and event.pressed:
        _leave_current_view()
