class_name EdmSynth
extends RefCounted
## Renders an original 4-bar, 128 BPM, A-minor EDM loop as separate stems
## (AudioStreamWAV, looping) plus one-shot effects. Everything is synthesized
## here: no audio files. Takes about a second; run it on a worker thread.
##
## Stems (in order): kick, bass, perc, lead, chords, drop (supersaw hook).
## Progression: Am - F - C - G, one chord per bar.

const RATE := 32000
const BPM := 128.0
const BEAT := 60.0 / BPM
const BARS := 4
const STEM_NAMES := ["kick", "bass", "perc", "lead", "chords", "drop"]
const CHORDS := [[57, 60, 64], [57, 60, 65], [55, 60, 64], [55, 59, 62]]   # Am, F, C, G (MIDI)
const ROOTS := [33, 29, 36, 31]                                             # bass roots

static var _seed := 12345


static func midi(n: float) -> float:
	return 440.0 * pow(2.0, (n - 69.0) / 12.0)


static func _noise() -> float:
	# Small deterministic LCG so every render sounds the same.
	_seed = (_seed * 1103515245 + 12345) & 0x7fffffff
	return float(_seed) / 1073741824.0 - 1.0


static func loop_samples() -> int:
	return int(round(BEAT * 4.0 * BARS * RATE))


## Returns {"stems": [AudioStreamWAV...], "shots": {name: AudioStreamWAV}, "ms": int}
static func render_all() -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var n := loop_samples()
	var stems := []
	for fn in [_kick, _bass, _perc, _lead, _chords, _drop]:
		var buf := PackedFloat32Array()
		buf.resize(n)
		fn.call(buf)
		stems.append(_to_wav(buf, true))
	var shots := {"crash": _to_wav(_crash(), false), "riser": _to_wav(_riser(), false), "impact": _to_wav(_impact(), false)}
	for c in CHORDS.size():
		shots["stab%d" % c] = _to_wav(_stab(c), false)
	return {"stems": stems, "shots": shots, "ms": Time.get_ticks_msec() - t0}


static func _to_wav(buf: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(tanh(buf[i] * 1.1) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	return w


static func _beat_samples() -> float:
	return BEAT * RATE


## Sidechain "pump": ducks right after each kick, then swells back.
static func _pump(i: int) -> float:
	var tb := fmod(float(i) / RATE, BEAT) / BEAT
	return 0.3 + 0.7 * pow(minf(1.0, tb / 0.5), 0.8)


# ---------------------------------------------------------------- stems

static func _kick(buf: PackedFloat32Array) -> void:
	var n := buf.size()
	var bs := _beat_samples()
	for b in BARS * 4:
		var start := int(b * bs)
		var ph := 0.0
		for i in int(0.32 * RATE):
			var t := float(i) / RATE
			var f := 46.0 + 120.0 * exp(-t * 32.0)
			ph += TAU * f / RATE
			var v := sin(ph) * exp(-t * 7.5) * 0.95 + _noise() * exp(-t * 400.0) * 0.25
			buf[(start + i) % n] += v


static func _bass(buf: PackedFloat32Array) -> void:
	var n := buf.size()
	var bs := _beat_samples()
	for b in BARS * 4:
		var bar := b / 4
		var f := midi(ROOTS[bar] + 12)
		var hits := [0.5]
		if b % 2 == 1:
			hits.append(0.75)
		for h in hits:
			var start := int((b + h) * bs)
			var ph1 := 0.0
			var ph2 := 0.0
			var lp := 0.0
			var lp2 := 0.0
			for i in int(0.19 * RATE):
				var t := float(i) / RATE
				ph1 = fmod(ph1 + f / RATE, 1.0)
				ph2 = fmod(ph2 + f * 1.006 / RATE, 1.0)
				var x := (ph1 * 2.0 - 1.0) + (ph2 * 2.0 - 1.0)
				var a := 0.05 + 0.3 * exp(-t * 22.0)
				lp += (x - lp) * a
				lp2 += (lp - lp2) * a
				var env := minf(1.0, t * 300.0) * (1.0 if t < 0.15 else exp(-(t - 0.15) * 60.0))
				buf[(start + i) % n] += lp2 * env * 0.42


static func _perc(buf: PackedFloat32Array) -> void:
	var n := buf.size()
	var step := _beat_samples() / 4.0
	for s in BARS * 16:
		var start := int(s * step)
		var prev := 0.0
		var accent := 0.32 if s % 4 == 2 else (0.16 if s % 2 == 1 else 0.1)
		var open := s % 4 == 2
		var length := int((0.2 if open else 0.05) * RATE)
		for i in length:
			var t := float(i) / RATE
			var x := _noise()
			var hp := x - prev
			prev = x
			buf[(start + i) % n] += hp * accent * exp(-t * (14.0 if open else 90.0)) * 0.8
		# Clap on beats 2 and 4.
		if s % 16 == 4 or s % 16 == 12:
			var lp := 0.0
			for i in int(0.25 * RATE):
				var t := float(i) / RATE
				var x := _noise()
				lp += (x - lp) * 0.35
				var bursts := 0.0
				for k in 3:
					var tk := t - k * 0.011
					if tk >= 0.0:
						bursts += exp(-tk * 160.0)
				var env := bursts * 0.6 + exp(-t * 16.0) * 0.5
				buf[(start + i) % n] += (x - lp) * env * 0.42


static func _pluck(buf: PackedFloat32Array, start: int, f: float, amp: float, dur: float) -> void:
	var n := buf.size()
	var ph1 := 0.0
	var ph2 := 0.0
	var lp := 0.0
	for i in int(dur * RATE):
		var t := float(i) / RATE
		ph1 = fmod(ph1 + f / RATE, 1.0)
		ph2 = fmod(ph2 + f * 1.004 / RATE, 1.0)
		var x := (ph1 * 2.0 - 1.0) * 0.6 + (1.0 if ph2 < 0.5 else -1.0) * 0.4
		lp += (x - lp) * (0.1 + 0.5 * exp(-t * 25.0))
		buf[(start + i) % n] += lp * exp(-t * 13.0) * amp


static func _lead(buf: PackedFloat32Array) -> void:
	var step := _beat_samples() / 4.0
	var pattern := [0, 1, 2, 3, 2, 1, 2, 3, 0, 2, 3, 2, 1, 2, 3, 1]
	for s in BARS * 16:
		var chord: Array = CHORDS[s / 16]
		var tones := [chord[0], chord[1], chord[2], chord[0] + 12]
		var f := midi(tones[pattern[s % 16]] + 12)
		var start := int(s * step)
		_pluck(buf, start, f, 0.32, 0.24)
		_pluck(buf, start + int(step * 3.0), f, 0.11, 0.24)    # echo, 3 sixteenths later


static func _chords(buf: PackedFloat32Array) -> void:
	var bar_len := int(_beat_samples() * 4.0)
	for bar in BARS:
		var notes: Array = CHORDS[bar]
		var oscs := []
		for nn in notes:
			for d in [-0.003, 0.003]:
				oscs.append(midi(nn) * (1.0 + d))
		var phs := PackedFloat32Array()
		phs.resize(oscs.size())
		var lp := 0.0
		for i in bar_len:
			var x := 0.0
			for o in oscs.size():
				phs[o] = fmod(phs[o] + oscs[o] / RATE, 1.0)
				x += phs[o] * 2.0 - 1.0
			lp += (x - lp) * 0.08
			var t := float(i) / RATE
			var env := minf(1.0, t / 0.06)
			buf[bar * bar_len + i] += lp * env * _pump(bar * bar_len + i) * 0.11


static func _drop(buf: PackedFloat32Array) -> void:
	# Supersaw hook in eighth notes over the chords.
	var eighth := _beat_samples() / 2.0
	var hook := [2, 3, 1, 2, 0, 2, 3, 1]
	var n := buf.size()
	for e in BARS * 8:
		var chord: Array = CHORDS[e / 8]
		var tones := [chord[0], chord[1], chord[2], chord[0] + 12]
		var f := midi(tones[hook[e % 8]] + 12)
		var start := int(e * eighth)
		var phs := [0.0, 0.31, 0.57, 0.13, 0.79]
		var det := [1.0, 1.006, 0.994, 1.012, 0.988]
		var lp := 0.0
		for i in int(eighth * 0.95):
			var x := 0.0
			for o in 5:
				phs[o] = fmod(phs[o] + f * det[o] / RATE, 1.0)
				x += phs[o] * 2.0 - 1.0
			lp += (x - lp) * 0.3
			var t := float(i) / RATE
			var env := minf(1.0, t * 200.0) * (1.0 - float(i) / (eighth * 0.95)) ** 0.5
			var idx := (start + i) % n
			buf[idx] += lp * env * _pump(idx) * 0.12


# ---------------------------------------------------------------- one-shots

static func _stab(c: int) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	var len := int(0.32 * RATE)
	buf.resize(len)
	var notes: Array = CHORDS[c]
	for nn in notes + [notes[0] + 12]:
		for d in [-0.004, 0.0, 0.004]:
			var f: float = midi(nn + 12) * (1.0 + d)
			var ph := randf()
			for i in len:
				ph = fmod(ph + f / RATE, 1.0)
				var t := float(i) / RATE
				buf[i] += (ph * 2.0 - 1.0) * exp(-t * 9.0) * 0.08
	return buf


static func _crash() -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(int(1.8 * RATE))
	var prev := 0.0
	for i in buf.size():
		var t := float(i) / RATE
		var x := _noise()
		buf[i] = (x - prev) * exp(-t * 2.4) * 0.35
		prev = x
	return buf


static func _riser() -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	var len := int(BEAT * 8.0 * RATE)
	buf.resize(len)
	var lp := 0.0
	var ph := 0.0
	for i in len:
		var p := float(i) / len
		var x := _noise()
		lp += (x - lp) * (0.02 + 0.6 * p * p)
		ph += TAU * (200.0 + 1800.0 * p * p) / RATE
		buf[i] = (lp * 0.5 + sin(ph) * 0.15) * p * p * 0.7
	return buf


static func _impact() -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(int(1.4 * RATE))
	var ph := 0.0
	var lp := 0.0
	for i in buf.size():
		var t := float(i) / RATE
		ph += TAU * (30.0 + 70.0 * exp(-t * 6.0)) / RATE
		var x := _noise()
		lp += (x - lp) * 0.05
		buf[i] = sin(ph) * exp(-t * 2.5) * 0.9 + lp * exp(-t * 4.0) * 0.6
	return buf
