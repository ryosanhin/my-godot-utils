extends SceneTree

const TestHelper := preload("res://test_helper/test_helper.gd")
const Generator := preload("res://addons/sprite_assembler/scene_generator.gd")
const WORK := "res://tests/sprite_assembler/fixtures/blue_knight"
const OUTPUT := WORK + "/blue_knight.tscn"
const JSON_PATH := WORK + "/parts.json"
const TEMPORARY_PATHS := [JSON_PATH, OUTPUT, OUTPUT + ".uid"]

var _helper := TestHelper.new(true)


## 初期化後にテストを開始する。
func _initialize() -> void:
	_run.call_deferred()


## 正常系と主要な異常系を検証し、一時データを削除する。
func _run() -> void:
	# 既存ファイルは残し、この実行が専有できるパスだけを後処理する。
	for path: String in TEMPORARY_PATHS:
		if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
			_helper.assert_true(false, "テスト用パスが未使用である: " + path)
			await _helper.finish(self, "SpriteAssembler")
			return
	var tests: Array[Callable] = [
		_test_result_factories, _test_result_args, _test_success, _test_invalid,
		_test_canvas_errors, _test_root_name_error, _test_result_independence,
		_test_format_branches,
	]
	for test in tests:
		test.call()
		# テスト途中のreturnでも呼び出し元で後処理する。
		if not _cleanup():
			break
	await _helper.finish(self, "SpriteAssembler")


## 原点・自然順・ノード名・再読み込み・上書き禁止を確認する。
func _test_success() -> void:
	_helper.change_test_name("保存と再読み込み")
	var data := _valid_data()
	if not _write_json(JSON.stringify(data)):
		return
	var result := Generator.generate(WORK + "/parts.json")
	_assert_ok(result)
	var packed := load(OUTPUT) as PackedScene
	_helper.assert_true(packed != null, "保存したシーンを再読み込みできる")
	if packed == null:
		return
	var scene := packed.instantiate() as Node2D
	_helper.assert_equal(str(scene.name), "BlueKnight", "ルート名をPascalCaseにする")
	var names: Array[String] = []
	for sprite: Sprite2D in scene.get_children():
		names.append(str(sprite.name))
		_helper.assert_equal(sprite.position, Vector2(4, 5), "元キャンバス座標を復元する")
		_helper.assert_false(sprite.centered, "centeredを無効化する")
		_helper.assert_equal(sprite.scale, Vector2.ONE, "scaleは初期値を保つ")
		_helper.assert_equal(sprite.rotation, 0.0, "rotationは初期値を保つ")
		_helper.assert_equal(sprite.z_index, 0, "z_indexは初期値を保つ")
		_helper.assert_same(sprite.owner, scene, "子ノードをルートが所有する")
		_helper.assert_equal(sprite.texture.get_size(), Vector2(2, 3), "外部PNGを維持する")
	_helper.assert_array(names, ["BackHair", "Arm", "Body", "LeftHand"], "記述順によらず自然順になる")
	scene.free()
	var before := FileAccess.get_file_as_bytes(OUTPUT)
	var failure := Generator.generate(WORK + "/parts.json")
	if not _assert_failure(failure):
		return
	_helper.assert_equal(
			failure.get_code(),
			Generator.ErrorCode.OUTPUT_ALREADY_EXISTS,
			"上書き禁止のコードを返す",
	)
	_helper.assert_true(Generator.format_error(failure).contains(OUTPUT), "上書き禁止の対象を表示する")
	_helper.assert_equal(FileAccess.get_file_as_bytes(OUTPUT), before, "既存ファイルの内容を保持する")
	if not _remove_file(OUTPUT):
		return


## 入力異常を検出し、不完全なシーンを保存しないことを確認する。
func _test_invalid() -> void:
	_expect_raw("{", Generator.ErrorCode.JSON_PARSE_FAILED)
	for data in [null, [], {}]:
		_expect_raw(JSON.stringify(data), Generator.ErrorCode.INVALID_STRUCTURE)
	_expect_raw(JSON.stringify({"canvas": {}, "parts": {}}), Generator.ErrorCode.INVALID_INTEGER)
	_expect_raw(
			JSON.stringify({"canvas": {"width": 8, "height": 9}, "parts": {}}),
			Generator.ErrorCode.EMPTY_PARTS,
	)
	for field in ["file", "x", "y", "width", "height"]:
		var data := _valid_data()
		data.parts["00_back_hair"].erase(field)
		var expected_code := (
				Generator.ErrorCode.INVALID_FILENAME
				if field == "file" else Generator.ErrorCode.INVALID_INTEGER
		)
		_expect_raw(JSON.stringify(data), expected_code)
	for field in ["x", "y", "width", "height"]:
		for value in [-1, 0.5, true, "2", null]:
			var data := _valid_data()
			data.parts["00_back_hair"][field] = value
			_expect_raw(JSON.stringify(data), Generator.ErrorCode.INVALID_INTEGER)
	for field in ["width", "height"]:
		for value in [0, -1, 1.2, true, "8", null, 2147483648]:
			var data := _valid_data()
			data.canvas[field] = value
			_expect_raw(JSON.stringify(data), Generator.ErrorCode.INVALID_INTEGER)
	for filename in ["/tmp/a.png", "../pixel.png", "folder/pixel.png", "C:\\pixel.png", "res://pixel.png", "a.jpg", "", 3]:
		var data := _valid_data()
		data.parts["00_back_hair"].file = filename
		_expect_raw(JSON.stringify(data), Generator.ErrorCode.INVALID_FILENAME)
	var missing := _valid_data()
	missing.parts["00_back_hair"].file = "missing.png"
	var missing_result := _expect_raw(JSON.stringify(missing), Generator.ErrorCode.TEXTURE_NOT_FOUND)
	if missing_result == null:
		return
	_helper.assert_true(
			Generator.format_error(missing_result).contains(WORK + "/missing.png"),
			"不存在の画像パスを表示する",
	)
	var duplicate := _valid_data()
	duplicate.parts["03_arm"] = _part()
	var duplicate_result := _expect_raw(JSON.stringify(duplicate), Generator.ErrorCode.DUPLICATE_NODE_NAME)
	if duplicate_result == null:
		return
	_helper.assert_true(duplicate_result.get_context().contains("03_arm"), "原因のパーツ名を保持する")
	_helper.assert_true(Generator.format_error(duplicate_result).contains("Arm"), "変換後のノード名を表示する")
	for key in ["03_", "03_.", "03_..", "03_a.b"]:
		var invalid_name := _valid_data()
		invalid_name.parts[key] = _part()
		_expect_raw(JSON.stringify(invalid_name), Generator.ErrorCode.INVALID_NODE_NAME)
	for field in ["x", "y", "width", "height"]:
		var overflow := _valid_data()
		overflow.parts["00_back_hair"][field] = 2147483648
		_expect_raw(JSON.stringify(overflow), Generator.ErrorCode.INVALID_INTEGER)
	var outside := _valid_data()
	outside.parts["00_back_hair"].x = 8
	_expect_raw(JSON.stringify(outside), Generator.ErrorCode.OUT_OF_BOUNDS)
	var mismatch := _valid_data()
	mismatch.parts["00_back_hair"].width = 1
	_expect_raw(JSON.stringify(mismatch), Generator.ErrorCode.TEXTURE_SIZE_MISMATCH)
	var wrong_part := _valid_data()
	wrong_part.parts["00_back_hair"] = []
	_expect_raw(JSON.stringify(wrong_part), Generator.ErrorCode.INVALID_PART_STRUCTURE)
	var directory_result := Generator.generate("res://parts.json")
	if not _assert_failure(directory_result):
		return
	_helper.assert_equal(
			directory_result.get_code(),
			Generator.ErrorCode.INVALID_DIRECTORY,
			"配置先の不正を識別する",
	)
	_helper.assert_true(not Generator.format_error(directory_result).is_empty(), "配置先のエラーを表示できる")
	var open_result := Generator.generate(WORK + "/missing.json")
	if not _assert_failure(open_result):
		return
	_helper.assert_equal(
			open_result.get_code(),
			Generator.ErrorCode.JSON_OPEN_FAILED,
			"JSON読み込みの失敗を識別する",
	)
	_helper.assert_true(not Generator.format_error(open_result).is_empty(), "組み込みエラーを含むメッセージを生成できる")
	# 不正な型のpartsとcanvasも個別に確認する。
	for field in ["parts", "canvas"]:
		var data := _valid_data()
		data[field] = []
		_expect_raw(JSON.stringify(data), Generator.ErrorCode.INVALID_STRUCTURE)


## キャンバスの不正・欠落フィールドを特定し、幅から検証することを確認する。
func _test_canvas_errors() -> void:
	var cases := [
		[{"width": 0, "height": 9}, "width"],
		[{"width": 8, "height": 0}, "height"],
		[{"width": 0, "height": 0}, "width"],
		[{"height": 9}, "width"],
		[{"width": 8}, "height"],
		[{}, "width"],
	]
	for test_case in cases:
		var data := _valid_data()
		data.canvas = test_case[0]
		var info := _expect_raw(JSON.stringify(data), Generator.ErrorCode.INVALID_INTEGER)
		if info == null:
			return
		var message := Generator.format_error(info)
		var field := "canvas." + str(test_case[1])
		var other_field := "canvas.height" if test_case[1] == "width" else "canvas.width"
		_helper.assert_equal(info.get_context(), WORK + "/parts.json", "キャンバスの対象はJSONパスである")
		_helper.assert_true(message.contains(field), "最初の不正フィールドを表示する")
		_helper.assert_false(message.contains(other_field), "他のフィールドをエラーとして表示しない")


## Windowsでも使用できるディレクトリ名で、変換元と不正なルート名を特定する。
func _test_root_name_error() -> void:
	_helper.change_test_name("ルートノード名のエラー")
	var directory := "res://tests/sprite_assembler/fixtures/invalid.root"
	var json_path := directory.path_join("parts.json")
	var output_path := directory.path_join("invalid.root.tscn")
	var info := Generator.generate(json_path)
	if not _assert_failure(info):
		return
	_helper.assert_equal(info.get_code(), Generator.ErrorCode.INVALID_NODE_NAME, "ルート名の不正を識別する")
	_helper.assert_true(info.get_context().begins_with(json_path), "対象JSONパスを保持する")
	var detail := info.get_context().trim_prefix(json_path)
	_helper.assert_true(detail.contains("ルートノード"), "追加した対象情報でルートノードを特定する")
	_helper.assert_true(detail.contains("ディレクトリ名「invalid.root」"), "パス以外の情報に変換元の名前を保持する")
	_helper.assert_true(Generator.format_error(info).contains("Invalid.root"), "変換後のルート名を表示する")
	_helper.assert_false(FileAccess.file_exists(output_path), "不正なルート名でシーンを保存しない")


## 成功・失敗のファクトリが生成結果の契約を満たすことを確認する。
func _test_result_factories() -> void:
	_helper.change_test_name("生成結果のファクトリ")
	var success := Generator.GenerateResult.success(OUTPUT)
	_helper.assert_true(success is Generator.GenerateResult, "有効な成功結果を返す")
	_helper.assert_true(success.is_success(), "OKを成功と判定する")
	_helper.assert_equal(success.get_code(), Generator.ErrorCode.OK, "成功コードを返す")
	_helper.assert_equal(success.get_output_path(), OUTPUT, "成功時は保存先を保持する")
	_helper.assert_equal(success.get_context(), "", "成功時の対象は空である")
	_helper.assert_array(success.get_args(), [], "成功時の引数は空である")
	_helper.assert_equal(Generator.format_error(success), "", "成功時のメッセージは空である")
	var failure := Generator.GenerateResult.failure(Generator.ErrorCode.INVALID_INTEGER, "example", ["width", 1])
	_helper.assert_true(failure is Generator.GenerateResult, "有効な失敗結果を返す")
	_helper.assert_false(failure.is_success(), "エラーコードを失敗と判定する")
	_helper.assert_equal(failure.get_code(), Generator.ErrorCode.INVALID_INTEGER, "失敗コードを返す")
	_helper.assert_equal(failure.get_output_path(), "", "失敗時の保存先は空である")
	_helper.assert_equal(failure.get_context(), "example", "失敗時の対象を保持する")
	_helper.assert_array(failure.get_args(), ["width", 1], "失敗時の引数を保持する")
	_helper.assert_expected_error(Generator.format_error(failure), "widthは1以上", "失敗情報を整形できる")
	var normalized := Generator.GenerateResult.new(Generator.ErrorCode.INVALID_DIRECTORY, OUTPUT, "example", [])
	_helper.assert_equal(normalized.get_output_path(), "", "失敗時は渡された保存先を空にする")


## 成功結果の保存先・コード・対象・引数・メッセージを確認する。[br]
## [param result]: 生成処理から取得した結果。
func _assert_ok(result: Generator.GenerateResult) -> void:
	_helper.assert_true(result is Generator.GenerateResult, "有効な生成結果を返す")
	if result == null:
		return
	_helper.assert_true(result.is_success(), "シーンの生成に成功する")
	_helper.assert_equal(result.get_output_path(), OUTPUT, "保存先を保持する")
	_helper.assert_equal(result.get_code(), Generator.ErrorCode.OK, "エラーが発生していない")
	_helper.assert_equal(result.get_context(), "", "正常時の対象は空である")
	_helper.assert_array(result.get_args(), [], "正常時の引数は空である")
	_helper.assert_equal(Generator.format_error(result), "", "正常時のメッセージは空である")


## 正常時の正規化と、入力・取得した配列の変更から引数が保護されることを確認する。
func _test_result_args() -> void:
	_helper.change_test_name("エラー引数の独立性")
	var ok_info := Generator.GenerateResult.new(Generator.ErrorCode.OK, OUTPUT, "unused-context", ["unused-arg"])
	_helper.assert_equal(ok_info.get_output_path(), OUTPUT, "正常時は渡された保存先を保持する")
	_helper.assert_equal(ok_info.get_code(), Generator.ErrorCode.OK, "正常コードを保持する")
	_helper.assert_equal(ok_info.get_context(), "", "正常時は渡された対象を空にする")
	_helper.assert_array(ok_info.get_args(), [], "正常時は渡された引数を空にする")
	var source: Array = ["width", 1]
	var info := Generator.GenerateResult.failure(Generator.ErrorCode.INVALID_INTEGER, "example", source)
	_helper.assert_array(info.get_args(), ["width", 1], "異常時の引数を取得できる")
	source[0] = "changed"
	source.clear()
	_helper.assert_array(info.get_args(), ["width", 1], "元配列の変更で保持した引数は変わらない")
	var args := info.get_args()
	args[0] = "changed"
	args[1] = 99
	_helper.assert_array(info.get_args(), ["width", 1], "取得した配列の要素変更から引数を保護する")
	args.clear()
	_helper.assert_array(info.get_args(), ["width", 1], "取得した配列のクリアから引数を保護する")
	var message := Generator.format_error(info)
	_helper.assert_true(message.contains("width"), "取得配列の変更後も元のフィールド名を表示する")
	_helper.assert_true(message.contains("は1以上"), "取得配列の変更後も元の最小値を表示する")


## 静的メソッドを連続実行しても、引数を含む取得済みの生成結果が変化しないことを確認する。
func _test_result_independence() -> void:
	_helper.change_test_name("生成結果の独立性")
	var data := _valid_data()
	data.canvas.width = 0
	var previous := _expect_raw(JSON.stringify(data), Generator.ErrorCode.INVALID_INTEGER)
	if previous == null:
		return
	var previous_message := Generator.format_error(previous)
	if not _write_json(JSON.stringify(_valid_data())):
		return
	var success := Generator.generate(WORK + "/parts.json")
	_assert_ok(success)
	_helper.assert_equal(previous.get_code(), Generator.ErrorCode.INVALID_INTEGER, "成功後も以前の失敗コードを保持する")
	_helper.assert_equal(previous.get_context(), WORK + "/parts.json", "成功後も以前の対象を保持する")
	_helper.assert_array(previous.get_args(), ["canvas.width", 1], "成功後も以前の引数を保持する")
	_helper.assert_equal(previous.get_output_path(), "", "失敗結果に後続の保存先が混入しない")
	_helper.assert_equal(Generator.format_error(previous), previous_message, "成功後も同じ失敗メッセージを生成できる")
	if not _remove_file(OUTPUT):
		return
	data = _valid_data()
	data.parts["00_back_hair"].x = -1
	var next := _expect_raw(JSON.stringify(data), Generator.ErrorCode.INVALID_INTEGER)
	if next == null:
		return
	_helper.assert_equal(next.get_context(), WORK + "/parts.json / パーツ「00_back_hair」", "次の失敗対象を保持する")
	_helper.assert_array(next.get_args(), ["x", 0], "次の失敗の引数を保持する")
	_assert_ok(success)
	_helper.assert_false(previous.is_success(), "後続の失敗後も以前の結果は失敗である")
	_helper.assert_equal(previous.get_code(), Generator.ErrorCode.INVALID_INTEGER, "後続の失敗後も以前のコードを保持する")
	_helper.assert_equal(previous.get_context(), WORK + "/parts.json", "異なる失敗対象が混入しない")
	_helper.assert_array(previous.get_args(), ["canvas.width", 1], "異なる失敗引数が混入しない")
	_helper.assert_equal(previous.get_output_path(), "", "後続の失敗後も以前の失敗の保存先は空である")
	_helper.assert_equal(Generator.format_error(previous), previous_message, "後続の失敗後も以前と同じメッセージを生成できる")


## 通常の入力テストで通らない分岐と、引数のコピー・反映を確認する。
func _test_format_branches() -> void:
	_helper.change_test_name("エラーフォーマット")
	var cases := {
		Generator.ErrorCode.JSON_READ_FAILED: [ERR_FILE_CANT_READ],
		Generator.ErrorCode.TEXTURE_LOAD_FAILED: ["res://example/part.png"],
		Generator.ErrorCode.PACK_FAILED: [ERR_CANT_CREATE],
		Generator.ErrorCode.SAVE_FAILED: [ERR_CANT_CREATE],
	}
	for code: Generator.ErrorCode in cases:
		var args: Array = cases[code]
		var info := Generator.GenerateResult.failure(code, "format-context", args)
		var message := Generator.format_error(info)
		_helper.assert_true(not message.trim_prefix("format-context: ").is_empty(), "未通過のエラーもメッセージを生成できる")
		_helper.assert_true(message.contains("format-context"), "対象を表示する")
		var detail := str(args[0]) if code == Generator.ErrorCode.TEXTURE_LOAD_FAILED else error_string(args[0])
		_helper.assert_true(message.contains(detail), "画像パスまたは組み込みエラーを表示する")
	var ok_info := Generator.GenerateResult.success(OUTPUT)
	_helper.assert_equal(Generator.format_error(ok_info), "", "OKの静的フォーマットも空である")
	var unknown := 999 as Generator.ErrorCode
	var unknown_info := Generator.GenerateResult.new(unknown, "ignored-output", "format-context", [])
	var unknown_body := Generator.format_error(unknown_info).trim_prefix("format-context: ")
	_helper.assert_false(unknown_body.is_empty(), "未知のコードにもフォールバックがある")

	var args: Array = ["requested_field", 3]
	var info := Generator.GenerateResult.failure(Generator.ErrorCode.INVALID_INTEGER, "format-context", args)
	args[0] = "changed_field"
	args[1] = 99
	var message := Generator.format_error(info)
	_helper.assert_true(message.contains("requested_field"), "保持したフィールド名は元配列の変更を受けない")
	_helper.assert_true(message.contains("は3以上"), "保持した最小値は元配列の変更を受けない")
	_helper.assert_false(message.contains("changed_field"), "変更後の引数を参照しない")
	for integer_args in [["x", 0], ["width", 1]]:
		var integer_info := Generator.GenerateResult.failure(
				Generator.ErrorCode.INVALID_INTEGER, "format-context", integer_args,
		)
		var integer_message := Generator.format_error(integer_info)
		_helper.assert_true(integer_message.contains(str(integer_args[0])), "整数値の対象フィールドを表示する")
		_helper.assert_true(integer_message.contains("は%d以上" % integer_args[1]), "対象の最小値を上限と区別して表示する")
		_helper.assert_true(integer_message.contains("%d以下" % Generator.MAX_PIXEL_VALUE), "許容される最大値を表示する")

	var parse_info := Generator.GenerateResult.failure(
			Generator.ErrorCode.JSON_PARSE_FAILED,
			"json-context",
			[7, "parse-detail"],
	)
	var parse_message := Generator.format_error(parse_info)
	_helper.assert_true(parse_message.contains("7"), "JSONの行番号を表示する")
	_helper.assert_true(parse_message.contains("parse-detail"), "JSONの解析エラー内容を表示する")


## 共通の正常データを返す。数字の桁数と接頭辞なしを含む。
func _valid_data() -> Dictionary:
	return {
		"canvas": {"width": 8, "height": 9},
		"parts": {"10_body": _part(), "left_hand": _part(), "2_arm": _part(), "00_back_hair": _part()},
	}


## floatとして解析されても受理できるパーツ情報を返す。
func _part() -> Dictionary:
	return {"file": "pixel.png", "x": 4.0, "y": 5.0, "width": 2.0, "height": 3.0}


## JSONファイルを書き込み、準備に成功したかを返す。[br]
## [param source]: 書き込む文字列。
func _write_json(source: String) -> bool:
	var file := FileAccess.open(JSON_PATH, FileAccess.WRITE)
	var open_error := FileAccess.get_open_error()
	_helper.assert_equal(open_error, OK, "JSONを作成できる: " + JSON_PATH)
	if file == null:
		return false
	file.store_string(source)
	file.flush()
	var write_error := file.get_error()
	file.close()
	_helper.assert_equal(write_error, OK, "JSONを書き込める: " + JSON_PATH)
	return write_error == OK


## 失敗結果が有効かを確認し、成否と保存先の契約を検証する。[br]
## [param result]: 生成処理から取得した結果。
func _assert_failure(result: Generator.GenerateResult) -> bool:
	_helper.assert_true(result is Generator.GenerateResult, "失敗時も有効な生成結果を返す")
	if result == null:
		return false
	_helper.assert_false(result.is_success(), "不正入力を拒否する")
	_helper.assert_equal(result.get_output_path(), "", "失敗時は保存先を返さない")
	return true


## 不正入力の失敗・コード・対象・出力なしを検証し、取得した結果を返す。[br]
## 結果がnullの場合は失敗を記録してnullを返す。[br]
## [param source]: JSON文字列。[br]
## [param expected_code]: 期待するエラーの種類。
func _expect_raw(source: String, expected_code: Generator.ErrorCode) -> Generator.GenerateResult:
	_helper.change_test_name("入力検証: " + Generator.ErrorCode.find_key(expected_code))
	if not _cleanup() or not _write_json(source):
		return null
	var result := Generator.generate(WORK + "/parts.json")
	if not _assert_failure(result):
		return null
	_helper.assert_equal(result.get_code(), expected_code, "期待するエラーコードを返す")
	var message := Generator.format_error(result)
	_helper.assert_false(message.trim_prefix(result.get_context() + ": ").is_empty(), "エラー本文を生成できる")
	_helper.assert_true(result.get_context().begins_with(WORK + "/parts.json"), "対象のJSONパスを保持する")
	_helper.assert_true(message.contains(WORK + "/parts.json"), "対象のJSONパスを表示する")
	_helper.assert_false(FileAccess.file_exists(OUTPUT), "不完全なシーンを保存しない")
	return result


## 開始時に未使用と確認した一時ファイルを削除する。
func _cleanup() -> bool:
	var succeeded := true
	for path: String in TEMPORARY_PATHS:
		if not _remove_file(path):
			succeeded = false
	return succeeded


## 一時ファイルがあれば削除し、失敗を記録する。[br]
## [param path]: このテストが専有するファイルのパス。
func _remove_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return true
	var error := DirAccess.remove_absolute(path)
	_helper.assert_equal(error, OK, "一時ファイルを削除できる: " + path)
	return error == OK
