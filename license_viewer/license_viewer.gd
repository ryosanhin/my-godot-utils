class_name LicenseViewer
extends CanvasLayer
## txtの権利表記とGodotのライセンスを表示する、使い切りのオーバーレイ。

signal closed

const LicenseProvider := preload("godot_license_provider.gd")

## インスペクターで指定するUTF-8のtxt。配列順で表示し、本文を翻訳しない。
@export_file("*.txt") var _license_paths: Array[String] = []
## インスペクターで指定する表示Theme。未設定ならGodot標準Themeを使用する。
@export var _display_theme: Theme
@export_range(8, 64, 1) var _body_font_size: int = 16
@export var _close_on_background_click: bool = true
## ビューアの終了に使用するInputMapのアクション名。SceneTreeへの追加前に設定する。
@export_custom(PROPERTY_HINT_INPUT_NAME, "show_builtin")
var cancel_action: StringName = &"ui_cancel"
@export var _title: String = "Licenses"

var _closing := false
var _sections := PackedStringArray()
var _cancel_press: InputEvent
var _background_pressed := false
var _cancel_action_valid := false

@onready var _root: Control = %Root
@onready var _title_label: Label = %TitleLabel
@onready var _close_button: Button = %CloseButton
@onready var _scroll: ScrollContainer = %ScrollContainer
@onready var _container: VBoxContainer = %LicenseContainer
@onready var _input_blocker: Control = %InputBlocker
@onready var _panel: Control = %PanelContainer


## 表示内容を一度だけ生成し、フォーカスをビューア内へ移す。
func _ready() -> void:
	_validate_cancel_action()
	_root.theme = _display_theme
	_title_label.text = _title
	_scroll.get_v_scroll_bar().focus_mode = Control.FOCUS_ALL
	_close_button.pressed.connect(close)
	_input_blocker.gui_input.connect(_on_background_input)
	get_window().focus_exited.connect(_reset_close_input)
	for path in _license_paths:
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


## 終了操作、フォーカス移動、スクロールの順に入力を振り分ける。[br]
## [param event]: ビューポートの入力イベント。
func _input(event: InputEvent) -> void:
	if _handle_cancel_input(event):
		return
	if _handle_focus_input(event):
		return
	_handle_scroll_input(event)


## キャンセルの押下を記録し、同じ入力の解放を消費してから終了する。[br]
## [param event]: ビューポートの入力イベント。
func _handle_cancel_input(event: InputEvent) -> bool:
	if _cancel_action_valid and not InputMap.has_action(cancel_action):
		_validate_cancel_action()
	if not _cancel_action_valid:
		return false
	# 修飾キーを先に離しても、受け付けたキーの解放を見失わない。
	if _cancel_press != null and _is_same_cancel_input(event) and event.is_released():
		get_viewport().set_input_as_handled()
		_cancel_press = null
		close()
		return true
	if not event.is_action(cancel_action):
		return false
	get_viewport().set_input_as_handled()
	if (
			event.is_action_pressed(cancel_action)
			and not event.is_echo()
			and _cancel_press == null
	):
		_cancel_press = event.duplicate() as InputEvent
	return true


## 初期化時またはアクション削除の検出時に検証し、無効ならキャンセル操作を停止する。
func _validate_cancel_action() -> void:
	_cancel_press = null
	_cancel_action_valid = (
			not cancel_action.is_empty()
			and InputMap.has_action(cancel_action)
	)
	if not _cancel_action_valid:
		push_warning("LicenseViewer cancel action is unavailable: '%s'" % cancel_action)


## デバイスと物理入力を比較し、別の入力の解放による終了を防ぐ。[br]
## [param event]: 記録済みの押下と比較する入力イベント。
func _is_same_cancel_input(event: InputEvent) -> bool:
	if event.get_class() != _cancel_press.get_class() or event.device != _cancel_press.device:
		return false
	if event is InputEventKey:
		var key := _cancel_press as InputEventKey
		if key.physical_keycode != KEY_NONE:
			return (
					event.physical_keycode == key.physical_keycode
					and event.location == key.location
			)
		return event.keycode == key.keycode and event.location == key.location
	return _cancel_press.is_match(event, false)


## フォーカス喪失時に、解放を待っている終了操作を解除する。
func _reset_close_input() -> void:
	_cancel_press = null
	_background_pressed = false


## フォーカス循環と左右入力の遮断を処理する。[br]
## [param event]: ビューポートの入力イベント。
func _handle_focus_input(event: InputEvent) -> bool:
	if event.is_action("ui_focus_next") or event.is_action("ui_focus_prev"):
		get_viewport().set_input_as_handled()
		if event.is_pressed():
			if _close_button.has_focus():
				_scroll.get_v_scroll_bar().grab_focus()
			else:
				_close_button.grab_focus()
		return true
	
	# 左右の方向入力による標準機能としてのフォーカス移動を防ぐ。
	if event.is_action("ui_left") or event.is_action("ui_right"):
		get_viewport().set_input_as_handled()
		return true
	return false


## 本文のナビゲーションを押下時に処理する。[br]
## [param event]: ビューポートの入力イベント。
func _handle_scroll_input(event: InputEvent) -> void:
	var movement := 0
	if event.is_action_pressed("ui_down", true):
		movement = _body_font_size * 3
	elif event.is_action_pressed("ui_up", true):
		movement = -_body_font_size * 3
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


## 背景で押し、パネル外で解放した左クリックだけで終了する。[br]
## [param event]: 背景のControlが受け取ったイベント。
func _on_background_input(event: InputEvent) -> void:
	_input_blocker.accept_event()
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event.pressed:
		_background_pressed = _close_on_background_click
		return
	var panel_position: Vector2 = _panel.get_global_transform().affine_inverse() * (
		_input_blocker.get_global_transform() * event.position
	)
	var should_close := (
		_background_pressed and _close_on_background_click
		and not Rect2(Vector2.ZERO, _panel.size).has_point(panel_position)
	)
	_background_pressed = false
	if should_close:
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
	label.add_theme_font_size_override("normal_font_size", _body_font_size)
	label.text = text
	_container.add_child(label)
