class_name PixelVolumeBar
extends Control

signal value_changed(new_value: float)
signal interaction_ended

const SEGMENTS: int = 10
const STEP_SIZE: float = 0.05
const FILL_COLOR := Color(0.455, 0.894, 0.988, 1.0)
const EMPTY_COLOR := Color(0.14, 0.18, 0.26, 1.0)
const BORDER_COLOR := Color(0.455, 0.894, 0.988, 1.0)

var value: float = 0.85:
	set(v):
		value = clampf(v, 0.0, 1.0)
		queue_redraw()

var _dragging: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(78.0, 20.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var te: InputEventScreenTouch = event
		if te.pressed:
			_dragging = true
			_apply_local_x(te.position.x)
		elif _dragging:
			_dragging = false
			interaction_ended.emit()
		accept_event()
	elif event is InputEventScreenDrag:
		if _dragging:
			_apply_local_x((event as InputEventScreenDrag).position.x)
			accept_event()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_apply_local_x(mb.position.x)
			elif _dragging:
				_dragging = false
				interaction_ended.emit()
			accept_event()
	elif event is InputEventMouseMotion:
		if _dragging:
			_apply_local_x((event as InputEventMouseMotion).position.x)
			accept_event()


func _apply_local_x(lx: float) -> void:
	var pad: float = 4.0
	var inner_w: float = maxf(1.0, size.x - pad * 2.0)
	var ratio: float = clampf((lx - pad) / inner_w, 0.0, 1.0)
	var snapped_val: float = roundf(ratio / STEP_SIZE) * STEP_SIZE
	if absf(snapped_val - value) > 0.001:
		value = snapped_val
		value_changed.emit(value)


func _draw() -> void:
	var bar_h: float = 12.0
	var top_y: float = floorf((size.y - bar_h) * 0.5)
	var outer := Rect2(1.0, top_y, size.x - 2.0, bar_h)
	draw_rect(outer, Color(0.0, 0.0, 0.0, 1.0), true)
	draw_rect(outer, BORDER_COLOR, false, 1.0)

	var inner_x: float = 4.0
	var inner_w: float = maxf(1.0, size.x - 8.0)
	var gap: float = 2.0
	var seg_w: float = (inner_w - gap * float(SEGMENTS - 1)) / float(SEGMENTS)
	var lit_count: int = int(roundf(value * float(SEGMENTS)))

	for i in range(SEGMENTS):
		var sx: float = inner_x + float(i) * (seg_w + gap)
		var seg_rect := Rect2(floorf(sx), top_y + 3.0, maxf(1.0, floorf(seg_w)), bar_h - 6.0)
		draw_rect(seg_rect, FILL_COLOR if i < lit_count else EMPTY_COLOR, true)
