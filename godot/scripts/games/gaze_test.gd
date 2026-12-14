extends Node3D
## GAZE TEST - nine dots appear one at a time; look at each. Measures how far
## the tracked gaze is from where you're actually looking (in degrees), and
## shows a small marker where the tracker thought you were looking.
## Good eye tracking is around 1-2 degrees. Per-dot results go to the log.

const ID := "gazetest"
const TITLE := "Gaze Test"
const BLURB := "Look at each dot as it appears.\nMeasures how accurate\nyour gaze tracking is."

const GRID := [[-15, 10], [0, 10], [15, 10], [-15, 0], [0, 0], [15, 0], [-15, -10], [0, -10], [15, -10]]
const DIST := 2.0
const CAPTURE_DEG := 6.0   # gaze must come within this to start measuring
const SETTLE := 0.25       # ignore the end of the saccade
const SAMPLE := 0.7        # measure for this long
const TIMEOUT := 4.0

var ctx
var gaze: Gaze
var center: Vector3
var base_yaw: float
var order: Array = []
var idx := -1
var state := "wait"
var t := 0.0
var samples: Array[float] = []
var offsets: Array[Vector2] = []
var point_sum := Vector3.ZERO
var all_offsets: Array[Vector2] = []
var errors: Array[float] = []
var target: MeshInstance3D
var target_mat: StandardMaterial3D
var ring: DwellRing


func start(p_ctx) -> void:
	ctx = p_ctx
	gaze = ctx.gaze
	center = Vector3(0.0, gaze.head_origin.y, 0.0)
	base_yaw = 0.0
	order = range(GRID.size())
	order.shuffle()
	target = MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.016
	s.height = 0.032
	target.mesh = s
	target_mat = UI.unshaded(Color(1.0, 0.85, 0.3), false, false)
	target.material_override = target_mat
	add_child(target)
	ring = DwellRing.new(0.045)
	add_child(ring)
	_next()


func _current() -> Array:
	return GRID[order[idx]]


func _next() -> void:
	idx += 1
	if idx >= order.size():
		_finish()
		return
	var g := _current()
	target.position = UI.place(center, base_yaw, g[0], g[1], DIST)
	ring.position = target.position
	ring.set_progress(0.0)
	state = "wait"
	t = 0.0
	samples.clear()
	offsets.clear()
	point_sum = Vector3.ZERO
	ctx.sfx.play("tick")


func tick(delta: float) -> void:
	if idx >= order.size():
		return
	t += delta
	ring.look_at(gaze.head_origin, Vector3.UP, true)
	target.scale = Vector3.ONE * (1.0 + sin(Time.get_ticks_msec() * 0.008) * 0.15)
	var err := gaze.angle_to(target.position)
	match state:
		"wait":
			if err < CAPTURE_DEG and t > 0.15:
				state = "settle"
				t = 0.0
			elif t > TIMEOUT:
				var g := _current()
				print("[gazetest] dot yaw=%d pitch=%d MISSED (gaze never came within %d deg)" % [g[0], g[1], CAPTURE_DEG])
				errors.append(-1.0)
				ctx.sfx.play("bad")
				_next()
		"settle":
			if t > SETTLE:
				state = "sample"
				t = 0.0
		"sample":
			samples.append(err)
			offsets.append(gaze.to_head_angles(gaze.dir) - gaze.to_head_angles(target.position - gaze.origin))
			point_sum += gaze.point_at(DIST)
			ring.set_progress(t / SAMPLE)
			if t >= SAMPLE:
				# Median, not mean: a blink mid-sample shouldn't ruin the dot.
				var mean := CalibFit.median(samples)
				var ox: Array = []
				var oy: Array = []
				for o in offsets:
					ox.append(o.x)
					oy.append(o.y)
				var off := Vector2(CalibFit.median(ox), CalibFit.median(oy))
				all_offsets.append(off)
				errors.append(mean)
				var g := _current()
				print("[gazetest] dot yaw=%d pitch=%d error=%.2f deg, gaze reads yaw %+.1f pitch %+.1f (source=%s%s)" % [
					g[0], g[1], mean, off.x, off.y, gaze.source, ", calibrated" if gaze.calib_enabled and gaze.has_calibration() else ""])
				_drop_marker(point_sum / samples.size(), mean)
				ctx.sfx.play("pop", idx + 1)
				_next()
	if idx < order.size():
		ctx.set_hud("Gaze Test %d / %d\nlook at the dot" % [idx + 1, order.size()])


func _drop_marker(pos: Vector3, err: float) -> void:
	# Where the tracker thought you were looking, coloured by accuracy.
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.01
	s.height = 0.02
	m.mesh = s
	var good := clampf(1.0 - (err - 1.0) / 3.0, 0.0, 1.0)
	m.material_override = UI.unshaded(Color(1.0 - good, 0.4 + 0.6 * good, 0.4), false, false)
	m.position = pos
	add_child(m)


func _finish() -> void:
	target.visible = false
	ring.visible = false
	var valid: Array[float] = []
	for e in errors:
		if e >= 0.0:
			valid.append(e)
	var missed := errors.size() - valid.size()
	if valid.is_empty():
		ctx.finish_game(0, "No dots measured.\nSource: %s" % gaze.label())
		return
	var mean := 0.0
	var worst := 0.0
	for e in valid:
		mean += e
		worst = maxf(worst, e)
	mean /= valid.size()
	var bias := Vector2.ZERO
	for o in all_offsets:
		bias += o
	bias /= maxf(all_offsets.size(), 1)
	print("[gazetest] SUMMARY source=%s calibrated=%s mean=%.2f deg worst=%.2f deg missed=%d avg bias yaw %+.1f pitch %+.1f" % [
		gaze.source, gaze.calib_enabled and gaze.has_calibration(), mean, worst, missed, bias.x, bias.y])
	var score := int(round(clampf(100.0 - mean * 20.0, 0.0, 100.0)))
	ctx.finish_game(score, "Average error %.1f° (worst %.1f°)\n%d missed · source: %s" % [mean, worst, missed, gaze.label()])
