class_name AudioController
extends Node
## BGMを1曲、効果音を指定数まで並行して再生する。

@export var music_bus: StringName = &"Master"
@export var sfx_bus: StringName = &"Master"
@export_range(1, 128) var max_sfx: int = 16

var _sfx_players: Array[AudioStreamPlayer] = []
var _playing: Dictionary[AudioStreamPlayer, AudioCue] = {}
var _pending: Dictionary[int, AudioCue] = {}
var _next_id := 0
var _music_id := 0

var _loads: Dictionary[String, AsyncResourceLoadRequest] = {}
# null は事前ロード中。解除された場合は完了後も登録しない。
var _cache: Dictionary[String, AudioStream] = {}

@onready var _music: AudioStreamPlayer = $MusicPlayer


## 自然終了時に音声への参照を外す。
func _ready() -> void:
	_music.finished.connect(_clear_player.bind(_music))


## ツリーを離れた後に読み込みが完了しても再生しない。
func _exit_tree() -> void:
	stop_all()


## 再生を開始、または同じBGMを継続できた場合にtrueを返す。[br]
## [param cue]: 再生する音声の設定。
func play_async(cue: AudioCue) -> bool:
	if not is_inside_tree() or not is_node_ready():
		return false
	if cue == null or not cue.has_valid_reference():
		return false

	var path := _resolve_path(cue)
	if cue.audio_reference == null and path.is_empty():
		return false

	var is_music := cue.audio_type == AudioCue.AudioType.MUSIC
	_next_id += 1
	var id := _next_id
	if is_music:
		_music_id = id
		if is_playing(cue):
			return true

	var stream := cue.audio_reference
	if stream == null:
		_pending[id] = cue
		stream = await _load_async(path)
		if not _pending.erase(id) or stream == null:
			return false
		if is_music and id != _music_id:
			return false

	var player := _music if is_music else _get_sfx_player()
	if player == null:
		return false
	player.stream = stream
	player.bus = music_bus if is_music else sfx_bus
	player.volume_linear = clampf(cue.volume, 0.0, 1.0)
	player.play()
	if not player.playing:
		_clear_player(player)
		return false
	_playing[player] = cue
	return true


## 同じ設定の重複再生と保留中の要求をすべて止める。[br]
## [param cue]: 停止対象のインスタンス。
func stop(cue: AudioCue) -> void:
	for id in _pending.keys():
		if _pending[id] == cue:
			_pending.erase(id)
	for player in _playing.keys():
		if _playing[player] == cue:
			_clear_player(player)


## 保留中の要求を含めて全音声を停止する。キャッシュは維持する。
func stop_all() -> void:
	_pending.clear()
	for player in _playing.keys():
		_clear_player(player)


## 読み込み中を除き、同じ設定で再生中の音声があるか。[br]
## [param cue]: 確認対象のインスタンス。
func is_playing(cue: AudioCue) -> bool:
	for player in _playing:
		if _playing[player] == cue and player.playing:
			return true
	return false


## パス指定の音声を事前に読み込んで保持する。[br]
## [param cue]: 保持する音声の設定。
func cache_async(cue: AudioCue) -> bool:
	var path := _resolve_path(cue)
	if path.is_empty():
		return false
	if _cache.get(path) != null:
		return true
	_cache[path] = null
	var stream := await _load_async(path)
	if not _cache.has(path):
		return false
	if stream == null:
		_cache.erase(path)
		return false
	_cache[path] = stream
	return true


## 再生を止めず、事前ロードによる保持を解除する。[br]
## [param cue]: 解除する音声の設定。
func release_cache(cue: AudioCue) -> void:
	_cache.erase(_resolve_path(cue))


## 事前ロードが完了して保持されているか。[br]
## [param cue]: 確認する音声の設定。
func is_cached(cue: AudioCue) -> bool:
	return _cache.get(_resolve_path(cue)) != null


## 直接参照は設定自身が保持するため対象外とする。[br]
## [param cue]: キーを求める音声の設定。
func _resolve_path(cue: AudioCue) -> String:
	if cue == null or cue.audio_reference != null:
		return ""
	return AsyncResourceLoadRequest.resolve_resource_path(cue.audio_path)


## 同じパスの読み込み要求を共有する。[br]
## [param path]: 正規化したリソースパス。
func _load_async(path: String) -> AudioStream:
	if _cache.get(path) != null:
		return _cache[path]
	if _loads.has(path):
		return (await _loads[path].get_resource_async()) as AudioStream

	var request := AsyncResourceLoadRequest.new(path)
	_loads[path] = request
	var stream := (await request.get_resource_async()) as AudioStream
	_loads.erase(path)
	return stream


## 空きプレイヤーを再利用し、必要なときだけ上限まで追加する。
func _get_sfx_player() -> AudioStreamPlayer:
	for player in _sfx_players:
		if not _playing.has(player):
			return player
	if _sfx_players.size() >= max_sfx:
		return null
	var player := AudioStreamPlayer.new()
	player.finished.connect(_clear_player.bind(player))
	add_child(player)
	_sfx_players.append(player)
	return player


## 再生状態と音声への参照を解除する。[br]
## [param player]: 停止または自然終了したプレイヤー。
func _clear_player(player: AudioStreamPlayer) -> void:
	player.stop()
	player.stream = null
	_playing.erase(player)
