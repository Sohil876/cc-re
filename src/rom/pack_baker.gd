class_name PackBaker
extends RefCounted

const PACKS_ROOT := "user://packs"
const ROMS_CACHE_ROOT := "user://roms"
const TMP_PREFIX := ".tmp_"


static func remove_dir_recursive(dir_path: String) -> void:
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.include_hidden = true
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var full := "%s/%s" % [dir_path, entry]
			if dir.current_is_dir():
				remove_dir_recursive(full)
			else:
				DirAccess.remove_absolute(full)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(dir_path)


static func _cleanup_entries(
	root_dir: String, match_dirs: bool, prefix: String = "", suffix: String = ""
) -> void:
	if not DirAccess.dir_exists_absolute(root_dir):
		return
	var dir := DirAccess.open(root_dir)
	if dir == null:
		return
	dir.include_hidden = true
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var is_dir: bool = dir.current_is_dir()
			if (
				is_dir == match_dirs
				and (prefix.is_empty() or entry.begins_with(prefix))
				and (suffix.is_empty() or entry.ends_with(suffix))
			):
				var full := "%s/%s" % [root_dir, entry]
				if is_dir:
					remove_dir_recursive(full)
				else:
					DirAccess.remove_absolute(full)
		entry = dir.get_next()
	dir.list_dir_end()


static func cleanup_temp_files() -> void:
	_cleanup_entries(PACKS_ROOT, true, TMP_PREFIX)
	_cleanup_entries(ROMS_CACHE_ROOT, false, "", ".tmp")


static func _r16(prg: PackedByteArray, cpu_base: int, addr: int) -> int:
	var off: int = addr - cpu_base
	return prg[off] | (prg[off + 1] << 8)


static func _attr_palette_index(attr_byte: int, tile_row: int, tile_col: int) -> int:
	return (attr_byte >> (((tile_row & 2) << 1) | (tile_col & 2))) & 3


static func _decode_stage_rle(
	prg: PackedByteArray, cpu_base: int, lut_addr: int, start_addr: int
) -> PackedByteArray:
	var lut_off: int = lut_addr - cpu_base
	var out := PackedByteArray()
	var p: int = start_addr - cpu_base
	var prg_len: int = prg.size()
	while p < prg_len:
		var b: int = prg[p]
		if b == 0x30:
			break
		if (b & 0xF0) == 0x40:
			var tile: int = prg[lut_off + (b & 0x0F)]
			var cnt: int = prg[p + 1]
			for _k in range(cnt):
				out.append(tile)
			p += 2
		else:
			out.append(b)
			p += 1
	return out


static func _write_json(path: String, data: Variant) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	return OK


static func _emit_progress(cb: Callable, message: String, ratio: float) -> void:
	if cb.is_valid():
		cb.call(message, ratio)


static func _save_sprite(
	canvas: ChrDecoder.PixelCanvas,
	pack_dir: String,
	rel: String,
	manifest: Dictionary,
	key: String,
	frame_w: int,
	frame_h: int,
	frames: int = 1,
	extra: Dictionary = {}
) -> void:
	canvas.save_png("%s/%s" % [pack_dir, rel])
	var entry: Dictionary = {"path": rel, "frame_size": [frame_w, frame_h], "frames": frames}
	for k in extra.keys():
		entry[k] = extra[k]
	manifest["sprites"][key] = entry


static func _read_base_sprite_palettes(
	prg: PackedByteArray, base_pal_off: int, out_ids: Array, out_rgb: Array[PackedByteArray]
) -> void:
	out_ids.clear()
	out_rgb.clear()
	for i in range(4):
		var p_off: int = base_pal_off + 16 + i * 4
		var ids: Array[int] = [prg[p_off], prg[p_off + 1], prg[p_off + 2], prg[p_off + 3]]
		out_ids.append(ids)
		out_rgb.append(ChrDecoder.nes_pal4_rgb(ids))


static func _read_bg_sp_palettes(
	prg: PackedByteArray,
	pal_off: int,
	out_bg_rgb: Array[PackedByteArray],
	out_sp_rgb: Array[PackedByteArray]
) -> int:
	var sky: int = prg[pal_off]
	out_bg_rgb.clear()
	out_sp_rgb.clear()
	for i in range(4):
		var bg_off: int = pal_off + i * 4
		var sp_off: int = pal_off + 16 + i * 4
		out_bg_rgb.append(
			ChrDecoder.nes_pal4_rgb([sky, prg[bg_off + 1], prg[bg_off + 2], prg[bg_off + 3]])
		)
		out_sp_rgb.append(
			ChrDecoder.nes_pal4_rgb([sky, prg[sp_off + 1], prg[sp_off + 2], prg[sp_off + 3]])
		)
	return sky


static func _draw_oam_list(
	canvas: ChrDecoder.PixelCanvas,
	prg: PackedByteArray,
	chr_rom: PackedByteArray,
	bank: int,
	start_off: int,
	sp_rgb: Array[PackedByteArray]
) -> void:
	var p: int = start_off
	while prg[p] != 0xFF:
		var sy: int = prg[p]
		var tid: int = prg[p + 1]
		var attr: int = prg[p + 2]
		var sx: int = prg[p + 3]
		canvas.draw_tile(
			chr_rom,
			bank,
			0,
			tid,
			sx,
			sy + 1,
			sp_rgb[attr & 3],
			(attr & 0x40) != 0,
			(attr & 0x80) != 0
		)
		p += 4


static func _sync_rom_cache(verified: Dictionary, sha256: String, cache_rom_locally: bool) -> void:
	var cached_rom_path: String = "%s/%s.nes" % [ROMS_CACHE_ROOT, sha256]
	if cache_rom_locally and verified.has("raw_ines"):
		DirAccess.make_dir_recursive_absolute(ROMS_CACHE_ROOT)
		var tmp_rom: String = cached_rom_path + ".tmp"
		var rf := FileAccess.open(tmp_rom, FileAccess.WRITE)
		if rf != null:
			rf.store_buffer(verified["raw_ines"])
			rf.close()
			if FileAccess.file_exists(cached_rom_path):
				DirAccess.remove_absolute(cached_rom_path)
			DirAccess.rename_absolute(tmp_rom, cached_rom_path)
	elif FileAccess.file_exists(cached_rom_path):
		DirAccess.remove_absolute(cached_rom_path)


static func bake_from_verified(
	verified: Dictionary, cache_rom_locally: bool = true, progress_cb: Callable = Callable()
) -> Dictionary:
	cleanup_temp_files()

	var profile: Dictionary = verified["profile"]
	var prg: PackedByteArray = verified["prg"]
	var chr_rom: PackedByteArray = verified["chr"]
	var sha256: String = String(verified["sha256"])

	var pack_id: String = String(profile["pack_id"])
	var final_dir: String = "%s/%s" % [PACKS_ROOT, pack_id]
	var tmp_dir: String = "%s/%s%s" % [PACKS_ROOT, TMP_PREFIX, pack_id]
	var cpu_base: int = RomVerifier.parse_hex(profile["cpu_base"])
	var addrs: Dictionary = profile["addresses"]

	var mkdir_err: Error = DirAccess.make_dir_recursive_absolute(tmp_dir)
	if mkdir_err != OK:
		return {"ok": false, "error": "Failed to create staging directory (error %d)." % mkdir_err}

	var manifest: Dictionary = {
		"pack_id": pack_id,
		"display_name": String(profile["display_name"]),
		"baker_version": int(profile["baker_version"]),
		"rom_profile": String(profile["profile_id"]),
		"rom_crc32": String(profile["rom_crc32"]),
		"rom_sha256": sha256,
		"texture_filter": "nearest",
		"stages": {},
		"sprites": {},
		"ui": {},
		"audio": {},
		"audio_aliases": {},
	}
	var palettes_out: Dictionary = {}

	_sync_rom_cache(verified, sha256, cache_rom_locally)

	var base_pal_off: int = RomVerifier.parse_hex(addrs["base_palette"]) - cpu_base
	var sp_pals_ids: Array = []
	var sp_pals_rgb: Array[PackedByteArray] = []
	_read_base_sprite_palettes(prg, base_pal_off, sp_pals_ids, sp_pals_rgb)

	_emit_progress(progress_cb, "Baking stage backdrops & road tiles...", 0.10)
	_bake_stages(
		prg, chr_rom, cpu_base, profile, addrs, sp_pals_ids, tmp_dir, palettes_out, manifest
	)

	_emit_progress(progress_cb, "Baking sprites, fonts & UI screens...", 0.30)
	_bake_sprites_and_ui(
		prg,
		chr_rom,
		cpu_base,
		profile,
		addrs,
		sp_pals_ids,
		sp_pals_rgb,
		tmp_dir,
		palettes_out,
		manifest
	)

	_emit_progress(progress_cb, "Extracting 16 highway layouts...", 0.45)
	var layout_err: Error = _bake_road_layouts(prg, cpu_base, addrs, tmp_dir)
	if layout_err != OK:
		remove_dir_recursive(tmp_dir)
		return {"ok": false, "error": "Failed to write road_layouts.json (error %d)." % layout_err}

	_emit_progress(progress_cb, "Synthesizing BGM & SFX audio...", 0.50)
	var audio_err: Error = _bake_audio(prg, cpu_base, profile, tmp_dir, manifest, progress_cb)
	if audio_err != OK:
		remove_dir_recursive(tmp_dir)
		return {"ok": false, "error": "Failed to bake audio track (error %d)." % audio_err}

	_write_json("%s/palettes/palettes.json" % tmp_dir, palettes_out)
	var manifest_err: Error = _write_json("%s/pack.json" % tmp_dir, manifest)
	if manifest_err != OK:
		remove_dir_recursive(tmp_dir)
		return {"ok": false, "error": "Failed to write pack.json (error %d)." % manifest_err}

	# Atomic swap: replace existing pack only after full bake succeeds
	if DirAccess.dir_exists_absolute(final_dir):
		remove_dir_recursive(final_dir)
	var swap_err: Error = DirAccess.rename_absolute(tmp_dir, final_dir)
	if swap_err != OK:
		remove_dir_recursive(tmp_dir)
		return {"ok": false, "error": "Failed to finalize baked pack (error %d)." % swap_err}

	_emit_progress(progress_cb, "Done!", 1.0)
	return {"ok": true, "pack_id": pack_id, "pack_dir": final_dir, "manifest": manifest}


static func _bake_stages(
	prg: PackedByteArray,
	chr_rom: PackedByteArray,
	cpu_base: int,
	profile: Dictionary,
	addrs: Dictionary,
	sp_pals_ids: Array,
	pack_dir: String,
	palettes_out: Dictionary,
	manifest: Dictionary
) -> void:
	var stages: Array = profile["stages"]
	var ov: Dictionary = profile["stage_overrides"]
	var bank_flags_off: int = RomVerifier.parse_hex(addrs["stage_bank_flags"]) - cpu_base
	var stage_pals_off: int = RomVerifier.parse_hex(addrs["stage_palettes"]) - cpu_base
	var nt_ptrs_addr: int = RomVerifier.parse_hex(addrs["stage_nt_ptrs"])
	var lut_addr: int = RomVerifier.parse_hex(addrs["stage_rle_lut"])

	var sp_defaults: Dictionary = {}
	for i in range(4):
		var nes_ids: Array = sp_pals_ids[i]
		var hexes: Array[String] = []
		for c in nes_ids:
			hexes.append(ChrDecoder.nes_color_hex(int(c)))
		sp_defaults["sp%d" % i] = {"nes": nes_ids, "hex": hexes}
	palettes_out["gameplay_sprites_default"] = sp_defaults
	palettes_out["stages"] = {}

	var white_road_rgb := ChrDecoder.nes_pal4_rgb([0x0F, 0x20, 0x20, 0x20])
	var sunset_idx: int = int(ov["sunset_stage_index"])
	var sunset_sky: int = RomVerifier.parse_hex(ov["sunset_sky_nes"])

	for s in range(stages.size()):
		var slug: String = String(stages[s])
		var bank: int = 1 if prg[bank_flags_off + s] != 0 else 0
		var p_off: int = stage_pals_off + s * 16
		var sky: int = prg[p_off]

		var bg_pals_ids: Array = []
		var bg_pals_rgb: Array[PackedByteArray] = []
		for pi in range(4):
			var ids: Array[int] = [
				sky, prg[p_off + pi * 4 + 1], prg[p_off + pi * 4 + 2], prg[p_off + pi * 4 + 3]
			]
			bg_pals_ids.append(ids)
			bg_pals_rgb.append(ChrDecoder.nes_pal4_rgb(ids))

		palettes_out["stages"][slug] = {
			"chr_bank": bank,
			"sky_nes": sky,
			"sky_hex": ChrDecoder.nes_color_hex(sky),
		}

		var nt0 := _decode_stage_rle(
			prg, cpu_base, lut_addr, _r16(prg, cpu_base, nt_ptrs_addr + s * 4)
		)
		var nt1 := _decode_stage_rle(
			prg, cpu_base, lut_addr, _r16(prg, cpu_base, nt_ptrs_addr + s * 4 + 2)
		)

		var bg_rel := "stages/%s/bg_skyline.png" % slug
		_render_stage_bg(chr_rom, bank, nt0, nt1, bg_pals_rgb, sky, "%s/%s" % [pack_dir, bg_rel])

		# Transparent highway tiles ($3D unpainted, $3E painted)
		var rt_rel := "stages/%s/road_tiles.png" % slug
		var rt := ChrDecoder.PixelCanvas.new(16, 8)
		rt.draw_tile(chr_rom, bank, 1, 0x3D, 0, 0, white_road_rgb, false, false, true, 3)
		rt.draw_tile(chr_rom, bank, 1, 0x3E, 8, 0, white_road_rgb, false, false, true, 3)
		rt.save_png("%s/%s" % [pack_dir, rt_rel])

		var entry: Dictionary = {
			"bg_skyline": bg_rel,
			"road_tiles": rt_rel,
			"bgm": "bgm/stage_even" if (s % 2 == 0) else "bgm/stage_odd",
			"sky_color": ChrDecoder.nes_color_hex(sky),
		}

		if s == sunset_idx:
			var sun_pals_rgb: Array[PackedByteArray] = []
			for ids_arr in bg_pals_ids:
				sun_pals_rgb.append(
					ChrDecoder.nes_pal4_rgb(
						[sunset_sky, int(ids_arr[1]), int(ids_arr[2]), int(ids_arr[3])]
					)
				)
			var sun_rel := "stages/%s/bg_skyline_sunset.png" % slug
			_render_stage_bg(
				chr_rom, bank, nt0, nt1, sun_pals_rgb, sunset_sky, "%s/%s" % [pack_dir, sun_rel]
			)
			entry["bg_skyline_sunset"] = sun_rel
			entry["sunset_sky_color"] = ChrDecoder.nes_color_hex(sunset_sky)
			palettes_out["stages"][slug]["sunset_sky_nes"] = sunset_sky
			palettes_out["stages"][slug]["sunset_sky_hex"] = ChrDecoder.nes_color_hex(sunset_sky)

		manifest["stages"][slug] = entry


static func _render_stage_bg(
	chr_rom: PackedByteArray,
	bank: int,
	nt0: PackedByteArray,
	nt1: PackedByteArray,
	bg_pals_rgb: Array[PackedByteArray],
	sky_idx: int,
	out_path: String
) -> void:
	var c := ChrDecoder.PixelCanvas.new(512, 192, sky_idx)
	var nts: Array[PackedByteArray] = [nt0, nt1]
	for nt_idx in range(2):
		var nt: PackedByteArray = nts[nt_idx]
		var nt_len: int = nt.size()
		for ty in range(24):
			var abs_r: int = ty + 6
			var attr_row: int = (abs_r >> 2) * 8
			for tx in range(32):
				var tidx: int = ty * 32 + tx
				var tid: int = nt[tidx] if tidx < nt_len else 0x3F
				var aidx: int = 768 + attr_row + (tx >> 2)
				var ab: int = nt[aidx] if aidx < nt_len else 0
				var pi: int = _attr_palette_index(ab, abs_r, tx)
				c.draw_tile(
					chr_rom,
					bank,
					1,
					tid,
					nt_idx * 256 + tx * 8,
					ty * 8,
					bg_pals_rgb[pi],
					false,
					false,
					false
				)
	c.save_png(out_path)


static func _bake_sprites_and_ui(
	prg: PackedByteArray,
	chr_rom: PackedByteArray,
	cpu_base: int,
	profile: Dictionary,
	addrs: Dictionary,
	sp_pals_ids: Array,
	sp_pals_rgb: Array[PackedByteArray],
	pack_dir: String,
	palettes_out: Dictionary,
	manifest: Dictionary
) -> void:
	_bake_character_sprites(
		prg, chr_rom, cpu_base, profile, addrs, sp_pals_ids, sp_pals_rgb, pack_dir, manifest
	)
	_bake_object_and_hud_sprites(prg, chr_rom, cpu_base, addrs, sp_pals_rgb, pack_dir, manifest)
	_bake_title_screen(prg, chr_rom, cpu_base, addrs, pack_dir, palettes_out, manifest)
	_bake_clear_cards(prg, chr_rom, cpu_base, profile, addrs, pack_dir, manifest)


static func _bake_character_sprites(
	prg: PackedByteArray,
	chr_rom: PackedByteArray,
	cpu_base: int,
	profile: Dictionary,
	addrs: Dictionary,
	sp_pals_ids: Array,
	sp_pals_rgb: Array[PackedByteArray],
	pack_dir: String,
	manifest: Dictionary
) -> void:
	# 6-tile metasprite offsets (reverse loop m=5..0)
	var offs_base: int = RomVerifier.parse_hex(addrs["player_offsets"]) - cpu_base
	var offs_x := PackedInt32Array()
	var offs_y := PackedInt32Array()
	for m in range(5, -1, -1):
		var dy: int = prg[offs_base + m * 2]
		var dx: int = prg[offs_base + m * 2 + 1]
		offs_x.append(dx - 256 if dx >= 128 else dx)
		offs_y.append(dy - 256 if dy >= 128 else dy)

	# Player car right-facing strips
	var pf_base: int = RomVerifier.parse_hex(addrs["player_frames"]) - cpu_base
	var player_strips: Dictionary = {
		"car_drive": [0, 2, 4, 6],
		"car_wheelie": [8, 10],
		"car_turn": [12, 14, 16, 18, 20, 22],
		"car_jump": [24, 26, 28, 30],
		"car_bonk": [32, 34],
	}
	for sname in player_strips.keys():
		var flist: Array = player_strips[sname]
		var strip := ChrDecoder.PixelCanvas.new(flist.size() * 24, 16)
		for i in range(flist.size()):
			var eoff: int = pf_base + int(flist[i]) * 8
			var attr: int = prg[eoff]
			var hflip: bool = (attr & 0x40) != 0
			var pal: PackedByteArray = sp_pals_rgb[attr & 3]
			for ti in range(6):
				strip.draw_tile(
					chr_rom,
					0,
					0,
					prg[eoff + 1 + ti],
					i * 24 + 8 + offs_x[ti],
					8 + offs_y[ti],
					pal,
					hflip
				)
		_save_sprite(
			strip,
			pack_dir,
			"sprites/player/%s.png" % sname,
			manifest,
			"player/%s" % sname,
			24,
			16,
			flist.size()
		)

	# All 5 stage Police Car variants
	var pol_base: int = RomVerifier.parse_hex(addrs["police_frames"]) - cpu_base
	for pspec in profile["police_variants"]:
		var pname: String = String(pspec["name"])
		var bank: int = int(pspec["bank"])
		var delta: int = RomVerifier.parse_hex(pspec["tile_delta"])
		var sp1_ov: int = RomVerifier.parse_hex(pspec["sp1_override"])
		var local_pals: Array[PackedByteArray] = sp_pals_rgb.duplicate()
		if sp1_ov >= 0:
			var sp1: Array = sp_pals_ids[1]
			local_pals[1] = ChrDecoder.nes_pal4_rgb([int(sp1[0]), sp1_ov, int(sp1[2]), int(sp1[3])])

		for pair in [["drive", [0, 2, 4, 6]], ["spin", [8, 9, 10, 11, 12, 13, 14, 15]]]:
			var suffix: String = pair[0]
			var flist: Array = pair[1]
			var strip := ChrDecoder.PixelCanvas.new(flist.size() * 24, 16)
			for i in range(flist.size()):
				var eoff: int = pol_base + int(flist[i]) * 8
				var attr_top: int = prg[eoff]
				var attr_bot: int = prg[eoff + 7]
				for ti in range(6):
					var attr: int = attr_top if ti <= 2 else attr_bot
					var tid: int = (prg[eoff + 1 + ti] + delta) & 0xFF
					strip.draw_tile(
						chr_rom,
						bank,
						0,
						tid,
						i * 24 + 8 + offs_x[ti],
						8 + offs_y[ti],
						local_pals[attr & 3],
						(attr & 0x40) != 0
					)
			_save_sprite(
				strip,
				pack_dir,
				"sprites/enemies/%s_%s.png" % [pname, suffix],
				manifest,
				"enemies/%s_%s" % [pname, suffix],
				24,
				16,
				flist.size()
			)
		for sl in pspec["stages"]:
			manifest["stages"][String(sl)]["police_variant"] = pname


static func _bake_object_and_hud_sprites(
	prg: PackedByteArray,
	chr_rom: PackedByteArray,
	cpu_base: int,
	addrs: Dictionary,
	sp_pals_rgb: Array[PackedByteArray],
	pack_dir: String,
	manifest: Dictionary
) -> void:
	# 2x2 Objects (cats, balloons, stage secrets) from their true CHR banks
	var obj_base: int = RomVerifier.parse_hex(addrs["objects_2x2"]) - cpu_base
	var obj_xy: Array = [[0, 8], [8, 8], [0, 0], [8, 0]]
	var obj_specs: Array = [
		["enemies/cat_idle", 0, 0],
		["enemies/cat_hit_left", 1, 0],
		["enemies/cat_hit_right", 2, 0],
		["objects/balloon", 3, 0],
		["objects/balloon_alt", 4, 0],
		["objects/secret_ny_1up", 5, 0],
		["objects/secret_tokyo_rabbit", 6, 1],
		["objects/secret_paris_heart", 7, 1],
		["objects/secret_paris_comet", 8, 1],
	]
	for spec in obj_specs:
		var key: String = spec[0]
		var eoff: int = obj_base + int(spec[1]) * 8
		var bank: int = int(spec[2])
		var c := ChrDecoder.PixelCanvas.new(16, 16)
		for ti in range(4):
			var tid: int = prg[eoff + ti * 2]
			var attr: int = prg[eoff + ti * 2 + 1]
			if tid == 0x40:
				continue
			c.draw_tile(
				chr_rom,
				bank,
				0,
				tid,
				obj_xy[ti][0],
				obj_xy[ti][1],
				sp_pals_rgb[attr & 3],
				(attr & 0x40) != 0
			)
		_save_sprite(c, pack_dir, "sprites/%s.png" % key, manifest, key, 16, 16)

	# Single-tile gameplay sprites
	for s_item in [
		["objects/oil_thrown", 0x1D, 2],
		["objects/oil_pickup", 0x1E, 2],
		["objects/spike_rising", 0x1B, 3],
		["objects/fx_explosion", 0x1A, 0],
	]:
		var key: String = String(s_item[0])
		var c := ChrDecoder.PixelCanvas.new(8, 8)
		c.draw_tile(chr_rom, 0, 0, int(s_item[1]), 0, 0, sp_pals_rgb[int(s_item[2])])
		_save_sprite(c, pack_dir, "sprites/%s.png" % key, manifest, key, 8, 8)

	# Full road spike (8x16)
	var sp_full := ChrDecoder.PixelCanvas.new(8, 16)
	sp_full.draw_tile(chr_rom, 0, 0, 0x1B, 0, 0, sp_pals_rgb[3])
	sp_full.draw_tile(chr_rom, 0, 0, 0x1C, 0, 8, sp_pals_rgb[3])
	_save_sprite(
		sp_full, pack_dir, "sprites/objects/spike_full.png", manifest, "objects/spike_full", 8, 16
	)

	# Score popups (6 x 16x8)
	var score_tiles: Array[int] = [0x2C, 0x2D, 0x2E, 0x2F, 0x18, 0x19]
	var sc := ChrDecoder.PixelCanvas.new(score_tiles.size() * 16, 8)
	for i in range(score_tiles.size()):
		sc.draw_tile(chr_rom, 0, 0, score_tiles[i], i * 16, 0, sp_pals_rgb[3])
		sc.draw_tile(chr_rom, 0, 0, 0x0F, i * 16 + 8, 0, sp_pals_rgb[3])
	_save_sprite(
		sc,
		pack_dir,
		"sprites/ui/score_popups.png",
		manifest,
		"ui/score_popups",
		16,
		8,
		6,
		{"labels": ["1000", "2000", "3000", "4000", "5000", "9900"]}
	)

	# PAUSE banner (40x8)
	var pau := ChrDecoder.PixelCanvas.new(40, 8)
	for i in range(5):
		pau.draw_tile(chr_rom, 0, 0, 0xB7 + i, i * 8, 0, sp_pals_rgb[0])
	_save_sprite(pau, pack_dir, "sprites/ui/pause_banner.png", manifest, "ui/pause_banner", 40, 8)

	# Crisp white HUD Bitmap Font (index 3 only for Bank 0 glyphs so '7' has zero stray pixel)
	var pure_white := PackedByteArray([0, 0, 0, 255, 255, 255, 255, 255, 255, 255, 255, 255])
	var bonus_bank: int = int(addrs["bonus_bank"])
	var glyphs: Array = []
	for d in range(10):
		glyphs.append([str(d), 0, 0x30 + d, 3])
	for i in range(26):
		glyphs.append([String.chr(65 + i), 0, 0x41 + i, 3])
	glyphs.append([".", 0, 0x2E, 3])
	glyphs.append(["-", 0, 0x5C, 3])
	glyphs.append([" ", 0, 0x40, 3])
	glyphs.append(["x", bonus_bank, 0x3D, -1])
	glyphs.append(["=", bonus_bank, 0x3E, -1])

	var fnt := ChrDecoder.PixelCanvas.new(16 * 8, 3 * 8)
	var glyph_order := ""
	for i in range(glyphs.size()):
		var g: Array = glyphs[i]
		glyph_order += String(g[0])
		fnt.draw_tile(
			chr_rom,
			int(g[1]),
			1,
			int(g[2]),
			(i % 16) * 8,
			(i >> 4) * 8,
			pure_white,
			false,
			false,
			true,
			int(g[3])
		)
	fnt.save_png("%s/sprites/ui/font_gameplay_8x8.png" % pack_dir)
	manifest["sprites"]["ui/font_gameplay_8x8"] = {
		"path": "sprites/ui/font_gameplay_8x8.png",
		"tile_size": [8, 8],
		"cols": 16,
		"glyphs": glyph_order,
	}

	# HUD Life Icon ($5F in Bank 0 PT1)
	var life_rgb := ChrDecoder.nes_pal4_rgb([0x0F, 0x16, 0x0F, 0x20])
	var life := ChrDecoder.PixelCanvas.new(8, 8)
	life.draw_tile(chr_rom, 0, 1, 0x5F, 0, 0, life_rgb)
	_save_sprite(life, pack_dir, "sprites/ui/hud_life_icon.png", manifest, "ui/hud_life_icon", 8, 8)


static func _bake_title_screen(
	prg: PackedByteArray,
	chr_rom: PackedByteArray,
	cpu_base: int,
	addrs: Dictionary,
	pack_dir: String,
	palettes_out: Dictionary,
	manifest: Dictionary
) -> void:
	var tbank: int = int(addrs["title_bank"])
	var tpal_off: int = RomVerifier.parse_hex(addrs["title_palette"]) - cpu_base
	var t_bg_rgb: Array[PackedByteArray] = []
	var t_sp_rgb: Array[PackedByteArray] = []
	var t_sky: int = _read_bg_sp_palettes(prg, tpal_off, t_bg_rgb, t_sp_rgb)

	palettes_out["title_screen"] = {
		"sky_nes": t_sky,
		"sky_hex": ChrDecoder.nes_color_hex(t_sky),
	}

	var tnt_off: int = RomVerifier.parse_hex(addrs["title_nametable"]) - cpu_base
	var tbg := ChrDecoder.PixelCanvas.new(256, 240, t_sky)
	for ty in range(30):
		for tx in range(32):
			var ab: int = prg[tnt_off + 960 + (ty >> 2) * 8 + (tx >> 2)]
			var pi: int = _attr_palette_index(ab, ty, tx)
			tbg.draw_tile(
				chr_rom,
				tbank,
				1,
				prg[tnt_off + ty * 32 + tx],
				tx * 8,
				ty * 8,
				t_bg_rgb[pi],
				false,
				false,
				false
			)
	tbg.save_png("%s/ui/title_bg.png" % pack_dir)
	manifest["ui"]["title_bg"] = {
		"path": "ui/title_bg.png", "size": [256, 240], "bg_color": ChrDecoder.nes_color_hex(t_sky)
	}

	var cur_ab: int = prg[tnt_off + 960 + (18 >> 2) * 8 + (10 >> 2)]
	var cur_pi: int = _attr_palette_index(cur_ab, 18, 10)
	var tcur := ChrDecoder.PixelCanvas.new(8, 8)
	tcur.draw_tile(
		chr_rom, tbank, 1, RomVerifier.parse_hex(addrs["title_cursor_tile"]), 0, 0, t_bg_rgb[cur_pi]
	)
	tcur.save_png("%s/ui/title_cursor.png" % pack_dir)
	manifest["ui"]["title_cursor"] = {"path": "ui/title_cursor.png", "size": [8, 8]}

	for dpair in [["1p", addrs["title_driver_1p"]], ["2p", addrs["title_driver_2p"]]]:
		var full := ChrDecoder.PixelCanvas.new(256, 240)
		_draw_oam_list(
			full, prg, chr_rom, tbank, RomVerifier.parse_hex(dpair[1]) - cpu_base, t_sp_rgb
		)
		var bbox := full.non_transparent_bbox()
		var suffix: String = String(dpair[0])
		var rel := "ui/title_driver_%s.png" % suffix
		full.crop(bbox).save_png("%s/%s" % [pack_dir, rel])
		manifest["ui"]["title_driver_%s" % suffix] = {
			"path": rel,
			"size": [bbox.size.x, bbox.size.y],
			"anchor": [bbox.position.x, bbox.position.y],
		}


static func _bake_clear_cards(
	prg: PackedByteArray,
	chr_rom: PackedByteArray,
	cpu_base: int,
	profile: Dictionary,
	addrs: Dictionary,
	pack_dir: String,
	manifest: Dictionary
) -> void:
	var bonus_bank: int = int(addrs["bonus_bank"])

	for card in profile["clear_cards"]:
		var cname: String = String(card["name"])
		var pal_off: int = RomVerifier.parse_hex(card["pal_addr"]) - cpu_base
		var spr_off: int = RomVerifier.parse_hex(card["spr_addr"]) - cpu_base
		var attr_off: int = RomVerifier.parse_hex(card["attr_addr"]) - cpu_base
		var tile_off: int = RomVerifier.parse_hex(card["tile_addr"]) - cpu_base
		var start_row: int = int(card["start_row"])
		var nrows: int = int(card["rows"])

		var c_bg_rgb: Array[PackedByteArray] = []
		var c_sp_rgb: Array[PackedByteArray] = []
		_read_bg_sp_palettes(prg, pal_off, c_bg_rgb, c_sp_rgb)

		var full := ChrDecoder.PixelCanvas.new(256, 240)
		for ry in range(nrows):
			var abs_r: int = start_row + ry
			for rx in range(8):
				var abs_c: int = 4 + rx
				var ab: int = prg[attr_off + (abs_r >> 2) * 8 + (abs_c >> 2)]
				var pi: int = _attr_palette_index(ab, abs_r, abs_c)
				full.draw_tile(
					chr_rom,
					bonus_bank,
					1,
					prg[tile_off + ry * 8 + rx],
					abs_c * 8,
					abs_r * 8,
					c_bg_rgb[pi],
					false,
					false,
					false
				)
		_draw_oam_list(full, prg, chr_rom, bonus_bank, spr_off, c_sp_rgb)
		var bbox := full.non_transparent_bbox()
		var rel := "ui/%s.png" % cname
		full.crop(bbox).save_png("%s/%s" % [pack_dir, rel])
		manifest["ui"][cname] = {
			"path": rel, "size": [bbox.size.x, bbox.size.y], "after_stages": card["after_stages"]
		}

	var bpal := ChrDecoder.nes_pal4_rgb([0x0F, 0x22, 0x16, 0x20])
	var bb := ChrDecoder.PixelCanvas.new(16, 16)
	bb.draw_tile(chr_rom, bonus_bank, 1, 0xFC, 0, 0, bpal)
	bb.draw_tile(chr_rom, bonus_bank, 1, 0xFD, 8, 0, bpal)
	bb.draw_tile(chr_rom, bonus_bank, 1, 0xFE, 0, 8, bpal)
	bb.draw_tile(chr_rom, bonus_bank, 1, 0xFF, 8, 8, bpal)
	bb.save_png("%s/ui/bonus_balloon.png" % pack_dir)
	manifest["ui"]["bonus_balloon"] = {"path": "ui/bonus_balloon.png", "size": [16, 16]}


static func _bake_road_layouts(
	prg: PackedByteArray, cpu_base: int, addrs: Dictionary, pack_dir: String
) -> Error:
	var ptrs_addr: int = RomVerifier.parse_hex(addrs["road_layout_ptrs"])
	var count: int = int(addrs["road_layout_count"])
	var layouts: Array = []

	for i in range(count):
		var p: int = _r16(prg, cpu_base, ptrs_addr + i * 2) - cpu_base
		var t0: int = prg[p]
		var t1: int = prg[p + 1]
		p += 2
		var grid := PackedByteArray()
		var cur: int = 0
		while prg[p] != 0xFF and grid.size() < 512:
			var cnt: int = prg[p]
			var val: int = t0 if cur == 0 else t1
			for _k in range(cnt):
				if grid.size() >= 512:
					break
				grid.append(val)
			cur ^= 1
			p += 1

		var tiers: Array[String] = []
		for tier in range(4):
			var row_str := ""
			var row_start: int = tier * 128
			for col in range(128):
				row_str += "#" if grid[row_start + col] == 0x3D else "."
			tiers.append(row_str)
		layouts.append({"index": i, "tiers": tiers})

	return _write_json(
		"%s/data/road_layouts.json" % pack_dir,
		{
			"width_tiles": 128,
			"tier_y_px": [72, 120, 168, 216],
			"layouts": layouts,
		}
	)


static func _bake_audio(
	prg: PackedByteArray,
	cpu_base: int,
	profile: Dictionary,
	pack_dir: String,
	manifest: Dictionary,
	progress_cb: Callable
) -> Error:
	var audio_cfg: Dictionary = profile["audio"]
	var prg_audio := prg.duplicate()

	# Apply any profile-defined ROM music bugfixes in memory (e.g. cat_hit 384f sync)
	for patch in audio_cfg.get("patches", []):
		var off: int = RomVerifier.parse_hex(patch["addr"]) - cpu_base
		if prg_audio[off] == RomVerifier.parse_hex(patch["expected"]):
			prg_audio[off] = RomVerifier.parse_hex(patch["value"])

	var pitch_addr: int = RomVerifier.parse_hex(audio_cfg["pitch_table"])
	var dur_addr: int = RomVerifier.parse_hex(audio_cfg["dur_table"])
	var sfx_ptrs_addr: int = RomVerifier.parse_hex(audio_cfg["sfx_ptrs"])

	var jobs: Array = []
	for bgm in audio_cfg["bgm"]:
		var spec: Array = []
		for ch in bgm["channels"]:
			spec.append([int(ch[0]), RomVerifier.parse_hex(ch[1])])
		jobs.append([String(bgm["key"]), String(bgm["path"]), spec])
	for sfx in audio_cfg["sfx"]:
		var key: String = String(sfx["key"])
		var saddr: int = _r16(prg_audio, cpu_base, sfx_ptrs_addr + int(sfx["index"]) * 2)
		jobs.append([key, "audio/%s.wav" % key, [[1, saddr]]])
	jobs.append(
		[
			"sfx/crash_noise",
			"audio/sfx/crash_noise.wav",
			[[3, RomVerifier.parse_hex(audio_cfg["crash_noise_addr"])]]
		]
	)

	var total: int = jobs.size()
	for idx in range(total):
		var job: Array = jobs[idx]
		var key: String = job[0]
		var rel: String = job[1]
		var spec: Array = job[2]
		_emit_progress(progress_cb, "Baking %s..." % key, 0.50 + 0.48 * (float(idx) / float(total)))
		var res := ApuOfflineBaker.bake_track_to_wav(
			prg_audio, cpu_base, pitch_addr, dur_addr, spec, "%s/%s" % [pack_dir, rel]
		)
		if not bool(res.get("ok", false)):
			return int(res.get("error", FAILED)) as Error
		var is_loop: bool = bool(res["loop"])
		manifest["audio"][key] = {
			"path": rel,
			"loop": is_loop,
			"loop_begin": 0 if is_loop else -1,
			"loop_end": int(res["samples"]) if is_loop else -1,
			"sample_rate": int(res["sample_rate"]),
		}

	manifest["audio_aliases"] = audio_cfg.get("aliases", {}).duplicate()
	return OK
