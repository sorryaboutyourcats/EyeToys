class_name Sfx
extends Node
## Tiny synthesized sound effects. No audio assets needed.

const RATE := 22050
var _cache := {}
var _players: Array[AudioStreamPlayer] = []
var _warm: Array = []      # notes still to render (prewarm)


func _ready() -> void:
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.volume_db = -6.0
		add_child(p)
		_players.append(p)


## Every sound there is. prewarm() renders them ahead of time (one note per frame), because rendering a
## note takes 1-20 ms: done on first use in the middle of a game, that is a visible skipped frame.
const ALL := ["pop", "tick", "blink", "bad", "start", "end", "honk", "boing", "stretch", "bell", "horn", "jump", "land", "temple", "gong", "bloop", "leap", "splash", "thud", "bikebell", "meow", "mrrp", "yowl", "chime", "quack", "sparkle", "purrzoom", "nip", "boom", "hop", "thump", "win"]

func play(sound: String, n := 1.0) -> void:
	for note in _notes_for(sound, n):
		_play_note(note)


## Queue every sound (and every pitch of "pop") for rendering in the background, a note per frame.
func prewarm() -> void:
	for s: String in ALL:
		for n in (range(1, 13) if s == "pop" else [1]):
			for note: Array in _notes_for(s, n):
				if not _cache.has(str(note.slice(0, 5))):
					_warm.append(note)


func _process(_delta: float) -> void:
	if _warm.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	while not _warm.is_empty() and Time.get_ticks_usec() - t0 < 2000:      # at most about one note (2 ms budget) a frame
		var note: Array = _warm.pop_back()
		var key := str(note.slice(0, 5))
		if not _cache.has(key):
			_cache[key] = _tone(note[0], note[1], note[2], note[3], note[4])


## True once nothing is left to render (games can wait for this before the action starts).
func warm() -> bool:
	return _warm.is_empty()


func _notes_for(sound: String, n := 1.0) -> Array:
	# Each note: [from Hz, to Hz, seconds, wave, gain, delay]
	var notes: Array = []
	match sound:
		"pop": notes = [[500.0 + minf(n, 12.0) * 60.0, 1400.0, 0.09, "tri", 0.5, 0.0]]
		"tick": notes = [[900.0, 900.0, 0.05, "sine", 0.3, 0.0]]
		"blink": notes = [[1500.0, 600.0, 0.15, "sine", 0.3, 0.0]]
		"bad": notes = [[220.0, 70.0, 0.4, "square", 0.25, 0.0]]
		"start": notes = [[523.0, 523.0, 0.12, "tri", 0.4, 0.0], [659.0, 659.0, 0.12, "tri", 0.4, 0.08], [784.0, 784.0, 0.12, "tri", 0.4, 0.16]]
		"end": notes = [[523.0, 523.0, 0.2, "tri", 0.4, 0.0], [392.0, 392.0, 0.2, "tri", 0.4, 0.15]]
		"honk": notes = [[330.0, 290.0, 0.18, "square", 0.25, 0.0], [330.0, 290.0, 0.12, "square", 0.2, 0.2]]
		"boing": notes = [[140.0, 520.0, 0.12, "sine", 0.5, 0.0], [520.0, 260.0, 0.2, "sine", 0.4, 0.12], [260.0, 380.0, 0.15, "sine", 0.3, 0.32]]
		"stretch": notes = [[200.0, 140.0, 0.25, "tri", 0.3, 0.0]]
		"bell": notes = [[1320.0, 1320.0, 0.3, "sine", 0.22, 0.0], [1980.0, 1980.0, 0.22, "sine", 0.1, 0.0]]
		"horn": notes = [[277.0, 277.0, 1.1, "square", 0.11, 0.0], [370.0, 370.0, 1.1, "square", 0.11, 0.0], [466.0, 466.0, 1.1, "tri", 0.2, 0.0]]
		"jump": notes = [[180.0, 900.0, 0.45, "tri", 0.4, 0.0], [360.0, 1500.0, 0.4, "sine", 0.25, 0.05]]
		"land": notes = [[130.0, 45.0, 0.3, "square", 0.3, 0.0], [300.0, 120.0, 0.2, "tri", 0.3, 0.05]]
		# Koi River: temple bell, gong, a watery "bloop", splashes.
		"temple": notes = [[392.0, 390.0, 1.3, "sine", 0.22, 0.0], [1046.0, 1040.0, 0.7, "sine", 0.07, 0.0], [1571.0, 1565.0, 0.35, "sine", 0.04, 0.0]]
		"gong": notes = [[110.0, 104.0, 1.6, "sine", 0.3, 0.0], [164.0, 158.0, 1.3, "tri", 0.14, 0.0], [287.0, 280.0, 0.8, "sine", 0.07, 0.0]]
		"bloop": notes = [[260.0, 880.0, 0.11, "sine", 0.45, 0.0], [520.0, 1250.0, 0.09, "sine", 0.3, 0.1]]
		"leap": notes = [[300.0, 1200.0, 0.3, "sine", 0.35, 0.0], [2400.0, 500.0, 0.25, "tri", 0.1, 0.02]]
		"splash": notes = [[900.0, 160.0, 0.28, "tri", 0.3, 0.0], [1700.0, 300.0, 0.2, "sine", 0.15, 0.03], [260.0, 520.0, 0.12, "sine", 0.25, 0.22]]
		"thud": notes = [[180.0, 70.0, 0.3, "sine", 0.45, 0.0], [700.0, 200.0, 0.1, "tri", 0.15, 0.0]]
		# Catnip meadow: bicycle bell, mrrp / meow / yowl, wind chime, duck, zoomies sparkle.
		"bikebell": notes = [[2093.0, 2080.0, 0.35, "sine", 0.26, 0.0], [3140.0, 3120.0, 0.2, "sine", 0.1, 0.0], [2093.0, 2080.0, 0.45, "sine", 0.26, 0.16], [3140.0, 3120.0, 0.25, "sine", 0.1, 0.16]]
		"meow": notes = [[520.0, 760.0, 0.16, "tri", 0.22, 0.0], [760.0, 470.0, 0.34, "tri", 0.2, 0.14]]
		"mrrp": notes = [[420.0, 700.0, 0.2, "tri", 0.3, 0.0]]
		"yowl": notes = [[680.0, 300.0, 0.42, "tri", 0.3, 0.0], [240.0, 90.0, 0.25, "sine", 0.3, 0.0]]
		"chime": notes = [[1175.0, 1172.0, 0.7, "sine", 0.14, 0.0], [1568.0, 1564.0, 0.6, "sine", 0.1, 0.12]]
		"quack": notes = [[640.0, 420.0, 0.13, "square", 0.1, 0.0], [600.0, 380.0, 0.16, "square", 0.1, 0.2], [1280.0, 840.0, 0.13, "tri", 0.1, 0.0], [1200.0, 760.0, 0.16, "tri", 0.1, 0.2]]
		"sparkle": notes = [[1319.0, 1319.0, 0.12, "sine", 0.22, 0.0], [1661.0, 1661.0, 0.12, "sine", 0.22, 0.06], [1976.0, 1976.0, 0.12, "sine", 0.22, 0.12], [2637.0, 2637.0, 0.3, "sine", 0.2, 0.18]]
		"purrzoom": notes = [[110.0, 300.0, 0.7, "square", 0.1, 0.0], [220.0, 760.0, 0.55, "tri", 0.26, 0.0], [660.0, 1500.0, 0.4, "sine", 0.12, 0.08]]
		"nip": notes = [[1568.0, 1568.0, 0.1, "sine", 0.12, 0.0], [2093.0, 2093.0, 0.14, "sine", 0.1, 0.07]]
		"boom": notes = [[60.0, 28.0, 0.9, "sine", 0.6, 0.0], [140.0, 36.0, 0.7, "square", 0.3, 0.0], [420.0, 60.0, 0.45, "tri", 0.3, 0.0], [900.0, 90.0, 0.25, "square", 0.12, 0.0]]
		"hop": notes = [[260.0, 880.0, 0.3, "tri", 0.3, 0.0]]
		"thump": notes = [[150.0, 60.0, 0.22, "sine", 0.4, 0.0], [500.0, 200.0, 0.08, "tri", 0.12, 0.0]]
		"win": notes = [[523.0, 523.0, 0.18, "tri", 0.4, 0.0], [659.0, 659.0, 0.18, "tri", 0.4, 0.1], [784.0, 784.0, 0.18, "tri", 0.4, 0.2], [1047.0, 1047.0, 0.25, "tri", 0.4, 0.3]]
	return notes


func _play_note(note: Array) -> void:
	var key := str(note.slice(0, 5))
	if not _cache.has(key):
		var c0 := Time.get_ticks_usec()
		_cache[key] = _tone(note[0], note[1], note[2], note[3], note[4])
		RacerGeo.prof.append("sound built %.1f ms" % ((Time.get_ticks_usec() - c0) / 1000.0))
	if note[5] > 0.0:
		await get_tree().create_timer(note[5]).timeout
	for p in _players:
		if not p.playing:
			p.stream = _cache[key]
			p.play()
			return


func _tone(from_hz: float, to_hz: float, dur: float, wave: String, gain: float) -> AudioStreamWAV:
	var n := int(RATE * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / n
		phase += TAU * from_hz * pow(to_hz / from_hz, t) / RATE
		var cyc := fmod(phase / TAU, 1.0)
		var s: float
		match wave:
			"square": s = 1.0 if cyc < 0.5 else -1.0
			"tri": s = 4.0 * absf(cyc - 0.5) - 1.0
			_: s = sin(phase)
		var env := minf(1.0, t * 40.0) * pow(1.0 - t, 2.0)
		data.encode_s16(i * 2, int(clampf(s * env * gain, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
