class_name AudioController
extends Node
## BGMを1曲、効果音を指定数まで並行して再生する。

@export var music_bus: StringName = &"Master"
@export var sfx_bus: StringName = &"Master"
@export_range(1, 128) var max_sfx: int = 16

var _music_cue: AudioCue
var _music_generation := 0
var _sfx_generation := 0

var _loads: Dictionary[String, AsyncResourceLoadRequest] = {}
# null は事前ロード中。解除された場合は完了後も登録しない。
var _cache: Dictionary[String, AudioStream] = {}

@onready var _music: AudioStreamPlayer = $MusicPlayer
@onready var _sfx: AudioStreamPlayer = $SFXPlayer


## コントローラーごとに効果音の上限を設定する。
func _ready() -> void:
	_music.finished.connect(_clear_music)
	(_sfx.stream as AudioStreamPolyphonic).polyphony = max_sfx
	_sfx.bus = sfx_bus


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
	if cue.audio_stream == null and path.is_empty():
		return false

	var is_music := cue.audio_type == AudioCue.AudioType.MUSIC
	if is_music:
		_music_generation += 1
		if _music_cue == cue and is_music_playing():
			return true

	var stream := cue.audio_stream
	if stream == null:
		# MUSICは新しい要求または停止、SFXは全停止だけで世代が変わる。
		var generation := _music_generation if is_music else _sfx_generation
		stream = await _load_async(path)
		if stream == null or generation != (_music_generation if is_music else _sfx_generation):
			return false

	var volume := clampf(cue.volume, 0.0, 1.0)
	if not is_music:
		return _play_sfx(stream, volume)

	_music.stream = stream
	_music.bus = music_bus
	_music.volume_linear = volume
	_music.play()
	if not _music.playing:
		_clear_music()
		return false
	_music_cue = cue
	return true


## 切り替え待ちを含めてBGMを停止する。
func stop_music() -> void:
	_music_generation += 1
	if _music != null:
		_music.stop()
		_clear_music()


## 読み込み待ちだけの状態を除き、BGMを再生中か。
func is_music_playing() -> bool:
	return _music != null and _music.playing


## 保留分を含めて全音声を停止する。キャッシュは維持する。
func stop_all() -> void:
	stop_music()
	_sfx_generation += 1
	if _sfx != null:
		_sfx.stop()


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
	if cue == null or cue.audio_stream != null:
		return ""
	return AsyncResourceLoadRequest.resolve_resource_path(cue.audio_reference)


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


## 自然終了時は次の曲の読み込みを取り消さず、現在の参照だけを外す。
func _clear_music() -> void:
	_music.stream = null
	_music_cue = null


## 初回と全停止後にプレイヤーを起動し、現在の再生枠を使う。[br]
## [param stream]: 単発の効果音。[br]
## [param volume]: 線形音量。
func _play_sfx(stream: AudioStream, volume: float) -> bool:
	if not _sfx.playing:
		_sfx.play()
	if not _sfx.has_stream_playback():
		return false
	var playback := _sfx.get_stream_playback() as AudioStreamPlaybackPolyphonic
	return playback.play_stream(
			stream, 0.0, linear_to_db(volume), 1.0, _sfx.playback_type, _sfx.bus
	) != AudioStreamPlaybackPolyphonic.INVALID_ID
