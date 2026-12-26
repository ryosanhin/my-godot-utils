@tool
extends EditorPlugin
## ファイルシステムドックへスプライト組み立てメニューを登録する。

const ContextMenu := preload("context_menu.gd")

var _context_menu: EditorContextMenuPlugin


## プラグイン有効化時にメニューを登録する。
func _enter_tree() -> void:
	if _context_menu != null:
		return
	_context_menu = ContextMenu.new()
	add_context_menu_plugin(EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM, _context_menu)


## 無効化時に登録と参照を解除する。
func _exit_tree() -> void:
	if _context_menu == null:
		return
	remove_context_menu_plugin(_context_menu)
	_context_menu = null
