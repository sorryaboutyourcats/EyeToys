extends Node3D
## CALIBRATE - 9 targets (3 x 3) across the comfortable eye range. For each, we compare
## where the tracker says you're looking (raw, uncalibrated) with where the
## target really is, both in head-local angles, then fit a correction
## (see CalibFit) and save it. Unsteady points (blinks, wandering) are retried.
##
## Tip for players: keep your head still and look at the centre of each dot.
##
## Why 9 and not 15: the correction has only 6 numbers, and the outer dots fix
## them. In simulation (affine + "worse looking up" tracker error, 0.4-0.8 deg
## noise per dot) 9 dots with 1.3 s sampling land within about 0.03-0.1 deg of
## the old 15-dot run, in a bit over half the time.

const ID := "calibrate"
const TITLE := "Calibrate"
const BLURB := "Fix gaze that reads too high\nor off to one side.\n9 dots, about 25 seconds."

const YAWS := [-20.0, 0.0, 20.0]
const PITCHES := [14.0, 0.0, -14.0]
const DIST := 2.0
const CAPTURE_DEG := 15.0   # uncalibrated gaze may be well off; be generous
const SETTLE := 0.4
const SAMPLE := 1.3         # a little longer per dot than before, to make up for fewer dots
const TIMEOUT := 5.0
const MAX_SPREAD := 2.0     # median abs deviation (deg) above this = unsteady, retry

var ctx
var gaze: Gaze
var center: Vector3
var base_yaw: float
var queue: Array = []
var retried := {}
var current: Vector2
var state := "wait"
var t := 0.0
var samples_raw: Array[Vector2] = []
var samples_target: Array[Vector2] = []
var points: Array = []
var target: MeshInstance3D
var halo: DwellRing
var total := 0
var was_enabled := true
var tip_panel: GazePanel
var tip_btn: GazePanel


func start(p_ctx) -> void:
	ctx = p_ctx
	gaze = ctx.gaze
	was_enabled = gaze.calib_enabled
	gaze.calib_enabled = false  # measure raw tracker output
	center = Vector3(0.0, gaze.head_origin.y, 0.0)
	base_yaw = 0.0
	var rest: Array = []
	for p in PITCHES:
		for y in YAWS:
			if not (y == 0.0 and p == 0.0):
				rest.append(Vector2(y, p))
	rest.shuffle()
	queue = [Vector2.ZERO] + rest
	total = queue.size()

	target = MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.012
	s.height = 0.024
	target.mesh = s
	target.material_override = UI.unshaded(Color(1, 1, 1), false, false)
	add_child(target)
	halo = DwellRing.new(0.08, Color(1.0, 0.85, 0.3, 0.9), true)
	add_child(halo)
	var tip_seen := bool(UI.get_setting("ui", "calib_tip_seen", false)) or bool(ctx.autotest)
	if not tip_seen:
		_show_tip()
	else:
		_next()


func stop() -> void:
	gaze.calib_enabled = was_enabled
	ctx.in_game_menu = false
	if is_instance_valid(tip_btn):
		ctx.remove_card(tip_btn)
		tip_btn = null
	if is_instance_valid(tip_panel):
		tip_panel.queue_free()
		tip_panel = null


func _show_tip() -> void:
	state = "tip"
	target.visible = false
	halo.visible = false
	ctx.in_game_menu = true
	tip_panel = GazePanel.new(Vector2(1.45, 0.44), "Before you calibrate:\n\nDo not move your head during the calibration process.\nMove only your eyes to look at each dot.", 30, Color(0.08, 0.10, 0.14, 0.95))
	add_child(tip_panel)
	tip_panel.global_position = UI.place(center, base_yaw, 0.0, 5.0, DIST)
	tip_panel.look_at(center, Vector3.UP, true)
	tip_btn = GazePanel.new(Vector2(0.88, 0.22), "Okay (don't show again)", 32, Color(0.14, 0.46, 0.22, 0.96))
	ctx.add_card(self, tip_btn, 1.4, _dismiss_tip)
	tip_btn.global_position = UI.place(center, base_yaw, 0.0, -10.0, DIST)
	tip_btn.look_at(center, Vector3.UP, true)


func _dismiss_tip() -> void:
	if state != "tip":
		return
	UI.set_setting("ui", "calib_tip_seen", true)
	if is_instance_valid(tip_panel):
		tip_panel.queue_free()
		tip_panel = null
	if is_instance_valid(tip_btn):
		ctx.remove_card(tip_btn)
		tip_btn = null
	ctx.in_game_menu = false
	center = Vector3(0.0, gaze.head_origin.y, 0.0)
	base_yaw = 0.0
	target.visible = true
	halo.visible = true
	_next()


func _next() -> void:
	if queue.is_empty():
		_finish()
		return
	current = queue.pop_front()
	target.position = UI.place(center, base_yaw, current.x, current.y, DIST)
	halo.position = target.position
	state = "wait"
	t = 0.0
	samples_raw.clear()
	samples_target.clear()
	ctx.sfx.play("tick")


func tick(delta: float) -> void:
	if state == "tip":
		return
	t += delta
	halo.look_at(gaze.head_origin, Vector3.UP, true)
	# Shrinking halo draws the eye to the exact centre.
	var shrink := clampf(1.0 - t / 0.8, 0.15, 1.0) if state == "wait" else 0.15
	halo.scale = Vector3.ONE * shrink

	if not gaze.raw_valid:
		ctx.set_hud("Calibrate %d / %d\nwaiting for eye data…" % [total - queue.size(), total])
		return
	var raw_err := rad_to_deg(gaze.raw_dir.angle_to(target.position - gaze.head_origin))
	match state:
		"wait":
			if raw_err < CAPTURE_DEG and t > 0.6:
				state = "settle"
				t = 0.0
			elif t > TIMEOUT:
				print("[calib] dot %s skipped (gaze never came within %d deg)" % [current, CAPTURE_DEG])
				_next()
		"settle":
			if t > SETTLE:
				state = "sample"
				t = 0.0
		"sample":
			samples_raw.append(gaze.to_head_angles(gaze.raw_dir))
			samples_target.append(gaze.to_head_angles(target.position - gaze.head_origin))
			halo.set_progress(1.0 - t / SAMPLE)
			if t >= SAMPLE:
				halo.set_progress(1.0)
				_record()
	ctx.set_hud("Calibrate %d / %d\nkeep your head still" % [total - queue.size(), total])


func _record() -> void:
	var ry: Array = []
	var rp: Array = []
	var ty: Array = []
	var tp: Array = []
	for i in samples_raw.size():
		ry.append(samples_raw[i].x)
		rp.append(samples_raw[i].y)
		ty.append(samples_target[i].x)
		tp.append(samples_target[i].y)
	var raw := Vector2(CalibFit.median(ry), CalibFit.median(rp))
	var tgt := Vector2(CalibFit.median(ty), CalibFit.median(tp))
	var dev: Array = []
	for s in samples_raw:
		dev.append((s - raw).length())
	var spread := CalibFit.median(dev)
	if spread > MAX_SPREAD and not retried.has(current):
		retried[current] = true
		queue.append(current)
		print("[calib] dot %s unsteady (spread %.1f deg), will retry" % [current, spread])
		ctx.sfx.play("blink")
	else:
		points.append({"raw": raw, "target": tgt})
		var off := tgt - raw
		print("[calib] dot yaw=%+.0f pitch=%+.0f: tracker off by yaw %+.1f, pitch %+.1f deg (spread %.1f)" % [current.x, current.y, -off.x, -off.y, spread])
		ctx.sfx.play("pop", points.size())
	_next()


func _finish() -> void:
	target.visible = false
	halo.visible = false
	var r := CalibFit.fit(points)
	if not r.ok:
		ctx.finish_game(0, "Not enough steady points. Try again,\nkeeping your head still.")
		return
	gaze.set_calibration(r.coeffs, {"before_deg": r.before, "after_deg": r.after, "points": points.size(), "kind": r.kind})
	was_enabled = true  # turn calibration on after a successful run
	gaze.calib_enabled = true
	print("[calib] %s fit from %d points: avg error %.2f -> %.2f deg" % [r.kind, points.size(), r.before, r.after])
	var score := int(round(clampf(100.0 - r.after * 20.0, 0.0, 100.0)))
	ctx.finish_game(score, "Average error %.1f° → %.1f°\nSaved. Try Gaze Test to check it." % [r.before, r.after])
