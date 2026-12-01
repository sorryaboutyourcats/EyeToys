# Unit tests for the parts that can be checked without a headset.
#   godot --headless --xr-mode off --path . --script res://tools/self_tests.gd
extends SceneTree

var failures := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		failures += 1


func _init() -> void:
	_test_calibration()
	_test_eye_signals()
	_test_osc()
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


# ---------------------------------------------------------------- eye signals

const DT := 1.0 / 90.0


func _run(sig: EyeSignals, frames: Array) -> Array:
	# frames: [[valid, ang, head_speed, lids], ...]
	var kinds: Array = []
	for f in frames:
		var lids: Vector2 = f[3] if f.size() > 3 else Vector2(-1, -1)
		for e in sig.push(DT, f[0], f[1], f[2], Vector3.FORWARD, lids):
			kinds.append(e.kind)
	return kinds


func _still(n: int, at := Vector2.ZERO, noise := 0.15) -> Array:
	var out: Array = []
	for i in n:
		out.append([true, at + Vector2(randf_range(-noise, noise), randf_range(-noise, noise)), 0.0])
	return out


func _gap(seconds: float) -> Array:
	var out: Array = []
	for i in int(seconds / DT):
		out.append([false, Vector2.ZERO, 0.0])
	return out


func _test_eye_signals() -> void:
	seed(11)
	var k := _run(EyeSignals.new(), _still(20) + _gap(0.15) + _still(20))
	check("blink" in k, "short tracking gap -> blink %s" % [k])
	k = _run(EyeSignals.new(), _still(20) + _gap(0.15) + _still(15) + _gap(0.15) + _still(20))
	check("double_blink" in k, "two quick gaps -> double blink %s" % [k])
	k = _run(EyeSignals.new(), _still(20) + _gap(1.2) + _still(20))
	check("closed" in k and "opened" in k, "long gap -> closed then opened %s" % [k])
	k = _run(EyeSignals.new(), _still(200))
	check("stare" in k, "2 s steady -> stare %s" % [k])
	# Saccade: 15 degrees right in ~4 frames.
	var sacc := _still(20)
	for i in 4:
		sacc.append([true, Vector2(15.0 * (i + 1) / 4.0, 0), 0.0])
	sacc += _still(20, Vector2(15, 0))
	k = _run(EyeSignals.new(), sacc)
	check("saccade" in k, "fast 15 deg jump -> quick glance %s" % [k])
	# Eye roll: a circle of radius 10 deg in 1.2 s, clockwise from the player's view.
	var roll := _still(10, Vector2(10, 0))
	var n := int(1.2 / DT)
	for i in n + 1:
		var a := -TAU * i / n
		roll.append([true, Vector2(cos(a), sin(a)) * 10.0, 0.0])
	var sig := EyeSignals.new()
	var kinds: Array = []
	var texts: Array = []
	for f in roll:
		for e in sig.push(DT, f[0], f[1], f[2], Vector3.FORWARD):
			kinds.append(e.kind)
			texts.append(e.text)
	check("roll" in kinds and "Eye roll (clockwise)" in texts, "circle -> eye roll clockwise %s" % [texts.filter(func(x): return x.begins_with("Eye roll"))])
	k = _run(EyeSignals.new(), _still(10) + _still(30, Vector2(0, 25)))
	check("edge" in k, "looking far up -> edge %s" % [k])
	# Natural looking around (saccades between a few random spots) must not
	# count as an eye roll.
	var false_rolls := 0
	for trial in 40:
		var spots: Array = []
		for j in 4:
			spots.append(Vector2(randf_range(-18, 18), randf_range(-12, 12)))
		var look: Array = []
		for hop in 12:
			var spot: Vector2 = spots[randi() % spots.size()]
			look += _still(randi_range(12, 40), spot, 0.4)
		for kk in _run(EyeSignals.new(), look):
			if kk == "roll":
				false_rolls += 1
	check(false_rolls == 0, "random looking around -> no eye roll (%d false)" % false_rolls)
	# Small jittery circles (tracker noise) must not count either.
	var jitter: Array = []
	for i in 400:
		var a2 := TAU * i / 60.0
		jitter.append([true, Vector2(cos(a2), sin(a2)) * 3.0, 0.0])
	k = _run(EyeSignals.new(), jitter)
	check(not ("roll" in k), "small 3-degree circles -> no eye roll %s" % [k])
	# A slower, bigger roll still counts.
	var slow: Array = []
	var n2 := int(1.8 / DT)
	for i in n2 + 1:
		var a3 := TAU * i / n2 + PI / 2.0
		slow.append([true, Vector2(cos(a3), sin(a3)) * 14.0, 0.0])
	k = _run(EyeSignals.new(), slow)
	check("roll" in k, "slow 14-degree circle -> eye roll %s" % [k])

	# Eyelids (OSC openness: 1 open, 0 shut): wink, squint, wide, lid blink.
	var lid_frames: Array = []
	var open_ := Vector2(0.97, 0.96)
	for i in 30:
		lid_frames.append([true, Vector2.ZERO, 0.0, open_])
	for i in 30:
		lid_frames.append([true, Vector2.ZERO, 0.0, Vector2(0.05, 0.95)])
	for i in 30:
		lid_frames.append([true, Vector2.ZERO, 0.0, open_])
	for i in 40:
		lid_frames.append([true, Vector2.ZERO, 0.0, Vector2(0.5, 0.52)])
	for i in 30:
		lid_frames.append([true, Vector2.ZERO, 0.0, open_])
	for i in 12:
		lid_frames.append([true, Vector2.ZERO, 0.0, Vector2(0.05, 0.05)])
	for i in 20:
		lid_frames.append([true, Vector2.ZERO, 0.0, open_])
	k = _run(EyeSignals.new(), lid_frames)
	check("wink" in k and "squint" in k and "blink" in k, "eyelids -> wink, squint, blink %s" % [k])
	# Relaxed open eyes must NOT read as winks or squints (the SteamVR mix-up).
	var relaxed: Array = []
	for i in 300:
		relaxed.append([true, Vector2.ZERO, 0.0, Vector2(randf_range(0.9, 1.0), randf_range(0.88, 1.0))])
	k = _run(EyeSignals.new(), relaxed)
	check(not ("wink" in k) and not ("squint" in k), "relaxed open eyelids -> no wink/squint %s" % [k])
	# Explicit squint and widen signals.
	var sig2 := EyeSignals.new()
	var kinds2: Array = []
	for i in 40:
		for e in sig2.push(DT, true, Vector2.ZERO, 0.0, Vector3.FORWARD, open_, Vector2(0.7, 0.6), Vector2(0, 0)):
			kinds2.append(e.kind)
	for i in 10:
		sig2.push(DT, true, Vector2.ZERO, 0.0, Vector3.FORWARD, open_, Vector2(0, 0), Vector2(0, 0))
	for i in 40:
		for e in sig2.push(DT, true, Vector2.ZERO, 0.0, Vector3.FORWARD, open_, Vector2(0, 0), Vector2(0.8, 0.8)):
			kinds2.append(e.kind)
	check("squint" in kinds2 and "wide" in kinds2, "LidTightener / UpperLidRaiser -> squint, wide %s" % [kinds2])


# ---------------------------------------------------------------- OSC

func _osc_str(s: String) -> PackedByteArray:
	var b := s.to_ascii_buffer()
	b.append(0)
	while b.size() % 4 != 0:
		b.append(0)
	return b


func _osc_float_msg(addr: String, v: float) -> PackedByteArray:
	var b := _osc_str(addr) + _osc_str(",f")
	var f := PackedByteArray()
	f.resize(4)
	f.encode_float(0, v)
	f.reverse()
	return b + f


func _test_osc() -> void:
	var m := OscReceiver.parse(_osc_float_msg("/avatar/parameters/LeftEyeLid", 0.75))
	check(m.size() == 1 and m[0][0] == "/avatar/parameters/LeftEyeLid" and absf(m[0][1][0] - 0.75) < 1e-6, "OSC float message parses %s" % [m])
	var a := _osc_float_msg("/avatar/parameters/LeftEyeLid", 0.2)
	var b := _osc_float_msg("/avatar/parameters/RightEyeLid", 0.9)
	var bundle := _osc_str("#bundle") + PackedByteArray([0, 0, 0, 0, 0, 0, 0, 1])
	for msg in [a, b]:
		var size := PackedByteArray()
		size.resize(4)
		size.encode_s32(0, msg.size())
		size.reverse()
		bundle += size + msg
	var bm := OscReceiver.parse(bundle)
	check(bm.size() == 2 and bm[1][0] == "/avatar/parameters/RightEyeLid" and absf(bm[1][1][0] - 0.9) < 1e-6, "OSC bundle parses %s" % [bm])
