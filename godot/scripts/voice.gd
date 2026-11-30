class_name VoiceCommands
extends Node
## Tiny trained word spotter for short commands ("fire", "ice"), all in GDScript:
##   microphone -> spectrum analyser -> 12 log-spaced band energies at 50 Hz
##   -> voice activity detection -> utterance -> DTW match against templates.
## The player trains it once (say each word 3x); templates are saved in
## user://voice.cfg. No speech engine, works for any voice or accent.
##
## Needs project setting audio/driver/enable_input = true. On Windows, the mic
## used is the default recording device (for the Frame over Steam Link, pick its
## microphone as the Windows default, or set `input_device` in user://voice.cfg).

signal heard(word: String, confidence: float)
signal rejected(reason: String)
signal utterance_captured(features: Array)

const CFG_PATH := "user://voice.cfg"
const BAND_EDGES := [100.0, 200.0, 350.0, 550.0, 800.0, 1150.0, 1600.0, 2200.0, 3000.0, 4000.0, 5300.0, 7000.0, 9000.0]
const FRAME_DT := 0.02
const START_DB := 14.0      # above noise floor to start an utterance
const STOP_DB := 8.0
const HANG := 0.22          # seconds of quiet that ends an utterance
const MIN_LEN := 0.15
const MAX_LEN := 1.4
const MAX_FRAMES := 32      # utterances are resampled to at most this many frames for DTW

var templates := {}         # word -> Array of utterances (Array[PackedFloat32Array])
var accept_threshold := 0.0
var level_db := -100.0      # current mic level (for UI meters)
var noise_db := -60.0
var listening := false
var training_word := ""     # when set, utterances become templates instead of commands

var _bus := -1
var _player: AudioStreamPlayer
var _analyzer: AudioEffectSpectrumAnalyzerInstance
var _acc := 0.0
var _speaking := false
var _quiet := 0.0
var _frames: Array = []
var _preroll: Array = []
var _signal_seen := false


func _ready() -> void:
	_load()


func start() -> void:
	if listening:
		return
	if not ProjectSettings.get_setting("audio/driver/enable_input", false):
		push_error("[voice] audio/driver/enable_input is off; the microphone can't be used")
		return
	var devices := AudioServer.get_input_device_list()
	print("[voice] input devices: ", devices, " | using: ", AudioServer.input_device)
	_bus = AudioServer.get_bus_index("VoiceMic")
	if _bus == -1:
		_bus = AudioServer.bus_count
		AudioServer.add_bus(_bus)
		AudioServer.set_bus_name(_bus, "VoiceMic")
		var an := AudioEffectSpectrumAnalyzer.new()
		an.buffer_length = 0.1
		an.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_1024
		AudioServer.add_bus_effect(_bus, an, 0)
		var mute := AudioEffectAmplify.new()
		mute.volume_db = -80.0  # analyse the mic, but don't play it back
		AudioServer.add_bus_effect(_bus, mute, 1)
		AudioServer.set_bus_send(_bus, "Master")
	_analyzer = AudioServer.get_bus_effect_instance(_bus, 0) as AudioEffectSpectrumAnalyzerInstance
	_player = AudioStreamPlayer.new()
	_player.stream = AudioStreamMicrophone.new()
	_player.bus = "VoiceMic"
	add_child(_player)
	_player.play()
	listening = true
	print("[voice] listening. trained words: ", templates.keys())


func stop() -> void:
	listening = false
	if _player:
		_player.stop()
		_player.queue_free()
		_player = null


func is_trained() -> bool:
	return templates.get("fire", []).size() >= 2 and templates.get("ice", []).size() >= 2


func mic_has_signal() -> bool:
	return _signal_seen


func _process(delta: float) -> void:
	if not listening or _analyzer == null:
		return
	_acc += delta
	while _acc >= FRAME_DT:
		_acc -= FRAME_DT
		_frame()


func _frame() -> void:
	var feat := PackedFloat32Array()
	feat.resize(BAND_EDGES.size() - 1)
	var total := 0.0
	for i in BAND_EDGES.size() - 1:
		var m := _analyzer.get_magnitude_for_frequency_range(BAND_EDGES[i], BAND_EDGES[i + 1])
		var e := (m.x + m.y) * 0.5
		total += e
		feat[i] = log(e + 1e-7) / log(10.0)
	level_db = 20.0 * log(total + 1e-9) / log(10.0)
	if level_db > -90.0:
		_signal_seen = true

	if not _speaking:
		# Track the noise floor: drop fast, rise slowly.
		noise_db = level_db if level_db < noise_db else lerpf(noise_db, level_db, 0.01)
		_preroll.append(feat)
		if _preroll.size() > 5:
			_preroll.pop_front()
		if level_db > noise_db + START_DB:
			_speaking = true
			_quiet = 0.0
			_frames = _preroll.duplicate()
	else:
		_frames.append(feat)
		_quiet = _quiet + FRAME_DT if level_db < noise_db + STOP_DB else 0.0
		var length := _frames.size() * FRAME_DT
		if _quiet >= HANG or length > MAX_LEN + HANG:
			_speaking = false
			_preroll.clear()
			var trimmed := _frames.slice(0, maxi(1, _frames.size() - int(HANG / FRAME_DT) + 2))
			_frames = []
			var dur := trimmed.size() * FRAME_DT
			if dur < MIN_LEN:
				return
			if dur > MAX_LEN:
				rejected.emit("too long")
				return
			_on_utterance(normalize(trimmed))


func _on_utterance(seq: Array) -> void:
	utterance_captured.emit(seq)
	if training_word != "":
		add_template(training_word, seq)
		return
	var r := classify(seq)
	if r.word != "":
		print("[voice] heard %s (dist %.2f, margin %.2f)" % [r.word, r.dist, r.margin])
		heard.emit(r.word, r.confidence)
	else:
		print("[voice] rejected (%s)" % r.reason)
		rejected.emit(r.reason)


# ---------------------------------------------------------------- templates

func add_template(word: String, seq: Array) -> void:
	if not templates.has(word):
		templates[word] = []
	templates[word].append(seq)
	if templates[word].size() > 5:
		templates[word].pop_front()
	_update_threshold()
	_save()
	print("[voice] template for '%s' (%d total)" % [word, templates[word].size()])


func clear_templates() -> void:
	templates = {}
	accept_threshold = 0.0
	_save()


func _update_threshold() -> void:
	# Typical distance between two recordings of the same word sets the bar.
	var ds: Array = []
	for w in templates:
		var list: Array = templates[w]
		for i in list.size():
			for j in range(i + 1, list.size()):
				ds.append(dtw(list[i], list[j]))
	if ds.is_empty():
		accept_threshold = 0.0
		return
	ds.sort()
	accept_threshold = ds[ds.size() / 2] * 2.2


## Returns {word, dist, margin, confidence, reason}.
func classify(seq: Array) -> Dictionary:
	if not is_trained():
		return _heuristic(seq)
	var best := {}
	for w in templates:
		var d := INF
		for tpl in templates[w]:
			d = minf(d, dtw(seq, tpl))
		best[w] = d
	var words := best.keys()
	words.sort_custom(func(a, b): return best[a] < best[b])
	var w0: String = words[0]
	var d0: float = best[w0]
	var d1: float = best[words[1]] if words.size() > 1 else INF
	var margin := d0 / maxf(d1, 1e-6)
	if accept_threshold > 0.0 and d0 > accept_threshold:
		return {"word": "", "dist": d0, "margin": margin, "confidence": 0.0, "reason": "didn't sound like a command (%.2f > %.2f)" % [d0, accept_threshold]}
	if margin > 0.9:
		return {"word": "", "dist": d0, "margin": margin, "confidence": 0.0, "reason": "unsure between words"}
	return {"word": w0, "dist": d0, "margin": margin, "confidence": clampf(1.0 - margin, 0.0, 1.0), "reason": ""}


## Untrained fallback: "ice" ends in a strong hiss (s), "fire" doesn't.
func _heuristic(seq: Array) -> Dictionary:
	var n := seq.size()
	if n < 4:
		return {"word": "", "dist": 0.0, "margin": 1.0, "confidence": 0.0, "reason": "too short"}
	var tail := 0.0
	var head := 0.0
	var k := maxi(1, n / 3)
	for i in k:
		head += _hiss(seq[i])
		tail += _hiss(seq[n - 1 - i])
	var word := "ice" if tail - head > 0.6 * k else "fire"
	return {"word": word, "dist": 0.0, "margin": 0.5, "confidence": 0.3, "reason": ""}


static func _hiss(f: PackedFloat32Array) -> float:
	# High bands (4-9 kHz) relative to low/mid bands, in log units.
	return (f[9] + f[10] + f[11]) / 3.0 - (f[2] + f[3] + f[4]) / 3.0


# ---------------------------------------------------------------- features / DTW

## Per-utterance mean removal (cancels mic gain and colouring), then resample.
static func normalize(frames: Array) -> Array:
	var dims: int = frames[0].size()
	var mean := PackedFloat32Array()
	mean.resize(dims)
	for f in frames:
		for d in dims:
			mean[d] += f[d]
	for d in dims:
		mean[d] /= frames.size()
	var out: Array = []
	for f in frames:
		var g := PackedFloat32Array()
		g.resize(dims)
		for d in dims:
			g[d] = f[d] - mean[d]
		out.append(g)
	return resample(out, MAX_FRAMES)


static func resample(seq: Array, max_frames: int) -> Array:
	if seq.size() <= max_frames:
		return seq
	var out: Array = []
	var step := float(seq.size()) / max_frames
	for i in max_frames:
		out.append(seq[mini(seq.size() - 1, int(i * step))])
	return out


static func dtw(a: Array, b: Array) -> float:
	var n := a.size()
	var m := b.size()
	if n == 0 or m == 0:
		return INF
	var prev := PackedFloat32Array()
	prev.resize(m + 1)
	prev.fill(INF)
	prev[0] = 0.0
	var cur := PackedFloat32Array()
	cur.resize(m + 1)
	for i in range(1, n + 1):
		cur.fill(INF)
		var fa: PackedFloat32Array = a[i - 1]
		for j in range(1, m + 1):
			var fb: PackedFloat32Array = b[j - 1]
			var cost := 0.0
			for d in fa.size():
				var diff := fa[d] - fb[d]
				cost += diff * diff
			cost = sqrt(cost)
			cur[j] = cost + minf(prev[j], minf(cur[j - 1], prev[j - 1]))
		var tmp := prev
		prev = cur
		cur = tmp
	return prev[m] / float(n + m)


# ---------------------------------------------------------------- persistence

func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CFG_PATH)
	cfg.set_value("voice", "templates", templates)
	cfg.save(CFG_PATH)


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		return
	templates = cfg.get_value("voice", "templates", {})
	var dev: String = cfg.get_value("voice", "input_device", "")
	if dev != "" and dev in AudioServer.get_input_device_list():
		AudioServer.input_device = dev
		print("[voice] input device from voice.cfg: ", dev)
	_update_threshold()
