# LicenseViewer

Godot本体・同梱コンポーネントのライセンスと、ゲーム固有のUTF-8 txtを表示する独立したPackedScene。Autoload、外部Theme・フォント、他のユーティリティは不要。

`hypear`、`comm-uni-cation`、`takeoff-mayano`で用いていた、タイトルからオーバーレイを生成する使い方を共通化したもの。既存ゲームの置き換えや変更は行っていない。

## 導入

`license_viewer/`全体を利用側へコピーする。例えば`res://utils/license_viewer/`へ配置できる。スクリプトのpreloadとシーン内の外部リソース参照は相対パスで、プロジェクトルートの固定パスに依存しない。SVG本体もコピーする。`.godot/`はコピーせず、導入先でインポートする。同じclass_nameを持つコピーを同一プロジェクトに複数配置しない。

構成要素:

| ファイル | 責務 |
| --- | --- |
| `license_viewer.tscn` | オーバーレイとレイアウト、標準ボタンの外観 |
| `license_viewer.gd` | txt読み込み、本文生成、入力、通常終了 |
| `godot_license_provider.gd` | SceneTreeに依存しない取得・整形 |
| `assets/close.svg`・`.import` | オリジナルの64×64白色アイコンとインポート設定 |
| `*.gd.uid` | Godotのスクリプト識別子 |

## シーン構成

CanvasLayer（layer=100）のRoot下に、画面全体を覆うInputBlockerとPanelContainerを配置する。パネル内のMarginContainer → VBoxContainerに、固定Header（TitleLabel・CloseButton）とScrollContainerを置く。スクロール領域のLicenseContainerに本文のRichTextLabelを生成する。参照対象はシーン内ユニーク名を使用する。

本文ノードはコンポーネントごとには生成せず、指定txtごとに1個、Godotの3区分で3個とする。表示時だけ生成し、キャッシュや毎フレームの更新は行わない。RichTextLabelはBBCode無効、自動翻訳無効、内部スクロール無効、全文の高さを使用する。長い単語やパスは`AUTOWRAP_WORD_SMART`で折り返す。本文は選択・コピーできる。

## インスペクター

| 設定 | 初期値・用途 |
| --- | --- |
| `_license_paths: Array[String]` | 空配列。`@export_file("*.txt")`により各要素でtxtを選択 |
| `_display_theme: Theme` | null。Root以下へ適用。未指定時はGodot標準Theme |
| `_body_font_size: int` | 16。本文サイズ（8〜64） |
| `_close_on_background_click: bool` | true。背景で左ボタンを押し、背景で解放すると終了 |
| `cancel_action: StringName` | `ui_cancel`。終了に使用するInputMapのアクション名（ビルトインを含む選択欄） |
| `_title: String` | `Licenses`。固定ヘッダーの文字列 |
| `CloseButton.icon` | 標準Buttonのプロパティ。別のTexture2Dへ変更可能 |

`license_viewer.tscn`から利用側に継承シーンを作成し、txt一覧とThemeなどを設定して保存する。その継承シーンを呼び出し元のPackedSceneプロパティへ割り当てる。アイコンは継承シーンのCloseButtonの標準`icon`を編集する。追加の専用Resourceや設定ファイルは不要。パネルのStyleBoxは継承シーンで変更できる。

アンダースコア付きの5項目はインスペクター用の設定として扱い、外部スクリプト向けの公開APIには含めない。`cancel_action`は、生成後かつSceneTreeへの追加前に外部から設定する契約を維持する。

### 既存シーンの移行

以前の名前で設定を保存した継承シーンやインスタンスでは、次の対応でプロパティ名を更新する。値はそのまま引き継ぐ。

| 旧名 | 新名 |
| --- | --- |
| `license_paths` | `_license_paths` |
| `display_theme` | `_display_theme` |
| `body_font_size` | `_body_font_size` |
| `close_on_background_click` | `_close_on_background_click` |
| `title` | `_title` |

旧名の自動移行は行わない。更新前にシーンをバックアップし、新しいスクリプトで開いて再保存する前に、対象ノードの`.tscn`内の保存キーを変更する。独自の`.tres`、アニメーションのプロパティパス、文字列による参照にも旧名を保存している場合は更新する。同名の別ノードのプロパティを一括置換しない。従来これらを直接代入していた外部コードは、継承シーンのインスペクター設定へ移す。

閉じるボタンは最小48×48で、アイコン表示はボタン内の領域に合わせて拡縮する。元画像の寸法にクリック領域を依存させない。Godot標準Buttonのホバー・押下・フォーカス表示を使用する。独自Themeへ変更する場合も、各状態を判別できるスタイルを用意する。

## ゲーム固有のtxt

UTF-8で任意の場所に保存し、`_license_paths`へ指定する。例えば`res://licenses/character.txt`、`res://licenses/audio.txt`、`res://licenses/font.txt`を順番に指定できる。ファイル内に見出しを含めてよく、ファイル名は見出しとして追加しない。原文の改行と記号を保持し、翻訳・要約・BBCode解釈は行わない。

未指定でもGodot情報だけを表示する。存在しないパス、空パス、空ファイル、読み込みエラーはパスと理由を含むエラーをログと画面の両方へ表示する。後続のファイルとGodot情報の読み込みは継続する。空ファイルも、意図しない権利表記の欠落を発見できるようエラーとして扱う。

表示順:

1. 指定txtを配列の順序で表示
2. Godot Engine本体の全文
3. Godot同梱コンポーネントの全partsのファイル・著作権者・ライセンス識別子
4. Godotのライセンス辞書にある全識別子と本文

## 公開APIと呼び出し例

- `LicenseViewer.closed`：通常終了で1回通知。その後自身を`queue_free()`する。
- `LicenseViewer.close() -> void`：ボタン、キャンセル、背景クリックで共用する通常終了。重複呼び出しは無視する。
- `LicenseViewer.get_display_text() -> String`：生成済みの本文を区切り付きで返す。SceneTreeへ追加した後に呼ぶ。
- `GodotLicenseProvider.get_sections() -> PackedStringArray`：Godotの3区分を取得する。
- `GodotLicenseProvider.format_copyrights(components: Array[Dictionary]) -> String`：Engineと同じ構造のコンポーネント情報を整形する。
- `GodotLicenseProvider.format_licenses(licenses: Dictionary) -> String`：Engineと同じ構造のライセンス辞書を整形する。

```gdscript
@export var _license_viewer_scene: PackedScene

@onready var _start_button: Button = %StartButton
@onready var _license_button: Button = %LicenseButton


## 設定済みの継承シーンを生成し、閉じるまでメニューを無効にする。
func _show_licenses() -> void:
    var viewer := _license_viewer_scene.instantiate() as LicenseViewer
    _start_button.disabled = true
    _license_button.disabled = true
    viewer.closed.connect(_on_license_viewer_closed)
    add_child(viewer)


## 通常終了時にメニューとフォーカスを復元する。
func _on_license_viewer_closed() -> void:
    _start_button.disabled = false
    _license_button.disabled = false
    _license_button.grab_focus.call_deferred()
```

ボタンの無効化とフォーカス復元は呼び出し元の責務。呼び出し元が直接ビューアを破棄した場合は`closed`を通知しない。必要なら呼び出し元が`tree_exited`を監視して独自に後処理する。

## 操作と入力

閉じるボタン、`cancel_action`（初期値`ui_cancel`）、設定が有効な場合の背景左クリックで終了する。キャンセルは押下を消費して記録し、同じデバイス・物理入力の解放を消費してから終了する。表示前から押されていた入力の解放やキーリピートでは終了しない。複数入力では最初に受け付けた押下に対応する解放を待つ。ウィンドウのフォーカス喪失時は押下記録を解除する。外部からの`close()`は解放を待たない。閉じるボタンは標準Buttonの解放時動作を使用する。

背景クリックは押下・解放の両方が背景の場合だけ終了する。背景からパネル内、パネル内から背景へのドラッグ、パネル内部のクリック、右クリックやホイール操作では終了しない。テキスト選択とスクロールは通常どおり利用できる。表示時は閉じるボタンへフォーカスを移す。

- `ui_up` / `ui_down`：本文を3行相当スクロール。コントローラーの同名アクションでも操作可能。
- `ui_page_up` / `ui_page_down`：表示領域の約90%を移動。
- `ui_home` / `ui_end`：先頭 / 末尾へ移動。
- `ui_focus_next` / `ui_focus_prev`：閉じるボタンと縦スクロールバーの間を循環。
- `ui_accept`：閉じるボタンにフォーカスがあるときに決定。

キャンセルは継承シーンのルートを選択し、インスペクターの`cancel_action`から選択する。`PROPERTY_HINT_INPUT_NAME`と`show_builtin`を使用し、ビルトインと利用側の独自アクションを選べる。

例えば利用側のプロジェクト設定のInput Mapで`game_cancel`を作成し、XキーとコントローラーのBボタンを登録する。インスペクターで`cancel_action`を`game_cancel`に設定すれば両方で終了できる。`ui_cancel`は暗黙に併用しない（同じ物理入力を両アクションへ登録した場合はその入力で終了する）。アクションは1つだけ指定する。閉じるボタンのツールチップは`Close`とし、固定のキー名を表示しない。

InputMapの登録・変更・コントローラーへの割り当ては利用側の責務。本ユーティリティは既存設定を参照するだけで、アクションやイベントを追加・変更・削除しない。その他のナビゲーションはGodot既定のUIアクションを使う。

`cancel_action`は表示前に設定する。インスペクターで設定するか、生成したインスタンスをSceneTreeへ追加する前に代入する。表示中のプロパティ変更は対応対象外とし、setterや実行時変更用のメソッドは設けない。空・未登録のアクションは`_ready()`で1回検証・警告し、キャンセル操作だけを無効にする。実行中に登録アクションが削除された場合は次の入力で1回警告して押下記録を解除し、キャンセルを無効にする。再登録後はビューアを生成し直す。イベントごとのエラー出力や`ui_cancel`へのフォールバックは行わない。閉じるボタン、設定が有効な背景クリック、外部からの`close()`は引き続き利用できる。

CanvasLayerは常時処理モードのため、呼び出し元が一時停止している場合にも操作できる。SceneTreeのポーズ状態は変更しない。

背景Controlとパネルがマウス入力を遮断し、終了に用いたイベントを処理済みにする。未処理入力もビューアで消費する。ただし、背面の独自`_input()`、ショートカット処理や`Input.is_action_pressed()`によるポーリングを無効化する機能ではない。ゲーム側で操作を止める。layer=100より上に配置した別のUIや、複数ビューアの同時表示は利用側で管理する。

## Godot情報の取得

[Engine API](https://docs.godotengine.org/en/stable/classes/class_engine.html)を使用する。

| API | 用途 |
| --- | --- |
| `Engine.get_license_text()` | Godot本体のライセンス全文 |
| `Engine.get_copyright_info()` | 各コンポーネントのnameと、parts内のfiles・copyright・license |
| `Engine.get_license_info()` | ライセンス識別子と本文の辞書 |

partsはすべて順番に処理し、それぞれの対応関係を維持する。複合的な識別子も分解しない。辞書の全本文を別一覧へ出力し、コンポーネントごとの本文の重複を避ける。COPYRIGHT.txtの同梱やバージョン別情報のハードコードは行わない。APIが空を返した場合はログと画面へ取得失敗を表示する。APIの構造は上記公式APIの契約に従う。

[エンジン実装](https://github.com/godotengine/godot/blob/4.8-stable/core/config/engine.cpp#L209-L254)ではこれらのAPIはエディター・デバッグ専用の条件分岐に囲まれていない。標準エクスポートで取得する設計だが、独自テンプレートを含め、実際に配布するバイナリでも確認する。カスタムビルドで情報が取得できない場合は、ビルド設定を確認し、利用側で完全な表記を補う必要がある。

## Windows・Webエクスポート

ゲーム固有のtxtは非リソースファイルの出力設定が必要。各エクスポートプリセットの「リソース以外のファイル/フォルダーをエクスポートするフィルター」にパターンを追加する。

```ini
include_filter="licenses/*.txt"
```

既存の`include_filter`は上書きせず、必要なパターンをカンマ区切りで追加する。配置先に合わせてパターンを変更する。String配列でパスを指定するだけではtxtの同梱は保証されない。SVGやシーン・スクリプトはリソースとして含める。リソースを選択して出力する場合は、設定済みの継承シーンを依存関係に含める。

WindowsとWebそれぞれの**リリースエクスポート**でtxt、本体ライセンス、コンポーネント情報、ライセンス本文の末尾まで実際に表示されることを確認する。

## 検証と制約

```sh
godot --headless --path . --editor --import --quit
godot --headless --path . --script tests/license_viewer/license_viewer_test.gd
```

自動テストでは実API全文の保持、複数parts、ファイル順と記号、異常系の継続とログ、フォーカス、マウス・キー入力、重複終了と破棄、異なるビューポートサイズでの折り返しと末尾スクロールを確認する。異常系は別プロセスで期待する3件のエラーログを検査する。キャンセルの同一・別フレームの押下と解放、別キー・デバイスの解放、リピート、フォーカス喪失、背景ドラッグの4パターン、独自アクションの物理キーとコントローラーボタン、InputMapを変更しないことも確認する。不正アクションは別プロセスで空・未登録・削除後の計3件だけの警告と、他の終了操作が使えることを検証する。

ヘッドレス環境で動作を確認した。GUIの見た目、物理コントローラー、Windows・Webリリースでの確認は未実施。外部フォントは必須ではないが、標準フォントで表示できない文字には利用側でフォールバックを用意する。極端に小さい画面や、利用側のThemeで最小サイズが大きくなった場合はレイアウト調整が必要。大量の独自txtを指定した場合は生成時間とノード数が増える。

自動取得するのはGodotが公開する情報であり、ゲーム固有の素材や追加ライブラリを自動収集するものではない。利用者自身が使用素材・追加ライブラリのライセンス条件を確認する必要がある。あらゆるライセンス条件への適合を保証するものではない。[Godotのライセンス表記の案内](https://docs.godotengine.org/en/stable/about/complying_with_licenses.html)も参照する。

## License

本ユーティリティとオリジナルSVGもリポジトリの[MIT License](../LICENSE)に従う。利用側でこのユーティリティ自体のライセンス表示も管理する。コピー先にこの相対リンクのLICENSEがない場合も、元のリポジトリのLICENSEを確認し、必要な表記を保持する。
