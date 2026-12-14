extends Node3D
## ORB POP - look at an orb until its ring fills to pop it. Orbs appear only in
## a comfortable cone in front of you, so keep your head still and use your eyes.
## Orbs shrink and dwell time drops as the round goes on; quick pops build a combo.

const ID := "orbpop"
const TITLE := "Orb Pop"
const BLURB := "Look at orbs to pop them.\nKeep your head still, use your eyes.\n45 seconds."

const ROUND := 45.0
const YAW_RANGE := 22.0      # degrees left/right of where you faced at the start
const PITCH_MIN := -12.0
const PITCH_MAX := 14.0
const MIN_SEPARATION := 8.0  # degrees between orbs, so neighbours don't steal the gaze

var ctx
var gaze: Gaze
var center: Vector3
var base_yaw: float
var orbs: Array = []
var time := 0.0
var score := 0
var combo := 0
var spawn_timer := 0.0
var last_pop := -9.0
var sphere := SphereMesh.new()


func start(p_ctx) -> void:
	ctx = p_ctx
	gaze = ctx.gaze
	center = Vector3(0.0, gaze.head_origin.y, 0.0)
	base_yaw = 0.0
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 20
	sphere.rings = 10
	for i in 3:
		_spawn()


func _spawn() -> void:
	var progress := time / ROUND
	var radius := lerpf(0.11, 0.05, progress)
	var pos := Vector3.ZERO
	for attempt in 10:
		pos = UI.place(center, base_yaw, randf_range(-YAW_RANGE, YAW_RANGE), randf_range(PITCH_MIN, PITCH_MAX), randf_range(1.8, 2.5))
		var ok := true
		for o in orbs:
			if rad_to_deg((pos - center).angle_to(o.orb.position - center)) < MIN_SEPARATION:
				ok = false
				break
		if ok:
			break

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.from_hsv(randf(), 0.6, 0.95)
	mat.roughness = 0.35
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 0.0
	var orb := MeshInstance3D.new()
	orb.mesh = sphere
	orb.material_override = mat
	orb.scale = Vector3.ONE * 0.001
	orb.position = pos
	add_child(orb)
	var ring := DwellRing.new(radius * 1.7)
	add_child(ring)
	ring.position = pos
	orbs.append({orb = orb, ring = ring, mat = mat, radius = radius, dwell = 0.0, age = 0.0,
		life = lerpf(6.0, 3.2, progress), popping = 0.0, base_y = pos.y, phase = randf() * TAU})


func tick(delta: float) -> void:
	time += delta
	var progress := minf(time / ROUND, 1.0)
	var dwell_needed := lerpf(0.45, 0.25, progress)
	spawn_timer -= delta
	var alive := orbs.filter(func(o): return o.popping == 0.0).size()
	if spawn_timer <= 0.0 and alive < 5:
		_spawn()
		spawn_timer = lerpf(0.9, 0.45, progress)

	for i in range(orbs.size() - 1, -1, -1):
		var o: Dictionary = orbs[i]
		var orb: MeshInstance3D = o.orb
		var ring: DwellRing = o.ring
		if o.popping > 0.0:
			o.popping += delta
			orb.scale = Vector3.ONE * o.radius * (1.0 + o.popping * 6.0)
			var c: Color = o.mat.albedo_color
			o.mat.albedo_color = Color(c.r, c.g, c.b, maxf(0.0, 1.0 - o.popping * 5.0))
			if o.popping > 0.2:
				_remove(i)
			continue

		o.age += delta
		var grow := minf(o.age * 5.0, 1.0)
		var fade: float = (o.life - o.age) / 0.5 if o.age > o.life - 0.5 else 1.0
		orb.scale = Vector3.ONE * o.radius * grow * maxf(fade, 0.01)
		orb.position.y = o.base_y + sin(time * 2.0 + o.phase) * 0.015
		ring.position = orb.position
		ring.look_at(gaze.head_origin, Vector3.UP, true)

		var looking := gaze.is_looking_at(orb.position, o.radius)
		o.dwell = o.dwell + delta if looking else maxf(0.0, o.dwell - delta * 2.0)
		ring.set_progress(o.dwell / dwell_needed)
		o.mat.emission_energy_multiplier = 0.6 if looking else 0.0

		if o.dwell >= dwell_needed:
			combo = combo + 1 if time - last_pop < 1.5 else 1
			last_pop = time
			score += combo
			ctx.sfx.play("pop", combo)
			o.popping = 0.001
			o.mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ring.set_progress(0.0)
		elif o.age >= o.life:
			combo = 0
			_remove(i)

	ctx.set_hud("%d\ncombo x%d   %ds" % [score, combo, ceili(ROUND - time)])
	if time >= ROUND:
		ctx.finish_game(score, "You popped your way to %d." % score)


func _remove(i: int) -> void:
	var o: Dictionary = orbs[i]
	o.orb.queue_free()
	o.ring.queue_free()
	orbs.remove_at(i)
