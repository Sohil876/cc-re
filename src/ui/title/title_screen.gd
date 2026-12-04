extends Control

signal play_requested
signal reimport_requested

const SETTINGS_MENU_SCENE := preload("res://src/ui/menus/settings_menu.tscn")
const ABOUT_MENU_SCENE := preload("res://src/ui/menus/about_menu.tscn")

@onready var backdrop_fill: ColorRect = $BackdropFill
@onready var title_bg: TextureRect = $ArtCenter/NesFrame/TitleBg
@onready var two_player_disabled: TextureRect = $ArtCenter/NesFrame/TwoPlayerDisabled
@onready var driver_overlay: TextureRect = $ArtCenter/NesFrame/DriverOverlay
@onready var cursor_icon: TextureRect = $ArtCenter/NesFrame/CursorIcon
@onready var high_score_text: BitmapText = $ArtCenter/NesFrame/HighScoreText
@onready var one_player_btn: Button = $ArtCenter/NesFrame/OnePlayerButton
@onready var safe_overlay: MarginContainer = $SafeOverlay
@onready var top_right_area: VBoxContainer = $SafeOverlay/TopRightArea
@onready var info_btn: Button = $SafeOverlay/TopRightArea/IconRow/InfoButton
@onready var gear_btn: Button = $SafeOverlay/TopRightArea/IconRow/GearButton
@onready var quit_btn: Button = $SafeOverlay/TopRightArea/IconRow/QuitButton
@onready var gear_menu_panel: PanelContainer = $SafeOverlay/TopRightArea/GearMenuPanel
@onready var settings_item: Button = $SafeOverlay/TopRightArea/GearMenuPanel/Pad/List/SettingsItem
@onready var reimport_item: Button = $SafeOverlay/TopRightArea/GearMenuPanel/Pad/List/ReimportItem

var _settings_inst: SettingsMenu = null
var _about_inst: AboutMenu = null


func _ready() -> void:
	SettingsManager.bind_safe_area(safe_overlay, 8)

	_apply_nes_ui_styles()
	one_player_btn.pressed.connect(_on_play_pressed)
	info_btn.pressed.connect(_on_info_pressed)
	gear_btn.pressed.connect(_on_gear_pressed)
	quit_btn.pressed.connect(_on_quit_pressed)
	settings_item.pressed.connect(_on_settings_pressed)
	reimport_item.pressed.connect(_on_reimport_pressed)

	high_score_text.text = "TOP  %06d" % GameState.high_score
	_load_baked_visuals()
	AudioManager.play_bgm("bgm/title", true)


func _has_modal_open() -> bool:
	return is_instance_valid(_settings_inst) or is_instance_valid(_about_inst)


func handle_back() -> void:
	if is_instance_valid(_about_inst):
		_about_inst.close()
	elif is_instance_valid(_settings_inst):
		_settings_inst.close()
	elif gear_menu_panel.visible:
		gear_menu_panel.visible = false
	else:
		_on_quit_pressed()


func _input(event: InputEvent) -> void:
	if _has_modal_open() or not gear_menu_panel.visible:
		return

	var tap_pos: Variant = null
	if event is InputEventScreenTouch and event.pressed:
		tap_pos = event.position
	elif (
		event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	):
		tap_pos = event.position

	if tap_pos != null and not top_right_area.get_global_rect().has_point(tap_pos):
		gear_menu_panel.visible = false
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _has_modal_open():
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE and gear_menu_panel.visible:
			gear_menu_panel.visible = false
			get_viewport().set_input_as_handled()
		elif (
			event.keycode == KEY_ENTER
			or event.keycode == KEY_KP_ENTER
			or event.keycode == KEY_SPACE
		):
			get_viewport().set_input_as_handled()
			_on_play_pressed()


func _apply_nes_ui_styles() -> void:
	# Keep 1 PLAYER hitbox completely invisible so only the NES artwork shows
	NesUiStyle.style_invisible_button(one_player_btn, Color(0.13, 0.30, 0.78, 0.14))

	NesUiStyle.style_icon_button(
		info_btn,
		NesUiStyle.INFO_ICON_PIXELS,
		NesUiStyle.TITLE_BLUE,
		NesUiStyle.TITLE_BLUE,
		NesUiStyle.TITLE_BLUE_PRESSED,
		NesUiStyle.TITLE_BG
	)
	NesUiStyle.style_icon_button(
		gear_btn,
		NesUiStyle.GEAR_ICON_PIXELS,
		NesUiStyle.TITLE_BLUE,
		NesUiStyle.TITLE_BLUE,
		NesUiStyle.TITLE_BLUE_PRESSED,
		NesUiStyle.TITLE_BG
	)
	NesUiStyle.style_icon_button(
		quit_btn,
		NesUiStyle.QUIT_ICON_PIXELS,
		NesUiStyle.TITLE_RED,
		NesUiStyle.TITLE_RED,
		NesUiStyle.TITLE_RED_PRESSED,
		NesUiStyle.TITLE_BG
	)

	NesUiStyle.style_panel(gear_menu_panel, NesUiStyle.TITLE_BLUE, NesUiStyle.TITLE_BG)
	NesUiStyle.style_button(
		settings_item, NesUiStyle.TITLE_BLUE, NesUiStyle.TITLE_BLUE_PRESSED, NesUiStyle.TITLE_BG
	)
	NesUiStyle.style_button(
		reimport_item, NesUiStyle.TITLE_BLUE, NesUiStyle.TITLE_BLUE_PRESSED, NesUiStyle.TITLE_BG
	)


func _load_baked_visuals() -> void:
	var filter_mode := AssetManager.get_active_filter_mode()
	title_bg.texture_filter = filter_mode
	two_player_disabled.texture_filter = filter_mode
	driver_overlay.texture_filter = filter_mode
	cursor_icon.texture_filter = filter_mode

	var bg_col := Color(0.925, 0.933, 0.925, 1.0)
	var bg_meta := AssetManager.get_ui_meta("title_bg")
	if bg_meta.has("bg_color"):
		bg_col = Color.html(String(bg_meta["bg_color"]))
	backdrop_fill.color = bg_col

	var bg_tex := AssetManager.get_ui_texture("title_bg")
	title_bg.texture = bg_tex
	_build_disabled_2p_overlay(bg_tex, bg_col)

	var driver_meta := AssetManager.get_ui_meta("title_driver_1p")
	driver_overlay.texture = AssetManager.get_ui_texture("title_driver_1p")
	if driver_meta.has("anchor"):
		var anc: Array = driver_meta["anchor"]
		driver_overlay.position = Vector2(float(anc[0]), float(anc[1]))

	cursor_icon.texture = AssetManager.get_ui_texture("title_cursor")


func _build_disabled_2p_overlay(bg_tex: ImageTexture, bg_col: Color) -> void:
	if bg_tex == null:
		return
	var src_img := bg_tex.get_image()
	if src_img == null or src_img.is_empty():
		return
	# Exact 2 PLAYERS nametable box: row 20 (y=160..168), cols 11..19 (x=88..160)
	var region := Rect2i(88, 160, 72, 8)
	var sub := src_img.get_region(region)
	for y in range(sub.get_height()):
		for x in range(sub.get_width()):
			var c: Color = sub.get_pixel(x, y)
			if (
				absf(c.r - bg_col.r) > 0.04
				or absf(c.g - bg_col.g) > 0.04
				or absf(c.b - bg_col.b) > 0.04
			):
				sub.set_pixel(x, y, NesUiStyle.TITLE_DISABLED_GREY)
			else:
				sub.set_pixel(x, y, Color(0, 0, 0, 0))
	two_player_disabled.texture = ImageTexture.create_from_image(sub)


func _on_info_pressed() -> void:
	gear_menu_panel.visible = false
	if _has_modal_open():
		return
	AudioManager.play_sfx("sfx/ui_tick")
	_about_inst = ABOUT_MENU_SCENE.instantiate()
	add_child(_about_inst)
	_about_inst.closed.connect(func() -> void: _about_inst = null)


func _on_gear_pressed() -> void:
	AudioManager.play_sfx("sfx/ui_tick")
	gear_menu_panel.visible = not gear_menu_panel.visible


func _on_settings_pressed() -> void:
	gear_menu_panel.visible = false
	if _has_modal_open():
		return
	AudioManager.play_sfx("sfx/ui_tick")
	_settings_inst = SETTINGS_MENU_SCENE.instantiate()
	add_child(_settings_inst)
	_settings_inst.closed.connect(func() -> void: _settings_inst = null)


func _on_reimport_pressed() -> void:
	gear_menu_panel.visible = false
	AudioManager.play_sfx("sfx/ui_tick")
	reimport_requested.emit()


func _on_quit_pressed() -> void:
	AudioManager.stop_bgm()
	get_tree().quit()


func _on_play_pressed() -> void:
	gear_menu_panel.visible = false
	AudioManager.stop_bgm()
	AudioManager.play_sfx("sfx/stage_start")
	play_requested.emit()
