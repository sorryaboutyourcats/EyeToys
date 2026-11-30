# Unit tests for the parts that can be checked without a headset or microphone.
#   godot --headless --xr-mode off --path . --script res://tools/self_tests.gd
extends SceneTree

var failures := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		failures += 1


func _init() -> void:
	_test_calibration()
	_test_voice()
	print("failures: ", failures)
	quit(failures)


func _test_calibration() -> void:
	# Simulate a tracker that reads too high when looking up (pitch gain 1.2),
	# is offset by (+1.5, +2.0) degrees and slightly rotated, plus noise.
	seed(7)
	var pts: Array = []
	for p in [14.0, 0.0, -14.0]:
		for y in [-20.0, -10.0, 0.0, 10.0, 20.0]:
			var tgt := Vector2(y, p)
			var raw := Vector2(1.05 * y + 0.05 * p + 1.5, 0.03 * y + 1.2 * p + 2.0)
			raw += Vector2(randf_range(-0.4, 0.4), randf_range(-0.4, 0.4))
			pts.append({"raw": raw, "target": tgt})
	var r := CalibFit.fit(pts)
	print("  calibration: kind=%s before=%.2f after=%.2f coeffs=%s" % [r.kind, r.before, r.after, r.coeffs])
	check(r.ok and r.kind == "affine", "calibration fits an affine map")
	check(r.before > 2.0, "distortion is significant before calibration")
	check(r.after < 0.6, "calibration brings error under 0.6 deg")
	# Pure offset with too few points falls back to offset-only.
	var few: Array = [{"raw": Vector2(1, 2), "target": Vector2(0, 0)}, {"raw": Vector2(11, 2), "target": Vector2(10, 0)}, {"raw": Vector2(1, 12), "target": Vector2(0, 10)}]
	var r2 := CalibFit.fit(few)
	check(r2.kind == "offset" and r2.after < 0.01, "few points -> offset-only fit")
	# Round trip through Gaze's angle conversions.
	var g := Gaze.new()
	g.head_basis = Basis.from_euler(Vector3(0.2, 0.7, 0.0))
	var a := Vector2(12.0, -7.0)
	var back := g.to_head_angles(g.from_head_angles(a))
	check(back.distance_to(a) < 0.01, "head-angle conversion round-trips")
	g.free()


func _fake_word(word: String, frames: int, gain: float) -> Array:
	# 12 log-band energies per frame. "fire": soft f-hiss, then a vowel glide.
	# "ice": vowel first, then a strong high-frequency s-hiss at the end.
	var out: Array = []
	for i in frames:
		var u := float(i) / frames
		var f := PackedFloat32Array()
		f.resize(12)
		for b in 12:
			var e := -5.0
			if word == "fire":
				if u < 0.2:
					e = -3.2 if b >= 6 else -4.5
				else:
					var formant := lerpf(3.0, 6.0, u)
					e = -1.0 - 0.6 * absf(b - formant)
			else:
				if u < 0.65:
					var formant2 := lerpf(4.0, 7.0, u / 0.65)
					e = -1.0 - 0.6 * absf(b - formant2)
				else:
					e = -1.5 if b >= 8 else -4.5
			f[b] = e + gain + randf_range(-0.25, 0.25)
		out.append(f)
	return out


func _test_voice() -> void:
	seed(3)
	var v := VoiceCommands.new()
	v.templates = {}
	for w in ["fire", "ice"]:
		for k in 3:
			v.templates.get_or_add(w, []).append(VoiceCommands.normalize(_fake_word(w, randi_range(18, 35), randf_range(-1, 1))))
	v._update_threshold()
	var correct := 0
	var total := 0
	var t0 := Time.get_ticks_usec()
	for w in ["fire", "ice"]:
		for k in 10:
			var seq := VoiceCommands.normalize(_fake_word(w, randi_range(14, 45), randf_range(-1.5, 1.5)))
			var r := v.classify(seq)
			total += 1
			if r.word == w:
				correct += 1
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / total
	print("  voice: %d/%d correct, %.1f ms per utterance, threshold %.2f" % [correct, total, ms, v.accept_threshold])
	check(correct >= total - 1, "trained matcher recognises synthetic fire/ice")
	check(ms < 15.0, "classification is fast enough for a VR frame budget")
	# Untrained heuristic: 'ice' ends in a hiss.
	var h := VoiceCommands.new()
	h.templates = {}
	var hi := 0
	for w in ["fire", "ice"]:
		for k in 5:
			if h.classify(VoiceCommands.normalize(_fake_word(w, 30, 0.0))).word == w:
				hi += 1
	check(hi >= 8, "untrained heuristic gets most synthetic words right (%d/10)" % hi)
	v.free()
	h.free()
