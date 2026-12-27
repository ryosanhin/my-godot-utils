@tool
extends EditorContextMenuPlugin
## parts.jsonを単独選択した場合だけシーン生成メニューを追加する。

const SceneGenerator := preload("scene_generator.gd")


## ファイル名と選択数だけで表示を判定する。[br]
## [param data]: FileSystemドックが渡すコンテキスト情報。
func _get_menu_options(data: Dictionary[StringName, Variant]) -> void:
	if not _get_json_path(data).is_empty():
		add_context_menu_item("スプライトシーンを生成", _generate)


## メニュー実行時に生成し、成功後にファイルシステムへ反映する。[br]
## [param data]: メニュー実行時のコンテキスト情報。
func _generate(data: Dictionary) -> void:
	var json_path := _get_json_path(data)
	if json_path.is_empty():
		return
	var generator := SceneGenerator.new()
	var output_path := generator.generate(json_path)
	if output_path.is_empty():
		var error_info := generator.get_error_info()
		push_error(SceneGenerator.format_error(error_info))
		return
	EditorInterface.get_resource_filesystem().update_file(output_path)
	print("スプライトシーンを生成しました: %s" % output_path)


## 単独選択されたparts.jsonのパスを返す。JSONや画像の読み込みは行わない。[br]
## [param data]: 選択ファイル一覧を含むコンテキスト情報。
func _get_json_path(data: Dictionary) -> String:
	var paths: PackedStringArray = data.get(&"selected_files", PackedStringArray())
	if paths.size() != 1:
		return ""
	var path := paths[0]
	if path.get_file() != "parts.json" or not FileAccess.file_exists(path):
		return ""
	return path
