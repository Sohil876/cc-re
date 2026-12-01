class_name BalloonPickup
extends Node2D

const WORLD_WIDTH: float = 1024.0
const DRIFT_SPEED: float = 14.0

@onready var sprite: Sprite2D = $Sprite

var world_x: float = 0.0
var tier: int = 0
var float_y: float = 56.0
var drift_dir: int = -1
var _collected: bool = false


func setup(
	wx: float,
	spawn_tier: int,
	tier_y: float,
	move_dir: int,
	cam_x: float,
	sprite_key: String = "objects/balloon"
) -> void:
	world_x = fposmod(wx, WORLD_WIDTH)
	tier = spawn_tier
	float_y = tier_y - 16.0
	drift_dir = -1 if move_dir < 0 else 1
	_collected = false
	sprite.texture = AssetManager.get_sprite_texture(sprite_key)
	sprite.texture_filter = AssetManager.get_active_filter_mode()
	position = Vector2(_wrap_near(world_x, cam_x), float_y)
	reset_physics_interpolation()


func step_balloon(delta: float, cam_x: float, cam_wrapped: bool, despawn_offset: float) -> bool:
	if _collected:
		return false
	world_x = fposmod(world_x + float(drift_dir) * DRIFT_SPEED * delta, WORLD_WIDTH)
	var rel_x: float = wrapf(world_x - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
	if absf(rel_x) > despawn_offset:
		queue_free()
		return false
	position = Vector2(cam_x + rel_x, float_y)
	if cam_wrapped:
		reset_physics_interpolation()
	return true


func overlaps_player(player_wx: float, player_y: float) -> bool:
	if _collected:
		return false
	var dx: float = absf(wrapf(world_x - player_wx, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5))
	var dy: float = absf((float_y - 8.0) - (player_y - 8.0))
	return dx <= 15.0 and dy <= 15.0


func collect() -> void:
	if _collected:
		return
	_collected = true
	queue_free()


static func _wrap_near(wx: float, cam_x: float) -> float:
	return cam_x + wrapf(wx - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
