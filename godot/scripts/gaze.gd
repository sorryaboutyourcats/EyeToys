class_name Gaze
extends Node
## One place that answers "where is the player looking?".
##
## Sources, best first:
##   "eyes"  - OpenXR eye gaze (XR_EXT_eye_gaze_interaction). Read from the
##             tracker "/user/eyes_ext", pose "eye_gaze_pose" (see
##             openxr_action_map.tres / tools/make_action_map.gd).
##   "head"  - the XR camera's forward direction. Used when no eye data arrives.
##   "mouse" - desktop mode (no headset): the mouse cursor ray.
##
## Per-user calibration (scripts/games/calibrate.gd) is applied to eye data in
## head-local angles: corrected = affine(raw yaw, raw pitch). Saved in
## user://gaze_calibration.cfg.
##
## Hit tests are angle-based: eye trackers are accurate to roughly 1-2 degrees,
## so "is the target within N degrees of the gaze ray" is far more forgiving and
## predictable than a raycast against a mesh.

const EYE_TRACKER := &"/user/eyes_ext"
const EYE_POSE := &"eye_gaze_pose"
const CALIB_PATH := "user://gaze_calibration.cfg"

var origin := Vector3(0, 1.6, 0)
var dir := Vector3.FORWARD
var head_origin := Vector3(0, 1.6, 0)
var head_dir := Vector3.FORWARD
var head_basis := Basis.IDENTITY
var source := "mouse"
var force_head := false

## Latest uncalibrated, unsmoothed eye direction (world). Used by calibration.
var raw_dir := Vector3.FORWARD
var raw_valid := false
## True only on frames with a NEW eye sample (not a held/frozen value).
var eye_fresh := false
## Seconds since the last fresh eye sample. Short gaps are usually blinks.
var eye_gap := 0.0
## XRPose.TrackingConfidence of the last eye pose (0 none, 1 low, 2 high).
var eye_confidence := 0
## During gaps shorter than this, keep the last eye direction instead of
## dropping to head gaze (so a blink doesn't make games jump).
const EYE_HOLD := 0.5
var _last_raw := Vector3.ZERO

## Calibration: yaw' = c[0]*yaw + c[1]*pitch + c[2]; pitch' = c[3]*yaw + c[4]*pitch + c[5] (degrees).
var calib := PackedFloat32Array()
var calib_enabled := true

var xr_active := false
var xr_origin: XROrigin3D
var xr_camera: XRCamera3D
var desktop_camera: Camera3D

var _filters := [OneEuro.new(), OneEuro.new(), OneEuro.new()]
var _tracker_logged := false
var _flip_checked := 0
var _flip := false
# Stats logged every 5 s so we can tell whether eye data is real and moving.
var _stat_t := 0.0
var _stat_frames := 0
var _stat_eye_frames := 0
var _stat_dev_sum := 0.0
var _stat_dev_max := 0.0


func _ready() -> void:
	load_calibration()


func sync_head() -> void:
	for f in _filters:
		f.reset()
	_last_raw = Vector3.ZERO
	if xr_active and is_instance_valid(xr_camera):
		var ht := xr_camera.global_transform
		head_origin = ht.origin
		head_basis = ht.basis.orthonormalized()
		head_dir = -head_basis.z
		origin = head_origin
		var eye: Variant = null if force_head else _read_eye()
		if eye != null:
			var raw: Vector3 = -(eye as Transform3D).basis.z.normalized()
			_check_flip(raw)
			if _flip:
				raw = -raw
			raw_dir = raw
			raw_valid = true
			if calib_enabled and calib.size() == 6:
				raw = apply_calibration(raw)
			dir = raw
			source = "eyes"
		else:
			raw_valid = false
			dir = head_dir
			source = "head"
	elif is_instance_valid(desktop_camera):
		var mp := get_viewport().get_mouse_position()
		origin = desktop_camera.project_ray_origin(mp)
		dir = desktop_camera.project_ray_normal(mp)
		head_origin = desktop_camera.global_position
		head_basis = desktop_camera.global_basis.orthonormalized()
		head_dir = -head_basis.z
		raw_dir = dir
		raw_valid = true
		source = "mouse"


func update(delta: float) -> void:
	raw_valid = false
	eye_fresh = false
	if xr_active:
		var ht := xr_camera.global_transform
		head_origin = ht.origin
		head_basis = ht.basis.orthonormalized()
		head_dir = -head_basis.z
		var eye: Variant = null if force_head else _read_eye()
		if eye != null:
			var r: Vector3 = -(eye as Transform3D).basis.z.normalized()
			# A runtime may repeat the last value while the eyes are closed.
			if r.is_equal_approx(_last_raw):
				eye = null
			_last_raw = r
		if eye == null:
			eye_gap += delta
		if eye == null and source == "eyes" and eye_gap < EYE_HOLD:
			# Brief gap (blink): hold the last eye direction.
			origin = head_origin
			_stats(delta)
			return
		if eye != null:
			eye_fresh = true
			eye_gap = 0.0
			var raw: Vector3 = -(eye as Transform3D).basis.z.normalized()
			_check_flip(raw)
			if _flip:
				raw = -raw
			raw_dir = raw
			raw_valid = true
			if calib_enabled and calib.size() == 6:
				raw = apply_calibration(raw)
			var dev := rad_to_deg(raw.angle_to(head_dir))
			_stat_eye_frames += 1
			_stat_dev_sum += dev
			_stat_dev_max = maxf(_stat_dev_max, dev)
			# Origin: the head. The gaze pose origin sits between the eyes anyway,
			# and using the head avoids surprises if a runtime reports an odd origin.
			origin = head_origin
			dir = _smooth(raw, delta)
			_set_source("eyes")
		else:
			origin = head_origin
			dir = head_dir
			_set_source("head")
		_stats(delta)
	else:
		var mp := get_viewport().get_mouse_position()
		origin = desktop_camera.project_ray_origin(mp)
		dir = desktop_camera.project_ray_normal(mp)
		head_origin = desktop_camera.global_position
		head_basis = desktop_camera.global_basis.orthonormalized()
		head_dir = -head_basis.z
		raw_dir = dir
		raw_valid = true
		_set_source("mouse")


# ---------------------------------------------------------------- calibration

## World direction -> head-local (yaw, pitch) in degrees. Yaw positive = right, pitch positive = up.
func to_head_angles(world_dir: Vector3) -> Vector2:
	var l := head_basis.inverse() * world_dir.normalized()
	return Vector2(rad_to_deg(atan2(l.x, -l.z)), rad_to_deg(asin(clampf(l.y, -1.0, 1.0))))


## Head-local (yaw, pitch) in degrees -> world direction.
func from_head_angles(a: Vector2) -> Vector3:
	var y := deg_to_rad(a.x)
	var p := deg_to_rad(a.y)
	return (head_basis * Vector3(sin(y) * cos(p), sin(p), -cos(y) * cos(p))).normalized()


func apply_calibration(world_dir: Vector3) -> Vector3:
	var a := to_head_angles(world_dir)
	return from_head_angles(correct_angles(a, calib))


static func correct_angles(a: Vector2, c: PackedFloat32Array) -> Vector2:
	if c.size() != 6:
		return a
	return Vector2(c[0] * a.x + c[1] * a.y + c[2], c[3] * a.x + c[4] * a.y + c[5])


func set_calibration(c: PackedFloat32Array, info := {}) -> void:
	calib = c
	var cfg := ConfigFile.new()
	cfg.set_value("calibration", "affine", Array(c))
	for k in info:
		cfg.set_value("calibration", k, info[k])
	cfg.save(CALIB_PATH)
	print("[calib] saved: ", c)


func clear_calibration() -> void:
	calib = PackedFloat32Array()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CALIB_PATH))
	print("[calib] cleared")


func load_calibration() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CALIB_PATH) != OK:
		return
	var arr: Array = cfg.get_value("calibration", "affine", [])
	if arr.size() == 6:
		calib = PackedFloat32Array(arr)
		print("[calib] loaded: ", calib)


func has_calibration() -> bool:
	return calib.size() == 6


# ---------------------------------------------------------------- internals

func _read_eye() -> Variant:
	var tracker := XRServer.get_tracker(EYE_TRACKER) as XRPositionalTracker
	if tracker == null:
		return null
	if not _tracker_logged:
		_tracker_logged = true
		print("[gaze] eye tracker present: ", tracker.name, " profile=", tracker.profile)
	var pose := tracker.get_pose(EYE_POSE)
	if pose == null or not pose.has_tracking_data:
		eye_confidence = 0
		return null
	eye_confidence = pose.tracking_confidence
	return xr_origin.global_transform * pose.get_adjusted_transform()


func _check_flip(raw: Vector3) -> void:
	# Sanity check on the first samples: eye gaze should point roughly where the
	# head points. If it's backwards, the axis convention differs.
	if _flip_checked >= 30:
		return
	_flip_checked += 1
	if rad_to_deg(raw.angle_to(head_dir)) > 110.0 and not _flip:
		_flip = true
		push_warning("[gaze] eye gaze points away from the head; flipping its axis")


func _set_source(s: String) -> void:
	if s != source:
		print("[gaze] source: %s -> %s" % [source, s])
		source = s
		for f in _filters:
			f.reset()


func _stats(delta: float) -> void:
	_stat_t += delta
	_stat_frames += 1
	if _stat_t < 5.0:
		return
	if _stat_eye_frames > 0:
		print("[gaze] last %.0fs: eye data %d/%d frames, eye-vs-head angle avg %.1f deg, max %.1f deg" % [
			_stat_t, _stat_eye_frames, _stat_frames, _stat_dev_sum / _stat_eye_frames, _stat_dev_max])
	else:
		print("[gaze] last %.0fs: no eye data (%d frames on head gaze)" % [_stat_t, _stat_frames])
	_stat_t = 0.0
	_stat_frames = 0
	_stat_eye_frames = 0
	_stat_dev_sum = 0.0
	_stat_dev_max = 0.0


func _smooth(raw: Vector3, delta: float) -> Vector3:
	var dt := maxf(delta, 1.0 / 240.0)
	return Vector3(
		_filters[0].filter(raw.x, dt),
		_filters[1].filter(raw.y, dt),
		_filters[2].filter(raw.z, dt)).normalized()


## Angle in degrees between the gaze ray and the direction to a world point.
func angle_to(pos: Vector3) -> float:
	return rad_to_deg(dir.angle_to(pos - origin))


## True if the gaze ray passes within `radius` metres of `pos`, plus a tolerance in degrees.
func is_looking_at(pos: Vector3, radius := 0.1, tolerance_deg := -1.0) -> bool:
	if tolerance_deg < 0.0:
		tolerance_deg = 2.5 if source == "eyes" else 1.5
	var to := pos - origin
	var angular_radius := rad_to_deg(atan2(radius, to.length()))
	return rad_to_deg(dir.angle_to(to)) <= angular_radius + tolerance_deg


func point_at(distance: float) -> Vector3:
	return origin + dir * distance


func label() -> String:
	match source:
		"eyes": return "EYE TRACKING" + (" (calibrated)" if calib_enabled and has_calibration() else "")
		"head": return "HEAD GAZE (no eye data)"
		_: return "MOUSE (desktop, no headset)"


## One Euro filter (Casiez et al.): steady during fixations, quick during saccades.
class OneEuro:
	var min_cutoff := 1.2
	var beta := 0.6
	var d_cutoff := 1.0
	var _x: Variant = null
	var _prev := 0.0
	var _dx := 0.0

	static func _alpha(cutoff: float, dt: float) -> float:
		var tau := 1.0 / (TAU * cutoff)
		return 1.0 / (1.0 + tau / dt)

	func filter(v: float, dt: float) -> float:
		if _x == null:
			_x = v
			_prev = v
			_dx = 0.0
			return v
		var d := (v - _prev) / dt
		_prev = v
		_dx = lerpf(_dx, d, _alpha(d_cutoff, dt))
		var cutoff := min_cutoff + beta * absf(_dx)
		_x = lerpf(float(_x), v, _alpha(cutoff, dt))
		return float(_x)

	func reset() -> void:
		_x = null
