extends SceneTree

const TestHelper := preload("res://tests/support/test_helper.gd")
const SCENE := preload("res://audio_management/audio_controller.tscn")
const PATH := "res://tests/audio_management/audio_controller/loop.tres"

const SHORT := "res://tests/audio_management/audio_controller/short.tres"

var _helper := TestHelper.new(true)
var _controller := SCENE.instantiate() as AudioController


## 実際の読み込み速度に依存せず、古い要求を後から完了させる。
class DelayedController extends AudioController:
	signal resume_load

	## 再開通知を待ってから指定した音声を読み込む。[br]
	## [param path]: 待機後に読み込む音声のパス。
	func _load_async(path: String) -> AudioStream:
		await resume_load
		return load(path) as AudioStream


## ノード追加が可能になってからテストを開始する。
func _initialize() -> void:
	_run.call_deferred()


## 効果音の上限、BGMと効果音の再生、読み込み中の割り込みを順に確認して終了する。
func _run() -> void:
	await _test_default_sfx()
	(_controller.get_node("SFXPlayer").stream as AudioStreamPolyphonic).polyphony = 2
	root.add_child(_controller)
	await _test_music()
	await _test_sfx()
	_controller.free()
	await _test_pending()
	# 停止した再生データがオーディオスレッドで回収されるまで待つ。
	await create_timer(0.3).timeout
	await _helper.finish(self, "AudioController")


## 既定設定で効果音を32音まで重ねられ、33音目の要求を拒否することを確認する。
func _test_default_sfx() -> void:
	_helper.change_test_name("効果音の既定上限")
	var controller := SCENE.instantiate() as AudioController
	root.add_child(controller)
	var cue := AudioCue.new()
	cue.audio_type = AudioCue.AudioType.SFX
	cue.audio_stream = load(PATH)
	var started := 0
	for index in range(32):
		if await controller.play_async(cue):
			started += 1
	_helper.assert_equal(started, 32, "既定設定で32音を同時再生できる")
	_helper.assert_false(await controller.play_async(cue), "33音目の要求は見送る")
	controller.free()


## BGMのパス・直接参照による再生、同じCueの継続、不正な要求時の維持、切り替えと停止を確認する。
func _test_music() -> void:
	_helper.change_test_name("パス再生と切り替え")
	var music := AudioCue.new()
	music.audio_reference = PATH
	_helper.assert_true(await _controller.play_async(music), "未ロードのBGMを再生できる")
	var player := _controller.get_node("MusicPlayer") as AudioStreamPlayer
	var original := player.get_stream_playback()
	_controller.play_async(music)
	_helper.assert_same(player.get_stream_playback(), original, "同じ曲の再指定で再開しない")
	var invalid := AudioCue.new()
	invalid.audio_reference = "res://audio_management/audio_controller.tscn"
	_helper.assert_false(await _controller.play_async(invalid), "音声以外は拒否する")
	invalid.audio_reference = "res://missing.wav"
	_helper.assert_false(await _controller.play_async(invalid), "存在しない音声は失敗する")
	_helper.assert_true(_controller.is_music_playing(), "失敗しても前の曲を維持する")

	var next := AudioCue.new()
	_helper.assert_false(await _controller.play_async(next), "参照なしは拒否する")
	next.audio_reference = PATH
	next.audio_stream = load(PATH)
	_helper.assert_false(await _controller.play_async(next), "二重指定は拒否する")
	next.audio_reference = ""
	_helper.assert_true(await _controller.play_async(next), "直接参照のBGMに切り替える")
	_helper.assert_not_equal(player.get_stream_playback(), original, "別のCueで曲を切り替える")
	_controller.stop_music()
	_helper.assert_false(_controller.is_music_playing(), "指定したBGMを停止する")


## キャッシュの共有・解除、効果音の重複再生と上限、全停止後の再生、自然終了した枠の再利用と音声参照の解放を確認する。
func _test_sfx() -> void:
	_helper.change_test_name("キャッシュ共有と効果音の重複")
	var cue := AudioCue.new()
	cue.audio_type = AudioCue.AudioType.SFX
	cue.audio_reference = PATH
	var alias_cue := AudioCue.new()
	alias_cue.audio_reference = "uid://djbjhm37jdk4n"
	_helper.assert_true(await _controller.cache_async(alias_cue), "UIDから事前ロードする")
	_helper.assert_true(_controller.is_cached(cue), "別のCueからパスで共有できる")
	_helper.assert_true(await _controller.play_async(cue), "キャッシュから再生する")
	_helper.assert_true(await _controller.play_async(cue), "同じ効果音を重ねる")
	_controller.stop_music()
	_controller.release_cache(alias_cue)
	_helper.assert_false(_controller.is_cached(cue), "共有キャッシュを解除する")
	_helper.assert_false(await _controller.play_async(cue), "BGM停止と保持解除後も満枠を維持する")
	_controller.stop_all()
	await create_timer(0.3).timeout
	_helper.assert_false(ResourceLoader.has_cached(PATH), "全停止後に音声参照が外れる")

	var short := AudioCue.new()
	short.audio_type = AudioCue.AudioType.SFX
	short.audio_reference = SHORT
	await _controller.cache_async(cue)
	_controller.stop_all()
	_helper.assert_true(_controller.is_cached(cue), "全停止後も明示的な保持は続く")
	_helper.assert_true(await _controller.play_async(short), "全停止後に再生できる")
	_helper.assert_true(await _controller.play_async(cue), "異なる効果音を重ねられる")
	await create_timer(0.3).timeout
	_helper.assert_true(await _controller.play_async(cue), "自然終了した枠を再利用できる")
	_controller.release_cache(cue)
	_helper.assert_false(ResourceLoader.has_cached(SHORT), "枠の再利用で前の音声が解放される")
	_controller.stop_all()


## 読み込み中の要求を新しいBGMや同じ曲の再指定、BGM停止・全停止で取り消し、効果音への影響も確認する。
func _test_pending() -> void:
	_helper.change_test_name("読み込み中の割り込み")
	var scene := SCENE.instantiate()
	scene.set_script(DelayedController)
	var controller := scene as DelayedController
	(controller.get_node("SFXPlayer").stream as AudioStreamPolyphonic).polyphony = 1
	root.add_child(controller)
	var pending := AudioCue.new()
	pending.audio_reference = PATH
	var music := AudioCue.new()
	music.audio_stream = load(PATH)
	var player := controller.get_node("MusicPlayer") as AudioStreamPlayer
	controller.play_async(pending)
	_helper.assert_false(controller.is_music_playing(), "待機だけなら再生中に含めない")
	controller.play_async(music)
	var original := player.get_stream_playback()
	controller.resume_load.emit()
	_helper.assert_same(player.get_stream_playback(), original, "古い要求は新しい曲を上書きしない")
	controller.play_async(pending)
	controller.play_async(music)
	controller.resume_load.emit()
	_helper.assert_same(player.get_stream_playback(), original, "再指定で切り替えを取り消す")

	var sfx := AudioCue.new()
	sfx.audio_type = AudioCue.AudioType.SFX
	sfx.audio_reference = PATH
	var direct := AudioCue.new()
	direct.audio_type = AudioCue.AudioType.SFX
	direct.audio_stream = music.audio_stream
	controller.play_async(pending)
	controller.play_async(sfx)
	controller.stop_music()
	controller.resume_load.emit()
	_helper.assert_false(controller.is_music_playing(), "停止後に曲を開始しない")
	_helper.assert_false(await controller.play_async(direct), "待機中の効果音は開始して枠を使う")
	controller.play_async(sfx)
	controller.play_async(pending)
	controller.stop_all()
	controller.resume_load.emit()
	_helper.assert_false(controller.is_music_playing(), "全停止で曲の予約も取り消す")
	_helper.assert_true(await controller.play_async(direct), "全停止で効果音の予約も取り消す")
	controller.free()
