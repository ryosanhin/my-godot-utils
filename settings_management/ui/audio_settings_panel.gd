class_name AudioSettingsPanel
extends VBoxContainer
## 参照を渡されたAudioSettingsと表示を同期する。保存は行わない。

## ボタン操作でのみ通知する。再生処理はゲーム側で接続する。
signal sfx_preview_requested

@export var preview_enabled: bool = false

var _settings: AudioSettings

@onready var _master: VolumeSliderRow = %MasterVolumeRow
@onready var _music: VolumeSliderRow = %MusicVolumeRow
@onready var _sfx: VolumeSliderRow = %SfxVolumeRow
@onready var _reset: Button = %ResetButton
@onready var _preview: Button = %PreviewButton


## 表示操作を接続する。初期フォーカスは奪わない。
func _ready() -> void:
	_master.volume_changed.connect(_set_master)
	_music.volume_changed.connect(_set_music)
	_sfx.volume_changed.connect(_set_sfx)
	_reset.pressed.connect(_reset_volumes)
	_preview.pressed.connect(_request_preview)
	_preview.visible = preview_enabled
	_sync()


## 参照を差し替え、以前の通知接続を解除する。nullで操作を無効化する。[br]
## [param settings]: パネルより長く保持する設定ノード。
func bind_settings(settings: AudioSettings) -> void:
	if is_instance_valid(_settings) and _settings.changed.is_connected(_sync):
		_settings.changed.disconnect(_sync)
	_settings = settings
	if is_instance_valid(_settings):
		_settings.changed.connect(_sync)
	if is_node_ready():
		_sync()


## ゲーム側が画面を開いたときにフォーカスを設定するための対象を返す。
func get_initial_focus_control() -> Control:
	return _master.get_slider()


## モデルの値を通知なしで表示し、未接続なら操作を無効化する。
func _sync() -> void:
	if not is_node_ready():
		return
	var available := is_instance_valid(_settings)
	for row: VolumeSliderRow in [_master, _music, _sfx]:
		row.get_slider().editable = available
	_reset.disabled = not available
	_preview.disabled = not available
	if available:
		_master.display_volume(_settings.get_master_volume())
		_music.display_volume(_settings.get_music_volume())
		_sfx.display_volume(_settings.get_sfx_volume())


## マスター音量を更新する。[br]
## [param value]: 線形音量。
func _set_master(value: float) -> void:
	if is_instance_valid(_settings):
		_settings.set_master_volume(value)


## BGM音量を更新する。[br]
## [param value]: 線形音量。
func _set_music(value: float) -> void:
	if is_instance_valid(_settings):
		_settings.set_music_volume(value)


## 効果音音量を更新する。[br]
## [param value]: 線形音量。
func _set_sfx(value: float) -> void:
	if is_instance_valid(_settings):
		_settings.set_sfx_volume(value)


## 初期値を即時反映する。
func _reset_volumes() -> void:
	if is_instance_valid(_settings):
		_settings.reset_to_defaults()


## 試聴要求を一操作につき一度通知する。
func _request_preview() -> void:
	sfx_preview_requested.emit()
