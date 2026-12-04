class_name StageClearScreen
extends Control

signal completed

const TALLY_STEP_SEC: float = 0.12
const BALLOON_STEP_SEC: float = 0.35
const POST_TALLY_MIN_HOLD: float = 1.0
const MAX_WAIT_FALLBACK_SEC: float = 8.5

@onready var safe_margin: MarginContainer = $SafeMargin
@onready var score_text: BitmapText = $SafeMargin/Layout/TopHudRow/ScoreText
@onready var stage_text: BitmapText = $SafeMargin/Layout/TopHudRow/StageText
@onready var card_art: TextureRect = $SafeMargin/Layout/BodyCenter/Columns/CardArt
@onready var oil_tally_text: BitmapText = $SafeMargin/Layout/BodyCenter/Columns/BonusBox/OilTallyText
@onready
var balloon_1: TextureRect = $SafeMargin/Layout/BodyCenter/Columns/BonusBox/BalloonRow/Balloon1
@onready
var balloon_2: TextureRect = $SafeMargin/Layout/BodyCenter/Columns/BonusBox/BalloonRow/Balloon2

var stage_data: StageData = null

var _oil_remaining: int = 0
var _oil_counted: int = 0
var _oil_timer: float = 0.45
var _balloons_to_show: int = 0
var _balloons_shown: int = 0
var _balloon_timer: float = 0.0
var _tally_finished: bool = false
var _post_timer: float = 0.0
var _total_elapsed: float = 0.0
var _done: bool = false


func _ready() -> void:
	SettingsManager.bind_safe_area(safe_margin, 10)

	var filter_mode := AssetManager.get_active_filter_mode()
	card_art.texture_filter = filter_mode
	balloon_1.texture_filter = filter_mode
	balloon_2.texture_filter = filter_mode

	var card_key: String = (
		stage_data.clear_card_key if stage_data != null else "clear_after_ny_london"
	)
	var card_tex := AssetManager.get_ui_texture(card_key)
	if card_tex != null:
		card_art.texture = card_tex
		card_art.custom_minimum_size = Vector2(
			float(card_tex.get_width()), float(card_tex.get_height())
		)

	var bal_tex := AssetManager.get_ui_texture("bonus_balloon")
	balloon_1.texture = bal_tex
	balloon_2.texture = bal_tex

	stage_text.text = stage_data.display_name if stage_data != null else "STAGE"
	_oil_remaining = GameState.oil_count
	_oil_counted = 0
	_balloons_to_show = clampi(GameState.balloons, 0, 2)
	_balloons_shown = 0
	_update_readout()


func _update_readout() -> void:
	score_text.text = "1UP  %06d" % GameState.score
	oil_tally_text.text = "OIL %02d x 100 = %04d" % [_oil_remaining, _oil_counted * 100]


func _process(delta: float) -> void:
	if _done:
		return
	_total_elapsed += delta

	if not _tally_finished:
		if _oil_remaining > 0:
			_oil_timer -= delta
			if _oil_timer <= 0.0:
				_oil_timer = TALLY_STEP_SEC
				_oil_remaining -= 1
				_oil_counted += 1
				GameState.add_score(100)
				AudioManager.play_sfx("sfx/ui_tick")
				_update_readout()
		elif _balloons_shown < _balloons_to_show:
			_balloon_timer -= delta
			if _balloon_timer <= 0.0:
				_balloon_timer = BALLOON_STEP_SEC
				_balloons_shown += 1
				if _balloons_shown == 1:
					balloon_1.visible = true
				elif _balloons_shown == 2:
					balloon_2.visible = true
				AudioManager.play_sfx("sfx/ui_tick")
		else:
			_tally_finished = true
			_post_timer = 0.0
		return

	_post_timer += delta
	if (
		_post_timer >= POST_TALLY_MIN_HOLD
		and (not AudioManager.is_bgm_playing() or _total_elapsed >= MAX_WAIT_FALLBACK_SEC)
	):
		_finish()


func _unhandled_input(event: InputEvent) -> void:
	if _done or not _tally_finished or _post_timer < 0.6:
		return
	if (
		(event is InputEventScreenTouch and event.pressed)
		or (
			event is InputEventMouseButton
			and event.pressed
			and event.button_index == MOUSE_BUTTON_LEFT
		)
		or (event is InputEventKey and event.pressed and not event.echo)
		or (event is InputEventJoypadButton and event.pressed)
	):
		_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	AudioManager.stop_bgm()
	completed.emit()
