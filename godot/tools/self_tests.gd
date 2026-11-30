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
