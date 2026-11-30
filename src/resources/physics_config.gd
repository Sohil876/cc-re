class_name PhysicsConfig
extends Resource

@export_group("Horizontal Movement")
@export var cruise_speed: float = 92.0
@export var boost_speed: float = 148.0
@export var turn_accel: float = 420.0
@export var turn_visual_threshold: float = 60.0

@export_group("Vertical & Jumping")
@export var short_hop_height: float = 24.0
@export var tier_jump_height: float = 52.0
@export var jump_rise_speed: float = 96.0
@export var apex_hang_time: float = 0.08
@export var fall_speed: float = 96.0
@export var fast_fall_speed: float = 168.0
@export var bonk_stun_time: float = 0.22
@export var coyote_time: float = 0.06
@export var jump_buffer_time: float = 0.08

@export_group("Road Painting")
@export var paint_edge_forgiveness_px: float = 3.0
