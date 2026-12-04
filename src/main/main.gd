extends Node

const BOOT_IMPORT_SCENE := preload("res://src/ui/boot/boot_import.tscn")
const TITLE_SCENE := preload("res://src/ui/title/title_screen.tscn")
const HIGHWAY_STAGE_SCENE := preload("res://src/stages/highway_stage.tscn")
const PLAYER_CARD_SCENE := preload("res://src/ui/intermission/player_card.tscn")
const STAGE_CLEAR_SCENE := preload("res://src/ui/intermission/stage_clear_screen.tscn")

const STAGE_RESOURCES: Array[StageData] = [
	preload("res://src/data/stages/01_new_york.tres"),
	preload("res://src/data/stages/02_london.tres"),
	preload("res://src/data/stages/03_paris.tres"),
	preload("res://src/data/stages/04_frankfurt.tres"),
	preload("res://src/data/stages/05_delhi.tres"),
	preload("res://src/data/stages/06_tokyo.tres"),
]

@onready var scene_host: Node = $SceneHost

var _saved_max_fps: int = 0
var _render_paused: bool = false
var _current_stage_idx: int = 0
var _active_stage: HighwayStage = null


func _ready() -> void:
	get_tree().quit_on_go_back = false
	if not AssetManager.has_ready_base_pack():
		_show_boot_import()
		return

	var outdated := AssetManager.get_outdated_pack_info()
	if not outdated.is_empty():
		_show_boot_import(
			String(outdated.get("cached_rom_path", "")),
			"Asset baker updated — select your USA NES ROM to refresh audio/assets."
		)
	else:
		_show_title()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_handle_go_back()
		NOTIFICATION_APPLICATION_PAUSED:
			if not _render_paused:
				_saved_max_fps = Engine.max_fps
				_render_paused = true
				RenderingServer.render_loop_enabled = false
				Engine.max_fps = 30
		NOTIFICATION_APPLICATION_RESUMED:
			if _render_paused:
				_render_paused = false
				Engine.max_fps = _saved_max_fps
				RenderingServer.render_loop_enabled = true


func _handle_go_back() -> void:
	if scene_host == null or scene_host.get_child_count() == 0:
		return
	var active := scene_host.get_child(scene_host.get_child_count() - 1)
	if is_instance_valid(active) and active.has_method("handle_back"):
		active.call("handle_back")


func _swap_scene(packed: PackedScene, pre_add: Callable = Callable()) -> Node:
	get_tree().paused = false
	AudioManager.set_bgm_paused(false)
	_active_stage = null
	for child in scene_host.get_children():
		scene_host.remove_child(child)
		child.queue_free()
	var inst := packed.instantiate()
	if pre_add.is_valid():
		pre_add.call(inst)
	scene_host.add_child(inst)
	return inst


func _show_boot_import(auto_rom_path: String = "", notice: String = "") -> void:
	AudioManager.stop_bgm()
	var screen := _swap_scene(
		BOOT_IMPORT_SCENE,
		func(node: Node) -> void:
			node.auto_rebake_rom_path = auto_rom_path
			node.auto_rebake_notice = notice
	)
	screen.import_completed.connect(_show_title)
	screen.back_requested.connect(_show_title)


func _show_title() -> void:
	var screen := _swap_scene(TITLE_SCENE)
	screen.reimport_requested.connect(func() -> void: _show_boot_import())
	screen.play_requested.connect(_on_play_requested)


func _on_play_requested() -> void:
	GameState.start_new_game()
	_current_stage_idx = 0
	_show_player_ready_then_stage(_current_stage_idx)


func _show_player_ready_then_stage(index: int) -> void:
	var card: PlayerCard = _swap_scene(PLAYER_CARD_SCENE)
	card.setup_player_ready(1, 1.45)
	card.finished.connect(func() -> void: call_deferred("_start_stage", index))


func _start_stage(index: int) -> void:
	var target_data: StageData = STAGE_RESOURCES[index % STAGE_RESOURCES.size()]
	var stage: HighwayStage = _swap_scene(
		HIGHWAY_STAGE_SCENE,
		func(node: Node) -> void: (node as HighwayStage).stage_data = target_data
	)
	_active_stage = stage
	stage.stage_completed.connect(_on_stage_completed)
	stage.warp_swap_requested.connect(_on_warp_swap_requested)
	stage.exit_to_title_requested.connect(_show_title)
	stage.game_over_requested.connect(_on_game_over)


func _on_stage_completed(completed: StageData) -> void:
	call_deferred("_show_stage_clear_screen", completed)


func _show_stage_clear_screen(completed: StageData) -> void:
	var clr: StageClearScreen = _swap_scene(
		STAGE_CLEAR_SCENE,
		func(node: Node) -> void: (node as StageClearScreen).stage_data = completed
	)
	clr.completed.connect(_on_stage_clear_finished)


func _on_stage_clear_finished() -> void:
	_current_stage_idx = (_current_stage_idx + 1) % STAGE_RESOURCES.size()
	call_deferred("_show_player_ready_then_stage", _current_stage_idx)


func _on_warp_swap_requested(stages_to_skip: int) -> void:
	_current_stage_idx = (_current_stage_idx + maxi(1, stages_to_skip)) % STAGE_RESOURCES.size()
	if is_instance_valid(_active_stage):
		_active_stage.apply_warp_destination(STAGE_RESOURCES[_current_stage_idx])


func _on_game_over() -> void:
	call_deferred("_show_game_over_screen")


func _show_game_over_screen() -> void:
	AudioManager.stop_bgm()
	var card: PlayerCard = _swap_scene(PLAYER_CARD_SCENE)
	card.setup_game_over(1, 3.0)
	card.finished.connect(func() -> void: call_deferred("_show_title"))
