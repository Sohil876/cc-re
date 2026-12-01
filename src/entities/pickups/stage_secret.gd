class_name StageSecret
extends Node2D

enum SecretKind {
	NY_1UP,
	PARIS_COMET,
	TOKYO_RABBIT,
}

const WORLD_WIDTH: float = 1024.0

# Tokyo Rabbit vertical wave steps (vy px/s, duration sec)
const RABBIT_WAVE: Array = [
	[60.0, 1.267],
	[120.0, 0.800],
	[0.0, 0.067],
	[-120.0, 0.267],
	[-60.0, 0.533],
	[0.0, 0.067],
	[60.0, 0.533],
	[120.0, 0.267],
	[0.0, 0.067],
	[-120.0, 9.0],
]

@onready var sprite: Sprite2D = $Sprite

var kind: SecretKind = SecretKind.NY_1UP
var world_x: float = 0.0
var cur_y: float = 48.0

var _collected: bool = false
var _screen_offset_x: float = 0.0
var _wave_idx: int = 0
var _wave_timer: float = 0.0


func setup(p_kind: SecretKind, spawn_offset_x: float, start_y: float, cam_x: float) -> void:
	kind = p_kind
	_screen_offset_x = spawn_offset_x
	world_x = fposmod(cam_x + _screen_offset_x, WORLD_WIDTH)
	cur_y = start_y
	_collected = false
	_wave_idx = 0
	_wave_timer = 0.0

	var key: String = "objects/secret_ny_1up"
	match kind:
		SecretKind.NY_1UP:
			key = "objects/secret_ny_1up"
		SecretKind.PARIS_COMET:
			key = "objects/secret_paris_comet"
		SecretKind.TOKYO_RABBIT:
			key = "objects/secret_tokyo_rabbit"

	sprite.texture = AssetManager.get_sprite_texture(key)
	sprite.texture_filter = AssetManager.get_active_filter_mode()
	position = Vector2(_wrap_near(world_x, cam_x), cur_y)
	reset_physics_interpolation()


func step_secret(delta: float, cam_x: float, cam_wrapped: bool, despawn_offset: float) -> bool:
	if _collected:
		return false

	match kind:
		SecretKind.NY_1UP:
			# Glides rightward at +30 px/s in screen space
			_screen_offset_x += 30.0 * delta
		SecretKind.PARIS_COMET:
			# Streaks diagonally down-left across the Paris sky
			_screen_offset_x -= 72.0 * delta
			cur_y += 15.0 * delta
		SecretKind.TOKYO_RABBIT:
			# Flies leftward at -60 px/s with wave path
			_screen_offset_x -= 60.0 * delta
			var step_entry: Array = RABBIT_WAVE[mini(_wave_idx, RABBIT_WAVE.size() - 1)]
			cur_y += float(step_entry[0]) * delta
			_wave_timer += delta
			if _wave_timer >= float(step_entry[1]) and _wave_idx < RABBIT_WAVE.size() - 1:
				_wave_timer -= float(step_entry[1])
				_wave_idx += 1

	world_x = fposmod(cam_x + _screen_offset_x, WORLD_WIDTH)
	if absf(_screen_offset_x) > despawn_offset or cur_y < -20.0 or cur_y > 256.0:
		queue_free()
		return false

	position = Vector2(cam_x + _screen_offset_x, cur_y)
	if cam_wrapped:
		reset_physics_interpolation()
	return true


func is_collectible() -> bool:
	return (not _collected) and kind != SecretKind.PARIS_COMET


func overlaps_player(player_wx: float, player_y: float) -> bool:
	if not is_collectible():
		return false
	var dx: float = absf(wrapf(world_x - player_wx, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5))
	var dy: float = absf((cur_y - 8.0) - (player_y - 8.0))
	return dx <= 15.0 and dy <= 15.0


func collect() -> void:
	if _collected:
		return
	_collected = true
	queue_free()


static func _wrap_near(wx: float, cam_x: float) -> float:
	return cam_x + wrapf(wx - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
