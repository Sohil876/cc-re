class_name NesUiStyle
extends RefCounted

const BG_BLACK := Color(0.0, 0.0, 0.0, 0.94)
const BG_BTN := Color(0.03, 0.06, 0.14, 0.96)
const BG_BTN_PRESSED := Color(0.11, 0.24, 0.52, 0.98)
const BG_BTN_RED_PRESSED := Color(0.42, 0.08, 0.08, 0.98)
const BORDER_CYAN := Color(0.455, 0.894, 0.988, 1.0)
const BORDER_RED := Color(0.92, 0.24, 0.22, 1.0)
const TEXT_WHITE := Color(1.0, 1.0, 1.0, 1.0)

const PAUSE_ICON_PIXELS: Array[String] = [
	"............",
	"..XXX..XXX..",
	"..XXX..XXX..",
	"..XXX..XXX..",
	"..XXX..XXX..",
	"..XXX..XXX..",
	"..XXX..XXX..",
	"..XXX..XXX..",
	"..XXX..XXX..",
	"..XXX..XXX..",
	"..XXX..XXX..",
	"............",
]


static func make_box(bg_col: Color, border_col: Color, border_w: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.border_width_left = border_w
	sb.border_width_top = border_w
	sb.border_width_right = border_w
	sb.border_width_bottom = border_w
	sb.anti_aliasing = false
	return sb


static func style_panel(panel: PanelContainer, border_col: Color = BORDER_CYAN) -> void:
	panel.add_theme_stylebox_override("panel", make_box(BG_BLACK, border_col, 2))


static func style_button(
	btn: Button,
	border_col: Color = BORDER_CYAN,
	pressed_bg: Color = BG_BTN_PRESSED,
	bg_col: Color = BG_BTN,
	border_w: int = 2
) -> void:
	btn.add_theme_stylebox_override("normal", make_box(bg_col, border_col, border_w))
	btn.add_theme_stylebox_override("hover", make_box(pressed_bg, border_col, border_w))
	btn.add_theme_stylebox_override("pressed", make_box(pressed_bg, border_col, border_w))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


static func make_pixel_icon(rows: Array[String], color: Color) -> ImageTexture:
	var h: int = rows.size()
	var w: int = rows[0].length() if h > 0 else 12
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(h):
		var row_str: String = rows[y]
		for x in range(mini(w, row_str.length())):
			if row_str[x] == "X":
				img.set_pixel(x, y, color)
	return ImageTexture.create_from_image(img)
