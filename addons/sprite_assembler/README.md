# スプライトシーン生成

同じキャンバスから書き出して透明部分をトリミングしたPNGを、元の位置へ配置するGodot 4.8用エディタプラグイン。
外部Pythonスクリプトが出力した `parts.json` を読み、編集可能な通常の `.tscn` を生成する。
画像のトリミング自体は行わない。

## 構成と導入

```text
addons/sprite_assembler/
├── plugin.cfg
├── plugin.gd          # 登録と解除
├── context_menu.gd    # ファイル選択とエディタへの反映
├── scene_generator.gd # 入力検証・組み立て・保存
└── README.md
```

このディレクトリを他プロジェクトの `addons/sprite_assembler/` へコピーし、
「プロジェクト → プロジェクト設定 → プラグイン」で「Sprite Assembler」を有効にする。
他のユーティリティやAutoloadには依存しない。テストだけが本リポジトリのTestHelperを使用する。
プラグインを有効にしても、編集中のシーンは変更しない。

## 入力

画像とJSONを同じディレクトリに配置する。JSONのファイル名は `parts.json` 固定。
ディレクトリとPNGの名前は任意。

```text
res://assets/mascot/
├── 00_back_hair.png
├── 2_arm.png
├── 10_body.png
└── parts.json
```

```json
{
  "canvas": {"width": 1024, "height": 1024},
  "parts": {
    "00_back_hair": {"file": "00_back_hair.png", "x": 564, "y": 568, "width": 180, "height": 350},
    "2_arm": {"file": "2_arm.png", "x": 524, "y": 582, "width": 175, "height": 230},
    "10_body": {"file": "10_body.png", "x": 220, "y": 32, "width": 550, "height": 950}
  }
}
```

| 項目 | 仕様 |
|---|---|
| canvas.width / height | 元キャンバスの幅と高さ。正の整数 |
| parts | パーツ名をキーとする、空でない辞書 |
| file | 同じディレクトリにあるPNGのファイル名 |
| x / y | 元キャンバス左上からの切り出し位置。0以上の整数 |
| width / height | トリミング後のPNGサイズ。正の整数、読み込んだテクスチャの寸法と一致 |

数値はJSON解析時にfloatとなっても整数値なら許容する。小数は切り捨てない。
各数値の上限は2,147,483,647。切り出し範囲はキャンバス内に収まる必要がある。
PNGのインポート設定でもサイズ縮小を行わないこと。
`file` には絶対パス、ドライブ名、`res://`、`../`、サブディレクトリ指定を使用できない。
PNGがエディタへインポート済みであることを確認する。

## 生成方法と結果

1. ファイルシステムドックで `parts.json` を1つ選択する。
2. 右クリックして「スプライトシーンを生成」を実行する。
3. 同じディレクトリに生成された `mascot.tscn` を開く。

他のJSON、画像、ディレクトリ、複数選択にはメニューを表示しない。
メニューの表示判定ではJSONやPNGを読み込まない。
生成時のエラーは対象ファイル・パーツ名を含めて日本語でエラーログへ出力し、
成功時は保存したパスを出力する。専用ダイアログは表示しない。

```text
Mascot (Node2D)
├── BackHair (Sprite2D)
├── Arm (Sprite2D)
└── Body (Sprite2D)
```

- ルート名はディレクトリ名のPascalCase、出力ファイル名は元のディレクトリ名に `.tscn` を付けたもの。
- パーツキーを自然順に昇順ソートする。`2_` は `10_` より先。JSONの記述順は影響しない。
- 先の兄弟が奥、後の兄弟が手前になる。`z_index` は初期値のまま。
- 接頭辞なしの `left_hand` なども使用可能。同じ自然順となるキーは元文字列で順序を確定する。
- ノード名は先頭の「数字＋アンダースコア」を除きPascalCase化する。`00_back_hair` は `BackHair` になる。
- 変換後の名前が空・無効・重複の場合はエラー。自動で連番を付けない。
- すべてルート直下のSprite2D。位置は元画像の `(x, y)`、`centered = false`。拡縮率と回転は初期値のまま。
- PNGは外部リソースとして参照する。元画像の左上が原点で、中央や足元への座標補正は行わない。

## 注意事項と生成後の編集

同名の出力先が存在したら中止する。上書き、更新、再生成機能はない。
`res://parts.json` のようなプロジェクト直下の入力は、ディレクトリ名がないため使用できない。
入力の検証が終わるまでノードを作成せず、不正な入力から不完全なシーンを保存しない。
生成した一時ノードは処理後に解放する。

保存失敗時に出力先のファイルを自動削除しないため、不完全なファイルが残る可能性がある。
再実行する前に出力先のファイルを確認し、必要な場合のみ利用者が手動で削除する。
存在確認と保存の間の競合を完全に防ぐ仕組みはない。

生成済みシーンはプラグインを無効化・削除しても使用できる。
PNGの参照先は維持すること。生成されたシーンにプラグインのスクリプトは付かない。

回転中心、親子関係、ボーン、アニメーションは生成後に手動で設定する。
Sprite2Dは左上が基準なので、関節位置へNode2Dを追加してSprite2Dを子にし、
見た目の位置を保つようローカル座標を調整すると、Node2Dを軸に回転させられる。
キャンバス寸法は検証用で、ルートのサイズ設定には使用しない。

## 自動テスト

リポジトリ直下で実行する。

```sh
godot --headless --path . --editor --import --quit
godot --headless --path . --script tests/sprite_assembler/scene_generator_test.gd
```

2×3ピクセルの最小PNGを使い、配置、名前、自然順、所有権、シーンの再読み込み、
上書き禁止、JSON・数値・パス・画像・名前の主要な入力異常を確認する。
テスト用JSONと出力シーンはテスト終了時に削除する。
実行中はテスト素材のディレクトリを編集しないこと。同じテストを並列に実行しないこと。

## エディタでの手動確認

1. プラグインを有効→無効→有効にし、メニューが1つだけ表示されることを確認する。
2. `parts.json` の単独選択で表示され、他名のJSON・画像・ディレクトリ・複数選択では表示されないことを確認する。
3. 上記サンプルに対応する寸法のPNGを配置して生成する。別の編集中シーンが変更されないことも確認する。
4. ファイルシステムドックへ `.tscn` が反映され、開くとノードの順序・位置・画像が元の配置と一致することを確認する。
5. 同じJSONから再実行してもシーンが上書きされないことを確認する。
6. 生成シーンを閉じ、プラグインを無効化して再度シーンを開けることを確認する。
7. 作業用プロジェクトでプラグインのディレクトリを削除し、再起動後も生成シーンを利用できることを確認する。

## 参照API

- [EditorPlugin](https://docs.godotengine.org/en/4.8/classes/class_editorplugin.html)
- [EditorContextMenuPlugin](https://docs.godotengine.org/en/4.8/classes/class_editorcontextmenuplugin.html)：`_get_menu_options()` とDictionary形式のコールバックを使用
- [EditorInterface](https://docs.godotengine.org/en/4.8/classes/class_editorinterface.html)
- [PackedScene](https://docs.godotengine.org/en/4.8/classes/class_packedscene.html)
- [ResourceSaver](https://docs.godotengine.org/en/4.8/classes/class_resourcesaver.html)

## License

MIT License。リポジトリの [LICENSE](../../LICENSE) を参照。
