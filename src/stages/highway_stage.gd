class_name HighwayStage
extends Node2D

signal stage_completed(stage_data: StageData)
signal next_stage_requested
signal exit_to_title_requested

const OIL_CAN_SCENE := preload("res://src/entities/projectiles/oil_can.tscn")
const POLICE_CAR_SCENE := preload("res://src/entities/police/police_car.tscn")
const OIL_PICKUP_SCENE := preload("res://src/entities/pickups/oil_pickup.tscn")
const SCORE_POPUP_SCENE := preload("res://src/entities/fx/score_popup.tscn")

const WORLD_WIDTH_TILES: int = 128
const WORLD_WIDTH_PX: float = 1024.0
const TILE_SIZE: int = 8
const ROAD_COPIES: Array[int] = [-128, 0, 128]
const MAX_ACTIVE_OIL: int = 2
const MAX_ACTIVE_PICKUPS: int = 2
const READY_STEPS: int = 30
const READY_STEP_TIME: float = 0.06
const CLEAR_POST_MUSIC_PAUSE: float = 0.35
const CLEAR_MAX_FALLBACK_SEC: float = 9.0

const RAM_SCORES: Array[int] = [1000, 2000, 3000, 4000]
const CHAIN_KNOCK_SCORE: int = 5000
const FRANKFURT_SECRET_SCORE: int = 9900
const OIL_STUN_SCORE: int = 400
const OIL_PICKUP_SCORE: int = 100
const ROAD_SCORE_STEP: int = 16

@export var stage_data: StageData = preload("res://src/data/stages/01_new_york.tres")

@onready var sky_rect: ColorRect = $SkyLayer/SkyRect
@onready var skyline_backdrop: Node2D = $SkylineBackdrop
@onready var skyline_left: Sprite2D = $SkylineBackdrop/TileLeft
@onready var skyline_center: Sprite2D = $SkylineBackdrop/TileCenter
@onready var skyline_right: Sprite2D = $SkylineBackdrop/TileRight
@onready var road_layer: TileMapLayer = $RoadLayer
@onready var pickups_root: Node2D = $Entities/Pickups
@onready var police_root: Node2D = $Entities/PoliceCars
@onready var player_car: PlayerCar = $Entities/PlayerCar
@onready var projectiles_root: Node2D = $Entities/Projectiles
@onready var effects_root: Node2D = $Entities/Effects
@onready var camera: Camera2D = $Camera2D
@onready var input_adapter: InputAdapter = $InputAdapter
@onready var hud: GameplayHud = $GameplayHud

var _tier_y_px: Array[float] = [72.0, 120.0, 168.0, 216.0]
var _tier_rows: Array[int] = [9, 15, 21, 27]
var _road_grid: Array[PackedByteArray] = []
var _total_paintable: int = 0
var _painted_count: int = 0
var _paint_score_accum: int = 0

var _ready_active: bool = false
var _ready_value: int = READY_STEPS
var _ready_accum: float = 0.0

var _stage_cleared: bool = false
var _clear_emitted: bool = false
var _clear_elapsed: float = 0.0
var _clear_post_timer: float = -1.0
var _camera_wrapped_this_tick: bool = false

var _police_spawn_timer: float = 1.6
var _oil_spawn_timer: float = 3.2
var _ram_rng := RandomNumberGenerator.new()


func _ready() -> void:
	_ram_rng.randomize()
	player_car.oil_fired.connect(_on_player_oil_fired)
	player_car.wrapped_seam.connect(_on_player_wrapped_seam)
	hud.next_stage_requested.connect(func() -> void: next_stage_requested.emit())
	hud.title_requested.connect(func() -> void: exit_to_title_requested.emit())

	GameState.score_changed.connect(_on_score_changed)
	GameState.lives_changed.connect(_on_lives_changed)
	GameState.oil_changed.connect(_on_oil_changed)

	load_stage(stage_data)


func _exit_tree() -> void:
	if GameState.score_changed.is_connected(_on_score_changed):
		GameState.score_changed.disconnect(_on_score_changed)
	if GameState.lives_changed.is_connected(_on_lives_changed):
		GameState.lives_changed.disconnect(_on_lives_changed)
	if GameState.oil_changed.is_connected(_on_oil_changed):
		GameState.oil_changed.disconnect(_on_oil_changed)


func load_stage(data: StageData) -> void:
	stage_data = data
	_stage_cleared = false
	_clear_emitted = false
	_clear_elapsed = 0.0
	_clear_post_timer = -1.0
	_paint_score_accum = 0
	_police_spawn_timer = 1.5
	_oil_spawn_timer = 3.0
	set_physics_process(true)
	input_adapter.reset_inputs()
	input_adapter.enabled = false

	# Ensure player starts every new country with at least 5 oil cans
	if GameState.oil_count < GameState.STARTING_OIL:
		GameState.set_oil(GameState.STARTING_OIL)

	for group in [projectiles_root, police_root, pickups_root, effects_root]:
		for child in group.get_children():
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

	hud.set_score(GameState.score)
	hud.set_stage_name(stage_data.display_name)
	hud.set_paint_progress(_painted_count, _total_paintable)
	hud.set_oil_count(GameState.oil_count)
	hud.set_lives(GameState.lives)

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
		atlas.create_tile(Vector2i(0, 0))
		atlas.create_tile(Vector2i(1, 0))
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
	_paint_score_accum += 1
	if _paint_score_accum >= ROAD_SCORE_STEP:
		_paint_score_accum -= ROAD_SCORE_STEP
		GameState.add_score(100)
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

	_update_spawners(delta, half_view_w)
	_step_entities(delta, half_view_w, floor_y)
	_resolve_collisions()


func _update_spawners(delta: float, half_view_w: float) -> void:
	# 1. Police Cars (up to 3 on early stages, 4 on stages 3+)
	var max_police: int = 3 if stage_data.stage_index < 2 else 4
	if police_root.get_child_count() < max_police:
		_police_spawn_timer -= delta
		if _police_spawn_timer <= 0.0:
			_spawn_police_car(half_view_w)
			_police_spawn_timer = maxf(1.3, 2.5 - float(stage_data.stage_index) * 0.18)

	# 2. Oil Can Pickups
	if pickups_root.get_child_count() < MAX_ACTIVE_PICKUPS:
		_oil_spawn_timer -= delta
		if _oil_spawn_timer <= 0.0:
			_spawn_oil_pickup(half_view_w)
			_oil_spawn_timer = _ram_rng.randf_range(4.2, 6.2)


func _spawn_police_car(half_view_w: float) -> void:
	var spawn_ahead: bool = _ram_rng.randf() < 0.72
	var side: float = float(player_car.facing) if spawn_ahead else float(-player_car.facing)
	var spawn_wx: float = fposmod(camera.position.x + side * (half_view_w + 22.0), WORLD_WIDTH_PX)

	# Pick player's tier or an adjacent tier (matches NES dat_DD88)
	var tier_delta: int = _ram_rng.randi_range(-1, 1)
	var spawn_tier: int = clampi(player_car.current_tier + tier_delta, 0, _tier_y_px.size() - 1)
	if not has_road_at(spawn_wx, spawn_tier):
		spawn_tier = _tier_y_px.size() - 1

	# Oncoming cars drive toward player; rear spawns chase player
	var oncoming: bool = (not spawn_ahead) or (_ram_rng.randf() < 0.75)
	var move_dir: int = int(-side) if oncoming else int(side)
	var base_speed: float = 54.0 + float(stage_data.stage_index) * 5.0
	var drive_speed: float = base_speed + (16.0 if oncoming else 6.0)

	var cop: PoliceCar = POLICE_CAR_SCENE.instantiate()
	police_root.add_child(cop)
	cop.setup(
		stage_data.police_variant,
		spawn_wx,
		spawn_tier,
		_tier_y_px,
		move_dir,
		drive_speed,
		Callable(self, "has_road_at"),
		camera.position.x
	)


func _spawn_oil_pickup(half_view_w: float) -> void:
	var base_wx: float = camera.position.x + float(player_car.facing) * (half_view_w + 32.0)
	var candidate_tier: int = _ram_rng.randi_range(0, _tier_y_px.size() - 1)

	# Find a solid road tile near spawn point so oil cans never float in mid-air
	var spawn_wx: float = -1.0
	for step in range(10):
		var test_wx: float = fposmod(
			base_wx + float(player_car.facing) * float(step * 12), WORLD_WIDTH_PX
		)
		if has_road_at(test_wx, candidate_tier):
			spawn_wx = test_wx
			break
	if spawn_wx < 0.0:
		candidate_tier = _tier_y_px.size() - 1
		spawn_wx = fposmod(base_wx, WORLD_WIDTH_PX)

	var pickup: OilPickup = OIL_PICKUP_SCENE.instantiate()
	pickups_root.add_child(pickup)
	pickup.setup(spawn_wx, candidate_tier, _tier_y_px[candidate_tier], camera.position.x)


func _step_entities(delta: float, half_view_w: float, floor_y: float) -> void:
	var cam_x: float = camera.position.x
	for child in projectiles_root.get_children():
		if child is OilCan:
			child.step_projectile(delta, cam_x, _camera_wrapped_this_tick, half_view_w, floor_y)

	for child in police_root.get_children():
		if child is PoliceCar:
			child.step_police(delta, cam_x, _camera_wrapped_this_tick, half_view_w)

	for child in pickups_root.get_children():
		if child is OilPickup:
			child.step_pickup(delta, cam_x, _camera_wrapped_this_tick, half_view_w)

	for child in effects_root.get_children():
		if child is ScorePopup:
			child.step_popup(delta, cam_x, _camera_wrapped_this_tick)


func _resolve_collisions() -> void:
	var p_wx: float = player_car.world_x
	var p_y: float = player_car.position.y
	var p_center_y: float = p_y - 8.0

	# 1. Player vs Oil Pickups
	for child in pickups_root.get_children():
		if child is OilPickup and child.overlaps_player(p_wx, p_y):
			child.collect()
			GameState.add_oil(1)
			GameState.add_score(OIL_PICKUP_SCORE)
			AudioManager.play_sfx("sfx/oil_pickup")

	# Gather active police cars once
	var cops: Array[PoliceCar] = []
	for child in police_root.get_children():
		if child is PoliceCar:
			cops.append(child)

	# 2. Thrown Oil Cans vs Driving Police Cars
	for proj in projectiles_root.get_children():
		if not (proj is OilCan) or not proj.is_active():
			continue
		for cop in cops:
			if (
				cop.state == PoliceCar.PoliceState.DRIVING
				and cop.overlaps_point(proj.world_x, proj.position.y, 14.0, 10.0)
			):
				proj.consume()
				cop.stun_by_oil()
				GameState.add_score(OIL_STUN_SCORE)
				AudioManager.play_sfx("sfx/police_stun")
				break

	# 3. Flying Knocked Police Cars vs Stunned Police Cars (Chain Knock = 5000 pts!)
	for flyer in cops:
		if flyer.state != PoliceCar.PoliceState.KNOCKED_OFF:
			continue
		for target in cops:
			if target == flyer or target.state != PoliceCar.PoliceState.STUNNED:
				continue
			if target.overlaps_point(flyer.world_x, flyer.road_y - 8.0, 18.0, 12.0):
				target.knock_off(flyer.facing)
				GameState.add_score(CHAIN_KNOCK_SCORE)
				AudioManager.play_sfx("sfx/police_ram")
				_spawn_score_popup(target.world_x, target.road_y - 20.0, 4)

	# 4. Player Car vs Police Cars
	for cop in cops:
		if not cop.overlaps_point(p_wx, p_center_y, 16.0, 11.0):
			continue
		if cop.state == PoliceCar.PoliceState.STUNNED:
			var knock_dir: int = player_car.facing
			cop.knock_off(knock_dir)
			AudioManager.play_sfx("sfx/police_ram")

			# Frankfurt secret check (stage 3 with 29..31 oil = 9900 pts!)
			var is_frankfurt_secret: bool = (
				stage_data.stage_index == 3
				and GameState.oil_count >= 29
				and GameState.oil_count <= 31
			)
			if is_frankfurt_secret:
				GameState.add_score(FRANKFURT_SECRET_SCORE)
				_spawn_score_popup(cop.world_x, cop.road_y - 20.0, 5)
			else:
				var r_idx: int = _ram_rng.randi_range(0, RAM_SCORES.size() - 1)
				GameState.add_score(RAM_SCORES[r_idx])
				_spawn_score_popup(cop.world_x, cop.road_y - 20.0, r_idx)

		elif cop.state == PoliceCar.PoliceState.DRIVING and not player_car.is_invulnerable():
			# Stage 3B will replace this temporary hit-blink with full crash explosion + respawn
			player_car.trigger_temp_hit(1.6)
			AudioManager.play_sfx("sfx/crash_noise")


func _spawn_score_popup(wx: float, start_y: float, frame_idx: int) -> void:
	var pop: ScorePopup = SCORE_POPUP_SCENE.instantiate()
	effects_root.add_child(pop)
	pop.setup(wx, start_y, frame_idx, camera.position.x)


func _on_player_wrapped_seam(_delta_x: float) -> void:
	_camera_wrapped_this_tick = true


func _on_player_oil_fired(wx: float, fire_y: float, facing: int, is_airborne: bool) -> void:
	if projectiles_root.get_child_count() >= MAX_ACTIVE_OIL:
		return
	if not GameState.consume_oil():
		return
	AudioManager.play_sfx("sfx/oil_throw")

	var oil: OilCan = OIL_CAN_SCENE.instantiate()
	projectiles_root.add_child(oil)
	oil.launch(wx, fire_y, facing, is_airborne, camera.position.x)


func _on_score_changed(new_score: int, _high_score: int) -> void:
	hud.set_score(new_score)


func _on_lives_changed(new_lives: int) -> void:
	hud.set_lives(new_lives)


func _on_oil_changed(new_oil: int) -> void:
	hud.set_oil_count(new_oil)
