class_name VolumeSliderRow
extends HBoxContainer
## 音量を百分率で表示する共通行。表示更新では通知しない。

signal volume_changed(value: float)

## インスペクターで指定する行の表示名。
@export var _title: String = "Volume"

@onready var _name_label: Label = %NameLabel
@onready var _slider: HSlider = %VolumeSlider
@onready var _value_label: Label = %ValueLabel


## 行名とユーザー操作時の通知を設定する。
func _ready() -> void:
	_name_label.text = _title
	_slider.value_changed.connect(_on_value_changed)
	_value_label.theme_changed.connect(_update_label_width)
	_update_label_width()
	display_volume(1.0)


## 通知なしで表示を更新する。正の音量は最低1%で表示し、非有限値は無視する。[br]
## [param value]: 線形音量。
func display_volume(value: float) -> void:
	if not is_finite(value):
		return
	var percent := clampf(value, 0.0, 1.0) * 100.0
	if percent > 0.0:
		percent = maxf(1.0, percent)
	_slider.set_value_no_signal(percent)
	_update_label(_slider.value)


## 現在の表示値を線形音量で返す。
func get_displayed_volume() -> float:
	return _slider.value / 100.0


## ゲーム側から初期フォーカスを指定するための操作対象を返す。
func get_slider() -> HSlider:
	return _slider


## ユーザー操作を線形音量に変換して通知する。[br]
## [param percent]: スライダーの百分率。
func _on_value_changed(percent: float) -> void:
	_update_label(percent)
	volume_changed.emit(percent / 100.0)


## 桁数によらず固定幅のラベル内で百分率を表示する。[br]
## [param percent]: 表示する百分率。
func _update_label(percent: float) -> void:
	_value_label.text = "%d%%" % roundi(percent)


## Theme変更時も百分率の全桁を収める幅を確保する。
func _update_label_width() -> void:
	var font := _value_label.get_theme_font("font")
	var size := _value_label.get_theme_font_size("font_size")
	var width: float = 0.0
	for percent: int in range(101):
		width = maxf(width, font.get_string_size("%d%%" % percent, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)
	_value_label.custom_minimum_size.x = ceilf(width)
