class_name OilPickup
extends Node2D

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
	world_x = HighwayMath.wrap_x(wx)
	tier = spawn_tier
	road_y = tier_y
	_collected = false
	position = Vector2(HighwayMath.wrap_near(world_x, cam_x), road_y)
	reset_physics_interpolation()


func step_pickup(_delta: float, cam_x: float, cam_wrapped: bool, despawn_offset: float) -> bool:
	if _collected:
		return false
	var rel_x: float = HighwayMath.rel_x(world_x, cam_x)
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
	var dx: float = HighwayMath.wrapped_dx(world_x, player_wx)
	var dy: float = absf((road_y - 4.0) - (player_y - 8.0))
	return dx <= 14.0 and dy <= 11.0


func collect() -> void:
	if _collected:
		return
	_collected = true
	queue_free()
