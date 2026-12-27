@tool
extends RefCounted
## トリミング済み画像の配置情報を検証し、独立したシーンとして保存する。

## 4バイト整数の最大値
const MAX_PIXEL_VALUE := 2_147_483_647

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

	var data: Variant = _load_json(json_path)
	# JSONのnullは正常な解析結果なので、読み込み失敗とはエラー状態で区別する。
	if not _error_message.is_empty():
		return ""
	var entries := _collect_entries(data, json_path)
	if entries.is_empty():
		return ""
	var scene_root := _build_scene(root_name, entries)
	if not _save_scene(scene_root, json_path, output_path):
		return ""
	return output_path


## JSONを読み込んで構文解析する。失敗時はエラーを記録してnullを返す。[br]
## JSONのnullも返り得るため、呼び出し側はエラー状態で失敗を判定する。[br]
## [param json_path]: 読み込むJSONファイルのパス。
func _load_json(json_path: String) -> Variant:
	var file := FileAccess.open(json_path, FileAccess.READ)
	if file == null:
		_fail(json_path, "JSONを読み込めません（%s）。" % error_string(FileAccess.get_open_error()))
		return null
	var source := file.get_as_text()
	var read_error := file.get_error()
	file.close()
	if read_error != OK and read_error != ERR_FILE_EOF:
		_fail(json_path, "JSONの読み取りに失敗しました（%s）。" % error_string(read_error))
		return null
	var json := JSON.new()
	if json.parse(source) != OK:
		_fail(json_path, "JSON構文エラー（行%d）: %s" % [json.get_error_line(), json.get_error_message()])
		return null
	return json.data


## 配置情報を検証し、画像を読み込んで自然順の生成用データを収集する。[br]
## 途中で失敗した場合は、不完全なデータを返さず空配列を返す。[br]
## [param data]: JSONの解析結果。[br]
## [param json_path]: エラー表示と画像パスの基準に使用するJSONパス。
func _collect_entries(data: Variant, json_path: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if not data is Dictionary or not data.get("canvas") is Dictionary or not data.get("parts") is Dictionary:
		_fail(json_path, "ルートはcanvasとpartsの辞書を持つオブジェクトにしてください。")
		return entries
	var canvas: Dictionary = data.canvas
	if not _validate_canvas(canvas, json_path):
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
		if not _validate_part(part, canvas, context):
			return []
		var texture := _load_texture(part, json_path, context)
		if texture == null:
			return []
		entries.append({
			"name": node_name,
			"texture": texture,
			"position": Vector2(part.x, part.y),
		})
	return entries


## キャンバスの寸法が許容範囲の正の整数か検証する。[br]
## [param canvas]: 辞書であることを確認済みのキャンバス情報。[br]
## [param json_path]: エラー表示に使用するJSONパス。
func _validate_canvas(canvas: Dictionary, json_path: String) -> bool:
	if not _is_integer(canvas.get("width"), 1) or not _is_integer(canvas.get("height"), 1):
		_fail(json_path, "canvasのwidthとheightは正の整数にしてください。")
		return false
	return true


## 個別パーツの数値、キャンバス内の範囲、PNGファイル名を検証する。[br]
## [param part]: 辞書であることとノード名を確認済みのパーツ情報。[br]
## [param canvas]: 寸法を検証済みのキャンバス情報。[br]
## [param context]: エラー表示に使用するJSONパスとパーツ名。
func _validate_part(part: Dictionary, canvas: Dictionary, context: String) -> bool:
	for field in ["x", "y", "width", "height"]:
		var minimum := 0 if field == "x" or field == "y" else 1
		if not _is_integer(part.get(field), minimum):
			_fail(context, "%sは%d以上の整数にしてください。" % [field, minimum])
			return false
	if part.x > canvas.width - part.width or part.y > canvas.height - part.height:
		_fail(context, "切り出し範囲が元キャンバスからはみ出しています。")
		return false
	var filename: Variant = part.get("file")
	if not filename is String or not _is_png_filename(filename):
		_fail(context, "fileにはディレクトリ指定を含まないPNGファイル名を指定してください。")
		return false
	return true


## パーツのPNGを読み込み、寸法の一致を確認する。失敗時はnullを返す。[br]
## [param part]: 入力値を検証済みのパーツ情報。[br]
## [param json_path]: 画像パスの基準に使用するJSONパス。[br]
## [param context]: エラー表示に使用するJSONパスとパーツ名。
func _load_texture(part: Dictionary, json_path: String, context: String) -> Texture2D:
	var texture_path := json_path.get_base_dir().path_join(part.file)
	if not FileAccess.file_exists(texture_path):
		_fail(context, "画像が存在しません: %s" % texture_path)
		return null
	var texture := ResourceLoader.load(texture_path, "Texture2D", ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
	if texture == null:
		_fail(context, "Texture2Dとして画像を読み込めません: %s" % texture_path)
		return null
	if texture.get_width() != part.width or texture.get_height() != part.height:
		_fail(context, "画像サイズがJSONのwidth・heightと一致しません: %s" % texture_path)
		return null
	return texture


## 検証・読み込み済みのデータから、所有者を設定したシーンツリーを構築する。[br]
## 返したルートノードは呼び出し側が_save_scene()へ渡して解放させる。[br]
## [param root_name]: ルートノード名。[br]
## [param entries]: 自然順で並べた検証済みの生成用データ。
func _build_scene(root_name: String, entries: Array[Dictionary]) -> Node2D:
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
	return scene_root


## シーンをパックして保存し、成功したかを返す。[br]
## 受け取ったルートノードは、パックの成否にかかわらず直後に一度だけ解放する。[br]
## [param scene_root]: このメソッドが解放する、構築済みのルートノード。[br]
## [param json_path]: パック失敗時のエラー表示に使用するJSONパス。[br]
## [param output_path]: 上書きせず保存するシーンのパス。
func _save_scene(scene_root: Node2D, json_path: String, output_path: String) -> bool:
	var packed := PackedScene.new()
	var pack_error := packed.pack(scene_root)
	scene_root.free()
	if pack_error != OK:
		_fail(json_path, "シーンのパックに失敗しました（%s）。" % error_string(pack_error))
		return false
	# 検証・パック中に出力先が作成された場合も上書きしない。
	if _path_exists(output_path):
		_fail(output_path, "同名の出力先が存在するため上書きしません。")
		return false
	var save_error := ResourceSaver.save(packed, output_path)
	if save_error != OK:
		# 保存失敗時に残った不完全なファイルを除去する。
		if FileAccess.file_exists(output_path):
			DirAccess.remove_absolute(output_path)
		_fail(output_path, "シーンの保存に失敗しました（%s）。" % error_string(save_error))
		return false
	return true


## 安全に扱える範囲の整数値か確認する。JSONの整数形式のfloatも許可する。[br]
## [param value]: 検証する値。[br]
## [param minimum]: 許容する最小値。
func _is_integer(value: Variant, minimum: int) -> bool:
	if not (value is int or value is float):
		return false
	return (
			is_finite(float(value))
			and value >= minimum
			and value <= MAX_PIXEL_VALUE
			and floor(value) == value
	)


## ディレクトリやドライブ、特殊なパス指定のないPNG名か確認する。[br]
## [param filename]: JSONのfile値。
func _is_png_filename(filename: String) -> bool:
	return (
			filename.is_valid_filename()
			and filename.get_extension().to_lower() == "png"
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
