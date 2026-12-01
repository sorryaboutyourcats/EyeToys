class_name EyeSignals
extends RefCounted
## Turns a stream of eye samples into named events ("blink", "stare",
## "eye roll", ...). Feed it once per frame with push(); it returns any new
## events as dictionaries {t, kind, text}.
##
## Inputs per frame:
##   valid      - a fresh eye sample arrived this frame (false during blinks/loss)
##   ang        - eye-in-head angles in degrees (x = yaw right+, y = pitch up+)
##   head_speed - head rotation speed in deg/s
##   world_dir  - gaze direction in the world
##   lids       - eyelid openness (x = left eye, y = right eye; 1 open, 0 shut)
##                or Vector2(-1, -1) when unavailable
##   squint     - optional squint strength per eye (0..1, e.g. LidTightener)
##   widen      - optional wide-eye strength per eye (0..1, e.g. UpperLidRaiser)
##
## What can be detected from gaze direction alone: blinks / eyes closed (as
## short / long gaps in tracking), stares (fixations), quick glances
## (saccades) with direction and size, smooth following of a moving thing
## (pursuit), eye rolls (circular sweeps), looking to the far edges, and
## "head moved but eyes stayed locked". Winks, squints and wide eyes need
## eyelid data.

const SACCADE_START := 100.0    # deg/s
const SACCADE_END := 35.0
const SACCADE_MIN_AMP := 5.0    # degrees
const FIX_DISPERSION := 1.8     # degrees; a stare stays inside this box
const STARE_AFTER := 1.5        # seconds
const BLINK_MIN := 0.05
const BLINK_MAX := 0.45
const DOUBLE_BLINK := 0.7
const ROLL_WINDOW := 2.2
const ROLL_SWEEP := 300.0       # degrees swept around the centre, net
const ROLL_MIN_RADIUS := 7.0    # an eye roll is a big movement
const ROLL_MONOTONIC := 0.8     # net sweep / total turning: rejects back-and-forth looking
const ROLL_SECTORS := 7         # of 8 directions visited
const ROLL_ROUNDNESS := 0.5     # radius spread / mean radius
const ROLL_COOLDOWN := 1.5
const EDGE_YAW := 22.0
const EDGE_UP := 18.0
const EDGE_DOWN := -22.0
const EDGE_HYST := 4.0
const LID_CLOSED := 0.3         # openness below this = shut
const LID_SQUINT_MIN := 0.3     # partly closed (both eyes) = squint
const LID_SQUINT_MAX := 0.72
const SQUINT_ON := 0.35         # LidTightener strength
const WIDE_ON := 0.35           # UpperLidRaiser strength

var t := 0.0
var speed := 0.0                # current eye speed, deg/s
var staring_for := 0.0          # current fixation length (s)

var _valid_prev := true
var _gap_start := -1.0
var _closed_reported := false
var _last_blink := -10.0

var _prev_ang := Vector2.ZERO
var _have_prev := false
var _in_saccade := false
var _sacc_start := Vector2.ZERO

var _fix_min := Vector2.ZERO
var _fix_max := Vector2.ZERO
var _fix_start := 0.0
var _fix_active := false
var _stare_reported := false

var _pursuit_time := 0.0
var _pursuit_dir := Vector2.ZERO
var _pursuit_reported := false

var _roll_pts: Array = []       # [t, Vector2]
var _last_roll := -10.0

var _edge := ""

var _prev_world := Vector3.ZERO
var _vor_time := 0.0
var _vor_reported := false

var _lid_closed_start := -1.0
var _lid_closed_reported := false
var _last_lid_blink := -10.0
var _wink_side := ""
var _wink_start := -1.0
var _wink_reported := false
var _squint_time := 0.0
var _squint_reported := false
var _wide_time := 0.0
var _wide_reported := false


func push(dt: float, valid: bool, ang: Vector2, head_speed: float, world_dir: Vector3, lids := Vector2(-1, -1), squint := Vector2(-1, -1), widen := Vector2(-1, -1)) -> Array:
	t += dt
	var out: Array = []
	var lids_ok := lids.x >= 0.0 and lids.y >= 0.0
	if lids_ok:
		_update_lids(dt, lids, squint, widen, out)

	# ---- blinks and closed eyes, from gaps in tracking (when no eyelid data)
	if not valid:
		if _valid_prev:
			_gap_start = t
			_closed_reported = false
		if t - _gap_start > BLINK_MAX and not _closed_reported and not lids_ok:
			_closed_reported = true
			out.append(_ev("closed", "Closed your eyes"))
		_valid_prev = false
		_have_prev = false
		_in_saccade = false
		_fix_active = false
		staring_for = 0.0
		speed = 0.0
		return out
	if not _valid_prev:
		var gap := t - _gap_start
		if not lids_ok:
			if gap >= BLINK_MIN and gap <= BLINK_MAX:
				if t - _last_blink < DOUBLE_BLINK:
					out.append(_ev("double_blink", "Double blink"))
					_last_blink = -10.0
				else:
					out.append(_ev("blink", "Blink (%d ms)" % int(gap * 1000.0)))
					_last_blink = t
			elif gap > BLINK_MAX:
				out.append(_ev("opened", "Opened your eyes (closed %.1f s)" % gap))
	_valid_prev = true

	# ---- motion: saccades, pursuit
	if _have_prev and dt > 0.0:
		var v := (ang - _prev_ang) / dt
		speed = v.length()
		if not _in_saccade and speed > SACCADE_START:
			_in_saccade = true
			_sacc_start = _prev_ang
		elif _in_saccade and speed < SACCADE_END:
			_in_saccade = false
			var d := ang - _sacc_start
			if d.length() >= SACCADE_MIN_AMP:
				out.append(_ev("saccade", "Quick glance %s (%d°)" % [_dir_name(d), roundi(d.length())]))

		if not _in_saccade and speed > 4.0 and speed < 70.0:
			var vd := v.normalized()
			if _pursuit_time == 0.0 or vd.dot(_pursuit_dir) > 0.3:
				_pursuit_dir = vd if _pursuit_time == 0.0 else _pursuit_dir.lerp(vd, 0.2).normalized()
				_pursuit_time += dt
			else:
				_pursuit_time = 0.0
				_pursuit_reported = false
		else:
			_pursuit_time = 0.0
			_pursuit_reported = false
		if _pursuit_time > 0.5 and not _pursuit_reported:
			_pursuit_reported = true
			out.append(_ev("pursuit", "Smoothly followed something moving %s" % _dir_name(_pursuit_dir)))

	# ---- fixation / stare
	if not _fix_active:
		_fix_active = true
		_fix_min = ang
		_fix_max = ang
		_fix_start = t
		_stare_reported = false
	else:
		var mn := _fix_min.min(ang)
		var mx := _fix_max.max(ang)
		if (mx - mn).x > FIX_DISPERSION or (mx - mn).y > FIX_DISPERSION:
			if _stare_reported:
				out.append(_ev("stare_end", "Stopped staring (%.1f s)" % (t - _fix_start)))
			_fix_min = ang
			_fix_max = ang
			_fix_start = t
			_stare_reported = false
		else:
			_fix_min = mn
			_fix_max = mx
	staring_for = t - _fix_start
	if staring_for > STARE_AFTER and not _stare_reported:
		_stare_reported = true
		out.append(_ev("stare", "Stare (holding steady)"))

	# ---- eye roll: a near-full circle within a couple of seconds
	_roll_pts.append([t, ang])
	while not _roll_pts.is_empty() and t - float(_roll_pts[0][0]) > ROLL_WINDOW:
		_roll_pts.pop_front()
	if _roll_pts.size() > 20 and t - _last_roll > ROLL_COOLDOWN:
		var r := _roll_check()
		if r != 0:
			_last_roll = t
			_roll_pts.clear()
			# Angles are as the player sees them (right = +x, up = +y), so a
			# negative sweep is clockwise from the player's view.
			out.append(_ev("roll", "Eye roll (%s)" % ("clockwise" if r < 0 else "counter-clockwise")))

	# ---- far edges, eyes only
	var e := _edge_of(ang, 0.0)
	if _edge != "" and _edge_of(ang, EDGE_HYST) == _edge:
		e = _edge
	if e != _edge:
		_edge = e
		if e != "":
			out.append(_ev("edge", "Looked far %s with just your eyes" % e))

	# ---- head moved, eyes stayed locked on a point (vestibulo-ocular reflex)
	if _prev_world != Vector3.ZERO and dt > 0.0:
		var world_speed := rad_to_deg(world_dir.angle_to(_prev_world)) / dt
		if head_speed > 25.0 and world_speed < 10.0:
			_vor_time += dt
		else:
			_vor_time = 0.0
		if head_speed < 10.0:
			_vor_reported = false
		if _vor_time > 0.35 and not _vor_reported:
			_vor_reported = true
			out.append(_ev("vor", "Moved your head but kept your eyes locked on one spot"))
	_prev_world = world_dir

	_prev_ang = ang
	_have_prev = true
	return out


## Returns -1 (clockwise), +1 (counter-clockwise) or 0 (not a roll).
func _roll_check() -> int:
	var c := Vector2.ZERO
	for p in _roll_pts:
		c += p[1]
	c /= _roll_pts.size()
	var mean_r := 0.0
	for p in _roll_pts:
		mean_r += (p[1] - c).length()
	mean_r /= _roll_pts.size()
	if mean_r < ROLL_MIN_RADIUS:
		return 0
	var spread := 0.0
	for p in _roll_pts:
		spread += absf((p[1] - c).length() - mean_r)
	spread /= _roll_pts.size()
	if spread / mean_r > ROLL_ROUNDNESS:
		return 0
	var sweep := 0.0
	var total := 0.0
	var sectors := {}
	var have_prev := false
	var prev_a := 0.0
	for p in _roll_pts:
		var rel: Vector2 = p[1] - c
		if rel.length() < 0.5 * mean_r:
			continue   # points near the centre have meaningless angles
		var a := rel.angle()
		sectors[int(fposmod(a, TAU) / (TAU / 8.0)) % 8] = true
		if have_prev:
			var inc := wrapf(a - prev_a, -PI, PI)
			sweep += inc
			total += absf(inc)
		prev_a = a
		have_prev = true
	if sectors.size() < ROLL_SECTORS or total <= 0.0:
		return 0
	if absf(rad_to_deg(sweep)) < ROLL_SWEEP or absf(sweep) < ROLL_MONOTONIC * total:
		return 0
	return -1 if sweep < 0.0 else 1


func _update_lids(dt: float, lids: Vector2, squint: Vector2, widen: Vector2, out: Array) -> void:
	var both_closed := lids.x < LID_CLOSED and lids.y < LID_CLOSED
	if both_closed:
		if _lid_closed_start < 0.0:
			_lid_closed_start = t
			_lid_closed_reported = false
		if t - _lid_closed_start > BLINK_MAX and not _lid_closed_reported:
			_lid_closed_reported = true
			out.append(_ev("closed", "Closed your eyes (eyelids)"))
	elif _lid_closed_start >= 0.0:
		var dur := t - _lid_closed_start
		if dur >= 0.04 and dur <= BLINK_MAX:
			if t - _last_lid_blink < DOUBLE_BLINK:
				out.append(_ev("double_blink", "Double blink (eyelids)"))
				_last_lid_blink = -10.0
			else:
				out.append(_ev("blink", "Blink (eyelids, %d ms)" % int(dur * 1000.0)))
				_last_lid_blink = t
		elif dur > BLINK_MAX:
			out.append(_ev("opened", "Opened your eyes (closed %.1f s)" % dur))
		_lid_closed_start = -1.0

	# Wink: one eye shut, the other clearly open.
	var side := ""
	if lids.x < LID_CLOSED and lids.y > 0.7:
		side = "left"
	elif lids.y < LID_CLOSED and lids.x > 0.7:
		side = "right"
	if side != "" and side == _wink_side:
		if t - _wink_start > 0.15 and not _wink_reported:
			_wink_reported = true
			out.append(_ev("wink", "Wink (%s eye)" % side))
	else:
		_wink_side = side
		_wink_start = t
		_wink_reported = false

	# Squint: explicit lid-tightening data if we have it, otherwise both eyes
	# held partly closed.
	var avg := (lids.x + lids.y) * 0.5
	var squinting := false
	var how := ""
	if squint.x >= 0.0:
		var sq := maxf(squint.x, squint.y)
		squinting = sq > SQUINT_ON
		how = "lid tightener %.2f" % sq
	if not squinting and not both_closed and minf(lids.x, lids.y) > LID_SQUINT_MIN and avg < LID_SQUINT_MAX:
		squinting = true
		how = "eyelids %d%% open" % roundi(avg * 100.0)
	if squinting:
		_squint_time += dt
	else:
		_squint_time = 0.0
		_squint_reported = false
	if _squint_time > 0.3 and not _squint_reported:
		_squint_reported = true
		out.append(_ev("squint", "Squint (%s)" % how))

	if widen.x >= 0.0 and maxf(widen.x, widen.y) > WIDE_ON:
		_wide_time += dt
	else:
		_wide_time = 0.0
		_wide_reported = false
	if _wide_time > 0.3 and not _wide_reported:
		_wide_reported = true
		out.append(_ev("wide", "Eyes wide open"))


func _edge_of(ang: Vector2, slack: float) -> String:
	if ang.y > EDGE_UP - slack:
		return "up"
	if ang.y < EDGE_DOWN + slack:
		return "down"
	if ang.x > EDGE_YAW - slack:
		return "right"
	if ang.x < -EDGE_YAW + slack:
		return "left"
	return ""


static func _dir_name(d: Vector2) -> String:
	var a := rad_to_deg(d.angle())  # 0 = right, 90 = up
	var names := ["right", "up-right", "up", "up-left", "left", "down-left", "down", "down-right"]
	return names[posmod(roundi(a / 45.0), 8)]


func _ev(kind: String, text: String) -> Dictionary:
	return {"t": t, "kind": kind, "text": text}
