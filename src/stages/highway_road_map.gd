class_name HighwayRoadMap
extends TileMapLayer

signal paint_progress_changed(painted: int, total: int)
signal all_roads_painted

const WORLD_WIDTH_TILES: int = 128
const TILE_SIZE: int = 8
const ROAD_COPIES: Array[int] = [-128, 0, 128]
const ROAD_SCORE_STEP: int = 16

var tier_y_px: Array[float] = [72.0, 120.0, 168.0, 216.0]
var total_paintable: int = 0
var painted_count: int = 0

var _tier_rows: Array[int] = [9, 15, 21, 27]
var _road_grid: Array[PackedByteArray] = []
var _tier0_paintable: int = 0
var _tier0_painted: int = 0
var _paint_score_accum: int = 0


func load_stage_road(
	stage_slug: String, layout_index: int, filter_mode: CanvasItem.TextureFilter
) -> void:
	_paint_score_accum = 0
	_build_tileset(stage_slug, filter_mode)
	_load_layout(layout_index)


func get_floor_y() -> float:
	return tier_y_px[tier_y_px.size() - 1]


func is_tier0_complete() -> bool:
	return _tier0_paintable > 0 and _tier0_painted >= _tier0_paintable


func find_safe_start_x(tier: int) -> float:
	if has_road_at(128.0, tier):
		return 128.0
	if tier >= 0 and tier < _road_grid.size():
		for col in range(WORLD_WIDTH_TILES):
			if _road_grid[tier][col] != 0:
				return float(col * TILE_SIZE + 4)
	return 128.0


func has_road_at(world_x: float, tier: int) -> bool:
	if tier < 0 or tier >= _road_grid.size():
		return false
	var col: int = int(floorf(HighwayMath.wrap_x(world_x) / float(TILE_SIZE))) & 127
	return _road_grid[tier][col] != 0


func has_2tile_road_at(world_x: float, tier: int, dir: int) -> bool:
	return has_road_at(world_x, tier) and has_road_at(world_x + float(dir * TILE_SIZE), tier)


func paint_road_at(world_x: float, tier: int) -> void:
	if tier < 0 or tier >= _road_grid.size():
		return
	var col: int = int(floorf(HighwayMath.wrap_x(world_x) / float(TILE_SIZE))) & 127
	if _road_grid[tier][col] != 1:
		return

	_road_grid[tier][col] = 2
	_set_cell_all_copies(col, _tier_rows[tier], Vector2i(1, 0))
	painted_count += 1
	if tier == 0:
		_tier0_painted += 1
	_paint_score_accum += 1
	if _paint_score_accum >= ROAD_SCORE_STEP:
		_paint_score_accum -= ROAD_SCORE_STEP
		GameState.add_score(100)

	paint_progress_changed.emit(painted_count, total_paintable)
	if painted_count >= total_paintable:
		all_roads_painted.emit()


func _build_tileset(stage_slug: String, filter_mode: CanvasItem.TextureFilter) -> void:
	var road_tex := AssetManager.get_stage_texture(stage_slug, "road_tiles")
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE_SIZE, TILE_SIZE)
	if road_tex != null:
		var atlas := TileSetAtlasSource.new()
		atlas.texture = road_tex
		atlas.texture_region_size = Vector2i(TILE_SIZE, TILE_SIZE)
		atlas.create_tile(Vector2i(0, 0))
		atlas.create_tile(Vector2i(1, 0))
		ts.add_source(atlas, 0)
	tile_set = ts
	texture_filter = filter_mode


func _load_layout(layout_index: int) -> void:
	clear()
	_road_grid.clear()
	total_paintable = 0
	painted_count = 0
	_tier0_paintable = 0
	_tier0_painted = 0

	var layout := AssetManager.get_road_layout(layout_index)
	var raw_ys: Array = layout.get("tier_y_px", [72, 120, 168, 216])
	tier_y_px.clear()
	_tier_rows.clear()
	for yv in raw_ys:
		var yi: int = int(yv)
		tier_y_px.append(float(yi))
		_tier_rows.append(yi >> 3)

	var tier_strings: Array = layout.get("tiers", [])
	for t in range(4):
		var row_bytes := PackedByteArray()
		row_bytes.resize(WORLD_WIDTH_TILES)
		row_bytes.fill(0)
		var row_str: String = String(tier_strings[t]) if t < tier_strings.size() else ""
		var tile_row: int = _tier_rows[t]

		for col in range(WORLD_WIDTH_TILES):
			var is_road: bool = (col < row_str.length() and row_str[col] == "#") or (t == 3)
			if is_road:
				row_bytes[col] = 1
				total_paintable += 1
				if t == 0:
					_tier0_paintable += 1
				_set_cell_all_copies(col, tile_row, Vector2i(0, 0))
		_road_grid.append(row_bytes)


func _set_cell_all_copies(col: int, tile_row: int, atlas_coords: Vector2i) -> void:
	for copy_off in ROAD_COPIES:
		set_cell(Vector2i(col + copy_off, tile_row), 0, atlas_coords)
