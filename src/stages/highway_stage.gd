class_name HighwayStage
extends Node2D

signal stage_completed(stage_data: StageData)
signal warp_swap_requested(stages_to_skip: int)
signal next_stage_requested
signal exit_to_title_requested
signal game_over_requested

enum StageFlow {
	READY,
	PLAYING,
	CAT_HIT,
	CRASH_SCATTER,
	CRASH_EXPLODE,
	WARP_RAMP_UP,
	WARP_BONUS,
	WARP_RAMP_DOWN,
	STAGE_CLEAR,
	GAME_OVER,
}

const OIL_CAN_SCENE := preload("res://src/entities/projectiles/oil_can.tscn")
const POLICE_CAR_SCENE := preload("res://src/entities/police/police_car.tscn")
const OIL_PICKUP_SCENE := preload("res://src/entities/pickups/oil_pickup.tscn")
const BALLOON_PICKUP_SCENE := preload("res://src/entities/pickups/balloon_pickup.tscn")
const CAT_HAZARD_SCENE := preload("res://src/entities/hazards/cat_hazard.tscn")
const ROAD_SPIKE_SCENE := preload("res://src/entities/hazards/road_spike.tscn")
const SCORE_POPUP_SCENE := preload("res://src/entities/fx/score_popup.tscn")
const CRASH_EXPLOSION_SCENE := preload("res://src/entities/fx/crash_explosion.tscn")

const WORLD_WIDTH_TILES: int = 128
const WORLD_WIDTH_PX: float = 1024.0
const TILE_SIZE: int = 8
const ROAD_COPIES: Array[int] = [-128, 0, 128]
const MAX_ACTIVE_OIL: int = 2
const MAX_ACTIVE_OIL_PICKUPS: int = 2

const READY_STEPS: int = 30
const READY_STEP_TIME: float = 0.06
const CLEAR_POST_MUSIC_PAUSE: float = 0.35
const CLEAR_MAX_FALLBACK_SEC: float = 9.0
const CRASH_SCATTER_TIME: float = 1.05
const CRASH_FALLBACK_SEC: float = 4.2
const GAME_OVER_DURATION: float = 2.6

# Verified USA NES timing constants (part1_8000_A01B.asm)
const CAT_NORMAL_INTERVAL: float = 8.53  # 512 frames (sub_970B / loc_96F7)
const CAT_LINGER_THRESHOLD: float = 8.53  # $29 >= $20 (32 * 16 = 512 frames)
const CAT_LINGER_INTERVAL: float = 2.13  # 128 frames
const SPIKE_LINGER_THRESHOLD: float = 17.07  # $29 >= $40 (64 * 16 = 1024 frames)
const SPIKE_REPEAT_INTERVAL: float = 2.13  # 128 frames
const BALLOON_FIRST_SPAWN: float = 29.87  # 1792 frames ($34 & 7 == 7, $33 == 0)
const BALLOON_REPEAT_SPAWN: float = 34.13  # 2048 frames

const WARP_RAMP_UP_TIME: float = 2.6
const WARP_BONUS_TIME: float = 2.4
const WARP_RAMP_DOWN_TIME: float = 2.2
const WARP_CHIME_INTERVAL: float = 1.06  # 64 frames ($33 & $3F == 0)

const RAM_SCORES: Array[int] = [1000, 2000, 3000, 4000]
const CHAIN_KNOCK_SCORE: int = 5000
const FRANKFURT_SECRET_SCORE: int = 9900
const OIL_STUN_SCORE: int = 400
const OIL_PICKUP_SCORE: int = 100
const BALLOON_PICKUP_SCORE: int = 1000
const ROAD_SCORE_STEP: int = 16

@export var stage_data: StageData = preload("res://src/data/stages/01_new_york.tres")

@onready var sky_rect: ColorRect = $SkyLayer/SkyRect
@onready var skyline_backdrop: Node2D = $SkylineBackdrop
@onready var skyline_left: Sprite2D = $SkylineBackdrop/TileLeft
@onready var skyline_center: Sprite2D = $SkylineBackdrop/TileCenter
@onready var skyline_right: Sprite2D = $SkylineBackdrop/TileRight
@onready var road_layer: TileMapLayer = $RoadLayer
@onready var pickups_root: Node2D = $Entities/Pickups
@onready var hazards_root: Node2D = $Entities/Hazards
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
var _stage_sky_color: Color = Color(0, 0.118, 0.455, 1)

var _flow: StageFlow = StageFlow.READY
var _flow_timer: float = 0.0
var _flow_subtimer: float = -1.0
var _flow_emitted: bool = false
var _crash_y: float = 72.0
var _warp_y: float = 72.0

var _ready_value: int = READY_STEPS
var _ready_accum: float = 0.0
var _camera_wrapped_this_tick: bool = false

var _police_spawn_timer: float = 1.6
var _oil_spawn_timer: float = 3.2
var _cat_spawn_timer: float = 4.27
var _balloon_spawn_timer: float = BALLOON_FIRST_SPAWN
var _tier_linger_time: float = 0.0
var _last_player_tier: int = 0
var _spike_repeat_timer: float = 0.0
var _warp_chime_timer: float = 0.0
var _active_cat: CatHazard = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	player_car.oil_fired.connect(_on_player_oil_fired)
	player_car.wrapped_seam.connect(_on_player_wrapped_seam)
	hud.next_stage_requested.connect(func() -> void: next_stage_requested.emit())
	hud.title_requested.connect(func() -> void: exit_to_title_requested.emit())

	GameState.score_changed.connect(_on_score_changed)
	GameState.lives_changed.connect(_on_lives_changed)
	GameState.oil_changed.connect(_on_oil_changed)
	GameState.balloons_changed.connect(_on_balloons_changed)

	load_stage(stage_data)


func _exit_tree() -> void:
	if GameState.score_changed.is_connected(_on_score_changed):
		GameState.score_changed.disconnect(_on_score_changed)
	if GameState.lives_changed.is_connected(_on_lives_changed):
		GameState.lives_changed.disconnect(_on_lives_changed)
	if GameState.oil_changed.is_connected(_on_oil_changed):
		GameState.oil_changed.disconnect(_on_oil_changed)
	if GameState.balloons_changed.is_connected(_on_balloons_changed):
		GameState.balloons_changed.disconnect(_on_balloons_changed)


func load_stage(data: StageData) -> void:
	stage_data = data
	_paint_score_accum = 0
	set_physics_process(true)

	if GameState.oil_count < GameState.STARTING_OIL:
		GameState.set_oil(GameState.STARTING_OIL)

	_clear_dynamic_entities()
	_load_stage_visuals_and_road(stage_data)
	_place_player_at_start()

	hud.set_score(GameState.score)
	hud.set_stage_name(stage_data.display_name)
	hud.set_paint_progress(_painted_count, _total_paintable)
	hud.set_oil_count(GameState.oil_count)
	hud.set_balloons(GameState.balloons)
	hud.set_lives(GameState.lives)

	_begin_ready_countdown()


func apply_warp_destination(new_data: StageData) -> void:
	# Called by Main at the end of WARP_BONUS: loads new country & ramps down into driving
	var preserved_facing: int = player_car.facing
	stage_data = new_data
	_paint_score_accum = 0
	_clear_dynamic_entities()
	_load_stage_visuals_and_road(stage_data)

	sky_rect.color = _stage_sky_color
	skyline_backdrop.visible = true
	road_layer.visible = true

	var safe_x: float = _find_safe_start_x(0)
	player_car.setup_for_stage(
		safe_x, 0, _tier_y_px, Callable(self, "has_road_at"), Callable(self, "paint_road_at")
	)
	player_car.facing = preserved_facing
	player_car.vel_x = float(preserved_facing) * player_car.physics.cruise_speed
	player_car.set_parked_visual()
	_warp_y = _tier_y_px[0]

	camera.position = Vector2(player_car.world_x, 120.0)
	camera.reset_physics_interpolation()
	skyline_backdrop.position = Vector2(camera.position.x * 0.5, 48.0)
	skyline_backdrop.reset_physics_interpolation()

	hud.set_stage_name(stage_data.display_name)
	hud.set_paint_progress(_painted_count, _total_paintable)
	hud.show_banner("")

	_reset_spawner_timers()
	_flow = StageFlow.WARP_RAMP_DOWN
	_flow_timer = 0.0
	_warp_chime_timer = 0.0


func _load_stage_visuals_and_road(data: StageData) -> void:
	var stage_meta := AssetManager.load_stage_cache(data.stage_slug)
	var filter_mode := AssetManager.get_active_filter_mode()

	if stage_meta.has("sky_color"):
		_stage_sky_color = Color.html(String(stage_meta["sky_color"]))
	sky_rect.color = _stage_sky_color
	skyline_backdrop.visible = true
	road_layer.visible = true

	var bg_tex := AssetManager.get_stage_texture(data.stage_slug, "bg_skyline")
	for sp in [skyline_left, skyline_center, skyline_right]:
		sp.texture = bg_tex
		sp.texture_filter = filter_mode

	_build_road_tileset(data.stage_slug, filter_mode)
	_load_road_layout(data.road_layout_index)


func _clear_dynamic_entities() -> void:
	_active_cat = null
	for group in [projectiles_root, police_root, hazards_root, pickups_root, effects_root]:
		for child in group.get_children():
			child.queue_free()


func _reset_spawner_timers() -> void:
	_police_spawn_timer = 1.6
	_oil_spawn_timer = 3.0
	_cat_spawn_timer = 4.27  # Matches first ($34 & 1 == 1, $33 == 0) at 256 frames
	_balloon_spawn_timer = BALLOON_FIRST_SPAWN
	_tier_linger_time = 0.0
	_spike_repeat_timer = 0.0
	_last_player_tier = 0


func _place_player_at_start() -> void:
	var start_x: float = _find_safe_start_x(0)
	player_car.setup_for_stage(
		start_x, 0, _tier_y_px, Callable(self, "has_road_at"), Callable(self, "paint_road_at")
	)
	camera.position = Vector2(player_car.world_x, 120.0)
	camera.make_current()
	camera.reset_physics_interpolation()

	skyline_backdrop.position = Vector2(camera.position.x * 0.5, 48.0)
	skyline_backdrop.reset_physics_interpolation()


func _respawn_in_stage() -> void:
	_clear_dynamic_entities()
	sky_rect.color = _stage_sky_color
	skyline_backdrop.visible = true
	road_layer.visible = true
	_place_player_at_start()
	_begin_ready_countdown()


func _begin_ready_countdown() -> void:
	AudioManager.stop_bgm()
	_flow = StageFlow.READY
	_flow_emitted = false
	_ready_value = READY_STEPS
	_ready_accum = 0.0
	_reset_spawner_timers()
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
	_flow = StageFlow.PLAYING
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
	if _flow != StageFlow.PLAYING or tier < 0 or tier >= _road_grid.size():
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
	_flow = StageFlow.STAGE_CLEAR
	_flow_emitted = false
	_flow_timer = 0.0
	_flow_subtimer = -1.0
	input_adapter.enabled = false
	input_adapter.reset_inputs()
	player_car.set_parked_visual()
	hud.show_banner("STAGE CLEAR!")
	AudioManager.play_bgm("bgm/stage_clear", true)


func _trigger_cat_hit(cat: CatHazard) -> void:
	_flow = StageFlow.CAT_HIT
	_active_cat = cat
	input_adapter.enabled = false
	input_adapter.reset_inputs()
	player_car.set_parked_visual()
	# Matches NES loc_97CD: immediately despawn active police cars on cat hit
	for child in police_root.get_children():
		child.queue_free()
	cat.trigger_hit(player_car.facing)
	AudioManager.stop_bgm()
	AudioManager.play_bgm("bgm/cat_hit", true)


func _trigger_player_crash() -> void:
	# Matches NES sub_951D / sub_952F: freeze at exact collision Y for scatter + explosion
	_flow = StageFlow.CRASH_SCATTER
	_flow_timer = CRASH_SCATTER_TIME
	_crash_y = player_car.position.y
	input_adapter.enabled = false
	input_adapter.reset_inputs()
	player_car.sprite.pause()
	AudioManager.stop_bgm()
	AudioManager.play_sfx("sfx/crash_noise")


func _begin_crash_explode_phase() -> void:
	_flow = StageFlow.CRASH_EXPLODE
	_flow_timer = 0.0
	player_car.set_crashed_hidden(true)
	AudioManager.play_bgm("bgm/crash_jingle", true)

	var exp_fx: CrashExplosion = CRASH_EXPLOSION_SCENE.instantiate()
	effects_root.add_child(exp_fx)
	exp_fx.setup(player_car.world_x, _crash_y - 8.0, camera.position.x)


func _trigger_stage_warp() -> void:
	# Matches NES sub_849E: clear all enemies/pickups, keep car at current Y as world accelerates
	_flow = StageFlow.WARP_RAMP_UP
	_flow_timer = 0.0
	_warp_chime_timer = 0.0
	_warp_y = player_car.position.y
	input_adapter.enabled = false
	input_adapter.reset_inputs()
	GameState.reset_balloons()
	_clear_dynamic_entities()
	AudioManager.stop_bgm()
	AudioManager.play_sfx("sfx/warp_pulse")


func _enter_warp_bonus_screen() -> void:
	# Matches NES sub_84FC / sub_86C0: black warp screen + OIL x 1000 POINTS bonus
	_flow = StageFlow.WARP_BONUS
	_flow_timer = 0.0
	_warp_chime_timer = 0.0
	sky_rect.color = Color(0, 0, 0, 1)
	skyline_backdrop.visible = false
	road_layer.visible = false
	player_car.set_parked_visual()

	var bonus_pts: int = maxi(1, GameState.oil_count) * 1000
	GameState.add_score(bonus_pts)
	hud.show_banner("WARP BONUS\nOIL x 1000 = %d POINTS" % bonus_pts)
	AudioManager.play_sfx("sfx/warp_pulse")


func _step_warp_scroll(delta: float, speed_px_per_sec: float) -> void:
	var dir: float = float(player_car.facing)
	var raw_x: float = player_car.world_x + dir * speed_px_per_sec * delta
	var wrapped: bool = false
	if raw_x >= WORLD_WIDTH_PX:
		raw_x -= WORLD_WIDTH_PX
		wrapped = true
	elif raw_x < 0.0:
		raw_x += WORLD_WIDTH_PX
		wrapped = true
	player_car.world_x = raw_x
	player_car.position = Vector2(raw_x, _warp_y)
	camera.position = Vector2(raw_x, 120.0)
	skyline_backdrop.position = Vector2(raw_x * 0.5, 48.0)
	if wrapped:
		player_car.reset_physics_interpolation()
		camera.reset_physics_interpolation()
		skyline_backdrop.reset_physics_interpolation()

	if (
		player_car.sprite.sprite_frames != null
		and player_car.sprite.sprite_frames.has_animation("drive")
	):
		if not player_car.sprite.is_playing():
			player_car.sprite.play("drive")
		player_car.sprite.speed_scale = clampf(speed_px_per_sec / 90.0, 1.0, 4.0)


func _handle_player_life_lost() -> void:
	AudioManager.stop_bgm()
	var remaining: int = GameState.lose_life()
	if remaining > 0:
		_respawn_in_stage()
	else:
		_flow = StageFlow.GAME_OVER
		_flow_emitted = false
		_flow_timer = GAME_OVER_DURATION
		hud.show_banner("GAME OVER")


func _physics_process(delta: float) -> void:
	match _flow:
		StageFlow.READY:
			_ready_accum += delta
			while _ready_accum >= READY_STEP_TIME and _flow == StageFlow.READY:
				_ready_accum -= READY_STEP_TIME
				_ready_value -= 1
				if _ready_value < 0:
					_finish_ready_countdown()
					return
				_update_ready_banner()
				if _ready_value > 0 and (_ready_value % 10) == 0:
					AudioManager.play_sfx("sfx/ui_tick")

		StageFlow.PLAYING:
			_step_playing(delta)

		StageFlow.CAT_HIT:
			var half_view_w: float = get_viewport_rect().size.x * 0.5
			if is_instance_valid(_active_cat):
				var still_visible: bool = _active_cat.step_cat(
					delta, camera.position.x, false, half_view_w
				)
				if not still_visible:
					_handle_player_life_lost()
			else:
				_handle_player_life_lost()

		StageFlow.CRASH_SCATTER:
			_flow_timer -= delta
			var jitter: float = 2.0 if (int(_flow_timer * 40.0) % 2 == 0) else -2.0
			player_car.position = Vector2(player_car.world_x + jitter, _crash_y)
			if _flow_timer <= 0.0:
				player_car.position = Vector2(player_car.world_x, _crash_y)
				_begin_crash_explode_phase()

		StageFlow.CRASH_EXPLODE:
			for child in effects_root.get_children():
				if child is CrashExplosion:
					child.step_explosion(delta, camera.position.x, false)
			_flow_timer += delta
			if (
				_flow_timer >= 0.35
				and (not AudioManager.is_bgm_playing() or _flow_timer >= CRASH_FALLBACK_SEC)
			):
				_handle_player_life_lost()

		StageFlow.WARP_RAMP_UP:
			_flow_timer += delta
			_warp_chime_timer += delta
			if _warp_chime_timer >= WARP_CHIME_INTERVAL:
				_warp_chime_timer -= WARP_CHIME_INTERVAL
				AudioManager.play_sfx("sfx/warp_pulse")
			var t_up: float = clampf(_flow_timer / WARP_RAMP_UP_TIME, 0.0, 1.0)
			_step_warp_scroll(delta, lerpf(160.0, 1150.0, t_up))
			if _flow_timer >= WARP_RAMP_UP_TIME:
				_enter_warp_bonus_screen()

		StageFlow.WARP_BONUS:
			_flow_timer += delta
			_warp_chime_timer += delta
			if _warp_chime_timer >= WARP_CHIME_INTERVAL:
				_warp_chime_timer -= WARP_CHIME_INTERVAL
				AudioManager.play_sfx("sfx/warp_pulse")
			if _flow_timer >= WARP_BONUS_TIME:
				# Matches NES sub_852F: advance 2 or 3 stages
				var skip_stages: int = 2 + (_rng.randi() & 1)
				warp_swap_requested.emit(skip_stages)

		StageFlow.WARP_RAMP_DOWN:
			_flow_timer += delta
			_warp_chime_timer += delta
			if _warp_chime_timer >= WARP_CHIME_INTERVAL:
				_warp_chime_timer -= WARP_CHIME_INTERVAL
				AudioManager.play_sfx("sfx/warp_pulse")
			var t_dn: float = clampf(_flow_timer / WARP_RAMP_DOWN_TIME, 0.0, 1.0)
			_step_warp_scroll(delta, lerpf(1150.0, player_car.physics.cruise_speed, t_dn))
			if _flow_timer >= WARP_RAMP_DOWN_TIME:
				_flow = StageFlow.PLAYING
				input_adapter.reset_inputs()
				input_adapter.enabled = true
				AudioManager.play_bgm(stage_data.bgm_key, true)

		StageFlow.STAGE_CLEAR:
			if not _flow_emitted:
				_flow_timer += delta
				if _flow_subtimer < 0.0:
					if not AudioManager.is_bgm_playing() or _flow_timer >= CLEAR_MAX_FALLBACK_SEC:
						_flow_subtimer = CLEAR_POST_MUSIC_PAUSE
				else:
					_flow_subtimer -= delta
					if _flow_subtimer <= 0.0:
						_flow_emitted = true
						set_physics_process(false)
						stage_completed.emit(stage_data)

		StageFlow.GAME_OVER:
			if not _flow_emitted:
				_flow_timer -= delta
				if _flow_timer <= 0.0:
					_flow_emitted = true
					set_physics_process(false)
					game_over_requested.emit()


func _step_playing(delta: float) -> void:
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
	# 0. Track same-tier linger timer (matches NES sub_9A3C: resets when changing tier)
	if player_car.current_tier != _last_player_tier:
		_last_player_tier = player_car.current_tier
		_tier_linger_time = 0.0
		_spike_repeat_timer = 0.0
	elif not player_car.is_airborne():
		_tier_linger_time = minf(34.2, _tier_linger_time + delta)

	# 1. Police Cars (up to 3 on early stages, 4 on stages 3+)
	var max_police: int = 3 if stage_data.stage_index < 2 else 4
	if police_root.get_child_count() < max_police:
		_police_spawn_timer -= delta
		if _police_spawn_timer <= 0.0:
			_spawn_police_car(half_view_w)
			_police_spawn_timer = maxf(1.3, 2.5 - float(stage_data.stage_index) * 0.18)

	# 2. Oil Can Pickups
	if _count_children_of_type(pickups_root, OilPickup) < MAX_ACTIVE_OIL_PICKUPS:
		_oil_spawn_timer -= delta
		if _oil_spawn_timer <= 0.0:
			_spawn_oil_pickup(half_view_w)
			_oil_spawn_timer = _rng.randf_range(4.2, 6.2)

	# 3. Balloons (exact NES sub_9967 cadence: 29.87s first, 34.13s thereafter)
	_balloon_spawn_timer -= delta
	if _balloon_spawn_timer <= 0.0:
		if _count_children_of_type(pickups_root, BalloonPickup) < 1:
			_spawn_balloon_pickup(half_view_w)
		_balloon_spawn_timer = BALLOON_REPEAT_SPAWN

	# 4. Cats (exact NES sub_970B: 8.53s random tier, or 2.13s on player tier after 8.53s linger)
	if _count_children_of_type(hazards_root, CatHazard) < 1:
		_cat_spawn_timer -= delta
		if _cat_spawn_timer <= 0.0:
			var force_player_tier: bool = _tier_linger_time >= CAT_LINGER_THRESHOLD
			_spawn_cat_hazard(half_view_w, force_player_tier)
			_cat_spawn_timer = CAT_LINGER_INTERVAL if force_player_tier else CAT_NORMAL_INTERVAL

	# 5. Road Spikes (exact NES sub_9888: unlocks after 17.07s lingering on same tier)
	if _tier_linger_time >= SPIKE_LINGER_THRESHOLD:
		_spike_repeat_timer -= delta
		if _spike_repeat_timer <= 0.0 and _count_children_of_type(hazards_root, RoadSpike) < 2:
			_spawn_road_spike(half_view_w)
			_spike_repeat_timer = SPIKE_REPEAT_INTERVAL


func _count_children_of_type(parent: Node, script_type: Variant) -> int:
	var n: int = 0
	for child in parent.get_children():
		if is_instance_of(child, script_type):
			n += 1
	return n


func _find_solid_road_ahead(base_wx: float, dir: int, tier: int) -> float:
	for step in range(10):
		var test_wx: float = fposmod(base_wx + float(dir * step * 12), WORLD_WIDTH_PX)
		if has_road_at(test_wx, tier):
			return test_wx
	return -1.0


func _spawn_police_car(half_view_w: float) -> void:
	var spawn_ahead: bool = _rng.randf() < 0.72
	var side: float = float(player_car.facing) if spawn_ahead else float(-player_car.facing)
	var spawn_wx: float = fposmod(camera.position.x + side * (half_view_w + 22.0), WORLD_WIDTH_PX)

	var tier_delta: int = _rng.randi_range(-1, 1)
	var spawn_tier: int = clampi(player_car.current_tier + tier_delta, 0, _tier_y_px.size() - 1)
	if not has_road_at(spawn_wx, spawn_tier):
		spawn_tier = _tier_y_px.size() - 1

	var oncoming: bool = (not spawn_ahead) or (_rng.randf() < 0.75)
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
	var tier: int = _rng.randi_range(0, _tier_y_px.size() - 1)
	var spawn_wx: float = _find_solid_road_ahead(base_wx, player_car.facing, tier)
	if spawn_wx < 0.0:
		tier = _tier_y_px.size() - 1
		spawn_wx = fposmod(base_wx, WORLD_WIDTH_PX)

	var pickup: OilPickup = OIL_PICKUP_SCENE.instantiate()
	pickups_root.add_child(pickup)
	pickup.setup(spawn_wx, tier, _tier_y_px[tier], camera.position.x)


func _spawn_balloon_pickup(half_view_w: float) -> void:
	# Matches NES loc_9983: spawns at left or right edge on any tier height and drifts inward
	var side: int = 1 if (_rng.randi() & 1) == 0 else -1
	var spawn_wx: float = fposmod(
		camera.position.x + float(side) * (half_view_w + 18.0), WORLD_WIDTH_PX
	)
	var tier: int = _rng.randi_range(0, _tier_y_px.size() - 1)

	var bal: BalloonPickup = BALLOON_PICKUP_SCENE.instantiate()
	pickups_root.add_child(bal)
	bal.setup(spawn_wx, tier, _tier_y_px[tier], -side, camera.position.x)


func _spawn_cat_hazard(half_view_w: float, force_player_tier: bool) -> void:
	var base_wx: float = camera.position.x + float(player_car.facing) * (half_view_w + 26.0)
	var tier: int = (
		player_car.current_tier if force_player_tier else _rng.randi_range(0, _tier_y_px.size() - 1)
	)
	var spawn_wx: float = _find_solid_road_ahead(base_wx, player_car.facing, tier)
	if spawn_wx < 0.0:
		return

	var cat: CatHazard = CAT_HAZARD_SCENE.instantiate()
	hazards_root.add_child(cat)
	cat.setup(spawn_wx, tier, _tier_y_px[tier], camera.position.x)


func _spawn_road_spike(half_view_w: float) -> void:
	var tier: int = player_car.current_tier
	# Matches NES sub_9888: spawns near leading screen edge on solid road ahead
	var lead_dist: float = minf(half_view_w - 8.0, 148.0)
	var base_wx: float = player_car.world_x + float(player_car.facing) * lead_dist
	var spawn_wx: float = _find_solid_road_ahead(base_wx, player_car.facing, tier)
	if spawn_wx < 0.0:
		return

	var spike: RoadSpike = ROAD_SPIKE_SCENE.instantiate()
	hazards_root.add_child(spike)
	spike.jumped_over.connect(_on_spike_jumped_over)
	spike.setup(spawn_wx, tier, _tier_y_px[tier], camera.position.x)


func _on_spike_jumped_over(_spike: RoadSpike) -> void:
	# Matches NES loc_98F0: jumping cleanly over a spike resets linger counter ($29 = 0)
	_tier_linger_time = 0.0
	_spike_repeat_timer = 0.0


func _step_entities(delta: float, half_view_w: float, floor_y: float) -> void:
	var cam_x: float = camera.position.x
	var p_wx: float = player_car.world_x
	var p_y: float = player_car.position.y
	var p_air: bool = player_car.is_airborne()

	for child in projectiles_root.get_children():
		if child is OilCan:
			child.step_projectile(delta, cam_x, _camera_wrapped_this_tick, half_view_w, floor_y)

	for child in police_root.get_children():
		if child is PoliceCar:
			child.step_police(delta, cam_x, _camera_wrapped_this_tick, half_view_w)

	for child in pickups_root.get_children():
		if child is OilPickup:
			child.step_pickup(delta, cam_x, _camera_wrapped_this_tick, half_view_w)
		elif child is BalloonPickup:
			child.step_balloon(delta, cam_x, _camera_wrapped_this_tick, half_view_w)

	for child in hazards_root.get_children():
		if child is CatHazard:
			child.step_cat(delta, cam_x, _camera_wrapped_this_tick, half_view_w)
		elif child is RoadSpike:
			child.step_spike(delta, cam_x, _camera_wrapped_this_tick, half_view_w, p_wx, p_y, p_air)

	for child in effects_root.get_children():
		if child is ScorePopup:
			child.step_popup(delta, cam_x, _camera_wrapped_this_tick)
		elif child is CrashExplosion:
			child.step_explosion(delta, cam_x, _camera_wrapped_this_tick)


func _resolve_collisions() -> void:
	var p_wx: float = player_car.world_x
	var p_y: float = player_car.position.y
	var p_center_y: float = p_y - 8.0

	# 1. Player vs Oil & Balloon Pickups
	for child in pickups_root.get_children():
		if child is OilPickup and child.overlaps_player(p_wx, p_y):
			child.collect()
			GameState.add_oil(1)
			GameState.add_score(OIL_PICKUP_SCORE)
			AudioManager.play_sfx("sfx/oil_pickup")
		elif child is BalloonPickup and child.overlaps_player(p_wx, p_y):
			child.collect()
			AudioManager.play_sfx("sfx/balloon")
			GameState.add_score(BALLOON_PICKUP_SCORE)
			var count: int = GameState.add_balloon()
			if count >= GameState.BALLOONS_FOR_WARP:
				_trigger_stage_warp()
				return
			_spawn_score_popup(child.world_x, child.float_y - 16.0, 0)

	# 2. Player vs Hazards (Cats & Full Road Spikes)
	for child in hazards_root.get_children():
		if child is CatHazard and child.overlaps_player(p_wx, p_y):
			_trigger_cat_hit(child)
			return
		elif child is RoadSpike and child.overlaps_player(p_wx, p_y):
			_trigger_player_crash()
			return

	# Gather active police cars once
	var cops: Array[PoliceCar] = []
	for child in police_root.get_children():
		if child is PoliceCar:
			cops.append(child)

	# 3. Thrown Oil Cans vs Driving Police Cars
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

	# 4. Flying Knocked Police Cars vs Stunned Police Cars (Chain Knock = 5000 pts)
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

	# 5. Player Car vs Police Cars
	for cop in cops:
		if not cop.overlaps_point(p_wx, p_center_y, 15.0, 10.0):
			continue
		if cop.state == PoliceCar.PoliceState.STUNNED:
			cop.knock_off(player_car.facing)
			AudioManager.play_sfx("sfx/police_ram")

			var is_frankfurt_secret: bool = (
				stage_data.stage_index == 3
				and GameState.oil_count >= 29
				and GameState.oil_count <= 31
			)
			if is_frankfurt_secret:
				GameState.add_score(FRANKFURT_SECRET_SCORE)
				_spawn_score_popup(cop.world_x, cop.road_y - 20.0, 5)
			else:
				var r_idx: int = _rng.randi_range(0, RAM_SCORES.size() - 1)
				GameState.add_score(RAM_SCORES[r_idx])
				_spawn_score_popup(cop.world_x, cop.road_y - 20.0, r_idx)

		elif cop.state == PoliceCar.PoliceState.DRIVING:
			_trigger_player_crash()
			return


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


func _on_balloons_changed(new_balloons: int) -> void:
	hud.set_balloons(new_balloons)
