@tool
extends RefCounted
## トリミング済み画像の配置情報を検証し、独立したシーンとして保存する。

var _error_message := ""


## 直近の生成で発生した日本語のエラーメッセージを返す。
func get_error_message() -> String:
	return _error_message


## JSONからシーンを保存し、成功時は保存先、失敗時は空文字列を返す。[br]
## [param json_path]: res://以下にある配置情報JSONのパス。
func generate(json_path: String) -> String:
	_error_message = ""
	var directory := json_path.get_base_dir()
	var directory_name := directory.get_file()
	if not json_path.begins_with("res://") or directory == "res://" or directory_name.is_empty():
		return _fail(json_path, "名前のあるres://以下のディレクトリにJSONを配置してください。")
	var root_name := directory_name.to_pascal_case()
	if not _is_valid_node_name(root_name):
		return _fail(json_path, "ディレクトリ名から有効なルートノード名を生成できません。")
	var output_path := directory.path_join(directory_name + ".tscn")
	if _path_exists(output_path):
		return _fail(output_path, "同名の出力先が存在するため上書きしません。")
	var file := FileAccess.open(json_path, FileAccess.READ)
	if file == null:
		return _fail(json_path, "JSONを読み込めません（%s）。" % error_string(FileAccess.get_open_error()))
	var source := file.get_as_text()
	var read_error := file.get_error()
	file.close()
	if read_error != OK and read_error != ERR_FILE_EOF:
		return _fail(json_path, "JSONの読み取りに失敗しました（%s）。" % error_string(read_error))
	var json := JSON.new()
	if json.parse(source) != OK:
		return _fail(json_path, "JSON構文エラー（行%d）: %s" % [json.get_error_line(), json.get_error_message()])
	var entries := _validate(json.data, json_path)
	if not _error_message.is_empty():
		return ""

	var scene_root := Node2D.new()
	scene_root.name = root_name
	for entry in entries:
		var sprite := Sprite2D.new()
		sprite.name = entry.name
		sprite.texture = entry.texture
		sprite.centered = false
		sprite.position = entry.position
		scene_root.add_child(sprite)
		sprite.owner = scene_root
	var packed := PackedScene.new()
	var pack_error := packed.pack(scene_root)
	scene_root.free()
	if pack_error != OK:
		return _fail(json_path, "シーンのパックに失敗しました（%s）。" % error_string(pack_error))
	# 検証・パック中に出力先が作成された場合も上書きしない。
	if _path_exists(output_path):
		return _fail(output_path, "同名の出力先が存在するため上書きしません。")
	var save_error := ResourceSaver.save(packed, output_path)
	if save_error != OK:
		# 保存失敗時に残った不完全なファイルを除去する。
		if FileAccess.file_exists(output_path):
			DirAccess.remove_absolute(output_path)
		return _fail(output_path, "シーンの保存に失敗しました（%s）。" % error_string(save_error))
	return output_path


## 配置情報と画像を検証し、自然順に並べた生成用データを返す。[br]
## [param data]: JSONの解析結果。[br]
## [param json_path]: エラー表示と画像パスの基準に使用するJSONパス。
func _validate(data: Variant, json_path: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if not data is Dictionary or not data.get("canvas") is Dictionary or not data.get("parts") is Dictionary:
		_fail(json_path, "ルートはcanvasとpartsの辞書を持つオブジェクトにしてください。")
		return entries
	var canvas: Dictionary = data.canvas
	if not _is_integer(canvas.get("width"), 1) or not _is_integer(canvas.get("height"), 1):
		_fail(json_path, "canvasのwidthとheightは正の整数にしてください。")
		return entries
	var parts: Dictionary = data.parts
	if parts.is_empty():
		_fail(json_path, "partsが空です。")
		return entries
	var keys := parts.keys()
	keys.sort_custom(_natural_less)
	var names: Dictionary = {}
	var prefix := RegEx.new()
	prefix.compile("^[0-9]+_")
	for key: String in keys:
		var context := "%s / パーツ「%s」" % [json_path, key]
		var part: Variant = parts[key]
		if not part is Dictionary:
			_fail(context, "パーツ情報は辞書にしてください。")
			return []
		var node_name := prefix.sub(key, "").to_pascal_case()
		if not _is_valid_node_name(node_name) or names.has(node_name):
			_fail(context, "変換後のノード名「%s」が無効または重複しています。" % node_name)
			return []
		names[node_name] = true
		for field in ["x", "y", "width", "height"]:
			var minimum := 0 if field == "x" or field == "y" else 1
			if not _is_integer(part.get(field), minimum):
				_fail(context, "%sは%d以上の整数にしてください。" % [field, minimum])
				return []
		if part.x > canvas.width - part.width or part.y > canvas.height - part.height:
			_fail(context, "切り出し範囲が元キャンバスからはみ出しています。")
			return []
		var filename: Variant = part.get("file")
		if not filename is String or not _is_png_filename(filename):
			_fail(context, "fileにはディレクトリ指定を含まないPNGファイル名を指定してください。")
			return []
		var texture_path := json_path.get_base_dir().path_join(filename)
		if not FileAccess.file_exists(texture_path):
			_fail(context, "画像が存在しません: %s" % texture_path)
			return []
		var texture := ResourceLoader.load(texture_path, "Texture2D", ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
		if texture == null:
			_fail(context, "Texture2Dとして画像を読み込めません: %s" % texture_path)
			return []
		if texture.get_width() != part.width or texture.get_height() != part.height:
			_fail(context, "画像サイズがJSONのwidth・heightと一致しません: %s" % texture_path)
			return []
		entries.append({
			"name": node_name,
			"texture": texture,
			"position": Vector2(part.x, part.y),
		})
	return entries


## 安全に扱える範囲の整数値か確認する。JSONの整数形式のfloatも許可する。[br]
## [param value]: 検証する値。[br]
## [param minimum]: 許容する最小値。
func _is_integer(value: Variant, minimum: int) -> bool:
	if not (value is int or value is float):
		return false
	return is_finite(float(value)) and value >= minimum and value <= 2147483647 and floor(value) == value


## ディレクトリやドライブ、特殊なパス指定のないPNG名か確認する。[br]
## [param filename]: JSONのfile値。
func _is_png_filename(filename: String) -> bool:
	return (
		not filename.is_empty()
		and filename.get_extension().to_lower() == "png"
		and filename.is_valid_filename()
		and not filename.contains("/")
		and not filename.contains("\\")
		and not filename.contains(":")
	)


## Godotが名前を補正せずに保持できることを確認する。[br]
## [param value]: PascalCaseへ変換したノード名。
func _is_valid_node_name(value: String) -> bool:
	return not value.is_empty() and value != "." and value != ".." and value.validate_node_name() == value


## 自然順で比較し、同順位の場合は元文字列で順序を確定する。[br]
## [param left]: 比較元のキー。[br]
## [param right]: 比較先のキー。
func _natural_less(left: String, right: String) -> bool:
	var comparison := left.naturalnocasecmp_to(right)
	return left < right if comparison == 0 else comparison < 0


## 同名のファイルまたはディレクトリがあるか確認する。[br]
## [param path]: 出力先のパス。
func _path_exists(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)


## 原因を記録し、失敗を示す空文字列を返す。表示は呼び出し側が担当する。[br]
## [param context]: 対象ファイルまたはパーツ。[br]
## [param reason]: 日本語の失敗理由。
func _fail(context: String, reason: String) -> String:
	_error_message = "%s: %s" % [context, reason]
	return ""
