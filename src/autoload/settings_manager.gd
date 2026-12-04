extends Node

signal settings_changed

const SETTINGS_PATH := "user://settings.cfg"

# 0 = No Zoom (1.0x), 1 = 0.5x (1.125x), 2 = 1x (1.25x), 3 = 1.5x (1.375x), 4 = 2x (1.5x)
const ZOOM_FACTORS: Array[float] = [1.0, 1.125, 1.25, 1.375, 1.5]
const ZOOM_LABELS: Array[String] = ["NO ZOOM", "0.5X", "1X", "1.5X", "2X"]

var pack_stack: Array[String] = ["classic_usa"]
var bgm_volume: float = 0.80
var sfx_volume: float = 0.90
var cache_rom_locally: bool = true
var camera_zoom_mode: int = 0


func _ready() -> void:
	load_settings()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		save_settings()
		return
	var saved_stack: Variant = cfg.get_value("packs", "stack", ["classic_usa"])
	if saved_stack is Array and not saved_stack.is_empty():
		pack_stack.clear()
		for p in saved_stack:
			pack_stack.append(String(p))
	bgm_volume = clampf(
		roundf(float(cfg.get_value("audio", "bgm_volume", 0.80)) * 10.0) / 10.0, 0.0, 1.0
	)
	sfx_volume = clampf(
		roundf(float(cfg.get_value("audio", "sfx_volume", 0.90)) * 10.0) / 10.0, 0.0, 1.0
	)
	cache_rom_locally = bool(cfg.get_value("rom", "cache_locally", true))
	camera_zoom_mode = clampi(
		int(cfg.get_value("display", "zoom_mode", 0)), 0, ZOOM_FACTORS.size() - 1
	)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("packs", "stack", pack_stack)
	cfg.set_value("audio", "bgm_volume", bgm_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("rom", "cache_locally", cache_rom_locally)
	cfg.set_value("display", "zoom_mode", camera_zoom_mode)
	cfg.save(SETTINGS_PATH)
	settings_changed.emit()


func get_camera_zoom_factor() -> float:
	return ZOOM_FACTORS[clampi(camera_zoom_mode, 0, ZOOM_FACTORS.size() - 1)]


func get_camera_zoom_label() -> String:
	return ZOOM_LABELS[clampi(camera_zoom_mode, 0, ZOOM_LABELS.size() - 1)]


func ensure_pack_in_stack(pack_id: String) -> void:
	if not pack_stack.has(pack_id):
		pack_stack.append(pack_id)
		save_settings()


func apply_safe_area_margins(margin_node: MarginContainer, base_padding: int = 8) -> void:
	var win_size := Vector2(DisplayServer.window_get_size())
	var vp_size := get_viewport().get_visible_rect().size
	if win_size.x <= 0.0 or win_size.y <= 0.0:
		return

	var safe := DisplayServer.get_display_safe_area()
	var sx: float = vp_size.x / win_size.x
	var sy: float = vp_size.y / win_size.y

	var left_pad: int = maxi(base_padding, int(ceilf(float(safe.position.x) * sx)))
	var top_pad: int = maxi(base_padding, int(ceilf(float(safe.position.y) * sy)))
	var right_px: float = maxf(0.0, win_size.x - float(safe.end.x))
	var bottom_px: float = maxf(0.0, win_size.y - float(safe.end.y))
	var right_pad: int = maxi(base_padding, int(ceilf(right_px * sx)))
	var bottom_pad: int = maxi(base_padding, int(ceilf(bottom_px * sy)))

	margin_node.add_theme_constant_override("margin_left", left_pad)
	margin_node.add_theme_constant_override("margin_top", top_pad)
	margin_node.add_theme_constant_override("margin_right", right_pad)
	margin_node.add_theme_constant_override("margin_bottom", bottom_pad)


func bind_safe_area(margin_node: MarginContainer, base_padding: int = 8) -> void:
	if not is_instance_valid(margin_node):
		return
	var vp := margin_node.get_viewport()
	if vp == null:
		return
	apply_safe_area_margins(margin_node, base_padding)
	var on_resize := func() -> void:
		if is_instance_valid(margin_node):
			apply_safe_area_margins(margin_node, base_padding)
	vp.size_changed.connect(on_resize)
	margin_node.tree_exiting.connect(
		func() -> void:
			if is_instance_valid(vp) and vp.size_changed.is_connected(on_resize):
				vp.size_changed.disconnect(on_resize),
		CONNECT_ONE_SHOT
	)
