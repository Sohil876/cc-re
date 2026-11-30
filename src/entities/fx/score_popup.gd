class_name ScorePopup
extends Node2D

const WORLD_WIDTH: float = 1024.0
const FRAME_WIDTH: float = 16.0
const FRAME_HEIGHT: float = 8.0
const LIFETIME: float = 1.05
const RISE_SPEED: float = 10.0

@onready var sprite: Sprite2D = $Sprite

var world_x: float = 0.0
var _y_pos: float = 0.0
var _timer: float = LIFETIME


func setup(wx: float, start_y: float, frame_idx: int, cam_x: float) -> void:
	world_x = fposmod(wx, WORLD_WIDTH)
	_y_pos = start_y
	_timer = LIFETIME

	var tex := AssetManager.get_sprite_texture("ui/score_popups")
	if tex != null:
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(
			float(clampi(frame_idx, 0, 5)) * FRAME_WIDTH, 0.0, FRAME_WIDTH, FRAME_HEIGHT
		)
		sprite.texture = atlas
		sprite.texture_filter = AssetManager.get_active_filter_mode()

	position = Vector2(_wrap_near(world_x, cam_x), _y_pos)
	reset_physics_interpolation()


func step_popup(delta: float, cam_x: float, cam_wrapped: bool) -> bool:
	_timer -= delta
	if _timer <= 0.0:
		queue_free()
		return false

	_y_pos -= RISE_SPEED * delta
	position = Vector2(_wrap_near(world_x, cam_x), _y_pos)
	if cam_wrapped:
		reset_physics_interpolation()
	return true


static func _wrap_near(wx: float, cam_x: float) -> float:
	return cam_x + wrapf(wx - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
