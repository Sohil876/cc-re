class_name SwipeTouchController
extends InputAdapter

enum TouchRole {
	UNDECIDED,
	SWIPE_LEFT,
	SWIPE_RIGHT,
	SWIPE_UP,
	SWIPE_DOWN,
}

@export var config: ControlConfig = preload("res://src/data/configs/default_controls.tres")

var ignore_point_cb: Callable = Callable()

var _state := InputState.new()
var _touches: Dictionary = {}
var _pending_turn: int = 0
var _pending_jump: bool = false
var _pending_fire: bool = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		reset_inputs()


func reset_inputs() -> void:
	_touches.clear()
	_pending_turn = 0
	_pending_jump = false
	_pending_fire = false
	_state.reset_all()


func _dp_to_vp(dp: float) -> float:
	var win_size := Vector2(DisplayServer.window_get_size())
	var vp_size := get_viewport().get_visible_rect().size
	if win_size.y <= 0.0 or vp_size.y <= 0.0:
		return dp * 0.5
	var dpi: int = DisplayServer.screen_get_dpi()
	if dpi <= 0:
		dpi = config.fallback_dpi
	var phys_px: float = dp * (float(dpi) / 160.0)
	var vp_units: float = phys_px * (vp_size.y / win_size.y)
	return clampf(vp_units, 6.0, 42.0)


func _is_in_edge_guard(pos: Vector2) -> bool:
	var vp_rect := get_viewport().get_visible_rect()
	var margin: float = _dp_to_vp(config.edge_guard_dp)
	if pos.x < margin or pos.x > vp_rect.size.x - margin:
		return true
	if pos.y > vp_rect.size.y - margin:
		return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return

	if event is InputEventScreenTouch:
		var te: InputEventScreenTouch = event
		if te.canceled:
			_touches.erase(te.index)
			return

		if te.pressed:
			if _touches.size() >= config.max_simultaneous_touches:
				return
			if _is_in_edge_guard(te.position):
				return
			if ignore_point_cb.is_valid() and bool(ignore_point_cb.call(te.position)):
				return
			_touches[te.index] = {
				"start_pos": te.position,
				"anchor_pos": te.position,
				"start_time_ms": Time.get_ticks_msec(),
				"role": TouchRole.UNDECIDED,
			}
		else:
			if not _touches.has(te.index):
				return
			var info: Dictionary = _touches[te.index]
			_touches.erase(te.index)
			if int(info["role"]) == TouchRole.UNDECIDED:
				var elapsed_sec: float = (
					float(Time.get_ticks_msec() - int(info["start_time_ms"])) / 1000.0
				)
				var dist: float = te.position.distance_to(Vector2(info["start_pos"]))
				if (
					elapsed_sec <= config.tap_max_duration_sec
					and dist < _dp_to_vp(config.swipe_deadzone_dp)
				):
					_pending_fire = true

	elif event is InputEventScreenDrag:
		var de: InputEventScreenDrag = event
		if not _touches.has(de.index):
			return
		_process_drag(de.index, de.position)


func _process_drag(finger_idx: int, pos: Vector2) -> void:
	var info: Dictionary = _touches[finger_idx]
	var role: int = int(info["role"])
	var anchor: Vector2 = info["anchor_pos"]
	var delta: Vector2 = pos - anchor
	var abs_x: float = absf(delta.x)
	var abs_y: float = absf(delta.y)
	var ratio: float = config.axis_lock_ratio

	if role == TouchRole.UNDECIDED:
		var deadzone: float = _dp_to_vp(config.swipe_deadzone_dp)
		if delta.length() < deadzone:
			return
		if abs_y >= abs_x * ratio:
			if delta.y < 0.0:
				info["role"] = TouchRole.SWIPE_UP
				info["anchor_pos"] = pos
				_pending_jump = true
			else:
				info["role"] = TouchRole.SWIPE_DOWN
				info["anchor_pos"] = pos
		elif abs_x >= abs_y * ratio:
			if delta.x < 0.0:
				info["role"] = TouchRole.SWIPE_LEFT
				info["anchor_pos"] = pos
				_pending_turn = -1
			else:
				info["role"] = TouchRole.SWIPE_RIGHT
				info["anchor_pos"] = pos
				_pending_turn = 1
		return

	var retrigger: float = _dp_to_vp(config.retrigger_deadzone_dp)
	if role == TouchRole.SWIPE_LEFT or role == TouchRole.SWIPE_RIGHT:
		if delta.y < -retrigger and abs_y >= abs_x * ratio:
			info["role"] = TouchRole.SWIPE_UP
			info["anchor_pos"] = pos
			_pending_jump = true
		elif role == TouchRole.SWIPE_LEFT and delta.x > retrigger and abs_x >= abs_y * ratio:
			info["role"] = TouchRole.SWIPE_RIGHT
			info["anchor_pos"] = pos
			_pending_turn = 1
		elif role == TouchRole.SWIPE_RIGHT and delta.x < -retrigger and abs_x >= abs_y * ratio:
			info["role"] = TouchRole.SWIPE_LEFT
			info["anchor_pos"] = pos
			_pending_turn = -1
		elif (
			(role == TouchRole.SWIPE_LEFT and delta.x < 0.0)
			or (role == TouchRole.SWIPE_RIGHT and delta.x > 0.0)
		):
			info["anchor_pos"] = pos
	elif role == TouchRole.SWIPE_UP:
		if delta.y > retrigger and abs_y >= abs_x * ratio:
			info["role"] = TouchRole.SWIPE_DOWN
			info["anchor_pos"] = pos
		elif abs_x > retrigger and abs_x >= abs_y * ratio:
			_pending_turn = -1 if delta.x < 0.0 else 1
			info["anchor_pos"] = pos


func consume_state() -> InputState:
	_state.reset_all()
	if not enabled:
		reset_inputs()
		return _state

	_state.turn_request = _pending_turn
	_state.jump_just_pressed = _pending_jump
	_state.fire_just_pressed = _pending_fire
	_pending_turn = 0
	_pending_jump = false
	_pending_fire = false

	for info in _touches.values():
		match int(info["role"]):
			TouchRole.SWIPE_LEFT:
				_state.boost_dir = -1
			TouchRole.SWIPE_RIGHT:
				_state.boost_dir = 1
			TouchRole.SWIPE_UP:
				_state.jump_held = true
			TouchRole.SWIPE_DOWN:
				_state.fast_fall_held = true

	var act_left: bool = Input.is_action_pressed("move_left")
	var act_right: bool = Input.is_action_pressed("move_right")
	var act_tier: bool = Input.is_action_pressed("tier_jump")
	var act_tier_just: bool = Input.is_action_just_pressed("tier_jump")
	var act_jump: bool = act_tier or Input.is_action_pressed("jump")

	if Input.is_action_just_pressed("move_left"):
		_state.turn_request = -1
	elif Input.is_action_just_pressed("move_right"):
		_state.turn_request = 1

	if act_left and not act_right:
		_state.boost_dir = -1
	elif act_right and not act_left:
		_state.boost_dir = 1

	if act_jump:
		_state.jump_held = true
	if act_tier or act_tier_just:
		_state.force_tier_jump = true
	if act_tier_just or Input.is_action_just_pressed("jump"):
		_state.jump_just_pressed = true
	if Input.is_action_pressed("fast_fall"):
		_state.fast_fall_held = true
	if Input.is_action_just_pressed("fire"):
		_state.fire_just_pressed = true

	return _state
