class_name RacerTrack
extends RefCounted
## The course in track coordinates: distance `s` along a smooth centreline and a
## lateral offset. The player never steers; curves come from this centreline.
##
## Lane-space x is the offset as if the road were one straight 4-lane road
## (lanes at -5.4, -1.8, 1.8, 5.4). In the fork the left half (x < 0) shifts
## left and the right half shifts right by split(s), opening a median.
## `fork_x` moves that dividing line: 0 = two lanes each side (levels 1 and 3),
## 3.6 = the left three lanes and the right one (level 2). side_of(x) says
## which branch a lane-space x belongs to.
##
## The constants below are level 1 (the city). Other levels pass their own
## curves / fork / jump position to _init (see RacerLevel); the instance
## fields (curves, fork, fork_m, jump_s) are what the game and builders read.

const STEP := 2.0
## Curvature bumps [from, to, peak 1/m]; each one is a sin^2 hump (smooth in and out).
const CURVES := [
	[280.0, 640.0, 0.0020], [700.0, 980.0, -0.0020], [1150.0, 1450.0, -0.0010],
	[1660.0, 2000.0, 0.0020], [2020.0, 2260.0, -0.0016],
	[2560.0, 2860.0, -0.0020], [2900.0, 3160.0, 0.0018],
]
## Fork: opens over [0]..[1], stays open to [2], closes by [3].
const FORK := [1020.0, 1200.0, 1400.0, 1580.0]
const FORK_M := 13.0
## Train crossing: the ramp (right lane) starts RAMP_START m before the rails and ends RAMP_END m before.
const TRAIN_S := 2400.0
const RAMP_START := 30.0
const RAMP_END := 6.0
const RAMP_H := 2.4
const GATE := 12.5

var total := 0.0
var curves: Array = CURVES
var fork: Array = FORK
var fork_m := FORK_M
var fork_x := 0.0                   # lane-space x of the line the fork opens along
var ramp_lane := 3                  # the lane with the ramp at jump_s (0..3)
var cross: Array = []               # distances of the cross streets (level 1)
var jump_s := TRAIN_S               # the big jump (level 1: the train crossing)
var _p := PackedVector2Array()      # centreline (x, z)
var _h := PackedFloat32Array()      # heading (radians, positive = right turn)


## cfg (optional): {curves, fork, fork_m, fork_x, jump_s, ramp_lane, cross} to replace the level-1 course.
func _init(length: float, cfg := {}) -> void:
	total = length
	curves = cfg.get("curves", CURVES)
	fork = cfg.get("fork", FORK)
	fork_m = cfg.get("fork_m", FORK_M)
	fork_x = cfg.get("fork_x", 0.0)
	ramp_lane = cfg.get("ramp_lane", 3)
	cross = cfg.get("cross", [])
	jump_s = cfg.get("jump_s", TRAIN_S)
	var n := int(length / STEP) + 2
	var pos := Vector2.ZERO
	var th := 0.0
	for i in n:
		_p.append(pos)
		_h.append(th)
		var s := (i + 0.5) * STEP
		th += curvature(s) * STEP
		pos += Vector2(sin(th), -cos(th)) * STEP


func curvature(s: float) -> float:
	var k := 0.0
	for c in curves:
		var a: float = c[0]
		var b: float = c[1]
		if s > a and s < b:
			var w: float = sin(PI * (s - a) / (b - a))
			k += float(c[2]) * w * w
	return k


func heading(s: float) -> float:
	var f := clampf(s / STEP, 0.0, _h.size() - 1.001)
	var i := int(f)
	return lerpf(_h[i], _h[i + 1], f - i)


func center(s: float) -> Vector2:
	var f := clampf(s / STEP, 0.0, _p.size() - 1.001)
	var i := int(f)
	var p := _p[i].lerp(_p[i + 1], f - i)
	if s < 0.0:      # straight run-up before the start line
		p += Vector2(0, -s)
	return p


static func _smoother(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


## Half-width of the median at s (0 outside the fork).
func split(s: float) -> float:
	var f0: float = fork[0]
	var f1: float = fork[1]
	var f2: float = fork[2]
	var f3: float = fork[3]
	if s <= f0 or s >= f3:
		return 0.0
	if s < f1:
		return fork_m * _smoother((s - f0) / (f1 - f0))
	if s > f2:
		return fork_m * _smoother((f3 - s) / (f3 - f2))
	return fork_m


func split_slope(s: float) -> float:
	return (split(s + 1.0) - split(s - 1.0)) * 0.5


## World-space point of the (unscrolled) track at distance s and lateral offset.
func point(s: float, lateral: float, y := 0.0) -> Vector3:
	var c := center(s)
	var th := heading(s)
	return Vector3(c.x + cos(th) * lateral, y, c.y + sin(th) * lateral)


## Frame on the road: -Z forward, +X right. `side` (-1, 0, 1) picks the fork
## branch: its origin shifts by side * split(s) and it turns with the branch.
func xf(s: float, side := 0.0, lateral := 0.0, y := 0.0) -> Transform3D:
	var th := heading(s) + side * atan(split_slope(s))
	return Transform3D(Basis(Vector3.UP, -th), point(s, lateral + side * split(s), y))


## The branch a lane-space x is in: -1 left, 1 right (0 exactly on the dividing line).
func side_of(x: float) -> float:
	return signf(x - fork_x)


## Lateral offset of lane-space x at s.
func lateral_of(s: float, x: float) -> float:
	return x + side_of(x) * split(s)


## Inverse of point(): (s, lateral) of a ground position, starting the search at s0.
func locate(p: Vector3, s0: float) -> Vector2:
	var s := s0
	for i in 4:
		var c := center(s)
		var th := heading(s)
		s += (p.x - c.x) * sin(th) - (p.z - c.y) * cos(th)
	var c2 := center(s)
	var th2 := heading(s)
	return Vector2(s, (p.x - c2.x) * cos(th2) + (p.z - c2.y) * sin(th2))
