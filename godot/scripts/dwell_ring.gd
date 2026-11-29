class_name DwellRing
extends MeshInstance3D
## A ring that fills clockwise from the top. Call set_progress(0..1).
## Drawn without depth test so it's always readable.

var radius := 0.06
var _last := -1.0
var _im := ImmediateMesh.new()


func _init(r := 0.06, color := Color(0.49, 0.95, 1.0, 0.95), full := false) -> void:
	radius = r
	mesh = _im
	var m := UI.unshaded(color, true)
	m.render_priority = 10
	material_override = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false
	if full:
		set_progress(1.0)


func set_progress(p: float) -> void:
	var q := roundf(clampf(p, 0.0, 1.0) * 48.0) / 48.0
	if q == _last:
		return
	_last = q
	_im.clear_surfaces()
	visible = q > 0.0
	if q <= 0.0:
		return
	var segs := maxi(2, int(48.0 * q))
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in segs + 1:
		var a := PI / 2.0 - TAU * q * float(i) / float(segs)
		var d := Vector3(cos(a), sin(a), 0.0)
		_im.surface_add_vertex(d * radius * 0.75)
		_im.surface_add_vertex(d * radius)
	_im.surface_end()
