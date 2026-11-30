class_name InputAdapter
extends Node

@export var enabled: bool = true


func consume_state() -> InputState:
	return InputState.new()


func reset_inputs() -> void:
	pass
