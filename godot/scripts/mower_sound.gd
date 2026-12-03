class_name MowerSound
extends AudioStreamPlayer
## Continuous synthesized push-mower buzz (Lane Racer level 3). Same controls
## as EngineSound: set `rpm` (1000..9000 = how fast the cat is going) and
## `throttle` every frame; `level` fades it out.

const RATE := 22050.0
var rpm := 1000.0
var throttle := 0.0
var level := 1.0
var cut := 0.0        # 1 while the blades are in fresh catnip: a soft, steady "shhh" on top of the buzz
var _cut := 0.0
var _clp := 0.0
var _chp := 0.0
var _flut := 0.0
var _pb: AudioStreamGeneratorPlayback
var _ph := 0.0        # the little two-stroke engine
var _putt := 0.0      # its uneven idle
var _lp := 0.0        # blades through the nip: filtered noise
var _f := 60.0


func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.1
	stream = gen
	volume_db = -11.0
	play()
	_pb = get_stream_playback()


func _process(_delta: float) -> void:
	if _pb == null:
		return
	var n := _pb.get_frames_available()
	var k := clampf((rpm - 1000.0) / 8000.0, 0.0, 1.0)
	var target := 52.0 + 96.0 * k + 8.0 * throttle
	var gain := (0.16 + 0.2 * k) * level
	for i in n:
		_f += (target - _f) * 0.0004
		_ph = fmod(_ph + _f / RATE, 1.0)
		_putt = fmod(_putt + _f * 0.25 / RATE, 1.0)
		# A soft buzz: rounded pulse plus its octave, lumpy at idle and smooth when it revs.
		var buzz := sin(_ph * TAU) * 0.6 + (1.0 if _ph < 0.32 else -0.5) * 0.28 + sin(_ph * TAU * 2.0) * 0.2
		buzz *= 1.0 - (0.45 - 0.35 * k) * (1.0 if _putt < 0.5 else 0.0)
		_lp += ((randf() * 2.0 - 1.0) - _lp) * (0.25 + 0.3 * k)
		# Cutting: band-passed noise with a quick, shallow flutter (the blades), fading in and out over 60 ms.
		_cut += (cut - _cut) * 0.0008
		_flut = fmod(_flut + 23.0 / RATE, 1.0)
		var white := randf() * 2.0 - 1.0
		_clp += (white - _clp) * 0.32
		_chp += (_clp - _chp) * 0.05
		var shh := (_clp - _chp) * (0.78 + 0.22 * sin(_flut * TAU)) * _cut * 0.5 * level
		var s := (buzz * 0.55 + _lp * (0.1 + 0.3 * k * throttle)) * gain + shh
		_pb.push_frame(Vector2(s, s))
