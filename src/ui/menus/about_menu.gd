class_name AboutMenu
extends CanvasLayer

signal closed

const REPO_URL := "https://github.com/Sohil876/cc-re"

@onready var safe_margin: MarginContainer = $SafeMargin
@onready var panel: PanelContainer = $SafeMargin/Center/Panel
@onready var app_icon: TextureRect = $SafeMargin/Center/Panel/Pad/Box/HeaderRow/AppIcon
@onready
var version_text: BitmapText = $SafeMargin/Center/Panel/Pad/Box/HeaderRow/TitleCol/VersionText
@onready var github_btn: Button = $SafeMargin/Center/Panel/Pad/Box/GithubButton
@onready var back_btn: Button = $SafeMargin/Center/Panel/Pad/Box/BackButton


func _ready() -> void:
	SettingsManager.apply_safe_area_margins(safe_margin, 8)
	get_viewport().size_changed.connect(
		func() -> void: SettingsManager.apply_safe_area_margins(safe_margin, 8)
	)

	NesUiStyle.style_panel(panel, NesUiStyle.BORDER_CYAN)
	NesUiStyle.style_button(github_btn, NesUiStyle.BORDER_CYAN)
	NesUiStyle.style_button(back_btn, NesUiStyle.BORDER_CYAN)

	app_icon.texture = load("res://icon.png") as Texture2D
	app_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	var raw_ver: String = (
		String(ProjectSettings.get_setting("application/config/version", "")).strip_edges()
	)
	if raw_ver.is_empty():
		version_text.text = "V1.0.0"
	else:
		var clean_ver: String = raw_ver.lstrip("vV")
		version_text.text = "V%s" % clean_ver

	github_btn.pressed.connect(_on_github_pressed)
	back_btn.pressed.connect(_close)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_close()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close()


func _on_github_pressed() -> void:
	AudioManager.play_sfx("sfx/ui_tick")
	OS.shell_open(REPO_URL)


func _close() -> void:
	AudioManager.play_sfx("sfx/ui_tick")
	closed.emit()
	queue_free()
