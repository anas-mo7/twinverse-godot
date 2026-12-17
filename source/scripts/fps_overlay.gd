extends CanvasLayer

## On-screen FPS counter. The phone build turns it on by default, because the
## only device we can measure on is the player's own phone.

var _label: Label
var _accum: float = 0.0


func _ready() -> void:
	layer = 6
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_label.add_theme_constant_override("outline_size", 6)
	_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	# Sits left of the touch Menu button so the two never overlap.
	_label.position = Vector2(-300, 16)
	_label.size = Vector2(180, 24)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_label)
	_refresh_visibility()


func _refresh_visibility() -> void:
	var profile: Node = get_node_or_null("/root/PerfProfile")
	var show: bool = true
	if profile != null:
		show = bool(profile.get("show_fps"))
	visible = show


func _process(delta: float) -> void:
	_refresh_visibility()
	if not visible:
		return
	_accum += delta
	if _accum < 0.25:
		return
	_accum = 0.0
	var fps: int = Engine.get_frames_per_second()
	var profile: Node = get_node_or_null("/root/PerfProfile")
	var extra: String = ""
	if profile != null:
		extra = "  %dch %.2fx" % [int(profile.get("render_distance")), float(profile.get("render_scale"))]
	_label.text = "%d fps%s" % [fps, extra]
