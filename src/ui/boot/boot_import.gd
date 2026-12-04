extends Control

signal import_completed
signal back_requested

@onready var safe_margin: MarginContainer = $SafeMargin
@onready var cache_check: CheckBox = $SafeMargin/Center/PanelBox/CacheRomCheck
@onready var select_btn: Button = $SafeMargin/Center/PanelBox/SelectRomButton
@onready var progress_bar: ProgressBar = $SafeMargin/Center/PanelBox/ProgressBar
@onready var status_label: Label = $SafeMargin/Center/PanelBox/StatusLabel
@onready var rom_dialog: FileDialog = $RomFileDialog

var auto_rebake_rom_path: String = ""
var auto_rebake_notice: String = ""

var _bake_thread: Thread = null
var _is_baking: bool = false


func _ready() -> void:
	SettingsManager.bind_safe_area(safe_margin, 12)

	cache_check.button_pressed = SettingsManager.cache_rom_locally
	cache_check.toggled.connect(_on_cache_toggled)
	select_btn.pressed.connect(_on_select_pressed)
	rom_dialog.file_selected.connect(_on_rom_file_selected)

	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		rom_dialog.use_native_dialog = true

	if OS.get_name() == "Android":
		rom_dialog.filters = PackedStringArray(["*.* ; All Files"])
	else:
		rom_dialog.filters = PackedStringArray(["*.nes ; NES ROM Files", "*.* ; All Files"])

	if not auto_rebake_rom_path.is_empty():
		status_label.text = "Updating baked assets..."
		call_deferred("_on_rom_file_selected", auto_rebake_rom_path)
	elif not auto_rebake_notice.is_empty():
		status_label.text = auto_rebake_notice


func _exit_tree() -> void:
	if _bake_thread != null and _bake_thread.is_started():
		_bake_thread.wait_to_finish()


func handle_back() -> void:
	if rom_dialog.visible:
		rom_dialog.hide()
		return
	if _is_baking:
		return
	if AssetManager.has_ready_base_pack() and AssetManager.get_outdated_pack_info().is_empty():
		back_requested.emit()
	else:
		get_tree().quit()


func _on_cache_toggled(pressed: bool) -> void:
	SettingsManager.cache_rom_locally = pressed
	SettingsManager.save_settings()


func _on_select_pressed() -> void:
	if _is_baking:
		return
	status_label.text = "Opening file picker..."
	rom_dialog.popup_centered_ratio(0.85)


func _on_rom_file_selected(path: String) -> void:
	status_label.text = "Verifying ROM checksum..."
	var verified := RomVerifier.verify_file(path)
	if not bool(verified.get("ok", false)):
		status_label.text = String(verified.get("error", "ROM verification failed."))
		return

	_is_baking = true
	select_btn.disabled = true
	cache_check.disabled = true
	progress_bar.visible = true
	progress_bar.value = 5.0
	status_label.text = "Verified: %s" % String(verified["profile"]["display_name"])

	_bake_thread = Thread.new()
	_bake_thread.start(_bake_worker.bind(verified, cache_check.button_pressed))


func _bake_worker(verified: Dictionary, cache_rom: bool) -> void:
	var prog_cb := func(msg: String, ratio: float) -> void:
		call_deferred("_on_bake_progress", msg, ratio)
	var result := PackBaker.bake_from_verified(verified, cache_rom, prog_cb)
	call_deferred("_on_bake_finished", result)


func _on_bake_progress(msg: String, ratio: float) -> void:
	status_label.text = msg
	progress_bar.value = clampf(ratio * 100.0, 0.0, 100.0)


func _on_bake_finished(result: Dictionary) -> void:
	if _bake_thread != null and _bake_thread.is_started():
		_bake_thread.wait_to_finish()
	_bake_thread = null
	_is_baking = false
	select_btn.disabled = false
	cache_check.disabled = false

	if not bool(result.get("ok", false)):
		progress_bar.visible = false
		status_label.text = String(result.get("error", "Asset baking failed."))
		return

	var pack_id: String = String(result["pack_id"])
	SettingsManager.ensure_pack_in_stack(pack_id)
	AssetManager.reload_packs()
	status_label.text = "Assets ready!"
	import_completed.emit()
