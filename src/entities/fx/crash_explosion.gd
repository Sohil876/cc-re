class_name CrashExplosion
extends Node2D

const WORLD_WIDTH: float = 1024.0
const DURATION: float = 1.4
const SCATTER_VELS: Array[Vector2] = [
	Vector2(-52.0, -58.0),
	Vector2(0.0, -72.0),
	Vector2(52.0, -58.0),
	Vector2(-68.0, -18.0),
	Vector2(68.0, -18.0),
	Vector2(0.0, -30.0),
]

var world_x: float = 0.0
var _base_y: float = 0.0
var _age: float = 0.0
var _puffs: Array[Sprite2D] = []


func setup(wx: float, start_y: float, cam_x: float) -> void:
	world_x = fposmod(wx, WORLD_WIDTH)
	_base_y = start_y
	_age = 0.0

	var tex := AssetManager.get_sprite_texture("objects/fx_explosion")
	var filter_mode := AssetManager.get_active_filter_mode()
	for i in range(SCATTER_VELS.size()):
		var sp := Sprite2D.new()
		sp.texture = tex
		sp.texture_filter = filter_mode
		add_child(sp)
		_puffs.append(sp)

	position = Vector2(_wrap_near(world_x, cam_x), _base_y)
	reset_physics_interpolation()


func step_explosion(delta: float, cam_x: float, cam_wrapped: bool) -> bool:
	_age += delta
	if _age >= DURATION:
		queue_free()
		return false

	var flicker_phase: int = int(_age * 30.0)
	for i in range(_puffs.size()):
		var v: Vector2 = SCATTER_VELS[i]
		var sp: Sprite2D = _puffs[i]
		sp.position = Vector2(v.x * _age, v.y * _age + 45.0 * _age * _age)
		sp.visible = ((flicker_phase + i) % 2 == 0)

	position = Vector2(_wrap_near(world_x, cam_x), _base_y)
	if cam_wrapped:
		reset_physics_interpolation()
	return true


static func _wrap_near(wx: float, cam_x: float) -> float:
	return cam_x + wrapf(wx - cam_x, -WORLD_WIDTH * 0.5, WORLD_WIDTH * 0.5)
