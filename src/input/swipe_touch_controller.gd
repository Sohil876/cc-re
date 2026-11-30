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

var _touches: Dictionary = {}  # finger_index (int) -> Dictionary
var _pending_turn: int = 0
var _pending_jump: bool = false
var _pending_fire: bool = false

# Keyboard edge-detection state (for Bluetooth keyboard / desktop testing)
var _prev_kb_jump: bool = false
var _prev_kb_fire: bool = false
var _prev_kb_left: bool = false
var _prev_kb_right: bool = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		reset_inputs()


func reset_inputs() -> void:
	_touches.clear()
	_pending_turn = 0
	_pending_jump = false
	_pending_fire = false
	_prev_kb_jump = false
	_prev_kb_fire = false
	_prev_kb_left = false
	_prev_kb_right = false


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
			# Option B (Anywhere-Tap): quick release that never committed to a swipe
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

	# Allow fluid re-steering or flicking up into a jump without lifting thumb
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
			# Track furthest point in boost direction so reversing feels immediate
			info["anchor_pos"] = pos
	elif role == TouchRole.SWIPE_UP:
		if delta.y > retrigger and abs_y >= abs_x * ratio:
			info["role"] = TouchRole.SWIPE_DOWN
			info["anchor_pos"] = pos
		elif abs_x > retrigger and abs_x >= abs_y * ratio:
			# Mid-air turnaround via horizontal flick while holding jump
			_pending_turn = -1 if delta.x < 0.0 else 1
			info["anchor_pos"] = pos


func consume_state() -> InputState:
	var st := InputState.new()
	if not enabled:
		reset_inputs()
		return st

	st.turn_request = _pending_turn
	st.jump_just_pressed = _pending_jump
	st.fire_just_pressed = _pending_fire
	_pending_turn = 0
	_pending_jump = false
	_pending_fire = false

	for info in _touches.values():
		match int(info["role"]):
			TouchRole.SWIPE_LEFT:
				st.boost_dir = -1
			TouchRole.SWIPE_RIGHT:
				st.boost_dir = 1
			TouchRole.SWIPE_UP:
				st.jump_held = true
			TouchRole.SWIPE_DOWN:
				st.fast_fall_held = true

	# Seamless keyboard fallback (Bluetooth keyboard / desktop preview)
	var kb_left: bool = Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A)
	var kb_right: bool = Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D)
	var kb_up: bool = (
		Input.is_key_pressed(KEY_UP)
		or Input.is_key_pressed(KEY_W)
		or Input.is_key_pressed(KEY_SPACE)
	)
	var kb_down: bool = Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S)
	var kb_fire: bool = (
		Input.is_key_pressed(KEY_Z) or Input.is_key_pressed(KEY_X) or Input.is_key_pressed(KEY_CTRL)
	)

	if kb_left and not _prev_kb_left:
		st.turn_request = -1
	elif kb_right and not _prev_kb_right:
		st.turn_request = 1
	if kb_left and not kb_right:
		st.boost_dir = -1
	elif kb_right and not kb_left:
		st.boost_dir = 1

	if kb_up:
		st.jump_held = true
		if not _prev_kb_jump:
			st.jump_just_pressed = true
	if kb_down:
		st.fast_fall_held = true
	if kb_fire and not _prev_kb_fire:
		st.fire_just_pressed = true

	_prev_kb_left = kb_left
	_prev_kb_right = kb_right
	_prev_kb_jump = kb_up
	_prev_kb_fire = kb_fire

	return st
