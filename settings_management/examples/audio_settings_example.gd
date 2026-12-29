extends Control
## 保存の呼び出しと音声再生をゲーム側で組み合わせる例。

## インスペクターで指定するサンプル起動時の永続化設定。
@export var _persistence_enabled: bool = false

var _original_layout: AudioBusLayout
var _music_cue: AudioCue
var _sfx_cue: AudioCue

@onready var _settings: AudioSettings = %AudioSettings
@onready var _panel: AudioSettingsPanel = %AudioSettingsPanel
@onready var _controller: AudioController = %AudioController
@onready var _window: VBoxContainer = %SettingsWindow
@onready var _persistence: CheckBox = %PersistenceCheckBox
@onready var _status: Label = %StatusLabel
@onready var _open: Button = %OpenButton


## サンプル内だけで既存のバス例を適用する。子のreadyより先に初期値を指定する。
func _enter_tree() -> void:
	_original_layout = AudioServer.generate_bus_layout()
	AudioServer.set_bus_layout(preload("res://audio_management/examples/example_audio_bus_layout.tres"))
	var settings := get_node("AudioSettings") as AudioSettings
	settings.persistence_enabled = _persistence_enabled
	settings.persistence_failed.connect(_show_error, CONNECT_DEFERRED)


## ゲーム側で設定、UI、再生処理を接続する。
func _ready() -> void:
	_panel.bind_settings(_settings)
	_panel.sfx_preview_requested.connect(_preview_sfx)
	_persistence.set_pressed_no_signal(_settings.persistence_enabled)
	_persistence.toggled.connect(_change_persistence)
	%CloseButton.pressed.connect(_close_settings)
	_open.pressed.connect(_open_settings)
	%MusicButton.pressed.connect(_start_music)
	%StopButton.pressed.connect(_controller.stop_all)
	_music_cue = _make_cue(220.0, true)
	_sfx_cue = _make_cue(660.0, false)
	_status.text = "Changes apply immediately. Close settings to save."


## サンプルを抜けるときにバス構成を戻す。設定は保存しない。
func _exit_tree() -> void:
	if _original_layout != null:
		AudioServer.set_bus_layout(_original_layout)


## ゲーム側の閉じる処理でのみ保存を呼び出す。
func _close_settings() -> void:
	var error := _settings.save()
	_window.hide()
	_open.grab_focus()
	if error == OK:
		_status.text = "Saved to user://audio_settings_example.cfg" if _settings.persistence_enabled \
				else "Closed. Values stay in memory; persistence is OFF."


## 再表示でも同じ設定ノードを使用する。
func _open_settings() -> void:
	_window.show()
	_panel.get_initial_focus_control().grab_focus()


## デモの切り替え時は明示的に読み直す。保存は行わない。[br]
## [param enabled]: 永続化の有効・無効。
func _change_persistence(enabled: bool) -> void:
	_settings.persistence_enabled = enabled
	var error := _settings.load_settings()
	if error == OK:
		_status.text = "Persistence ON: loaded saved values." if enabled \
				else "Persistence OFF: defaults loaded without file access."


## 試聴ボタンから一度だけ再生する。
func _preview_sfx() -> void:
	_controller.play_async(_sfx_cue)


## ユーザー操作後にBGMを開始する（Webの再生制限にも対応する）。
func _start_music() -> void:
	_controller.play_async(_music_cue)


## ファイルアクセスの失敗を利用側で表示する。[br]
## [param error]: 読み込み・保存のエラー。
func _show_error(error: Error) -> void:
	_status.text = "File operation failed: %s (volume controls remain available)." % error_string(error)


## 外部素材不要の短いテスト音を作成する。[br]
## [param frequency]: 周波数。[br]
## [param looping]: BGMとしてループするか。
func _make_cue(frequency: float, looping: bool) -> AudioCue:
	var frames := 22050
	var bytes := PackedByteArray()
	bytes.resize(frames * 2)
	for index: int in range(frames):
		var envelope := 1.0 if looping else pow(1.0 - float(index) / frames, 3.0)
		var sample := sin(TAU * frequency * index / 22050.0) * envelope * 0.15
		bytes.encode_s16(index * 2, roundi(sample * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 22050
	stream.data = bytes
	if looping:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = frames
	var cue := AudioCue.new()
	cue.audio_type = AudioCue.AudioType.MUSIC if looping else AudioCue.AudioType.SFX
	cue.audio_stream = stream
	return cue
