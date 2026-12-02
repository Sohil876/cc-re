class_name BitmapText
extends Control

const GLYPH_SIZE: int = 8
const LINE_GAP: int = 2

const EXTRA_GLYPH_PATTERNS: Dictionary = {
	"%":
	[
		".XX...X.",
		".XX..X..",
		"....X...",
		"...X....",
		"..X.....",
		".X..XX..",
		"X...XX..",
		"........",
	],
	"!":
	[
		"...XX...",
		"...XX...",
		"...XX...",
		"...XX...",
		"...XX...",
		"........",
		"...XX...",
		"........",
	],
	"/":
	[
		".....XX.",
		"....XX..",
		"...XX...",
		"..XX....",
		".XX.....",
		"XX......",
		"........",
		"........",
	],
	":":
	[
		"........",
		"...XX...",
		"...XX...",
		"........",
		"...XX...",
		"...XX...",
		"........",
		"........",
	],
	"+":
	[
		"........",
		"...XX...",
		"...XX...",
		".XXXXXX.",
		".XXXXXX.",
		"...XX...",
		"...XX...",
		"........",
	],
	"-":
	[
		"........",
		"........",
		"........",
		".XXXXXX.",
		".XXXXXX.",
		"........",
		"........",
		"........",
	],
	".":
	[
		"........",
		"........",
		"........",
		"........",
		"........",
		"...XX...",
		"...XX...",
		"........",
	],
}

static var _extra_textures: Dictionary = {}

@export_multiline var text: String = "":
	set(value):
		if text != value:
			text = value
			_refresh_metrics()

@export var text_color: Color = Color(1.0, 1.0, 1.0, 1.0):
	set(value):
		text_color = value
		queue_redraw()

@export var char_scale: int = 1:
	set(value):
		char_scale = maxi(1, value)
		_refresh_metrics()

@export var shadow_enabled: bool = true:
	set(value):
		shadow_enabled = value
		queue_redraw()

@export var shadow_color: Color = Color(0.0, 0.0, 0.0, 0.55):
	set(value):
		shadow_color = value
		queue_redraw()

@export_enum("Left", "Center", "Right") var align_mode: int = 0:
	set(value):
		align_mode = value
		queue_redraw()

var _font_tex: Texture2D = null
var _glyph_map: Dictionary = {}
var _atlas_cols: int = 16


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_ensure_extra_textures()
	_reload_font()
	AssetManager.packs_reloaded.connect(_reload_font)


func _exit_tree() -> void:
	if AssetManager.packs_reloaded.is_connected(_reload_font):
		AssetManager.packs_reloaded.disconnect(_reload_font)


static func _ensure_extra_textures() -> void:
	if not _extra_textures.is_empty():
		return
	for ch in EXTRA_GLYPH_PATTERNS.keys():
		var rows: Array = EXTRA_GLYPH_PATTERNS[ch]
		var img := Image.create(GLYPH_SIZE, GLYPH_SIZE, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for y in range(mini(GLYPH_SIZE, rows.size())):
			var row_str: String = String(rows[y])
			for x in range(mini(GLYPH_SIZE, row_str.length())):
				if row_str[x] == "X":
					img.set_pixel(x, y, Color(1, 1, 1, 1))
		_extra_textures[ch] = ImageTexture.create_from_image(img)


func _reload_font() -> void:
	_font_tex = AssetManager.get_sprite_texture("ui/font_gameplay_8x8")
	var meta := AssetManager.get_sprite_meta("ui/font_gameplay_8x8")
	_atlas_cols = maxi(1, int(meta.get("cols", 16)))
	var order: String = String(meta.get("glyphs", "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ.- x="))
	_glyph_map.clear()
	for i in range(order.length()):
		_glyph_map[order[i]] = i
	_refresh_metrics()


func _get_lines() -> PackedStringArray:
	if text.is_empty():
		return PackedStringArray()
	return text.split("\n")


func _refresh_metrics() -> void:
	var lines := _get_lines()
	var max_chars: int = 0
	for ln in lines:
		max_chars = maxi(max_chars, ln.length())
	var w: float = float(max_chars * GLYPH_SIZE * char_scale)
	var h: float = 0.0
	if not lines.is_empty():
		h = float((lines.size() * GLYPH_SIZE + (lines.size() - 1) * LINE_GAP) * char_scale)
	custom_minimum_size = Vector2(w, h)
	queue_redraw()


func _draw() -> void:
	if _font_tex == null or text.is_empty():
		return
	var lines := _get_lines()
	var step: float = float(GLYPH_SIZE * char_scale)
	var line_step: float = float((GLYPH_SIZE + LINE_GAP) * char_scale)
	var shadow_off := Vector2(float(char_scale), float(char_scale))

	for row_idx in range(lines.size()):
		var ln: String = lines[row_idx]
		var line_w: float = float(ln.length()) * step
		var start_x: float = 0.0
		if align_mode == 1:
			start_x = floorf((size.x - line_w) * 0.5)
		elif align_mode == 2:
			start_x = floorf(size.x - line_w)
		var y_pos: float = float(row_idx) * line_step

		for i in range(ln.length()):
			var raw_ch: String = ln[i]
			var ch: String = raw_ch
			if raw_ch == "×":
				ch = "x"
			elif raw_ch != "x":
				ch = raw_ch.to_upper()

			if ch == " ":
				continue

			var dst := Rect2(start_x + float(i) * step, y_pos, step, step)
			if _extra_textures.has(ch):
				var etex: Texture2D = _extra_textures[ch]
				if shadow_enabled:
					draw_texture_rect(
						etex, Rect2(dst.position + shadow_off, dst.size), false, shadow_color
					)
				draw_texture_rect(etex, dst, false, text_color)
			elif _glyph_map.has(ch):
				var gi: int = int(_glyph_map[ch])
				@warning_ignore("integer_division")
				var src_row: int = gi / _atlas_cols
				var src_col: int = gi % _atlas_cols
				var src := Rect2(
					float(src_col * GLYPH_SIZE),
					float(src_row * GLYPH_SIZE),
					float(GLYPH_SIZE),
					float(GLYPH_SIZE)
				)
				if shadow_enabled:
					draw_texture_rect_region(
						_font_tex, Rect2(dst.position + shadow_off, dst.size), src, shadow_color
					)
				draw_texture_rect_region(_font_tex, dst, src, text_color)
