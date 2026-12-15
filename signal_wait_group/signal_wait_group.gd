class_name SignalWaitGroup
extends RefCounted
## 登録した時点から各Signalの初回発火を記録する、1回の待機用のグループ。

signal _received
signal _deferred_completion

# 発火済みのキーも残し、待機開始前の再登録を防ぐ。
var _registered: Dictionary[Signal, bool] = {}
var _remaining := 0
var _first_completed: Signal
var _started := false


## 各Signalの監視を開始する。[br]
## [param signals]: 最初に登録するSignal。後から追加する場合は空配列を渡す。
func _init(signals: Array[Signal]) -> void:
	for target_signal in signals:
		append(target_signal)


## 待機開始前に監視対象を追加する。同じSignalは一度だけ登録する。[br]
## [param target_signal]: 監視するSignal。
func append(target_signal: Signal) -> void:
	if _started:
		push_error("待機開始後にSignalを追加することはできません。")
		return
	if _registered.has(target_signal):
		return
	if not is_instance_valid(target_signal.get_object()):
		push_error("発火元が無効なSignalは登録できません。")
		return

	var callback := _on_signal_emitted.bind(target_signal)
	if target_signal.connect(callback, CONNECT_ONE_SHOT) != OK:
		return
	_registered[target_signal] = false
	_remaining += 1


## 登録したすべてのSignalが一度ずつ発火するまで待つ。空の場合は即座に完了する。
func wait_all() -> void:
	if not _start_wait():
		return
	while _remaining > 0:
		await _received
	_registered.clear()


## 最初に発火したSignalを返す。空の場合は空のSignalを返す。[br]
## 空または発火済みの場合は遅延呼び出しで復帰する。
func wait_any() -> Signal:
	if not _start_wait():
		await _defer_return()
		return Signal()
	var already_done := not _first_completed.is_null() or _remaining == 0
	if not already_done:
		await _received

	for target_signal in _registered:
		if _registered[target_signal] or not is_instance_valid(target_signal.get_object()):
			continue
		var callback := _on_signal_emitted.bind(target_signal)
		if target_signal.is_connected(callback):
			target_signal.disconnect(callback)
	_registered.clear()
	if already_done:
		await _defer_return()
	return _first_completed


## 同期的にSignalを返すと呼び出し側のawaitがそのSignalを再び待つため、一度中断する。
func _defer_return() -> void:
	_deferred_completion.emit.call_deferred()
	await _deferred_completion


## 登録を締め切り、同じグループの再利用を防ぐ。
func _start_wait() -> bool:
	if _started:
		push_error("同じSignalWaitGroupで複数回待機することはできません。")
		return false
	_started = true
	return true


## 初回発火を記録する。[br]
## [param args]: 発火時の引数に、bindした発火元のSignalを加えた配列。
func _on_signal_emitted(...args: Array) -> void:
	var target_signal: Signal = args.back()
	_registered[target_signal] = true
	_remaining -= 1
	if _first_completed.is_null():
		_first_completed = target_signal
	_received.emit()
