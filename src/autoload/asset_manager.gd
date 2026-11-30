extends Node

signal packs_reloaded

var _manifests: Dictionary = {}
var _core_textures: Dictionary = {}
var _stage_textures: Dictionary = {}
var _audio_cache: Dictionary = {}
var _road_layouts_cache: Dictionary = {}
var _loaded_stage_slug: String = ""


func _ready() -> void:
	PackBaker.cleanup_temp_files()
	reload_packs()


func reload_packs() -> void:
	_manifests.clear()
	_core_textures.clear()
	_stage_textures.clear()
	_audio_cache.clear()
	_road_layouts_cache.clear()
	_loaded_stage_slug = ""

	for pack_id in SettingsManager.pack_stack:
		var mpath := "%s/%s/pack.json" % [PackBaker.PACKS_ROOT, pack_id]
		if not FileAccess.file_exists(mpath):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(mpath))
		if parsed is Dictionary:
			_manifests[pack_id] = parsed

	packs_reloaded.emit()


func has_ready_base_pack() -> bool:
	return not _manifests.is_empty()


func get_outdated_pack_info() -> Dictionary:
	var profiles_by_id: Dictionary = {}
	for prof in RomVerifier.load_all_profiles():
		profiles_by_id[String(prof.get("profile_id", ""))] = prof

	for pack_id in SettingsManager.pack_stack:
		if not _manifests.has(pack_id):
			continue
		var m: Dictionary = _manifests[pack_id]
		var prof_id: String = String(m.get("rom_profile", ""))
		if not profiles_by_id.has(prof_id):
			continue
		var latest_ver: int = int(profiles_by_id[prof_id].get("baker_version", 1))
		var cur_ver: int = int(m.get("baker_version", 0))
		if cur_ver < latest_ver:
			var sha: String = String(m.get("rom_sha256", ""))
			var cached_rom := "%s/%s.nes" % [PackBaker.ROMS_CACHE_ROOT, sha]
			return {
				"pack_id": pack_id,
				"cached_rom_path":
				cached_rom if (not sha.is_empty() and FileAccess.file_exists(cached_rom)) else "",
			}
	return {}


func get_active_filter_mode() -> CanvasItem.TextureFilter:
	for pack_id in SettingsManager.pack_stack:
		if _manifests.has(pack_id):
			var mode: String = String(_manifests[pack_id].get("texture_filter", "nearest"))
			return (
				CanvasItem.TEXTURE_FILTER_LINEAR
				if mode == "linear"
				else CanvasItem.TEXTURE_FILTER_NEAREST
			)
	return CanvasItem.TEXTURE_FILTER_NEAREST


func get_ui_meta(key: String) -> Dictionary:
	for pack_id in SettingsManager.pack_stack:
		if not _manifests.has(pack_id):
			continue
		var ui_map: Dictionary = _manifests[pack_id].get("ui", {})
		if ui_map.has(key):
			return ui_map[key]
	return {}


func get_ui_texture(key: String) -> ImageTexture:
	var cache_key := "ui:" + key
	if _core_textures.has(cache_key):
		return _core_textures[cache_key]
	var found := _resolve_in_section("ui", key)
	if found.is_empty():
		return null
	var tex := _load_texture(found["abs_path"])
	if tex != null:
		_core_textures[cache_key] = tex
	return tex


func get_sprite_meta(key: String) -> Dictionary:
	for pack_id in SettingsManager.pack_stack:
		if not _manifests.has(pack_id):
			continue
		var sp_map: Dictionary = _manifests[pack_id].get("sprites", {})
		if sp_map.has(key):
			return sp_map[key]
	return {}


func get_sprite_texture(key: String) -> ImageTexture:
	var cache_key := "sp:" + key
	if _core_textures.has(cache_key):
		return _core_textures[cache_key]
	var found := _resolve_in_section("sprites", key)
	if found.is_empty():
		return null
	var tex := _load_texture(found["abs_path"])
	if tex != null:
		_core_textures[cache_key] = tex
	return tex


func build_strip_sprite_frames(anim_specs: Dictionary) -> SpriteFrames:
	var sf := SpriteFrames.new()
	if sf.has_animation("default"):
		sf.remove_animation("default")

	for anim_name in anim_specs.keys():
		var spec: Array = anim_specs[anim_name]
		var sp_key: String = String(spec[0])
		var fps: float = float(spec[1])
		var should_loop: bool = bool(spec[2])

		var tex := get_sprite_texture(sp_key)
		var meta := get_sprite_meta(sp_key)
		if tex == null or meta.is_empty():
			continue

		var fsize: Array = meta.get("frame_size", [tex.get_width(), tex.get_height()])
		var fw: int = int(fsize[0])
		var fh: int = int(fsize[1])
		var count: int = int(meta.get("frames", 1))

		sf.add_animation(anim_name)
		sf.set_animation_speed(anim_name, fps)
		sf.set_animation_loop(anim_name, should_loop)

		for i in range(count):
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(float(i * fw), 0.0, float(fw), float(fh))
			sf.add_frame(anim_name, atlas)

	return sf


func load_stage_cache(stage_slug: String) -> Dictionary:
	if _loaded_stage_slug != stage_slug:
		_stage_textures.clear()
		_loaded_stage_slug = stage_slug
	for pack_id in SettingsManager.pack_stack:
		if not _manifests.has(pack_id):
			continue
		var stages: Dictionary = _manifests[pack_id].get("stages", {})
		if stages.has(stage_slug):
			return stages[stage_slug]
	return {}


func get_stage_texture(stage_slug: String, field: String) -> ImageTexture:
	var cache_key := "st:%s:%s" % [stage_slug, field]
	if _stage_textures.has(cache_key):
		return _stage_textures[cache_key]
	for pack_id in SettingsManager.pack_stack:
		if not _manifests.has(pack_id):
			continue
		var stages: Dictionary = _manifests[pack_id].get("stages", {})
		if stages.has(stage_slug) and stages[stage_slug].has(field):
			var rel: String = String(stages[stage_slug][field])
			var abs_path := "%s/%s/%s" % [PackBaker.PACKS_ROOT, pack_id, rel]
			var tex := _load_texture(abs_path)
			if tex != null:
				_stage_textures[cache_key] = tex
				return tex
	return null


func get_road_layout(layout_index: int) -> Dictionary:
	if _road_layouts_cache.is_empty():
		for pack_id in SettingsManager.pack_stack:
			var lpath := "%s/%s/data/road_layouts.json" % [PackBaker.PACKS_ROOT, pack_id]
			if FileAccess.file_exists(lpath):
				var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(lpath))
				if parsed is Dictionary:
					_road_layouts_cache = parsed
					break

	var layouts: Array = _road_layouts_cache.get("layouts", [])
	if layouts.is_empty():
		return {}

	var idx: int = layout_index
	if idx >= layouts.size():
		idx = 8 + ((idx - 8) % maxi(1, layouts.size() - 8))
	return {
		"width_tiles": int(_road_layouts_cache.get("width_tiles", 128)),
		"tier_y_px": _road_layouts_cache.get("tier_y_px", [72, 120, 168, 216]),
		"tiers": layouts[idx].get("tiers", []),
	}


func get_audio_stream(key: String) -> AudioStreamWAV:
	var resolved_key := _resolve_audio_alias(key)
	if _audio_cache.has(resolved_key):
		return _audio_cache[resolved_key]

	for pack_id in SettingsManager.pack_stack:
		if not _manifests.has(pack_id):
			continue
		var audio_map: Dictionary = _manifests[pack_id].get("audio", {})
		if audio_map.has(resolved_key):
			var meta: Dictionary = audio_map[resolved_key]
			var abs_path := "%s/%s/%s" % [PackBaker.PACKS_ROOT, pack_id, String(meta["path"])]
			if not FileAccess.file_exists(abs_path):
				continue
			var wav := AudioStreamWAV.load_from_file(abs_path)
			if wav == null:
				continue
			if bool(meta.get("loop", false)):
				wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
				wav.loop_begin = int(meta.get("loop_begin", 0))
				wav.loop_end = int(meta.get("loop_end", 0))
			else:
				wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
			_audio_cache[resolved_key] = wav
			return wav
	return null


func _resolve_audio_alias(key: String) -> String:
	for pack_id in SettingsManager.pack_stack:
		if not _manifests.has(pack_id):
			continue
		var aliases: Dictionary = _manifests[pack_id].get("audio_aliases", {})
		if aliases.has(key):
			return String(aliases[key])
	return key


func _resolve_in_section(section: String, key: String) -> Dictionary:
	for pack_id in SettingsManager.pack_stack:
		if not _manifests.has(pack_id):
			continue
		var sec: Dictionary = _manifests[pack_id].get(section, {})
		if sec.has(key):
			var rel: String = String(sec[key]["path"])
			var abs_path := "%s/%s/%s" % [PackBaker.PACKS_ROOT, pack_id, rel]
			if FileAccess.file_exists(abs_path):
				return {"pack_id": pack_id, "meta": sec[key], "abs_path": abs_path}
	return {}


func _load_texture(abs_path: String) -> ImageTexture:
	var img := Image.load_from_file(abs_path)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)
