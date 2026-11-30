class_name CatHazard
extends Node2D

enum CatState {
	IDLE,
	HIT_FLYING,
}

const WORLD_WIDTH: float = 1024.0
const MAX_LIFETIME: float = 18.0
const FLY_SPEED_X: float = 88.0
const FLY_LAUNCH_Y: float = -125.0
const FLY_GRAVITY: float = 165.0

@onready var sprite: Sprite2D = $Sprite

var world_x: float = 0.0
var tier: int = 0
var road_y: float = 72.0
var state: CatState = CatState.IDLE

var _tex_idle: Texture2D
var _tex_hit_left: Texture2D
var _tex_hit_right: Texture2D
var _age: float = 0.0
var _fly_y: float = 0.0
var _vel_x: float = 0.0
var _vel_y: float = 0.0


func _ready() -> void:
	_tex_idle = AssetManager.get_sprite_texture("enemies/cat_idle")
	_tex_hit_left = AssetManager.get_sprite_texture("enemies/cat_hit_left")
	_tex_hit_right = AssetManager.get_sprite_texture("enemies/cat_hit_right")
	sprite.texture = _tex_idle
	sprite.texture_filter = AssetManager.get_active_filter_mode()


func setup(wx: float, spawn_tier: int, tier_y: float, cam_x: float) -> void:
	world_x = fposmod(wx, WORLD_WIDTH)
	tier = spawn_tier
	road_y = tier_y
	_fly_y = tier_y
	state = CatState.IDLE
	_age = 0.0
	sprite.texture = _tex_idle
	position = Vector2(_wrap_near(world_x, cam_x), road_y)
	reset_physics_interpolation()


func trigger_hit(hit_dir: int) -> void:
	if state == CatState.HIT_FLYING:
		return
	state = CatState.HIT_FLYING
	_fly_y = road_y
	var dir_sign: int = -1 if hit_dir < 0 else 1
	_vel_x = float(dir_sign) * FLY_SPEED_X
	_vel_y = FLY_LAUNCH_Y
	sprite.texture = _tex_hit_right if dir_sign >= 0 else _tex_hit_left


func step_cat(delta: float, cam_x: float, cam_wrapped: bool, half_view_w: float) -> bool:
	_age += delta
	if state == CatState.IDLE:
		var rel_x: float = wrapf(world_x - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
		if _age >= MAX_LIFETIME or absf(rel_x) > half_view_w + 150.0:
			queue_free()
			return false
		position = Vector2(cam_x + rel_x, road_y)
		if cam_wrapped:
			reset_physics_interpolation()
		return true

	# HIT_FLYING: arcs upward and flips off-screen while Der Flohwalzer plays
	world_x = fposmod(world_x + _vel_x * delta, WORLD_WIDTH)
	_vel_y += FLY_GRAVITY * delta
	_fly_y += _vel_y * delta
	var fly_rel_x: float = wrapf(world_x - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
	position = Vector2(cam_x + fly_rel_x, _fly_y)
	if cam_wrapped:
		reset_physics_interpolation()
	return true


func overlaps_player(player_wx: float, player_y: float) -> bool:
	if state != CatState.IDLE:
		return false
	var dx: float = absf(wrapf(world_x - player_wx, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5))
	var dy: float = absf((road_y - 8.0) - (player_y - 8.0))
	return dx <= 13.0 and dy <= 11.0


static func _wrap_near(wx: float, cam_x: float) -> float:
	return cam_x + wrapf(wx - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
