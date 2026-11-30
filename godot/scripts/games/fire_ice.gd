extends Node3D
## FIRE & ICE PANDA - a panda throws fireballs and snowballs at you. Look at a
## ball and say the opposite element: "FIRE" melts a snowball, "ICE" puts out
## a fireball. Say the same element and the ball grows and speeds up.
## Your eyes choose the target, your voice chooses the spell.
##
## First run: quick voice training (say each word 3 times). Backup controls:
## A/X = fire, B/Y = ice (desktop: F / I).

const ID := "fireice"
const TITLE := "Fire & Ice Panda"
const BLURB := "Look at a ball and say\nFIRE to melt snowballs,\nICE to put out fireballs."

const PANDA_DIST := 5.0
const BALL_RADIUS := 0.12
const TRAIN_REPS := 3

var ctx
var gaze: Gaze
var voice: VoiceCommands
var center: Vector3
var base_yaw: float
var state := "setup"   # train | ready | play
var train_word := ""
var train_count := 0
var setup_panel: GazePanel
var setup_cards: Array[GazePanel] = []
var state_time := 0.0
var last_heard := ""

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
var hurt: MeshInstance3D
var hurt_flash := 0.0
var glow_tex: GradientTexture2D
var black: StandardMaterial3D
var white: StandardMaterial3D


func start(p_ctx) -> void:
	ctx = p_ctx
	gaze = ctx.gaze
	voice = ctx.voice
	center = gaze.head_origin
	base_yaw = UI.yaw_of(gaze.head_dir)
	voice.start()
	voice.heard.connect(_on_heard)
	voice.rejected.connect(_on_rejected)
	voice.utterance_captured.connect(_on_utterance)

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

	setup_panel = GazePanel.new(Vector2(1.2, 0.4), "", 34)
	add_child(setup_panel)
	setup_panel.global_position = UI.place(center, base_yaw, 0, 9, 2.0)
	setup_panel.look_at(center, Vector3.UP, true)

	if voice.is_trained():
		_enter_ready()
	else:
		_enter_train("fire")


func stop() -> void:
	voice.training_word = ""
	if voice.heard.is_connected(_on_heard):
		voice.heard.disconnect(_on_heard)
		voice.rejected.disconnect(_on_rejected)
		voice.utterance_captured.disconnect(_on_utterance)
	voice.stop()


# ---------------------------------------------------------------- setup flow

func _enter_train(word: String) -> void:
	_clear_setup_cards()
	state = "train"
	state_time = 0.0
	train_word = word
	train_count = 0
	voice.training_word = word
	setup_panel.visible = true
	_update_setup_text()


func _enter_ready() -> void:
	_clear_setup_cards()
	state = "ready"
	state_time = 0.0
	voice.training_word = ""
	setup_panel.visible = true
	_update_setup_text()
	var start_card := GazePanel.new(Vector2(0.45, 0.16), "Start", 36)
	var retrain := GazePanel.new(Vector2(0.45, 0.16), "Retrain voice", 30)
	for pair in [[start_card, -7.0, _start_play], [retrain, 7.0, func(): _enter_train("fire")]]:
		var c: GazePanel = pair[0]
		ctx.add_card(self, c, 1.0, pair[2])
		c.global_position = UI.place(center, base_yaw, pair[1], -2.0, 2.0)
		c.look_at(center, Vector3.UP, true)
		setup_cards.append(c)


func _clear_setup_cards() -> void:
	for c in setup_cards:
		ctx.remove_card(c)
	setup_cards.clear()


func _update_setup_text() -> void:
	var mic := ""
	if state_time > 4.0 and not voice.mic_has_signal():
		mic = "\nNo microphone signal: set Windows' default mic to the headset's.\nOr use A/X = fire, B/Y = ice."
	if state == "train":
		setup_panel.set_text("Voice training\nSay \"%s\" clearly  (%d / %d)%s" % [train_word.to_upper(), train_count, TRAIN_REPS, mic])
	elif state == "ready":
		var h := "Say FIRE or ICE to test." if last_heard == "" else "Heard: %s" % last_heard
		setup_panel.set_text("Look at a ball and say the opposite.\n%s%s" % [h, mic])


func _on_utterance(_features: Array) -> void:
	if state != "train":
		return
	train_count += 1
	ctx.sfx.play("tick")
	if train_count >= TRAIN_REPS:
		if train_word == "fire":
			_enter_train("ice")
		else:
			voice.training_word = ""
			print("[fireice] voice trained. threshold=%.2f" % voice.accept_threshold)
			_enter_ready()
	else:
		_update_setup_text()


func _start_play() -> void:
	_clear_setup_cards()
	setup_panel.visible = false
	state = "play"
	time = 0.0
	throw_timer = 1.5
	ctx.sfx.play("start")
	print("[fireice] play (voice trained: %s)" % voice.is_trained())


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

func on_button(button: String) -> bool:
	match button:
		"ax_button":
			_command("fire")
			return true
		"by_button":
			_command("ice")
			return true
	return false


func _on_heard(word: String, _confidence: float) -> void:
	last_heard = word.to_upper()
	if state == "ready":
		_update_setup_text()
		ctx.sfx.play("tick")
	elif state == "play":
		_command(word)


func _on_rejected(reason: String) -> void:
	if state == "play" or state == "ready":
		last_heard = "?"
		print("[fireice] voice rejected: ", reason)


func _command(word: String) -> void:
	if state != "play":
		return
	last_heard = word.to_upper()
	# Target: the ball you've been looking at (eyes pick, voice fires).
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
		print("[fireice] %s, but not looking at a ball" % word)
		return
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

	if state == "train" or state == "ready":
		if int(state_time * 2.0) != int((state_time - delta) * 2.0):
			_update_setup_text()
		var meter := int(clampf((voice.level_db - voice.noise_db) / 3.0, 0.0, 12.0))
		ctx.set_hud("mic " + "|".repeat(meter))
		panda_body.position.y = absf(sin(state_time * 3.0)) * 0.03
		return

	time += delta
	_update_throw(delta)
	_update_balls(delta)
	ctx.set_hud("%d   lives %d   combo x%d\nheard: %s" % [score, lives, combo, last_heard if last_heard != "" else "-"])
	if lives <= 0:
		ctx.finish_game(score, "The panda wins this round.\nYou lasted %d seconds." % int(time))
