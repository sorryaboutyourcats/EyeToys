extends Node3D
## FIRE & ICE PANDA - a panda throws fireballs and snowballs at you. Look at a
## ball and WINK: the LEFT eye shoots fire (melts snowballs), the RIGHT eye
## shoots ice (puts out fireballs). Eyes only: your gaze chooses the target, the
## wink chooses the element (eyelid data from SteamVR's OSC, as in Lane Racer).
## Wrong element: the ball grows and speeds up.
## Dev keys on desktop: H / G = left / right wink, F / I = fire / ice.

const ID := "fireice"
const TITLE := "Fire & Ice Panda"
const BLURB := "Look at a ball and wink:\nLEFT eye = fire (melts snow)\nRIGHT eye = ice (douses fire)"
const WINK_S := 0.1           # one eye must stay shut this long (a blink shuts both, so it never fires)

const PANDA_DIST := 5.0
const BALL_RADIUS := 0.12

var ctx
var gaze: Gaze
var center: Vector3
var base_yaw: float
var state := "intro"   # intro | play
var setup_panel: GazePanel
var state_time := 0.0

var panda: Node3D
var panda_body: Node3D
var arm_pivot: Node3D
var hand: Node3D
var panda_yaw := 0.0
var panda_target_yaw := 0.0

var balls: Array = []
var held: Dictionary = {}
var throw_phase := ""   # "" | windup | throw | recover
var throw_t := 0.0
var throw_timer := 2.5
var time := 0.0
var score := 0
var lives := 3
var combo := 0
var last_shot := ""
var wink_t := [0.0, 0.0]      # how long the left / right eye has been winking
var wink_fired := [false, false]
var shot_panel: GazePanel     # "FIRE!" / "ICE!" flashes over the panda when a wink fires
var shot_t := 0.0
var beams: Array = []
var hurt: MeshInstance3D
var hurt_flash := 0.0
var glow_tex: GradientTexture2D
var black: StandardMaterial3D
var white: StandardMaterial3D


func start(p_ctx) -> void:
	ctx = p_ctx
	gaze = ctx.gaze
	center = Vector3(0.0, gaze.head_origin.y, 0.0)
	base_yaw = 0.0

	glow_tex = GradientTexture2D.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	glow_tex.gradient = grad
	glow_tex.fill = GradientTexture2D.FILL_RADIAL
	glow_tex.fill_from = Vector2(0.5, 0.5)
	glow_tex.fill_to = Vector2(1.0, 0.5)

	hurt = MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.35
	hs.height = 0.7
	hurt.mesh = hs
	var hm := UI.unshaded(Color(1, 0, 0, 0), true)
	hm.render_priority = 30
	hurt.material_override = hm
	add_child(hurt)

	_build_panda()

	var note := "" if (ctx.has_eyelid_data() or not gaze.xr_active) else "\n(No eyelid data: turn on OSC in SteamVR's Steam Link settings.)"
	setup_panel = GazePanel.new(Vector2(1.3, 0.42), "Wink LEFT eye = FIRE  (melts snowballs)\nWink RIGHT eye = ICE  (puts out fireballs)\nLook at the ball you want to hit.%s" % note, 32)
	shot_panel = GazePanel.new(Vector2(0.6, 0.2), "", 70, Color(0, 0, 0, 0))
	shot_panel.label.outline_size = 20
	shot_panel.label.outline_modulate = Color(0, 0, 0, 0.8)
	shot_panel.scale = Vector3.ONE * 3.5      # (it hangs over the panda, 5 m away)
	shot_panel.visible = false
	add_child(shot_panel)
	add_child(setup_panel)
	setup_panel.global_position = UI.place(center, base_yaw, 0, 9, 2.0)
	setup_panel.look_at(center, Vector3.UP, true)


func _start_play() -> void:
	setup_panel.visible = false
	state = "play"
	time = 0.0
	throw_timer = 1.0
	print("[fireice] play")


# ---------------------------------------------------------------- panda

func _mat(c: Color, rough := 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _blob(parent: Node3D, r: float, pos: Vector3, m: Material, s := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 20
	sm.rings = 10
	mi.mesh = sm
	mi.material_override = m
	mi.position = pos
	mi.scale = s
	parent.add_child(mi)
	return mi


func _build_panda() -> void:
	white = _mat(Color(0.95, 0.95, 0.93))
	black = _mat(Color(0.08, 0.08, 0.09))
	panda = Node3D.new()
	add_child(panda)
	panda_body = Node3D.new()
	panda.add_child(panda_body)
	var b := panda_body
	_blob(b, 0.45, Vector3(0, 0.78, 0), white, Vector3(1.0, 1.15, 0.9))      # body
	_blob(b, 0.47, Vector3(0, 1.08, -0.02), black, Vector3(1.0, 0.35, 0.92)) # shoulder band
	_blob(b, 0.19, Vector3(-0.22, 0.2, 0.05), black)                         # legs
	_blob(b, 0.19, Vector3(0.22, 0.2, 0.05), black)
	_blob(b, 0.34, Vector3(0, 1.48, 0.02), white, Vector3(1.1, 0.95, 1.0))   # head
	_blob(b, 0.12, Vector3(-0.27, 1.76, 0), black)                           # ears
	_blob(b, 0.12, Vector3(0.27, 1.76, 0), black)
	for side in [-1.0, 1.0]:
		var patch := _blob(b, 0.09, Vector3(0.13 * side, 1.52, 0.27), black, Vector3(0.8, 1.15, 0.5))
		patch.rotation.z = -0.45 * side
		_blob(b, 0.032, Vector3(0.13 * side, 1.54, 0.33), white)                 # eyes
		_blob(b, 0.016, Vector3(0.13 * side, 1.54, 0.357), black)                # pupils
	_blob(b, 0.05, Vector3(0, 1.42, 0.34), black, Vector3(1.3, 0.8, 0.8))     # nose
	# Left arm (idle), right arm (throws).
	var left := Node3D.new()
	left.position = Vector3(-0.44, 1.08, 0.05)
	b.add_child(left)
	_blob(left, 0.12, Vector3(0, -0.25, 0), black, Vector3(1, 2.4, 1))
	arm_pivot = Node3D.new()
	arm_pivot.position = Vector3(0.44, 1.08, 0.05)
	b.add_child(arm_pivot)
	_blob(arm_pivot, 0.12, Vector3(0, -0.25, 0), black, Vector3(1, 2.4, 1))
	hand = Node3D.new()
	hand.position = Vector3(0, -0.52, 0.05)
	arm_pivot.add_child(hand)
	_place_panda(0.0)


func _place_panda(yaw_deg: float) -> void:
	var p := UI.place(center, base_yaw, yaw_deg, 0.0, PANDA_DIST)
	panda.global_position = Vector3(p.x, 0.0, p.z)
	panda.look_at(Vector3(center.x, 0.0, center.z), Vector3.UP, true)


# ---------------------------------------------------------------- balls

func _make_ball(kind: String) -> Dictionary:
	var node := Node3D.new()
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = BALL_RADIUS
	sm.height = BALL_RADIUS * 2.0
	core.mesh = sm
	var m := StandardMaterial3D.new()
	var glow_col: Color
	if kind == "fire":
		m.albedo_color = Color(1.0, 0.45, 0.1)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.4, 0.05)
		m.emission_energy_multiplier = 3.0
		glow_col = Color(1.0, 0.5, 0.1, 0.9)
	else:
		m.albedo_color = Color(0.92, 0.96, 1.0)
		m.roughness = 1.0
		m.emission_enabled = true
		m.emission = Color(0.6, 0.8, 1.0)
		m.emission_energy_multiplier = 0.35
		glow_col = Color(0.6, 0.85, 1.0, 0.45)
	core.material_override = m
	node.add_child(core)
	var glow := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE * BALL_RADIUS * (6.0 if kind == "fire" else 4.0)
	glow.mesh = q
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	gm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	gm.albedo_texture = glow_tex
	gm.albedo_color = glow_col
	gm.no_depth_test = false
	glow.material_override = gm
	node.add_child(glow)
	return {"node": node, "kind": kind, "start": Vector3.ZERO, "end": Vector3.ZERO, "t": 0.0,
		"dur": 3.0, "arc": 1.0, "looked": 0.0, "size": 1.0, "glow": glow}


func _ball_pos(b: Dictionary) -> Vector3:
	var u: float = clampf(b.t / b.dur, 0.0, 1.0)
	return b.start.lerp(b.end, u) + Vector3.UP * b.arc * 4.0 * u * (1.0 - u)


func _update_throw(delta: float) -> void:
	var progress := minf(time / 90.0, 1.0)
	if throw_phase == "":
		throw_timer -= delta
		if throw_timer <= 0.0:
			throw_phase = "windup"
			throw_t = 0.0
			held = _make_ball("fire" if randf() < 0.5 else "snow")
			hand.add_child(held.node)
			panda_target_yaw = randf_range(-12.0, 12.0)
	elif throw_phase == "windup":
		throw_t += delta
		arm_pivot.rotation.x = lerpf(0.0, 2.4, smoothstep(0.0, 0.55, throw_t))
		if throw_t >= 0.6:
			throw_phase = "throw"
			throw_t = 0.0
	elif throw_phase == "throw":
		throw_t += delta
		arm_pivot.rotation.x = lerpf(2.4, -1.1, minf(throw_t / 0.15, 1.0))
		if throw_t >= 0.15:
			_release(progress)
			throw_phase = "recover"
			throw_t = 0.0
	elif throw_phase == "recover":
		throw_t += delta
		arm_pivot.rotation.x = lerpf(-1.1, 0.0, minf(throw_t / 0.4, 1.0))
		if throw_t >= 0.4:
			throw_phase = ""
			var double := time > 30.0 and randf() < 0.25
			throw_timer = 0.35 if double else lerpf(3.0, 1.3, progress)
	# Shuffle sideways between throws (stays within an easy eye range).
	panda_yaw = move_toward(panda_yaw, panda_target_yaw, delta * 8.0)
	_place_panda(panda_yaw)
	panda_body.position.y = absf(sin(time * 3.0)) * 0.03


func _release(progress: float) -> void:
	var b := held
	held = {}
	var world := hand.global_position
	b.node.reparent(self)
	b.node.global_position = world
	b.start = world
	b.end = gaze.head_origin + Vector3(randf_range(-0.25, 0.25), randf_range(-0.15, 0.1), 0.0)
	b.dur = lerpf(3.6, 2.3, progress) * randf_range(0.9, 1.1)
	b.arc = randf_range(0.6, 1.2)
	balls.append(b)


func _update_balls(delta: float) -> void:
	for i in range(balls.size() - 1, -1, -1):
		var b: Dictionary = balls[i]
		b.t += delta
		var pos := _ball_pos(b)
		b.node.global_position = pos
		var flicker := 1.0 + (sin(time * 31.0 + i) * 0.08 if b.kind == "fire" else 0.0)
		b.node.scale = Vector3.ONE * b.size * flicker
		b.looked = 0.6 if gaze.is_looking_at(pos, BALL_RADIUS * b.size, 3.5) else b.looked - delta
		if b.t >= b.dur:
			_hit(b)
			balls.remove_at(i)


func _hit(b: Dictionary) -> void:
	lives -= 1
	combo = 0
	hurt_flash = 1.0
	(hurt.material_override as StandardMaterial3D).albedo_color = Color(1.0, 0.35, 0.05, 0) if b.kind == "fire" else Color(0.5, 0.8, 1.0, 0)
	ctx.sfx.play("bad")
	b.node.queue_free()
	print("[fireice] hit by %s, lives=%d" % [b.kind, lives])


# ---------------------------------------------------------------- commands

## Winks: left eye shut + right eye open = fire; right shut + left open = ice. Once per wink.
func _winks(delta: float) -> void:
	var op: Vector2 = ctx.eye_openness()
	var winking := [op.x < 0.3 and op.y > 0.7, op.y < 0.3 and op.x > 0.7]
	for i in 2:
		if winking[i]:
			wink_t[i] += delta
			if wink_t[i] > WINK_S and not wink_fired[i]:
				wink_fired[i] = true
				_command("fire" if i == 0 else "ice", "left_hand" if i == 0 else "right_hand")
		else:
			wink_t[i] = 0.0
			wink_fired[i] = false


## Dev only (desktop keys F / I and the autotest): the controllers do nothing in the headset.
func on_button(button: String, hand: String) -> bool:
	if button != "trigger_click" or gaze.xr_active:
		return false
	_command("fire" if hand == "left_hand" else "ice", hand)
	return true


## Where a shot starts: just below the eye that winked.
func _muzzle(hand: String) -> Vector3:
	return gaze.head_origin + gaze.head_basis * Vector3(-0.2 if hand == "left_hand" else 0.2, -0.25, -0.3)


func _command(word: String, hand: String) -> void:
	if state != "play":
		return
	last_shot = word.to_upper()
	shot_panel.set_text("FIRE!" if word == "fire" else "ICE!")
	shot_panel.label.modulate = Color(1.0, 0.55, 0.15) if word == "fire" else Color(0.6, 0.9, 1.0)
	shot_panel.global_position = panda.global_position + Vector3(0, 2.45, 0)
	shot_panel.look_at(gaze.head_origin, Vector3.UP, true)
	shot_t = 0.6
	print("[fireice] %s" % word)
	# Target: the ball you have been looking at (eyes pick, the trigger fires).
	var target: Dictionary = {}
	var best := -INF
	for b in balls:
		if b.looked > 0.0:
			var score_b: float = b.looked - gaze.angle_to(_ball_pos(b)) * 0.01
			if score_b > best:
				best = score_b
				target = b
	if target.is_empty():
		var min_ang := 10.0
		for b in balls:
			var a := gaze.angle_to(_ball_pos(b))
			if a < min_ang:
				min_ang = a
				target = b
	if target.is_empty():
		# Nothing under your gaze: shoot where you're looking anyway.
		_beam(_muzzle(hand), gaze.point_at(4.0), word)
		ctx.sfx.play("tick")
		return
	_beam(_muzzle(hand), _ball_pos(target), word)
	var correct: bool = (word == "fire" and target.kind == "snow") or (word == "ice" and target.kind == "fire")
	if correct:
		combo += 1
		score += combo
		ctx.sfx.play("pop", combo)
		_burst(target)
		target.node.queue_free()
		for i in balls.size():
			if is_same(balls[i], target):
				balls.remove_at(i)
				break
	else:
		# Same element: it feeds on it. Bigger and faster.
		combo = 0
		target.size *= 1.35
		var remaining: float = target.dur - target.t
		target.dur = target.t + remaining * 0.7
		ctx.sfx.play("bad")
		print("[fireice] wrong element: %s on a %s ball" % [word, target.kind])


func _beam(from: Vector3, to: Vector3, word: String) -> void:
	# A quick streak from below the winking eye to the target, fading over 0.25 s.
	var im := ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	var col := Color(1.0, 0.5, 0.1, 1.0) if word == "fire" else Color(0.55, 0.9, 1.0, 1.0)
	var m := UI.unshaded(col)
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mi.material_override = m
	add_child(mi)
	var view := (from + to) * 0.5 - gaze.head_origin
	var side := (to - from).cross(view).normalized() * 0.012
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for p in [from, to]:
		im.surface_add_vertex(p - side)
		im.surface_add_vertex(p + side)
	im.surface_end()
	beams.append({"node": mi, "mat": m, "t": 0.0})


func _burst(b: Dictionary) -> void:
	# Fireball + ice = steam cloud. Snowball + fire = water drops and a puff.
	var pos := _ball_pos(b)
	var steam := _particles(Color(0.9, 0.92, 0.95, 0.7), 28, Vector3(0, 0.8, 0), 0.9, 0.05)
	steam.global_position = pos
	if b.kind == "snow":
		var drops := _particles(Color(0.45, 0.7, 1.0, 0.9), 18, Vector3(0, -6.0, 0), 1.2, 0.025)
		drops.global_position = pos


func _particles(col: Color, amount: int, gravity: Vector3, life: float, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.9
	p.spread = 180.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.4
	p.gravity = gravity
	var sm := SphereMesh.new()
	sm.radius = size
	sm.height = size * 2.0
	sm.radial_segments = 8
	sm.rings = 4
	p.mesh = sm
	var m := UI.unshaded(col)
	m.vertex_color_use_as_albedo = true
	p.material_override = m
	var ramp := Gradient.new()
	ramp.set_color(0, col)
	ramp.set_color(1, Color(col.r, col.g, col.b, 0.0))
	p.color_ramp = ramp
	add_child(p)
	p.emitting = true
	get_tree().create_timer(life + 0.5).timeout.connect(p.queue_free)
	return p


# ---------------------------------------------------------------- loop

func tick(delta: float) -> void:
	state_time += delta
	hurt.global_position = gaze.head_origin
	hurt_flash = maxf(0.0, hurt_flash - delta * 2.0)
	var hm := hurt.material_override as StandardMaterial3D
	hm.albedo_color.a = hurt_flash * 0.45

	for i in range(beams.size() - 1, -1, -1):
		var bm: Dictionary = beams[i]
		bm.t += delta
		var c: Color = bm.mat.albedo_color
		bm.mat.albedo_color = Color(c.r, c.g, c.b, maxf(0.0, 1.0 - bm.t / 0.25))
		if bm.t >= 0.25:
			bm.node.queue_free()
			beams.remove_at(i)

	if state == "intro":
		panda_body.position.y = absf(sin(state_time * 3.0)) * 0.03
		ctx.set_hud("get ready…")
		if state_time > 4.0:
			_start_play()
		return

	time += delta
	_winks(delta)
	shot_t -= delta
	shot_panel.visible = shot_t > 0.0
	_update_throw(delta)
	_update_balls(delta)
	ctx.set_hud("%d   lives %d   combo x%d\nlast shot: %s" % [score, lives, combo, last_shot if last_shot != "" else "-"])
	if lives <= 0:
		ctx.finish_game(score, "The panda wins this round.\nYou lasted %d seconds." % int(time))
