class_name FloatingText
extends Node2D
## 文字列全体を移動・拡縮・透明化してから自身を破棄する、使い切りの演出。

## 通常の演出完了時に一度だけ発行する。外部からの強制破棄では保証しない。
signal finished

var _is_started := false
var _is_finished := false

@onready var _label: Label = %Label


## 文字列と表示条件を設定し、一度だけ演出を開始する。SceneTreeへの追加後に呼ぶ。[br]
## [param text]: 翻訳やBBCodeとして解釈しない表示文字列。[br]
## [param start_position]: 親を基準とする、文字列中央のローカル座標。[br]
## [param label_settings]: 共有可能な表示スタイル。nullならLabel標準設定を使う。[br]
## [param move_offset]: 開始位置からの相対移動量。[br]
## [param initial_scale]: 開始時の拡縮率。[br]
## [param final_scale]: 終了時の拡縮率。[br]
## [param duration]: 演出全体の秒数。0以下なら遅延して完了する。[br]
## [param fade_duration]: 全体の末尾に含める透明化の秒数。0以下なら透明化しない。
func play(
		text: String,
		start_position: Vector2,
		label_settings: LabelSettings,
		move_offset: Vector2,
		initial_scale: Vector2,
		final_scale: Vector2,
		duration: float,
		fade_duration: float,
) -> void:
	if _is_started or is_queued_for_deletion():
		push_warning("FloatingText.play() can only be called once.")
		return
	if not is_node_ready():
		push_warning("Add FloatingText to the SceneTree before calling play().")
		return
	_is_started = true
	position = start_position
	scale = initial_scale
	modulate.a = 1.0
	_label.text = text
	_label.label_settings = label_settings
	_label.reset_size()
	_label.position = -_label.size * 0.5

	if text.is_empty() or duration <= 0.0:
		hide()
		_complete.call_deferred()
		return
	show()
	var tween := create_tween().set_parallel(true)
	tween.tween_property(
			self,
			"position",
			start_position + move_offset,
			duration,
	).set_trans(
			Tween.TRANS_QUAD
	).set_ease(
			Tween.EASE_OUT
	)

	tween.tween_property(
			self,
			"scale",
			final_scale,
			duration,
	).set_trans(
			Tween.TRANS_QUAD
	).set_ease(
			Tween.EASE_OUT
	)

	var fade_time := clampf(fade_duration, 0.0, duration)
	if fade_time > 0.0:
		tween.tween_property(
				self,
				"modulate:a",
				0.0,
				fade_time,
		).set_delay(
				duration - fade_time
		).set_trans(
				Tween.TRANS_LINEAR
		)

	tween.finished.connect(_complete)


## 通常完了を一度だけ通知し、通知後に自身を破棄する。
func _complete() -> void:
	if _is_finished or is_queued_for_deletion():
		return
	_is_finished = true
	finished.emit()
	queue_free()
