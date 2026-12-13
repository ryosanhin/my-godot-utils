extends Resource
class_name AudioCue

enum AudioType {
	MUSIC,
	SFX,
}

@export var audio_type: AudioType = AudioType.MUSIC
@export var audio_reference‎: AudioStream
@export_range(0.0, 1.0, 0.01) var volume: float = 1.0
