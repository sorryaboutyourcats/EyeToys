class_name GazePanel
extends Node3D
## A flat text panel (quad + Label3D). If `on_select` is set, the menu treats
## it as a gaze button: look at it for `dwell_time` seconds, or look + trigger.
## The panel's front faces +Z; orient it with look_at(target, Vector3.UP, true).

var size := Vector2(0.6, 0.3)
var label: Label3D
var bg: MeshInstance3D
var ring: DwellRing
var dwell := 0.0
var dwell_time := 1.0
var enabled_at := 0.0
var on_select: Callable = Callable()
var _bg_mat: StandardMaterial3D
var _base_color: Color


func _init(p_size := Vector2(0.6, 0.3), text := "", font_size := 44, bg_color := Color(0.08, 0.09, 0.13, 0.85)) -> void:
	size = p_size
	_base_color = bg_color
	bg = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	bg.mesh = q
	_bg_mat = UI.unshaded(bg_color)
	bg.material_override = _bg_mat
	bg.visible = bg_color.a > 0.0
	add_child(bg)

	label = Label3D.new()
	label.text = text
	label.font_size = font_size
	label.pixel_size = 0.0015
	label.width = size.x / label.pixel_size * 0.92
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.position.z = 0.003
	label.render_priority = 2
	label.outline_size = 0
	label.modulate = Color(0.92, 0.94, 0.97)
	add_child(label)

	ring = DwellRing.new(0.05)
	ring.position = Vector3(size.x / 2.0 - 0.06, size.y / 2.0 - 0.06, 0.006)
	add_child(ring)


func set_text(t: String) -> void:
	label.text = t


func set_accent(on: bool, color := Color(1.0, 0.83, 0.3)) -> void:
	_bg_mat.albedo_color = _base_color.lerp(color, 0.25) if on else _base_color


func set_hover(on: bool) -> void:
	var target := 1.05 if on else 1.0
	scale = scale.lerp(Vector3.ONE * target, 0.25)
