class_name SettingsMenu
extends CanvasLayer

signal closed

const VOL_BUTTON_STEP: float = 0.10

@onready var safe_margin: MarginContainer = $SafeMargin
@onready var panel: PanelContainer = $SafeMargin/Center/Panel
@onready var bgm_down: Button = $SafeMargin/Center/Panel/Pad/Box/BgmRow/BgmDown
@onready var bgm_bar: PixelVolumeBar = $SafeMargin/Center/Panel/Pad/Box/BgmRow/BgmBar
@onready var bgm_up: Button = $SafeMargin/Center/Panel/Pad/Box/BgmRow/BgmUp
@onready var bgm_val: BitmapText = $SafeMargin/Center/Panel/Pad/Box/BgmRow/BgmVal
@onready var sfx_down: Button = $SafeMargin/Center/Panel/Pad/Box/SfxRow/SfxDown
@onready var sfx_bar: PixelVolumeBar = $SafeMargin/Center/Panel/Pad/Box/SfxRow/SfxBar
@onready var sfx_up: Button = $SafeMargin/Center/Panel/Pad/Box/SfxRow/SfxUp
@onready var sfx_val: BitmapText = $SafeMargin/Center/Panel/Pad/Box/SfxRow/SfxVal
@onready var zoom_btn: Button = $SafeMargin/Center/Panel/Pad/Box/ZoomRow/ZoomButton
@onready
var zoom_val: BitmapText = $SafeMargin/Center/Panel/Pad/Box/ZoomRow/ZoomButton/Center/ZoomVal
@onready var back_btn: Button = $SafeMargin/Center/Panel/Pad/Box/BackButton

var _volume_dirty: bool = false


func _ready() -> void:
	SettingsManager.bind_safe_area(safe_margin, 8)

	NesUiStyle.style_panel(panel, NesUiStyle.BORDER_CYAN)
	for btn in [bgm_down, bgm_up, sfx_down, sfx_up]:
		NesUiStyle.style_button(
			btn, NesUiStyle.BORDER_CYAN, NesUiStyle.BG_BTN_PRESSED, NesUiStyle.BG_BTN, 1
		)
	NesUiStyle.style_button(zoom_btn, NesUiStyle.BORDER_CYAN)
	NesUiStyle.style_button(back_btn, NesUiStyle.BORDER_CYAN)

	_sync_ui()

	bgm_down.pressed.connect(
		func() -> void: _set_bgm(SettingsManager.bgm_volume - VOL_BUTTON_STEP, true)
	)
	bgm_up.pressed.connect(
		func() -> void: _set_bgm(SettingsManager.bgm_volume + VOL_BUTTON_STEP, true)
	)
	bgm_bar.value_changed.connect(func(v: float) -> void: _set_bgm(v, false))
	bgm_bar.interaction_ended.connect(_on_volume_drag_ended)

	sfx_down.pressed.connect(
		func() -> void: _set_sfx(SettingsManager.sfx_volume - VOL_BUTTON_STEP, true)
	)
	sfx_up.pressed.connect(
		func() -> void: _set_sfx(SettingsManager.sfx_volume + VOL_BUTTON_STEP, true)
	)
	sfx_bar.value_changed.connect(func(v: float) -> void: _set_sfx(v, false))
	sfx_bar.interaction_ended.connect(_on_volume_drag_ended)

	zoom_btn.pressed.connect(_on_zoom_pressed)
	back_btn.pressed.connect(close)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()


func _sync_ui() -> void:
	bgm_bar.value = SettingsManager.bgm_volume
	sfx_bar.value = SettingsManager.sfx_volume
	bgm_val.text = "%3d%%" % int(roundf(SettingsManager.bgm_volume * 100.0))
	sfx_val.text = "%3d%%" % int(roundf(SettingsManager.sfx_volume * 100.0))
	zoom_val.text = SettingsManager.get_camera_zoom_label()


func _set_bgm(val: float, commit_now: bool) -> void:
	SettingsManager.bgm_volume = clampf(roundf(val * 20.0) / 20.0, 0.0, 1.0)
	AudioManager.apply_volumes()
	_sync_ui()
	if commit_now:
		_volume_dirty = false
		SettingsManager.save_settings()
		AudioManager.play_sfx("sfx/ui_tick")
	else:
		_volume_dirty = true


func _set_sfx(val: float, commit_now: bool) -> void:
	SettingsManager.sfx_volume = clampf(roundf(val * 20.0) / 20.0, 0.0, 1.0)
	AudioManager.apply_volumes()
	_sync_ui()
	if commit_now:
		_volume_dirty = false
		SettingsManager.save_settings()
		AudioManager.play_sfx("sfx/ui_tick")
	else:
		_volume_dirty = true


func _on_volume_drag_ended() -> void:
	if _volume_dirty:
		_volume_dirty = false
		SettingsManager.save_settings()
	AudioManager.play_sfx("sfx/ui_tick")


func _on_zoom_pressed() -> void:
	SettingsManager.camera_zoom_mode = (
		(SettingsManager.camera_zoom_mode + 1) % SettingsManager.ZOOM_FACTORS.size()
	)
	_volume_dirty = false
	SettingsManager.save_settings()
	AudioManager.play_sfx("sfx/ui_tick")
	_sync_ui()


func close() -> void:
	if _volume_dirty:
		_volume_dirty = false
		SettingsManager.save_settings()
	AudioManager.play_sfx("sfx/ui_tick")
	closed.emit()
	queue_free()
