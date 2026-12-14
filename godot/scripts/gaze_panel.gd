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
var _xp_mat: ShaderMaterial
var _xp_hover := 0.0
var _xp_kind := ""
var _xp_dark := true
var border_sweep := false:
	set(v):
		border_sweep = v
		if _xp_mat:
			_xp_mat.set_shader_parameter("border_sweep_mode", 1.0 if v else 0.0)
var wiggle_on_dwell := false
var wiggle_scale := 1.0
var _rest_pos := Vector3.ZERO
var _rest_pos_set := false
var _wiggle_t := 0.0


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
	label.font = UI.font()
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


## Fill the card with a picture and move the text into a caption strip along the top.
func set_image(tex: Texture2D) -> void:
	if tex == null:
		return
	var strip := 0.085
	var img := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size.x - 0.03, size.y - strip - 0.02)
	img.mesh = q
	var m := UI.unshaded(Color(1, 1, 1), false, false)
	m.albedo_texture = tex
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	m.render_priority = 1
	img.material_override = m
	img.position = Vector3(0, -strip * 0.5 + 0.005, 0.002)
	add_child(img)
	label.position = Vector3(-size.x * 0.5 + 0.03, size.y * 0.5 - strip * 0.5 - 0.004, 0.003)      # (left-aligned text starts at the node)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	ring.position = Vector3(size.x / 2.0 - 0.06, size.y / 2.0 - strip - 0.07, 0.006)


func set_text(t: String) -> void:
	label.text = t


func set_accent(on: bool, color := Color(1.0, 0.83, 0.3)) -> void:
	if _bg_mat:
		_bg_mat.albedo_color = _base_color.lerp(color, 0.25) if on else _base_color


func set_hover(on: bool) -> void:
	var target := (1.04 if _xp_kind != "" else 1.05) if on else 1.0
	scale = scale.lerp(Vector3.ONE * target, 0.25)
	if _xp_mat:
		_xp_hover = lerpf(_xp_hover, 1.0 if on else 0.0, 0.28)
		_xp_mat.set_shader_parameter("hover", _xp_hover)


func set_dwell_progress(p: float) -> void:
	var v := clampf(p, 0.0, 1.0)
	if border_sweep:
		ring.set_progress(0.0)
		if _xp_mat:
			_xp_mat.set_shader_parameter("dwell", v)
	else:
		ring.set_progress(v)
		if _xp_mat:
			_xp_mat.set_shader_parameter("dwell", 0.0)


func update_wiggle(delta: float, active: bool) -> void:
	if not _rest_pos_set:
		_rest_pos = position
		_rest_pos_set = true
	if wiggle_on_dwell and active and dwell > 0.0:
		_wiggle_t += delta
		var p := clampf(dwell / maxf(dwell_time, 0.1), 0.0, 1.0)
		var freq := lerpf(8.0, 14.0, wiggle_scale) + lerpf(8.0, 18.0, wiggle_scale) * p
		rotation.z = sin(_wiggle_t * freq) * (0.045 + 0.095 * p) * wiggle_scale
		position = _rest_pos + Vector3(cos(_wiggle_t * 23.0), sin(_wiggle_t * 19.0), 0.0) * (0.004 * p * wiggle_scale)
	else:
		_wiggle_t = 0.0
		rotation.z = lerpf(rotation.z, 0.0, 0.35)
		position = position.lerp(_rest_pos, 0.35)


func set_xp_dark(dark: bool) -> void:
	_xp_dark = dark
	if _xp_mat:
		_xp_mat.set_shader_parameter("dark_mode", 1.0 if dark else 0.0)
	match _xp_kind:
		"button":
			label.modulate = Color(0.92, 0.95, 1.0) if dark else Color(0.06, 0.08, 0.14)
		"start":
			label.modulate = Color(1.0, 1.0, 1.0)
			label.outline_size = 5
			label.outline_modulate = Color(0.03, 0.16, 0.03, 0.92)
		"card", "taskbar", "tray", "window", "min_btn", "close_btn":
			label.modulate = Color(1.0, 1.0, 1.0)
			label.outline_size = 4
			label.outline_modulate = Color(0.18, 0.02, 0.02, 0.9) if _xp_kind == "close_btn" else Color(0.0, 0.12, 0.42, 0.85)


## Style this panel as a Windows XP widget: "button", "start", "card", "window", "taskbar", "tray", "min_btn", or "close_btn".
func apply_xp_style(kind: String, dark := true) -> void:
	_xp_kind = kind
	_xp_dark = dark
	var kind_idx: int = {"button": 0, "start": 1, "card": 2, "window": 3, "taskbar": 4, "tray": 5, "min_btn": 6, "close_btn": 7}.get(kind, 0)
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_back;
uniform int kind = 0;
uniform vec2 panel_size = vec2(0.6, 0.3);
uniform float title_h = 0.085;
uniform float corner_r = 0.018;
uniform float hover = 0.0;
uniform float dwell = 0.0;
uniform float border_sweep_mode = 0.0;
uniform float dark_mode = 1.0;

void fragment() {
	vec2 p = UV * panel_size;
	vec2 hs = panel_size * 0.5;
	float r = (kind >= 4 && kind <= 5) ? 0.008 : corner_r;
	vec2 q = abs(p - hs) - (hs - vec2(r));
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
	if (d > 0.0) discard;

	float y = UV.y;
	vec3 col = vec3(0.12);

	if (kind == 0) {
		// XP button (light cream/silver vs dark slate Royale Noir)
		vec3 top_l = vec3(0.99, 0.99, 0.98);
		vec3 mid_l = vec3(0.945, 0.935, 0.89);
		vec3 bot_l = vec3(0.835, 0.815, 0.755);
		vec3 top_d = vec3(0.22, 0.26, 0.34);
		vec3 mid_d = vec3(0.14, 0.17, 0.23);
		vec3 bot_d = vec3(0.09, 0.11, 0.16);
		vec3 cl = y < 0.45 ? mix(top_l, mid_l, y / 0.45) : mix(mid_l, bot_l, (y - 0.45) / 0.55);
		vec3 cd = y < 0.45 ? mix(top_d, mid_d, y / 0.45) : mix(mid_d, bot_d, (y - 0.45) / 0.55);
		col = mix(cl, cd, dark_mode);
		if (d > -0.012 && hover > 0.05) col = mix(col, vec3(0.98, 0.72, 0.20), hover * 0.9);
		vec3 b_col = mix(vec3(0.0, 0.24, 0.46), vec3(0.32, 0.48, 0.72), dark_mode);
		if (d > -0.005) col = mix(b_col, vec3(0.98, 0.66, 0.14), hover * 0.8);
	} else if (kind == 1) {
		// XP green Start / Calibrate button
		vec3 top_l = vec3(0.36, 0.78, 0.30);
		vec3 mid_l = vec3(0.20, 0.60, 0.18);
		vec3 bot_l = vec3(0.11, 0.42, 0.10);
		vec3 top_d = vec3(0.20, 0.56, 0.22);
		vec3 mid_d = vec3(0.12, 0.40, 0.14);
		vec3 bot_d = vec3(0.07, 0.28, 0.09);
		vec3 cl = y < 0.38 ? mix(top_l, mid_l, y / 0.38) : mix(mid_l, bot_l, (y - 0.38) / 0.62);
		vec3 cd = y < 0.38 ? mix(top_d, mid_d, y / 0.38) : mix(mid_d, bot_d, (y - 0.38) / 0.62);
		col = mix(cl, cd, dark_mode);
		col = mix(col, col + vec3(0.11, 0.13, 0.07), hover);
		if (d > -0.005) col = mix(vec3(0.08, 0.30, 0.07), vec3(0.26, 0.65, 0.28), dark_mode * 0.7);
	} else if (kind == 2 || kind == 3) {
		// XP window / game card (no fake close squares!)
		vec3 body_c = mix(vec3(0.925, 0.914, 0.847), vec3(0.08, 0.10, 0.14), dark_mode);
		vec3 bar_hi = mix(vec3(0.22, 0.54, 0.96), vec3(0.14, 0.36, 0.66), dark_mode);
		vec3 bar_mid = mix(vec3(0.01, 0.32, 0.86), vec3(0.07, 0.19, 0.40), dark_mode);
		vec3 bar_bot = mix(vec3(0.0, 0.22, 0.72), vec3(0.04, 0.12, 0.28), dark_mode);
		float bar_t = clamp(p.y / max(title_h, 0.001), 0.0, 1.0);
		vec3 bar_c = bar_t < 0.25 ? mix(bar_hi, bar_mid, bar_t / 0.25) : mix(bar_mid, bar_bot, (bar_t - 0.25) / 0.75);
		col = p.y <= title_h ? bar_c : body_c;
		if (d > -0.012 && hover > 0.05 && kind == 2 && border_sweep_mode < 0.5) col = mix(col, vec3(0.98, 0.72, 0.20), hover * 0.9);
		vec3 b_col = mix(vec3(0.0, 0.31, 0.84), vec3(0.20, 0.44, 0.76), dark_mode);
		if (d > -0.006) col = border_sweep_mode > 0.5 ? b_col : mix(b_col, vec3(0.98, 0.70, 0.16), hover * 0.8);
		if (kind == 2 && border_sweep_mode > 0.5 && dwell > 0.001) {
			float diag = (UV.x + UV.y) * 0.5;
			float swept = smoothstep(dwell + 0.04, dwell - 0.05, diag);
			float head = exp(-pow((diag - dwell) / 0.055, 2.0));
			if (d > -0.018) {
				vec3 glow_col = mix(vec3(1.0, 0.70, 0.14), vec3(1.0, 0.97, 0.62), head);
				float edge_boost = d > -0.007 ? 1.0 : 0.90;
				col = mix(col, glow_col, clamp(swept * edge_boost + head * 0.7, 0.0, 1.0));
			}
		}
	} else if (kind == 4) {
		// XP glossy taskbar
		vec3 hi = mix(vec3(0.24, 0.56, 0.96), vec3(0.12, 0.24, 0.44), dark_mode);
		vec3 mid = mix(vec3(0.11, 0.37, 0.82), vec3(0.06, 0.14, 0.28), dark_mode);
		vec3 bot = mix(vec3(0.07, 0.27, 0.66), vec3(0.04, 0.09, 0.20), dark_mode);
		col = y < 0.22 ? mix(hi, mid, y / 0.22) : mix(mid, bot, (y - 0.22) / 0.78);
		if (d > -0.004) col = mix(vec3(0.05, 0.20, 0.52), vec3(0.18, 0.36, 0.62), dark_mode);
	} else if (kind == 5) {
		// XP system tray / minimized tab
		vec3 hi = mix(vec3(0.15, 0.62, 0.92), vec3(0.12, 0.36, 0.64), dark_mode);
		vec3 mid = mix(vec3(0.05, 0.48, 0.84), vec3(0.07, 0.22, 0.42), dark_mode);
		vec3 bot = mix(vec3(0.04, 0.38, 0.74), vec3(0.05, 0.16, 0.32), dark_mode);
		col = y < 0.28 ? mix(hi, mid, y / 0.28) : mix(mid, bot, (y - 0.28) / 0.72);
		col = mix(col, col + vec3(0.10, 0.14, 0.18), hover * 0.8);
		if (d > -0.004) col = mix(vec3(0.03, 0.28, 0.58), vec3(0.98, 0.72, 0.20), hover * 0.85);
	} else if (kind == 6) {
		// XP blue minimize titlebar button
		vec3 hi = mix(vec3(0.32, 0.64, 0.99), vec3(0.20, 0.46, 0.82), dark_mode);
		vec3 bot = mix(vec3(0.06, 0.32, 0.78), vec3(0.08, 0.22, 0.48), dark_mode);
		col = mix(hi, bot, y);
		col = mix(col, vec3(0.98, 0.74, 0.24), hover * 0.45);
		if (d > -0.005) col = mix(vec3(0.82, 0.90, 1.0), vec3(1.0, 0.82, 0.3), hover);
	} else {
		// XP red close titlebar button
		vec3 hi = vec3(0.94, 0.42, 0.34);
		vec3 bot = vec3(0.74, 0.14, 0.10);
		col = mix(hi, bot, y);
		col = mix(col, vec3(1.0, 0.52, 0.36), hover * 0.5);
		if (d > -0.005) col = mix(vec3(1.0, 0.82, 0.78), vec3(1.0, 0.86, 0.36), hover);
	}

	ALBEDO = col;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.render_priority = -2 if kind == "window" else 0
	sm.set_shader_parameter("kind", kind_idx)
	sm.set_shader_parameter("panel_size", size)
	sm.set_shader_parameter("title_h", 0.11 if kind == "window" else 0.085)
	sm.set_shader_parameter("corner_r", 0.012 if (kind == "min_btn" or kind == "close_btn") else (0.018 if kind != "button" else 0.022))
	sm.set_shader_parameter("hover", 0.0)
	sm.set_shader_parameter("dwell", 0.0)
	sm.set_shader_parameter("border_sweep_mode", 1.0 if border_sweep else 0.0)
	sm.set_shader_parameter("dark_mode", 1.0 if dark else 0.0)
	_xp_mat = sm
	_bg_mat = null
	bg.material_override = sm
	bg.visible = true
	set_xp_dark(dark)
