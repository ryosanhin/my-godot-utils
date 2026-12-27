extends SceneTree

const TestHelper := preload("res://test_helper/test_helper.gd")
const Generator := preload("res://addons/sprite_assembler/scene_generator.gd")
const WORK := "res://tests/sprite_assembler/fixtures/blue_knight"
const OUTPUT := WORK + "/blue_knight.tscn"

var _helper := TestHelper.new(true)
var _generator := Generator.new()


## 初期化後にテストを開始する。
func _initialize() -> void:
	_run.call_deferred()


## 正常系と主要な異常系を検証し、一時データを削除する。
func _run() -> void:
	if FileAccess.file_exists(WORK + "/parts.json") or FileAccess.file_exists(OUTPUT):
		_helper.assert_true(false, "テスト用ファイル名が未使用である")
		await _helper.finish(self, "SpriteAssembler")
		return
	_test_success()
	_test_invalid()
	_cleanup()
	await _helper.finish(self, "SpriteAssembler")


## 原点・自然順・ノード名・再読み込み・上書き禁止を確認する。
func _test_success() -> void:
	_helper.change_test_name("保存と再読み込み")
	var data := _valid_data()
	_write_json(JSON.stringify(data))
	_helper.assert_equal(_generator.generate(WORK + "/parts.json"), OUTPUT, "シーンを保存できる")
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
	_helper.assert_equal(_generator.generate(WORK + "/parts.json"), "", "既存シーンを拒否する")
	_helper.assert_expected_error(_generator.get_error_info().get_message(), "上書き", "上書き禁止の原因を返す")
	_helper.assert_equal(FileAccess.get_file_as_bytes(OUTPUT), before, "既存ファイルの内容を保持する")
	DirAccess.remove_absolute(OUTPUT)


## 入力異常を検出し、不完全なシーンを保存しないことを確認する。
func _test_invalid() -> void:
	_expect_raw("{", "JSON構文")
	for data in [null, [], {}, {"canvas": {}, "parts": {}}, {"canvas": {"width": 8, "height": 9}, "parts": {}}]:
		_expect_raw(JSON.stringify(data), "")
	for field in ["file", "x", "y", "width", "height"]:
		var data := _valid_data()
		data.parts["00_back_hair"].erase(field)
		_expect_raw(JSON.stringify(data), field)
	for field in ["x", "y", "width", "height"]:
		for value in [-1, 0.5, true, "2", null]:
			var data := _valid_data()
			data.parts["00_back_hair"][field] = value
			_expect_raw(JSON.stringify(data), field)
	for field in ["width", "height"]:
		for value in [0, -1, 1.2, true, "8", null, 2147483648]:
			var data := _valid_data()
			data.canvas[field] = value
			_expect_raw(JSON.stringify(data), "canvas")
	for filename in ["/tmp/a.png", "../pixel.png", "folder/pixel.png", "C:\\pixel.png", "res://pixel.png", "a.jpg", "", 3]:
		var data := _valid_data()
		data.parts["00_back_hair"].file = filename
		_expect_raw(JSON.stringify(data), "file")
	var missing := _valid_data()
	missing.parts["00_back_hair"].file = "missing.png"
	_expect_raw(JSON.stringify(missing), "存在")
	var duplicate := _valid_data()
	duplicate.parts["03_arm"] = _part()
	_expect_raw(JSON.stringify(duplicate), "重複")
	var invalid_name := _valid_data()
	invalid_name.parts["03_"] = _part()
	_expect_raw(JSON.stringify(invalid_name), "ノード名")
	var outside := _valid_data()
	outside.parts["00_back_hair"].x = 8
	_expect_raw(JSON.stringify(outside), "はみ出し")
	var mismatch := _valid_data()
	mismatch.parts["00_back_hair"].width = 1
	_expect_raw(JSON.stringify(mismatch), "一致")
	var wrong_part := _valid_data()
	wrong_part.parts["00_back_hair"] = []
	_expect_raw(JSON.stringify(wrong_part), "辞書")
	_helper.assert_equal(_generator.generate("res://parts.json"), "", "res://直下を拒否する")
	_helper.assert_equal(_generator.generate(WORK + "/missing.json"), "", "読み込めないJSONを拒否する")
	# 不正な型のpartsとcanvasも個別に確認する。
	for field in ["parts", "canvas"]:
		var data := _valid_data()
		data[field] = []
		_expect_raw(JSON.stringify(data), "辞書")


## 共通の正常データを返す。数字の桁数と接頭辞なしを含む。
func _valid_data() -> Dictionary:
	return {
		"canvas": {"width": 8, "height": 9},
		"parts": {"10_body": _part(), "left_hand": _part(), "2_arm": _part(), "00_back_hair": _part()},
	}


## floatとして解析されても受理できるパーツ情報を返す。
func _part() -> Dictionary:
	return {"file": "pixel.png", "x": 4.0, "y": 5.0, "width": 2.0, "height": 3.0}


## JSONファイルを書き込む。[br]
## [param source]: 書き込む文字列。
func _write_json(source: String) -> void:
	var file := FileAccess.open(WORK + "/parts.json", FileAccess.WRITE)
	file.store_string(source)
	file.close()


## 不正入力の失敗・原因・出力なしを検証する。[br]
## [param source]: JSON文字列。[br]
## [param expected]: エラーメッセージに期待する部分文字列。
func _expect_raw(source: String, expected: String) -> void:
	_helper.change_test_name("入力検証: " + expected)
	_write_json(source)
	_helper.assert_equal(_generator.generate(WORK + "/parts.json"), "", "不正入力を拒否する")
	_helper.assert_true(not _generator.get_error_info().get_message().is_empty(), "日本語の原因を返す")
	if not expected.is_empty():
		_helper.assert_expected_error(_generator.get_error_info().get_message(), expected, "対象と原因を特定できる")
	_helper.assert_false(FileAccess.file_exists(OUTPUT), "不完全なシーンを保存しない")


## テスト自身が作成したファイルとディレクトリを削除する。
func _cleanup() -> void:
	for filename in ["parts.json", "blue_knight.tscn", "blue_knight.tscn.uid"]:
		var path := WORK.path_join(filename)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
