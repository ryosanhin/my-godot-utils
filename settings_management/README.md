# 音声設定と設定UI

音量はメモリ上で保持して即時反映し、ファイルへの保存はゲーム側が明示的に行います。
**`persistence_enabled` の初期値は `false`。無効時はファイルの読み込み・存在確認・作成・変更・削除を一切行いません。** Webとスタンドアロンの自動判定はありません。

## 構成と導入

| クラス | 責務 |
| --- | --- |
| SettingsStore（ConfigFile継承） | 読み込み成功時だけデータを置き換える。user://保存先を検証する。値の取得・設定はConfigFileのAPIをそのまま使用する |
| AudioSettings（Node） | 初期値と現在値を分けて保持。音量の検証、AudioServerへの適用、任意の読み込みと明示保存 |
| AudioSettingsPanel（VBoxContainer） | 渡された設定の表示と操作。ファイルアクセスとAudioServer操作は行わない |
| VolumeSliderRow（HBoxContainer） | 0～100のスライダーと百分率表示。表示更新と操作通知を分ける |

1. `examples/` を除く `settings_management/` をプロジェクトへコピーします。実行部分はこのディレクトリだけで使用できます。UIが不要なら `ui/` も不要です。サンプルもコピーする場合は後述の依存ディレクトリも必要です。
2. `audio_settings.tscn` を、ゲーム全体で常駐するシーンの下へ原則1つ配置します。Autoload登録やシングルトン化は必須ではありません。
3. 必要に応じて継承シーンを作り、保存先、Audio Bus名、初期音量をインスペクターから設定して保存します。
4. ゲーム側からパネルへ `bind_settings(settings)` で参照を渡します。パネルより設定ノードを長く保持してください。画面を閉じるときも設定ノードは残します。
5. 実行中の音量は公開メソッドで変更し、永続化の有効・無効は `persistence_enabled` で制御します。保存する時点はゲーム側が選び、明示的に `save()` を呼びます。
6. ライセンス表示としてリポジトリの [LICENSE](../LICENSE) もコピーしてください（MIT）。

```text
GameRoot（常駐）
├── AudioSettings
├── CurrentGameScene（切り替え対象）
└── HUD
    └── SettingsScreen（背景・閉じるボタンなどはゲーム側）
        └── AudioSettingsPanel
```

既存のAudioController、DI、SceneController、特定の画像・フォントへの依存はありません。
標準の設定値を使う場合は `AudioSettings.new()` による直接生成も可能です。スクリプトだけの場合は `settings_store.gd` も必要です。プロジェクト固有の初期設定には、インスペクターで設定済みのシーンを使用してください。
初期設定はシーンに保存し、`_ready()` で初期値・保存値を適用します。現在の音量の変更はready後に公開メソッドで行ってください。
ディレクトリを別の場所へ移す場合はGodotエディターから移動してシーンのリソース参照を更新してください。

### インスペクター設定と公開API

アンダースコア付きの7項目はプロジェクト固有の初期設定です。インスペクターから設定でき、外部スクリプト向けの公開APIには含めません。

| インスペクター用のプロパティ | 標準値・用途 |
| --- | --- |
| `_settings_path` | `user://settings.cfg`。設定ファイルの保存先 |
| `_master_bus` | `Master`。マスター音量の適用先 |
| `_music_bus` | `Music`。BGM音量の適用先 |
| `_sfx_bus` | `SFX`。効果音量の適用先 |
| `_default_master_volume` | 1.0。マスターの初期音量 |
| `_default_music_volume` | 1.0。BGMの初期音量 |
| `_default_sfx_volume` | 1.0。効果音の初期音量 |

各初期音量のインスペクター範囲は0～1、刻みは0.01です。`persistence_enabled` は初期値falseの公開プロパティとして、実行環境やゲーム側の方針に応じて変更できます。変更だけでは読み込み・保存は行いません。現在の音量には、後述のgetter・setterと `reset_to_defaults()` を使用します。

## Audio Bus

標準名は `Master / Music / SFX` です。
[既存のバス例](../audio_management/examples/example_audio_bus_layout.tres) を利用するか、ゲーム側のレイアウトにMusicとSFXを作り、それぞれMasterへ出力します。
プロジェクト設定の `audio/buses/default_bus_layout` で利用するレイアウトを指定してください。
音声プレイヤーの出力先もMusicまたはSFXに設定します。

- AudioSettingsのバス名は、インスペクターの `_master_bus / _music_bus / _sfx_bus` で設定します。別々のバス名を指定してください。同じ名前に複数項目を割り当てる構成は対象外です。
- バスは自動生成しません。存在しないバスは無視し、Masterへの代替適用は行いません。他の正常なバスは引き続き操作できます。
- 線形音量0は無音、1は設定による減衰なしです。0から正の値へ復帰できます。
- 既存のmute・solo・エフェクト設定は変更しません。別の仕組みでmuteされている場合はそちらで解除してください。
- マスター音量とカテゴリ音量をプログラム内で乗算せず、バスの出力経路で調整します。
- 同じバスを制御するAudioSettingsは一つにしてください。実行中のバス構成変更は自動追跡しません。構成を変更した場合はsetterで現在値を再適用するか、明示的に読み直してください。

`AudioController` は再生・停止、`AudioCue.volume` は素材ごとの音量、`AudioSettings` はユーザーのカテゴリ音量を担当します。
併用時はAudioControllerの `music_bus = &"Music"`、`sfx_bus = &"SFX"` を指定します。既存クラスの変更は不要です。

## 常駐ノードの利用と初期音量

例えば常駐シーン直下にAudioSettingsを配置し、インスペクターでBGMと効果音の初期音量を0.8に設定します。ゲーム側のスクリプトは配置済みのノードを参照し、現在の音量を公開メソッドで操作します。

```gdscript
@onready var _settings: AudioSettings = $AudioSettings


func _ready() -> void:
	_settings.set_music_volume(0.5)
	print(_settings.get_music_volume())
```

各初期値の標準は1.0です。実行中の変更は初期値を書き換えません。
APIからの有限値は0～1へ制限し、NaN・無限大は変更を無視します。
保存値の文字列・boolなどの型不正、非有限値、欠落は項目ごとに初期値を使います。数値型のintも受け入れます。
初期値自体が非有限なら1.0を使用します。

## 公開APIとシグナル

| AudioSettings API | 動作 |
| --- | --- |
| get_master_volume() / get_music_volume() / get_sfx_volume() | 現在の線形音量floatを返す |
| set_master_volume(value) / set_music_volume(value) / set_sfx_volume(value) | 即時反映。ファイルには書き込まない |
| reset_to_defaults() | 初期値へ即時反映。保存しない |
| load_settings() -> Error | 初期値・保存値を再適用する。無効時は初期値だけ。ファイル欠落はOK。読み込み失敗時は初期値で動作し、エラーを返す |
| save() -> Error | 明示保存。無効時は何もせずOK。有効時は成功でOK、それ以外はエラーを返す |
| changed | 値が変わったとき一度通知する。読み直し・リセットは三項目を更新後にまとめて通知する。同値や不正値は通知しない |
| persistence_failed(error: Error) | 読み込み・保存失敗時に通知する。ファイル欠落は失敗としない |

初回ready時の `persistence_failed` を購読する場合は、ツリーへ追加する前、または親の `_enter_tree()` で接続してください。

`AudioSettingsPanel.bind_settings(settings)` はツリーへの追加前後のどちらでも呼べます。差し替え時は古い接続を解除します。`null` で解除し、操作を無効化できます。
`get_initial_focus_control()` でマスターのスライダーを取得し、ゲーム側から `grab_focus()` を呼べます。パネル自身はフォーカスを奪いません。
`preview_enabled` はready前に指定します（標準false）。有効時の試聴ボタンで `sfx_preview_requested` を通知し、ゲーム側が再生を接続します。

`VolumeSliderRow` の表示名は、インスペクターの `_title` で指定します。`display_volume(value)` は通知なしの表示更新、`get_displayed_volume()` は表示値、`get_slider()` はフォーカス等のための操作対象です。
`volume_changed(value: float)` はユーザー変更を線形音量で通知します。スライダーは0～100、刻み1。モデルの小数値は表示だけ1%刻みへ丸め、正の音量は最低1%と表示します。内部音量が0の場合だけ0%と表示し、操作前の値を書き戻しません。
百分率ラベルはThemeのフォントから必要幅を確保するため、桁数でスライダー幅が変わりません。
外部コードで表示だけ更新する場合は `display_volume()` を使用してください。

`_title` はインスペクター用の設定であり、外部スクリプト向けの公開APIには含めません。`AudioSettings` の公開exportプロパティは `persistence_enabled` のみです。`AudioSettingsPanel.preview_enabled` は、ready前に外部スクリプトから設定する既存の契約を維持します。

`SettingsStore.load_from(path) / save_to(path)` はErrorを返します。セクション・キーの取得・設定はConfigFileの `get_value / set_value` を使います。
`load_from` は失敗時に以前のデータを維持します。`save_to` は現在のConfigFile全体を保存します。未知のキーのマージは利用側の責務で、AudioSettingsでは保存直前に既存ファイルを読み直して維持します。
保存先検証が必要なファイルI/Oには継承元の `load / save` ではなく `load_from / save_to` を使用してください。

## 永続化と保存タイミング

スタンドアロンで初回から保存値を読み込む例です。親のインスペクターで配置済みのAudioSettingsを `_settings` に割り当て、子のreadyより前に永続化を有効にします。保存先はAudioSettingsのインスペクターで指定してください。Webでも同じ指定が可能です。

```gdscript
@export var _settings: AudioSettings


func _enter_tree() -> void:
	_settings.persistence_enabled = true
```

標準保存先は `user://settings.cfg`。インスペクターの `_settings_path` でuser://内の任意のファイルへ変更可能です。親ディレクトリは利用側で作成してください。
`res://`、絶対パス、相対パス、`..` を含むパスは拒否します。

```ini
[audio]
master_volume=1.0
music_volume=0.8
sfx_volume=0.8
```

この数値は保存例です。初期値は三項目とも1.0です。他セクション・未知のキーは保存時に維持します。
読み書きに失敗しても音量変更は継続できます。壊れた既存ファイルは初期化時も明示保存時も上書きしません。
修復する場合はゲーム側でエラーを確認し、別名へ退避するなどの方針を決めてください。
保存はConfigFileの同期書き込みであり、原子的な置換・バックアップ・複数プロセスの競合制御は行いません。

### パネルとの接続と画面を閉じる処理

```gdscript
@export var settings: AudioSettings
@export var panel: AudioSettingsPanel
@export var settings_screen: Control

func _ready() -> void:
	panel.bind_settings(settings)
	panel.sfx_preview_requested.connect(_preview_sfx)  # 試聴を使う場合だけ

func open_settings() -> void:
	settings_screen.show()
	panel.get_initial_focus_control().grab_focus()

func close_settings() -> void:
	var error := settings.save()
	if error != OK:
		push_warning("設定を保存できませんでした: %s" % error_string(error))
	settings_screen.hide()
```

`_preview_sfx` はゲーム側でAudioController等の再生処理へ接続します。
画面背景・タイトル・閉じるボタン・画面遷移・ゲームの一時停止はゲーム側の責務です。

- 変更とリセットは即時反映です。適用ボタン・キャンセルによる復元はありません。
- 設定画面を閉じる処理でゲーム側から `save()` を呼びます。マウス、キーボード、ゲームパッドで同じ閉じる処理を使ってください。
- 非表示、ツリーからの取り外し、破棄は保存を呼びません。タイマーによる保存・終了時の自動保存もありません。
- **設定画面を閉じずに終了すると未保存の変更が失われる可能性があります。**
- 無効時に同じ閉じる処理を使用してもファイルには触れません。画面の再表示では同じ設定ノードを再利用し、`load_settings()` を呼ぶ必要はありません。
- 実行中に `persistence_enabled` を変更しても自動的な読み込み・保存は行いません。保存値を読み直す場合だけ `load_settings()` を呼びます。無効時にこれを呼ぶと初期値へ戻ります。

設定画面を使わない場合も保存時点をゲーム側で選べます。

```gdscript
settings.set_sfx_volume(0.5)  # 即時反映、メモリ上だけ
var error := settings.save()  # この時点でのみ永続化（有効時）
```

## サンプル

`examples/audio_settings_example.tscn` を開いてF6で実行します。プロジェクトのメインシーンや既定バスは変更しません。
サンプルだけは `audio_management/` と `async_resource_load_request/` も必要です。
既存のバス例をサンプル実行中だけ適用し、終了時に元のバス構成へ戻します。
外部音声素材の代わりに短い正弦波を生成し、AudioControllerから再生します。

1. Play generated BGMとPreview SFXで音量を確認します。初回再生はユーザー操作後です。
2. 音量を変え、閉じて再表示し、値が維持されることを確認します。
3. Persistenceをオンにすると保存値を読み直します（未作成なら初期値）。オフにするとファイルに触れず初期値を読み直します。この再読み込みはサンプル側の明示処理です。
4. オンの状態で調整し、Close settingsで保存します。保存先は既存のゲーム設定と分けた `user://audio_settings_example.cfg` です。
5. 再起動後にオンにすると最後の保存値を復元します。起動直後からの復元を確認する場合はサンプルルートのインスペクターで `_persistence_enabled` をtrueにしてF6で再起動します。
6. 画面を開いている間は保存ファイルの更新時刻・内容が変化せず、閉じる操作でのみ更新されることを確認します。

### 既存シーンの移行

| 対象 | 旧名 | 新名 |
| --- | --- | --- |
| AudioSettingsの保存先 | `settings_path` | `_settings_path` |
| AudioSettingsのマスターバス | `master_bus` | `_master_bus` |
| AudioSettingsのBGMバス | `music_bus` | `_music_bus` |
| AudioSettingsの効果音バス | `sfx_bus` | `_sfx_bus` |
| AudioSettingsのマスター初期音量 | `default_master_volume` | `_default_master_volume` |
| AudioSettingsのBGM初期音量 | `default_music_volume` | `_default_music_volume` |
| AudioSettingsの効果音初期音量 | `default_sfx_volume` | `_default_sfx_volume` |
| VolumeSliderRowのインスペクター設定 | `title` | `_title` |
| サンプルルートの起動時設定 | `persistence_enabled` | `_persistence_enabled` |

既存の継承シーンやインスタンスに旧名で値を保存している場合、自動移行は行いません。シーンをバックアップし、新しいスクリプトで開いて再保存する前に、対象ノードの`.tscn`内の保存キーを変更して値を維持してください。独自の`.tres`、アニメーションのプロパティパス、文字列参照に保存された旧名も対象です。同名の別ノードのプロパティを一括置換しないでください。特にAudioControllerの `music_bus / sfx_bus` は改名していません。

外部スクリプトでAudioSettingsの保存先・バス名・初期音量を直接設定していた場合は、同じ値を常駐シーンや継承シーンのインスペクターへ移してください。動的に生成する場合も、設定済みのPackedSceneをインスタンス化して使用します。VolumeSliderRowの行名を直接代入していた場合も、インスペクター設定へ移してください。旧名の互換プロパティは設けません。

サンプルルートの `_persistence_enabled` はインスペクター専用です。`AudioSettings.persistence_enabled` は引き続き公開プロパティであり、実行中の切り替えも維持します。切り替えだけでは自動的な読み込み・保存は行いません。既存設定ファイルの `[audio]` セクションや `master_volume / music_volume / sfx_volume` のキー名と形式は変更しません。

## テストと実機確認

```sh
godot --headless --path . --editor --import --quit
godot --headless --path . --script tests/settings_management/settings_store_test.gd
godot --headless --path . --script tests/settings_management/audio_settings_test.gd
godot --headless --path . --script tests/settings_management/audio_settings_panel_test.gd
```

既存TestHelperを使用します。専用一時ディレクトリのファイルだけを作成・削除し、バスを変更するテストは元のレイアウトを復元します。
破損ファイルの検証では意図したConfigFileのparse errorがログに出ます。テスト終了コードとアサーション結果で判定してください。
上記の三つのテストは[GitHub Actions](../.github/workflows/godot-headless-tests.yml)でも実行します。

実機で以下を確認してください。

- 1280×720とゲームの対象解像度での配置、百分率の桁幅、独自Theme・フォントでの見え方。
- マウス、Tab/上下によるフォーカス移動、左右による変更、ゲームパッドの標準UIアクション。独自InputMapは不要です。
- 音量0と0からの復帰、MusicとSFXの独立性、Masterによる全体音量、実際の音の聞こえ方。
- 設定画面の再表示、明示保存、プロセス再起動後の復元、書き込み権限や保存先の異常。
- Webでの最初の操作後の再生と、永続化を有効にした場合のブラウザストレージ制限。Web固有のJavaScript保存は実装していません。

将来ほかのカテゴリを追加する場合も、同じConfigFileの未知のキーを維持し、カテゴリ固有の検証はその管理側に置いてください。UI自動生成やカテゴリ管理フレームワークは含みません。

## License

This project is licensed under the MIT License.
See [LICENSE](../LICENSE) for details.
