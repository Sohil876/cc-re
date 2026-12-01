extends Node

signal bgm_finished(key: String)

const BUS_BGM := "BGM"
const BUS_SFX := "SFX"
const SFX_POOL_SIZE := 6

var _bgm_player: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _current_bgm_key: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus(BUS_BGM)
	_ensure_bus(BUS_SFX)
	apply_volumes()

	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.bus = BUS_BGM
	_bgm_player.finished.connect(_on_bgm_finished)
	add_child(_bgm_player)

	for _i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = BUS_SFX
		add_child(p)
		_sfx_pool.append(p)


func _ensure_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	var idx: int = AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")


func apply_volumes() -> void:
	_set_bus_linear(BUS_BGM, SettingsManager.bgm_volume)
	_set_bus_linear(BUS_SFX, SettingsManager.sfx_volume)


func _set_bus_linear(bus_name: String, linear: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	AudioServer.set_bus_mute(idx, linear <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.001)))


func play_bgm(key: String, restart_if_same: bool = false) -> void:
	if key == _current_bgm_key and _bgm_player.playing and not restart_if_same:
		_bgm_player.stream_paused = false
		return
	var stream := AssetManager.get_audio_stream(key)
	if stream == null:
		return
	_current_bgm_key = key
	_bgm_player.stream = stream
	_bgm_player.stream_paused = false
	_bgm_player.play()


func set_bgm_paused(paused: bool) -> void:
	if _bgm_player != null:
		_bgm_player.stream_paused = paused


func stop_bgm() -> void:
	_bgm_player.stream_paused = false
	_bgm_player.stop()
	_current_bgm_key = ""


func is_bgm_playing() -> bool:
	return _bgm_player.playing and not _bgm_player.stream_paused


func play_sfx(key: String) -> void:
	var stream := AssetManager.get_audio_stream(key)
	if stream == null:
		return
	var p: AudioStreamPlayer = _sfx_pool[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_pool.size()
	p.stream = stream
	p.play()


func _on_bgm_finished() -> void:
	var finished_key := _current_bgm_key
	_current_bgm_key = ""
	if not finished_key.is_empty():
		bgm_finished.emit(finished_key)
