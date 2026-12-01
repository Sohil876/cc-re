class_name OilPickup
extends Node2D

const WORLD_WIDTH: float = 1024.0

@onready var sprite: Sprite2D = $Sprite

var slot_index: int = -1
var world_x: float = 0.0
var tier: int = 0
var road_y: float = 72.0
var _collected: bool = false


func _ready() -> void:
	sprite.texture = AssetManager.get_sprite_texture("objects/oil_pickup")
	sprite.texture_filter = AssetManager.get_active_filter_mode()


func setup(p_slot_index: int, wx: float, spawn_tier: int, tier_y: float, cam_x: float) -> void:
	slot_index = p_slot_index
	world_x = fposmod(wx, WORLD_WIDTH)
	tier = spawn_tier
	road_y = tier_y
	_collected = false
	position = Vector2(_wrap_near(world_x, cam_x), road_y)
	reset_physics_interpolation()


func step_pickup(_delta: float, cam_x: float, cam_wrapped: bool, despawn_offset: float) -> bool:
	if _collected:
		return false
	var rel_x: float = wrapf(world_x - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
	if absf(rel_x) > despawn_offset:
		queue_free()
		return false
	position = Vector2(cam_x + rel_x, road_y)
	if cam_wrapped:
		reset_physics_interpolation()
	return true


func overlaps_player(player_wx: float, player_y: float) -> bool:
	if _collected:
		return false
	var dx: float = absf(wrapf(world_x - player_wx, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5))
	var dy: float = absf((road_y - 4.0) - (player_y - 8.0))
	return dx <= 14.0 and dy <= 11.0


func collect() -> void:
	if _collected:
		return
	_collected = true
	queue_free()


static func _wrap_near(wx: float, cam_x: float) -> float:
	return cam_x + wrapf(wx - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
