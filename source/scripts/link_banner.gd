extends CanvasLayer

## Says out loud what the room link is doing.
##
## A phone on a mobile network drops, rooms get refused, keys go wrong. None of
## that may look like the game quietly dying: the banner names the state, stays
## up while something is wrong, and offers Retry when retrying is the only thing
## left that the player can do.

const HIDE_AFTER_MSEC: int = 2600

var _box: PanelContainer
var _label: Label
var _retry: Button
var _hide_at_msec: int = 0
var _kind: String = ""
var _text: String = ""


func _ready() -> void:
	layer = 8
	_box = PanelContainer.new()
	_box.name = "LinkBanner"
	_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_box.position = Vector2(-190, 8)
	_box.custom_minimum_size = Vector2(380, 0)
	_box.visible = false
	add_child(_box)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_box.add_child(row)

	_label = Label.new()
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(300, 0)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_label)

	_retry = Button.new()
	_retry.text = "Retry"
	_retry.visible = false
	_retry.pressed.connect(_on_retry)
	row.add_child(_retry)


## Called by the player whenever the room link changes.
func show_link(connected: bool, detail: String) -> void:
	if connected:
		show_text(detail, "good")
		_hide_at_msec = Time.get_ticks_msec() + HIDE_AFTER_MSEC
		return
	var kind: String = "warn"
	var lowered: String = detail.to_lower()
	if lowered.contains("private") or lowered.contains("refused") or lowered.contains("cannot reach"):
		kind = "bad"
	show_text(detail, kind)
	_hide_at_msec = 0
	if _retry != null:
		_retry.visible = lowered.contains("cannot reach")


func show_text(text: String, kind: String) -> void:
	_text = text
	_kind = kind
	if _box == null:
		return
	_box.visible = not text.is_empty()
	_label.text = text
	var tint: Color = Color(0.10, 0.12, 0.18, 0.86)
	match kind:
		"good":
			tint = Color(0.10, 0.28, 0.16, 0.90)
		"warn":
			tint = Color(0.34, 0.24, 0.06, 0.92)
		"bad":
			tint = Color(0.36, 0.10, 0.12, 0.94)
	var background: StyleBoxFlat = StyleBoxFlat.new()
	background.bg_color = tint
	background.set_corner_radius_all(8)
	background.set_content_margin_all(8)
	_box.add_theme_stylebox_override("panel", background)


func current_text() -> String:
	return _text


func current_kind() -> String:
	return _kind


func is_showing() -> bool:
	return _box != null and _box.visible


func _on_retry() -> void:
	var net: Node = get_node_or_null("/root/Net")
	if net != null and net.has_method("retry_now"):
		net.call("retry_now")


func _process(_delta: float) -> void:
	if _hide_at_msec > 0 and Time.get_ticks_msec() >= _hide_at_msec:
		_hide_at_msec = 0
		_text = ""
		if _box != null:
			_box.visible = false
