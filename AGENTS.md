# my-godot-utils

## プロジェクト概要

my-godot-utilsは、Godot v4.8とGDScriptで開発を行うGodot向け便利ツールである。

## 開発の基本方針

- 既存のコードや設計資料を確認し、現在の実装方針を尊重する。
- 必要以上に複雑な設計や抽象化を導入せず、シンプルで理解しやすい実装を優先する。
- 既存の機能や公開APIを変更する場合は、利用箇所への影響も確認する。
- 依頼されていない大規模な仕様変更やリファクタリングは避ける。

## 設計資料

実装や仕様変更に着手する前に、関連する設計資料を確認する。

- `async_resource_load_request/README.md`：非同期リソース読み込みスクリプトに関する説明
- `audio_management/README.md`：BGM・効果音の再生とキャッシュに関する説明
- `dependency_injection/README.md`：Godot向け簡易DIスクリプトに関する説明
- `scene_management/README.md`：シーン切り替えスクリプトに関する説明
- `settings_management/README.md`：音声設定、任意の永続化と設定UIに関する説明
- `license_viewer/README.md`：ライセンス情報の取得・表示と導入に関する説明
- `floating_text/README.md`：汎用ポップアップテキストの表示・演出と導入に関する説明
- `signal_wait_group/README.md`：複数のSignalの発火待機に関する説明
- `addons/sprite_assembler/README.md`：トリミング済みスプライトのシーン生成プラグインに関する説明
- `test_helper/README.md`：テスト実行補助スクリプトに関する説明
- `transition_management/README.md`：画面切り替え演出スクリプトに関する説明

設計資料と既存実装に相違がある場合は、両者を確認し、依頼内容に応じて対応する。判断できない重要な相違点は報告する。

仕様変更に伴って設計資料も更新する必要がある場合は、関連するドキュメントを更新する。

## コーディング規則

GDScriptを追加・変更する際は、[GDScriptコーディングスタイル](docs/gdscript-style-guide.md)を確認し、その規則に従う。

## Git・コミット・PR

コミットやPRを作成・更新する際は、[PR・コミット作成方針](docs/pr-and-commit-conventions.md)を確認し、その規則に従う。

- 指定された作業ブランチを確認する。PRを作成する場合は、マージ先のブランチも確認する。
- 明示的な依頼がない限り、既存PRをマージしない。

## 動作確認とテスト

変更内容に応じて、関連する既存テストや動作確認を実施する。

## 作業完了時の報告

作業完了時には、以下の内容を簡潔に報告する。

- 実施した変更の概要
- 動作確認・テストの結果
- 未確認の事項や既知の問題
- 作成したコミットやPR

