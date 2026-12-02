extends Control

signal play_requested
signal reimport_requested

const SETTINGS_MENU_SCENE := preload("res://src/ui/menus/settings_menu.tscn")
const ABOUT_MENU_SCENE := preload("res://src/ui/menus/about_menu.tscn")

const NES_BLUE := Color(0.13, 0.30, 0.78, 1.0)
const NES_RED := Color(0.78, 0.14, 0.12, 1.0)
const NES_BG_FILL := Color(0.95, 0.96, 0.95, 1.0)
const NES_DISABLED_GREY := Color(0.68, 0.69, 0.71, 1.0)

const INFO_ICON_PIXELS: Array[String] = [
	"............",
	".....XX.....",
	".....XX.....",
	"............",
	"...XXXX.....",
	".....XX.....",
	".....XX.....",
	".....XX.....",
	".....XX.....",
	".....XX.....",
	"...XXXXXX...",
	"............",
]

const GEAR_ICON_PIXELS: Array[String] = [
	"....XXXX....",
	".XX.XXXX.XX.",
	".XXXXXXXXXX.",
	"..XXX..XXX..",
	"XXXX....XXXX",
	"XXXX....XXXX",
	"XXXX....XXXX",
	"XXXX....XXXX",
	"..XXX..XXX..",
	".XXXXXXXXXX.",
	".XX.XXXX.XX.",
	"....XXXX....",
]

const QUIT_ICON_PIXELS: Array[String] = [
	"............",
	".XX......XX.",
	".XXX....XXX.",
	"..XXX..XXX..",
	"...XXXXXX...",
	"....XXXX....",
	"....XXXX....",
	"...XXXXXX...",
	"..XXX..XXX..",
	".XXX....XXX.",
	".XX......XX.",
	"............",
]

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
	SettingsManager.apply_safe_area_margins(safe_overlay, 8)
	get_viewport().size_changed.connect(
		func() -> void: SettingsManager.apply_safe_area_margins(safe_overlay, 8)
	)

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


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _has_modal_open():
			return
		if gear_menu_panel.visible:
			gear_menu_panel.visible = false
		else:
			_on_quit_pressed()


func _unhandled_input(event: InputEvent) -> void:
	if _has_modal_open():
		return

	if gear_menu_panel.visible:
		if event is InputEventScreenTouch and event.pressed:
			if not top_right_area.get_global_rect().has_point(event.position):
				gear_menu_panel.visible = false
				get_viewport().set_input_as_handled()
				return
		elif (
			event is InputEventMouseButton
			and event.pressed
			and event.button_index == MOUSE_BUTTON_LEFT
		):
			if not top_right_area.get_global_rect().has_point(event.position):
				gear_menu_panel.visible = false
				get_viewport().set_input_as_handled()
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


func _make_pixel_icon(rows: Array[String], color: Color) -> ImageTexture:
	var h: int = rows.size()
	var w: int = rows[0].length() if h > 0 else 12
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(h):
		var row_str: String = rows[y]
		for x in range(mini(w, row_str.length())):
			if row_str[x] == "X":
				img.set_pixel(x, y, color)
	return ImageTexture.create_from_image(img)


func _make_nes_box(bg_col: Color, border_col: Color, border_w: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.border_width_left = border_w
	sb.border_width_top = border_w
	sb.border_width_right = border_w
	sb.border_width_bottom = border_w
	sb.anti_aliasing = false
	return sb


func _style_nes_button(btn: Button, border_col: Color, pressed_bg: Color) -> void:
	btn.add_theme_stylebox_override("normal", _make_nes_box(NES_BG_FILL, border_col, 2))
	btn.add_theme_stylebox_override("hover", _make_nes_box(pressed_bg, border_col, 2))
	btn.add_theme_stylebox_override("pressed", _make_nes_box(pressed_bg, border_col, 2))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _apply_nes_ui_styles() -> void:
	# Keep 1 PLAYER hitbox completely invisible so only the NES artwork shows
	var empty_box := StyleBoxEmpty.new()
	var press_hint := _make_nes_box(Color(0.13, 0.30, 0.78, 0.14), Color(0, 0, 0, 0), 0)
	one_player_btn.add_theme_stylebox_override("normal", empty_box)
	one_player_btn.add_theme_stylebox_override("hover", empty_box)
	one_player_btn.add_theme_stylebox_override("pressed", press_hint)
	one_player_btn.add_theme_stylebox_override("focus", empty_box)

	info_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	gear_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	quit_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	info_btn.icon = _make_pixel_icon(INFO_ICON_PIXELS, NES_BLUE)
	gear_btn.icon = _make_pixel_icon(GEAR_ICON_PIXELS, NES_BLUE)
	quit_btn.icon = _make_pixel_icon(QUIT_ICON_PIXELS, NES_RED)

	_style_nes_button(info_btn, NES_BLUE, Color(0.84, 0.90, 0.99, 1.0))
	_style_nes_button(gear_btn, NES_BLUE, Color(0.84, 0.90, 0.99, 1.0))
	_style_nes_button(quit_btn, NES_RED, Color(0.99, 0.86, 0.85, 1.0))

	gear_menu_panel.add_theme_stylebox_override("panel", _make_nes_box(NES_BG_FILL, NES_BLUE, 2))
	_style_nes_button(settings_item, NES_BLUE, Color(0.84, 0.90, 0.99, 1.0))
	_style_nes_button(reimport_item, NES_BLUE, Color(0.84, 0.90, 0.99, 1.0))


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
				sub.set_pixel(x, y, NES_DISABLED_GREY)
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
