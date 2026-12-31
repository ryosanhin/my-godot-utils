extends SceneTree

const TestHelper := preload("res://test_helper/test_helper.gd")
var _helper := TestHelper.new(true)
var _directory := "user://audio_settings_test_%d" % Time.get_ticks_usec()
var _path: String
var _notifications: int = 0
var _errors: int = 0
var _last_error: Error = OK
var _bus_names: Array[StringName] = [&"SettingsTestMaster", &"SettingsTestMusic", &"SettingsTestSFX"]


## 初期化後に実行する。
func _initialize() -> void:
	_run.call_deferred()


## 専用バスとファイルで検証し、終了時に全て復元する。
func _run() -> void:
	var setup := DirAccess.make_dir_absolute(_directory)
	_helper.assert_equal(setup, OK, "専用ディレクトリを作成できる")
	if setup != OK:
		await _helper.finish(self, "AudioSettings")
		return
	_path = _directory.path_join("settings.cfg")
	var original := AudioServer.generate_bus_layout()
	for bus: StringName in _bus_names:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	_test_memory_and_buses()
	_test_missing_bus()
	_test_persistence()
	_test_invalid_values()
	_test_save_errors()
	AudioServer.set_bus_layout(original)
	for file: String in DirAccess.get_files_at(_directory):
		DirAccess.remove_absolute(_directory.path_join(file))
	DirAccess.remove_absolute(_directory)
	await _helper.finish(self, "AudioSettings")


## インスペクターによる初期設定を再現する。まだツリーへ追加しない。[br]
## [param path]: このテストで使用する保存先。
func _new_settings(path: String) -> AudioSettings:
	var settings := AudioSettings.new()
	settings._settings_path = path
	settings._master_bus = _bus_names[0]
	settings._music_bus = _bus_names[1]
	settings._sfx_bus = _bus_names[2]
	return settings


## 通知回数を数える。
func _count_change() -> void:
	_notifications += 1


## 保存エラーの通知を数える。[br]
## [param error]: 通知されたエラー。
func _count_error(error: Error) -> void:
	_helper.assert_not_equal(error, OK, "失敗通知にはエラーを渡す")
	_errors += 1
	_last_error = error


## 線形値の適用、通知、初期値と現在値の独立性を確認する。
func _test_memory_and_buses() -> void:
	_helper.change_test_name("メモリ上の音量とバスへの適用")
	var settings := _new_settings(_path)
	_helper.assert_false(settings.persistence_enabled, "永続化の初期値はfalse")
	settings._default_music_volume = 0.65
	root.add_child(settings)
	_helper.assert_equal(settings.get_music_volume(), 0.65, "指定した初期音量を適用する")
	settings.changed.connect(_count_change)
	_notifications = 0
	settings.set_master_volume(0.4)
	settings.set_music_volume(0.3)
	settings.set_sfx_volume(0.2)
	_helper.assert_equal(_notifications, 3, "各変更につき一度通知する")
	_helper.assert_equal(settings.get_master_volume(), 0.4, "マスター値を取得できる")
	_helper.assert_equal(settings.get_music_volume(), 0.3, "BGM値を取得できる")
	_helper.assert_equal(settings.get_sfx_volume(), 0.2, "SE値を取得できる")
	for i: int in range(3):
		var actual := AudioServer.get_bus_volume_linear(AudioServer.get_bus_index(_bus_names[i]))
		_helper.assert_true(is_equal_approx(actual, [0.4, 0.3, 0.2][i]), "独立したバス音量を適用する（二重乗算しない）")
	settings.set_master_volume(0.4)
	settings.set_music_volume(NAN)
	settings.set_sfx_volume(INF)
	_helper.assert_equal(_notifications, 3, "同値と非有限値では通知しない")
	_helper.assert_equal(settings.get_music_volume(), 0.3, "非有限値を拒否する")
	settings.set_sfx_volume(0.0)
	_helper.assert_equal(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index(_bus_names[2])), 0.0, "0で無音になる")
	settings.set_sfx_volume(1.0)
	_helper.assert_equal(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index(_bus_names[2])), 1.0, "0から1へ復帰する")
	settings.set_master_volume(-1.0)
	settings.set_music_volume(2.0)
	_helper.assert_equal(settings.get_master_volume(), 0.0, "下限を適用する")
	_helper.assert_equal(settings.get_music_volume(), 1.0, "上限を適用する")
	_notifications = 0
	settings.reset_to_defaults()
	_helper.assert_equal(_notifications, 1, "リセットは一括通知する")
	_helper.assert_equal(settings.get_music_volume(), 0.65, "初期値を変更せず保持する")
	_helper.assert_equal(settings.save(), OK, "無効時の保存は正常なno-op")
	_helper.assert_false(FileAccess.file_exists(_path), "変更・リセット・保存でファイルを作成しない")
	settings.free()


## 存在しないバスを事前設定し、初期化時も変更時も他のバスへ誤適用しない。
func _test_missing_bus() -> void:
	_helper.change_test_name("欠落バスと正常バスの独立性")
	var settings := _new_settings(_path)
	settings._music_bus = &"NoSuchSettingsBus"
	settings._default_music_volume = 0.65
	var real_master := AudioServer.get_bus_volume_db(0)
	root.add_child(settings)
	_helper.assert_equal(AudioServer.get_bus_volume_db(0), real_master, "初期化時も欠落バスからMasterへ誤適用しない")
	settings.set_music_volume(0.1)
	_helper.assert_equal(AudioServer.get_bus_volume_db(0), real_master, "欠落バスからMasterへ誤適用しない")
	settings.set_sfx_volume(0.5)
	_helper.assert_true(is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index(_bus_names[2])), 0.5), "他の正常なバスは適用できる")
	settings.free()


## 変更と保存を分離し、既存ファイルと未知の項目を維持する。
func _test_persistence() -> void:
	_helper.change_test_name("任意の永続化と明示保存")
	var store := ConfigFile.new()
	store.set_value(AudioSettings.SECTION, "master_volume", 0.2)
	store.set_value(AudioSettings.SECTION, "unknown", "keep")
	store.set_value("display", "fullscreen", true)
	_helper.assert_equal(store.save(_path), OK, "既存設定を準備する")
	var original := FileAccess.get_file_as_bytes(_path)
	var settings := _new_settings(_path)
	root.add_child(settings)
	_helper.assert_equal(settings.get_master_volume(), 1.0, "無効時は既存ファイルを読み込まない")
	settings.set_master_volume(0.9)
	settings.reset_to_defaults()
	settings.save()
	settings.load_settings()
	_helper.assert_equal(FileAccess.get_file_as_bytes(_path), original, "無効時は既存ファイルを変更・削除しない")
	settings.free()
	settings = _new_settings(_path)
	settings.persistence_enabled = true
	root.add_child(settings)
	_helper.assert_equal(settings.get_master_volume(), 0.2, "有効時は保存値を復元する")
	_helper.assert_equal(settings.get_music_volume(), 1.0, "欠落項目は初期値を使用する")
	settings.set_master_volume(0.7)
	_helper.assert_equal(FileAccess.get_file_as_bytes(_path), original, "変更だけでは保存しない")
	settings.reset_to_defaults()
	_helper.assert_equal(FileAccess.get_file_as_bytes(_path), original, "リセットだけでも保存しない")
	settings.set_master_volume(0.7)
	# 初期化後に他機能が追加したキーも保存時に読み直す。
	store.set_value("display", "later", 123)
	_helper.assert_equal(store.save(_path), OK, "別機能の更新を準備する")
	_helper.assert_equal(settings.save(), OK, "明示呼び出しで保存する")
	var saved := FileAccess.get_file_as_bytes(_path)
	settings.set_master_volume(0.8)
	_helper.assert_equal(FileAccess.get_file_as_bytes(_path), saved, "次の明示保存までは保存済み値を維持する")
	var restored := _new_settings(_path)
	restored.persistence_enabled = true
	root.add_child(restored)
	_helper.assert_equal(restored.get_master_volume(), 0.7, "再生成後は最後の保存値を復元する")
	_helper.assert_equal(store.load(_path), OK, "保存結果を確認する")
	_helper.assert_equal(store.get_value(AudioSettings.SECTION, "unknown"), "keep", "未知の音声キーを維持する")
	_helper.assert_equal(store.get_value("display", "later"), 123, "後から追加された他セクションを維持する")
	restored.free()
	settings.free()
	DirAccess.remove_absolute(_path)
	settings = _new_settings(_path)
	settings.persistence_enabled = true
	root.add_child(settings)
	_helper.assert_equal(settings.get_master_volume(), 1.0, "有効時のファイル欠落も初期値で動作する")
	_helper.assert_false(FileAccess.file_exists(_path), "初期化時に新規ファイルを作らない")
	settings.free()


## 型不正・範囲外・非有限値・破損ファイルを確認する。
func _test_invalid_values() -> void:
	_helper.change_test_name("異常値とファイルエラー")
	var store := ConfigFile.new()
	store.set_value(AudioSettings.SECTION, "master_volume", "wrong")
	store.set_value(AudioSettings.SECTION, "music_volume", -2.0)
	store.set_value(AudioSettings.SECTION, "sfx_volume", 2.0)
	_helper.assert_equal(store.save(_path), OK, "不正値を含むファイルを準備する")
	var settings := _new_settings(_path)
	settings.persistence_enabled = true
	settings._default_master_volume = 0.6
	root.add_child(settings)
	_helper.assert_equal(settings.get_master_volume(), 0.6, "文字列は初期値に戻す")
	_helper.assert_equal(settings.get_music_volume(), 0.0, "保存値の下限を適用する")
	_helper.assert_equal(settings.get_sfx_volume(), 1.0, "保存値の上限を適用する")
	for invalid: Variant in [true, [], {}, null, NAN, INF, -INF]:
		store.set_value(AudioSettings.SECTION, "master_volume", invalid)
		store.set_value(AudioSettings.SECTION, "music_volume", 0.3)
		_helper.assert_equal(store.save(_path), OK, "異常値を保存できる")
		_helper.assert_equal(settings.load_settings(), OK, "読み込み可能な形式なら処理を継続する")
		_helper.assert_equal(settings.get_master_volume(), 0.6, "不正な型・非有限値だけを初期値に戻す")
		_helper.assert_equal(settings.get_music_volume(), 0.3, "正常項目を維持する")
	store.set_value(AudioSettings.SECTION, "master_volume", 0)
	_helper.assert_equal(store.save(_path), OK, "整数値の準備")
	settings.load_settings()
	_helper.assert_equal(settings.get_master_volume(), 0.0, "数値型の整数も受け入れる")
	_errors = 0
	settings.persistence_failed.connect(_count_error)
	var file := FileAccess.open(_path, FileAccess.WRITE)
	_helper.assert_true(file != null, "破損ファイルを準備できる")
	if file != null:
		file.store_string("[broken\nvolume=")
		file.close()
		var damaged := FileAccess.get_file_as_bytes(_path)
		var load_error := settings.load_settings()
		_helper.assert_not_equal(load_error, OK, "破損ファイルはエラーを返す（パーサーログは想定内）")
		_helper.assert_equal(_errors, 1, "読み込み失敗を一度通知する")
		_helper.assert_equal(_last_error, load_error, "読み込みの戻り値と同じエラーを通知する")
		_helper.assert_equal(FileAccess.get_file_as_bytes(_path), damaged, "初期化時に破損ファイルを上書きしない")
		settings.set_sfx_volume(0.4)
		_helper.assert_equal(settings.get_sfx_volume(), 0.4, "読み込み失敗後も音量変更できる")
		var save_error := settings.save()
		_helper.assert_not_equal(save_error, OK, "明示保存でも破損ファイルを上書きしない")
		_helper.assert_equal(_errors, 2, "明示保存の失敗も一度通知する")
		_helper.assert_equal(_last_error, save_error, "保存の戻り値と同じエラーを通知する")
		_helper.assert_equal(FileAccess.get_file_as_bytes(_path), damaged, "破損ファイルを維持する")
	settings.free()


## 保存先を事前設定し、初期化と明示保存のエラー通知を区別する。
func _test_save_errors() -> void:
	_helper.change_test_name("保存先のエラーと永続化の切り替え")
	var settings := _new_settings(_directory.path_join("missing/settings.cfg"))
	_errors = 0
	settings.persistence_failed.connect(_count_error)
	root.add_child(settings)
	_helper.assert_equal(_errors, 0, "永続化無効で初期化すると保存先のエラーを通知しない")
	settings.persistence_enabled = true
	var save_error := settings.save()
	_helper.assert_not_equal(save_error, OK, "保存失敗を呼び出し元へ返す")
	_helper.assert_equal(_errors, 1, "保存失敗を一度だけシグナルでも通知する")
	_helper.assert_equal(_last_error, save_error, "保存失敗の戻り値と通知が一致する")
	settings.set_master_volume(0.25)
	_helper.assert_equal(settings.get_master_volume(), 0.25, "保存失敗後も音量を利用できる")
	settings.free()
	settings = _new_settings("res://settings.cfg")
	_errors = 0
	settings.persistence_failed.connect(_count_error)
	root.add_child(settings)
	_helper.assert_equal(_errors, 0, "永続化無効なら不正パスでの初期化もエラーを通知しない")
	settings.persistence_enabled = true
	_helper.assert_equal(settings.save(), ERR_INVALID_PARAMETER, "res://保存を拒否する")
	_helper.assert_equal(_errors, 1, "不正な保存先のエラーも一度通知する")
	_helper.assert_equal(_last_error, ERR_INVALID_PARAMETER, "保存先の検証エラーを通知する")
	settings.persistence_enabled = false
	_helper.assert_equal(settings.save(), OK, "無効時は不正パスでもアクセスせず成功する")
	_helper.assert_equal(settings.load_settings(), OK, "無効時は不正パスを読み込まない")
	_helper.assert_equal(_errors, 1, "永続化無効の保存と読み込みはエラー通知を増やさない")
	settings.free()
