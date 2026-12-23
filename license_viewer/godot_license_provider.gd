class_name GodotLicenseProvider
extends RefCounted
## 実行中のGodotから権利表記を取得し、原文を保持したプレーンテキストへ整形する。


## 本体、コンポーネントの権利表記、ライセンス本文の順に返す。
static func get_sections() -> PackedStringArray:
	var engine_text := Engine.get_license_text()
	var copyrights := Engine.get_copyright_info()
	var licenses := Engine.get_license_info()
	
	var sections := PackedStringArray()

	if engine_text.is_empty():
		sections.append(_report_missing("Engine.get_license_text()"))
	else:
		sections.append("【Godot Engine】\n\n" + engine_text)

	if copyrights.is_empty():
		sections.append(_report_missing("Engine.get_copyright_info()"))
	else:
		sections.append("【Godot component copyrights】\n\n" + format_copyrights(copyrights))
	
	if licenses.is_empty():
		sections.append(_report_missing("Engine.get_license_info()"))
	else:
		sections.append("【Godot third-party licenses】\n\n" + format_licenses(licenses))
	
	return sections


## partsごとにファイル、著作権者、ライセンス識別子の対応を保持して整形する。[br]
## [param components]: Engine.get_copyright_info()と同じ構造の配列。
static func format_copyrights(components: Array[Dictionary]) -> String:
	var blocks := PackedStringArray()
	for component in components:
		var lines := PackedStringArray([str(component["name"])])
		for part: Dictionary in component["parts"]:
			lines.append("\nFiles:")
			for file: String in part["files"]:
				lines.append(file)
			lines.append("Copyright:")
			for owner: String in part["copyright"]:
				lines.append(owner)
			lines.append("License: " + str(part["license"]))
		blocks.append("\n".join(lines))
	return "\n\n".join(blocks)


## 辞書の全ライセンスを識別子と原文の組で整形する。[br]
## [param licenses]: Engine.get_license_info()と同じ構造の辞書。
static func format_licenses(licenses: Dictionary) -> String:
	var blocks := PackedStringArray()
	for identifier: String in licenses:
		blocks.append(identifier + "\n\n" + str(licenses[identifier]))
	return "\n\n".join(blocks)


## 取得失敗をログと表示用テキストの双方へ伝える。[br]
## [param source]: 情報が得られなかったAPIの名前。
static func _report_missing(source: String) -> String:
	var message := "License information unavailable: " + source
	push_error(message)
	return message
