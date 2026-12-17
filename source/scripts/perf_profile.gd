extends Node

## Small, saved performance profile.
##
## The shipping target is a budget Android phone (Snapdragon 680 / Adreno 610),
## so the defaults are the phone profile: a short render distance, a render
## scale below native, and the FPS counter available. Everything is saved to
## user:// so a player sets it once.

const CONFIG_PATH: String = "user://twinverse_settings.cfg"
const PHONE_RENDER_SCALE: float = 0.8
const PHONE_RENDER_DISTANCE: int = 3
const DESKTOP_RENDER_SCALE: float = 1.0
const DESKTOP_RENDER_DISTANCE: int = 5

var render_scale: float = 1.0
var render_distance: int = 3
var show_fps: bool = false
## Outfit id per character; his clothes and Malak's are saved separately.
var outfits: Dictionary = {"anas": "classic", "malak": "classic"}
## Stable id for this install, used as the seat in a room.
var player_id: String = ""


func _ready() -> void:
	_load()


func is_phone_class() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web")


func _load() -> void:
	if is_phone_class():
		render_scale = PHONE_RENDER_SCALE
		render_distance = PHONE_RENDER_DISTANCE
		# The only device we can measure on is the player's phone, so the counter
		# starts visible there.
		show_fps = true
	else:
		render_scale = DESKTOP_RENDER_SCALE
		render_distance = DESKTOP_RENDER_DISTANCE
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) == OK:
		render_scale = float(config.get_value("video", "render_scale", render_scale))
		render_distance = int(config.get_value("video", "render_distance", render_distance))
		show_fps = bool(config.get_value("hud", "show_fps", show_fps))
		outfits["anas"] = String(config.get_value("wardrobe", "anas", outfits["anas"]))
		outfits["malak"] = String(config.get_value("wardrobe", "malak", outfits["malak"]))
		player_id = String(config.get_value("net", "player_id", ""))
	if player_id.is_empty():
		player_id = "p-%06x" % randi()
		_save()
	apply()


func apply() -> void:
	render_scale = clampf(render_scale, 0.5, 1.0)
	get_viewport().scaling_3d_scale = render_scale


func set_render_scale(value: float) -> void:
	render_scale = clampf(value, 0.5, 1.0)
	apply()
	_save()


func set_render_distance(chunks: int) -> void:
	render_distance = clampi(chunks, 2, 6)
	var world: Node = get_tree().get_first_node_in_group("voxel_world")
	if world != null and world.has_method("set_render_distance"):
		world.call("set_render_distance", render_distance)
	_save()


func set_show_fps(value: bool) -> void:
	show_fps = value
	_save()


func outfit_for(character_id: String) -> String:
	return String(outfits.get(character_id, "classic"))


func set_outfit(character_id: String, outfit_id: String) -> void:
	outfits[character_id] = outfit_id
	_save()


func _save() -> void:
	var config := ConfigFile.new()
	config.set_value("video", "render_scale", render_scale)
	config.set_value("video", "render_distance", render_distance)
	config.set_value("hud", "show_fps", show_fps)
	config.set_value("wardrobe", "anas", outfit_for("anas"))
	config.set_value("wardrobe", "malak", outfit_for("malak"))
	config.set_value("net", "player_id", player_id)
	config.save(CONFIG_PATH)
