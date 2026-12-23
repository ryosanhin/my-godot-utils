class_name SettingsStore
extends ConfigFile
## ConfigFileに失敗時のデータ維持とuser://保存先の制限を加える。


## 読み込みに成功した場合だけ現在のデータを置き換える。[br]
## [param path]: 読み込むuser://内のファイル。
func load_from(path: String) -> Error:
	if not _is_user_path(path):
		return ERR_INVALID_PARAMETER
	var incoming := ConfigFile.new()
	var error := incoming.load(path)
	if error != OK:
		return error
	clear()
	for section: String in incoming.get_sections():
		for key: String in incoming.get_section_keys(section):
			set_value(section, key, incoming.get_value(section, key))
	return OK


## 現在のデータを保存し、成否を返す。親ディレクトリは作成しない。[br]
## [param path]: 保存するuser://内のファイル。
func save_to(path: String) -> Error:
	if not _is_user_path(path):
		return ERR_INVALID_PARAMETER
	return save(path)


## user://外へ遡るパスやディレクトリ自体を拒否する。[br]
## [param path]: 検証するパス。
func _is_user_path(path: String) -> bool:
	if (
			not path.begins_with("user://")
			or ".." in path.replace("\\", "/").trim_prefix("user://").split("/")
	):
		return false
	var normalized := path.replace("\\", "/").simplify_path()
	return (
			normalized.begins_with("user://")
			and normalized != "user://"
			and not normalized.trim_prefix("user://").begins_with("../")
	)
