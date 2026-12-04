class_name PauseMenu
extends CanvasLayer

signal resume_requested
signal quit_requested

const SETTINGS_MENU_SCENE := preload("res://src/ui/menus/settings_menu.tscn")

@onready var safe_margin: MarginContainer = $SafeMargin
@onready var panel: PanelContainer = $SafeMargin/Center/Panel
@onready var pause_banner: TextureRect = $SafeMargin/Center/Panel/Pad/Box/PauseBanner
@onready var resume_btn: Button = $SafeMargin/Center/Panel/Pad/Box/ResumeButton
@onready var settings_btn: Button = $SafeMargin/Center/Panel/Pad/Box/SettingsButton
@onready var quit_btn: Button = $SafeMargin/Center/Panel/Pad/Box/QuitButton

var _settings_inst: SettingsMenu = null


func _ready() -> void:
	SettingsManager.bind_safe_area(safe_margin, 8)

	NesUiStyle.style_panel(panel, NesUiStyle.BORDER_CYAN)
	NesUiStyle.style_button(resume_btn, NesUiStyle.BORDER_CYAN)
	NesUiStyle.style_button(settings_btn, NesUiStyle.BORDER_CYAN)
	NesUiStyle.style_button(quit_btn, NesUiStyle.BORDER_RED, NesUiStyle.BG_BTN_RED_PRESSED)

	pause_banner.texture = AssetManager.get_sprite_texture("ui/pause_banner")
	pause_banner.texture_filter = AssetManager.get_active_filter_mode()

	resume_btn.pressed.connect(func() -> void: resume_requested.emit())
	settings_btn.pressed.connect(_on_settings_pressed)
	quit_btn.pressed.connect(func() -> void: quit_requested.emit())


func handle_back() -> void:
	if is_instance_valid(_settings_inst):
		_settings_inst.close()
	else:
		resume_requested.emit()


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_settings_inst):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_P:
			get_viewport().set_input_as_handled()
			resume_requested.emit()


func _on_settings_pressed() -> void:
	if is_instance_valid(_settings_inst):
		return
	AudioManager.play_sfx("sfx/ui_tick")
	panel.visible = false
	_settings_inst = SETTINGS_MENU_SCENE.instantiate()
	add_child(_settings_inst)
	_settings_inst.closed.connect(_on_settings_closed)


func _on_settings_closed() -> void:
	_settings_inst = null
	panel.visible = true
