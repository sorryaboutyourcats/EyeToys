class_name EngineSound
extends AudioStreamPlayer
## Continuous synthesized engine note. Set `rpm` and `throttle` every frame.

const RATE := 22050.0
var rpm := 1000.0
var throttle := 0.0
var level := 1.0
var _pb: AudioStreamGeneratorPlayback
var _ph := 0.0
var _ph2 := 0.0
var _lp := 0.0


func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.1
	stream = gen
	volume_db = -9.0
	play()
	_pb = get_stream_playback()


func _process(_delta: float) -> void:
	if _pb == null:
		return
	var n := _pb.get_frames_available()
	var f := rpm / 60.0 * 2.0          # firing frequency of a four-cylinder
	var drive := (0.35 + 0.65 * throttle) * level
	var cutoff := 0.12 + 0.3 * throttle
	for i in n:
		_ph = fmod(_ph + f / RATE, 1.0)
		_ph2 = fmod(_ph2 + f * 0.5 / RATE, 1.0)
		var x := (_ph * 2.0 - 1.0) * 0.6 + (1.0 if _ph2 < 0.5 else -1.0) * 0.3
		x += (randf() - 0.5) * 0.12 * throttle
		_lp += (x - _lp) * cutoff
		var s := _lp * drive * 0.3
		_pb.push_frame(Vector2(s, s))
