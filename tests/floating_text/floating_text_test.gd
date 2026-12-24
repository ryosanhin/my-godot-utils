extends SceneTree

const TestHelper := preload("res://test_helper/test_helper.gd")
const FloatingScene := preload("res://floating_text/floating_text.tscn")

var _helper := TestHelper.new(true)
var _await_count := 0
var _group_done := false


## 初期化後にテストを開始し、非同期処理の停止をタイムアウトで検出する。
func _initialize() -> void:
	_run.call_deferred()


## 表示、正常完了、境界値、同時再生、外部破棄をまとめて検証する。
func _run() -> void:
	create_timer(15.0).timeout.connect(_on_timeout)
	await _test_display()
	await _test_animation()
	await _test_boundaries()
	await _test_shared_settings()
	await _test_duplicates()
	await _test_external_free()
	await _helper.finish(self, "FloatingText")


## 無期限に停止せず、通常のTestHelperの失敗として終了する。
func _on_timeout() -> void:
	_helper.assert_true(false, "非同期テストが15秒以内に完了する")
	await _helper.finish(self, "FloatingText")


## シーンを生成してSceneTreeへ追加する。
func _create_floating() -> FloatingText:
	var floating := FloatingScene.instantiate() as FloatingText
	root.add_child(floating)
	return floating


## play直後のawaitが即時完了を取りこぼさないことを確認する。[br]
## [param floating]: 再生を開始したインスタンス。
func _observe_finished(floating: FloatingText) -> void:
	await floating.finished
	_await_count += 1


## 文字列と装飾、標準設定、中央配置、ローカル座標を確認する。
func _test_display() -> void:
	_helper.change_test_name("表示設定と中央配置")
	var parent := Node2D.new()
	parent.position = Vector2(120, 70)
	parent.scale = Vector2(2, 2)
	root.add_child(parent)
	var widths: Array[float] = []
	for text in ["1", "1234567890", "[b]literal[/b]\nSecond line"]:
		var floating := FloatingScene.instantiate() as FloatingText
		_helper.assert_true(floating != null, "シーンを生成できる")
		parent.add_child(floating)
		_helper.assert_false(floating.visible, "play前には表示しない")
		var settings := LabelSettings.new()
		settings.font_size = 18 if text == "1" else 36
		floating.play(
				text,
				Vector2(30, 40),
				settings,
				Vector2.ZERO,
				Vector2(1.4, 1.4),
				Vector2(1.4, 1.4),
				0.04,
				0.0,
		)
		var label := floating.get_node("Label") as Label
		_helper.assert_equal(label.text, text, "通常文字列をそのまま設定する")
		_helper.assert_same(label.label_settings, settings, "指定した装飾を使用する")
		_helper.assert_equal(label.mouse_filter, Control.MOUSE_FILTER_IGNORE, "マウス入力を妨げない")
		_helper.assert_equal(label.auto_translate_mode, Node.AUTO_TRANSLATE_MODE_DISABLED, "自動翻訳しない")
		_helper.assert_equal(floating.position, Vector2(30, 40), "親のローカル座標を使用する")
		_helper.assert_equal(floating.scale, Vector2(1.4, 1.4), "指定した拡縮率から開始する")
		_helper.assert_true(label.size.x > 0.0, "表示サイズを初回から取得できる")
		_helper.assert_true((label.position + label.size * 0.5).is_zero_approx(), "初回から中央に配置する")
		widths.append(label.size.x)
		await floating.finished
		_helper.assert_true((label.position + label.size * 0.5).is_zero_approx(), "演出完了時にも中央を維持する")
		_helper.assert_equal(floating.position, Vector2(30, 40), "移動量0なら開始位置を維持する")
		_helper.assert_equal(floating.scale, Vector2(1.4, 1.4), "開始と終了が同じ拡縮率なら維持する")
	_helper.assert_true(widths[1] > widths[0], "長い文字列は実際の表示幅を使う")
	parent.queue_free()
	var floating := _create_floating()
	floating.play("Default", Vector2.ZERO, null, Vector2.ZERO,
			Vector2.ONE, Vector2.ONE, 0.04, 0.0)
	_helper.assert_null((floating.get_node("Label") as Label).label_settings, "nullで標準設定を使用する")
	await floating.finished


## 移動・拡縮・透明化の終点と通知順序、自動破棄を確認する。
func _test_animation() -> void:
	_helper.change_test_name("演出の完了と自動破棄")
	for fade in [0.0, 0.1, 1.0, -1.0]:
		var floating := _create_floating()
		var start := Vector2(40, 50)
		var offset := Vector2(-30, 60)
		var final_scale := Vector2(0.7, 1.2)
		var notifications: Array[int] = [0]
		floating.finished.connect(func() -> void:
			notifications[0] += 1
			_helper.assert_true(floating.position.is_equal_approx(start + offset), "通知時には移動が完了する")
			_helper.assert_true(floating.scale.is_equal_approx(final_scale), "通知時には拡縮が完了する")
			_helper.assert_true(is_equal_approx(floating.modulate.a, 0.0 if fade > 0.0 else 1.0), "通知時には透明化が完了する")
			_helper.assert_false(floating.is_queued_for_deletion(), "通知後に自動破棄を予約する")
		)
		floating.play("128", start, null, offset, Vector2(1.3, 1.3), final_scale, 0.3, fade)
		_helper.assert_equal(floating.modulate.a, 1.0, "不透明な状態から開始する")
		await floating.finished
		await process_frame
		await process_frame
		_helper.assert_false(is_instance_valid(floating), "通知後に自動破棄する")
		_helper.assert_equal(notifications[0], 1, "完了通知は一度だけ発行する")


## 0秒、負の時間、空文字列でもplay後のawaitが完了することを確認する。
func _test_boundaries() -> void:
	_helper.change_test_name("即時完了と境界値")
	for args in [["zero", 0.0], ["negative", -1.0], ["", 0.5]]:
		var floating := _create_floating()
		var before := _await_count
		floating.play(args[0], Vector2.ZERO, null, Vector2.ZERO,
				Vector2.ONE, Vector2.ONE, args[1], 1.0)
		_observe_finished(floating)
		_helper.assert_equal(_await_count, before, "play内で同期的には完了しない")
		_helper.assert_false(floating.visible, "表示を省略する")
		await floating.finished
		_helper.assert_equal(_await_count, before + 1, "play直後のawaitでも通知を取得する")


## 実際の連携例として複数の完了をSignalWaitGroupで待つ。[br]
## [param group]: 登録済みの待機グループ。
func _observe_group(group: SignalWaitGroup) -> void:
	await group.wait_all()
	_group_done = true


## 共有装飾の内容を保持し、異なる長さ・時間の演出を独立して再生できることを確認する。
func _test_shared_settings() -> void:
	_helper.change_test_name("同時再生と共有LabelSettings")
	var settings := LabelSettings.new()
	settings.font_size = 30
	settings.font_color = Color(0.2, 0.8, 0.4, 0.9)
	settings.outline_size = 4
	settings.outline_color = Color.BLACK
	settings.shadow_size = 3
	settings.shadow_color = Color(0.1, 0.2, 0.3, 0.6)
	settings.shadow_offset = Vector2(2, 3)
	var snapshot: Dictionary = {}
	for property in settings.get_property_list():
		if int(property.usage) & PROPERTY_USAGE_STORAGE:
			snapshot[property.name] = settings.get(property.name)
	var short := _create_floating()
	var long := _create_floating()
	var group := SignalWaitGroup.new([short.finished, long.finished])
	short.play(
			"+10",
			Vector2.ZERO,
			settings,
			Vector2(50, 0),
			Vector2.ONE,
			Vector2.ONE,
			0.08,
			0.08,
	)
	long.play(
			"Item acquired",
			Vector2(10, 20),
			settings,
			Vector2(0, -40),
			Vector2.ONE,
			Vector2(2, 2),
			0.3,
			0.0,
	)
	_observe_group(group)
	await short.finished
	_helper.assert_false(_group_done, "短い演出だけでは全件完了しない")
	_helper.assert_equal(long.modulate.a, 1.0, "他の演出の透明化が影響しない")
	await long.finished
	_helper.assert_true(_group_done, "両方の完了で待機を終了する")
	for name in snapshot:
		_helper.assert_equal(settings.get(name), snapshot[name], "共有装飾のプロパティを変更しない: %s" % name)


## 再生中・即時完了予約中・完了通知中の重複呼び出しが最初の再生を維持することを確認する。
func _test_duplicates() -> void:
	_helper.change_test_name("重複再生の防止（警告は想定内）")
	for duration in [0.08, 0.0]:
		var floating := _create_floating()
		var notifications: Array[int] = [0]
		floating.finished.connect(
				func() -> void:
					notifications[0] += 1
					floating.play(
							"inside finished",
							Vector2.ZERO,
							null,
							Vector2.ZERO,
							Vector2.ONE,
							Vector2.ONE,
							1.0,
							0.0,
					)
		)
		floating.play(
				"First",
				Vector2(20, 30),
				null,
				Vector2.ZERO,
				Vector2.ONE,
				Vector2.ONE,
				duration,
				0.0,
		)
		floating.play(
				"Second",
				Vector2(999, 999),
				null,
				Vector2(500, 500),
				Vector2(5, 5),
				Vector2(5, 5),
				1.0,
				1.0,
		)
		_helper.assert_equal((floating.get_node("Label") as Label).text, "First", "最初の文字列を維持する")
		_helper.assert_equal(floating.position, Vector2(20, 30), "最初の位置を維持する")
		await floating.finished
		await process_frame
		await process_frame
		_helper.assert_false(is_instance_valid(floating), "重複呼び出しで寿命を延長しない")
		_helper.assert_equal(notifications[0], 1, "完了処理中の再生でも通知は増えない")


## 親の破棄で演出を終了させ、正常完了として通知しないことを確認する。
func _test_external_free() -> void:
	_helper.change_test_name("外部からの強制破棄")
	var parent := Node2D.new()
	root.add_child(parent)
	var floating := FloatingScene.instantiate() as FloatingText
	parent.add_child(floating)
	var notifications: Array[int] = [0]
	floating.finished.connect(func() -> void: notifications[0] += 1)
	floating.play(
			"Interrupted",
			Vector2.ZERO,
			null,
			Vector2.UP,
			Vector2.ONE,
			Vector2.ONE,
			0.1,
			0.05,
	)
	parent.free()
	await create_timer(0.2).timeout
	_helper.assert_false(is_instance_valid(floating), "親とともに破棄する")
	_helper.assert_equal(notifications[0], 0, "外部破棄を正常完了として通知しない")
