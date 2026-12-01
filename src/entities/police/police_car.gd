class_name PoliceCar
extends Node2D

enum PoliceState {
	DRIVING,
	STUNNED,
	KNOCKED_OFF,
}

const WORLD_WIDTH: float = 1024.0
const FALL_SPEED: float = 30.0  # Matches NES sub_DC61 (1 px every 2nd frame)
const KNOCK_SPEED: float = 260.0

@onready var sprite: AnimatedSprite2D = $CarSprite

var slot_index: int = -1
var world_x: float = 0.0
var road_y: float = 72.0
var facing: int = 1
var vel_x: float = 88.0
var state: PoliceState = PoliceState.DRIVING

var _tier_y: Array[float] = [72.0, 120.0, 168.0, 216.0]
var _stage_query: Callable = Callable()
var _despawned: bool = false


func setup(
	p_slot_index: int,
	variant_name: String,
	spawn_wx: float,
	spawn_tier: int,
	tier_y_list: Array[float],
	move_dir: int,
	drive_speed: float,
	has_road_cb: Callable,
	cam_x: float
) -> void:
	slot_index = p_slot_index
	_tier_y = tier_y_list.duplicate()
	_stage_query = has_road_cb
	world_x = fposmod(spawn_wx, WORLD_WIDTH)
	road_y = _tier_y[clampi(spawn_tier, 0, _tier_y.size() - 1)]
	facing = -1 if move_dir < 0 else 1
	vel_x = float(facing) * drive_speed
	state = PoliceState.DRIVING
	_despawned = false

	var sf := (
		AssetManager
		. build_strip_sprite_frames(
			{
				"drive": ["enemies/%s_drive" % variant_name, 10.0, true],
				"spin": ["enemies/%s_spin" % variant_name, 18.0, true],
			}
		)
	)
	sprite.sprite_frames = sf
	sprite.texture_filter = AssetManager.get_active_filter_mode()
	sprite.flip_h = (facing < 0)
	if sf.has_animation("drive"):
		sprite.play("drive")

	position = Vector2(_wrap_near(world_x, cam_x), road_y)
	reset_physics_interpolation()


func stun_by_oil(player_facing: int) -> void:
	if state != PoliceState.DRIVING:
		return
	state = PoliceState.STUNNED
	vel_x *= 0.80 if (facing == player_facing) else 0.35
	sprite.flip_h = false
	if sprite.sprite_frames != null and sprite.sprite_frames.has_animation("spin"):
		sprite.play("spin")
		sprite.speed_scale = 1.0


func knock_off(knock_dir: int) -> void:
	if state == PoliceState.KNOCKED_OFF:
		return
	state = PoliceState.KNOCKED_OFF
	facing = -1 if knock_dir < 0 else 1
	vel_x = float(facing) * KNOCK_SPEED
	sprite.flip_h = false
	if sprite.sprite_frames != null and sprite.sprite_frames.has_animation("spin"):
		sprite.play("spin")
		sprite.speed_scale = 1.6


func step_police(delta: float, cam_x: float, cam_wrapped: bool, despawn_offset: float) -> bool:
	if _despawned:
		return false

	match state:
		PoliceState.DRIVING:
			world_x = fposmod(world_x + vel_x * delta, WORLD_WIDTH)
			_apply_road_gravity(delta)
			sprite.flip_h = (facing < 0)

		PoliceState.STUNNED:
			world_x = fposmod(world_x + vel_x * delta, WORLD_WIDTH)
			_apply_road_gravity(delta)

		PoliceState.KNOCKED_OFF:
			world_x = fposmod(world_x + vel_x * delta, WORLD_WIDTH)

	var rel_x: float = wrapf(world_x - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
	if absf(rel_x) > despawn_offset:
		_despawned = true
		queue_free()
		return false

	position = Vector2(cam_x + rel_x, road_y)
	if cam_wrapped:
		reset_physics_interpolation()
	return true


func _has_road_under(tier: int) -> bool:
	if tier >= _tier_y.size() - 1:
		return true
	if not _stage_query.is_valid():
		return true
	return (
		bool(_stage_query.call(world_x, tier))
		or bool(_stage_query.call(world_x + 4.0, tier))
		or bool(_stage_query.call(world_x - 4.0, tier))
	)


func _apply_road_gravity(delta: float) -> void:
	var bottom_y: float = _tier_y[_tier_y.size() - 1]
	if road_y >= bottom_y:
		road_y = bottom_y
		return

	for t in range(_tier_y.size()):
		if absf(road_y - _tier_y[t]) <= 1.5:
			if _has_road_under(t):
				road_y = _tier_y[t]
				return

	var prev_y: float = road_y
	var next_y: float = road_y + FALL_SPEED * delta
	for t in range(_tier_y.size()):
		var ty: float = _tier_y[t]
		if prev_y <= ty + 1.5 and next_y >= ty:
			if _has_road_under(t):
				road_y = ty
				return
	road_y = minf(next_y, bottom_y)


func overlaps_point(other_wx: float, other_center_y: float, half_w: float, half_h: float) -> bool:
	if _despawned:
		return false
	var dx: float = absf(wrapf(world_x - other_wx, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5))
	var dy: float = absf((road_y - 8.0) - other_center_y)
	return dx <= half_w and dy <= half_h


static func _wrap_near(wx: float, cam_x: float) -> float:
	return cam_x + wrapf(wx - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
