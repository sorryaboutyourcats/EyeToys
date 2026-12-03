class_name WaterSound
extends AudioStreamPlayer
## Continuous synthesized swimming / flowing-water sound (Lane Racer level 2).
## Same controls as EngineSound: set `rpm` (1000..9000 = how hard the fish is
## swimming) and `throttle` every frame; `level` fades it out.

const RATE := 22050.0
var rpm := 1000.0
var throttle := 0.0
var level := 1.0
var _pb: AudioStreamGeneratorPlayback
var _lp := 0.0        # low-passed noise: the body of the water
var _bp := 0.0
var _beat := 0.0      # tail-beat phase
var _wob := 0.0


func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.1
	stream = gen
	volume_db = -17.0
	play()
	_pb = get_stream_playback()


func _process(_delta: float) -> void:
	if _pb == null:
		return
	var n := _pb.get_frames_available()
	var k := clampf((rpm - 1000.0) / 8000.0, 0.0, 1.0)      # 0 drifting .. 1 flat out
	var beat_hz := 1.0 + 1.1 * k                               # tail beats quicken only a little
	var cutoff := 0.02 + 0.03 * k + 0.008 * throttle           # faster = a slightly brighter rush (water, not an engine)
	var gain := (0.11 + 0.09 * k) * level
	for i in n:
		_beat = fmod(_beat + beat_hz / RATE, 1.0)
		_wob = fmod(_wob + 0.31 / RATE, 1.0)
		var white := randf() * 2.0 - 1.0
		_lp += (white - _lp) * cutoff
		_bp += (_lp - _bp) * 0.004
		var rush := (_lp - _bp) * 3.2
		# Each tail beat is a soft swell in the rush; a slow wobble keeps it alive.
		var swell := 0.62 + 0.38 * pow(0.5 + 0.5 * sin(_beat * TAU), 2.0) * (0.4 + 0.6 * throttle)
		var s := rush * swell * (0.85 + 0.15 * sin(_wob * TAU)) * gain
		_pb.push_frame(Vector2(s, s))
