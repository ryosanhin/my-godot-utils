class_name LicenseViewer
extends CanvasLayer
## txtの権利表記とGodotのライセンスを表示する、使い切りのオーバーレイ。

signal closed

const LicenseProvider := preload("godot_license_provider.gd")

## UTF-8のtxt。配列順で表示し、本文を翻訳しない。
@export_file("*.txt") var license_paths: Array[String] = []
## 未設定ならGodot標準Themeを使用する。
@export var display_theme: Theme
@export_range(8, 64, 1) var body_font_size: int = 16
@export var close_on_background_click: bool = true
@export var title: String = "Licenses"

var _closing := false
var _sections := PackedStringArray()

@onready var _root: Control = %Root
@onready var _title_label: Label = %TitleLabel
@onready var _close_button: Button = %CloseButton
@onready var _scroll: ScrollContainer = %ScrollContainer
@onready var _container: VBoxContainer = %LicenseContainer
@onready var _input_blocker: Control = %InputBlocker


## 表示内容を一度だけ生成し、フォーカスをビューア内へ移す。
func _ready() -> void:
	_root.theme = display_theme
	_title_label.text = title
	_scroll.get_v_scroll_bar().focus_mode = Control.FOCUS_ALL
	_close_button.pressed.connect(close)
	_input_blocker.gui_input.connect(_on_background_input)
	for path in license_paths:
		_sections.append(_read_license(path))
	_sections.append_array(LicenseProvider.get_sections())
	for section in _sections:
		_add_section(section)
	_close_button.grab_focus()


## 表示している各本文を区切り付きのプレーンテキストとして返す。
func get_display_text() -> String:
	return "\n\n".join(_sections)


## 通常終了を一度だけ通知して自身を破棄する。外部からの破棄では通知しない。
func close() -> void:
	if _closing or is_queued_for_deletion():
		return
	_closing = true
	closed.emit()
	queue_free()


## キャンセルと本文スクロールを処理し、フォーカスをビューア内に保つ。[br]
## [param event]: ビューポートの入力イベント。
func _input(event: InputEvent) -> void:
	if event.is_action("ui_cancel"):
		get_viewport().set_input_as_handled()
		if event.is_action_pressed("ui_cancel"):
			close()
		return
	if event.is_action("ui_focus_next") or event.is_action("ui_focus_prev"):
		get_viewport().set_input_as_handled()
		if event.is_pressed():
			if _close_button.has_focus():
				_scroll.get_v_scroll_bar().grab_focus()
			else:
				_close_button.grab_focus()
		return
	if event.is_action("ui_left") or event.is_action("ui_right"):
		get_viewport().set_input_as_handled()
		return
	var movement := 0
	if event.is_action_pressed("ui_down", true):
		movement = body_font_size * 3
	elif event.is_action_pressed("ui_up", true):
		movement = -body_font_size * 3
	elif event.is_action_pressed("ui_page_down", true):
		movement = int(_scroll.size.y * 0.9)
	elif event.is_action_pressed("ui_page_up", true):
		movement = -int(_scroll.size.y * 0.9)
	elif event.is_action_pressed("ui_home", true):
		movement = -int(_scroll.get_v_scroll_bar().max_value)
	elif event.is_action_pressed("ui_end", true):
		movement = int(_scroll.get_v_scroll_bar().max_value)
	if movement != 0:
		_scroll.scroll_vertical += movement
		get_viewport().set_input_as_handled()


## GUIで処理されなかった入力が背面の_unhandled_inputへ届くのを防ぐ。[br]
## [param _event]: GUI処理後の入力イベント。
func _unhandled_input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()


## 背景の左クリック完了だけを終了操作として扱う。[br]
## [param event]: 背景のControlが受け取ったイベント。
func _on_background_input(event: InputEvent) -> void:
	_input_blocker.accept_event()
	if (
			close_on_background_click
			and event is InputEventMouseButton
			and event.button_index == MOUSE_BUTTON_LEFT
			and not event.pressed
	):
		close()


## 1件の失敗で他の本文の読み込みを止めず、失敗箇所を明示する。[br]
## [param path]: 読み込むUTF-8ファイルのパス。
func _read_license(path: String) -> String:
	if path.is_empty():
		return _file_error(path, "empty path")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _file_error(path, error_string(FileAccess.get_open_error()))
	var text := file.get_as_text()
	var read_error := file.get_error()
	if read_error != OK and read_error != ERR_FILE_EOF:
		return _file_error(path, error_string(read_error))
	if text.is_empty():
		return _file_error(path, "empty file")
	return text


## ファイルエラーをログと画面の双方へ伝える。[br]
## [param path]: 問題のあるパス。[br]
## [param reason]: 失敗理由。
func _file_error(path: String, reason: String) -> String:
	var message := "License file could not be read: '%s' (%s)" % [path, reason]
	push_error(message)
	return message


## 本文単位のRichTextLabelを生成し、改行・記号と長いパスを保持して折り返す。[br]
## [param text]: BBCodeや翻訳として解釈しない原文。
func _add_section(text: String) -> void:
	var label := RichTextLabel.new()
	label.bbcode_enabled = false
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.fit_content = true
	label.scroll_active = false
	label.selection_enabled = true
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("normal_font_size", body_font_size)
	label.text = text
	_container.add_child(label)
