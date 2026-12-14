# Unit tests for the parts that can be checked without a headset.
#   godot --headless --xr-mode off --path . --script res://tools/self_tests.gd
extends SceneTree

const LaneRacer := preload("res://scripts/games/lane_racer.gd")
const MainScript := preload("res://scripts/main.gd")

var failures := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		failures += 1


func _init() -> void:
	_test_calibration()
	_test_eye_signals()
	_test_osc()
	_test_racer_wink()
	_test_racer_board()
	_test_vr_watch()
	_test_racer_steer_open()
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


func _run_winks(samples: Array) -> int:
	# samples: [[Vector2(left, right), seconds], ...]
	var s := {"t": 0.0, "fired": false}
	var veto_t := 0.0
	var count := 0
	for item: Array in samples:
		var op: Vector2 = item[0]
		var steps := maxi(1, int(round(float(item[1]) / DT)))
		for i in steps:
			var both_shut := op.x < 0.35 and op.y < 0.35
			if both_shut:
				veto_t = LaneRacer.BLINK_VETO
				s["t"] = 0.0
			else:
				veto_t = maxf(0.0, veto_t - DT)
			if LaneRacer.step_wink(op.x, op.y, DT, LaneRacer.WINK_HOLD, both_shut or veto_t > 0.0, s):
				count += 1
	return count


func _test_racer_wink() -> void:
	# 1. Sympathetic right-eye squint during a left wink still triggers once.
	check(_run_winks([[Vector2(0.15, 0.58), 0.1]]) == 1, "left wink with sympathetic right squint triggers once")
	# 2. Soft left wink while looking down triggers once.
	check(_run_winks([[Vector2(0.38, 0.74), 0.1]]) == 1, "soft left wink while looking down triggers once")
	# 3. Left eye held kinda closed / jittering for 2 s never loops.
	var droopy: Array = [[Vector2(0.35, 0.85), 2.0]]
	check(_run_winks(droopy) == 1, "kinda-closed left eye held 2 s fires once (no loop)")
	var jitter_droopy: Array = [[Vector2(0.25, 0.85), 0.1]]
	for i in 60:
		jitter_droopy.append([Vector2(0.25 if i % 2 == 0 else 0.48, 0.85), 0.033])
	check(_run_winks(jitter_droopy) == 1, "droopy/jittering left eye fires at most once (no loop)")
	# 4. Reopening past WINK_REARM_OPEN lets a second wink fire.
	check(_run_winks([[Vector2(0.2, 0.9), 0.1], [Vector2(0.85, 0.9), 0.1], [Vector2(0.2, 0.9), 0.1]]) == 2, "reopening left eye rearms wink")
	# 5. Normal blink with asymmetric onset (20 ms) and asymmetric recovery (50 ms) produces 0 false triggers.
	check(_run_winks([[Vector2(0.9, 0.9), 0.1], [Vector2(0.2, 0.55), 0.02], [Vector2(0.05, 0.05), 0.12], [Vector2(0.25, 0.80), 0.05], [Vector2(0.9, 0.9), 0.2]]) == 0, "asymmetric blink causes 0 false winks")
	# 6. Symmetrical squint produces 0 false triggers.
	check(_run_winks([[Vector2(0.40, 0.48), 1.0]]) == 0, "symmetrical squint causes 0 false winks")
	# 7. Braking (both closed) followed by asymmetric opening (80 ms) produces 0 false triggers.
	check(_run_winks([[Vector2(0.05, 0.05), 1.0], [Vector2(0.2, 0.75), 0.08], [Vector2(0.9, 0.9), 0.2]]) == 0, "brake release causes 0 false winks")


func _test_racer_board() -> void:
	var time_entries := [
		{"id": "a", "name": "AAA", "time": 50.0, "crashes": 0, "total": 50.0, "manual": true},
		{"id": "b", "name": "BBB", "time": 52.0, "crashes": 0, "total": 52.0, "manual": false},
		{"id": "c", "name": "CCC", "time": 45.0, "crashes": 1, "total": 55.0, "manual": false},
	]
	check(RacerBoard.rank_in(1, time_entries, 48.0, 48.0) == 1, "racer_board time rank #1")
	check(RacerBoard.rank_in(1, time_entries, 53.0, 53.0) == 3, "racer_board time rank #3")
	var my_time := {"id": "me", "name": "YOU", "time": 68.0, "crashes": 1, "total": 78.0, "manual": false}
	var time_rows := RacerBoard.rows_from(1, time_entries, "", 2, my_time, 12)
	check(time_rows.size() == 3 and bool(time_rows[1].get("gap", false)) and int(time_rows[2].rank) == 12 and bool(time_rows[2].me), "racer_board time gap row for rank #12")

	var nip_entries := [
		{"id": "x", "name": "CAT", "time": 90.0, "crashes": 0, "score": 3200},
		{"id": "y", "name": "MOW", "time": 95.0, "crashes": 1, "score": 2900},
	]
	check(RacerBoard.rank_in(3, nip_entries, 3200.0, 88.0) == 1, "racer_board nip tie goes to faster time")
	check(RacerBoard.rank_in(3, nip_entries, 3000.0, 92.0) == 2, "racer_board nip rank #2")
	var nip_rows := RacerBoard.rows_from(3, nip_entries, "y", 2)
	check(nip_rows.size() == 2 and nip_rows[1].name == "MOW" and bool(nip_rows[1].me), "racer_board nip highlight row")

	# Dual boards per level:
	# Level 1: (a) auto vs (b) manual isolated
	var l1_defs := RacerBoard.board_defs(1)
	var l1_entries := [
		{"id": "a1", "name": "AUT", "time": 60.0, "crashes": 0, "total": 60.0, "manual": false},
		{"id": "m1", "name": "MAN", "time": 50.0, "crashes": 0, "total": 50.0, "manual": true},
	]
	var r1a := RacerBoard.rows_for_view(1, l1_defs[0], l1_entries, "a1", 8)
	var r1b := RacerBoard.rows_for_view(1, l1_defs[1], l1_entries, "m1", 8)
	check(r1a.size() == 1 and r1a[0].name == "AUT" and r1b.size() == 1 and r1b[0].name == "MAN", "level 1 auto and manual boards stay separate")

	# Level 2: (a) fastest time vs (b) most leaps then fastest time
	var l2_defs := RacerBoard.board_defs(2)
	var l2_entries := [
		{"id": "t1", "name": "FST", "time": 55.0, "crashes": 0, "total": 55.0, "leaps": 2},
		{"id": "j1", "name": "HOP", "time": 70.0, "crashes": 0, "total": 70.0, "leaps": 4},
		{"id": "j2", "name": "FLY", "time": 62.0, "crashes": 0, "total": 62.0, "leaps": 4},
	]
	var r2a := RacerBoard.rows_for_view(2, l2_defs[0], l2_entries, "", 8)
	var r2b := RacerBoard.rows_for_view(2, l2_defs[1], l2_entries, "", 8)
	check(r2a[0].name == "FST" and r2b[0].name == "FLY" and r2b[1].name == "HOP", "level 2 ranks fastest vs leaps (then time)")

	# Level 3: (a) most catnip vs (b) fastest time (tiebreak by catnip)
	var l3_defs := RacerBoard.board_defs(3)
	var l3_entries := [
		{"id": "n1", "name": "NIP", "time": 90.0, "crashes": 0, "total": 90.0, "score": 3800},
		{"id": "s1", "name": "SPD", "time": 64.0, "crashes": 0, "total": 64.0, "score": 1900},
		{"id": "s2", "name": "TIE", "time": 64.0, "crashes": 0, "total": 64.0, "score": 2300},
	]
	var r3a := RacerBoard.rows_for_view(3, l3_defs[0], l3_entries, "", 8)
	var r3b := RacerBoard.rows_for_view(3, l3_defs[1], l3_entries, "", 8)
	check(r3a[0].name == "NIP" and r3b[0].name == "TIE" and r3b[1].name == "SPD", "level 3 ranks catnip vs fastest time (catnip tiebreak)")


func _test_vr_watch() -> void:
	check(not MainScript.vr_log_tail_is_active(""), "vr_log_tail_is_active rejects empty log")
	check(not MainScript.vr_log_tail_is_active("[Info] - VR compositor shutting down\n[Info] - Cleaning up\n"), "vr_log_tail_is_active rejects compositor shutdown")
	check(MainScript.vr_log_tail_is_active("[Info] - Headset is using driver direct mode\n[Info] - Shaders loaded in 0.74 seconds\n"), "vr_log_tail_is_active detects active SteamVR session")
	check(MainScript.parse_steamvr_runtime_dir('{"runtime": ["D:\\\\Steam\\\\steamapps\\\\common\\\\SteamVR"]}') == "D:\\Steam\\steamapps\\common\\SteamVR", "parse_steamvr_runtime_dir extracts SteamVR runtime path")
	check(MainScript.parse_steamvr_runtime_dir("") == "" and MainScript.parse_steamvr_runtime_dir("{bad") == "", "parse_steamvr_runtime_dir handles empty/malformed JSON")
	check(MainScript.next_dashboard_dismiss_action(false, OpenXRInterface.SESSION_STATE_VISIBLE, 0) == "hide", "dashboard dismiss stage 0 triggers hide when visible without focus")
	check(MainScript.next_dashboard_dismiss_action(false, OpenXRInterface.SESSION_STATE_VISIBLE, 1) == "toggle", "dashboard dismiss stage 1 falls back to toggle when still visible")
	check(MainScript.next_dashboard_dismiss_action(false, OpenXRInterface.SESSION_STATE_VISIBLE, 2) == "", "dashboard dismiss stage 2 stops")
	check(MainScript.next_dashboard_dismiss_action(false, OpenXRInterface.SESSION_STATE_FOCUSED, 0) == "", "dashboard dismiss does nothing when already focused")
	check(MainScript.next_dashboard_dismiss_action(true, OpenXRInterface.SESSION_STATE_VISIBLE, 0) == "", "dashboard dismiss never interferes once session already focused once")


func _test_racer_steer_open() -> void:
	check(LaneRacer.can_steer_with_eyes(Vector2(0.95, 0.95), true), "steer open check allows fully open eyes")
	check(LaneRacer.can_steer_with_eyes(Vector2(0.74, 0.74), true), "steer open check allows looking down with open eyes")
	check(not LaneRacer.can_steer_with_eyes(Vector2(0.60, 0.62), true), "steer open check blocks slight squint to slow down")
	check(not LaneRacer.can_steer_with_eyes(Vector2(0.50, 0.50), true), "steer open check blocks half squint")
	check(not LaneRacer.can_steer_with_eyes(Vector2(0.10, 0.10), true), "steer open check blocks braking eyes")
	check(not LaneRacer.can_steer_with_eyes(Vector2(0.20, 0.90), true), "steer open check blocks winking eye")
	check(LaneRacer.can_steer_with_eyes(Vector2(0.50, 0.50), false), "steer open check allows squinting when option OFF")
	check(LaneRacer.lane_is_adjacent(0, 0, true), "lane 0 adjacent to 0")
	check(LaneRacer.lane_is_adjacent(1, 0, true), "lane 1 adjacent to 0")
	check(not LaneRacer.lane_is_adjacent(2, 0, true), "lane 2 not adjacent to 0")
	check(not LaneRacer.lane_is_adjacent(3, 0, true), "lane 3 not adjacent to 0")
	check(LaneRacer.lane_is_adjacent(0, 1, true), "lane 0 adjacent to 1")
	check(LaneRacer.lane_is_adjacent(1, 1, true), "lane 1 adjacent to 1")
	check(LaneRacer.lane_is_adjacent(2, 1, true), "lane 2 adjacent to 1")
	check(not LaneRacer.lane_is_adjacent(3, 1, true), "lane 3 not adjacent to 1")
	check(not LaneRacer.lane_is_adjacent(0, 3, true), "lane 0 not adjacent to 3")
	check(not LaneRacer.lane_is_adjacent(1, 3, true), "lane 1 not adjacent to 3")
	check(LaneRacer.lane_is_adjacent(2, 3, true), "lane 2 adjacent to 3")
	check(LaneRacer.lane_is_adjacent(3, 3, true), "lane 3 adjacent to 3")
	check(LaneRacer.lane_is_adjacent(3, 0, false), "lane_is_adjacent allows far lanes when disabled")
	var base_l1 := {"near": -3.0, "start": 3.5, "far": 18.0, "unlock": 15.0, "bar": 2.5}
	var hz1 := LaneRacer.resolve_pick_zone(base_l1, true)
	check(hz1.adj_start < 0.0 and hz1.adj_start >= hz1.near, "L1/2 hybrid adjacent pad starts beside vehicle")
	check(hz1.start > 0.0, "L1/2 hybrid current-lane pad starts ahead of vehicle")
	check(hz1.draw_far < hz1.unlock and hz1.unlock < hz1.far, "L1/2 hybrid far bar sits safely inside unlock threshold")
	var base_l3 := {"near": -2.5, "start": 3.0, "far": 20.0, "unlock": 17.0, "bar": 2.5}
	var hz3 := LaneRacer.resolve_pick_zone(base_l3, true)
	check(hz3.adj_start < 0.0 and hz3.adj_start >= hz3.near, "L3 hybrid adjacent pad starts beside cat")
	check(hz3.start > 0.0, "L3 hybrid current-lane pad starts ahead of cat")
	check(hz3.draw_far < hz3.unlock and hz3.unlock < hz3.far, "L3 hybrid far bar sits safely inside unlock threshold")
	var orig := LaneRacer.resolve_pick_zone(base_l1, false)
	check(is_equal_approx(orig.adj_start, base_l1.start) and is_equal_approx(orig.draw_far, base_l1.far) and is_equal_approx(orig.unlock, base_l1.unlock) and is_equal_approx(orig.far, base_l1.far), "resolve_pick_zone(hybrid=false) preserves original bounds")
	check(is_equal_approx(LaneRacer.picker_visibility(true, 5.0, -0.2, 13.5, -3.0, 0.2), 1.0), "picker_visibility in zone is 1.0")
	var v_near: float = LaneRacer.picker_visibility(false, 16.5, -0.1, 13.5, -3.0, 0.2)
	var v_mid: float = LaneRacer.picker_visibility(false, 29.5, -0.06, 13.5, -3.0, 0.2)
	var v_far: float = LaneRacer.picker_visibility(false, 53.5, -0.03, 13.5, -3.0, 0.2)
	check(v_near > 0.7, "picker_visibility near far edge > 0.7")
	check(v_mid > 0.15 and v_mid < 0.6, "picker_visibility mid ahead in 0.15..0.6")
	check(v_far <= 0.08 and v_far >= 0.04, "picker_visibility far ahead is barely visible (0.04..0.08)")
	check(v_near > v_mid and v_mid > v_far, "picker_visibility decreases monotonically with distance ahead")
	check(LaneRacer.picker_visibility(false, 999.0, -0.01, 13.5, -3.0, 0.0) <= 0.07, "picker_visibility at horizon <= 0.07")
	check(is_equal_approx(LaneRacer.picker_visibility(false, 999.0, 0.25, 13.5, -3.0, 0.0), 0.0), "picker_visibility high above horizon is 0.0")
	check(is_equal_approx(LaneRacer.picker_visibility(false, 10.0, -0.15, 13.5, -3.0, 10.0), 0.0), "picker_visibility far off-road is 0.0")
	var lr_inst := LaneRacer.new()
	check(not lr_inst.open_to_steer, "open_to_steer defaults to false")
	lr_inst.free()
	var bloom_script: GDScript = load("res://scripts/games/stare_bloom.gd")
	var bloom_consts := bloom_script.get_script_constant_map()
	check(bloom_consts.has("SEIZURE_WARNING") and str(bloom_consts.SEIZURE_WARNING).length() > 20, "Stare Bloom declares SEIZURE_WARNING")
	check(MainScript.next_cursor_mode("menus") == "always" and MainScript.next_cursor_mode("always") == "off" and MainScript.next_cursor_mode("off") == "menus", "next_cursor_mode cycles menus -> always -> off -> menus")
	check(MainScript.should_show_cursor("menus", "", false, false, false), "menus cursor shows in menu")
	check(not MainScript.should_show_cursor("menus", "", false, true, false), "menus cursor hides in game")
	check(MainScript.should_show_cursor("menus", "", false, true, true), "menus cursor shows in in-game menu")
	check(MainScript.should_show_cursor("always", "", false, true, false), "always cursor shows in game")
	check(not MainScript.should_show_cursor("off", "", false, false, false), "off cursor hides in menu")
	check(not MainScript.should_show_cursor("always", "right_hand", false, false, false), "cursor hides while controller pointer active")
	check(not MainScript.should_show_cursor("always", "", true, false, false), "cursor hides while recentering")
	check(MainScript.desktop_res_size("720p") == Vector2i(1280, 720) and MainScript.desktop_res_size("1080p") == Vector2i(1920, 1080), "desktop_res_size returns 720p and 1080p dimensions")
	check(LaneRacer.can_shift_up(true, 0) and LaneRacer.can_shift_up(true, 4), "can_shift_up true on gears 1..5 in manual")
	check(not LaneRacer.can_shift_up(true, 5), "can_shift_up false on top gear (gear 6)")
	check(not LaneRacer.can_shift_up(false, 2), "can_shift_up false when manual is off")
	check(LaneRacer.leap_active_state("race") and LaneRacer.leap_active_state("finish"), "leap_active_state allows race and finish")
	check(not LaneRacer.leap_active_state("intro") and not LaneRacer.leap_active_state("countdown") and not LaneRacer.leap_active_state("done"), "leap_active_state rejects intro/countdown/done")
