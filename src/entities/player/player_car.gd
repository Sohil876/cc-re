class_name PlayerCar
extends Node2D

# air_mode: 0 = horizontal (grounded/apex), 1 = diagonal down-forward (jump rise/fall), 2 = straight drop (ledge fall)
signal oil_fired(world_x: float, fire_y: float, facing: int, air_mode: int, player_vx: float)
signal turnaround_fire_pressed(world_x: float, fire_y: float)
signal wrapped_seam(delta_x: float)

enum MoveState {
	GROUNDED,
	RISING,
	APEX,
	BONKED,
	FALLING,
}

const WORLD_WIDTH: float = HighwayMath.WORLD_WIDTH
const CAR_HEIGHT: float = 16.0
const ROAD_THICKNESS: float = 8.0
const HOLD_EXTEND_MIN_TIME: float = 0.165

# Post-turn recovery & wheelie schedule (40 frames = 0.667s)
const WHEELIE_START_TIME: float = 0.267
const WHEELIE_MID_START: float = 0.400
const WHEELIE_MID_END: float = 0.533
const POST_TURN_LOCK_TIME: float = 0.667

@export var player_id: int = 0
@export var physics: PhysicsConfig = preload("res://src/data/configs/default_physics.tres")

@onready var sprite: AnimatedSprite2D = $CarSprite

var world_x: float = 128.0
var facing: int = 1
var vel_x: float = 120.0
var current_tier: int = 0
var state: MoveState = MoveState.GROUNDED

var _tier_y: Array[float] = [72.0, 120.0, 168.0, 216.0]
var _stage_query: Callable = Callable()
var _paint_cb: Callable = Callable()

var _is_turning: bool = false
var _post_turn_timer: float = POST_TURN_LOCK_TIME
var _jump_start_y: float = 72.0
var _jump_target_h: float = 22.0
var _jump_is_tier: bool = false
var _jumped_airborne: bool = false
var _jump_hold_timer: float = 0.0
var _state_timer: float = 0.0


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
	_post_turn_timer = POST_TURN_LOCK_TIME
	_jumped_airborne = false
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


func set_crashed_hidden(is_hidden: bool) -> void:
	sprite.visible = not is_hidden


func is_airborne() -> bool:
	return state != MoveState.GROUNDED


func is_driving_full_speed() -> bool:
	return (
		state == MoveState.GROUNDED
		and not _is_turning
		and absf(vel_x) >= physics.cruise_speed - 2.0
	)


func get_current_frame_snapshot() -> Dictionary:
	var frame_tex: Texture2D = null
	if sprite.sprite_frames != null and sprite.sprite_frames.has_animation(sprite.animation):
		frame_tex = sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame)
	return {
		"texture": frame_tex,
		"flip_h": sprite.flip_h,
	}


func step_physics(delta: float, inp: InputState) -> void:
	# 1. Horizontal steering (locked during jump rise/apex/bonk), 180-degree turnaround, and boost
	var can_turn: bool = state == MoveState.GROUNDED or state == MoveState.FALLING
	if can_turn and inp.turn_request != 0 and inp.turn_request != facing:
		facing = inp.turn_request
		_is_turning = true
		_post_turn_timer = 0.0

	var target_speed: float = (
		physics.boost_speed if inp.boost_dir == facing else physics.cruise_speed
	)
	var target_vx: float = float(facing) * target_speed
	vel_x = move_toward(vel_x, target_vx, physics.turn_accel * delta)

	if _is_turning:
		_post_turn_timer = 0.0
		if vel_x * float(facing) >= physics.cruise_speed - 1.0:
			_is_turning = false

	var raw_x: float = world_x + vel_x * delta
	var wrap_delta: float = 0.0
	if raw_x >= WORLD_WIDTH:
		raw_x -= WORLD_WIDTH
		wrap_delta = -WORLD_WIDTH
	elif raw_x < 0.0:
		raw_x += WORLD_WIDTH
		wrap_delta = WORLD_WIDTH
	world_x = raw_x

	# 2. Oil fire (mid-spin turnaround fires dual shot + secret triggers, otherwise 3-mode shot)
	if inp.fire_just_pressed:
		if _is_turning and absf(vel_x) < 48.0:
			turnaround_fire_pressed.emit(world_x, position.y - 8.0)
		else:
			var air_mode: int = 0
			if state == MoveState.GROUNDED or state == MoveState.APEX:
				air_mode = 0
			elif state == MoveState.FALLING and not _jumped_airborne:
				air_mode = 2
			else:
				air_mode = 1
			var spawn_x: float = world_x if air_mode == 2 else (world_x + float(facing) * 8.0)
			oil_fired.emit(spawn_x, position.y - 8.0, facing, air_mode, vel_x)

	# 3. Vertical state machine
	var prev_y: float = position.y
	var next_y: float = prev_y

	match state:
		MoveState.GROUNDED:
			var over_road: bool = _has_road_under_car(world_x, current_tier)
			if over_road:
				_paint_under_car()
				if not _is_turning:
					if _post_turn_timer < POST_TURN_LOCK_TIME:
						_post_turn_timer = minf(POST_TURN_LOCK_TIME, _post_turn_timer + delta)
					elif inp.jump_just_pressed:
						_start_jump(inp.force_tier_jump)
						next_y = maxf(
							position.y - physics.jump_rise_speed * delta,
							_jump_start_y - _jump_target_h
						)
			else:
				_jumped_airborne = false
				state = MoveState.FALLING

		MoveState.RISING:
			_jump_hold_timer += delta
			if (
				not _jump_is_tier
				and current_tier > 0
				and inp.jump_held
				and _jump_hold_timer >= HOLD_EXTEND_MIN_TIME
			):
				_jump_is_tier = true
				_jump_target_h = physics.tier_jump_height

			next_y = maxf(prev_y - physics.jump_rise_speed * delta, _jump_start_y - _jump_target_h)

			var bonked_y: float = _check_overhead_bonk(prev_y, next_y)
			if bonked_y >= 0.0:
				next_y = bonked_y
				state = MoveState.BONKED
				_state_timer = physics.bonk_stun_time
				AudioManager.play_sfx("sfx/bonk")
			elif _jump_start_y - next_y >= _jump_target_h - 0.01:
				next_y = _jump_start_y - _jump_target_h
				state = MoveState.APEX
				_state_timer = (
					physics.tier_jump_hang_time if _jump_is_tier else physics.short_hop_hang_time
				)

		MoveState.APEX:
			if inp.fast_fall_held:
				_state_timer = 0.0
			else:
				_state_timer -= delta
			if _state_timer <= 0.0:
				state = MoveState.FALLING

		MoveState.BONKED:
			_state_timer -= delta
			if _state_timer <= 0.0:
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
				_jumped_airborne = false
				_paint_under_car()

	position = Vector2(world_x, next_y)
	if wrap_delta != 0.0:
		reset_physics_interpolation()
		wrapped_seam.emit(wrap_delta)

	_update_animation()


func _start_jump(explicit_tier: bool) -> void:
	_jump_start_y = position.y
	_jump_hold_timer = 0.0
	_jumped_airborne = true
	_jump_is_tier = (current_tier > 0 and explicit_tier)
	_jump_target_h = physics.tier_jump_height if _jump_is_tier else physics.short_hop_height
	state = MoveState.RISING
	AudioManager.play_sfx("sfx/jump")


func _has_road_under_car(wx: float, tier: int) -> bool:
	if tier >= _tier_y.size() - 1:
		return true
	if not _stage_query.is_valid():
		return true
	return (
		bool(_stage_query.call(wx, tier))
		or bool(_stage_query.call(wx + 6.0, tier))
		or bool(_stage_query.call(wx - 6.0, tier))
	)


func _check_overhead_bonk(prev_y: float, next_y: float) -> float:
	if not _stage_query.is_valid():
		return -1.0
	var prev_roof: float = prev_y - CAR_HEIGHT
	var next_roof: float = next_y - CAR_HEIGHT
	for t in range(_tier_y.size() - 1):
		var ty: float = _tier_y[t]
		var road_bottom: float = ty + ROAD_THICKNESS
		if next_roof < road_bottom and next_y > ty + 1.0:
			if _has_road_under_car(world_x, t):
				if prev_roof >= road_bottom - 0.5:
					return road_bottom + CAR_HEIGHT
				return prev_y
	return -1.0


func _check_tier_landing(prev_y: float, next_y: float) -> int:
	for t in range(_tier_y.size()):
		var ty: float = _tier_y[t]
		if prev_y <= ty + 3.0 and next_y >= ty:
			if _has_road_under_car(world_x, t):
				return t
	var bottom_idx: int = _tier_y.size() - 1
	if next_y >= _tier_y[bottom_idx]:
		return bottom_idx
	return -1


func _paint_under_car() -> void:
	if _paint_cb.is_valid():
		_paint_cb.call(world_x, current_tier)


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
		and _post_turn_timer >= WHEELIE_START_TIME
		and _post_turn_timer < POST_TURN_LOCK_TIME
		and sprite.sprite_frames.has_animation("wheelie")
	):
		sprite.animation = "wheelie"
		sprite.pause()
		sprite.frame = (
			1
			if (_post_turn_timer >= WHEELIE_MID_START and _post_turn_timer < WHEELIE_MID_END)
			else 0
		)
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
