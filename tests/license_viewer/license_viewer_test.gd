extends SceneTree

const TestHelper := preload("res://test_helper/test_helper.gd")
const Provider := preload("res://license_viewer/godot_license_provider.gd")
const ViewerScene := preload("res://license_viewer/license_viewer.tscn")

const FIRST := "日本語とEnglish\n[b]literal[/b] <>&%\\\n\nLast line\n"
var _second := "Second license\n" + "long_path_without_spaces/".repeat(60)

var _helper := TestHelper.new(false)
var _directory: String
var _paths: Array[String] = []
var _closed_count := 0
var _behind_clicks := 0

class InputProbe extends Node:
	var count := 0

	## 背面まで到達した未処理イベントを数える。[br]
	## [param _event]: 未処理の入力イベント。
	func _unhandled_input(_event: InputEvent) -> void:
		count += 1


## 初期化完了後にテストを開始する。
func _initialize() -> void:
	_run.call_deferred()


## 実API、ファイル、入力、破棄を検証し、異常系は別プロセスでログまで確認する。
func _run() -> void:
	if "--file-errors" in OS.get_cmdline_user_args():
		await _test_file_errors()
		await _helper.finish(self, "ExpectedFileErrors")
		return
	if "--cancel-errors" in OS.get_cmdline_user_args():
		await _test_invalid_cancel_actions()
		await _helper.finish(self, "ExpectedCancelWarnings")
		return
	_test_provider()
	if not _create_files():
		await _helper.finish(self, "LicenseViewer")
		return
	await _test_viewer()
	await _test_close_input()
	await _test_cancel_actions()
	_test_cancel_warning_process()
	_test_error_process()
	_cleanup()
	await _helper.finish(self, "LicenseViewer")


## 全partsの対応関係と全APIの原文が欠落しないことを確認する。
func _test_provider() -> void:
	_helper.change_test_name("GodotLicenseProvider")
	var sections := Provider.get_sections()
	var text := "\n\n".join(sections)
	_helper.assert_false(Engine.get_license_text().is_empty(), "本体ライセンスを取得できる")
	_helper.assert_true(Engine.get_license_text() in text, "本体の全文を保持する")
	var components := Engine.get_copyright_info()
	_helper.assert_false(components.is_empty(), "コンポーネント情報を取得できる")
	var complete := true
	for component in components:
		complete = complete and str(component["name"]) in text
		for part: Dictionary in component["parts"]:
			complete = complete and str(part["license"]) in text
			for file: String in part["files"]:
				complete = complete and file in text
			for owner: String in part["copyright"]:
				complete = complete and owner in text
	_helper.assert_true(complete, "全コンポーネント・partsの情報を保持する")
	var licenses := Engine.get_license_info()
	_helper.assert_false(licenses.is_empty(), "ライセンス辞書を取得できる")
	for identifier: String in licenses:
		complete = complete and identifier in text and str(licenses[identifier]) in text
	_helper.assert_true(complete, "全識別子と本文を保持する")
	var fixture: Array[Dictionary] = [{"name": "component", "parts": [
		{"files": ["first/file"], "copyright": ["Owner A"], "license": "A or B"},
		{"files": ["second/file", "third/file"], "copyright": ["Owner B", "Owner C"], "license": "C and D"},
	]}]
	var formatted := Provider.format_copyrights(fixture)
	_helper.assert_true("first/file\nCopyright:\nOwner A\nLicense: A or B" in formatted, "1番目の対応を保持する")
	_helper.assert_true("second/file\nthird/file\nCopyright:\nOwner B\nOwner C\nLicense: C and D" in formatted, "2番目の対応と複合識別子を保持する")
	_helper.assert_true("A or B\n\nraw\n[b]text[/b]\n" in Provider.format_licenses({"A or B": "raw\n[b]text[/b]\n"}), "本文と識別子を改変しない")


## テスト専用ディレクトリに既知の3ファイルだけを生成する。
func _create_files() -> bool:
	_directory = "user://license_viewer_test_%d" % Time.get_ticks_usec()
	var error := DirAccess.make_dir_absolute(_directory)
	_helper.assert_equal(error, OK, "専用ディレクトリを作成する")
	if error != OK:
		return false
	var texts := [FIRST, _second, ""]
	for index in texts.size():
		var path := _directory.path_join("%d.txt" % index)
		var file := FileAccess.open(path, FileAccess.WRITE)
		_helper.assert_true(file != null, "一時ファイルを作成する")
		if file == null:
			_cleanup()
			return false
		_paths.append(path)
		file.store_string(texts[index])
		file.close()
	return true


## シーンとファイル順、長文レイアウト、各終了経路、背景GUIへの遮断を確認する。
func _test_viewer() -> void:
	_helper.change_test_name("表示と入力")
	root.size = Vector2i(1280, 720)
	var behind := Button.new()
	behind.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	behind.pressed.connect(_on_behind_pressed)
	root.add_child(behind)
	var viewer := _new_viewer([_paths[0], _paths[1]])
	await _settle()
	var text := viewer.get_display_text()
	_helper.assert_true(text.begins_with(FIRST + "\n\n" + _second), "指定順で原文を保持する")
	_helper.assert_true(text.find(_second) < text.find(Engine.get_license_text()), "ゲームの後にGodotを表示する")
	_helper.assert_equal(viewer.cancel_action, &"ui_cancel", "初期アクションはui_cancel")
	for property in viewer.get_property_list():
		if property.name == "cancel_action":
			_helper.assert_equal(property.type, TYPE_STRING_NAME, "アクション名はStringName")
			_helper.assert_equal(property.hint, PROPERTY_HINT_INPUT_NAME, "標準の入力アクション選択を使用する")
			_helper.assert_equal(property.hint_string, "show_builtin", "ビルトインも選択対象に含める")
	var close_button := viewer.get_node("%CloseButton") as Button
	_helper.assert_equal(close_button.tooltip_text, "Close", "ツールチップに固定キーを表示しない")
	_helper.assert_equal(close_button.action_mode, BaseButton.ACTION_MODE_BUTTON_RELEASE, "閉じるボタンは標準の解放時動作")
	var scroll := viewer.get_node("%ScrollContainer") as ScrollContainer
	_helper.assert_true(close_button.has_focus(), "表示直後に閉じるボタンへフォーカスする")
	_helper.assert_true(close_button.icon != null and close_button.icon.get_width() == 64, "SVGをインポートできる")
	var labels := viewer.find_children("*", "RichTextLabel", true, false)
	_helper.assert_equal((labels[0] as RichTextLabel).get_parsed_text(), FIRST, "BBCodeを解釈しない")
	_helper.assert_equal((labels[0] as RichTextLabel).auto_translate_mode, Node.AUTO_TRANSLATE_MODE_DISABLED, "本文の翻訳を無効にする")
	for size in [Vector2i(1280, 720), Vector2i(640, 360), Vector2i(1600, 900)]:
		root.size = size
		await _settle()
		_helper.assert_true(scroll.get_h_scroll_bar().max_value <= scroll.size.x + 1, "長いパスでも横スクロールを必要としない")
		for label: RichTextLabel in labels:
			_helper.assert_true(label.size.x <= scroll.size.x + 1 and label.get_content_width() <= label.size.x + 1, "本文が表示幅に収まる")
		_helper.assert_true(close_button.get_global_rect().end.x <= root.get_visible_rect().size.x, "閉じるボタンが画面内に収まる")
		_helper.assert_true(scroll.get_global_rect().end.y <= root.get_visible_rect().size.y, "スクロール領域が画面内に収まる")
		_helper.assert_true(scroll.size.y > 0 and scroll.get_v_scroll_bar().max_value > scroll.size.y, "本文の縦スクロール領域がある")
	_action("ui_end")
	await _settle()
	_helper.assert_true(scroll.scroll_vertical > 0, "キー操作で末尾へスクロールする")
	_helper.assert_true(absf(scroll.get_v_scroll_bar().value - (scroll.get_v_scroll_bar().max_value - scroll.get_v_scroll_bar().page)) <= 1, "末尾まで到達する")
	_action("ui_home")
	_helper.assert_equal(scroll.scroll_vertical, 0, "先頭へ戻れる")
	_action("ui_down")
	_helper.assert_true(scroll.scroll_vertical > 0, "方向入力でスクロールする")
	_action("ui_focus_next")
	_helper.assert_true(scroll.get_v_scroll_bar().has_focus(), "Tabでスクロールバーへ移動する")
	_action("ui_focus_next")
	_helper.assert_true(close_button.has_focus(), "フォーカスがビューア内で循環する")
	await _click(scroll.get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
	_helper.assert_false(viewer.is_queued_for_deletion(), "パネル内部のクリックでは閉じない")
	await _click(Vector2(1, 1), MOUSE_BUTTON_WHEEL_DOWN)
	_helper.assert_false(viewer.is_queued_for_deletion(), "背景のホイールでは閉じない")
	viewer.close_on_background_click = false
	await _click(Vector2(1, 1), MOUSE_BUTTON_LEFT)
	_helper.assert_false(viewer.is_queued_for_deletion(), "無効時は背景クリックで閉じない")
	_helper.assert_equal(_behind_clicks, 0, "背景のGUIへクリックを通さない")
	var reference: WeakRef = weakref(viewer)
	await _click(close_button.get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
	_helper.assert_equal(_closed_count, 1, "閉じるボタンで1回通知する")
	_helper.assert_null(reference.get_ref(), "終了後に破棄される")

	viewer = _new_viewer([])
	_helper.assert_true(Engine.get_license_text() in viewer.get_display_text(), "未指定でもGodot情報を表示する")
	reference = weakref(viewer)
	_action("ui_cancel")
	viewer.close()
	_action("ui_cancel")
	_helper.assert_equal(_closed_count, 2, "キャンセルとcloseの競合でも1回通知する")
	await _settle()
	_helper.assert_null(reference.get_ref(), "キャンセル後に破棄される")

	viewer = _new_viewer([])
	await _settle()
	reference = weakref(viewer)
	await _click(Vector2(1, 1), MOUSE_BUTTON_LEFT)
	_helper.assert_equal(_closed_count, 3, "有効時は背景クリックで終了する")
	_helper.assert_null(reference.get_ref(), "背景クリック後に破棄される")
	_helper.assert_equal(_behind_clicks, 0, "終了クリックも背面へ伝播しない")
	viewer = _new_viewer([])
	viewer.queue_free()
	await _settle()
	_helper.assert_equal(_closed_count, 3, "呼び出し元の破棄ではclosedを通知しない")
	behind.queue_free()


## フレームをまたぐ終了入力と、ドラッグの開始・終了位置を検証する。
func _test_close_input() -> void:
	_helper.change_test_name("終了入力の押下と解放")
	var probe := InputProbe.new()
	root.add_child(probe)
	var viewer := _new_viewer([])
	await _settle()
	var count := _closed_count
	_send_action("ui_cancel", false)
	_helper.assert_false(viewer.is_queued_for_deletion(), "解放だけでは終了しない")
	_send_action("ui_cancel", true)
	_helper.assert_false(viewer.is_queued_for_deletion(), "押下時には終了しない")
	await _settle()
	_helper.assert_equal(_closed_count, count, "押下後も次のフレームまで表示する")
	_send_action("ui_cancel", false)
	viewer.close()
	_helper.assert_equal(_closed_count, count + 1, "解放後のcloseとの競合でも1回通知する")
	await _settle()
	_helper.assert_equal(probe.count, 0, "別フレームの押下・解放を背面へ渡さない")

	viewer = _new_viewer([])
	await _settle()
	var pressed := _key(KEY_ESCAPE, true)
	root.push_input(pressed, true)
	var repeat := _key(KEY_ESCAPE, true)
	repeat.echo = true
	root.push_input(repeat, true)
	_helper.assert_false(viewer.is_queued_for_deletion(), "キーリピートで終了しない")
	# ui_cancelに標準で割り当てられた別の物理入力。
	var joy := InputEventJoypadButton.new()
	joy.button_index = JOY_BUTTON_B
	joy.pressed = true
	root.push_input(joy, true)
	joy = joy.duplicate() as InputEventJoypadButton
	joy.pressed = false
	root.push_input(joy, true)
	_helper.assert_false(viewer.is_queued_for_deletion(), "別の物理入力の押下・解放では終了しない")
	var other_device := _key(KEY_ESCAPE, false)
	other_device.device = 1
	root.push_input(other_device, true)
	_helper.assert_false(viewer.is_queued_for_deletion(), "別デバイスの解放では終了しない")
	await _settle()
	root.push_input(_key(KEY_ESCAPE, false), true)
	_helper.assert_true(viewer.is_queued_for_deletion(), "記録したキーの解放で終了する")
	_helper.assert_equal(probe.count, 0, "物理入力も背面へ渡さない")
	await _settle()

	viewer = _new_viewer([])
	await _settle()
	root.push_input(_key(KEY_ESCAPE, true), true)
	root.focus_exited.emit()
	root.push_input(_key(KEY_ESCAPE, false), true)
	_helper.assert_false(viewer.is_queued_for_deletion(), "フォーカス喪失後の解放で終了しない")
	root.push_input(repeat, true)
	root.push_input(_key(KEY_ESCAPE, false), true)
	_helper.assert_false(viewer.is_queued_for_deletion(), "リピートから新たに押下を記録しない")
	_action("ui_cancel")
	_helper.assert_true(viewer.is_queued_for_deletion(), "同一フレームの押下・解放でも終了する")
	await _settle()

	viewer = _new_viewer([])
	await _settle()
	_send_action("ui_cancel", true)
	viewer.close()
	_helper.assert_true(viewer.is_queued_for_deletion(), "外部closeは解放を待たない")
	_send_action("ui_cancel", false)
	await _settle()
	probe.queue_free()

	viewer = _new_viewer([])
	await _settle()
	var button_position := (viewer.get_node("%CloseButton") as Button).get_global_rect().get_center()
	_mouse_button(button_position, MOUSE_BUTTON_LEFT, true)
	await _settle()
	_helper.assert_false(viewer.is_queued_for_deletion(), "標準Buttonも押下中は終了しない")
	_mouse_button(button_position, MOUSE_BUTTON_LEFT, false)
	_helper.assert_true(viewer.is_queued_for_deletion(), "標準Buttonの解放時に終了する")
	await _settle()

	_helper.change_test_name("背景クリックの開始・終了位置")
	var behind := Button.new()
	behind.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	behind.pressed.connect(_on_behind_pressed)
	root.add_child(behind)
	viewer = _new_viewer([])
	await _settle()
	var inside := (viewer.get_node("%ScrollContainer") as Control).get_global_rect().get_center()
	var outside := Vector2(1, 1)
	for positions in [[outside, inside], [inside, outside], [inside, inside]]:
		_mouse_button(positions[0], MOUSE_BUTTON_LEFT, true)
		await process_frame
		_mouse_button(positions[1], MOUSE_BUTTON_LEFT, false)
		await _settle()
		_helper.assert_false(viewer.is_queued_for_deletion(), "両端が背景でなければ終了しない")
	await _click(outside, MOUSE_BUTTON_RIGHT)
	_helper.assert_false(viewer.is_queued_for_deletion(), "右クリックでは終了しない")
	_mouse_button(outside, MOUSE_BUTTON_LEFT, true)
	root.focus_exited.emit()
	_mouse_button(outside, MOUSE_BUTTON_LEFT, false)
	_helper.assert_false(viewer.is_queued_for_deletion(), "フォーカス喪失時に背景押下も解除する")
	_mouse_button(outside, MOUSE_BUTTON_LEFT, true)
	await process_frame
	_mouse_button(outside, MOUSE_BUTTON_LEFT, false)
	_helper.assert_true(viewer.is_queued_for_deletion(), "背景で押して背景で離すと終了する")
	await _settle()
	_helper.assert_equal(_behind_clicks, 0, "ドラッグと終了クリックを背面GUIへ渡さない")
	behind.queue_free()


## 独自アクションの物理入力と、設定変更時の押下解除を検証する。
func _test_cancel_actions() -> void:
	_helper.change_test_name("キャンセルアクション設定")
	var before := _input_map_snapshot()
	var action := StringName("license_viewer_cancel_%d" % Time.get_ticks_usec())
	_helper.assert_false(InputMap.has_action(action), "テスト名が既存アクションと重複しない")
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	InputMap.action_add_event(action, _key(KEY_X, true))
	InputMap.action_add_event(action, _key(KEY_Y, true))
	var joy := InputEventJoypadButton.new()
	joy.button_index = JOY_BUTTON_B
	InputMap.action_add_event(action, joy)
	var registered := _input_map_snapshot()
	var viewer := _new_action_viewer(action)
	await _settle()
	_action("ui_cancel")
	root.push_input(_key(KEY_ESCAPE, true), true)
	root.push_input(_key(KEY_ESCAPE, false), true)
	_helper.assert_false(viewer.is_queued_for_deletion(), "独自設定時はui_cancelとEscで終了しない")
	root.push_input(_key(KEY_X, true), true)
	root.push_input(_key(KEY_Y, false), true)
	_helper.assert_false(viewer.is_queued_for_deletion(), "同一アクションの別キーの解放で終了しない")
	await _settle()
	root.push_input(_key(KEY_X, false), true)
	_helper.assert_true(viewer.is_queued_for_deletion(), "独自アクションの物理キーで終了する")
	await _settle()

	viewer = _new_action_viewer(action)
	await _settle()
	joy.pressed = true
	root.push_input(joy, true)
	_helper.assert_false(viewer.is_queued_for_deletion(), "コントローラーも押下時には終了しない")
	await _settle()
	joy = joy.duplicate() as InputEventJoypadButton
	joy.pressed = false
	root.push_input(joy, true)
	_helper.assert_true(viewer.is_queued_for_deletion(), "同じ独自アクションのコントローラー解放で終了する")
	await _settle()

	viewer = _new_action_viewer(action)
	await _settle()
	root.push_input(_key(KEY_X, true), true)
	viewer.cancel_action = &"ui_cancel"
	root.push_input(_key(KEY_X, false), true)
	_helper.assert_false(viewer.is_queued_for_deletion(), "アクション変更時に古い押下を解除する")
	_action("ui_cancel")
	_helper.assert_true(viewer.is_queued_for_deletion(), "変更後のアクションを使用する")
	await _settle()
	_helper.assert_equal(_input_map_snapshot(), registered, "ビューアはInputMapを変更しない")
	InputMap.erase_action(action)
	_helper.assert_equal(_input_map_snapshot(), before, "テスト専用アクションだけを後処理する")


## 不正な設定の警告数とスクリプトエラーの不在を別プロセスで確認する。
func _test_cancel_warning_process() -> void:
	_helper.change_test_name("キャンセル設定の警告")
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tests/license_viewer/license_viewer_test.gd", "--", "--cancel-errors"], output, true)
	var log := "\n".join(output)
	_helper.assert_equal(code, 0, "不正設定のテストが成功する")
	_helper.assert_true("ExpectedCancelWarnings tests passed" in log, "不正設定の完了を確認する")
	_helper.assert_equal(log.count("WARNING: LicenseViewer cancel action is unavailable:"), 3, "不正設定ごとに1回だけ警告する")
	_helper.assert_false("ERROR:" in log, "存在しないアクションの照会エラーを発生させない")


## 空・未登録・実行中に削除されたアクションでも他の終了手段を維持する。
func _test_invalid_cancel_actions() -> void:
	var before := _input_map_snapshot()
	var missing := StringName("license_viewer_missing_%d" % Time.get_ticks_usec())
	var viewer := _new_action_viewer(&"")
	await _settle()
	for index in 3:
		_action("ui_cancel")
	_helper.assert_false(viewer.is_queued_for_deletion(), "空設定でフォールバックしない")
	await _click((viewer.get_node("%CloseButton") as Button).get_global_rect().get_center(), MOUSE_BUTTON_LEFT)

	viewer = _new_action_viewer(missing)
	await _settle()
	for index in 3:
		_action("ui_cancel")
	_helper.assert_false(viewer.is_queued_for_deletion(), "未登録設定でフォールバックしない")
	var count := _closed_count
	await _click(Vector2(1, 1), MOUSE_BUTTON_LEFT)
	_helper.assert_equal(_closed_count, count + 1, "不正設定でも背景で終了する")

	_helper.assert_false(InputMap.has_action(missing), "削除テストも専用名を使用する")
	if InputMap.has_action(missing):
		return
	InputMap.add_action(missing)
	viewer = _new_action_viewer(missing)
	await _settle()
	_send_action(missing, true)
	InputMap.erase_action(missing)
	_send_action(missing, false)
	for index in 3:
		_action("ui_cancel")
	_helper.assert_false(viewer.is_queued_for_deletion(), "削除後は記録済みの解放でも終了しない")
	count = _closed_count
	viewer.close()
	_helper.assert_equal(_closed_count, count + 1, "削除後も外部closeで終了する")
	await _settle()
	_helper.assert_equal(_input_map_snapshot(), before, "不正設定でもInputMapを変更しない")


## アクション名とデッドゾーン・入力イベントを比較用に保存する。
func _input_map_snapshot() -> Dictionary:
	var snapshot := {}
	for action in InputMap.get_actions():
		var events: Array[String] = []
		for event in InputMap.action_get_events(action):
			events.append("%d:%s" % [event.device, event.as_text()])
		snapshot[action] = [InputMap.action_get_deadzone(action), events]
	return snapshot


## SceneTreeへ追加する前にキャンセルアクションを設定する。[br]
## [param action]: 終了操作に使用するアクション名。
func _new_action_viewer(action: StringName) -> LicenseViewer:
	var viewer := ViewerScene.instantiate() as LicenseViewer
	viewer.cancel_action = action
	viewer.closed.connect(_on_closed)
	root.add_child(viewer)
	return viewer


## 単一のアクションイベントを送る。[br]
## [param action]: アクション名。[br]
## [param pressed]: 押下ならtrue、解放ならfalse。
func _send_action(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	root.push_input(event, true)


## 物理キーのイベントを生成する。[br]
## [param code]: キーコード。[br]
## [param pressed]: 押下ならtrue、解放ならfalse。
func _key(code: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	return event


## 移動を含む単一のマウスボタンイベントを送る。[br]
## [param position]: ビューポート座標。[br]
## [param button]: マウスボタン。[br]
## [param pressed]: 押下ならtrue、解放ならfalse。
func _mouse_button(position: Vector2, button: MouseButton, pressed: bool) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	root.push_input(motion, true)
	var event := InputEventMouseButton.new()
	event.position = position
	event.button_index = button
	event.pressed = pressed
	root.push_input(event, true)


## 異常系を別プロセスで検証し、期待したエラー以外の実装エラーを区別する。
func _test_error_process() -> void:
	_helper.change_test_name("異常系のログ")
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tests/license_viewer/license_viewer_test.gd", "--", "--file-errors"], output, true)
	var log := "\n".join(output)
	_helper.assert_equal(code, 0, "異常系プロセスが検証に成功する")
	_helper.assert_true("ExpectedFileErrors tests passed" in log, "異常系の完了を確認する")
	_helper.assert_expected_error(log, "License file could not be read: 'user://missing_license_viewer_test.txt'", "存在しないパスをログへ出力する")
	_helper.assert_expected_error(log, "empty path", "空パスをログへ出力する")
	_helper.assert_expected_error(log, "empty file", "空ファイルをログへ出力する")
	_helper.assert_equal(log.count("ERROR:"), 3, "期待する3件だけをエラーとして出力する")
	_helper.assert_false("SCRIPT ERROR" in log, "予期しないスクリプトエラーがない")


## 正常ファイルを異常項目の後にも読み込み、失敗が画面で分かることを確認する。
func _test_file_errors() -> void:
	if not _create_files():
		return
	var viewer := _new_viewer([_paths[0], "user://missing_license_viewer_test.txt", "", _paths[2], _paths[1]])
	var text := viewer.get_display_text()
	_helper.assert_true(text.begins_with(FIRST), "先頭の正常ファイルを保持する")
	_helper.assert_true(_second in text and Engine.get_license_text() in text, "失敗後も正常項目とGodotを表示する")
	_helper.assert_true("user://missing_license_viewer_test.txt" in text and "empty path" in text and "empty file" in text, "各失敗を画面へ表示する")
	viewer.queue_free()
	await _settle()
	_cleanup()


## 指定したパスを設定してビューアを生成する。[br]
## [param paths]: 配列順に読み込むファイルのパス。
func _new_viewer(paths: Array[String]) -> LicenseViewer:
	var viewer := ViewerScene.instantiate() as LicenseViewer
	viewer.license_paths = paths
	viewer.closed.connect(_on_closed)
	root.add_child(viewer)
	return viewer


## 通常終了の通知数を記録する。
func _on_closed() -> void:
	_closed_count += 1


## 背景GUIが受け取ったクリック数を記録する。
func _on_behind_pressed() -> void:
	_behind_clicks += 1


## マウス移動とボタンの押下・解放をビューポートへ送る。[br]
## [param position]: ビューポート座標。[br]
## [param button]: 送信するマウスボタン。
func _click(position: Vector2, button: MouseButton) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	root.push_input(motion, true)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = position
		event.button_index = button
		event.pressed = pressed
		root.push_input(event, true)
	await _settle()


## 既定のUIアクションの押下と解放を送る。[br]
## [param action]: 送信するアクション名。
func _action(action: String) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		root.push_input(event, true)


## コンテナのサイズ更新と遅延破棄を待つ。
func _settle() -> void:
	for index in 4:
		await process_frame


## このテストで生成した既知のファイルと専用ディレクトリのみを削除する。
func _cleanup() -> void:
	for path in _paths:
		_helper.assert_equal(DirAccess.remove_absolute(path), OK, "生成ファイルを削除する")
	_paths.clear()
	_helper.assert_equal(DirAccess.remove_absolute(_directory), OK, "専用ディレクトリを削除する")
