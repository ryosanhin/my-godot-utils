# GDScriptコーディングスタイル

GDScriptのコーディングスタイルは基本的に https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_styleguide.html に従う。

## デフォルト引数

自作の関数・メソッドの定義ではデフォルト引数を使用しない。
ただし、Godotや外部ライブラリの仕様上必要な場合は例外とする。

引数はメソッドの処理内容と呼び出し側の意図を表す情報として扱う。
値を指定しないこと自体に意味がある場合も、`null`、空配列、`false` などを呼び出し側で明示する。

引数の組み合わせによって処理の意味が大きく異なる場合は、責務に応じたメソッドの分割を検討する。

## 内部状態の外部公開

オブジェクトが内部で管理し、外部からの変更を想定しない値は、原則としてメソッドを通じて公開する。

getterのみを定義したプロパティによる公開は避ける。
外部からの読み書きを想定する値や、インスペクターから設定する値にはプロパティを使用する。

値を取得するメソッドには、取得する内容に応じて以下の接頭辞を使用する。

| 接頭辞 | 用途 | 例 |
|---|---|---|
| `get_` | 値の取得 | `get_player_status()` |
| `is_` | 状態の判定 | `is_completed()` |
| `has_` | 存在・所有の判定 | `has_target()` |
| `can_` | 操作の可否の判定 | `can_execute()` |
| `should_` | 処理の必要性の判定 | `should_update()` |

`bool` を返す判定メソッドには、原則として `get_` を使用せず、判定内容を表す接頭辞を使用する。

判定メソッドでは、原則としてオブジェクトの状態を変更しない。

```gdscript
var _is_completed := false


## 処理が完了しているかを返す。
func is_completed() -> bool:
	return _is_completed
```

以下のようなgetterのみを定義したプロパティは使用しない。

```gdscript
var is_completed: bool:
	get:
		return _is_completed
```

ただし、Godotや外部ライブラリの仕様上必要な場合は例外とする。

## メソッド定義時のドキュメントコメントについて

ドキュメントコメントは基本的に https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_documentation_comments.html に従う。

ドキュメントコメントは日本語で記載する。

ドキュメントコメントはメソッドの説明と引数の説明を記載する。

ドキュメントコメントの例を以下に示す。

```
## 与えられた値の和を二倍にして返す。[br]
## [param arg_a]: 対象の値。[br]
## [param arg_b]: 対象の値。
func example_method(arg_a: int, arg_b: int) -> int:
	return (arg_a + arg_b) * 2
```
