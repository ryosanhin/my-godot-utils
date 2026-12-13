class_name AudioCue
extends Resource
## 利用側が保持する再生設定。音声の参照は片方だけ指定する。

enum AudioType {
	MUSIC,
	SFX,
}

@export var audio_type: AudioType = AudioType.MUSIC
## この設定と一緒に読み込む音声。
@export var audio_stream: AudioStream
## 必要なときに読み込む音声のパスまたはUID。
@export_file("*.wav", "*.ogg", "*.mp3", "*.tres", "*.res") var audio_reference: String
## 音声ごとの線形音量。
@export_range(0.0, 1.0, 0.01) var volume: float = 1.0


## 直接参照とパスのどちらか一方だけが設定されているか。
func has_valid_reference() -> bool:
	if audio_stream != null:
		return audio_reference.is_empty()
	return not audio_reference.is_empty()
