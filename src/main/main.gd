extends Node

const BOOT_IMPORT_SCENE := preload("res://src/ui/boot/boot_import.tscn")
const TITLE_SCENE := preload("res://src/ui/title/title_screen.tscn")

@onready var scene_host: Node = $SceneHost


func _ready() -> void:
	if AssetManager.has_ready_base_pack():
		_show_title()
	else:
		_show_boot_import()


func _swap_scene(packed: PackedScene) -> Node:
	for child in scene_host.get_children():
		child.queue_free()
	var inst := packed.instantiate()
	scene_host.add_child(inst)
	return inst


func _show_boot_import() -> void:
	AudioManager.stop_bgm()
	var screen := _swap_scene(BOOT_IMPORT_SCENE)
	screen.import_completed.connect(_show_title)


func _show_title() -> void:
	var screen := _swap_scene(TITLE_SCENE)
	screen.reimport_requested.connect(_show_boot_import)
	screen.play_requested.connect(_on_play_requested)


func _on_play_requested() -> void:
	# Stage 2 vertical slice will swap directly into HighwayStage here
	print("PLAY requested — ready for Stage 2 HighwayStage!")
