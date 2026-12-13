# BGMと効果音の再生

Godot 4.7.x 用。ゲーム側で音声ごとの `AudioCue` を持ち、再生したいときに
`AudioController` に渡します。音声一覧やキーの登録は不要です。

## 導入

1. `audio_management/` と [async_resource_load_request/](../async_resource_load_request/README.md) をプロジェクトにコピーします。
2. `audio_controller.tscn` を、シーン切り替えで交換されない親の下に配置します。Autoload、SceneController、DI は不要です。
3. ゲーム側のエクスポート変数にコントローラーを割り当てるか、初期化時に参照を渡します。再生はコントローラーの ready 後に行います。
4. インスペクターで AudioCue を新規作成し、必要なら外部リソース（.tres）として保存します。
5. BGMと効果音の音量を分ける場合は、後述の「Audio Busの設定」に従ってバスレイアウトと出力先を設定します。既定のままでも両方を Master に出力できます。

### AudioCue

- `audio_type` は MUSIC（既定）または SFX。読み込み方法とループはどちらでも自由に選べます。
- `volume` は 0.0～1.0 の線形音量です。音声ごとの再生音量を指定します。
- 次の参照を**片方だけ**設定します。両方指定、未指定は再生に失敗します。

| プロパティ | 用途 | 保持期間 |
| --- | --- | --- |
| audio_stream | AudioStream を直接割り当てる。常用する短い音など | Cue が参照する間 |
| audio_reference | ファイル選択、res:// または uid:// の文字列。必要になってから読み込む音など | 読み込み・再生中と明示的なキャッシュ期間 |

要求中・再生中は設定を変更せず、用途や音量を分ける場合は別の Cue を作ります。
パスだけで参照するファイルは、エクスポート対象に含めてください。

## Audio Busの設定

バスは複数の音をまとめて通し、カテゴリごとの音量やミュート、エフェクトを調整する経路です。
`AudioCue.volume` は音声ごとのバランス、バスの音量はBGM・効果音全体の調整に使います。

[examples/example_audio_bus_layout.tres](examples/example_audio_bus_layout.tres) に、
次の構成のサンプルを同梱しています。

| バス名 | 用途 | 出力先 | 初期音量 |
| --- | --- | --- | --- |
| Master | ゲーム全体の最終出力 | スピーカー | 0 dB |
| Music | BGM | Master | 0 dB |
| SFX | 効果音 | Master | 0 dB |

### サンプルの導入

1. ゲームの「プロジェクト設定」で「高度な設定」を有効にします。
2. `Audio > Buses > Default Bus Layout`（`audio/buses/default_bus_layout`）に、コピー先のサンプルファイルを指定します。このリポジトリと同じ配置なら `res://audio_management/examples/example_audio_bus_layout.tres` です。`utils/` 以下などにコピーした場合は、その配置に合わせます。
3. 配置した AudioController のインスペクターで、`music_bus`（Music Bus）を `Music`、`sfx_bus`（Sfx Bus）を `SFX` に設定します。名前はレイアウト内のバス名と一致させます。
4. ゲームを実行し、オーディオパネルで各バスに音が流れることを確認します。

ファイルを追加しただけでは、プロジェクト設定の参照先は自動で切り替わりません。
このリポジトリの `project.godot` はサンプルを指定しておらず、既定の
`res://default_bus_layout.tres`（Master のみ）を使用します。
サンプルをコピーしてゲーム側の `res://default_bus_layout.tres` として保存する方法もあります。
既存のレイアウトがあるゲームでは、必要なバスを既存レイアウトへ追加し、その名前を指定できます。

コントローラーはバスの作成やレイアウトの自動適用を行いません。
カテゴリ音量やミュートはゲーム側から AudioServer で調整します。
バス名が存在しない場合、Godotは Master に出力します。

## 使用例

```gdscript
extends Node

@export var _audio_controller: AudioController
@export var _title_music: AudioCue
@export var _decision_sound: AudioCue


func open_title_async() -> void:
	if not await _audio_controller.play_async(_title_music):
		push_warning("タイトル曲の再生を開始できませんでした")


func decide() -> void:
	_audio_controller.play_async(_decision_sound)


func close_title() -> void:
	if _audio_controller.is_music_playing():
		print("タイトル曲を停止します")
	_audio_controller.stop_music()  # 読み込み中の曲も取り消す
```

パス指定の効果音を事前に読み込む場合は、初期化時に
`await _audio_controller.cache_async(_decision_sound)` を呼び、
不要になったら `_audio_controller.release_cache(_decision_sound)` を呼びます。

## 公開API

引数 cue は AudioCue です。非同期メソッドは結果が必要な場合だけ await します。

| メソッド | 戻り値と動作 |
| --- | --- |
| play_async(cue) | bool。再生開始または同じBGMの継続で true。設定不備、準備前、読み込み失敗、型違い、取り消し、上限到達、開始失敗で false |
| stop_music() | void。現在の曲と切り替え待ちの曲を停止。SFX は待機中も含めて継続 |
| stop_all() | void。保留分も含めて全停止。キャッシュは維持 |
| is_music_playing() | bool。現在の曲が再生中なら true。読み込み待ちだけなら false |
| cache_async(cue) | bool。パス指定の音声を保持できたら true。直接参照、失敗、保持取り消しで false |
| release_cache(cue) | void。同じパスの保持を解除。事前ロード中なら保持予約も解除 |
| is_cached(cue) | bool。同じパスの事前ロードが完了し、保持中なら true。直接参照は false |

### 読み込みと停止

- play_async は再生開始の処理まで待ちます。直接参照とキャッシュ済みの音声はフレームを待たずに処理します。
- AsyncResourceLoadRequest で UID とパスを正規化し、同じパスの進行中の読み込みを共有します。取得した AudioStream のみを使います。通常再生だけではキャッシュに登録しません。
- キャッシュはコントローラーごとにパス単位で共有します。参照カウント方式ではないため、別の Cue からも解除できます。解除しても再生中の音声や他の参照には影響しません。
- stop_music() は MUSIC の要求を、stop_all() は両種別の要求を取り消します。読み込みは最後まで回収し、取り消した要求からは再生しません。どちらも明示的なキャッシュは保持します。

### 再生方針

- MUSIC は MusicPlayer 1台です。参照形式を検証した最新の要求を優先し、読み込み成功時に切り替えます。読み込みに失敗しても現在の曲を維持し、古い要求は復活しません。同じ Cue の再指定は再生位置を維持し、他の曲への切り替え待ちを取り消します。先頭から再生するには一度 stop_music() を呼びます。
- BGMの差し替え後に再生開始が失敗した場合、直前まで再生していた曲を元の音量・バスで退避した位置から再開します。再開には音切れや位置のずれが生じることがあり、再開にも失敗した場合は停止します。元の曲に戻れた場合も切り替え要求には `false` を返します。
- SFX は単発の効果音用です。Fire-and-Forget 方式で、再生後の個別停止、状態確認、終了通知はありません。SFXPlayer の AudioStreamPolyphonic が同じ音や異なる音を重ね、自然終了した枠を再利用します。同時再生上限は AudioStreamPolyphonic.polyphony のGodot既定値（32音）をそのまま使用し、スクリプトから上書きしません。変更する場合は、配置したコントローラーの SFXPlayer > Stream > Polyphony をインスペクターで調整し、再生開始前に設定します。満枠なら新しい要求は false を返します。
- stop_all() は SFXPlayer ごと停止します。次の効果音で再起動し、新しい AudioStreamPlaybackPolyphonic を使います。
- Godot 4.7.2 のヘッドレス環境では、自然終了後も各枠に直前の音声への参照が残り、枠の再利用時または全停止後に外れました。明示的なキャッシュとは別の保持です。大きな音声を使う場合はこの分も考慮してください。
- ループはインポート設定またはリソース側で設定します。ループする SFX は全停止まで枠を占有し続けるため、持続音や個別停止が必要な音には専用の AudioStreamPlayer を使ってください。
- SFXPlayer の AudioStreamPolyphonic は resource_local_to_scene = true とし、コントローラーごとにリソースを複製します。コントローラーごとに polyphony を調整しても、別のコントローラーの設定に影響しません。

## 動作確認

```sh
godot --headless --path . --import
godot --headless --path . --script tests/audio_management/audio_controller/audio_controller_test.gd
```

実機では音量、バス振り分け（Music・SFX の個別音量と Master の全体音量）、ループの継ぎ目、切り替え時の音切れを確認します。
[Web 版](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html)ではプロジェクト既定の再生方式を使います。
最初のクリック後に再生し、Sample でのエフェクト制限、Stream での遅延、
スレッド設定ごとの初回ロード時のフレーム停止、SFX の連続再生と全停止後の再生を確認してください。

## License

This project is licensed under the MIT License.
See [LICENSE](../LICENSE) for details.
