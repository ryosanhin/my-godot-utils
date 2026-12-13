extends SceneTree

const TestHelper := preload("res://tests/support/test_helper.gd")
const SCENE := preload("res://audio_management/audio_controller.tscn")
const PATH := "res://tests/audio_management/audio_controller/loop.tres"

var _helper := TestHelper.new(true)
var _controller := SCENE.instantiate() as AudioController


## 実際の読み込み速度に依存せず、古い要求を後から完了させる。
class DelayedController extends AudioController:
	signal resume_load

	## [param path]: 待機後に読み込む音声のパス。
	func _load_async(path: String) -> AudioStream:
		await resume_load
		return load(path) as AudioStream


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_controller.max_sfx = 2
	root.add_child(_controller)
	await _test_music()
	await _test_sfx()
	_controller.free()
	await _test_pending()
	# 停止した再生データがオーディオスレッドで回収されるまで待つ。
	await create_timer(0.3).timeout
	await _helper.finish(self, "AudioController")


func _test_music() -> void:
	_helper.change_test_name("パス再生と切り替え")
	var music := AudioCue.new()
	music.audio_reference = PATH
	_helper.assert_true(await _controller.play_async(music), "未ロードのBGMを再生できる")
	var invalid := AudioCue.new()
	invalid.audio_reference = "res://audio_management/audio_controller.tscn"
	_helper.assert_false(await _controller.play_async(invalid), "音声以外は拒否する")
	invalid.audio_reference = "res://missing.wav"
	_helper.assert_false(await _controller.play_async(invalid), "存在しない音声は失敗する")
	_helper.assert_true(_controller.is_playing(music), "失敗しても前の曲を維持する")

	var next := AudioCue.new()
	_helper.assert_false(await _controller.play_async(next), "参照なしは拒否する")
	next.audio_reference = PATH
	next.audio_stream = load(PATH)
	_helper.assert_false(await _controller.play_async(next), "二重指定は拒否する")
	next.audio_reference = ""
	_helper.assert_true(await _controller.play_async(next), "直接参照のBGMに切り替える")
	_helper.assert_false(_controller.is_playing(music), "以前のCueは停止する")
	_controller.stop(next)
	_helper.assert_false(_controller.is_playing(next), "指定したBGMを停止する")


func _test_sfx() -> void:
	_helper.change_test_name("キャッシュ共有と効果音の重複")
	var cue := AudioCue.new()
	cue.audio_type = AudioCue.AudioType.SFX
	cue.audio_reference = PATH
	var alias_cue := AudioCue.new()
	alias_cue.audio_reference = "uid://djbjhm37jdk4n"
	_helper.assert_true(await _controller.cache_async(alias_cue), "UIDから事前ロードする")
	_helper.assert_true(_controller.is_cached(cue), "別のCueからパスで共有できる")
	_controller.play_async(cue)
	_helper.assert_true(_controller.is_playing(cue), "キャッシュから即時再生する")
	_helper.assert_true(await _controller.play_async(cue), "同じ効果音を重ねる")
	_helper.assert_false(await _controller.play_async(cue), "上限を超える要求を見送る")
	_controller.release_cache(alias_cue)
	_helper.assert_false(_controller.is_cached(cue), "共有キャッシュを解除する")
	_helper.assert_true(_controller.is_playing(cue), "解除後も再生を維持する")
	_controller.stop(cue)
	_helper.assert_false(_controller.is_playing(cue), "重複分も停止する")

	var short := AudioCue.new()
	short.audio_type = AudioCue.AudioType.SFX
	var audio := AudioStreamWAV.new()
	audio.data = PackedByteArray([0, 0, 0, 0])
	short.audio_stream = audio
	_controller.play_async(cue)
	_controller.play_async(short)
	_helper.assert_true(_controller.is_playing(short), "異なる効果音も重ねられる")
	await create_timer(0.3).timeout
	_helper.assert_false(_controller.is_playing(short), "短い音声は自然終了する")
	_helper.assert_true(await _controller.play_async(cue), "自然終了した枠を再利用できる")
	_controller.stop_all()
	_helper.assert_false(_controller.is_playing(cue), "すべて停止する")


func _test_pending() -> void:
	_helper.change_test_name("読み込み中の割り込み")
	var controller := DelayedController.new()
	var player := AudioStreamPlayer.new()
	player.name = "MusicPlayer"
	controller.add_child(player)
	root.add_child(controller)
	var pending := AudioCue.new()
	pending.audio_reference = PATH
	var music := AudioCue.new()
	music.audio_stream = load(PATH)
	controller.play_async(pending)
	controller.play_async(music)
	controller.resume_load.emit()
	_helper.assert_true(controller.is_playing(music), "古い要求は新しい曲を上書きしない")
	controller.play_async(pending)
	controller.play_async(music)
	controller.resume_load.emit()
	_helper.assert_true(controller.is_playing(music), "現在の曲の再指定で切り替えを取り消す")
	controller.play_async(pending)
	controller.stop(pending)
	controller.resume_load.emit()
	_helper.assert_true(controller.is_playing(music), "切り替えを止めても元の曲は続く")
	pending.audio_type = AudioCue.AudioType.SFX
	controller.play_async(pending)
	controller.stop_all()
	controller.resume_load.emit()
	_helper.assert_false(controller.is_playing(pending), "全停止後に効果音が鳴らない")
	controller.free()
