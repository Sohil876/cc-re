class_name PhysicsConfig
extends Resource

@export_group("Horizontal Movement")
@export var cruise_speed: float = 120.0
@export var boost_speed: float = 156.0
@export var turn_accel: float = 450.0
@export var turn_visual_threshold: float = 60.0

@export_group("Vertical & Jumping")
@export var short_hop_height: float = 22.0
@export var tier_jump_height: float = 50.0
@export var jump_rise_speed: float = 85.0
@export var short_hop_hang_time: float = 0.28
@export var tier_jump_hang_time: float = 0.28
@export var fall_speed: float = 80.0
@export var fast_fall_speed: float = 152.0
@export var bonk_stun_time: float = 0.24
