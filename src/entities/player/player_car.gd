class_name PlayerCar
extends Node2D

signal oil_fired(world_x: float, fire_y: float, facing: int, is_airborne: bool)
signal wrapped_seam(delta_x: float)

enum MoveState {
	GROUNDED,
	RISING,
	APEX,
	BONKED,
	FALLING,
}

const WORLD_WIDTH: float = 1024.0
const CAR_HEIGHT: float = 16.0
const ROAD_THICKNESS: float = 8.0
const HOLD_EXTEND_MIN_TIME: float = 0.085
const WHEELIE_DURATION: float = 0.42

@export var player_id: int = 0
@export var physics: PhysicsConfig = preload("res://src/data/configs/default_physics.tres")

@onready var sprite: AnimatedSprite2D = $CarSprite

var world_x: float = 128.0
var facing: int = 1
var vel_x: float = 92.0
var current_tier: int = 0
var state: MoveState = MoveState.GROUNDED

var _tier_y: Array[float] = [72.0, 120.0, 168.0, 216.0]
var _stage_query: Callable = Callable()
var _paint_cb: Callable = Callable()

var _is_turning: bool = false
var _wheelie_timer: float = 0.0
var _jump_start_y: float = 72.0
var _jump_target_h: float = 24.0
var _jump_hold_timer: float = 0.0
var _state_timer: float = 0.0
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _drop_ignore_tier: int = -1
var _invuln_timer: float = 0.0


func _ready() -> void:
	_load_sprite_frames()


func _load_sprite_frames() -> void:
	var sf := (
		AssetManager
		. build_strip_sprite_frames(
			{
				"drive": ["player/car_drive", 12.0, true],
				"wheelie": ["player/car_wheelie", 10.0, false],
				"turn": ["player/car_turn", 18.0, false],
				"jump": ["player/car_jump", 10.0, false],
				"bonk": ["player/car_bonk", 14.0, true],
			}
		)
	)
	sprite.sprite_frames = sf
	sprite.texture_filter = AssetManager.get_active_filter_mode()
	if sf.has_animation("drive"):
		sprite.play("drive")


func setup_for_stage(
	start_x: float,
	start_tier: int,
	tier_y_list: Array[float],
	has_road_cb: Callable,
	paint_cb: Callable
) -> void:
	_tier_y = tier_y_list.duplicate()
	_stage_query = has_road_cb
	_paint_cb = paint_cb

	world_x = fposmod(start_x, WORLD_WIDTH)
	current_tier = clampi(start_tier, 0, _tier_y.size() - 1)
	facing = 1
	vel_x = physics.cruise_speed
	state = MoveState.GROUNDED
	_is_turning = false
	_wheelie_timer = 0.0
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	_drop_ignore_tier = -1
	_invuln_timer = 0.0
	sprite.visible = true

	position = Vector2(world_x, _tier_y[current_tier])
	reset_physics_interpolation()
	set_parked_visual()
	_paint_under_car()


func set_parked_visual() -> void:
	if sprite.sprite_frames == null:
		return
	sprite.visible = true
	sprite.flip_h = (facing < 0)
	if sprite.sprite_frames.has_animation("drive"):
		sprite.animation = "drive"
		sprite.pause()
		sprite.frame = 0


func trigger_temp_hit(duration: float = 1.6) -> void:
	_invuln_timer = duration


func is_invulnerable() -> bool:
	return _invuln_timer > 0.0


func step_physics(delta: float, inp: InputState) -> void:
	if _invuln_timer > 0.0:
		_invuln_timer = maxf(0.0, _invuln_timer - delta)
		sprite.visible = true if _invuln_timer <= 0.0 else (int(_invuln_timer * 20.0) % 2 == 0)

	# 1. Horizontal steering, 180-degree turnaround, and boost
	if inp.turn_request != 0 and inp.turn_request != facing:
		facing = inp.turn_request
		_is_turning = true
		_wheelie_timer = 0.0

	var target_speed: float = (
		physics.boost_speed if inp.boost_dir == facing else physics.cruise_speed
	)
	var target_vx: float = float(facing) * target_speed
	vel_x = move_toward(vel_x, target_vx, physics.turn_accel * delta)

	if _is_turning and vel_x * float(facing) >= physics.cruise_speed - 1.0:
		_is_turning = false
		if state == MoveState.GROUNDED:
			_wheelie_timer = WHEELIE_DURATION

	if _wheelie_timer > 0.0:
		_wheelie_timer = maxf(0.0, _wheelie_timer - delta)

	var raw_x: float = world_x + vel_x * delta
	var wrap_delta: float = 0.0
	if raw_x >= WORLD_WIDTH:
		raw_x -= WORLD_WIDTH
		wrap_delta = -WORLD_WIDTH
	elif raw_x < 0.0:
		raw_x += WORLD_WIDTH
		wrap_delta = WORLD_WIDTH
	world_x = raw_x

	# 2. Jump input buffer
	if inp.jump_just_pressed:
		_jump_buffer_timer = physics.jump_buffer_time
	elif _jump_buffer_timer > 0.0:
		_jump_buffer_timer = maxf(0.0, _jump_buffer_timer - delta)

	# 3. Oil fire (works on ground and mid-air)
	if inp.fire_just_pressed:
		oil_fired.emit(
			world_x + float(facing) * 8.0, position.y - 10.0, facing, state != MoveState.GROUNDED
		)

	# 4. Vertical state machine
	var prev_y: float = position.y
	var next_y: float = prev_y

	match state:
		MoveState.GROUNDED:
			var over_road: bool = _has_road_under_car(world_x, current_tier)
			if over_road:
				_coyote_timer = physics.coyote_time
				_paint_under_car()
			else:
				_coyote_timer -= delta

			if _jump_buffer_timer > 0.0 and (over_road or _coyote_timer > 0.0):
				_start_jump()
				next_y = position.y - physics.jump_rise_speed * delta
			elif inp.fast_fall_held and current_tier < _tier_y.size() - 1:
				_wheelie_timer = 0.0
				_drop_ignore_tier = current_tier
				state = MoveState.FALLING
				next_y = prev_y + 2.0
			elif not over_road and _coyote_timer <= 0.0:
				_wheelie_timer = 0.0
				_drop_ignore_tier = -1
				state = MoveState.FALLING

		MoveState.RISING:
			_jump_hold_timer += delta
			if inp.jump_held and _jump_hold_timer >= HOLD_EXTEND_MIN_TIME and current_tier > 0:
				_jump_target_h = physics.tier_jump_height

			next_y = prev_y - physics.jump_rise_speed * delta

			var bonked_y: float = _check_overhead_bonk(prev_y, next_y)
			if bonked_y >= 0.0:
				next_y = bonked_y
				state = MoveState.BONKED
				_state_timer = physics.bonk_stun_time
				AudioManager.play_sfx("sfx/bonk")
			elif _jump_start_y - next_y >= _jump_target_h:
				next_y = _jump_start_y - _jump_target_h
				state = MoveState.APEX
				_state_timer = physics.apex_hang_time

		MoveState.APEX:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_drop_ignore_tier = -1
				state = MoveState.FALLING

		MoveState.BONKED:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_drop_ignore_tier = -1
				state = MoveState.FALLING

		MoveState.FALLING:
			var fspeed: float = (
				physics.fast_fall_speed if inp.fast_fall_held else physics.fall_speed
			)
			next_y = prev_y + fspeed * delta
			var landed_tier: int = _check_tier_landing(prev_y, next_y)
			if landed_tier >= 0:
				current_tier = landed_tier
				next_y = _tier_y[current_tier]
				state = MoveState.GROUNDED
				_drop_ignore_tier = -1
				_coyote_timer = physics.coyote_time
				_paint_under_car()
				if _jump_buffer_timer > 0.0:
					_start_jump()

	position = Vector2(world_x, next_y)
	if wrap_delta != 0.0:
		reset_physics_interpolation()
		wrapped_seam.emit(wrap_delta)

	_update_animation()


func _start_jump() -> void:
	_jump_buffer_timer = 0.0
	_coyote_timer = 0.0
	_wheelie_timer = 0.0
	_drop_ignore_tier = -1
	_jump_start_y = position.y
	_jump_target_h = physics.short_hop_height
	_jump_hold_timer = 0.0
	state = MoveState.RISING
	AudioManager.play_sfx("sfx/jump")


func _has_road_under_car(wx: float, tier: int) -> bool:
	if tier >= _tier_y.size() - 1:
		return true
	if not _stage_query.is_valid():
		return true
	return (
		bool(_stage_query.call(wx, tier)) or bool(_stage_query.call(wx + float(facing) * 5.0, tier))
	)


func _check_overhead_bonk(prev_y: float, next_y: float) -> float:
	if not _stage_query.is_valid():
		return -1.0
	var prev_roof: float = prev_y - CAR_HEIGHT
	var next_roof: float = next_y - CAR_HEIGHT
	for t in range(_tier_y.size() - 1):
		var road_bottom: float = _tier_y[t] + ROAD_THICKNESS
		if prev_roof >= road_bottom - 2.0 and next_roof <= road_bottom:
			if bool(_stage_query.call(world_x, t)):
				return road_bottom + CAR_HEIGHT
	return -1.0


func _check_tier_landing(prev_y: float, next_y: float) -> int:
	for t in range(_tier_y.size()):
		if t == _drop_ignore_tier:
			continue
		var ty: float = _tier_y[t]
		if prev_y <= ty + 2.0 and next_y >= ty:
			if _has_road_under_car(world_x, t):
				return t
	var bottom_idx: int = _tier_y.size() - 1
	if next_y >= _tier_y[bottom_idx]:
		return bottom_idx
	return -1


func _paint_under_car() -> void:
	if _paint_cb.is_valid():
		_paint_cb.call(world_x, current_tier, physics.paint_edge_forgiveness_px)


func _update_animation() -> void:
	if sprite.sprite_frames == null:
		return

	if _is_turning and sprite.sprite_frames.has_animation("turn"):
		sprite.flip_h = (facing > 0)
		sprite.animation = "turn"
		sprite.pause()
		var span: float = maxf(1.0, physics.cruise_speed)
		var progress: float = clampf((vel_x * float(facing) + span) / (2.0 * span), 0.0, 0.999)
		sprite.frame = int(progress * 6.0)
		return

	sprite.flip_h = (facing < 0)

	if (
		state == MoveState.GROUNDED
		and _wheelie_timer > 0.0
		and sprite.sprite_frames.has_animation("wheelie")
	):
		sprite.animation = "wheelie"
		sprite.pause()
		var elapsed: float = WHEELIE_DURATION - _wheelie_timer
		var ratio: float = clampf(elapsed / WHEELIE_DURATION, 0.0, 1.0)
		sprite.frame = 1 if (ratio >= 0.33 and ratio < 0.67) else 0
		return

	match state:
		MoveState.GROUNDED:
			if sprite.animation != "drive" or not sprite.is_playing():
				sprite.play("drive")
			sprite.speed_scale = 1.45 if absf(vel_x) > physics.cruise_speed + 10.0 else 1.0
		MoveState.RISING:
			sprite.animation = "jump"
			sprite.pause()
			sprite.frame = 0
		MoveState.APEX:
			sprite.animation = "jump"
			sprite.pause()
			sprite.frame = 1
		MoveState.BONKED:
			if sprite.animation != "bonk" or not sprite.is_playing():
				sprite.play("bonk")
			sprite.speed_scale = 1.0
		MoveState.FALLING:
			sprite.animation = "jump"
			sprite.pause()
			sprite.frame = 3
