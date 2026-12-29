extends SceneTree

const TestHelper := preload("res://test_helper/test_helper.gd")
const PanelScene := preload("res://settings_management/ui/audio_settings_panel.tscn")
const RowScene := preload("res://settings_management/ui/volume_slider_row.tscn")
var _helper := TestHelper.new(true)
var _directory := "user://audio_settings_panel_test_%d" % Time.get_ticks_usec()
var _changes: int = 0
var _row_changes: int = 0
var _previews: int = 0
var _last_row_value: float = 0.0


## 初期化後に実行する。
func _initialize() -> void:
	_run.call_deferred()


## モデル変更とUI操作を往復させ、保存が明示的であることを確認する。
func _run() -> void:
	_helper.change_test_name("UIの表示と即時反映・保存の分離")
	var setup := DirAccess.make_dir_absolute(_directory)
	_helper.assert_equal(setup, OK, "専用ディレクトリを作成できる")
	if setup != OK:
		await _helper.finish(self, "AudioSettingsPanel")
		return
	var settings := AudioSettings.new()
	settings.master_bus = &"NoUIBusMaster"
	settings.music_bus = &"NoUIBusMusic"
	settings.sfx_bus = &"NoUIBusSFX"
	settings.persistence_enabled = true
	settings.settings_path = _directory.path_join("settings.cfg")
	settings.default_master_volume = 0.42
	settings.default_music_volume = 0.63
	root.add_child(settings)
	settings.changed.connect(_count_change)
	var panel: AudioSettingsPanel = PanelScene.instantiate()
	panel.bind_settings(settings)
	panel.preview_enabled = true
	root.add_child(panel)
	_helper.assert_equal(_changes, 0, "初期表示で設定変更を通知しない")
	var slider := panel.get_initial_focus_control() as HSlider
	_helper.assert_equal(slider.value, 42.0, "初期値を百分率で表示する")
	_helper.assert_equal(slider.min_value, 0.0, "下限は0%")
	_helper.assert_equal(slider.max_value, 100.0, "上限は100%")
	_helper.assert_equal(slider.step, 1.0, "標準刻みは1%")
	panel.get_initial_focus_control().grab_focus()
	_helper.assert_true(slider.has_focus(), "ゲーム側から初期フォーカスを指定できる")
	# Rangeの変更シグナルはマウス・標準キーボード操作で共通。
	slider.value = 28.0
	_helper.assert_equal(settings.get_master_volume(), 0.28, "スライダー操作で即時反映する")
	_helper.assert_equal(_changes, 1, "モデル通知が循環しない")
	_helper.assert_false(FileAccess.file_exists(settings.settings_path), "操作だけでは保存しない")
	settings.set_master_volume(0.57)
	_helper.assert_equal(slider.value, 57.0, "外部の変更を表示へ同期する")
	_helper.assert_equal(_changes, 2, "外部変更も一度だけ通知する")
	var music_row := panel.get_node("%MusicVolumeRow") as VolumeSliderRow
	var sfx_row := panel.get_node("%SfxVolumeRow") as VolumeSliderRow
	music_row._title = "Music renamed"
	sfx_row._title = "Effects renamed"
	_helper.assert_equal(music_row.get_displayed_volume(), 0.63, "BGM初期値も同期する")
	music_row.get_slider().value = 33.0
	_helper.assert_equal(settings.get_music_volume(), 0.33, "BGM行はBGMだけを変更する")
	sfx_row.get_slider().value = 22.0
	_helper.assert_equal(settings.get_sfx_volume(), 0.22, "SFX行はSFXだけを変更する")
	panel.sfx_preview_requested.connect(_count_preview)
	var reset_button := panel.get_node("%ResetButton") as Button
	var preview_button := panel.get_node("%PreviewButton") as Button
	reset_button.text = "Reset renamed"
	preview_button.text = "Preview renamed"
	reset_button.pressed.emit()
	_helper.assert_equal(slider.value, 42.0, "リセット後にUIを同期する")
	preview_button.pressed.emit()
	_helper.assert_equal(_previews, 1, "試聴要求はボタン操作で一度発生する")
	_helper.assert_false(FileAccess.file_exists(settings.settings_path), "リセットでも保存しない")
	_helper.assert_equal(settings.save(), OK, "ゲーム側の保存APIで保存できる")
	var saved := FileAccess.get_file_as_bytes(settings.settings_path)
	slider.value = 19.0
	panel.hide()
	_helper.assert_equal(FileAccess.get_file_as_bytes(settings.settings_path), saved, "非表示化でも保存しない")
	panel.show()
	_helper.assert_equal(slider.value, 19.0, "再表示で値を維持する")
	panel.free()
	_helper.assert_equal(FileAccess.get_file_as_bytes(settings.settings_path), saved, "破棄でも保存しない")
	panel = PanelScene.instantiate()
	root.add_child(panel)
	_helper.assert_false((panel.get_initial_focus_control() as HSlider).editable, "未接続のパネルは操作を無効化する")
	panel.bind_settings(settings)
	_helper.assert_equal((panel.get_initial_focus_control() as HSlider).value, 19.0, "再生成してもモデルの値を表示する")
	settings.set_master_volume(0.004)
	var tiny_slider := panel.get_initial_focus_control() as HSlider
	_helper.assert_equal(tiny_slider.value, 1.0, "微小な正の音量は1%の位置に表示する")
	var tiny_label := tiny_slider.get_parent().get_node("%ValueLabel") as Label
	_helper.assert_equal(tiny_label.text, "1%", "微小な正の音量を0%と表示しない")
	_helper.assert_equal(settings.get_master_volume(), 0.004, "表示更新では内部の音量精度を維持する")
	tiny_slider.value = 0.0
	_helper.assert_equal(settings.get_master_volume(), 0.0, "1%の表示から0へ操作して無音にできる")
	_helper.assert_equal(tiny_label.text, "0%", "音量0は0%と表示する")
	var other := AudioSettings.new()
	other.master_bus = &"NoUIBusMaster"
	other.music_bus = &"NoUIBusMusic"
	other.sfx_bus = &"NoUIBusSFX"
	root.add_child(other)
	panel.bind_settings(other)
	panel.bind_settings(other)
	settings.set_master_volume(0.7)
	_helper.assert_equal((panel.get_initial_focus_control() as HSlider).value, 100.0, "参照差し替え後は古いモデルを監視しない")
	panel.bind_settings(null)
	_helper.assert_false((panel.get_initial_focus_control() as HSlider).editable, "参照解除で操作を無効化する")
	panel.free()
	other.free()
	var row: VolumeSliderRow = RowScene.instantiate()
	root.add_child(row)
	row.volume_changed.connect(_count_row_change)
	row.display_volume(0.123)
	_helper.assert_equal(row.get_displayed_volume(), 0.12, "表示のみ1%単位へ丸める")
	_helper.assert_equal(_row_changes, 0, "スクリプト更新はユーザー通知を出さない")
	row.get_slider().value = 13.0
	_helper.assert_equal(_row_changes, 1, "ユーザー変更は一度通知する")
	_helper.assert_equal(_last_row_value, 0.13, "百分率を線形音量として通知する")
	row.get_slider().grab_focus()
	await process_frame
	var key := InputEventKey.new()
	key.keycode = KEY_RIGHT
	key.pressed = true
	root.push_input(key)
	key = InputEventKey.new()
	key.keycode = KEY_RIGHT
	key.pressed = false
	root.push_input(key)
	await process_frame
	_helper.assert_equal(row.get_slider().value, 14.0, "標準の右キーで1%増やせる")
	row.display_volume(0.0)
	await process_frame
	var slider_position := row.get_slider().position
	var slider_size := row.get_slider().size
	row.display_volume(1.0)
	await process_frame
	_helper.assert_equal(row.get_slider().position, slider_position, "桁数でスライダー位置が変わらない")
	_helper.assert_equal(row.get_slider().size, slider_size, "桁数でスライダー幅が変わらない")
	row.free()
	settings.free()
	DirAccess.remove_absolute(_directory.path_join("settings.cfg"))
	DirAccess.remove_absolute(_directory)
	await _helper.finish(self, "AudioSettingsPanel")


## モデルの通知を数える。
func _count_change() -> void:
	_changes += 1


## 行の通知を数える。[br]
## [param value]: 線形音量。
func _count_row_change(value: float) -> void:
	_last_row_value = value
	_row_changes += 1


## 試聴要求を数える。
func _count_preview() -> void:
	_previews += 1
