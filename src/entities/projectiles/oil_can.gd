class_name OilCan
extends Node2D

const WORLD_WIDTH: float = 1024.0
const DEFAULT_SPEED: float = 220.0
const AIR_FALL_SPEED: float = 75.0
const MAX_LIFETIME: float = 1.6

@onready var sprite: Sprite2D = $Sprite

var world_x: float = 0.0
var vel_x: float = 0.0
var vel_y: float = 0.0
var _age: float = 0.0
var _consumed: bool = false


func _ready() -> void:
	sprite.texture = AssetManager.get_sprite_texture("objects/oil_thrown")
	sprite.texture_filter = AssetManager.get_active_filter_mode()


func launch(
	start_world_x: float, start_y: float, facing: int, is_airborne: bool, cam_x: float
) -> void:
	world_x = fposmod(start_world_x, WORLD_WIDTH)
	vel_x = float(facing) * DEFAULT_SPEED
	vel_y = AIR_FALL_SPEED if is_airborne else 0.0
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

	world_x = fposmod(world_x + vel_x * delta, WORLD_WIDTH)
	var next_y: float = position.y + vel_y * delta
	var rel_x: float = wrapf(world_x - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)

	if absf(rel_x) > half_view_w + 24.0 or next_y >= floor_y:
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
