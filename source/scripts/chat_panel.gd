extends CanvasLayer

## In-game chat for two players in a room.
##
## A short message list and one text field. Built in code so there is no scene to
## keep in sync. It never pretends to work offline: when the room is not joined
## the field is disabled and the panel says so.

signal submitted(text: String)

const MAX_LINES: int = 5
const LINE_LIFETIME: float = 45.0

var _panel: PanelContainer
var _log: Label
var _field: LineEdit
var _status: Label
var _lines: Array[String] = []
var _ages: Array[float] = []
var _open: bool = false
var _offline_detail: String = ""


func _ready() -> void:
	layer = 7
	_build()
	set_open(false)


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "ChatPanel"
	_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	# Clear of the hotbar: the panel owns the strip above it and nothing else.
	_panel.position = Vector2(12, -340)
	_panel.custom_minimum_size = Vector2(400, 190)
	var background: StyleBoxFlat = StyleBoxFlat.new()
	background.bg_color = Color(0.05, 0.06, 0.10, 0.72)
	background.set_corner_radius_all(8)
	background.set_content_margin_all(10)
	_panel.add_theme_stylebox_override("panel", background)
	add_child(_panel)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_panel.add_child(column)

	_log = Label.new()
	_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log.custom_minimum_size = Vector2(400, 140)
	_log.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	column.add_child(_log)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 13)
	_status.visible = false
	column.add_child(_status)

	_field = LineEdit.new()
	_field.placeholder_text = "Say something"
	_field.max_length = 200
	_field.text_submitted.connect(_on_submitted)
	column.add_child(_field)


func set_open(open: bool) -> void:
	_open = open
	if _panel != null:
		_panel.visible = open
	if open and _field != null and _offline_detail.is_empty():
		_field.grab_focus()


func is_open() -> bool:
	return _open


## Called by the player when the room link changes. Offline is a state the panel
## shows, never something it hides.
func set_link(connected: bool, detail: String) -> void:
	_offline_detail = "" if connected else detail
	if _field != null:
		_field.editable = connected
		_field.placeholder_text = "Say something" if connected else "Chat is offline"
	if _status != null:
		_status.visible = not connected
		_status.text = detail if not connected else ""


func add_message(who: String, text: String) -> void:
	_lines.append("%s: %s" % [who, text])
	_ages.append(0.0)
	while _lines.size() > MAX_LINES:
		_lines.pop_front()
		_ages.pop_front()
	if _log != null:
		_log.text = "\n".join(_lines)


func _on_submitted(text: String) -> void:
	var trimmed: String = text.strip_edges()
	if trimmed.is_empty():
		return
	_field.text = ""
	submitted.emit(trimmed)


func _process(delta: float) -> void:
	if _lines.is_empty():
		return
	var changed: bool = false
	for i in range(_ages.size()):
		_ages[i] += delta
	while not _ages.is_empty() and _ages[0] > LINE_LIFETIME:
		_ages.pop_front()
		_lines.pop_front()
		changed = true
	if changed and _log != null:
		_log.text = "\n".join(_lines)
