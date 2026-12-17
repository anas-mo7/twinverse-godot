extends CanvasLayer

## On-screen touch controls for phone play.
##
## Left thumb: a floating stick that drives movement. Right thumb: drag anywhere
## on the right half to look. Three thumb buttons on the right: hold to break,
## tap to place, tap to jump. Everything is hit-tested here by hand, and the
## emulated mouse events a touchscreen produces are swallowed so a thumb can
## never fire the desktop punch/place path by accident.

const STICK_DEAD_ZONE: float = 0.16
const STICK_RADIUS_RATIO: float = 0.13

var _draw_node: Control
var _player: Node3D
var _stick_id: int = -1
var _look_id: int = -1
var _stick_center: Vector2 = Vector2.ZERO
var _stick_knob: Vector2 = Vector2.ZERO
var _stick_vector: Vector2 = Vector2.ZERO
var _buttons: Dictionary = {}
var _held: Dictionary = {}
var _saw_touch: bool = false


func _ready() -> void:
	layer = 5
	_draw_node = Control.new()
	_draw_node.name = "TouchDraw"
	_draw_node.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw_node.draw.connect(_on_draw)
	add_child(_draw_node)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _process(_delta: float) -> void:
	# Keep the controls visible exactly when no overlay owns the screen, without
	# waiting for the next touch event to notice.
	var wanted: bool = not _overlay_open()
	if _draw_node.visible != wanted:
		_draw_node.visible = wanted
		if wanted:
			_draw_node.queue_redraw()


func _layout() -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	var radius: float = minf(size.x, size.y) * STICK_RADIUS_RATIO
	_stick_center = Vector2(radius * 1.5, size.y - radius * 1.5)
	_stick_knob = _stick_center
	_buttons = {
		"break": {"center": Vector2(size.x - radius * 1.35, size.y - radius * 2.2), "radius": radius * 0.78, "label": "Break"},
		"place": {"center": Vector2(size.x - radius * 2.6, size.y - radius * 1.25), "radius": radius * 0.62, "label": "Place"},
		"jump": {"center": Vector2(size.x - radius * 1.35, size.y - radius * 0.85), "radius": radius * 0.62, "label": "Jump"},
		"menu": {"center": Vector2(size.x - radius * 0.7, radius * 0.7), "radius": radius * 0.5, "label": "Menu"},
		"chat": {"center": Vector2(size.x - radius * 1.95, radius * 0.7), "radius": radius * 0.5, "label": "Chat"},
	}
	_draw_node.queue_redraw()


func _player_node() -> Node3D:
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D
	return _player


func _overlay_open() -> bool:
	var menus: Array = get_tree().get_nodes_in_group("settings_menu")
	if not menus.is_empty() and menus[0].has_method("is_open") and bool(menus[0].call("is_open")):
		return true
	return false


func _input(event: InputEvent) -> void:
	# While the settings or wardrobe screen owns the screen, the touch layer must
	# not swallow taps: those taps are how the menu's own buttons work.
	if _overlay_open():
		return
	if event is InputEventScreenTouch:
		_saw_touch = true
		var touch: InputEventScreenTouch = event
		if touch.pressed:
			_on_touch_down(touch.index, touch.position)
		else:
			_on_touch_up(touch.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event
		_on_touch_drag(drag.index, drag.position, drag.relative)
		get_viewport().set_input_as_handled()
	elif _saw_touch and (event is InputEventMouseMotion or event is InputEventMouseButton):
		# A touchscreen emulates mouse events; they must not reach the desktop
		# punch/place/look path underneath.
		get_viewport().set_input_as_handled()


func _on_touch_down(index: int, position: Vector2) -> void:
	for name: String in _buttons.keys():
		var button: Dictionary = _buttons[name] as Dictionary
		if position.distance_to(button["center"] as Vector2) <= float(button["radius"]) * 1.25:
			_press_button(name)
			return
	var size: Vector2 = get_viewport().get_visible_rect().size
	if position.x < size.x * 0.45:
		if _stick_id == -1:
			_stick_id = index
			_stick_center = position
			_stick_knob = position
			_stick_vector = Vector2.ZERO
			_draw_node.queue_redraw()
	else:
		_look_id = index


func _on_touch_up(index: int) -> void:
	if index == _stick_id:
		_stick_id = -1
		_stick_vector = Vector2.ZERO
		_set_move(Vector2.ZERO)
		_draw_node.queue_redraw()
	elif index == _look_id:
		_look_id = -1
	for name: String in _held.keys():
		if bool(_held[name]):
			_release_button(name)


func _on_touch_drag(index: int, position: Vector2, relative: Vector2) -> void:
	if index == _stick_id:
		var radius: float = minf(get_viewport().get_visible_rect().size.x,
			get_viewport().get_visible_rect().size.y) * STICK_RADIUS_RATIO
		var offset: Vector2 = position - _stick_center
		if offset.length() > radius:
			offset = offset.normalized() * radius
		_stick_knob = _stick_center + offset
		var raw: Vector2 = offset / radius
		_stick_vector = Vector2.ZERO if raw.length() < STICK_DEAD_ZONE else raw
		_set_move(_stick_vector)
		_draw_node.queue_redraw()
	elif index == _look_id:
		var player: Node3D = _player_node()
		if player != null and player.has_method("touch_look"):
			player.call("touch_look", relative)


func _press_button(name: String) -> void:
	_held[name] = true
	var player: Node3D = _player_node()
	if player == null:
		return
	match name:
		"break":
			if player.has_method("set_touch_mining"):
				player.call("set_touch_mining", true)
		"place":
			if player.has_method("touch_place"):
				player.call("touch_place")
		"jump":
			if player.has_method("queue_touch_jump"):
				player.call("queue_touch_jump")
		"menu":
			var menus: Array = get_tree().get_nodes_in_group("settings_menu")
			if not menus.is_empty() and menus[0].has_method("open"):
				menus[0].call("open")
		"chat":
			if player.has_method("toggle_chat"):
				player.call("toggle_chat")
	_draw_node.queue_redraw()


func _release_button(name: String) -> void:
	_held[name] = false
	if name == "break":
		var player: Node3D = _player_node()
		if player != null and player.has_method("set_touch_mining"):
			player.call("set_touch_mining", false)
	_draw_node.queue_redraw()


func _set_move(vector: Vector2) -> void:
	var player: Node3D = _player_node()
	if player != null and player.has_method("set_touch_move"):
		player.call("set_touch_move", vector)


func _on_draw() -> void:
	if not visible:
		return
	var size: Vector2 = get_viewport().get_visible_rect().size
	var radius: float = minf(size.x, size.y) * STICK_RADIUS_RATIO
	# Stick ring and knob.
	_draw_node.draw_arc(_stick_center, radius, 0.0, TAU, 48, Color(1, 1, 1, 0.20), 3.0, true)
	_draw_node.draw_circle(_stick_center, radius, Color(0.05, 0.06, 0.10, 0.22))
	_draw_node.draw_circle(_stick_knob, radius * 0.42, Color(1, 1, 1, 0.34))
	# Thumb buttons.
	for name: String in _buttons.keys():
		var button: Dictionary = _buttons[name] as Dictionary
		var center: Vector2 = button["center"] as Vector2
		var r: float = float(button["radius"])
		var down: bool = bool(_held.get(name, false))
		var fill: Color = Color(1, 1, 1, 0.34) if down else Color(0.05, 0.06, 0.10, 0.30)
		_draw_node.draw_circle(center, r, fill)
		_draw_node.draw_arc(center, r, 0.0, TAU, 40, Color(1, 1, 1, 0.45), 2.5, true)
		var font: Font = ThemeDB.fallback_font
		var text: String = String(button["label"])
		var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, 16)
		_draw_node.draw_string(font, center - Vector2(text_size.x * 0.5, -5.0), text,
			HORIZONTAL_ALIGNMENT_CENTER, -1, 16, Color(1, 1, 1, 0.9))
