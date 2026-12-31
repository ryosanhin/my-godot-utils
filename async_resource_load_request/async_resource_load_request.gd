class_name AsyncResourceLoadRequest
extends RefCounted
## 1件の非同期読み込み処理と、その完了状態・結果。

## 成功・失敗にかかわらず、結果を確定した後に一度だけ通知する。
signal completed

enum ErrorCode {
	OK,
	INVALID_REFERENCE,
	REQUEST_FAILED,
	LOAD_FAILED,
	INVALID_REQUEST,
	SCENE_TREE_UNAVAILABLE,
}

var _error_code: ErrorCode = ErrorCode.OK
var _resource: Resource
var _request_error: Error = OK

var _resource_path: String
var _unresolved_reference_error: String
var _is_completed := false


## 1件のリクエストを生成し、読み込みを開始する。[br]
## 読み込み中は実行中のSceneTreeの各プロセスフレームで状態を確認する。[br]
## 読み込み結果は [method get_resource_async] で取得できる。[br]
## [param resource_reference]: プロジェクト内のリソースのUID、res:// パス、相対パス、絶対パス
func _init(resource_reference: String) -> void:
	_resource_path = resolve_resource_path(resource_reference)
	if _resource_path.is_empty():
		_error_code = ErrorCode.INVALID_REFERENCE
		_unresolved_reference_error = (
				'リソース参照をプロジェクト内のパスに解決できませんでした: "%s"'
				% resource_reference
		)
		_complete()
		return
	_load_resource_async()


## UIDまたはパスを正規化した res:// パスに変換する。[br]
## プロジェクト内のパスに解決できない場合は空文字列を返す。リソースの存在は確認しない。[br]
## [param uid_or_path]: リソースのUIDまたはパス
static func resolve_resource_path(uid_or_path: String) -> String:
	var path := uid_or_path
	if path.begins_with("uid://"):
		var id := ResourceUID.text_to_id(path)
		if id == ResourceUID.INVALID_ID or not ResourceUID.has_id(id):
			return ""
		path = ResourceUID.get_id_path(id)

	if path.is_empty():
		return ""
	if path.is_relative_path():
		path = "res://" + path

	path = ProjectSettings.localize_path(path.simplify_path())
	if not path.begins_with("res://") or path.trim_prefix("res://").get_slice("/", 0) == "..":
		return ""
	return path


## 読み込みの完了を待ち、成功時はリソース、失敗時はnullを返す。[br]
## 完了済みの場合はその場で結果を返す。
func get_resource_async() -> Resource:
	if not is_completed():
		await completed
	if not is_successful():
		return null
	return _resource


## 正規化した res:// パス。入力をパスに解決できなかった場合は空文字列。
func get_resource_path() -> String:
		return _resource_path


## 読み込みが成功または失敗で完了したか。
func is_completed() -> bool:
	return _is_completed


## 読み込みが完了し、成功したか。
func is_successful() -> bool:
	return _is_completed and _error_code == ErrorCode.OK


## エラーコードを取得する。
func get_error_code() -> ErrorCode:
	return _error_code


## 読み込み結果を人間向けの説明文へ変換する。
func format_error() -> String:
	match _error_code:
		ErrorCode.OK:
			return ""
		ErrorCode.INVALID_REFERENCE:
			if _resource_path.is_empty():
				return _unresolved_reference_error
			return 'リソースが存在しません: "%s"' % _resource_path
		ErrorCode.REQUEST_FAILED:
			return "読み込み要求に失敗しました: %s (%s)" % [_resource_path, _request_error]
		ErrorCode.LOAD_FAILED:
			return "リソースの読み込みに失敗しました: %s" % _resource_path
		ErrorCode.INVALID_REQUEST:
			return "読み込み要求が無効です: %s" % _resource_path
		ErrorCode.SCENE_TREE_UNAVAILABLE:
			return "実行中のSceneTreeを取得できませんでした: %s" % _resource_path

	return "不明なリソース読み込みエラーです。"


## Resourceのバックグラウンド読み込みを開始する。[br]
## リクエスト生成時に一度だけ呼び出す。
func _load_resource_async() -> void:
	if not ResourceLoader.exists(_resource_path):
		_error_code = ErrorCode.INVALID_REFERENCE
		_complete()
		return

	var scene_tree := Engine.get_main_loop() as SceneTree
	if scene_tree == null:
		_error_code = ErrorCode.SCENE_TREE_UNAVAILABLE
		_complete()
		return

	_request_error = ResourceLoader.load_threaded_request(_resource_path)
	if _request_error != OK:
		_error_code = ErrorCode.REQUEST_FAILED
		_complete()
		return

	_check_load_status(scene_tree)


## 受理済みの要求を回収するか、読み込み中なら次のフレームに確認を予約する。[br]
## [param scene_tree]: 次の状態確認に使用する実行中のSceneTree
func _check_load_status(scene_tree: SceneTree) -> void:
	var status := ResourceLoader.load_threaded_get_status(_resource_path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		# ラムダがローカル変数をキャプチャし、次の確認までリクエストを強参照する。
		var request := self
		scene_tree.process_frame.connect(
				func() -> void: request._check_load_status(scene_tree),
				CONNECT_ONE_SHOT,
		)
		return

	# 失敗した要求も回収し、ResourceLoader内部の参照を残さない。
	var loaded_resource := ResourceLoader.load_threaded_get(_resource_path)
	match status:
		ResourceLoader.THREAD_LOAD_LOADED:
			_resource = loaded_resource
			if _resource == null:
				_error_code = ErrorCode.LOAD_FAILED
		ResourceLoader.THREAD_LOAD_FAILED:
			_error_code = ErrorCode.LOAD_FAILED
		_:
			_error_code = ErrorCode.INVALID_REQUEST
	_complete()


## 結果を確定し、完了を通知する。
func _complete() -> void:
	_is_completed = true
	completed.emit()
