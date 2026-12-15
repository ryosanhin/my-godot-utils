extends SceneTree

signal _first
signal _second(value: int)
signal _third(x: int, y: int)

const TestHelper := preload("res://tests/support/test_helper.gd")

var _helper := TestHelper.new(true)
var _all_done := false
var _any_done := false
var _winner: Signal


## SceneTreeの初期化後にテストを開始する。
func _initialize() -> void:
	_run.call_deferred()


## SignalWaitGroupの各テストを実行し、結果に応じた終了コードで終了する。
func _run() -> void:
	_test_all()
	_test_any()
	_test_early_completion()
	_test_empty()
	_test_release()
	await _helper.finish(self, "SignalWaitGroup")


## 待機を開始し、呼び出し元から完了状態を確認できるようにする。[br]
## [param group]: 検証対象のグループ。
func _observe_all(group: SignalWaitGroup) -> void:
	_all_done = false
	await group.wait_all()
	_all_done = true


## 最初に発火したSignalと完了状態を記録する。[br]
## [param group]: 検証対象のグループ。
func _observe_any(group: SignalWaitGroup) -> void:
	_any_done = false
	await group.wait_any()
	_winner = group.get_first_completed()
	_any_done = true


## 重複登録や再発火を一度だけ数え、登録と逆順に発火しても全件が揃うまで待つことを確認する。
func _test_all() -> void:
	_helper.change_test_name("登録直後から初回発火を記録する")
	var group := SignalWaitGroup.new([_first, _second, _second])
	group.append(_third)
	_third.emit(1, 2)
	group.append(_third)
	_observe_all(group)
	_second.emit(3)
	_second.emit(4)
	_helper.assert_false(_all_done, "同じSignalを繰り返し発火しても完了しない")
	_first.emit()
	_helper.assert_true(_all_done, "逆順に発火しても全対象が揃った時点で完了する")
	_helper.assert_false(_first.has_connections(), "最後のSignalの接続も解除される")


## 複数の引数を持つSignalが最初に発火したとき、そのSignalを取得でき、残りの接続が解除されることを確認する。
func _test_any() -> void:
	_helper.change_test_name("最初の発火で残りの監視を終了する")
	var group := SignalWaitGroup.new([])
	group.append(_first)
	group.append(_third)
	_observe_any(group)
	_helper.assert_false(_any_done, "発火までは待機する")
	_third.emit(1, 2)
	_helper.assert_equal(_winner, _third, "引数が複数あっても発火したSignalを取得できる")
	_helper.assert_false(_first.has_connections(), "未発火のSignalへの接続を解除する")


## 待機前に全件が発火していれば即時に完了し、最初に発火したSignalを取得できることを確認する。
func _test_early_completion() -> void:
	_helper.change_test_name("待機前に完了した場合")
	var group := SignalWaitGroup.new([_first, _second])
	_second.emit(1)
	_first.emit()
	_observe_any(group)
	_helper.assert_true(_any_done, "発火済みなら即時完了する")
	_helper.assert_equal(_winner, _second, "登録順に関係なく最初の発火を記録する")

	group = SignalWaitGroup.new([_first])
	_first.emit()
	_observe_all(group)
	_helper.assert_true(_all_done, "全発火済みなら即時完了する")


## 空のグループでは両方の待機が即時に完了し、最初の発火を示すSignalが空であることを確認する。
func _test_empty() -> void:
	_helper.change_test_name("空のグループ")
	_observe_all(SignalWaitGroup.new([]))
	_helper.assert_true(_all_done, "wait_allは即時完了する")
	_observe_any(SignalWaitGroup.new([]))
	_helper.assert_true(_any_done and _winner.is_null(), "wait_anyは即時完了し、get_first_completed()は空のSignalを返す")


## 待機前にグループへの参照を手放すと、グループが解放され、発火元に接続が残らないことを確認する。
func _test_release() -> void:
	_helper.change_test_name("待機せずにグループを破棄した場合")
	var group := SignalWaitGroup.new([_first])
	var reference: WeakRef = weakref(group)
	group = null
	_helper.assert_null(reference.get_ref(), "グループへの参照が残らない")
	_helper.assert_false(_first.has_connections(), "発火元にも接続が残らない")
