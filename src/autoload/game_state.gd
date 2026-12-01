extends Node

signal score_changed(score: int, high_score: int)
signal lives_changed(lives: int)
signal oil_changed(oil: int)
signal balloons_changed(balloons: int)
signal extra_life_awarded(new_lives: int)

const PROGRESS_PATH := "user://progress.json"
const DEFAULT_HIGH_SCORE: int = 10000
const STARTING_LIVES: int = 3
const STARTING_OIL: int = 5
const MAX_OIL: int = 99
const BALLOONS_FOR_WARP: int = 3
const EXTRA_LIFE_1_SCORE: int = 30000
const EXTRA_LIFE_2_SCORE: int = 100000
const MILEAGE_SECONDS_PER_TIER: float = 17.067  # 17.067s of driving per mileage tier

var score: int = 0
var high_score: int = DEFAULT_HIGH_SCORE
var lives: int = STARTING_LIVES
var oil_count: int = STARTING_OIL
var balloons: int = 0
var mileage: float = 0.0

var _extra_life_1_awarded: bool = false
var _extra_life_2_awarded: bool = false


func _ready() -> void:
	load_progress()


func load_progress() -> void:
	if not FileAccess.file_exists(PROGRESS_PATH):
		high_score = DEFAULT_HIGH_SCORE
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PROGRESS_PATH))
	if parsed is Dictionary:
		high_score = maxi(DEFAULT_HIGH_SCORE, int(parsed.get("high_score", DEFAULT_HIGH_SCORE)))


func save_progress() -> void:
	var f := FileAccess.open(PROGRESS_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"high_score": high_score}, "  "))
	f.close()


func start_new_game() -> void:
	score = 0
	lives = STARTING_LIVES
	oil_count = STARTING_OIL
	balloons = 0
	mileage = 0.0
	_extra_life_1_awarded = false
	_extra_life_2_awarded = false
	score_changed.emit(score, high_score)
	lives_changed.emit(lives)
	oil_changed.emit(oil_count)
	balloons_changed.emit(balloons)


func add_drive_mileage(delta_sec: float) -> void:
	mileage += delta_sec / MILEAGE_SECONDS_PER_TIER


func get_mileage_tier() -> int:
	return int(floorf(mileage))


func add_score(points: int) -> void:
	if points <= 0:
		return
	score += points
	if score > high_score:
		high_score = score
		save_progress()

	if not _extra_life_1_awarded and score >= EXTRA_LIFE_1_SCORE:
		_extra_life_1_awarded = true
		add_life()
	elif not _extra_life_2_awarded and score >= EXTRA_LIFE_2_SCORE:
		_extra_life_2_awarded = true
		add_life()

	score_changed.emit(score, high_score)


func add_life(amount: int = 1) -> void:
	lives = clampi(lives + amount, 0, 99)
	lives_changed.emit(lives)
	extra_life_awarded.emit(lives)
	AudioManager.play_sfx("sfx/extra_life")


func lose_life() -> int:
	lives = maxi(0, lives - 1)
	lives_changed.emit(lives)
	return lives


func set_oil(new_oil: int) -> void:
	oil_count = clampi(new_oil, 0, MAX_OIL)
	oil_changed.emit(oil_count)


func add_oil(amount: int = 1) -> void:
	set_oil(oil_count + amount)


func consume_oil() -> bool:
	if oil_count <= 0:
		return false
	set_oil(oil_count - 1)
	return true


func add_balloon() -> int:
	balloons += 1
	balloons_changed.emit(balloons)
	return balloons


func reset_balloons() -> void:
	balloons = 0
	balloons_changed.emit(balloons)
