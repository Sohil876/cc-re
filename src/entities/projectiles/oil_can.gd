class_name OilCan
extends Node2D

const WORLD_WIDTH: float = 1024.0
const HORIZ_SPEED: float = 230.0
const DIAG_EXTRA_X: float = 85.0
const DIAG_FALL_SPEED: float = 90.0
const DROP_FALL_SPEED: float = 135.0
const MAX_LIFETIME: float = 1.6

@onready var sprite: Sprite2D = $Sprite

var world_x: float = 0.0
var vel_x: float = 0.0
var vel_y: float = 0.0
var _age: float = 0.0
var _consumed: bool = false
var _tier_y: Array[float] = [72.0, 120.0, 168.0, 216.0]
var _stage_query: Callable = Callable()


func _ready() -> void:
	sprite.texture = AssetManager.get_sprite_texture("objects/oil_thrown")
	sprite.texture_filter = AssetManager.get_active_filter_mode()


func launch(
	start_world_x: float,
	start_y: float,
	facing: int,
	air_mode: int,
	player_vx: float,
	cam_x: float,
	tier_y_list: Array[float],
	has_road_cb: Callable
) -> void:
	world_x = fposmod(start_world_x, WORLD_WIDTH)
	_tier_y = tier_y_list.duplicate()
	_stage_query = has_road_cb
	if air_mode == 2:
		# Ledge-fall drop: matches car's horizontal speed so it falls straight down beneath the car
		vel_x = player_vx
		vel_y = DROP_FALL_SPEED
	elif air_mode == 1:
		# Jump-angled shot: 45-degree down-forward relative to car
		vel_x = player_vx + float(facing) * DIAG_EXTRA_X
		vel_y = DIAG_FALL_SPEED
	else:
		# Grounded or flat apex: straight horizontal ahead
		vel_x = float(facing) * HORIZ_SPEED
		vel_y = 0.0
	_age = 0.0
	_consumed = false
	position = Vector2(_wrap_near(world_x, cam_x), start_y)
	reset_physics_interpolation()


func step_projectile(
	delta: float, cam_x: float, cam_wrapped: bool, half_view_w: float, floor_y: float
) -> bool:
	if _consumed:
		return false
	_age += delta
	if _age >= MAX_LIFETIME:
		consume()
		return false

	var prev_y: float = position.y
	world_x = fposmod(world_x + vel_x * delta, WORLD_WIDTH)
	var next_y: float = prev_y + vel_y * delta
	var rel_x: float = wrapf(world_x - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)

	if absf(rel_x) > half_view_w + 24.0 or next_y >= floor_y:
		consume()
		return false

	if vel_y > 0.0 and _stage_query.is_valid():
		for t in range(_tier_y.size()):
			var ty: float = _tier_y[t]
			if prev_y <= ty and next_y >= ty and bool(_stage_query.call(world_x, t)):
				consume()
				return false

	position = Vector2(cam_x + rel_x, next_y)
	if cam_wrapped:
		reset_physics_interpolation()
	return true


func is_active() -> bool:
	return not _consumed


func consume() -> void:
	if _consumed:
		return
	_consumed = true
	queue_free()


static func _wrap_near(wx: float, cam_x: float) -> float:
	return cam_x + wrapf(wx - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
