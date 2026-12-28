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
		_test_result_factories, _test_result_args, _test_success,
		_test_json_syntax, _test_structure, _test_canvas_errors, _test_part_integers,
		_test_numeric_boundaries, _test_filenames, _test_textures, _test_node_names,
		_test_input_paths, _test_result_independence,
		_test_format_branches,
	]
	for test in tests:
		test.call()
		# テスト途中のreturnでも呼び出し元で後処理する。
		if not _cleanup():
			break
	await _helper.finish(self, "SpriteAssembler")


## 異なる4座標の復元・自然順・名前・画像参照・再読み込み・上書き禁止を確認する。
func _test_success() -> void:
	_helper.change_test_name("保存と再読み込み")
	var data := _valid_data()
	# JSONの記述順と自然順を変え、各パーツを異なる位置に配置する。
	data.parts["10_body"].x = 0
	data.parts["10_body"].y = 6
	data.parts["left_hand"].x = 6
	data.parts["left_hand"].y = 6
	data.parts["2_arm"].x = 6
	data.parts["2_arm"].y = 0
	data.parts["00_back_hair"].x = 0
	data.parts["00_back_hair"].y = 0
	if not _write_json(JSON.stringify(data)):
		return
	var result := Generator.generate(JSON_PATH)
	_assert_ok(result)
	if result == null or not result.is_success():
		return
	var packed := ResourceLoader.load(OUTPUT, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	_helper.assert_true(packed != null, "保存したシーンを再読み込みできる")
	if packed == null:
		return
	var scene := packed.instantiate()
	_helper.assert_true(scene is Node2D, "ルートはNode2Dである")
	if not scene is Node2D:
		if is_instance_valid(scene):
			scene.free()
		return
	_helper.assert_equal(str(scene.name), "BlueKnight", "ルート名をPascalCaseにする")
	# 入力の並びや座標計算から期待値を組み立てず、表示順で明示する。
	var expected := [
		["BackHair", Vector2(0, 0)],
		["Arm", Vector2(6, 0)],
		["Body", Vector2(0, 6)],
		["LeftHand", Vector2(6, 6)],
	]
	_helper.assert_equal(scene.get_child_count(), expected.size(), "4パーツを保存する")
	for index in mini(scene.get_child_count(), expected.size()):
		_helper.change_test_name("保存と再読み込み: %d / %s" % [index, expected[index][0]])
		var sprite := scene.get_child(index) as Sprite2D
		_helper.assert_true(sprite != null, "子ノードはSprite2Dである")
		if sprite == null:
			continue
		_helper.assert_equal(str(sprite.name), expected[index][0], "ノード名を変換し自然順に並べる")
		_helper.assert_equal(sprite.position, expected[index][1], "対応するパーツの元キャンバス座標を復元する")
		_helper.assert_false(sprite.centered, "centeredを無効化する")
		_helper.assert_equal(sprite.scale, Vector2.ONE, "scaleは初期値を保つ")
		_helper.assert_equal(sprite.rotation, 0.0, "rotationは初期値を保つ")
		_helper.assert_equal(sprite.z_index, 0, "z_indexは初期値を保つ")
		_helper.assert_same(sprite.owner, scene, "子ノードをルートが所有する")
		_helper.assert_true(sprite.texture != null, "パーツがテクスチャを保持する")
		if sprite.texture != null:
			_helper.assert_equal(sprite.texture.resource_path, WORK + "/pixel.png", "パーツの外部PNG参照を保持する")
			_helper.assert_equal(sprite.texture.get_size(), Vector2(2, 3), "テクスチャの寸法を保持する")
	scene.free()
	_helper.change_test_name("既存ファイルの上書き禁止")
	var before := FileAccess.get_file_as_bytes(OUTPUT)
	_helper.assert_false(before.is_empty(), "上書き禁止検証のために既存ファイルを読み込める")
	if before.is_empty():
		return
	var failure := Generator.generate(JSON_PATH)
	# 出力が存在するケースなので「出力なし」の共通アサーションは使わない。
	_helper.assert_true(failure is Generator.GenerateResult, "上書き禁止でも有効な結果を返す")
	if failure != null:
		_helper.assert_equal(failure.get_code(), Generator.ErrorCode.OUTPUT_ALREADY_EXISTS, "上書き禁止のコードを返す")
		_helper.assert_equal(failure.get_context(), OUTPUT, "上書き禁止の出力先を保持する")
		_helper.assert_array(failure.get_args(), [], "上書き禁止の引数は空である")
	_helper.assert_equal(FileAccess.get_file_as_bytes(OUTPUT), before, "既存ファイルの内容を保持する")


## 不正なJSON構文のコード・対象・解析情報と、失敗結果の契約を確認する。
func _test_json_syntax() -> void:
	var result := _expect_raw("{", Generator.ErrorCode.JSON_PARSE_FAILED, "不正なJSON構文")
	if result == null:
		return
	_helper.assert_false(result.is_success(), "生成した失敗結果は成功と判定しない")
	_helper.assert_equal(result.get_output_path(), "", "生成失敗時の保存先は空である")
	_helper.assert_equal(result.get_context(), JSON_PATH, "構文エラーのJSONパスを保持する")
	var args := result.get_args()
	_helper.assert_equal(args.size(), 2, "行番号と解析エラーの2引数を保持する")
	if args.size() != 2:
		return
	_helper.assert_true(args[0] is int and args[0] >= 0, "解析エラーの行番号を保持する")
	_helper.assert_true(args[1] is String and not args[1].is_empty(), "解析エラーの原因を保持する")


## ルート・必須辞書の欠落/null/型不一致・空パーツ・個別パーツの構造を確認する。
func _test_structure() -> void:
	for data in [null, [], {}]:
		_expect_raw(JSON.stringify(data), Generator.ErrorCode.INVALID_STRUCTURE, "ルート = %s" % var_to_str(data))
	for field in ["parts", "canvas"]:
		var missing := _valid_data()
		missing.erase(field)
		_expect_invalid(missing, Generator.ErrorCode.INVALID_STRUCTURE, field + " 欠落")
		for value in [null, []]:
			var data := _valid_data()
			data[field] = value
			_expect_invalid(data, Generator.ErrorCode.INVALID_STRUCTURE, "%s = %s" % [field, var_to_str(value)])
	var empty := _valid_data()
	empty.parts = {}
	_expect_invalid(empty, Generator.ErrorCode.EMPTY_PARTS, "partsが空")
	for value in [null, []]:
		var data := _valid_data()
		data.parts["00_back_hair"] = value
		var info := _expect_invalid(
				data,
				Generator.ErrorCode.INVALID_PART_STRUCTURE,
				"parts.00_back_hair = %s" % var_to_str(value),
		)
		if info != null:
			_helper.assert_equal(info.get_context(), JSON_PATH + " / パーツ「00_back_hair」", "構造が不正なパーツを保持する")
			_helper.assert_array(info.get_args(), [], "パーツ構造エラーの引数は空である")


## キャンバスの欠落・0・検証順序をまとめ、型と整数の範囲も個別に確認する。
func _test_canvas_errors() -> void:
	var cases := [
		[{"width": 0, "height": 9}, "width", "canvas.width = 0"],
		[{"width": 8, "height": 0}, "height", "canvas.height = 0"],
		[{"width": 0, "height": 0}, "width", "canvas.width/height = 0（widthを先に検証）"],
		[{"height": 9}, "width", "canvas.width 欠落"],
		[{"width": 8}, "height", "canvas.height 欠落"],
		[{}, "width", "canvas.width/height 欠落（widthを先に検証）"],
	]
	for test_case in cases:
		var data := _valid_data()
		data.canvas = test_case[0]
		var info := _expect_invalid(data, Generator.ErrorCode.INVALID_INTEGER, test_case[2])
		if info != null:
			_helper.assert_equal(info.get_context(), JSON_PATH, "キャンバスの対象はJSONパスである")
			_helper.assert_array(info.get_args(), ["canvas." + str(test_case[1]), 1], "最初の不正フィールドと最小値を保持する")
	for field in ["width", "height"]:
		for value in [-1, 1.2, true, "8", null, 2147483648]:
			var data := _valid_data()
			data.canvas[field] = value
			_expect_invalid(data, Generator.ErrorCode.INVALID_INTEGER, "canvas.%s = %s" % [field, var_to_str(value)])


## 各パーツ数値の欠落・型不一致・小数・負数・上限超過を確認する。
func _test_part_integers() -> void:
	for field in ["x", "y", "width", "height"]:
		var missing := _valid_data()
		missing.parts["00_back_hair"].erase(field)
		var info := _expect_invalid(missing, Generator.ErrorCode.INVALID_INTEGER, "parts.00_back_hair.%s 欠落" % field)
		if info != null:
			var minimum := 0 if field == "x" or field == "y" else 1
			_helper.assert_array(info.get_args(), [field, minimum], "欠落した数値フィールドと最小値を保持する")
		for value in [-1, 0.5, true, "2", null, 2147483648]:
			var data := _valid_data()
			data.parts["00_back_hair"][field] = value
			_expect_invalid(data, Generator.ErrorCode.INVALID_INTEGER, "parts.00_back_hair.%s = %s" % [field, var_to_str(value)])
	for field in ["width", "height"]:
		var data := _valid_data()
		data.parts["00_back_hair"][field] = 0
		_expect_invalid(data, Generator.ErrorCode.INVALID_INTEGER, "parts.00_back_hair.%s = %s" % [field, var_to_str(0)])


## 整数の許容端点と、キャンバス境界に一致する配置・1px超える配置を確認する。
func _test_numeric_boundaries() -> void:
	# 空パーツのエラーに到達すれば、画像サイズに左右されずキャンバスの端点を確認できる。
	for field in ["width", "height"]:
		for value in [1, 1.0, 2147483647]:
			var data := _valid_data()
			data.canvas[field] = value
			data.parts = {}
			_expect_invalid(data, Generator.ErrorCode.EMPTY_PARTS, "canvas.%s = %s / partsが空" % [field, var_to_str(value)])
	# 数値自体は有効でも、画像寸法と違えばサイズ不一致として拒否する。
	for field in ["width", "height"]:
		for value in [1, 2147483647]:
			var data := _valid_data()
			data.canvas = {"width": 2147483647, "height": 2147483647}
			data.parts = {"part": _part()}
			data.parts.part.x = 0
			data.parts.part.y = 0
			data.parts.part[field] = value
			_expect_invalid(
					data,
					Generator.ErrorCode.TEXTURE_SIZE_MISMATCH,
					"parts.part.%s = %s（整数範囲内・画像寸法と不一致）" % [field, var_to_str(value)],
			)
	for field in ["x", "y"]:
		var outside := _valid_data()
		outside.parts["00_back_hair"][field] = 7
		_expect_invalid(outside, Generator.ErrorCode.OUT_OF_BOUNDS, "parts.00_back_hair.%s = 7（1pxはみ出し）" % field)
		var maximum := _valid_data()
		maximum.canvas = {"width": 2147483647, "height": 2147483647}
		maximum.parts["00_back_hair"][field] = 2147483647
		_expect_invalid(maximum, Generator.ErrorCode.OUT_OF_BOUNDS, "parts.00_back_hair.%s = 2147483647（整数上限・範囲外）" % field)
	# 2x3画像の右下が8x9キャンバスの端に一致する。整数形式のfloatも受理する。
	var boundary := _valid_data()
	boundary.parts = {"part": {"file": "pixel.png", "x": 6.0, "y": 6.0, "width": 2.0, "height": 3.0}}
	_helper.change_test_name("キャンバス右下の境界に一致する配置")
	if not _write_json(JSON.stringify(boundary)):
		return
	_assert_ok(Generator.generate(JSON_PATH))
	_helper.assert_true(FileAccess.file_exists(OUTPUT), "境界に一致する配置を保存できる")


## fileの欠落と、不正なパス・拡張子・値の型を確認する。
func _test_filenames() -> void:
	var missing := _valid_data()
	missing.parts["00_back_hair"].erase("file")
	_expect_invalid(missing, Generator.ErrorCode.INVALID_FILENAME, "parts.00_back_hair.file 欠落")
	for filename in ["/tmp/a.png", "../pixel.png", "folder/pixel.png", "C:\\pixel.png", "res://pixel.png", "a.jpg", "", 3, null]:
		var data := _valid_data()
		data.parts["00_back_hair"].file = filename
		_expect_invalid(data, Generator.ErrorCode.INVALID_FILENAME, "parts.00_back_hair.file = %s" % var_to_str(filename))


## 画像の不存在とサイズ不一致について、対象パーツと画像パスを確認する。
func _test_textures() -> void:
	var missing := _valid_data()
	missing.parts["00_back_hair"].file = "missing.png"
	var mismatch := _valid_data()
	mismatch.parts["00_back_hair"].width = 1
	var cases := [
		[missing, Generator.ErrorCode.TEXTURE_NOT_FOUND, "missing.png", "parts.00_back_hair.file = \"missing.png\"（画像不存在）"],
		[mismatch, Generator.ErrorCode.TEXTURE_SIZE_MISMATCH, "pixel.png", "parts.00_back_hair.width = 1（画像寸法と不一致）"],
	]
	for test_case in cases:
		var info := _expect_invalid(test_case[0], test_case[1], test_case[3])
		if info != null:
			_helper.assert_equal(info.get_context(), JSON_PATH + " / パーツ「00_back_hair」", "画像エラーのパーツを保持する")
			_helper.assert_array(info.get_args(), [WORK.path_join(test_case[2])], "対象の画像パスを保持する")


## パーツ名の不正・変換後の重複と、ディレクトリ由来のルート名を確認する。
func _test_node_names() -> void:
	var duplicate := _valid_data()
	duplicate.parts["03_arm"] = _part()
	var duplicate_result := _expect_invalid(duplicate, Generator.ErrorCode.DUPLICATE_NODE_NAME, "パーツ名03_arm（変換後のArmが重複）")
	if duplicate_result != null:
		_helper.assert_equal(duplicate_result.get_context(), JSON_PATH + " / パーツ「03_arm」", "重複したパーツを保持する")
		_helper.assert_array(duplicate_result.get_args(), ["Arm"], "変換後の重複名を保持する")
	for key in ["03_", "03_.", "03_..", "03_a.b"]:
		var data := _valid_data()
		data.parts[key] = _part()
		var info := _expect_invalid(data, Generator.ErrorCode.INVALID_NODE_NAME, "パーツ名 = %s" % var_to_str(key))
		if info != null:
			_helper.assert_equal(info.get_context(), JSON_PATH + " / パーツ「%s」" % key, "不正な名前のパーツを保持する")
		_helper.assert_array(info.get_args(), [{"03_": "", "03_.": ".", "03_..": "..", "03_a.b": "A.b"}[key]], "変換後の不正な名前を保持する")
	_helper.change_test_name("ルートノード名のエラー")
	var directory := "res://tests/sprite_assembler/fixtures/invalid.root"
	var json_path := directory.path_join("parts.json")
	var output_path := directory.path_join("invalid.root.tscn")
	var info := Generator.generate(json_path)
	_assert_failure(info, Generator.ErrorCode.INVALID_NODE_NAME, output_path)
	if info != null:
		_helper.assert_equal(info.get_context(), json_path + " / ルートノード（ディレクトリ名「invalid.root」）", "対象JSONと変換元ディレクトリを保持する")
		_helper.assert_array(info.get_args(), ["Invalid.root"], "変換後のルート名を保持する")


## プロジェクト直下への配置と、JSONを開けない場合の情報を確認する。
func _test_input_paths() -> void:
	_helper.change_test_name("入力パスのエラー")
	var directory_result := Generator.generate("res://parts.json")
	_assert_failure(directory_result, Generator.ErrorCode.INVALID_DIRECTORY, OUTPUT)
	if directory_result != null:
		_helper.assert_equal(directory_result.get_context(), "res://parts.json", "配置先の不正なパスを保持する")
		_helper.assert_array(directory_result.get_args(), [], "配置先エラーの引数は空である")
	var open_result := Generator.generate(WORK + "/missing.json")
	_assert_failure(open_result, Generator.ErrorCode.JSON_OPEN_FAILED, OUTPUT)
	if open_result != null:
		_helper.assert_equal(open_result.get_context(), WORK + "/missing.json", "読み込めないJSONパスを保持する")
		_helper.assert_array(open_result.get_args(), [ERR_FILE_NOT_FOUND], "読み込み失敗の組み込みエラーを保持する")


## 成功・失敗のファクトリが生成結果の契約を満たすことを確認する。
func _test_result_factories() -> void:
	_helper.change_test_name("生成結果のファクトリ")
	var success := Generator.GenerateResult.success(OUTPUT)
	_assert_ok(success)
	var failure := Generator.GenerateResult.failure(Generator.ErrorCode.INVALID_INTEGER, "example", ["width", 1])
	_helper.assert_true(failure is Generator.GenerateResult, "有効な失敗結果を返す")
	if failure == null:
		return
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
	var previous := _expect_invalid(data, Generator.ErrorCode.INVALID_INTEGER, "canvas.width = 0 / 取得済み結果の独立性")
	if previous == null:
		return
	var previous_message := Generator.format_error(previous)
	if not _write_json(JSON.stringify(_valid_data())):
		return
	var success := Generator.generate(WORK + "/parts.json")
	_assert_ok(success)
	if success == null or not success.is_success():
		return
	_helper.assert_not_equal(success, previous, "成功と失敗で別の結果を返す")
	_helper.assert_equal(previous.get_code(), Generator.ErrorCode.INVALID_INTEGER, "成功後も以前の失敗コードを保持する")
	_helper.assert_equal(previous.get_context(), WORK + "/parts.json", "成功後も以前の対象を保持する")
	_helper.assert_array(previous.get_args(), ["canvas.width", 1], "成功後も以前の引数を保持する")
	_helper.assert_equal(previous.get_output_path(), "", "失敗結果に後続の保存先が混入しない")
	_helper.assert_equal(Generator.format_error(previous), previous_message, "成功後も同じ失敗メッセージを生成できる")
	if not _remove_file(OUTPUT):
		return
	data = _valid_data()
	data.parts["00_back_hair"].x = -1
	var next := _expect_invalid(data, Generator.ErrorCode.INVALID_INTEGER, "parts.00_back_hair.x = -1 / 後続生成の独立性")
	if next == null:
		return
	_helper.assert_not_equal(next, previous, "連続した失敗でも別の結果を返す")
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
		Generator.ErrorCode.INVALID_DIRECTORY: [[], "名前のあるres://以下"],
		Generator.ErrorCode.OUTPUT_ALREADY_EXISTS: [[], "上書きしません"],
		Generator.ErrorCode.JSON_OPEN_FAILED: [[ERR_FILE_NOT_FOUND], "JSONを読み込めません（%s）" % error_string(ERR_FILE_NOT_FOUND)],
		Generator.ErrorCode.JSON_READ_FAILED: [[ERR_FILE_CANT_READ], "JSONの読み取りに失敗しました（%s）" % error_string(ERR_FILE_CANT_READ)],
		Generator.ErrorCode.INVALID_STRUCTURE: [[], "canvasとpartsの辞書"],
		Generator.ErrorCode.EMPTY_PARTS: [[], "partsが空"],
		Generator.ErrorCode.INVALID_PART_STRUCTURE: [[], "パーツ情報は辞書"],
		Generator.ErrorCode.INVALID_NODE_NAME: [["Invalid.name"], "変換後のノード名「Invalid.name」が無効"],
		Generator.ErrorCode.DUPLICATE_NODE_NAME: [["Arm"], "変換後のノード名「Arm」が重複"],
		Generator.ErrorCode.INVALID_FILENAME: [[], "fileにはディレクトリ指定を含まないPNGファイル名"],
		Generator.ErrorCode.OUT_OF_BOUNDS: [[], "元キャンバスからはみ出し"],
		Generator.ErrorCode.TEXTURE_NOT_FOUND: [["res://missing.png"], "画像が存在しません: res://missing.png"],
		Generator.ErrorCode.TEXTURE_LOAD_FAILED: [["res://part.png"], "Texture2Dとして画像を読み込めません: res://part.png"],
		Generator.ErrorCode.TEXTURE_SIZE_MISMATCH: [["res://part.png"], "画像サイズがJSONのwidth・heightと一致しません: res://part.png"],
		Generator.ErrorCode.PACK_FAILED: [[ERR_CANT_CREATE], "シーンのパックに失敗しました（%s）" % error_string(ERR_CANT_CREATE)],
		Generator.ErrorCode.SAVE_FAILED: [[ERR_CANT_CREATE], "シーンの保存に失敗しました（%s）" % error_string(ERR_CANT_CREATE)],
	}
	for code: Generator.ErrorCode in cases:
		_helper.change_test_name("エラーフォーマット: " + Generator.ErrorCode.find_key(code))
		var info := Generator.GenerateResult.failure(code, JSON_PATH, cases[code][0])
		var message := Generator.format_error(info)
		_helper.assert_true(message.begins_with(JSON_PATH + ": "), "JSONパスを含む対象を表示する")
		_helper.assert_expected_error(message, cases[code][1], "コードに対応した本文と固有の引数を表示する")
	_helper.change_test_name("エラーフォーマット: OK・未知コード・整数・構文")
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


## 有効な失敗結果・期待コード・出力なしを確認する。[br]
## [param result]: 生成処理から取得した結果。[br]
## [param expected_code]: 期待するエラーの種類。[br]
## [param output_path]: 生成されていないことを確認するシーンのパス。
func _assert_failure(result: Generator.GenerateResult, expected_code: Generator.ErrorCode, output_path: String) -> void:
	_helper.assert_true(result is Generator.GenerateResult, "失敗時も有効な生成結果を返す")
	if result != null:
		_helper.assert_equal(result.get_code(), expected_code, "期待するエラーコードを返す")
	_helper.assert_false(FileAccess.file_exists(output_path), "不完全なシーンを保存しない")


## 辞書をJSONへ変換し、不正入力の生成結果を返す。[br]
## [param data]: 検証する入力データ。[br]
## [param expected_code]: 期待するエラーの種類。[br]
## [param description]: フィールドと入力値など、対象を識別できる簡潔な説明。
func _expect_invalid(
		data: Dictionary,
		expected_code: Generator.ErrorCode,
		description: String,
) -> Generator.GenerateResult:
	return _expect_raw(JSON.stringify(data), expected_code, description)


## 不正なJSON入力の結果・コード・出力なしを検証する。準備失敗時はnullを返す。[br]
## [param source]: JSON文字列。[br]
## [param expected_code]: 期待するエラーの種類。[br]
## [param description]: フィールドと入力値など、対象を識別できる簡潔な説明。
func _expect_raw(
		source: String,
		expected_code: Generator.ErrorCode,
		description: String,
) -> Generator.GenerateResult:
	_helper.change_test_name("入力検証: %s / %s" % [Generator.ErrorCode.find_key(expected_code), description])
	if not _cleanup() or not _write_json(source):
		return null
	var result := Generator.generate(JSON_PATH)
	_assert_failure(result, expected_code, OUTPUT)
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
