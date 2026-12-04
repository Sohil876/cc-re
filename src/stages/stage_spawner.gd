class_name StageSpawner
extends Node

signal sunset_secret_triggered

const POLICE_CAR_SCENE := preload("res://src/entities/police/police_car.tscn")
const OIL_PICKUP_SCENE := preload("res://src/entities/pickups/oil_pickup.tscn")
const BALLOON_PICKUP_SCENE := preload("res://src/entities/pickups/balloon_pickup.tscn")
const STAGE_SECRET_SCENE := preload("res://src/entities/pickups/stage_secret.tscn")
const CAT_HAZARD_SCENE := preload("res://src/entities/hazards/cat_hazard.tscn")
const ROAD_SPIKE_SCENE := preload("res://src/entities/hazards/road_spike.tscn")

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

var _road_map: HighwayRoadMap
var _player_car: PlayerCar
var _camera: Camera2D
var _pickups_root: Node2D
var _hazards_root: Node2D
var _police_root: Node2D
var _stage_data: StageData
var _rng := RandomNumberGenerator.new()

# Clocks & slots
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

# Stage secret state (persists across respawns within the same stage)
var _stage_oil_throws: int = 0
var _ny_1up_checked: bool = false
var _paris_heart_unlocked: bool = false
var _paris_comet_armed: bool = false
var _paris_comet_spawned: bool = false
var _delhi_sunset_active: bool = false
var _tokyo_rabbit_pending: bool = false


func _ready() -> void:
	_rng.randomize()


func setup(
	road_map: HighwayRoadMap,
	player_car: PlayerCar,
	camera: Camera2D,
	pickups_root: Node2D,
	hazards_root: Node2D,
	police_root: Node2D
) -> void:
	_road_map = road_map
	_player_car = player_car
	_camera = camera
	_pickups_root = pickups_root
	_hazards_root = hazards_root
	_police_root = police_root


func reset_for_stage(data: StageData) -> void:
	_stage_data = data
	_stage_oil_throws = 0
	_ny_1up_checked = false
	_paris_heart_unlocked = false
	_paris_comet_armed = false
	_paris_comet_spawned = false
	_delhi_sunset_active = false
	_tokyo_rabbit_pending = false
	clear_all_slots()
	reset_timers()


func reset_timers() -> void:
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


func clear_police_slots() -> void:
	for i in range(_police_slots.size()):
		_police_slots[i] = null


func clear_all_slots() -> void:
	clear_police_slots()
	for i in range(_oil_slots.size()):
		_oil_slots[i] = null


func release_police_slot(cop: PoliceCar) -> void:
	if cop.slot_index >= 0 and cop.slot_index < _police_slots.size():
		if _police_slots[cop.slot_index] == cop:
			_police_slots[cop.slot_index] = null


func release_oil_slot(pickup: OilPickup) -> void:
	if pickup.slot_index >= 0 and pickup.slot_index < _oil_slots.size():
		if _oil_slots[pickup.slot_index] == pickup:
			_oil_slots[pickup.slot_index] = null


func notify_oil_thrown() -> void:
	_stage_oil_throws += 1


func notify_turnaround_fire(bg_scroll_x: float) -> void:
	if _stage_data == null:
		return
	if _stage_data.secret_id == "paris_comet":
		if GameState.oil_count == 0:
			_paris_heart_unlocked = true
		if not _paris_comet_spawned:
			_paris_comet_armed = true
	elif _stage_data.has_sunset_secret and not _delhi_sunset_active:
		if bg_scroll_x >= 304.0 and bg_scroll_x <= 336.0:
			_delhi_sunset_active = true
			sunset_secret_triggered.emit()


func notify_balloon_collected(allow_london_chain: bool, spawn_off: float) -> void:
	# London Secret: collecting a balloon with exactly 11 oil cans spawns another immediately
	if (
		allow_london_chain
		and _stage_data != null
		and _stage_data.secret_id == "london_balloon"
		and GameState.oil_count == 11
	):
		_spawn_balloon_pickup(spawn_off)


func is_frankfurt_secret_active() -> bool:
	return (
		_stage_data != null
		and _stage_data.secret_id == "frankfurt_9900"
		and GameState.oil_count >= 29
		and GameState.oil_count <= 31
	)


func step(delta: float, spawn_off: float, vis_half_w: float, bg_scroll_x: float) -> void:
	var prev_clock: float = _stage_clock
	_stage_clock += delta

	# 0. Track same-tier linger timer (resets when changing tier)
	if _player_car.current_tier != _last_player_tier:
		_last_player_tier = _player_car.current_tier
		_tier_linger_time = 0.0
		_spike_repeat_timer = 0.0
		_cat_linger_accum = 0.0
	elif not _player_car.is_airborne():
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
	_oil_dist_accum += absf(_player_car.vel_x) * delta
	if _oil_dist_accum >= OIL_SPAWN_DISTANCE_PX:
		_oil_dist_accum -= OIL_SPAWN_DISTANCE_PX
		var slot: int = _oil_next_slot
		_oil_next_slot = 1 - _oil_next_slot
		if not is_instance_valid(_oil_slots[slot]):
			_oil_slots[slot] = null
			_spawn_oil_pickup(slot, spawn_off)

	# 3. Balloons (including Paris Heart Balloon secret)
	if _stage_data.secret_id == "paris_comet" and _paris_heart_unlocked:
		if _count_children_of_type(_pickups_root, BalloonPickup) < 1:
			_spawn_balloon_pickup(spawn_off, "objects/secret_paris_heart")
	elif _stage_clock >= _balloon_next_time:
		_balloon_next_time += BALLOON_REPEAT_SPAWN
		if _count_children_of_type(_pickups_root, BalloonPickup) < 1:
			_spawn_balloon_pickup(spawn_off)

	# 4. Cats — steady stage clock + strict 2-tile road check
	var has_active_cat: bool = _count_children_of_type(_hazards_root, CatHazard) > 0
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
		if _spike_repeat_timer <= 0.0 and _count_children_of_type(_hazards_root, RoadSpike) < 2:
			_spawn_road_spike(vis_half_w)
			_spike_repeat_timer = SPIKE_REPEAT_INTERVAL

	# 6. Stage Secrets (NY 1UP, Paris Comet, Tokyo Rabbit)
	_update_stage_secrets(spawn_off, bg_scroll_x)


func _update_stage_secrets(spawn_off: float, bg_scroll_x: float) -> void:
	if _count_children_of_type(_pickups_root, StageSecret) > 0:
		return

	match _stage_data.secret_id:
		"ny_1up":
			# New York Secret: 10th oil throw near skyline wrap (bg_scroll_x >= 472) -> Secret 1UP
			if not _ny_1up_checked and _stage_oil_throws >= 10:
				_ny_1up_checked = true
				if bg_scroll_x >= 472.0:
					_spawn_stage_secret(
						StageSecret.SecretKind.NY_1UP, -spawn_off, _road_map.tier_y_px[0] - 24.0
					)
		"paris_comet":
			# Paris Secret: Tier 0 100% painted + 18 oil + turnaround fire armed -> Comet
			if _paris_comet_armed and not _paris_comet_spawned:
				if _road_map.is_tier0_complete() and GameState.oil_count == 18:
					_paris_comet_armed = false
					_paris_comet_spawned = true
					_spawn_stage_secret(
						StageSecret.SecretKind.PARIS_COMET, spawn_off, _road_map.tier_y_px[0]
					)
		"tokyo_rabbit":
			# Tokyo Secret: jumped cleanly over a road spike -> Flying Rabbit
			if _tokyo_rabbit_pending:
				_tokyo_rabbit_pending = false
				_spawn_stage_secret(
					StageSecret.SecretKind.TOKYO_RABBIT, spawn_off, _road_map.tier_y_px[0] - 32.0
				)


func _spawn_stage_secret(
	kind: StageSecret.SecretKind, spawn_offset_x: float, start_y: float
) -> void:
	var sec: StageSecret = STAGE_SECRET_SCENE.instantiate()
	_pickups_root.add_child(sec)
	sec.setup(kind, spawn_offset_x, start_y, _camera.position.x)


func _spawn_police_car(slot: int, is_oncoming: bool, spawn_off: float) -> void:
	var spawn_wx: float = HighwayMath.wrap_x(
		_camera.position.x + float(_player_car.facing) * spawn_off
	)
	var pair: Array = POLICE_TIER_PAIRS[clampi(
		_player_car.current_tier, 0, POLICE_TIER_PAIRS.size() - 1
	)]
	var spawn_tier: int = int(pair[_rng.randi() & 1])
	var move_dir: int = -_player_car.facing if is_oncoming else _player_car.facing
	var drive_speed: float = POLICE_ONCOMING_SPEED if is_oncoming else POLICE_SAME_DIR_SPEED

	var cop: PoliceCar = POLICE_CAR_SCENE.instantiate()
	_police_root.add_child(cop)
	cop.setup(
		slot,
		_stage_data.police_variant,
		spawn_wx,
		spawn_tier,
		_road_map.tier_y_px,
		move_dir,
		drive_speed,
		Callable(_road_map, "has_road_at"),
		_camera.position.x
	)
	_police_slots[slot] = cop


func _spawn_oil_pickup(slot: int, spawn_off: float) -> void:
	var spawn_wx: float = HighwayMath.wrap_x(
		_camera.position.x + float(_player_car.facing) * spawn_off
	)
	var tier: int = _rng.randi_range(0, _road_map.tier_y_px.size() - 1)
	if not _road_map.has_2tile_road_at(spawn_wx, tier, _player_car.facing):
		tier = _road_map.tier_y_px.size() - 1

	var pickup: OilPickup = OIL_PICKUP_SCENE.instantiate()
	_pickups_root.add_child(pickup)
	pickup.setup(slot, spawn_wx, tier, _road_map.tier_y_px[tier], _camera.position.x)
	_oil_slots[slot] = pickup


func _spawn_balloon_pickup(spawn_off: float, sprite_key: String = "objects/balloon") -> void:
	var side: int = 1 if (_rng.randi() & 1) == 0 else -1
	var spawn_wx: float = HighwayMath.wrap_x(_camera.position.x + float(side) * spawn_off)
	var tier: int = _rng.randi_range(0, _road_map.tier_y_px.size() - 1)

	var bal: BalloonPickup = BALLOON_PICKUP_SCENE.instantiate()
	_pickups_root.add_child(bal)
	bal.setup(spawn_wx, tier, _road_map.tier_y_px[tier], -side, _camera.position.x, sprite_key)


func _spawn_cat_hazard(spawn_off: float, force_player_tier: bool) -> void:
	var spawn_wx: float = HighwayMath.wrap_x(
		_camera.position.x + float(_player_car.facing) * spawn_off
	)
	var tier: int = (
		_player_car.current_tier
		if force_player_tier
		else _rng.randi_range(0, _road_map.tier_y_px.size() - 1)
	)
	if not _road_map.has_2tile_road_at(spawn_wx, tier, _player_car.facing):
		return

	var cat: CatHazard = CAT_HAZARD_SCENE.instantiate()
	_hazards_root.add_child(cat)
	cat.setup(spawn_wx, tier, _road_map.tier_y_px[tier], _camera.position.x)


func _spawn_road_spike(vis_half_w: float) -> void:
	var tier: int = _player_car.current_tier
	var lead_dist: float = minf(vis_half_w - 16.0, 128.0)
	var spawn_wx: float = HighwayMath.wrap_x(
		_player_car.world_x + float(_player_car.facing) * lead_dist
	)
	if not _road_map.has_2tile_road_at(spawn_wx, tier, _player_car.facing):
		return

	var spike: RoadSpike = ROAD_SPIKE_SCENE.instantiate()
	_hazards_root.add_child(spike)
	spike.jumped_over.connect(_on_spike_jumped_over)
	spike.setup(spawn_wx, tier, _road_map.tier_y_px[tier], _camera.position.x)


func _on_spike_jumped_over(_spike: RoadSpike) -> void:
	_tier_linger_time = 0.0
	_spike_repeat_timer = 0.0
	_cat_linger_accum = 0.0
	if _stage_data != null and _stage_data.secret_id == "tokyo_rabbit":
		_tokyo_rabbit_pending = true


static func _count_children_of_type(parent: Node, script_type: Variant) -> int:
	var n: int = 0
	for child in parent.get_children():
		if is_instance_of(child, script_type):
			n += 1
	return n
