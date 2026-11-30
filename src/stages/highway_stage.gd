class_name HighwayStage
extends Node2D

signal stage_completed(stage_data: StageData)
signal next_stage_requested
signal exit_to_title_requested

const OIL_CAN_SCENE := preload("res://src/entities/projectiles/oil_can.tscn")
const WORLD_WIDTH_TILES: int = 128
const WORLD_WIDTH_PX: float = 1024.0
const TILE_SIZE: int = 8
const ROAD_COPIES: Array[int] = [-128, 0, 128]
const STARTING_OIL: int = 5
const MAX_ACTIVE_OIL: int = 2
const READY_STEPS: int = 30  # Counts 3-0 down to 0-0 (matching NES READY countdown)
const READY_STEP_TIME: float = 0.06  # 1.8s total countdown with ticks on 3-0, 2-0, 1-0
const CLEAR_POST_MUSIC_PAUSE: float = 0.35
const CLEAR_MAX_FALLBACK_SEC: float = 9.0

@export var stage_data: StageData = preload("res://src/data/stages/01_new_york.tres")

@onready var sky_rect: ColorRect = $SkyLayer/SkyRect
@onready var skyline_backdrop: Node2D = $SkylineBackdrop
@onready var skyline_left: Sprite2D = $SkylineBackdrop/TileLeft
@onready var skyline_center: Sprite2D = $SkylineBackdrop/TileCenter
@onready var skyline_right: Sprite2D = $SkylineBackdrop/TileRight
@onready var road_layer: TileMapLayer = $RoadLayer
@onready var player_car: PlayerCar = $Entities/PlayerCar
@onready var projectiles_root: Node2D = $Entities/Projectiles
@onready var camera: Camera2D = $Camera2D
@onready var input_adapter: InputAdapter = $InputAdapter
@onready var hud: GameplayHud = $GameplayHud

var _tier_y_px: Array[float] = [72.0, 120.0, 168.0, 216.0]
var _tier_rows: Array[int] = [9, 15, 21, 27]
var _road_grid: Array[PackedByteArray] = []  # 4 x 128: 0=gap, 1=unpainted, 2=painted
var _total_paintable: int = 0
var _painted_count: int = 0
var _oil_count: int = STARTING_OIL
var _lives: int = 3

var _ready_active: bool = false
var _ready_value: int = READY_STEPS
var _ready_accum: float = 0.0

var _stage_cleared: bool = false
var _clear_emitted: bool = false
var _clear_elapsed: float = 0.0
var _clear_post_timer: float = -1.0
var _camera_wrapped_this_tick: bool = false


func _ready() -> void:
	player_car.oil_fired.connect(_on_player_oil_fired)
	player_car.wrapped_seam.connect(_on_player_wrapped_seam)
	hud.next_stage_requested.connect(func() -> void: next_stage_requested.emit())
	hud.title_requested.connect(func() -> void: exit_to_title_requested.emit())

	load_stage(stage_data)


func load_stage(data: StageData) -> void:
	stage_data = data
	_stage_cleared = false
	_clear_emitted = false
	_clear_elapsed = 0.0
	_clear_post_timer = -1.0
	_oil_count = STARTING_OIL
	set_physics_process(true)
	input_adapter.reset_inputs()
	input_adapter.enabled = false

	for child in projectiles_root.get_children():
		child.queue_free()

	var stage_meta := AssetManager.load_stage_cache(stage_data.stage_slug)
	var filter_mode := AssetManager.get_active_filter_mode()

	if stage_meta.has("sky_color"):
		sky_rect.color = Color.html(String(stage_meta["sky_color"]))

	var bg_tex := AssetManager.get_stage_texture(stage_data.stage_slug, "bg_skyline")
	for sp in [skyline_left, skyline_center, skyline_right]:
		sp.texture = bg_tex
		sp.texture_filter = filter_mode

	_build_road_tileset(stage_data.stage_slug, filter_mode)
	_load_road_layout(stage_data.road_layout_index)

	var start_x: float = _find_safe_start_x(0)
	player_car.setup_for_stage(
		start_x, 0, _tier_y_px, Callable(self, "has_road_at"), Callable(self, "paint_road_at")
	)

	camera.position = Vector2(player_car.world_x, 120.0)
	camera.make_current()
	camera.reset_physics_interpolation()

	skyline_backdrop.position = Vector2(camera.position.x * 0.5, 48.0)
	skyline_backdrop.reset_physics_interpolation()

	hud.set_stage_name(stage_data.display_name)
	hud.set_paint_progress(_painted_count, _total_paintable)
	hud.set_oil_count(_oil_count)
	hud.set_lives(_lives)

	_begin_ready_countdown()


func _begin_ready_countdown() -> void:
	AudioManager.stop_bgm()
	_ready_active = true
	_ready_value = READY_STEPS
	_ready_accum = 0.0
	input_adapter.enabled = false
	input_adapter.reset_inputs()
	player_car.set_parked_visual()
	_update_ready_banner()
	AudioManager.play_sfx("sfx/ui_tick")


func _update_ready_banner() -> void:
	@warning_ignore("integer_division")
	var tens: int = _ready_value / 10
	var ones: int = _ready_value % 10
	hud.show_banner("READY  %d-%d" % [tens, ones])


func _finish_ready_countdown() -> void:
	_ready_active = false
	hud.show_banner("")
	input_adapter.reset_inputs()
	input_adapter.enabled = true
	AudioManager.play_sfx("sfx/stage_start")
	AudioManager.play_bgm(stage_data.bgm_key, true)


func _build_road_tileset(stage_slug: String, filter_mode: CanvasItem.TextureFilter) -> void:
	var road_tex := AssetManager.get_stage_texture(stage_slug, "road_tiles")
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE_SIZE, TILE_SIZE)
	if road_tex != null:
		var atlas := TileSetAtlasSource.new()
		atlas.texture = road_tex
		atlas.texture_region_size = Vector2i(TILE_SIZE, TILE_SIZE)
		atlas.create_tile(Vector2i(0, 0))  # Unpainted ($3D)
		atlas.create_tile(Vector2i(1, 0))  # Painted ($3E)
		ts.add_source(atlas, 0)
	road_layer.tile_set = ts
	road_layer.texture_filter = filter_mode


func _load_road_layout(layout_index: int) -> void:
	road_layer.clear()
	_road_grid.clear()
	_total_paintable = 0
	_painted_count = 0

	var layout := AssetManager.get_road_layout(layout_index)
	var raw_ys: Array = layout.get("tier_y_px", [72, 120, 168, 216])
	_tier_y_px.clear()
	_tier_rows.clear()
	for yv in raw_ys:
		var yi: int = int(yv)
		_tier_y_px.append(float(yi))
		_tier_rows.append(yi >> 3)

	var tier_strings: Array = layout.get("tiers", [])
	for t in range(4):
		var row_bytes := PackedByteArray()
		row_bytes.resize(WORLD_WIDTH_TILES)
		row_bytes.fill(0)
		var row_str: String = String(tier_strings[t]) if t < tier_strings.size() else ""
		var tile_row: int = _tier_rows[t]

		for col in range(WORLD_WIDTH_TILES):
			var is_road: bool = (col < row_str.length() and row_str[col] == "#") or (t == 3)
			if is_road:
				row_bytes[col] = 1
				_total_paintable += 1
				_set_road_cell_all_copies(col, tile_row, Vector2i(0, 0))
		_road_grid.append(row_bytes)


func _set_road_cell_all_copies(col: int, tile_row: int, atlas_coords: Vector2i) -> void:
	for copy_off in ROAD_COPIES:
		road_layer.set_cell(Vector2i(col + copy_off, tile_row), 0, atlas_coords)


func _find_safe_start_x(tier: int) -> float:
	if has_road_at(128.0, tier):
		return 128.0
	for col in range(WORLD_WIDTH_TILES):
		if _road_grid[tier][col] != 0:
			return float(col * TILE_SIZE + 4)
	return 128.0


func has_road_at(world_x: float, tier: int) -> bool:
	if tier < 0 or tier >= _road_grid.size():
		return false
	var col: int = int(floorf(fposmod(world_x, WORLD_WIDTH_PX) / float(TILE_SIZE))) & 127
	return _road_grid[tier][col] != 0


func paint_road_at(world_x: float, tier: int, forgiveness_px: float) -> void:
	if _stage_cleared or tier < 0 or tier >= _road_grid.size():
		return
	var wrapped_x: float = fposmod(world_x, WORLD_WIDTH_PX)
	var col: int = int(floorf(wrapped_x / float(TILE_SIZE))) & 127
	var local_x: float = wrapped_x - float(col * TILE_SIZE)

	_try_paint_col(tier, col)

	if local_x <= forgiveness_px:
		var left_col: int = (col - 1) & 127
		if _road_grid[tier][left_col] == 1 and _road_grid[tier][(left_col - 1) & 127] == 0:
			_try_paint_col(tier, left_col)
	elif float(TILE_SIZE) - local_x <= forgiveness_px:
		var right_col: int = (col + 1) & 127
		if _road_grid[tier][right_col] == 1 and _road_grid[tier][(right_col + 1) & 127] == 0:
			_try_paint_col(tier, right_col)


func _try_paint_col(tier: int, col: int) -> void:
	if _road_grid[tier][col] != 1:
		return
	_road_grid[tier][col] = 2
	_set_road_cell_all_copies(col, _tier_rows[tier], Vector2i(1, 0))
	_painted_count += 1
	hud.set_paint_progress(_painted_count, _total_paintable)
	if _painted_count >= _total_paintable:
		_trigger_stage_clear()


func _trigger_stage_clear() -> void:
	_stage_cleared = true
	_clear_emitted = false
	_clear_elapsed = 0.0
	_clear_post_timer = -1.0
	input_adapter.enabled = false
	input_adapter.reset_inputs()
	player_car.set_parked_visual()
	hud.show_banner("STAGE CLEAR!")
	AudioManager.play_bgm("bgm/stage_clear", true)


func _physics_process(delta: float) -> void:
	if _ready_active:
		_ready_accum += delta
		while _ready_accum >= READY_STEP_TIME and _ready_active:
			_ready_accum -= READY_STEP_TIME
			_ready_value -= 1
			if _ready_value < 0:
				_finish_ready_countdown()
				return
			_update_ready_banner()
			if _ready_value > 0 and (_ready_value % 10) == 0:
				AudioManager.play_sfx("sfx/ui_tick")
		return

	if _stage_cleared:
		if not _clear_emitted:
			_clear_elapsed += delta
			if _clear_post_timer < 0.0:
				if not AudioManager.is_bgm_playing() or _clear_elapsed >= CLEAR_MAX_FALLBACK_SEC:
					_clear_post_timer = CLEAR_POST_MUSIC_PAUSE
			else:
				_clear_post_timer -= delta
				if _clear_post_timer <= 0.0:
					_clear_emitted = true
					set_physics_process(false)
					stage_completed.emit(stage_data)
		return

	_camera_wrapped_this_tick = false
	var inp := input_adapter.consume_state()
	player_car.step_physics(delta, inp)

	camera.position = Vector2(player_car.world_x, 120.0)
	skyline_backdrop.position = Vector2(camera.position.x * 0.5, 48.0)
	if _camera_wrapped_this_tick:
		camera.reset_physics_interpolation()
		skyline_backdrop.reset_physics_interpolation()

	var half_view_w: float = get_viewport_rect().size.x * 0.5
	var floor_y: float = _tier_y_px[_tier_y_px.size() - 1]
	for child in projectiles_root.get_children():
		if child is OilCan:
			child.step_projectile(
				delta, camera.position.x, _camera_wrapped_this_tick, half_view_w, floor_y
			)


func _on_player_wrapped_seam(_delta_x: float) -> void:
	_camera_wrapped_this_tick = true


func _on_player_oil_fired(wx: float, fire_y: float, facing: int, is_airborne: bool) -> void:
	if _oil_count <= 0 or projectiles_root.get_child_count() >= MAX_ACTIVE_OIL:
		return
	_oil_count -= 1
	hud.set_oil_count(_oil_count)
	AudioManager.play_sfx("sfx/oil_throw")

	var oil: OilCan = OIL_CAN_SCENE.instantiate()
	projectiles_root.add_child(oil)
	oil.launch(wx, fire_y, facing, is_airborne, camera.position.x)
