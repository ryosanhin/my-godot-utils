# BGMと効果音の再生

Godot 4.7.x 用。ゲーム側で音声ごとの `AudioCue` を持ち、再生したいときに
`AudioController` に渡します。音声一覧やキーの登録は不要です。

## 導入

1. `audio_management/` と [async_resource_load_request/](../async_resource_load_request/README.md) をプロジェクトにコピーします。
2. `audio_controller.tscn` を、シーン切り替えで交換されない親の下に配置します。Autoload、SceneController、DI は不要です。
3. ゲーム側のエクスポート変数にコントローラーを割り当てるか、初期化時に参照を渡します。再生はコントローラーの ready 後に行います。
4. インスペクターで AudioCue を新規作成し、必要なら外部リソース（.tres）として保存します。

### AudioCue

- `audio_type` は MUSIC（既定）または SFX。読み込み方法とループはどちらでも自由に選べます。
- `volume` は 0.0～1.0 の線形音量です。再生時にプレイヤーの volume_linear に渡します。
- 次の参照を**片方だけ**設定します。両方指定、未指定は再生に失敗します。

| プロパティ | 用途 | 保持期間 |
| --- | --- | --- |
| audio_reference | AudioStream を直接割り当てる。常用する短い音など | Cue が参照する間 |
| audio_path | ファイル選択、res:// または uid:// の文字列。必要になってから読み込む音など | 読み込み・再生中と明示的なキャッシュ期間 |

要求中・再生中は設定を変更せず、用途や音量を分ける場合は別の Cue を作ります。
パスだけで参照するファイルは、エクスポート対象に含めてください。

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
	_audio_controller.stop(_title_music)
```

パス指定の効果音を事前に読み込む場合は、初期化時に
`await _audio_controller.cache_async(_decision_sound)` を呼び、
不要になったら `_audio_controller.release_cache(_decision_sound)` を呼びます。

## 公開API

引数 cue は AudioCue です。非同期メソッドは結果が必要な場合だけ await します。

| メソッド | 戻り値と動作 |
| --- | --- |
| play_async(cue) | bool。再生開始または同じBGMの継続で true。設定不備、準備前、読み込み失敗、型違い、取り消し、上限到達、開始失敗で false |
| stop(cue) | void。同じ Cue の全再生と保留中の再生要求を停止 |
| stop_all() | void。保留分も含めて全停止。キャッシュは維持 |
| is_playing(cue) | bool。同じ Cue が1つ以上再生中なら true。読み込み待ちは除外 |
| cache_async(cue) | bool。パス指定の音声を保持できたら true。直接参照、失敗、保持取り消しで false |
| release_cache(cue) | void。同じパスの保持を解除。事前ロード中なら保持予約も解除 |
| is_cached(cue) | bool。同じパスの事前ロードが完了し、保持中なら true。直接参照は false |

### 読み込みと停止

- play_async は再生開始の処理まで待ちます。直接参照とキャッシュ済みの音声はフレームを待たずに処理します。
- AsyncResourceLoadRequest で UID とパスを正規化し、同じパスの進行中の読み込みを共有します。取得した AudioStream のみを使います。通常再生だけではキャッシュに登録しません。
- キャッシュはコントローラーごとにパス単位で共有します。参照カウント方式ではないため、別の Cue からも解除できます。解除しても再生中の音声や他の参照には影響しません。
- 停止と再生状態の判定は Cue のインスタンス単位です。同じ音声ファイルでも別の Cue は独立します。停止は読み込み結果の再生を取り消し、読み込み自体は最後まで回収します。

### 再生方針

- MUSIC は MusicPlayer 1台です。参照形式を検証した最新の要求を優先し、読み込み成功時に切り替えます。失敗時は現在の曲を維持し、古い要求は復活しません。同じ Cue の再指定は再生位置を維持し、他の曲への切り替え待ちを取り消します。先頭から再生するには一度 stop します。
- SFX は AudioStreamPlayer を必要な数だけ生成して再利用します。各プレイヤーの finished で音声参照を外せるため、個別の再生IDの監視や再生ごとのノード破棄が不要です。開始時に空きがなければ新しい音を見送ります。max_sfx は配置時に設定します（既定16）。
- ループは音声のインポート設定またはリソース側で設定します。ループする効果音は停止するまで枠を使います。
- ゲーム側で Audio Bus を作り、music_bus と sfx_bus に名前を設定します（既定は両方 Master）。カテゴリ音量は AudioServer で調整します。コントローラーはバスを作成しません。

## 動作確認

```sh
godot --headless --path . --import
godot --headless --path . --script tests/audio_management/audio_controller/audio_controller_test.gd
```

実機では音量、バス振り分け、ループの継ぎ目、切り替え時の音切れを確認します。
[Web 版](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html)ではプロジェクト既定の再生方式を使います。
最初のクリック後に再生し、Sample でのエフェクト制限、Stream での遅延、
スレッド設定ごとの初回ロード時のフレーム停止や再生開始を確認してください。

## License

This project is licensed under the MIT License.
See [LICENSE](../LICENSE) for details.
