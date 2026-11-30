class_name RoadSpike
extends Node2D

signal jumped_over(spike: RoadSpike)

enum SpikeState {
	RISING,
	FULL,
}

const WORLD_WIDTH: float = 1024.0
const RISING_DURATION: float = 0.533  # Exact NES $20 frames at 60 Hz

@onready var sprite: Sprite2D = $Sprite

var world_x: float = 0.0
var tier: int = 0
var road_y: float = 72.0
var state: SpikeState = SpikeState.RISING

var _tex_rising: Texture2D
var _tex_full: Texture2D
var _age: float = 0.0
var _jumped_tracked: bool = false


func _ready() -> void:
	_tex_rising = AssetManager.get_sprite_texture("objects/spike_rising")
	_tex_full = AssetManager.get_sprite_texture("objects/spike_full")
	sprite.texture = _tex_rising
	sprite.texture_filter = AssetManager.get_active_filter_mode()


func setup(wx: float, spawn_tier: int, tier_y: float, cam_x: float) -> void:
	world_x = fposmod(wx, WORLD_WIDTH)
	tier = spawn_tier
	road_y = tier_y
	state = SpikeState.RISING
	_age = 0.0
	_jumped_tracked = false

	sprite.texture = _tex_rising
	sprite.position = Vector2(0.0, -4.0)
	sprite.visible = true
	position = Vector2(_wrap_near(world_x, cam_x), road_y)
	reset_physics_interpolation()


func step_spike(
	delta: float,
	cam_x: float,
	cam_wrapped: bool,
	half_view_w: float,
	player_wx: float,
	player_y: float,
	player_airborne: bool
) -> bool:
	_age += delta
	if state == SpikeState.RISING and _age >= RISING_DURATION:
		state = SpikeState.FULL
		sprite.texture = _tex_full
		sprite.position = Vector2(0.0, -8.0)

	# Matches NES loc_98E4: jumping cleanly over a spike resets linger timer ($29 = 0)
	if not _jumped_tracked and player_airborne:
		var dx_p: float = absf(wrapf(world_x - player_wx, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5))
		if dx_p <= 10.0 and player_y < road_y - 10.0 and player_y >= road_y - 46.0:
			_jumped_tracked = true
			jumped_over.emit(self)

	# Matches NES loc_98DD: spikes never retract; they despawn once scrolled off-screen
	var rel_x: float = wrapf(world_x - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
	if absf(rel_x) > half_view_w + 48.0:
		queue_free()
		return false

	position = Vector2(cam_x + rel_x, road_y)
	if cam_wrapped:
		reset_physics_interpolation()
	return true


func overlaps_player(player_wx: float, player_y: float) -> bool:
	if state != SpikeState.FULL:
		return false
	var dx: float = absf(wrapf(world_x - player_wx, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5))
	return dx <= 10.0 and player_y >= road_y - 12.0 and player_y <= road_y + 4.0


static func _wrap_near(wx: float, cam_x: float) -> float:
	return cam_x + wrapf(wx - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
