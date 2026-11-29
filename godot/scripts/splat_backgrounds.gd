class_name SplatBackgrounds
extends Node3D
## Loads any Gaussian splat file as a background, at runtime (no editor import).
##
## Drop .ply / .compressed.ply / .sog / .splat files into any of:
##   - godot/splats/            (in the repo, when running from the Godot editor)
##   - <game folder>/splats/    (next to an exported build)
##   - user://splats/           (path is printed at startup)
## SuperSplat (superspl.at) can export all of these. .spz is not supported.
##
## First load decodes the file on a worker thread and caches the result in
## user://splat_cache/, so later loads are fast.
##
## Optional sidecar "<file name>.json" next to the splat to adjust placement:
##   {"position": [0, 1.5, 0], "rotation_deg": [0, 90, 0], "scale": 1.0}
## position = where the splat's centre goes (default: 1.5 m up, around the player).

signal status_changed(text: String)
signal background_changed(active: bool)

const BinaryPlyReader = preload("res://addons/gdgs/importers/parsers/binary_ply_reader.gd")
const Builder = preload("res://addons/gdgs/importers/builders/gaussian_resource_builder.gd")
const StandardPlyDecoder = preload("res://addons/gdgs/importers/decoders/standard_ply_decoder.gd")
const CompressedPlyDecoder = preload("res://addons/gdgs/importers/decoders/compressed_ply_decoder.gd")
const SplatDecoder = preload("res://addons/gdgs/importers/decoders/splat_decoder.gd")
const SogDecoder = preload("res://addons/gdgs/importers/decoders/sog_decoder.gd")

const EXTENSIONS := ["ply", "sog", "splat"]
const DEFAULT_POSITION := Vector3(0, 1.5, 0)
const LARGE_SPLAT_COUNT := 1_500_000

var files: PackedStringArray = []
var index := -1  # -1 = no background
var splat_node: Node3D = null
var loading := false

var _task := -1
var _cached_path := ""
var _loading_file := ""
var _result := {}
var _t0 := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://splats")
	DirAccess.make_dir_recursive_absolute("user://splat_cache")
	print("[splat] drop splat files into: ", ProjectSettings.globalize_path("user://splats"))
	scan()


func scan() -> void:
	files.clear()
	var seen := {}
	for dir_path in _search_dirs():
		var d := DirAccess.open(dir_path)
		if d == null:
			continue
		for f in d.get_files():
			if f.get_extension().to_lower() in EXTENSIONS:
				var full := dir_path.path_join(f)
				if not seen.has(f):
					seen[f] = true
					files.append(full)
	print("[splat] found %d splat file(s): %s" % [files.size(), ", ".join(Array(files).map(func(p): return p.get_file()))])


func _search_dirs() -> PackedStringArray:
	return PackedStringArray([
		"res://splats",
		OS.get_executable_path().get_base_dir().path_join("splats"),
		"user://splats",
	])


func current_name() -> String:
	if loading:
		return "loading %s…" % _loading_file.get_file()
	if index < 0 or index >= files.size():
		return "none"
	return files[index].get_file()


## Advance to the next background (none -> file 1 -> file 2 -> ... -> none).
func cycle() -> void:
	if loading:
		return
	scan()
	if files.is_empty():
		index = -1
		status_changed.emit("No splat files found. See splats/README.md")
		return
	index += 1
	if index >= files.size():
		index = -1
		clear()
		status_changed.emit("Background: none")
		return
	load_file(files[index])


func clear() -> void:
	if splat_node:
		splat_node.queue_free()
		splat_node = null
	background_changed.emit(false)


func load_file(path: String) -> void:
	if loading:
		return
	loading = true
	_loading_file = path
	_t0 = Time.get_ticks_msec()
	_result = {}
	status_changed.emit("Loading %s…" % path.get_file())
	var cache := _cache_path(path)
	if FileAccess.file_exists(cache):
		print("[splat] loading cached ", path.get_file())
		_cached_path = cache
		ResourceLoader.load_threaded_request(cache, "", true)
	else:
		print("[splat] decoding ", path, " (first load; cached afterwards)")
		_cached_path = ""
		_task = WorkerThreadPool.add_task(_decode_task.bind(path, cache), false, "decode splat")


func _process(_delta: float) -> void:
	if not loading:
		return
	var res: Resource = null
	if _cached_path != "":
		var st := ResourceLoader.load_threaded_get_status(_cached_path)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			res = ResourceLoader.load_threaded_get(_cached_path)
		else:
			_fail("cache unreadable; delete user://splat_cache and retry")
			return
	else:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		if not _result.get("ok", false):
			_fail(str(_result.get("message", "decode failed")))
			return
		res = _result["resource"]
	loading = false
	_apply(res, _loading_file)


func _decode_task(path: String, cache: String) -> void:
	var dec := _decode_source(path)
	if not dec.get("ok", false):
		_result = {"ok": false, "message": dec.get("message", "decode failed")}
		return
	var built := Builder.build(dec["canonical"])
	if not built.get("ok", false):
		_result = {"ok": false, "message": built.get("message", "build failed")}
		return
	var err := ResourceSaver.save(built["resource"], cache)
	if err != OK:
		push_warning("[splat] could not write cache %s: %s" % [cache, error_string(err)])
	_result = {"ok": true, "resource": built["resource"]}


# Mirrors gdgs's import plugin (which is editor-only) so files load at runtime.
func _decode_source(path: String) -> Dictionary:
	var lower := path.to_lower()
	if lower.ends_with(".splat"):
		return SplatDecoder.decode(path)
	if lower.ends_with(".sog"):
		return SogDecoder.decode(path)
	if lower.ends_with(".ply"):
		var header := BinaryPlyReader.read(path, false)
		if not header.get("ok", false):
			return header
		if _is_compressed_ply(path, header):
			return CompressedPlyDecoder.decode(path)
		return StandardPlyDecoder.decode(path)
	return {"ok": false, "message": "Unsupported splat file: %s" % path.get_file()}


func _is_compressed_ply(path: String, header: Dictionary) -> bool:
	if path.to_lower().ends_with(".compressed.ply"):
		return true
	var chunk := BinaryPlyReader.get_element(header, "chunk")
	var vertex := BinaryPlyReader.get_element(header, "vertex")
	if chunk.is_empty() or vertex.is_empty():
		return false
	var pm: Dictionary = vertex.get("property_map", {})
	return pm.has("packed_position") and pm.has("packed_rotation") and pm.has("packed_scale") and pm.has("packed_color")


func _apply(res: Resource, path: String) -> void:
	clear()
	var node := GaussianSplatNode.new()
	node.name = "SplatBackground"
	add_child(node)
	node.gaussian = res

	var cfg := _read_sidecar(path)
	var rot: Array = cfg.get("rotation_deg", [0, 0, 0])
	var pos: Array = cfg.get("position", [DEFAULT_POSITION.x, DEFAULT_POSITION.y, DEFAULT_POSITION.z])
	var s := float(cfg.get("scale", 1.0))
	var user_basis := Basis.from_euler(Vector3(deg_to_rad(rot[0]), deg_to_rad(rot[1]), deg_to_rad(rot[2])))
	var correction := GaussianSplatNode.get_model_orientation_correction().basis
	node.transform = Transform3D((user_basis * correction).scaled(Vector3.ONE * s), Vector3(pos[0], pos[1], pos[2]))
	splat_node = node

	var count := int(res.get("point_count"))
	var ms := Time.get_ticks_msec() - _t0
	print("[splat] %s: %d splats, ready in %d ms" % [path.get_file(), count, ms])
	if count > LARGE_SPLAT_COUNT:
		push_warning("[splat] %s has %d splats; above ~%d the frame rate may drop. Crop or decimate it in SuperSplat." % [path.get_file(), count, LARGE_SPLAT_COUNT])
	status_changed.emit("Background: %s (%s splats)" % [path.get_file(), _short(count)])
	background_changed.emit(true)


func _fail(message: String) -> void:
	loading = false
	index = -1
	push_error("[splat] failed to load %s: %s" % [_loading_file, message])
	status_changed.emit("Couldn't load %s" % _loading_file.get_file())


func _cache_path(path: String) -> String:
	var key := "%s|%d|%d" % [path, FileAccess.get_modified_time(path), _file_size(path)]
	return "user://splat_cache/%s.res" % key.md5_text()


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f else 0


func _read_sidecar(path: String) -> Dictionary:
	for candidate in [path + ".json", path.get_basename() + ".json"]:
		if FileAccess.file_exists(candidate):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(candidate))
			if data is Dictionary:
				print("[splat] using placement from ", candidate.get_file())
				return data
			push_warning("[splat] ignoring invalid JSON in " + candidate)
	return {}


static func _short(n: int) -> String:
	if n >= 1_000_000:
		return "%.1fM" % (n / 1_000_000.0)
	if n >= 1000:
		return "%dk" % (n / 1000)
	return str(n)
