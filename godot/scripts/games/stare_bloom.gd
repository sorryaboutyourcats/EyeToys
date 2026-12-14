extends Node3D
## STARE BLOOM - passthrough with psychedelic blooms that grow from wherever you
## stare. Hold your gaze on one spot: a bloom appears and keeps growing bigger
## and trippier. Look somewhere new and that spot gets its own style and colour
## family (drip, twirl, ripples, kaleidoscope, melt). Old blooms fade slowly.
## Your eyes also leave a glowing rainbow trail: move them in a circle and a
## circle is drawn. No score and no text; a small Exit card on the floor (or Esc) returns to the menu.

const ID := "bloom"
const TITLE := "Stare Bloom"
const BLURB := "Passthrough. Stare at any spot\nand watch it bloom.\nNew spot, new colours."
const PASSTHROUGH := true
const ENDLESS := true
const HIDE_CURSOR := true
const SEIZURE_WARNING := "PHOTOSENSITIVITY / SEIZURE WARNING\n\nStare Bloom contains bright, colorful, swirling\npsychedelic patterns that may trigger seizures\nin people with photosensitive epilepsy.\n\nPress both analog sticks in (or look at Exit on the floor)\nto stop at any time. Continue?"

const MAX_BLOOMS := 8
const FIXATION_DEG := 3.5       # gaze within this of the fixation centre counts as staring
const START_AFTER := 0.35       # seconds of steady stare before a bloom starts
const MERGE_DEG := 6.0          # staring near an existing bloom grows that one
const GROW_RATE := 0.22         # strength per second of staring
const GROW_ACCEL := 0.06        # ...and it accelerates the longer you stare
const FADE_RATE := 0.05         # strength per second once you look away
const MAX_STRENGTH := 4.0

const TRAIL_LIFE := 1.2         # seconds a trail point lasts
const TRAIL_DIST := 2.2         # metres from the head the trail is drawn at
const TRAIL_WIDTH := 0.022      # half-width at the newest point (metres)
const TRAIL_MIN_STEP := 0.4     # degrees of eye movement between trail points

var ctx
var gaze: Gaze
var sphere: MeshInstance3D
var mat: ShaderMaterial
var blooms: Array = []   # {dir: Vector3, strength, style, family, age, seed, stare}
var fix_dir := Vector3.FORWARD
var fix_time := 0.0
var active: Dictionary = {}
var next_style := 0
var next_family := 0
var trail: Array = []   # {dir: Vector3, t: float}, newest last
var trail_mesh := ImmediateMesh.new()
var trail_hue := 0.0
var clock := 0.0


func start(p_ctx) -> void:
	ctx = p_ctx
	gaze = ctx.gaze
	mat = ShaderMaterial.new()
	mat.shader = preload("res://shaders/stare_bloom.gdshader")
	mat.render_priority = 20
	sphere = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 3.0
	sm.height = 6.0
	sm.radial_segments = 48
	sm.rings = 24
	sphere.mesh = sm
	sphere.material_override = mat
	sphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sphere.extra_cull_margin = 100.0
	add_child(sphere)

	var trail_node := MeshInstance3D.new()
	trail_node.mesh = trail_mesh
	trail_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail_node.extra_cull_margin = 100.0
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.vertex_color_use_as_albedo = true
	tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	tm.cull_mode = BaseMaterial3D.CULL_DISABLED
	tm.no_depth_test = true
	tm.render_priority = 25   # over the blooms
	trail_node.material_override = tm
	add_child(trail_node)
	fix_dir = gaze.dir
	next_style = randi() % 5
	next_family = randi() % 6
	if not ctx.passthrough_active:
		print("[bloom] passthrough isn't available here: the virtual room is shown")
	# No text on screen: only a small Exit card lying on the floor in front of you, tilted up at you
	# (about 45 degrees down; look at it to go back to the menu).
	var exit := GazePanel.new(Vector2(0.16, 0.085), "Exit", 22)
	exit.ring.scale = Vector3.ONE * 0.45
	exit.ring.position = Vector3(0.055, 0.02, 0.006)
	ctx.add_card(self, exit, 1.5, ctx.show_menu)
	var exit_eye := Vector3(0.0, gaze.head_origin.y, 0.0)
	var down := atan2(exit_eye.y - 0.03, 1.5)      # so it lands on the floor 1.5 m ahead
	exit.global_position = UI.place(exit_eye, 0.0, 0.0, -rad_to_deg(down), 1.5 / cos(down))
	exit.look_at(exit_eye, Vector3.UP, true)


func tick(delta: float) -> void:
	sphere.global_position = gaze.head_origin
	clock += delta
	_update_trail(delta)

	# Fixation tracking: staying near the same spot = staring.
	var g := gaze.dir
	if rad_to_deg(g.angle_to(fix_dir)) < FIXATION_DEG:
		fix_time += delta
		fix_dir = fix_dir.slerp(g, minf(1.0, delta * 2.0)).normalized()  # follow tiny drift
	else:
		fix_dir = g
		fix_time = 0.0
		active = {}

	if fix_time > START_AFTER and active.is_empty():
		active = _bloom_at(fix_dir)

	for b in blooms:
		b.age += delta
		if is_same(b, active):
			b.stare += delta
			b.strength = minf(MAX_STRENGTH, b.strength + delta * (GROW_RATE + GROW_ACCEL * b.stare))
		else:
			b.strength = maxf(0.0, b.strength - delta * FADE_RATE * (1.0 + b.strength * 0.5))
	blooms = blooms.filter(func(b): return b.strength > 0.0 or is_same(b, active))
	_upload()


func _bloom_at(d: Vector3) -> Dictionary:
	for b in blooms:
		if rad_to_deg(d.angle_to(b.dir)) < MERGE_DEG:
			return b
	var b := {"dir": d, "strength": 0.05, "style": next_style, "family": next_family,
		"age": 0.0, "seed": randf(), "stare": 0.0}
	# Next spot: a different style and a different colour family.
	next_style = (next_style + 1 + randi() % 4) % 5
	next_family = (next_family + 1 + randi() % 5) % 6
	if blooms.size() >= MAX_BLOOMS:
		var weakest := 0
		for i in blooms.size():
			if blooms[i].strength < blooms[weakest].strength:
				weakest = i
		blooms.remove_at(weakest)
	blooms.append(b)
	print("[bloom] new bloom style=%d family=%d" % [b.style, b.family])
	ctx.sfx.play("blink")
	return b


func _upload() -> void:
	var dirs := PackedVector4Array()
	var params := PackedVector4Array()
	for i in MAX_BLOOMS:
		if i < blooms.size():
			var b: Dictionary = blooms[i]
			dirs.append(Vector4(b.dir.x, b.dir.y, b.dir.z, b.strength))
			params.append(Vector4(b.style, b.family, b.age, b.seed))
		else:
			dirs.append(Vector4.ZERO)
			params.append(Vector4.ZERO)
	mat.set_shader_parameter("bloom_count", blooms.size())
	mat.set_shader_parameter("bloom_dir", dirs)
	mat.set_shader_parameter("bloom_params", params)


## Eye trail: a ribbon through recent gaze directions, world-locked, drawn at a
## fixed distance from the head. Colour cycles along it; it fades and thins
## with age. Points are only added when the eyes move, so a steady stare lets
## the trail melt away (and the bloom take over).
func _update_trail(delta: float) -> void:
	if gaze.source != "eyes" and gaze.source != "mouse":
		trail.clear()
		trail_mesh.clear_surfaces()
		return
	var d := gaze.dir
	if trail.is_empty() or rad_to_deg(d.angle_to(trail[-1].dir)) > TRAIL_MIN_STEP:
		trail_hue = fmod(trail_hue + 0.012, 1.0)
		trail.append({"dir": d, "t": clock, "hue": trail_hue})
	while not trail.is_empty() and clock - trail[0].t > TRAIL_LIFE:
		trail.pop_front()

	trail_mesh.clear_surfaces()
	if trail.size() < 2:
		return
	var head := gaze.head_origin
	trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in trail.size():
		var p: Dictionary = trail[i]
		var pos: Vector3 = head + p.dir * TRAIL_DIST
		var nxt: Vector3 = head + trail[mini(i + 1, trail.size() - 1)].dir * TRAIL_DIST
		var prv: Vector3 = head + trail[maxi(i - 1, 0)].dir * TRAIL_DIST
		var tangent := (nxt - prv).normalized()
		var side := tangent.cross(pos - head).normalized()
		var life: float = 1.0 - (clock - float(p.t)) / TRAIL_LIFE      # 1 = newest, 0 = oldest
		var w: float = TRAIL_WIDTH * (0.25 + 0.75 * life)
		var col := Color.from_hsv(fmod(p.hue + clock * 0.15, 1.0), 0.85, 1.0, life * life)
		trail_mesh.surface_set_color(col)
		trail_mesh.surface_add_vertex(pos - side * w)
		trail_mesh.surface_set_color(col)
		trail_mesh.surface_add_vertex(pos + side * w)
	trail_mesh.surface_end()
