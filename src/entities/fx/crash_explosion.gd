class_name CrashExplosion
extends Node2D

signal hearts_phase_started

const WORLD_WIDTH: float = 1024.0
const PHASE1_END: float = 1.067  # 64 frames: 6 car pieces burst radially outward
const PHASE2_END: float = 2.100  # +62 frames: 6 hearts arc outward / drop
const TOTAL_DURATION: float = 4.800  # 288 frames total (matches sub_952F $90)

# Initial centers of the 3x2 grid of 8x8 car tiles relative to car bottom-center (world_x, crash_y)
const PIECE_STARTS: Array[Vector2] = [
	Vector2(-8.0, -12.0),  # Top-Left
	Vector2(0.0, -12.0),  # Top-Center
	Vector2(8.0, -12.0),  # Top-Right
	Vector2(-8.0, -4.0),  # Bottom-Left
	Vector2(0.0, -4.0),  # Bottom-Center
	Vector2(8.0, -4.0),  # Bottom-Right
]

# Exact per-second velocities from dat_958E (1 px/frame at 60 Hz = 60 px/s)
const PHASE1_VELS: Array[Vector2] = [
	Vector2(-60.0, -60.0),
	Vector2(0.0, -60.0),
	Vector2(60.0, -60.0),
	Vector2(-60.0, 0.0),
	Vector2(0.0, 0.0),
	Vector2(60.0, 0.0),
]
const PHASE2_VELS: Array[Vector2] = [
	Vector2(-60.0, 0.0),
	Vector2(0.0, 0.0),
	Vector2(60.0, 0.0),
	Vector2(0.0, 60.0),
	Vector2(0.0, 0.0),
	Vector2(0.0, 60.0),
]
const PHASE3_VELS: Array[Vector2] = [
	Vector2(60.0, 60.0),
	Vector2(0.0, 60.0),
	Vector2(-60.0, 60.0),
	Vector2(60.0, 60.0),
	Vector2(0.0, 0.0),
	Vector2(-60.0, 60.0),
]

var world_x: float = 0.0
var _base_y: float = 0.0
var _age: float = 0.0
var _hearts_active: bool = false
var _heart_tex: Texture2D
var _pieces: Array[Sprite2D] = []
var _offsets: Array[Vector2] = []


func setup(
	wx: float, car_bottom_y: float, cam_x: float, car_frame_tex: Texture2D, car_flip_h: bool
) -> void:
	world_x = fposmod(wx, WORLD_WIDTH)
	_base_y = car_bottom_y
	_age = 0.0
	_hearts_active = false
	_heart_tex = AssetManager.get_sprite_texture("objects/fx_explosion")

	var filter_mode := AssetManager.get_active_filter_mode()
	var base_tex: Texture2D = null
	var base_region := Rect2(0.0, 0.0, 24.0, 16.0)
	if car_frame_tex is AtlasTexture:
		var at: AtlasTexture = car_frame_tex
		base_tex = at.atlas
		base_region = at.region
	elif car_frame_tex != null:
		base_tex = car_frame_tex
		base_region = Rect2(
			0.0, 0.0, float(car_frame_tex.get_width()), float(car_frame_tex.get_height())
		)

	for i in range(6):
		var sp := Sprite2D.new()
		sp.texture_filter = filter_mode
		if base_tex != null:
			var r: int = 0 if i < 3 else 1
			var c: int = i % 3
			var src_c: int = (2 - c) if car_flip_h else c
			var piece_atlas := AtlasTexture.new()
			piece_atlas.atlas = base_tex
			piece_atlas.region = Rect2(
				base_region.position.x + float(src_c * 8),
				base_region.position.y + float(r * 8),
				8.0,
				8.0
			)
			sp.texture = piece_atlas
			sp.flip_h = car_flip_h
		else:
			sp.texture = _heart_tex
		sp.position = PIECE_STARTS[i]
		add_child(sp)
		_pieces.append(sp)
		_offsets.append(PIECE_STARTS[i])

	position = Vector2(_wrap_near(world_x, cam_x), _base_y)
	reset_physics_interpolation()


func step_explosion(delta: float, cam_x: float, cam_wrapped: bool) -> bool:
	_age += delta
	if _age >= TOTAL_DURATION:
		queue_free()
		return false

	if not _hearts_active and _age >= PHASE1_END:
		_hearts_active = true
		for sp in _pieces:
			sp.texture = _heart_tex
			sp.flip_h = false
		hearts_phase_started.emit()

	var vels: Array[Vector2]
	if _age < PHASE1_END:
		vels = PHASE1_VELS
	elif _age < PHASE2_END:
		vels = PHASE2_VELS
	else:
		vels = PHASE3_VELS

	for i in range(_pieces.size()):
		_offsets[i] += vels[i] * delta
		_pieces[i].position = _offsets[i]

	position = Vector2(_wrap_near(world_x, cam_x), _base_y)
	if cam_wrapped:
		reset_physics_interpolation()
	return true


static func _wrap_near(wx: float, cam_x: float) -> float:
	return cam_x + wrapf(wx - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
