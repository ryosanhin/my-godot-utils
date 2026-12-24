# FloatingText

短い通常文字列の全体を移動・拡縮・フェードアウトし、完了後に自身を破棄するPackedScene。Godot 4.7.x向け。ダメージ・回復量、状態変化、スコア加算、アイテム取得などに利用できる。数値の文字列化や符号・単位の付与は利用側で行う。

## 導入方法と構成

`floating_text/`全体を利用側のGodotプロジェクトへコピーする。`res://floating_text/`、`res://utils/floating_text/`など任意の場所に配置できる。シーンのスクリプト参照は相対パスで、Autoload、EditorPlugin、専用ProjectSettings、外部フォント・画像、他の自作ユーティリティは不要。`.godot/`はコピーせず、導入先でインポートする。同一の`class_name FloatingText`を持つコピーを同じプロジェクトへ複数配置しない。

| ファイル | 内容 |
| --- | --- |
| `floating_text.gd` | 公開API、Tween演出、完了通知と破棄 |
| `floating_text.gd.uid` | Godotが生成するスクリプト識別子 |
| `floating_text.tscn` | FloatingText（Node2D）→ Label（Label） |
| `README.md` | 導入方法と使用例 |
| `../tests/floating_text/floating_text_test.gd`・`.gd.uid` | リポジトリ内のヘッドレステスト。利用側へのコピーは不要 |

ルートは位置・拡縮・透明度と演出時間を管理する。Labelは表示と文字列の配置だけを担当し、マウス入力を無視する。シーン内ユニーク名と`@onready`で参照し、`_ready()`では再生しない。play前は非表示で、文字列とサイズを設定した後に表示する。毎フレームの独自処理は行わない。

## 公開API

```gdscript
func play(
        text: String,
        start_position: Vector2,
        label_settings: LabelSettings,
        move_offset: Vector2,
        initial_scale: Vector2,
        final_scale: Vector2,
        duration: float,
        fade_duration: float
) -> void

signal finished
```

| 引数 | 意味 |
| --- | --- |
| `text` | 通常文字列。BBCodeや自動翻訳として解釈しない |
| `start_position` | 親を基準とするローカル座標。文字列の表示領域の中央を置く |
| `label_settings` | Godot標準のLabelSettings。明示的なnullでLabel標準設定または適用されるThemeを使用 |
| `move_offset` | 開始位置からの相対移動量。Vector2.ZEROなら移動しない |
| `initial_scale` | 開始時の拡縮率 |
| `final_scale` | 終了時の拡縮率。開始時と同じなら維持する |
| `duration` | フェードを含む演出全体の時間（秒） |
| `fade_duration` | 終了直前に透明化する時間（秒）。0なら透明化しない |

すべての引数を明示する。生成したPackedSceneをSceneTreeへ追加してから`play()`を呼ぶ。追加前の呼び出しは警告して無視する。

文字列とLabelSettingsを適用してLabelのサイズを取得し、その中央をルートの原点へ合わせる。移動と拡縮はこの原点が基準となり、文字列の長さやフォントサイズに応じて配置を調整する。字形そのものや縁取り・影の外縁の中心ではなく、Labelの表示領域の中心を使用する。親のTransformは通常どおり継承する。ワールド座標や画面座標の変換、カメラ追従、CanvasLayerへの配置は利用側で行う。

## 演出時間

移動は`start_position + move_offset`へ、拡縮は`final_scale`へ、いずれも`duration`秒で完了する。上下左右・斜めの移動に対応する。移動・拡縮は二次補間の減速、透明化は線形補間を使用する。演出は並列に進み、フェード時間を全体へ追加しない。

例えば`duration = 0.8`、`fade_duration = 0.2`なら、0秒で移動と拡縮を始め、0.6秒で透明化を始め、0.8秒で完了する。`fade_duration = 0.0`なら最後まで不透明度を維持する。透明化はルートの`modulate.a`だけを変更し、共有するLabelSettingsを書き換えない。

## 通常の数値表示

呼び出し元（NodeまたはNode2Dなど）に配置先のシーンを割り当てる。待機しない場合も完了時に自動破棄される。

```gdscript
@export var floating_text_scene: PackedScene


## スコアの増加量を表示する。[br]
## [param amount]: 加算したスコア。[br]
## [param local_position]: 呼び出し元を基準とする表示位置。
func show_score(amount: int, local_position: Vector2) -> void:
    var floating := floating_text_scene.instantiate() as FloatingText
    add_child(floating)
    floating.play(
            "+%d" % amount, local_position, null, Vector2(0, -64),
            Vector2(1.3, 1.3), Vector2.ONE, 0.8, 0.2
    )
```

## LabelSettingsによる表示スタイル

フォント、フォントサイズ、文字色、縁取り、影にはGodot標準のLabelSettingsを使う。インスペクターで作成したリソースを渡してもよい。同じリソースを複数の演出で共有できる。FloatingTextは内容を変更しないが、利用側が再生中に共有リソースを書き換える使い方は対象外。フォントにない文字には利用側でフォールバックを用意する。

```gdscript
@export var floating_text_scene: PackedScene


## 回復量を緑色の文字と縁取り・影で表示する。[br]
## [param amount]: 回復した量。
func show_healing(amount: int) -> void:
    var style := LabelSettings.new()
    style.font_size = 32
    style.font_color = Color(0.3, 1.0, 0.5)
    style.outline_size = 4
    style.outline_color = Color.BLACK
    style.shadow_size = 2
    style.shadow_color = Color(0, 0, 0, 0.5)
    style.shadow_offset = Vector2(2, 2)
    var floating := floating_text_scene.instantiate() as FloatingText
    add_child(floating)
    floating.play(
            "+%d" % amount, Vector2(640, 360), style, Vector2(0, -48),
            Vector2.ONE, Vector2.ONE, 0.8, 0.2
    )
```

## 完了を待機する

`finished`はすべての演出が完了した後、インスタンスごとに一度だけ発行する。コールバックでは移動・拡縮・透明化の終了値を確認できる。通知後に`queue_free()`するので、終了後のインスタンスは保持・再利用しない。

```gdscript
@export var floating_text_scene: PackedScene
@export var damage_label_settings: LabelSettings


## ダメージ表示の完了まで待つ。
func show_damage() -> void:
    var floating := floating_text_scene.instantiate() as FloatingText
    add_child(floating)
    floating.play(
            "128", Vector2(640, 360), damage_label_settings, Vector2(0, -64),
            Vector2(1.3, 1.3), Vector2.ONE, 0.8, 0.2
    )
    await floating.finished
```

## 複数の完了を待機する（任意の連携）

次の例だけは別途`SignalWaitGroup`を導入する。FloatingText本体に依存関係はなく、単体利用では不要。すべての通知を再生前に登録する。グループは登録時から通知を記録するので、`wait_all()`開始前の完了も数えられる。

```gdscript
@export var floating_text_scene: PackedScene


## 2個の表示を同時に再生し、両方の完了を待つ。
func show_rewards() -> void:
    var first := floating_text_scene.instantiate() as FloatingText
    var second := floating_text_scene.instantiate() as FloatingText
    add_child(first)
    add_child(second)
    var group := SignalWaitGroup.new([first.finished, second.finished])
    first.play(
            "+10", Vector2(600, 360), null, Vector2(-16, -64),
            Vector2.ONE, Vector2.ONE, 0.8, 0.2
    )
    second.play(
            "Item acquired", Vector2(700, 360), null, Vector2(16, -64),
            Vector2.ONE, Vector2.ONE, 1.0, 0.2
    )
    await group.wait_all()
```

## 境界値とライフサイクルの制約

| 条件 | 動作 |
| --- | --- |
| `duration <= 0.0` | 表示・アニメーションを省略し、遅延して完了通知と破棄を行う |
| 空文字列 | 表示を省略し、遅延して完了通知と破棄を行う |
| `fade_duration < 0.0` | 0秒として扱い、透明化しない |
| `fade_duration > duration`（正のduration） | 演出全体をフェード時間とする |
| `label_settings = null` | Label標準設定または適用されるThemeを使用 |
| 再生中・即時完了予約中・完了通知中の重複`play()` | 警告して無視し、先に開始した演出を維持する |

即時完了でも`play()`内で同期的には通知しない。`play()`直後に`await floating.finished`を置ける。即時完了では終了位置への移動・拡縮を行わず、設定した開始状態を非表示のまま終了する。

1インスタンスにつき1回の再生とし、Tweenはノードの寿命に連動する。**外部の強制破棄や親シーンの破棄では`finished`の発行を保証しない。** この場合、`await`やSignalWaitGroupの待機が終わらない可能性があるため、利用側でシーン遷移や中断時の待機を管理する。

短い通常文字列を想定し、長文の折り返しや画面内への自動補正は行わない。文字単位の演出、RichTextLabel・BBCode、プリセット・独自設定Resource、生成マネージャー、プーリング、追従、重複回避、数値集約、ゲーム固有の判定、音声、3Dには対応しない。

## テスト

リポジトリ直下で実行する。テストはSceneTreeと既存TestHelperを使用し、SignalWaitGroup連携も検証する。本体を他のプロジェクトへコピーする際にこれらを同梱する必要はない。

```sh
godot --version
godot --headless --path . --import
godot --headless --path . --script tests/floating_text/floating_text_test.gd
```

中央配置、初期状態、移動・拡縮・フェードの終点、通知順序と回数、自動破棄、時間の境界値、即時完了後のawait、共有装飾、同時再生、重複再生、親の破棄を確認する。非同期処理には15秒のタイムアウトを設ける。重複再生テストでは想定内の警告が4件出る。

実装時のローカル検証はGodot 4.8のヘッドレス環境で実施した。Godot 4.7.1、GUI上の見た目、実ゲームでの表示は別途確認が必要。

## License

リポジトリの[MIT License](../LICENSE)に従う。コピー先で相対リンクが無効になる場合も元のリポジトリのLICENSEを確認し、必要な表記を保持する。
