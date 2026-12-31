class_name AudioSettings
extends Node
## メモリ上の音量をAudio Busに適用する。永続化は明示的なsave()のみ。

## 値が変わったときに通知する。再読み込み・リセットも対象。
signal changed
## 初期化・読み込み・保存の失敗を通知する。
signal persistence_failed(error: Error)

const SECTION: String = "audio"

@export var persistence_enabled: bool = false
@export var _settings_path: String = "user://settings.cfg"
@export var _master_bus: StringName = &"Master"
@export var _music_bus: StringName = &"Music"
@export var _sfx_bus: StringName = &"SFX"
@export_range(0.0, 1.0, 0.01) var _default_master_volume: float = 1.0
@export_range(0.0, 1.0, 0.01) var _default_music_volume: float = 1.0
@export_range(0.0, 1.0, 0.01) var _default_sfx_volume: float = 1.0

var _master_volume: float = 1.0
var _music_volume: float = 1.0
var _sfx_volume: float = 1.0


## 配置時の初期値または保存値を適用する。
func _ready() -> void:
	load_settings()


## 現在のマスター音量を返す。
func get_master_volume() -> float:
	return _master_volume


## 現在のBGM音量を返す。
func get_music_volume() -> float:
	return _music_volume


## 現在の効果音音量を返す。
func get_sfx_volume() -> float:
	return _sfx_volume


## 有限値を0～1に収めて即時適用する。非有限値は無視する。[br]
## [param value]: 線形音量。
func set_master_volume(value: float) -> void:
	if not is_finite(value):
		return
	var previous := _master_volume
	_master_volume = clampf(value, 0.0, 1.0)
	_apply_bus(_master_bus, _master_volume)
	if previous != _master_volume:
		changed.emit()


## BGM音量を即時適用する。検証はマスター音量と同じ。[br]
## [param value]: 線形音量。
func set_music_volume(value: float) -> void:
	if not is_finite(value):
		return
	var previous := _music_volume
	_music_volume = clampf(value, 0.0, 1.0)
	_apply_bus(_music_bus, _music_volume)
	if previous != _music_volume:
		changed.emit()


## 効果音音量を即時適用する。検証はマスター音量と同じ。[br]
## [param value]: 線形音量。
func set_sfx_volume(value: float) -> void:
	if not is_finite(value):
		return
	var previous := _sfx_volume
	_sfx_volume = clampf(value, 0.0, 1.0)
	_apply_bus(_sfx_bus, _sfx_volume)
	if previous != _sfx_volume:
		changed.emit()


## 初期設定に戻す。保存しない。不正な初期値は1.0とする。
func reset_to_defaults() -> void:
	_set_volumes(
			_convert_volume(_default_master_volume, 1.0),
			_convert_volume(_default_music_volume, 1.0),
			_convert_volume(_default_sfx_volume, 1.0)
	)


## 保存値を読み直す。無効時はファイルに触れず初期値を適用する。
## 欠落・不正な項目は個別に初期値へ戻す。ファイル欠落は正常扱い。
func load_settings() -> Error:
	var store := SettingsStore.new()
	var error: Error = OK
	if persistence_enabled:
		error = store.load_from(_settings_path)
		if error == ERR_FILE_NOT_FOUND:
			error = OK
	_set_volumes(
			_convert_volume(
					store.get_value(SECTION, "master_volume", _default_master_volume),
					_convert_volume(_default_master_volume, 1.0)
			),
			_convert_volume(
					store.get_value(SECTION, "music_volume", _default_music_volume),
					_convert_volume(_default_music_volume, 1.0)
			),
			_convert_volume(
					store.get_value(SECTION, "sfx_volume", _default_sfx_volume),
					_convert_volume(_default_sfx_volume, 1.0)
			),
	)
	return _report(error)


## 明示的に保存する。無効時はファイルに触れずOKを返す。
## 最新ファイルの未知の設定を維持し、破損ファイルの上書きは拒否する。
func save() -> Error:
	if not persistence_enabled:
		return OK
	var store := SettingsStore.new()
	var error := store.load_from(_settings_path)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		return _report(error)
	store.set_value(SECTION, "master_volume", _master_volume)
	store.set_value(SECTION, "music_volume", _music_volume)
	store.set_value(SECTION, "sfx_volume", _sfx_volume)
	return _report(store.save_to(_settings_path))


## 型・有限性を検証して線形音量へ変換する。[br]
## [param value]: 保存値または初期値。[br]
## [param fallback]: 不正値の代替。
func _convert_volume(value: Variant, fallback: float) -> float:
	if not (value is float or value is int):
		return fallback
	var number := float(value)
	return clampf(number, 0.0, 1.0) if is_finite(number) else fallback


## 値をまとめて更新してから一度だけ通知する。[br]
## [param master]: マスター音量。[br]
## [param music]: BGM音量。[br]
## [param sfx]: 効果音音量。
func _set_volumes(master: float, music: float, sfx: float) -> void:
	var different := _master_volume != master or _music_volume != music or _sfx_volume != sfx
	_master_volume = master
	_music_volume = music
	_sfx_volume = sfx
	_apply_bus(_master_bus, master)
	_apply_bus(_music_bus, music)
	_apply_bus(_sfx_bus, sfx)
	if different:
		changed.emit()


## 存在するバスだけに適用する。muteフラグは変更しない。[br]
## [param bus]: バス名。[br]
## [param volume]: 検証済み線形音量。
func _apply_bus(bus: StringName, volume: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index >= 0:
		AudioServer.set_bus_volume_linear(index, volume)


## 呼び出し元とシグナル購読者の双方へエラーを伝える。[br]
## [param error]: 処理結果。
func _report(error: Error) -> Error:
	if error != OK:
		persistence_failed.emit(error)
	return error
