extends Control

signal play_requested
signal reimport_requested

@onready var backdrop_fill: ColorRect = $BackdropFill
@onready var title_bg: TextureRect = $ArtCenter/NesFrame/TitleBg
@onready var driver_overlay: TextureRect = $ArtCenter/NesFrame/DriverOverlay
@onready var cursor_icon: TextureRect = $ArtCenter/NesFrame/CursorIcon
@onready var safe_overlay: MarginContainer = $SafeOverlay
@onready var play_btn: Button = $SafeOverlay/RightControls/PlayButton
@onready var sfx_test_btn: Button = $SafeOverlay/RightControls/SfxTestButton
@onready var reimport_btn: Button = $SafeOverlay/RightControls/ReimportButton


func _ready() -> void:
	SettingsManager.apply_safe_area_margins(safe_overlay, 10)
	get_viewport().size_changed.connect(
		func() -> void: SettingsManager.apply_safe_area_margins(safe_overlay, 10)
	)

	play_btn.pressed.connect(_on_play_pressed)
	sfx_test_btn.pressed.connect(func() -> void: AudioManager.play_sfx("sfx/jump"))
	reimport_btn.pressed.connect(func() -> void: reimport_requested.emit())

	_load_baked_visuals()
	AudioManager.play_bgm("bgm/title", true)


func _load_baked_visuals() -> void:
	var filter_mode := AssetManager.get_active_filter_mode()
	title_bg.texture_filter = filter_mode
	driver_overlay.texture_filter = filter_mode
	cursor_icon.texture_filter = filter_mode

	var bg_meta := AssetManager.get_ui_meta("title_bg")
	if bg_meta.has("bg_color"):
		backdrop_fill.color = Color.html(String(bg_meta["bg_color"]))
	title_bg.texture = AssetManager.get_ui_texture("title_bg")

	var driver_meta := AssetManager.get_ui_meta("title_driver_1p")
	driver_overlay.texture = AssetManager.get_ui_texture("title_driver_1p")
	if driver_meta.has("anchor"):
		var anc: Array = driver_meta["anchor"]
		driver_overlay.position = Vector2(float(anc[0]), float(anc[1]))

	cursor_icon.texture = AssetManager.get_ui_texture("title_cursor")


func _on_play_pressed() -> void:
	AudioManager.play_sfx("sfx/stage_start")
	play_requested.emit()
