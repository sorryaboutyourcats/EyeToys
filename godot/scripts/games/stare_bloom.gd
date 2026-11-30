extends Node3D
## STARE BLOOM - passthrough with psychedelic blooms that grow from wherever you
## stare. Hold your gaze on one spot: a bloom appears and keeps growing bigger
## and trippier. Look somewhere new and that spot gets its own style and colour
## family (drip, twirl, ripples, kaleidoscope, melt). Old blooms fade slowly.
## No score; grip (or Esc) returns to the menu.

const ID := "bloom"
const TITLE := "Stare Bloom"
const BLURB := "Passthrough. Stare at any spot\nand watch it bloom.\nNew spot, new colours."
const PASSTHROUGH := true
const ENDLESS := true
const HIDE_CURSOR := true

const MAX_BLOOMS := 8
const FIXATION_DEG := 3.5       # gaze within this of the fixation centre counts as staring
const START_AFTER := 0.35       # seconds of steady stare before a bloom starts
const MERGE_DEG := 6.0          # staring near an existing bloom grows that one
const GROW_RATE := 0.22         # strength per second of staring
const GROW_ACCEL := 0.06        # ...and it accelerates the longer you stare
const FADE_RATE := 0.05         # strength per second once you look away
const MAX_STRENGTH := 4.0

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
	fix_dir = gaze.dir
	next_style = randi() % 5
	next_family = randi() % 6
	if ctx.passthrough_active:
		ctx.set_hud("Stare at anything.\nGrip to leave.")
	else:
		ctx.set_hud("Passthrough isn't available here,\nso you get the virtual room.\nGrip to leave.")


func tick(delta: float) -> void:
	sphere.global_position = gaze.head_origin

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

	if fix_time > 1.0 and not active.is_empty():
		var names := ["drip", "twirl", "ripples", "kaleidoscope", "melt"]
		ctx.set_hud("%s · %.0f%%" % [names[active.style], active.strength / MAX_STRENGTH * 100.0])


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
