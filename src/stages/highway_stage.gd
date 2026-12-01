class_name HighwayStage
extends Node2D

signal stage_completed(stage_data: StageData)
signal warp_swap_requested(stages_to_skip: int)
signal exit_to_title_requested
signal game_over_requested

enum StageFlow {
	READY,
	PLAYING,
	CAT_HIT,
	CRASHING,
	RESPAWN_CARD,
	WARP_RAMP_UP,
	WARP_BONUS,
	WARP_RAMP_DOWN,
	STAGE_CLEAR_HOLD,
}

const OIL_CAN_SCENE := preload("res://src/entities/projectiles/oil_can.tscn")
const POLICE_CAR_SCENE := preload("res://src/entities/police/police_car.tscn")
const OIL_PICKUP_SCENE := preload("res://src/entities/pickups/oil_pickup.tscn")
const BALLOON_PICKUP_SCENE := preload("res://src/entities/pickups/balloon_pickup.tscn")
const STAGE_SECRET_SCENE := preload("res://src/entities/pickups/stage_secret.tscn")
const CAT_HAZARD_SCENE := preload("res://src/entities/hazards/cat_hazard.tscn")
const ROAD_SPIKE_SCENE := preload("res://src/entities/hazards/road_spike.tscn")
const SCORE_POPUP_SCENE := preload("res://src/entities/fx/score_popup.tscn")
const CRASH_EXPLOSION_SCENE := preload("res://src/entities/fx/crash_explosion.tscn")
const PAUSE_MENU_SCENE := preload("res://src/ui/menus/pause_menu.tscn")
const PLAYER_CARD_SCENE := preload("res://src/ui/intermission/player_card.tscn")

const WORLD_WIDTH_TILES: int = 128
const WORLD_WIDTH_PX: float = 1024.0
const TILE_SIZE: int = 8
const ROAD_COPIES: Array[int] = [-128, 0, 128]
const MAX_ACTIVE_OIL: int = 2

const READY_STEPS: int = 30
const READY_STEP_TIME: float = 0.06
const CLEAR_HOLD_BEFORE_BONUS_SEC: float = 1.65

# Spawn timing constants
const POLICE_GRACE_PERIOD: float = 3.0
const POLICE_CYCLE_SEC: float = 4.267
const POLICE_SLOT_PHASES: Array[float] = [0.0, 1.067, 2.133, 3.217]
const POLICE_TIER_PAIRS: Array = [[0, 1], [0, 1], [1, 2], [2, 3]]
const POLICE_SAME_DIR_SPEED: float = 88.0
const POLICE_ONCOMING_SPEED: float = 64.0

const OIL_SPAWN_DISTANCE_PX: float = 128.0
const CAT_FIRST_SPAWN: float = 4.267
const CAT_NORMAL_INTERVAL: float = 8.533
const CAT_LINGER_THRESHOLD: float = 8.533
const CAT_LINGER_INTERVAL: float = 2.133
const SPIKE_LINGER_THRESHOLD: float = 17.067
const SPIKE_REPEAT_INTERVAL: float = 2.133
const BALLOON_FIRST_SPAWN: float = 29.867
const BALLOON_REPEAT_SPAWN: float = 34.133

const WARP_RAMP_UP_TIME: float = 2.6
const WARP_BONUS_TIME: float = 2.4
const WARP_RAMP_DOWN_TIME: float = 2.2
const WARP_CHIME_INTERVAL: float = 1.06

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
var _tier0_paintable: int = 0
var _tier0_painted: int = 0
var _paint_score_accum: int = 0
var _stage_sky_color: Color = Color(0, 0.118, 0.455, 1)

var _flow: StageFlow = StageFlow.READY
var _flow_timer: float = 0.0
var _flow_emitted: bool = false
var _warp_y: float = 72.0
var _cam_y: float = 120.0

var _ready_value: int = READY_STEPS
var _ready_accum: float = 0.0
var _camera_wrapped_this_tick: bool = false

# Steady stage clocks & slots
var _stage_clock: float = 0.0
var _police_slots: Array[PoliceCar] = [null, null, null, null]
var _oil_slots: Array[OilPickup] = [null, null]
var _oil_dist_accum: float = 0.0
var _oil_next_slot: int = 0
var _cat_next_time: float = CAT_FIRST_SPAWN
var _cat_linger_accum: float = 0.0
var _balloon_next_time: float = BALLOON_FIRST_SPAWN
var _tier_linger_time: float = 0.0
var _last_player_tier: int = 0
var _spike_repeat_timer: float = 0.0
var _warp_chime_timer: float = 0.0

# Stage secret flags (reset on new stage load)
var _stage_oil_throws: int = 0
var _ny_1up_checked: bool = false
var _paris_heart_unlocked: bool = false
var _paris_comet_armed: bool = false
var _paris_comet_spawned: bool = false
var _delhi_sunset_active: bool = false
var _tokyo_rabbit_pending: bool = false

var _active_cat: CatHazard = null
var _active_crash: CrashExplosion = null
var _pause_menu: PauseMenu = null
var _respawn_card: PlayerCard = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	player_car.oil_fired.connect(_on_player_oil_fired)
	player_car.turnaround_fire_pressed.connect(_on_player_turnaround_fire)
	player_car.wrapped_seam.connect(_on_player_wrapped_seam)
	hud.pause_requested.connect(_toggle_pause)

	if input_adapter is SwipeTouchController:
		(input_adapter as SwipeTouchController).ignore_point_cb = Callable(
			hud, "is_point_on_button"
		)

	GameState.score_changed.connect(_on_score_changed)
	GameState.lives_changed.connect(_on_lives_changed)
	GameState.oil_changed.connect(_on_oil_changed)
	GameState.balloons_changed.connect(_on_balloons_changed)
	SettingsManager.settings_changed.connect(_apply_camera_zoom)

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
	if SettingsManager.settings_changed.is_connected(_apply_camera_zoom):
		SettingsManager.settings_changed.disconnect(_apply_camera_zoom)
	if get_tree() != null and get_tree().paused:
		get_tree().paused = false
		AudioManager.set_bgm_paused(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if not is_instance_valid(_pause_menu) and _flow == StageFlow.PLAYING:
			_open_pause_menu()


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_pause_menu):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_P:
			if _flow == StageFlow.PLAYING:
				get_viewport().set_input_as_handled()
				_open_pause_menu()


func _toggle_pause() -> void:
	if is_instance_valid(_pause_menu):
		_close_pause_menu()
	elif _flow == StageFlow.PLAYING:
		_open_pause_menu()


func _open_pause_menu() -> void:
	if is_instance_valid(_pause_menu):
		return
	input_adapter.reset_inputs()
	AudioManager.set_bgm_paused(true)
	AudioManager.play_sfx("sfx/pause")
	get_tree().paused = true

	_pause_menu = PAUSE_MENU_SCENE.instantiate()
	add_child(_pause_menu)
	_pause_menu.resume_requested.connect(_close_pause_menu)
	_pause_menu.quit_requested.connect(_on_pause_quit)


func _close_pause_menu() -> void:
	if is_instance_valid(_pause_menu):
		_pause_menu.queue_free()
	_pause_menu = null
	get_tree().paused = false
	input_adapter.reset_inputs()
	AudioManager.set_bgm_paused(false)


func _on_pause_quit() -> void:
	if is_instance_valid(_pause_menu):
		_pause_menu.queue_free()
	_pause_menu = null
	get_tree().paused = false
	AudioManager.stop_bgm()
	exit_to_title_requested.emit()


func _get_zoom_factor() -> float:
	return SettingsManager.get_camera_zoom_factor()


func _get_visible_half_w() -> float:
	return (get_viewport_rect().size.x * 0.5) / _get_zoom_factor()


func _get_spawn_offset() -> float:
	return minf(_get_visible_half_w() + 18.0, WORLD_WIDTH_PX * 0.5 - 48.0)


func _get_despawn_offset() -> float:
	return minf(_get_visible_half_w() + 36.0, WORLD_WIDTH_PX * 0.5 - 16.0)


func _get_bg_scroll_x() -> float:
	return fposmod(camera.position.x * 0.5, 512.0)


func _compute_target_cam_y(car_y: float) -> float:
	var z: float = _get_zoom_factor()
	if z <= 1.01:
		return 120.0
	var half_h: float = 120.0 / z
	return clampf(car_y - 14.0, half_h, 240.0 - half_h)


func _apply_camera_zoom() -> void:
	var z: float = _get_zoom_factor()
	camera.zoom = Vector2(z, z)
	_cam_y = _compute_target_cam_y(player_car.position.y)
	camera.position = Vector2(player_car.world_x, _cam_y)
	camera.force_update_scroll()
	camera.reset_physics_interpolation()
	camera.force_update_scroll()


func _reset_stage_secrets() -> void:
	_stage_oil_throws = 0
	_ny_1up_checked = false
	_paris_heart_unlocked = false
	_paris_comet_armed = false
	_paris_comet_spawned = false
	_delhi_sunset_active = false
	_tokyo_rabbit_pending = false


func load_stage(data: StageData) -> void:
	stage_data = data
	_paint_score_accum = 0
	_reset_stage_secrets()
	set_physics_process(true)

	if GameState.oil_count < GameState.STARTING_OIL:
		GameState.set_oil(GameState.STARTING_OIL)

	_clear_dynamic_entities()
	_load_stage_visuals_and_road(stage_data)
	_place_player_at_start()

	hud.set_score(GameState.score)
	hud.set_paint_progress(_painted_count, _total_paintable)
	hud.set_oil_count(GameState.oil_count)
	hud.set_balloons(GameState.balloons)
	hud.set_lives(GameState.lives)

	_begin_ready_countdown()


func apply_warp_destination(new_data: StageData) -> void:
	var preserved_facing: int = player_car.facing
	stage_data = new_data
	_paint_score_accum = 0
	_reset_stage_secrets()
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

	_apply_camera_zoom()
	skyline_backdrop.position = Vector2(camera.position.x * 0.5, 48.0)
	skyline_backdrop.reset_physics_interpolation()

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


func _activate_delhi_sunset() -> void:
	if _delhi_sunset_active:
		return
	_delhi_sunset_active = true
	var stage_meta := AssetManager.load_stage_cache(stage_data.stage_slug)
	if stage_meta.has("sunset_sky_color"):
		_stage_sky_color = Color.html(String(stage_meta["sunset_sky_color"]))
	sky_rect.color = _stage_sky_color
	var sun_tex := AssetManager.get_stage_texture(stage_data.stage_slug, "bg_skyline_sunset")
	if sun_tex != null:
		for sp in [skyline_left, skyline_center, skyline_right]:
			sp.texture = sun_tex


func _clear_dynamic_entities() -> void:
	_active_cat = null
	_active_crash = null
	for i in range(_police_slots.size()):
		_police_slots[i] = null
	for i in range(_oil_slots.size()):
		_oil_slots[i] = null
	for group in [projectiles_root, police_root, hazards_root, pickups_root, effects_root]:
		for child in group.get_children():
			child.queue_free()


func _reset_spawner_timers() -> void:
	_stage_clock = 0.0
	_oil_dist_accum = 0.0
	_oil_next_slot = 0
	_cat_next_time = CAT_FIRST_SPAWN
	_cat_linger_accum = 0.0
	_balloon_next_time = BALLOON_FIRST_SPAWN
	_tier_linger_time = 0.0
	_spike_repeat_timer = 0.0
	_last_player_tier = 0
	_tokyo_rabbit_pending = false


func _place_player_at_start() -> void:
	var start_x: float = _find_safe_start_x(0)
	player_car.setup_for_stage(
		start_x, 0, _tier_y_px, Callable(self, "has_road_at"), Callable(self, "paint_road_at")
	)
	camera.make_current()
	_apply_camera_zoom()

	skyline_backdrop.position = Vector2(camera.position.x * 0.5, 48.0)
	skyline_backdrop.reset_physics_interpolation()


func _show_respawn_player_card() -> void:
	_flow = StageFlow.RESPAWN_CARD
	input_adapter.enabled = false
	input_adapter.reset_inputs()
	_clear_dynamic_entities()
	hud.show_banner("")

	_respawn_card = PLAYER_CARD_SCENE.instantiate()
	add_child(_respawn_card)
	_respawn_card.setup_player_ready(1, 1.35)
	_respawn_card.finished.connect(_on_respawn_card_finished)


func _on_respawn_card_finished() -> void:
	if is_instance_valid(_respawn_card):
		_respawn_card.queue_free()
	_respawn_card = null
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
	_tier0_paintable = 0
	_tier0_painted = 0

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
				if t == 0:
					_tier0_paintable += 1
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


func _has_2tile_road_at(world_x: float, tier: int, dir: int) -> bool:
	return has_road_at(world_x, tier) and has_road_at(world_x + float(dir * TILE_SIZE), tier)


func paint_road_at(world_x: float, tier: int) -> void:
	if _flow != StageFlow.PLAYING or tier < 0 or tier >= _road_grid.size():
		return
	var wrapped_x: float = fposmod(world_x, WORLD_WIDTH_PX)
	var col: int = int(floorf(wrapped_x / float(TILE_SIZE))) & 127
	_try_paint_col(tier, col)


func _try_paint_col(tier: int, col: int) -> void:
	if _road_grid[tier][col] != 1:
		return
	_road_grid[tier][col] = 2
	_set_road_cell_all_copies(col, _tier_rows[tier], Vector2i(1, 0))
	_painted_count += 1
	if tier == 0:
		_tier0_painted += 1
	_paint_score_accum += 1
	if _paint_score_accum >= ROAD_SCORE_STEP:
		_paint_score_accum -= ROAD_SCORE_STEP
		GameState.add_score(100)
	hud.set_paint_progress(_painted_count, _total_paintable)
	if _painted_count >= _total_paintable:
		_trigger_stage_clear()


func _trigger_stage_clear() -> void:
	_flow = StageFlow.STAGE_CLEAR_HOLD
	_flow_emitted = false
	_flow_timer = 0.0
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
	for i in range(_police_slots.size()):
		_police_slots[i] = null
	for child in police_root.get_children():
		child.queue_free()
	cat.trigger_hit(player_car.facing)
	AudioManager.stop_bgm()
	AudioManager.play_bgm("bgm/cat_hit", true)


func _trigger_player_crash() -> void:
	_flow = StageFlow.CRASHING
	_flow_timer = 0.0
	input_adapter.enabled = false
	input_adapter.reset_inputs()

	var snap := player_car.get_current_frame_snapshot()
	player_car.set_crashed_hidden(true)

	for i in range(_police_slots.size()):
		_police_slots[i] = null
	for child in police_root.get_children():
		child.queue_free()

	AudioManager.stop_bgm()
	AudioManager.play_sfx("sfx/crash_noise")

	var exp_fx: CrashExplosion = CRASH_EXPLOSION_SCENE.instantiate()
	effects_root.add_child(exp_fx)
	exp_fx.hearts_phase_started.connect(_on_crash_hearts_started)
	exp_fx.setup(
		player_car.world_x,
		player_car.position.y,
		camera.position.x,
		snap.get("texture", null),
		bool(snap.get("flip_h", false))
	)
	_active_crash = exp_fx


func _on_crash_hearts_started() -> void:
	AudioManager.play_bgm("bgm/crash_jingle", true)


func _trigger_stage_warp() -> void:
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
	_flow = StageFlow.WARP_BONUS
	_flow_timer = 0.0
	_warp_chime_timer = 0.0
	sky_rect.color = Color(0, 0, 0, 1)
	skyline_backdrop.visible = false
	road_layer.visible = false
	player_car.set_parked_visual()

	var bonus_pts: int = maxi(1, GameState.oil_count) * 1000
	GameState.add_score(bonus_pts)
	hud.show_banner("WARP BONUS\nOIL x 1000\n%d POINTS" % bonus_pts)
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
	_cam_y = _compute_target_cam_y(_warp_y)
	camera.position = Vector2(raw_x, _cam_y)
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
		_show_respawn_player_card()
	else:
		set_physics_process(false)
		game_over_requested.emit()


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
			var despawn_off: float = _get_despawn_offset()
			if is_instance_valid(_active_cat):
				var still_visible: bool = _active_cat.step_cat(
					delta, camera.position.x, false, despawn_off
				)
				if not still_visible:
					_handle_player_life_lost()
			else:
				_handle_player_life_lost()

		StageFlow.CRASHING:
			_flow_timer += delta
			if is_instance_valid(_active_crash):
				var still_running: bool = _active_crash.step_explosion(
					delta, camera.position.x, false
				)
				if not still_running:
					_active_crash = null
					_handle_player_life_lost()
			elif _flow_timer >= CrashExplosion.TOTAL_DURATION:
				_handle_player_life_lost()

		StageFlow.RESPAWN_CARD:
			pass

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

		StageFlow.STAGE_CLEAR_HOLD:
			if not _flow_emitted:
				_flow_timer += delta
				if _flow_timer >= CLEAR_HOLD_BEFORE_BONUS_SEC:
					_flow_emitted = true
					set_physics_process(false)
					stage_completed.emit(stage_data)


func _step_playing(delta: float) -> void:
	_camera_wrapped_this_tick = false
	var inp := input_adapter.consume_state()
	player_car.step_physics(delta, inp)

	if player_car.is_driving_full_speed():
		GameState.add_drive_mileage(delta)

	var target_y: float = _compute_target_cam_y(player_car.position.y)
	_cam_y = lerpf(_cam_y, target_y, minf(1.0, delta * 9.0))
	camera.position = Vector2(player_car.world_x, _cam_y)
	skyline_backdrop.position = Vector2(camera.position.x * 0.5, 48.0)
	if _camera_wrapped_this_tick:
		camera.reset_physics_interpolation()
		skyline_backdrop.reset_physics_interpolation()

	var spawn_off: float = _get_spawn_offset()
	var despawn_off: float = _get_despawn_offset()
	var floor_y: float = _tier_y_px[_tier_y_px.size() - 1]

	_update_spawners(delta, spawn_off)
	_step_entities(delta, despawn_off, floor_y)
	_resolve_collisions()


func _update_spawners(delta: float, spawn_off: float) -> void:
	var prev_clock: float = _stage_clock
	_stage_clock += delta

	# 0. Track same-tier linger timer (resets when changing tier)
	if player_car.current_tier != _last_player_tier:
		_last_player_tier = player_car.current_tier
		_tier_linger_time = 0.0
		_spike_repeat_timer = 0.0
		_cat_linger_accum = 0.0
	elif not player_car.is_airborne():
		_tier_linger_time = minf(34.2, _tier_linger_time + delta)

	# 1. Police Cars — strict phase-crossing staggered 4-slot clock after 3.0s grace period
	if _stage_clock >= POLICE_GRACE_PERIOD:
		var prev_pt: float = prev_clock - POLICE_GRACE_PERIOD
		var cur_pt: float = _stage_clock - POLICE_GRACE_PERIOD
		var prev_cycle: int = int(floorf(maxf(0.0, prev_pt) / POLICE_CYCLE_SEC))
		var cur_cycle: int = int(floorf(cur_pt / POLICE_CYCLE_SEC))
		var prev_phase: float = fposmod(maxf(0.0, prev_pt), POLICE_CYCLE_SEC)
		var cur_phase: float = fposmod(cur_pt, POLICE_CYCLE_SEC)
		var mileage_tier: int = GameState.get_mileage_tier()

		for slot in range(4):
			if is_instance_valid(_police_slots[slot]):
				continue
			_police_slots[slot] = null

			var target_phase: float = POLICE_SLOT_PHASES[slot]
			var crossed: bool = false
			if prev_pt < 0.0:
				crossed = (target_phase <= cur_phase)
			elif cur_cycle == prev_cycle:
				crossed = (prev_phase < target_phase and cur_phase >= target_phase)
			else:
				crossed = (prev_phase < target_phase or cur_phase >= target_phase)

			if not crossed:
				continue

			if slot == 3:
				var linger_unlocked: bool = _tier_linger_time >= SPIKE_LINGER_THRESHOLD
				var mileage_unlocked: bool = mileage_tier >= 12 and (cur_cycle & 1) == 1
				if not linger_unlocked and not mileage_unlocked:
					continue

			var is_oncoming: bool = false
			match slot:
				0:
					is_oncoming = (mileage_tier >= 23)
				1:
					is_oncoming = (mileage_tier >= 35)
				2:
					is_oncoming = false
				3:
					is_oncoming = true
			_spawn_police_car(slot, is_oncoming, spawn_off)

	# 2. Oil Can Pickups — distance-based 2 alternating slots
	_oil_dist_accum += absf(player_car.vel_x) * delta
	if _oil_dist_accum >= OIL_SPAWN_DISTANCE_PX:
		_oil_dist_accum -= OIL_SPAWN_DISTANCE_PX
		var slot: int = _oil_next_slot
		_oil_next_slot = 1 - _oil_next_slot
		if not is_instance_valid(_oil_slots[slot]):
			_oil_slots[slot] = null
			_spawn_oil_pickup(slot, spawn_off)

	# 3. Balloons (including Paris Heart Balloon secret)
	if stage_data.stage_index == 2 and _paris_heart_unlocked:
		if _count_children_of_type(pickups_root, BalloonPickup) < 1:
			_spawn_balloon_pickup(spawn_off, "objects/secret_paris_heart")
	elif _stage_clock >= _balloon_next_time:
		_balloon_next_time += BALLOON_REPEAT_SPAWN
		if _count_children_of_type(pickups_root, BalloonPickup) < 1:
			_spawn_balloon_pickup(spawn_off)

	# 4. Cats — steady stage clock + strict 2-tile road check
	var has_active_cat: bool = _count_children_of_type(hazards_root, CatHazard) > 0
	if _tier_linger_time >= CAT_LINGER_THRESHOLD:
		_cat_linger_accum += delta
		if _cat_linger_accum >= CAT_LINGER_INTERVAL:
			_cat_linger_accum -= CAT_LINGER_INTERVAL
			if not has_active_cat:
				_spawn_cat_hazard(spawn_off, true)
	else:
		_cat_linger_accum = 0.0
	if _stage_clock >= _cat_next_time:
		_cat_next_time += CAT_NORMAL_INTERVAL
		if _tier_linger_time < CAT_LINGER_THRESHOLD and not has_active_cat:
			_spawn_cat_hazard(spawn_off, false)

	# 5. Road Spikes — unlocks after 17.07s lingering on same tier
	if _tier_linger_time >= SPIKE_LINGER_THRESHOLD:
		_spike_repeat_timer -= delta
		if _spike_repeat_timer <= 0.0 and _count_children_of_type(hazards_root, RoadSpike) < 2:
			_spawn_road_spike()
			_spike_repeat_timer = SPIKE_REPEAT_INTERVAL

	# 6. Stage Secrets (NY 1UP, Paris Comet, Tokyo Rabbit)
	_update_stage_secrets(spawn_off)


func _update_stage_secrets(spawn_off: float) -> void:
	if _count_children_of_type(pickups_root, StageSecret) > 0:
		return

	match stage_data.stage_index:
		0:
			# New York Secret: 10th oil throw near skyline wrap (bg_scroll_x >= 472) -> Secret 1UP
			if not _ny_1up_checked and _stage_oil_throws >= 10:
				_ny_1up_checked = true
				if _get_bg_scroll_x() >= 472.0:
					_spawn_stage_secret(
						StageSecret.SecretKind.NY_1UP, -spawn_off, _tier_y_px[0] - 24.0
					)
		2:
			# Paris Secret: Tier 0 100% painted + 18 oil + turnaround fire armed -> Comet
			if _paris_comet_armed and not _paris_comet_spawned:
				if (
					_tier0_paintable > 0
					and _tier0_painted >= _tier0_paintable
					and GameState.oil_count == 18
				):
					_paris_comet_armed = false
					_paris_comet_spawned = true
					_spawn_stage_secret(
						StageSecret.SecretKind.PARIS_COMET, spawn_off, _tier_y_px[0]
					)
		5:
			# Tokyo Secret: jumped cleanly over a road spike -> Flying Rabbit
			if _tokyo_rabbit_pending:
				_tokyo_rabbit_pending = false
				_spawn_stage_secret(
					StageSecret.SecretKind.TOKYO_RABBIT, spawn_off, _tier_y_px[0] - 32.0
				)


func _spawn_stage_secret(
	kind: StageSecret.SecretKind, spawn_offset_x: float, start_y: float
) -> void:
	var sec: StageSecret = STAGE_SECRET_SCENE.instantiate()
	pickups_root.add_child(sec)
	sec.setup(kind, spawn_offset_x, start_y, camera.position.x)


func _count_children_of_type(parent: Node, script_type: Variant) -> int:
	var n: int = 0
	for child in parent.get_children():
		if is_instance_of(child, script_type):
			n += 1
	return n


func _spawn_police_car(slot: int, is_oncoming: bool, spawn_off: float) -> void:
	var spawn_wx: float = fposmod(
		camera.position.x + float(player_car.facing) * spawn_off, WORLD_WIDTH_PX
	)
	var pair: Array = POLICE_TIER_PAIRS[clampi(
		player_car.current_tier, 0, POLICE_TIER_PAIRS.size() - 1
	)]
	var spawn_tier: int = int(pair[_rng.randi() & 1])
	var move_dir: int = -player_car.facing if is_oncoming else player_car.facing
	var drive_speed: float = POLICE_ONCOMING_SPEED if is_oncoming else POLICE_SAME_DIR_SPEED

	var cop: PoliceCar = POLICE_CAR_SCENE.instantiate()
	police_root.add_child(cop)
	cop.setup(
		slot,
		stage_data.police_variant,
		spawn_wx,
		spawn_tier,
		_tier_y_px,
		move_dir,
		drive_speed,
		Callable(self, "has_road_at"),
		camera.position.x
	)
	_police_slots[slot] = cop


func _spawn_oil_pickup(slot: int, spawn_off: float) -> void:
	var spawn_wx: float = fposmod(
		camera.position.x + float(player_car.facing) * spawn_off, WORLD_WIDTH_PX
	)
	var tier: int = _rng.randi_range(0, _tier_y_px.size() - 1)
	if not _has_2tile_road_at(spawn_wx, tier, player_car.facing):
		tier = _tier_y_px.size() - 1

	var pickup: OilPickup = OIL_PICKUP_SCENE.instantiate()
	pickups_root.add_child(pickup)
	pickup.setup(slot, spawn_wx, tier, _tier_y_px[tier], camera.position.x)
	_oil_slots[slot] = pickup


func _spawn_balloon_pickup(spawn_off: float, sprite_key: String = "objects/balloon") -> void:
	var side: int = 1 if (_rng.randi() & 1) == 0 else -1
	var spawn_wx: float = fposmod(camera.position.x + float(side) * spawn_off, WORLD_WIDTH_PX)
	var tier: int = _rng.randi_range(0, _tier_y_px.size() - 1)

	var bal: BalloonPickup = BALLOON_PICKUP_SCENE.instantiate()
	pickups_root.add_child(bal)
	bal.setup(spawn_wx, tier, _tier_y_px[tier], -side, camera.position.x, sprite_key)


func _spawn_cat_hazard(spawn_off: float, force_player_tier: bool) -> void:
	var spawn_wx: float = fposmod(
		camera.position.x + float(player_car.facing) * spawn_off, WORLD_WIDTH_PX
	)
	var tier: int = (
		player_car.current_tier if force_player_tier else _rng.randi_range(0, _tier_y_px.size() - 1)
	)
	if not _has_2tile_road_at(spawn_wx, tier, player_car.facing):
		return

	var cat: CatHazard = CAT_HAZARD_SCENE.instantiate()
	hazards_root.add_child(cat)
	cat.setup(spawn_wx, tier, _tier_y_px[tier], camera.position.x)


func _spawn_road_spike() -> void:
	var tier: int = player_car.current_tier
	var lead_dist: float = minf(_get_visible_half_w() - 16.0, 128.0)
	var spawn_wx: float = fposmod(
		player_car.world_x + float(player_car.facing) * lead_dist, WORLD_WIDTH_PX
	)
	if not _has_2tile_road_at(spawn_wx, tier, player_car.facing):
		return

	var spike: RoadSpike = ROAD_SPIKE_SCENE.instantiate()
	hazards_root.add_child(spike)
	spike.jumped_over.connect(_on_spike_jumped_over)
	spike.setup(spawn_wx, tier, _tier_y_px[tier], camera.position.x)


func _on_spike_jumped_over(_spike: RoadSpike) -> void:
	_tier_linger_time = 0.0
	_spike_repeat_timer = 0.0
	_cat_linger_accum = 0.0
	if stage_data.stage_index == 5:
		_tokyo_rabbit_pending = true


func _step_entities(delta: float, despawn_off: float, floor_y: float) -> void:
	var cam_x: float = camera.position.x
	var p_wx: float = player_car.world_x
	var p_y: float = player_car.position.y
	var p_air: bool = player_car.is_airborne()
	var vis_half_w: float = _get_visible_half_w()

	for child in projectiles_root.get_children():
		if child is OilCan:
			child.step_projectile(delta, cam_x, _camera_wrapped_this_tick, vis_half_w, floor_y)

	for child in police_root.get_children():
		if child is PoliceCar:
			var alive: bool = child.step_police(
				delta, cam_x, _camera_wrapped_this_tick, despawn_off
			)
			if not alive and child.slot_index >= 0 and child.slot_index < _police_slots.size():
				if _police_slots[child.slot_index] == child:
					_police_slots[child.slot_index] = null

	for child in pickups_root.get_children():
		if child is OilPickup:
			var oil_alive: bool = child.step_pickup(
				delta, cam_x, _camera_wrapped_this_tick, despawn_off
			)
			if not oil_alive and child.slot_index >= 0 and child.slot_index < _oil_slots.size():
				if _oil_slots[child.slot_index] == child:
					_oil_slots[child.slot_index] = null
		elif child is BalloonPickup:
			child.step_balloon(delta, cam_x, _camera_wrapped_this_tick, despawn_off)
		elif child is StageSecret:
			child.step_secret(delta, cam_x, _camera_wrapped_this_tick, despawn_off)

	for child in hazards_root.get_children():
		if child is CatHazard:
			child.step_cat(delta, cam_x, _camera_wrapped_this_tick, despawn_off)
		elif child is RoadSpike:
			child.step_spike(delta, cam_x, _camera_wrapped_this_tick, despawn_off, p_wx, p_y, p_air)

	for child in effects_root.get_children():
		if child is ScorePopup:
			child.step_popup(delta, cam_x, _camera_wrapped_this_tick)


func _collect_balloon_like_reward(wx: float, pop_y: float, allow_london_chain: bool) -> bool:
	AudioManager.play_sfx("sfx/balloon")
	GameState.add_score(BALLOON_PICKUP_SCORE)
	var count: int = GameState.add_balloon()
	if count >= GameState.BALLOONS_FOR_WARP:
		_trigger_stage_warp()
		return true
	_spawn_score_popup(wx, pop_y, 0)
	# London Secret: collecting a balloon with exactly 11 oil cans spawns another immediately
	if allow_london_chain and stage_data.stage_index == 1 and GameState.oil_count == 11:
		_spawn_balloon_pickup(_get_spawn_offset())
	return false


func _resolve_collisions() -> void:
	var p_wx: float = player_car.world_x
	var p_y: float = player_car.position.y
	var p_center_y: float = p_y - 8.0

	for child in pickups_root.get_children():
		if child is OilPickup and child.overlaps_player(p_wx, p_y):
			if (
				child.slot_index >= 0
				and child.slot_index < _oil_slots.size()
				and _oil_slots[child.slot_index] == child
			):
				_oil_slots[child.slot_index] = null
			child.collect()
			GameState.add_oil(1)
			GameState.add_score(OIL_PICKUP_SCORE)
			AudioManager.play_sfx("sfx/oil_pickup")
		elif child is BalloonPickup and child.overlaps_player(p_wx, p_y):
			child.collect()
			if _collect_balloon_like_reward(child.world_x, child.float_y - 16.0, true):
				return
		elif child is StageSecret and child.overlaps_player(p_wx, p_y):
			var sec_kind: StageSecret.SecretKind = child.kind
			var sec_wx: float = child.world_x
			var sec_y: float = child.cur_y
			child.collect()
			if sec_kind == StageSecret.SecretKind.NY_1UP:
				GameState.add_life(1)
			elif sec_kind == StageSecret.SecretKind.TOKYO_RABBIT:
				if _collect_balloon_like_reward(sec_wx, sec_y - 16.0, false):
					return

	for child in hazards_root.get_children():
		if child is CatHazard and child.overlaps_player(p_wx, p_y):
			_trigger_cat_hit(child)
			return
		elif child is RoadSpike and child.overlaps_player(p_wx, p_y):
			_trigger_player_crash()
			return

	var cops: Array[PoliceCar] = []
	for child in police_root.get_children():
		if child is PoliceCar:
			cops.append(child)

	for proj in projectiles_root.get_children():
		if not (proj is OilCan) or not proj.is_active():
			continue
		for cop in cops:
			if (
				cop.state == PoliceCar.PoliceState.DRIVING
				and cop.overlaps_point(proj.world_x, proj.position.y, 14.0, 10.0)
			):
				proj.consume()
				cop.stun_by_oil(player_car.facing)
				GameState.add_score(OIL_STUN_SCORE)
				AudioManager.play_sfx("sfx/police_stun")
				break

	for flyer in cops:
		if flyer.state != PoliceCar.PoliceState.KNOCKED_OFF:
			continue
		for target in cops:
			if target == flyer or target.state != PoliceCar.PoliceState.STUNNED:
				continue
			if target.overlaps_point(flyer.world_x, flyer.road_y - 8.0, 18.0, 11.0):
				target.knock_off(flyer.facing)
				GameState.add_score(CHAIN_KNOCK_SCORE)
				AudioManager.play_sfx("sfx/police_ram")
				_spawn_score_popup(target.world_x, target.road_y - 20.0, 4)

	for cop in cops:
		if not cop.overlaps_point(p_wx, p_center_y, 14.0, 8.0):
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


func _spawn_oil_projectile(
	wx: float, fire_y: float, dir: int, air_mode: int, player_vx: float
) -> bool:
	if projectiles_root.get_child_count() >= MAX_ACTIVE_OIL:
		return false
	if not GameState.consume_oil():
		return false
	_stage_oil_throws += 1
	AudioManager.play_sfx("sfx/oil_throw")

	var oil: OilCan = OIL_CAN_SCENE.instantiate()
	projectiles_root.add_child(oil)
	oil.launch(
		wx,
		fire_y,
		dir,
		air_mode,
		player_vx,
		camera.position.x,
		_tier_y_px,
		Callable(self, "has_road_at")
	)
	return true


func _on_player_oil_fired(
	wx: float, fire_y: float, facing: int, air_mode: int, player_vx: float
) -> void:
	_spawn_oil_projectile(wx, fire_y, facing, air_mode, player_vx)


func _on_player_turnaround_fire(wx: float, fire_y: float) -> void:
	# Mid-turnaround secret hooks + dual oil shot
	if stage_data.stage_index == 2:
		if GameState.oil_count == 0:
			_paris_heart_unlocked = true
		if not _paris_comet_spawned:
			_paris_comet_armed = true
	elif stage_data.stage_index == 4 and not _delhi_sunset_active:
		var bg_x: float = _get_bg_scroll_x()
		if bg_x >= 304.0 and bg_x <= 336.0:
			_activate_delhi_sunset()

	if projectiles_root.get_child_count() == 0 and GameState.oil_count > 0:
		_spawn_oil_projectile(wx + 6.0, fire_y, 1, 0, 0.0)
		_spawn_oil_projectile(wx - 6.0, fire_y, -1, 0, 0.0)


func _on_score_changed(new_score: int, _high_score: int) -> void:
	hud.set_score(new_score)


func _on_lives_changed(new_lives: int) -> void:
	hud.set_lives(new_lives)


func _on_oil_changed(new_oil: int) -> void:
	hud.set_oil_count(new_oil)


func _on_balloons_changed(new_balloons: int) -> void:
	hud.set_balloons(new_balloons)
