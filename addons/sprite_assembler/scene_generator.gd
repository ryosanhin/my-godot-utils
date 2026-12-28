@tool
extends RefCounted
## トリミング済み画像の配置情報を検証し、独立したシーンとして保存する。

## 4バイト整数の最大値
const MAX_PIXEL_VALUE := 2_147_483_647

## シーン生成の成功と、最初に検出したエラーの種類を表す。
enum ErrorCode {
	OK,
	# 入出力パス
	INVALID_DIRECTORY,
	OUTPUT_ALREADY_EXISTS,
	# JSONと構造
	JSON_OPEN_FAILED,
	JSON_READ_FAILED,
	JSON_PARSE_FAILED,
	INVALID_STRUCTURE,
	EMPTY_PARTS,
	INVALID_PART_STRUCTURE,
	# パーツ情報
	INVALID_INTEGER,
	INVALID_NODE_NAME,
	DUPLICATE_NODE_NAME,
	INVALID_FILENAME,
	OUT_OF_BOUNDS,
	# テクスチャ
	TEXTURE_NOT_FOUND,
	TEXTURE_LOAD_FAILED,
	TEXTURE_SIZE_MISMATCH,
	# シーン生成
	PACK_FAILED,
	SAVE_FAILED,
}


## シーン生成の成否・保存先・エラー対象・表示用引数を保持する。
class GenerateResult extends RefCounted:
	var _code: ErrorCode
	var _output_path: String
	var _context: String
	var _args: Array


	## 状態を保存する。引数配列はコピーし、呼び出し元の変更から保護する。[br]
	## [param code]: 正常状態またはエラーの種類。[br]
	## [param output_path]: 成功時に保存したシーンのパス。失敗時は空文字列にする。[br]
	## [param context]: 対象ファイルのパスやパーツ名を含む文字列。[br]
	## [param args]: SceneGenerator.format_error()で使用する表示用引数。不要な場合は空配列。
	func _init(code: ErrorCode, output_path: String, context: String, args: Array) -> void:
		_code = code
		_output_path = output_path if code == ErrorCode.OK else ""
		_context = "" if code == ErrorCode.OK else context
		_args = [] if code == ErrorCode.OK else args.duplicate()


	## 保存済みのシーンの成功結果を作成する。[br]
	## [param output_path]: 保存したシーンのパス。空文字列を渡さない。
	static func success(output_path: String) -> GenerateResult:
		return GenerateResult.new(ErrorCode.OK, output_path, "", [])


	## エラー対象と表示用引数を含む失敗結果を作成する。[br]
	## [param code]: エラーの種類。ErrorCode.OKを渡さない。[br]
	## [param context]: 対象ファイルのパスやパーツ名を含む文字列。[br]
	## [param args]: 表示用引数。不要な場合は空配列。
	static func failure(code: ErrorCode, context: String, args: Array) -> GenerateResult:
		return GenerateResult.new(code, "", context, args)


	## シーンの生成に成功したかを返す。
	func is_success() -> bool:
		return _code == ErrorCode.OK


	## 保存したシーンのパスを返す。失敗時は空文字列を返す。
	func get_output_path() -> String:
		return _output_path


	## 正常状態またはエラーの種類を返す。
	func get_code() -> ErrorCode:
		return _code


	## エラーの対象を返す。正常状態では空文字列を返す。
	func get_context() -> String:
		return _context


	## エラーメッセージの整形に使用する引数の複製を返す。
	func get_args() -> Array:
		return _args.duplicate()


## 内部メソッドで検出した失敗を_execute()へ伝達する。
var _failure: GenerateResult


## 生成結果から対象を含む日本語メッセージを生成する。[br]
## 正常状態の場合は空文字列を返す。[br]
## [param result]: メッセージを生成する生成結果。
static func format_error(result: GenerateResult) -> String:
	if result.is_success():
		return ""
	return "%s: %s" % [result.get_context(), _format_error_body(result)]


## JSONからスプライトシーンを生成し、生成結果を返す。[br]
## 生成処理ごとに独立したインスタンスを使用する。[br]
## [param json_path]: res://以下にある配置情報JSONのパス。
static func generate(json_path: String) -> GenerateResult:
	return new()._execute(json_path)


## このインスタンスで一回分のシーン生成処理を実行する。[br]
## [param json_path]: res://以下にある配置情報JSONのパス。
func _execute(json_path: String) -> GenerateResult:
	var directory := json_path.get_base_dir()
	var directory_name := directory.get_file()
	if not json_path.begins_with("res://") or directory_name.is_empty():
		return GenerateResult.failure(ErrorCode.INVALID_DIRECTORY, json_path, [])
	var root_name := directory_name.to_pascal_case()
	if not _is_valid_node_name(root_name):
		var context := "%s / ルートノード（ディレクトリ名「%s」）" % [
				json_path,
				directory_name,
		]
		return GenerateResult.failure(ErrorCode.INVALID_NODE_NAME, context, [root_name])
	var output_path := directory.path_join(directory_name + ".tscn")
	if _path_exists(output_path):
		return GenerateResult.failure(ErrorCode.OUTPUT_ALREADY_EXISTS, output_path, [])

	var json := _load_json(json_path)
	if json == null:
		return _failure
	var entries := _collect_entries(json.data, json_path)
	if entries.is_empty():
		return _failure
	var scene_root := _build_scene(root_name, entries)
	if not _save_scene(scene_root, json_path, output_path):
		return _failure
	return GenerateResult.success(output_path)


## 生成結果から対象の接頭辞を含まない日本語メッセージを生成する。[br]
## [param result]: 失敗した生成結果。引数はJSON_OPEN/READ・PACK・SAVEでは[Godotエラーコード]、[br]
## JSON_PARSEでは[行番号, 原因]、INVALID_INTEGERでは[フィールド名, 最小値]、[br]
## ノード名エラーでは[変換後の名前]、テクスチャのエラーでは[画像パス]、その他は空配列。
static func _format_error_body(result: GenerateResult) -> String:
	var args := result.get_args()
	match result.get_code():
		ErrorCode.INVALID_DIRECTORY:
			return "名前のあるres://以下のディレクトリにJSONを配置してください。"
		ErrorCode.OUTPUT_ALREADY_EXISTS:
			return "同名の出力先が存在するため上書きしません。"
		ErrorCode.JSON_OPEN_FAILED:
			return "JSONを読み込めません（%s）。" % error_string(args[0])
		ErrorCode.JSON_READ_FAILED:
			return "JSONの読み取りに失敗しました（%s）。" % error_string(args[0])
		ErrorCode.JSON_PARSE_FAILED:
			return "JSON構文エラー（行%d）: %s" % args
		ErrorCode.INVALID_STRUCTURE:
			return "ルートはcanvasとpartsの辞書を持つオブジェクトにしてください。"
		ErrorCode.EMPTY_PARTS:
			return "partsが空です。"
		ErrorCode.INVALID_PART_STRUCTURE:
			return "パーツ情報は辞書にしてください。"
		ErrorCode.INVALID_INTEGER:
			return "%sは%d以上%d以下の整数にしてください。" % [
					args[0],
					args[1],
					MAX_PIXEL_VALUE,
			]
		ErrorCode.INVALID_NODE_NAME:
			return "変換後のノード名「%s」が無効です。" % args
		ErrorCode.DUPLICATE_NODE_NAME:
			return "変換後のノード名「%s」が重複しています。" % args
		ErrorCode.INVALID_FILENAME:
			return "fileにはディレクトリ指定を含まないPNGファイル名を指定してください。"
		ErrorCode.OUT_OF_BOUNDS:
			return "切り出し範囲が元キャンバスからはみ出しています。"
		ErrorCode.TEXTURE_NOT_FOUND:
			return "画像が存在しません: %s" % args
		ErrorCode.TEXTURE_LOAD_FAILED:
			return "Texture2Dとして画像を読み込めません: %s" % args
		ErrorCode.TEXTURE_SIZE_MISMATCH:
			return "画像サイズがJSONのwidth・heightと一致しません: %s" % args
		ErrorCode.PACK_FAILED:
			return "シーンのパックに失敗しました（%s）。" % error_string(args[0])
		ErrorCode.SAVE_FAILED:
			return "シーンの保存に失敗しました（%s）。" % error_string(args[0])
		_:
			return "不明なエラーです。"


## JSONを読み込んで構文解析し、成功時はJSONインスタンスを返す。[br]
## 読み込み・構文解析の失敗時はエラーを記録してnullを返す。[br]
## [param json_path]: 読み込むJSONファイルのパス。
func _load_json(json_path: String) -> JSON:
	var file := FileAccess.open(json_path, FileAccess.READ)
	if file == null:
		_failure = GenerateResult.failure(ErrorCode.JSON_OPEN_FAILED, json_path, [FileAccess.get_open_error()])
		return null
	var source := file.get_as_text()
	var read_error := file.get_error()
	file.close()
	if read_error != OK and read_error != ERR_FILE_EOF:
		_failure = GenerateResult.failure(ErrorCode.JSON_READ_FAILED, json_path, [read_error])
		return null
	var json := JSON.new()
	if json.parse(source) != OK:
		_failure = GenerateResult.failure(
				ErrorCode.JSON_PARSE_FAILED,
				json_path,
				[json.get_error_line(), json.get_error_message()],
		)
		return null
	return json


## 配置情報を検証し、画像を読み込んで自然順の生成用データを収集する。[br]
## 途中で失敗した場合は、不完全なデータを返さず空配列を返す。[br]
## [param data]: JSONの解析結果。[br]
## [param json_path]: エラー表示と画像パスの基準に使用するJSONパス。
func _collect_entries(data: Variant, json_path: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if not data is Dictionary or not data.get("canvas") is Dictionary or not data.get("parts") is Dictionary:
		_failure = GenerateResult.failure(ErrorCode.INVALID_STRUCTURE, json_path, [])
		return entries
	var canvas: Dictionary = data.canvas
	if not _validate_canvas(canvas, json_path):
		return entries
	var parts: Dictionary = data.parts
	if parts.is_empty():
		_failure = GenerateResult.failure(ErrorCode.EMPTY_PARTS, json_path, [])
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
			_failure = GenerateResult.failure(ErrorCode.INVALID_PART_STRUCTURE, context, [])
			return []
		var node_name := prefix.sub(key, "").to_pascal_case()
		if not _is_valid_node_name(node_name):
			_failure = GenerateResult.failure(ErrorCode.INVALID_NODE_NAME, context, [node_name])
			return []
		if names.has(node_name):
			_failure = GenerateResult.failure(ErrorCode.DUPLICATE_NODE_NAME, context, [node_name])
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
	for field in ["width", "height"]:
		if not _is_integer(canvas.get(field), 1):
			_failure = GenerateResult.failure(ErrorCode.INVALID_INTEGER, json_path, ["canvas." + field, 1])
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
			_failure = GenerateResult.failure(ErrorCode.INVALID_INTEGER, context, [field, minimum])
			return false
	if part.x > canvas.width - part.width or part.y > canvas.height - part.height:
		_failure = GenerateResult.failure(ErrorCode.OUT_OF_BOUNDS, context, [])
		return false
	var filename: Variant = part.get("file")
	if not filename is String or not _is_png_filename(filename):
		_failure = GenerateResult.failure(ErrorCode.INVALID_FILENAME, context, [])
		return false
	return true


## パーツのPNGを読み込み、寸法の一致を確認する。失敗時はnullを返す。[br]
## [param part]: 入力値を検証済みのパーツ情報。[br]
## [param json_path]: 画像パスの基準に使用するJSONパス。[br]
## [param context]: エラー表示に使用するJSONパスとパーツ名。
func _load_texture(part: Dictionary, json_path: String, context: String) -> Texture2D:
	var texture_path := json_path.get_base_dir().path_join(part.file)
	if not FileAccess.file_exists(texture_path):
		_failure = GenerateResult.failure(ErrorCode.TEXTURE_NOT_FOUND, context, [texture_path])
		return null
	var texture := ResourceLoader.load(texture_path, "Texture2D", ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
	if texture == null:
		_failure = GenerateResult.failure(ErrorCode.TEXTURE_LOAD_FAILED, context, [texture_path])
		return null
	if texture.get_width() != part.width or texture.get_height() != part.height:
		_failure = GenerateResult.failure(ErrorCode.TEXTURE_SIZE_MISMATCH, context, [texture_path])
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
		_failure = GenerateResult.failure(ErrorCode.PACK_FAILED, json_path, [pack_error])
		return false
	# 検証・パック中に出力先が作成された場合も上書きしない。
	if _path_exists(output_path):
		_failure = GenerateResult.failure(ErrorCode.OUTPUT_ALREADY_EXISTS, output_path, [])
		return false
	var save_error := ResourceSaver.save(packed, output_path)
	if save_error != OK:
		_failure = GenerateResult.failure(ErrorCode.SAVE_FAILED, output_path, [save_error])
		return false
	return true


## 安全に扱える範囲の整数値か確認する。JSONの整数形式のfloatも許可する。[br]
## [param value]: 検証する値。[br]
## [param minimum]: 許容する最小値。
func _is_integer(value: Variant, minimum: int) -> bool:
	if not (value is int or value is float):
		return false
	return (
			value >= minimum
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
	return not value.is_empty() and value.validate_node_name() == value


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
