# SignalWaitGroup

複数のSignalを登録し、すべての発火または最初の1件を待ちます。Godot 4.7.x向けで、`signal_wait_group.gd` 単体で使用できます。

## すべての発火を待つ

```gdscript
var group := SignalWaitGroup.new([])

for tween: Tween in tweens:
	group.append(tween.finished)

await group.wait_all()
```

コンストラクタと `append()` は登録時点から監視します。登録後、待機開始前に発火したSignalも数えます。同じSignalを複数回登録しても初回の発火だけを数えます。空または全件発火済みのときは即時に完了します。

## 最初の発火を待つ

```gdscript
var group := SignalWaitGroup.new([tween.finished, skip_button.pressed])
await group.wait_any()

if group.get_first_completed() == skip_button.pressed:
	tween.kill()
```

`wait_any()` はいずれかのSignalが発火すると残りの監視を解除します。空または発火済みの場合は即座に完了します。演出自体の停止は呼び出し側で行います。

`get_first_completed()` で、登録後に最初に発火したSignalを取得できます。まだ発火していない場合は `Signal()` です。発火時の引数は保持しません。

## 待機の制約

- 1グループにつき `wait_all()` と `wait_any()` のいずれかを1回だけ呼び出せます。待機開始後は追加できません。
- 登録前の発火は検知できません。発火元の解放や `Tween.kill()` は完了に数えないため、待機が終わらない場合があります。中断できる演出では、中断時にも発火する通知を用意してください。

## テスト

```sh
godot --headless --path . --editor --import --quit
godot --headless --path . --script tests/signal_wait_group/signal_wait_group_test.gd
```

## License

This project is licensed under the MIT License.
See [LICENSE](../LICENSE) for details.
