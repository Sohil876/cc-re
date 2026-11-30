class_name PoliceCar
extends Node2D

enum PoliceState {
	DRIVING,
	STUNNED,
	KNOCKED_OFF,
}

const WORLD_WIDTH: float = 1024.0
const FALL_SPEED: float = 84.0
const STUN_FRICTION: float = 220.0
const KNOCK_SPEED: float = 240.0
const STUN_MAX_TIME: float = 6.5

@onready var sprite: AnimatedSprite2D = $CarSprite

var world_x: float = 0.0
var road_y: float = 72.0
var facing: int = -1
var vel_x: float = -65.0
var state: PoliceState = PoliceState.DRIVING

var _tier_y: Array[float] = [72.0, 120.0, 168.0, 216.0]
var _stage_query: Callable = Callable()
var _stun_timer: float = 0.0
var _despawned: bool = false


func setup(
	variant_name: String,
	spawn_wx: float,
	spawn_tier: int,
	tier_y_list: Array[float],
	move_dir: int,
	drive_speed: float,
	has_road_cb: Callable,
	cam_x: float
) -> void:
	_tier_y = tier_y_list.duplicate()
	_stage_query = has_road_cb
	world_x = fposmod(spawn_wx, WORLD_WIDTH)
	road_y = _tier_y[clampi(spawn_tier, 0, _tier_y.size() - 1)]
	facing = -1 if move_dir < 0 else 1
	vel_x = float(facing) * drive_speed
	state = PoliceState.DRIVING
	_stun_timer = 0.0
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


func stun_by_oil() -> void:
	if state != PoliceState.DRIVING:
		return
	state = PoliceState.STUNNED
	_stun_timer = STUN_MAX_TIME
	vel_x *= 0.25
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


func step_police(delta: float, cam_x: float, cam_wrapped: bool, half_view_w: float) -> bool:
	if _despawned:
		return false

	match state:
		PoliceState.DRIVING:
			world_x = fposmod(world_x + vel_x * delta, WORLD_WIDTH)
			_apply_road_gravity(delta)
			sprite.flip_h = (facing < 0)

		PoliceState.STUNNED:
			_stun_timer -= delta
			vel_x = move_toward(vel_x, 0.0, STUN_FRICTION * delta)
			world_x = fposmod(world_x + vel_x * delta, WORLD_WIDTH)
			_apply_road_gravity(delta)
			if _stun_timer <= 0.0:
				state = PoliceState.DRIVING
				vel_x = float(facing) * 65.0
				sprite.flip_h = (facing < 0)
				if sprite.sprite_frames != null and sprite.sprite_frames.has_animation("drive"):
					sprite.play("drive")

		PoliceState.KNOCKED_OFF:
			world_x = fposmod(world_x + vel_x * delta, WORLD_WIDTH)

	var rel_x: float = wrapf(world_x - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
	var despawn_margin: float = half_view_w + (36.0 if state == PoliceState.KNOCKED_OFF else 80.0)
	if absf(rel_x) > despawn_margin:
		_despawned = true
		queue_free()
		return false

	position = Vector2(cam_x + rel_x, road_y)
	if cam_wrapped:
		reset_physics_interpolation()
	return true


func _apply_road_gravity(delta: float) -> void:
	var bottom_y: float = _tier_y[_tier_y.size() - 1]
	if road_y >= bottom_y:
		road_y = bottom_y
		return

	for t in range(_tier_y.size()):
		if absf(road_y - _tier_y[t]) <= 1.5:
			if (
				t == _tier_y.size() - 1
				or (_stage_query.is_valid() and bool(_stage_query.call(world_x, t)))
			):
				road_y = _tier_y[t]
				return

	var prev_y: float = road_y
	var next_y: float = road_y + FALL_SPEED * delta
	for t in range(_tier_y.size()):
		var ty: float = _tier_y[t]
		if prev_y <= ty + 1.5 and next_y >= ty:
			if (
				t == _tier_y.size() - 1
				or (_stage_query.is_valid() and bool(_stage_query.call(world_x, t)))
			):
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
