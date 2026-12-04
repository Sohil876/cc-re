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
const SCORE_POPUP_SCENE := preload("res://src/entities/fx/score_popup.tscn")
const CRASH_EXPLOSION_SCENE := preload("res://src/entities/fx/crash_explosion.tscn")
const PAUSE_MENU_SCENE := preload("res://src/ui/menus/pause_menu.tscn")
const PLAYER_CARD_SCENE := preload("res://src/ui/intermission/player_card.tscn")

const MAX_ACTIVE_OIL: int = 2
const READY_STEPS: int = 30
const READY_STEP_TIME: float = 0.06
const CLEAR_HOLD_BEFORE_BONUS_SEC: float = 1.65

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

@export var stage_data: StageData = preload("res://src/data/stages/01_new_york.tres")

@onready var sky_rect: ColorRect = $SkyLayer/SkyRect
@onready var skyline_backdrop: Node2D = $SkylineBackdrop
@onready var skyline_left: Sprite2D = $SkylineBackdrop/TileLeft
@onready var skyline_center: Sprite2D = $SkylineBackdrop/TileCenter
@onready var skyline_right: Sprite2D = $SkylineBackdrop/TileRight
@onready var road_map: HighwayRoadMap = $RoadLayer
@onready var spawner: StageSpawner = $StageSpawner
@onready var pickups_root: Node2D = $Entities/Pickups
@onready var hazards_root: Node2D = $Entities/Hazards
@onready var police_root: Node2D = $Entities/PoliceCars
@onready var player_car: PlayerCar = $Entities/PlayerCar
@onready var projectiles_root: Node2D = $Entities/Projectiles
@onready var effects_root: Node2D = $Entities/Effects
@onready var camera: Camera2D = $Camera2D
@onready var input_adapter: InputAdapter = $InputAdapter
@onready var hud: GameplayHud = $GameplayHud

var _stage_sky_color: Color = Color(0, 0.118, 0.455, 1)
var _flow: StageFlow = StageFlow.READY
var _flow_timer: float = 0.0
var _flow_emitted: bool = false
var _warp_y: float = 72.0
var _cam_y: float = 120.0
var _warp_chime_timer: float = 0.0

var _ready_value: int = READY_STEPS
var _ready_accum: float = 0.0
var _camera_wrapped_this_tick: bool = false

var _active_cat: CatHazard = null
var _active_crash: CrashExplosion = null
var _pause_menu: PauseMenu = null
var _respawn_card: PlayerCard = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	spawner.setup(road_map, player_car, camera, pickups_root, hazards_root, police_root)
	spawner.sunset_secret_triggered.connect(_activate_delhi_sunset)

	road_map.paint_progress_changed.connect(_on_paint_progress_changed)
	road_map.all_roads_painted.connect(_trigger_stage_clear)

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


func handle_back() -> void:
	if is_instance_valid(_pause_menu):
		_pause_menu.handle_back()
	elif _flow == StageFlow.PLAYING:
		_open_pause_menu()


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_pause_menu):
		return
	if event.is_action_pressed("pause") and _flow == StageFlow.PLAYING:
		get_viewport().set_input_as_handled()
		_open_pause_menu()


func _set_input_active(active: bool) -> void:
	input_adapter.reset_inputs()
	input_adapter.enabled = active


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
	return minf(_get_visible_half_w() + 18.0, HighwayMath.HALF_WORLD_WIDTH - 48.0)


func _get_despawn_offset() -> float:
	return minf(_get_visible_half_w() + 36.0, HighwayMath.HALF_WORLD_WIDTH - 16.0)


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
	camera.reset_physics_interpolation()
	camera.force_update_scroll()


func load_stage(data: StageData) -> void:
	stage_data = data
	set_physics_process(true)

	if GameState.oil_count < GameState.STARTING_OIL:
		GameState.set_oil(GameState.STARTING_OIL)

	_clear_dynamic_entities()
	spawner.reset_for_stage(stage_data)
	_load_stage_visuals_and_road(stage_data)
	_place_player_at_start()

	hud.set_score(GameState.score)
	hud.set_paint_progress(road_map.painted_count, road_map.total_paintable)
	hud.set_oil_count(GameState.oil_count)
	hud.set_balloons(GameState.balloons)
	hud.set_lives(GameState.lives)

	_begin_ready_countdown()


func apply_warp_destination(new_data: StageData) -> void:
	var preserved_facing: int = player_car.facing
	stage_data = new_data
	_clear_dynamic_entities()
	spawner.reset_for_stage(stage_data)
	_load_stage_visuals_and_road(stage_data)

	sky_rect.color = _stage_sky_color
	skyline_backdrop.visible = true
	road_map.visible = true

	var safe_x: float = road_map.find_safe_start_x(0)
	player_car.setup_for_stage(
		safe_x,
		0,
		road_map.tier_y_px,
		Callable(road_map, "has_road_at"),
		Callable(self, "_on_player_paint_road")
	)
	player_car.facing = preserved_facing
	player_car.vel_x = float(preserved_facing) * player_car.physics.cruise_speed
	player_car.set_parked_visual()
	_warp_y = road_map.tier_y_px[0]

	_apply_camera_zoom()
	skyline_backdrop.position = Vector2(camera.position.x * 0.5, 48.0)
	skyline_backdrop.reset_physics_interpolation()

	hud.set_paint_progress(road_map.painted_count, road_map.total_paintable)
	hud.show_banner("")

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
	road_map.visible = true

	var bg_tex := AssetManager.get_stage_texture(data.stage_slug, "bg_skyline")
	for sp in [skyline_left, skyline_center, skyline_right]:
		sp.texture = bg_tex
		sp.texture_filter = filter_mode

	road_map.load_stage_road(data.stage_slug, data.road_layout_index, filter_mode)


func _activate_delhi_sunset() -> void:
	var stage_meta := AssetManager.load_stage_cache(stage_data.stage_slug)
	if stage_meta.has("sunset_sky_color"):
		_stage_sky_color = Color.html(String(stage_meta["sunset_sky_color"]))
	sky_rect.color = _stage_sky_color
	var sun_tex := AssetManager.get_stage_texture(stage_data.stage_slug, "bg_skyline_sunset")
	if sun_tex != null:
		for sp in [skyline_left, skyline_center, skyline_right]:
			sp.texture = sun_tex


func _clear_police() -> void:
	spawner.clear_police_slots()
	for child in police_root.get_children():
		child.queue_free()


func _clear_dynamic_entities() -> void:
	_active_cat = null
	_active_crash = null
	spawner.clear_all_slots()
	for group in [projectiles_root, police_root, hazards_root, pickups_root, effects_root]:
		for child in group.get_children():
			child.queue_free()


func _place_player_at_start() -> void:
	var start_x: float = road_map.find_safe_start_x(0)
	player_car.setup_for_stage(
		start_x,
		0,
		road_map.tier_y_px,
		Callable(road_map, "has_road_at"),
		Callable(self, "_on_player_paint_road")
	)
	camera.make_current()
	_apply_camera_zoom()

	skyline_backdrop.position = Vector2(camera.position.x * 0.5, 48.0)
	skyline_backdrop.reset_physics_interpolation()


func _on_player_paint_road(world_x: float, tier: int) -> void:
	if _flow == StageFlow.PLAYING:
		road_map.paint_road_at(world_x, tier)


func _on_paint_progress_changed(painted: int, total: int) -> void:
	hud.set_paint_progress(painted, total)


func _show_respawn_player_card() -> void:
	_flow = StageFlow.RESPAWN_CARD
	_set_input_active(false)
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
	road_map.visible = true
	_place_player_at_start()
	_begin_ready_countdown()


func _begin_ready_countdown() -> void:
	AudioManager.stop_bgm()
	_flow = StageFlow.READY
	_flow_emitted = false
	_ready_value = READY_STEPS
	_ready_accum = 0.0
	spawner.reset_timers()
	_set_input_active(false)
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
	_set_input_active(true)
	AudioManager.play_sfx("sfx/stage_start")
	AudioManager.play_bgm(stage_data.bgm_key, true)


func _trigger_stage_clear() -> void:
	_flow = StageFlow.STAGE_CLEAR_HOLD
	_flow_emitted = false
	_flow_timer = 0.0
	_set_input_active(false)
	player_car.set_parked_visual()
	hud.show_banner("STAGE CLEAR!")
	AudioManager.play_bgm("bgm/stage_clear", true)


func _trigger_cat_hit(cat: CatHazard) -> void:
	_flow = StageFlow.CAT_HIT
	_active_cat = cat
	_set_input_active(false)
	player_car.set_parked_visual()
	_clear_police()
	cat.trigger_hit(player_car.facing)
	AudioManager.stop_bgm()
	AudioManager.play_bgm("bgm/cat_hit", true)


func _trigger_player_crash() -> void:
	_flow = StageFlow.CRASHING
	_flow_timer = 0.0
	_set_input_active(false)

	var snap := player_car.get_current_frame_snapshot()
	player_car.set_crashed_hidden(true)
	_clear_police()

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
	_set_input_active(false)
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
	road_map.visible = false
	player_car.set_parked_visual()

	var bonus_pts: int = maxi(1, GameState.oil_count) * 1000
	GameState.add_score(bonus_pts)
	hud.show_banner("WARP BONUS\nOIL x 1000\n%d POINTS" % bonus_pts)
	AudioManager.play_sfx("sfx/warp_pulse")


func _step_warp_scroll(delta: float, speed_px_per_sec: float) -> void:
	var dir: float = float(player_car.facing)
	var raw_x: float = player_car.world_x + dir * speed_px_per_sec * delta
	var wrapped: bool = false
	if raw_x >= HighwayMath.WORLD_WIDTH:
		raw_x -= HighwayMath.WORLD_WIDTH
		wrapped = true
	elif raw_x < 0.0:
		raw_x += HighwayMath.WORLD_WIDTH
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
				_set_input_active(true)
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
	var vis_half_w: float = _get_visible_half_w()

	spawner.step(delta, spawn_off, vis_half_w, _get_bg_scroll_x())
	_step_entities(delta, despawn_off, vis_half_w, road_map.get_floor_y())
	_resolve_collisions()


func _step_entities(delta: float, despawn_off: float, vis_half_w: float, floor_y: float) -> void:
	var cam_x: float = camera.position.x
	var p_wx: float = player_car.world_x
	var p_y: float = player_car.position.y
	var p_air: bool = player_car.is_airborne()

	for child in projectiles_root.get_children():
		if child is OilCan:
			child.step_projectile(delta, cam_x, _camera_wrapped_this_tick, vis_half_w, floor_y)

	for child in police_root.get_children():
		if child is PoliceCar:
			var alive: bool = child.step_police(
				delta, cam_x, _camera_wrapped_this_tick, despawn_off
			)
			if not alive:
				spawner.release_police_slot(child)

	for child in pickups_root.get_children():
		if child is OilPickup:
			var oil_alive: bool = child.step_pickup(
				delta, cam_x, _camera_wrapped_this_tick, despawn_off
			)
			if not oil_alive:
				spawner.release_oil_slot(child)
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
	spawner.notify_balloon_collected(allow_london_chain, _get_spawn_offset())
	return false


func _resolve_collisions() -> void:
	var p_wx: float = player_car.world_x
	var p_y: float = player_car.position.y
	var p_center_y: float = p_y - 8.0

	for child in pickups_root.get_children():
		if child is OilPickup and child.overlaps_player(p_wx, p_y):
			spawner.release_oil_slot(child)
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

			if spawner.is_frankfurt_secret_active():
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
	spawner.notify_oil_thrown()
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
		road_map.tier_y_px,
		Callable(road_map, "has_road_at")
	)
	return true


func _on_player_oil_fired(
	wx: float, fire_y: float, facing: int, air_mode: int, player_vx: float
) -> void:
	_spawn_oil_projectile(wx, fire_y, facing, air_mode, player_vx)


func _on_player_turnaround_fire(wx: float, fire_y: float) -> void:
	spawner.notify_turnaround_fire(_get_bg_scroll_x())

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
