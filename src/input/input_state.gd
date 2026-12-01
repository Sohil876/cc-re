class_name InputState
extends RefCounted

var turn_request: int = 0  # -1 = face left, +1 = face right, 0 = keep current
var boost_dir: int = 0  # -1 or +1 while held in travel direction, 0 = cruise
var jump_just_pressed: bool = false
var jump_held: bool = false
var force_tier_jump: bool = false  # Keyboard Up/W explicitly requests full tier jump
var fast_fall_held: bool = false
var fire_just_pressed: bool = false


func clear_pulses() -> void:
	turn_request = 0
	jump_just_pressed = false
	force_tier_jump = false
	fire_just_pressed = false


func reset_all() -> void:
	turn_request = 0
	boost_dir = 0
	jump_just_pressed = false
	jump_held = false
	force_tier_jump = false
	fast_fall_held = false
	fire_just_pressed = false
