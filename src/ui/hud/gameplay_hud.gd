class_name GameplayHud
extends CanvasLayer

signal pause_requested

@onready var safe_margin: MarginContainer = $SafeMargin
@onready var score_text: BitmapText = $SafeMargin/Row/ScoreText
@onready var road_text: BitmapText = $SafeMargin/Row/RoadText
@onready var oil_text: BitmapText = $SafeMargin/Row/OilText
@onready var balloon_text: BitmapText = $SafeMargin/Row/BalloonText
@onready var life_icon: TextureRect = $SafeMargin/Row/LivesBox/LifeIcon
@onready var lives_text: BitmapText = $SafeMargin/Row/LivesBox/LivesText
@onready var pause_btn: Button = $SafeMargin/Row/PauseButton
@onready var banner_text: BitmapText = $BannerCenter/BannerText


func _ready() -> void:
	SettingsManager.apply_safe_area_margins(safe_margin, 5)
	get_viewport().size_changed.connect(
		func() -> void: SettingsManager.apply_safe_area_margins(safe_margin, 5)
	)

	life_icon.texture = AssetManager.get_sprite_texture("ui/hud_life_icon")
	life_icon.texture_filter = AssetManager.get_active_filter_mode()

	pause_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pause_btn.icon = NesUiStyle.make_pixel_icon(NesUiStyle.PAUSE_ICON_PIXELS, NesUiStyle.TEXT_WHITE)
	NesUiStyle.style_button(
		pause_btn, NesUiStyle.BORDER_CYAN, NesUiStyle.BG_BTN_PRESSED, Color(0.0, 0.0, 0.0, 0.65), 2
	)
	pause_btn.pressed.connect(func() -> void: pause_requested.emit())


func is_point_on_button(vp_pos: Vector2) -> bool:
	if pause_btn != null and pause_btn.visible:
		if pause_btn.get_global_rect().grow(8.0).has_point(vp_pos):
			return true
	return false


func set_score(score: int) -> void:
	score_text.text = "1UP %06d" % maxi(0, score)


func set_paint_progress(painted: int, total: int) -> void:
	var pct: int = 0 if total <= 0 else int(floorf(float(painted) * 100.0 / float(total)))
	road_text.text = "%d%%" % pct


func set_oil_count(oil: int) -> void:
	oil_text.text = "OIL %02d" % maxi(0, oil)


func set_balloons(balloons: int) -> void:
	var c: int = maxi(0, balloons)
	balloon_text.visible = c > 0
	balloon_text.text = "B%d/%d" % [c, GameState.BALLOONS_FOR_WARP]


func set_lives(lives: int) -> void:
	lives_text.text = "%d" % maxi(0, lives)


func show_banner(msg: String) -> void:
	banner_text.text = msg
	banner_text.visible = not msg.is_empty()
