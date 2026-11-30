class_name GameplayHud
extends CanvasLayer

signal next_stage_requested
signal title_requested

@onready var safe_margin: MarginContainer = $SafeMargin
@onready var score_label: Label = $SafeMargin/Row/ScoreLabel
@onready var stage_label: Label = $SafeMargin/Row/StageLabel
@onready var paint_label: Label = $SafeMargin/Row/PaintLabel
@onready var oil_label: Label = $SafeMargin/Row/OilLabel
@onready var balloon_label: Label = $SafeMargin/Row/BalloonLabel
@onready var life_icon: TextureRect = $SafeMargin/Row/LivesBox/LifeIcon
@onready var lives_label: Label = $SafeMargin/Row/LivesBox/LivesLabel
@onready var next_btn: Button = $SafeMargin/Row/NextStageButton
@onready var title_btn: Button = $SafeMargin/Row/TitleButton
@onready var banner_label: Label = $BannerLabel


func _ready() -> void:
	SettingsManager.apply_safe_area_margins(safe_margin, 6)
	get_viewport().size_changed.connect(
		func() -> void: SettingsManager.apply_safe_area_margins(safe_margin, 6)
	)

	life_icon.texture = AssetManager.get_sprite_texture("ui/hud_life_icon")
	life_icon.texture_filter = AssetManager.get_active_filter_mode()

	next_btn.pressed.connect(func() -> void: next_stage_requested.emit())
	title_btn.pressed.connect(func() -> void: title_requested.emit())


func set_score(score: int) -> void:
	score_label.text = "1UP %06d" % maxi(0, score)


func set_stage_name(stage_name: String) -> void:
	stage_label.text = stage_name


func set_paint_progress(painted: int, total: int) -> void:
	var pct: int = 0 if total <= 0 else int(floorf(float(painted) * 100.0 / float(total)))
	paint_label.text = "ROAD %d%%" % pct


func set_oil_count(oil: int) -> void:
	oil_label.text = "OIL %02d" % maxi(0, oil)


func set_balloons(balloons: int) -> void:
	balloon_label.text = "BLN %d/%d" % [maxi(0, balloons), GameState.BALLOONS_FOR_WARP]


func set_lives(lives: int) -> void:
	lives_label.text = "x%d" % maxi(0, lives)


func show_banner(text: String) -> void:
	banner_label.text = text
	banner_label.visible = not text.is_empty()
