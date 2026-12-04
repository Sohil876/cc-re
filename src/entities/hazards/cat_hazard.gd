class_name CatHazard
extends Node2D

enum CatState {
	IDLE,
	HIT_FLYING,
}

const CAT_FLOAT_SPEED: float = 60.0

@onready var sprite: Sprite2D = $Sprite

var world_x: float = 0.0
var tier: int = 0
var road_y: float = 72.0
var state: CatState = CatState.IDLE

var _tex_idle: Texture2D
var _tex_hit_left: Texture2D
var _tex_hit_right: Texture2D
var _fly_y: float = 0.0
var _fly_dir: int = 1


func _ready() -> void:
	_tex_idle = AssetManager.get_sprite_texture("enemies/cat_idle")
	_tex_hit_left = AssetManager.get_sprite_texture("enemies/cat_hit_left")
	_tex_hit_right = AssetManager.get_sprite_texture("enemies/cat_hit_right")
	sprite.texture = _tex_idle
	sprite.texture_filter = AssetManager.get_active_filter_mode()


func setup(wx: float, spawn_tier: int, tier_y: float, cam_x: float) -> void:
	world_x = HighwayMath.wrap_x(wx)
	tier = spawn_tier
	road_y = tier_y
	_fly_y = tier_y
	state = CatState.IDLE
	sprite.texture = _tex_idle
	position = Vector2(HighwayMath.wrap_near(world_x, cam_x), road_y)
	reset_physics_interpolation()


func trigger_hit(hit_dir: int) -> void:
	if state == CatState.HIT_FLYING:
		return
	state = CatState.HIT_FLYING
	_fly_y = road_y
	_fly_dir = -1 if hit_dir < 0 else 1
	sprite.texture = _tex_hit_right if _fly_dir >= 0 else _tex_hit_left


func step_cat(delta: float, cam_x: float, cam_wrapped: bool, despawn_offset: float) -> bool:
	if state == CatState.IDLE:
		var rel_x: float = HighwayMath.rel_x(world_x, cam_x)
		if absf(rel_x) > despawn_offset:
			queue_free()
			return false
		position = Vector2(cam_x + rel_x, road_y)
		if cam_wrapped:
			reset_physics_interpolation()
		return true

	world_x = HighwayMath.wrap_x(world_x + float(_fly_dir) * CAT_FLOAT_SPEED * delta)
	_fly_y -= CAT_FLOAT_SPEED * delta
	var fly_rel_x: float = HighwayMath.rel_x(world_x, cam_x)
	position = Vector2(cam_x + fly_rel_x, _fly_y)
	if cam_wrapped:
		reset_physics_interpolation()

	if _fly_y <= -10.0 or absf(fly_rel_x) >= despawn_offset:
		queue_free()
		return false
	return true


func overlaps_player(player_wx: float, player_y: float) -> bool:
	if state != CatState.IDLE:
		return false
	var dx: float = HighwayMath.wrapped_dx(world_x, player_wx)
	var dy: float = absf((road_y - 8.0) - (player_y - 8.0))
	return dx <= 12.0 and dy <= 8.5
