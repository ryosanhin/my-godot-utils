extends SceneTree

const TestHelper := preload("res://test_helper/test_helper.gd")
var _helper := TestHelper.new(true)
var _directory := "user://settings_store_test_%d" % Time.get_ticks_usec()


## 初期化後に実行する。
func _initialize() -> void:
	_run.call_deferred()


## 一時ファイルだけを使用して読み書きと失敗時の契約を確認する。
func _run() -> void:
	_helper.change_test_name("設定の読み書きと失敗時の維持")
	var setup := DirAccess.make_dir_absolute(_directory)
	_helper.assert_equal(setup, OK, "専用ディレクトリを作成できる")
	if setup != OK:
		await _helper.finish(self, "SettingsStore")
		return
	var path := _directory.path_join("settings.cfg")
	var store := SettingsStore.new()
	store.set_value("other", "key", "keep")
	_helper.assert_equal(store.load_from(path), ERR_FILE_NOT_FOUND, "未作成ファイルのエラーを返す")
	_helper.assert_equal(store.get_value("other", "key"), "keep", "読み込み失敗時に既存データを維持する")
	store.set_value("audio", "master_volume", 0.25)
	_helper.assert_equal(store.save_to(path), OK, "複数セクションを保存できる")
	var restored := SettingsStore.new()
	_helper.assert_equal(restored.load_from(path), OK, "設定を復元できる")
	_helper.assert_equal(restored.get_value("audio", "master_volume"), 0.25, "型と値を復元する")
	_helper.assert_equal(restored.get_value("other", "key"), "keep", "他セクションも復元する")
	var malformed := _directory.path_join("malformed.cfg")
	var file := FileAccess.open(malformed, FileAccess.WRITE)
	_helper.assert_true(file != null, "破損ファイルを準備できる")
	if file != null:
		file.store_string("[audio\nmaster_volume=0.5")
		file.close()
		_helper.assert_not_equal(restored.load_from(malformed), OK, "破損をエラーとして返す（パーサーログは想定内）")
		_helper.assert_equal(restored.get_value("other", "key"), "keep", "破損時も既存データを維持する")
	_helper.assert_not_equal(store.save_to(_directory.path_join("missing/settings.cfg")), OK, "保存失敗を返す")
	for forbidden: String in ["res://settings.cfg", "user://../settings_store_forbidden_%d.cfg" % Time.get_ticks_usec(), "settings.cfg", "/tmp/settings.cfg"]:
		_helper.assert_equal(store.save_to(forbidden), ERR_INVALID_PARAMETER, "保存先をuser://内に限定する")
		_helper.assert_equal(store.load_from(forbidden), ERR_INVALID_PARAMETER, "読み込み先をuser://内に限定する")
	DirAccess.remove_absolute(path)
	if FileAccess.file_exists(malformed):
		DirAccess.remove_absolute(malformed)
	DirAccess.remove_absolute(_directory)
	await _helper.finish(self, "SettingsStore")
