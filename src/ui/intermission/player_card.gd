class_name PlayerCard
extends CanvasLayer

signal finished

@onready var primary_text: BitmapText = $Center/Lines/PrimaryText
@onready var secondary_text: BitmapText = $Center/Lines/SecondaryText

var _duration: float = 1.5
var _elapsed: float = 0.0
var _allow_skip_after: float = 0.45
var _done: bool = false


func setup_player_ready(player_num: int = 1, duration_sec: float = 1.45) -> void:
	_duration = duration_sec
	_allow_skip_after = 0.45
	_elapsed = 0.0
	_done = false
	primary_text.text_color = NesUiStyle.BORDER_CYAN
	primary_text.text = "%d PLAYER" % player_num
	secondary_text.visible = false


func setup_game_over(player_num: int = 1, duration_sec: float = 3.0) -> void:
	_duration = duration_sec
	_allow_skip_after = 0.9
	_elapsed = 0.0
	_done = false
	primary_text.text_color = NesUiStyle.BORDER_CYAN
	primary_text.text = "PLAYER %d" % player_num
	secondary_text.text_color = NesUiStyle.BORDER_CYAN
	secondary_text.text = "GAME OVER"
	secondary_text.visible = true


func _process(delta: float) -> void:
	if _done:
		return
	_elapsed += delta
	if _elapsed >= _duration:
		_finish()


func _unhandled_input(event: InputEvent) -> void:
	if _done or _elapsed < _allow_skip_after:
		return
	if (
		(event is InputEventScreenTouch and event.pressed)
		or (
			event is InputEventMouseButton
			and event.pressed
			and event.button_index == MOUSE_BUTTON_LEFT
		)
		or (event is InputEventKey and event.pressed and not event.echo)
		or (event is InputEventJoypadButton and event.pressed)
	):
		_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	finished.emit()
