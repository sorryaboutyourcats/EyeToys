class_name UI
extends RefCounted
## Small helpers shared by the menu and the games.


static func unshaded(color: Color, no_depth := false, transparent := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	if transparent or color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = no_depth
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Yaw (radians) of a direction, in Godot's convention: rotation.y that makes
## a node's -Z point along `dir`.
static func yaw_of(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)


## World position at yaw/pitch (degrees, yaw positive = to the right) and
## distance from `center`, relative to a base yaw (usually the head's yaw when
## the game started). Keep yaw within about ±25 and pitch within about ±15 so
## targets sit where the eyes reach comfortably without turning the head.
static func place(center: Vector3, base_yaw: float, yaw_deg: float, pitch_deg: float, dist: float) -> Vector3:
	var yaw := base_yaw - deg_to_rad(yaw_deg)
	var pitch := deg_to_rad(pitch_deg)
	return center + Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)) * dist


static var _font: Font = null

## The one font for every panel, card and HUD: Comic Sans where the system has it (or a look-alike), else
## the bundled Comic Neue (assets/fonts, SIL Open Font License). Comic Sans itself cannot be bundled.
static func font() -> Font:
	if _font == null:
		var names := PackedStringArray(["Comic Sans MS", "Comic Sans", "Comic Neue", "Chalkboard SE", "Comic Relief"])
		var bundled: Font = null
		if ResourceLoader.exists("res://assets/fonts/ComicNeue-Bold.ttf"):
			bundled = load("res://assets/fonts/ComicNeue-Bold.ttf")
		var installed := false
		for n in names:
			var path := OS.get_system_font_path(n)
			installed = installed or (path != "" and (path.to_lower().contains("comic") or path.to_lower().contains("chalk")))
		if installed or bundled == null:
			var sf := SystemFont.new()
			sf.font_names = names
			sf.font_weight = 700
			if bundled != null:
				sf.fallbacks = [bundled]
			_font = sf
		else:
			_font = bundled
		print("[ui] font: %s" % ("system Comic Sans (or a look-alike)" if installed else ("bundled Comic Neue" if bundled != null else "system default")))
	return _font


# ---------------------------------------------------------------- units
## "mph" (the default) or "km" (setting ui/units; the Options page switches it). Games keep metres and m/s
## inside and only format through these.
static func units() -> String:
	return "km" if str(get_setting("ui", "units", "mph")) == "km" else "mph"


static func set_units(u: String) -> void:
	set_setting("ui", "units", u)


## A speed in m/s as text: "187 mph" or "300 km/h".
static func fmt_speed(mps: float) -> String:
	if units() == "km":
		return "%d km/h" % roundi(mps * 3.6)
	return "%d mph" % roundi(mps * 2.23694)


## A distance in metres as text: "0.52 mi" or "0.84 km".
static func fmt_dist(m: float) -> String:
	if units() == "km":
		return "%.2f km" % (m / 1000.0)
	return "%.2f mi" % (m / 1609.344)


static var _best: ConfigFile = null

static func get_best(id: String) -> int:
	_load_best()
	return int(_best.get_value("best", id, 0))


static func set_best(id: String, value: int) -> void:
	_load_best()
	_best.set_value("best", id, value)
	_best.save("user://best.cfg")


static func _load_best() -> void:
	if _best == null:
		_best = ConfigFile.new()
		_best.load("user://best.cfg")


static var _settings: ConfigFile = null

static func get_setting(section: String, key: String, default: Variant) -> Variant:
	if _settings == null:
		_settings = ConfigFile.new()
		_settings.load("user://settings.cfg")
	if not _settings.has_section_key(section, key):
		return default      # (get_value logs an error for a missing key with a null default)
	return _settings.get_value(section, key, default)


static func set_setting(section: String, key: String, value: Variant) -> void:
	get_setting(section, key, null)
	_settings.set_value(section, key, value)
	_settings.save("user://settings.cfg")
