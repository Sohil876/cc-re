class_name ChrDecoder
extends RefCounted

# Standard 64-color NTSC NES 2C02 RGB palette (flat R, G, B triples)
const NES_PAL: PackedByteArray = [
	84,
	84,
	84,
	0,
	30,
	116,
	8,
	16,
	144,
	48,
	0,
	136,
	68,
	0,
	100,
	92,
	0,
	48,
	84,
	4,
	0,
	60,
	24,
	0,
	32,
	42,
	0,
	8,
	58,
	0,
	0,
	64,
	0,
	0,
	60,
	0,
	0,
	50,
	60,
	0,
	0,
	0,
	0,
	0,
	0,
	0,
	0,
	0,
	152,
	150,
	152,
	8,
	76,
	196,
	48,
	50,
	236,
	92,
	30,
	228,
	136,
	20,
	176,
	160,
	20,
	100,
	152,
	34,
	32,
	120,
	60,
	0,
	84,
	90,
	0,
	40,
	114,
	0,
	8,
	124,
	0,
	0,
	118,
	40,
	0,
	102,
	120,
	0,
	0,
	0,
	0,
	0,
	0,
	0,
	0,
	0,
	236,
	238,
	236,
	76,
	154,
	236,
	120,
	124,
	236,
	176,
	98,
	236,
	228,
	84,
	236,
	236,
	88,
	180,
	236,
	106,
	100,
	212,
	136,
	32,
	160,
	170,
	0,
	116,
	196,
	0,
	76,
	208,
	32,
	56,
	204,
	108,
	56,
	180,
	204,
	60,
	60,
	60,
	0,
	0,
	0,
	0,
	0,
	0,
	236,
	238,
	236,
	168,
	204,
	236,
	188,
	188,
	236,
	212,
	178,
	236,
	236,
	174,
	236,
	236,
	174,
	212,
	236,
	180,
	176,
	228,
	196,
	144,
	204,
	210,
	120,
	180,
	222,
	120,
	168,
	226,
	144,
	152,
	226,
	180,
	160,
	214,
	228,
	160,
	162,
	160,
	0,
	0,
	0,
	0,
	0,
	0,
]


static func nes_color_hex(nes_idx: int) -> String:
	var base: int = (nes_idx & 0x3F) * 3
	return "#%02X%02X%02X" % [NES_PAL[base], NES_PAL[base + 1], NES_PAL[base + 2]]


static func nes_pal4_rgb(ids: Array[int]) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(12)
	for i in range(4):
		var base: int = (ids[i] & 0x3F) * 3
		out[i * 3] = NES_PAL[base]
		out[i * 3 + 1] = NES_PAL[base + 1]
		out[i * 3 + 2] = NES_PAL[base + 2]
	return out


class PixelCanvas:
	extends RefCounted
	var w: int
	var h: int
	var buf: PackedByteArray

	func _init(width: int, height: int, bg_nes_idx: int = -1) -> void:
		w = width
		h = height
		buf = PackedByteArray()
		buf.resize(w * h * 4)
		if bg_nes_idx < 0:
			buf.fill(0)
		else:
			var base: int = (bg_nes_idx & 0x3F) * 3
			var r: int = NES_PAL[base]
			var g: int = NES_PAL[base + 1]
			var b: int = NES_PAL[base + 2]
			var total: int = w * h * 4
			var p: int = 0
			while p < total:
				buf[p] = r
				buf[p + 1] = g
				buf[p + 2] = b
				buf[p + 3] = 255
				p += 4

	func draw_tile(
		chr_rom: PackedByteArray,
		bank: int,
		pt: int,
		tile_id: int,
		x: int,
		y: int,
		pal4_rgb: PackedByteArray,
		hflip: bool = false,
		vflip: bool = false,
		transparent0: bool = true,
		only_index: int = -1
	) -> void:
		var off: int = bank * 8192 + pt * 4096 + tile_id * 16
		for row in range(8):
			var sy: int = y + (7 - row if vflip else row)
			if sy < 0 or sy >= h:
				continue
			var lo: int = chr_rom[off + row]
			var hi: int = chr_rom[off + row + 8]
			var row_base: int = sy * w
			for col in range(8):
				var sx: int = x + (7 - col if hflip else col)
				if sx < 0 or sx >= w:
					continue
				var shift: int = 7 - col
				var ci: int = ((lo >> shift) & 1) | (((hi >> shift) & 1) << 1)
				if only_index >= 0:
					if ci != only_index:
						continue
				elif ci == 0 and transparent0:
					continue
				var p: int = (row_base + sx) * 4
				var cbase: int = ci * 3
				buf[p] = pal4_rgb[cbase]
				buf[p + 1] = pal4_rgb[cbase + 1]
				buf[p + 2] = pal4_rgb[cbase + 2]
				buf[p + 3] = 255

	func blit_from(src: PixelCanvas, dst_x: int, dst_y: int) -> void:
		for sy in range(src.h):
			var dy: int = dst_y + sy
			if dy < 0 or dy >= h:
				continue
			var src_row: int = sy * src.w * 4
			var dst_row: int = (dy * w + dst_x) * 4
			for i in range(src.w * 4):
				buf[dst_row + i] = src.buf[src_row + i]

	func non_transparent_bbox() -> Rect2i:
		var minx: int = w
		var miny: int = h
		var maxx: int = -1
		var maxy: int = -1
		for y in range(h):
			var row: int = y * w * 4
			for x in range(w):
				if buf[row + x * 4 + 3] > 0:
					if x < minx:
						minx = x
					if y < miny:
						miny = y
					if x > maxx:
						maxx = x
					if y > maxy:
						maxy = y
		if maxx < 0:
			return Rect2i(0, 0, w, h)
		return Rect2i(minx, miny, maxx - minx + 1, maxy - miny + 1)

	func crop(rect: Rect2i) -> PixelCanvas:
		var out := PixelCanvas.new(rect.size.x, rect.size.y)
		var row_bytes: int = rect.size.x * 4
		for y in range(rect.size.y):
			var src_off: int = ((rect.position.y + y) * w + rect.position.x) * 4
			var dst_off: int = y * row_bytes
			for i in range(row_bytes):
				out.buf[dst_off + i] = buf[src_off + i]
		return out

	func save_png(path: String) -> Error:
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, buf)
		return img.save_png(path)
