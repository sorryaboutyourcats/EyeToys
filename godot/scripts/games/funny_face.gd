extends Node3D
## FUNNY FACE - meet Gus, a goofy face that mirrors you: his head turns,
## nods, tilts and leans like your reflection, his eyes follow your eye
## tracking, and his eyelids copy your blinks (and eyelid openness, if
## SteamVR sends it). Point a controller and hold the trigger to grab and
## stretch his face, nose or ears; let go and he boings back. He reacts to
## what your eyes do (stare contests, eye rolls, ...). Desktop: mouse = gaze
## and grab, hold Space = close your eyes.

const ID := "funnyface"
const TITLE := "Funny Face"
const BLURB := "Gus copies your head and eyes.\nGrab and stretch his face\nwith the triggers!"
const ENDLESS := true
const HIDE_CURSOR := true

const DIST := 1.15                                  # metres from the player
const RADII := Vector3(0.3, 0.34, 0.285)            # head ellipsoid
const SPRING_K := 170.0
const SPRING_DAMP := 7.0
const MAX_PULL := 0.35
const SKIN := Color(1.0, 0.8, 0.66)

var ctx
var gaze: Gaze
var signals := EyeSignals.new()
var osc: OscReceiver
var center: Vector3
var base_yaw: float
var base_basis: Basis
var start_head := Vector3.ZERO

var root: Node3D        # placed in front of the player, facing them
var lean: Node3D        # mirrored head translation
var neck: Node3D        # mirrored head rotation (pivot at the neck)
var head: MeshInstance3D
var head_mesh := ArrayMesh.new()
var arrays: Array
var rest := PackedVector3Array()
var disp := PackedVector3Array()
var vel := PackedVector3Array()
var targets := PackedVector3Array()
var mesh_dirty := true

var features: Array = []      # {node, rest: Vector3, anchor: int, spring: bool, d, v, name}
var eyes: Array = []          # {pivot, lid, side}
var brows: Array = []
var mouth: MeshInstance3D
var teeth: MeshInstance3D
var nose_f: Dictionary
var ears_f: Array = []
var lid_closure := [0.0, 0.0]
var mouth_open := 0.0
var smile := 0.3

var grab: Dictionary = {}     # {hand, local, dist, weights: [[i, w]], feature}
var bubble: GazePanel
var bubble_t := 0.0
var last_line_t := -10.0
var contest := false
var prev_head_dir := Vector3.FORWARD
var head_speed := 0.0
var clock := 0.0
var smoothed_rot := Vector3.ZERO
var brow_lift := 0.0


func start(p_ctx) -> void:
	ctx = p_ctx
	gaze = ctx.gaze
	center = gaze.head_origin
	start_head = gaze.head_origin
	base_yaw = UI.yaw_of(gaze.head_dir)
	osc = ctx.osc

	root = Node3D.new()
	add_child(root)
	var p := UI.place(center, base_yaw, 0.0, -2.0, DIST)
	root.global_position = p
	root.look_at(Vector3(center.x, p.y, center.z), Vector3.UP, true)
	base_basis = root.global_basis
	lean = Node3D.new()
	root.add_child(lean)
	neck = Node3D.new()
	neck.position = Vector3(0, -0.3, 0)
	lean.add_child(neck)
	_build_head()
	_build_features()

	bubble = GazePanel.new(Vector2(0.75, 0.13), "", 30, Color(1, 1, 1, 0.92))
	bubble.label.modulate = Color(0.1, 0.1, 0.15)
	root.add_child(bubble)
	bubble.position = Vector3(0, 0.62, 0.05)
	bubble.visible = false
	_say("Hi! I'm Gus. I copy you!", true)
	prev_head_dir = gaze.head_dir
	# Exit: a small card off to the side (look at it to go back to the menu), out of the face's way.
	var exit := GazePanel.new(Vector2(0.3, 0.16), "Exit", 40)
	ctx.add_card(self, exit, 1.0, ctx.show_menu)
	exit.global_position = UI.place(center, base_yaw, 23.0, -8.0, 1.6)
	exit.look_at(center, Vector3.UP, true)


# ---------------------------------------------------------------- building

func _mat(c: Color, rough := 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _build_head() -> void:
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 48
	sm.rings = 28
	arrays = sm.get_mesh_arrays()
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in v.size():
		var q := v[i] * RADII
		if q.y < 0.0:
			q.x *= 1.0 + 0.18 * (-q.y / RADII.y)      # round, jowly cheeks
		v[i] = q
		n[i] = (n[i] / RADII).normalized()
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	rest = v.duplicate()
	disp.resize(v.size())
	vel.resize(v.size())
	targets.resize(v.size())
	head = MeshInstance3D.new()
	head.mesh = head_mesh
	head.material_override = _mat(SKIN, 0.55)
	head.position = Vector3(0, 0.3, 0)
	neck.add_child(head)
	_rebuild_mesh()

	var neck_mesh := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.09
	cyl.bottom_radius = 0.12
	cyl.height = 0.25
	neck_mesh.mesh = cyl
	neck_mesh.material_override = _mat(SKIN.darkened(0.1))
	neck_mesh.position = Vector3(0, -0.05, -0.03)
	neck.add_child(neck_mesh)
	var collar := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.1
	tor.outer_radius = 0.17
	collar.mesh = tor
	collar.material_override = _mat(Color(0.2, 0.45, 0.85))
	collar.position = Vector3(0, -0.15, -0.03)
	neck.add_child(collar)


func _surface(x: float, y: float, inset := 0.0) -> Vector3:
	# Point on the front of the head at (x, y), pushed in by `inset`.
	var xx := x / (RADII.x * (1.0 + (0.18 * -y / RADII.y if y < 0.0 else 0.0)))
	var yy := y / RADII.y
	var z := RADII.z * sqrt(maxf(0.0, 1.0 - xx * xx - yy * yy))
	return Vector3(x, y, z - inset)


func _add_feature(node: Node3D, pos: Vector3, name: String, spring := false) -> Dictionary:
	head.add_child(node)
	node.position = pos
	var best := 0
	var bd := INF
	for i in rest.size():
		var d := rest[i].distance_squared_to(pos)
		if d < bd:
			bd = d
			best = i
	var f := {"node": node, "rest": pos, "anchor": best, "spring": spring, "d": Vector3.ZERO, "v": Vector3.ZERO, "name": name, "tube": null}
	if spring:
		# A stretchy tube of skin shown when the feature is pulled away from the face.
		var tube := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.045
		cyl.bottom_radius = 0.06
		cyl.height = 1.0
		cyl.radial_segments = 16
		tube.mesh = cyl
		var src := node as MeshInstance3D
		tube.material_override = src.material_override if src and src.material_override else _mat(SKIN)
		tube.visible = false
		head.add_child(tube)
		f.tube = tube
	features.append(f)
	return f


func _blob(r: float, c: Color, s := Vector3.ONE, rough := 0.6) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	mi.mesh = sm
	mi.material_override = _mat(c, rough)
	mi.scale = s
	return mi


func _build_features() -> void:
	# Eyes: white ball, iris, pupil, and an upper lid that swings down.
	for side in [-1.0, 1.0]:
		var holder := Node3D.new()
		var pivot := Node3D.new()
		holder.add_child(pivot)
		pivot.add_child(_blob(0.072, Color(0.98, 0.98, 0.97), Vector3.ONE, 0.2))
		var iris := _blob(0.036, Color(0.3, 0.62, 0.45), Vector3(1, 1, 0.45), 0.3)
		iris.position = Vector3(0, 0, 0.058)
		pivot.add_child(iris)
		var pupil := _blob(0.019, Color(0.02, 0.02, 0.03), Vector3(1, 1, 0.45), 0.1)
		pupil.position = Vector3(0, 0, 0.072)
		pivot.add_child(pupil)
		var shine := _blob(0.007, Color(1, 1, 1), Vector3.ONE, 0.0)
		shine.position = Vector3(0.012, 0.014, 0.077)
		pivot.add_child(shine)
		# The lid is a half-sphere that swings around the eyeball's centre. Put the
		# half-sphere's flat side (its sphere centre) on the pivot, whatever
		# origin Godot gives the mesh.
		var lid := Node3D.new()
		var lid_mesh := MeshInstance3D.new()
		var hs := SphereMesh.new()
		hs.radius = 0.088   # larger than the pupil and highlight that sit on the eye's front
		hs.height = 0.088
		hs.is_hemisphere = true
		lid_mesh.mesh = hs
		lid_mesh.material_override = _mat(SKIN.darkened(0.05))
		lid_mesh.position = Vector3(0, -hs.get_aabb().position.y, 0)
		lid.add_child(lid_mesh)
		holder.add_child(lid)
		_add_feature(holder, _surface(0.1 * side, 0.075, 0.035), "eye")
		# Mirror: the eye on the player's left (face's -X) copies the player's left eye.
		eyes.append({"pivot": pivot, "lid": lid, "side": side})

		var brow := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.018
		cap.height = 0.11
		brow.mesh = cap
		brow.material_override = _mat(Color(0.35, 0.2, 0.1), 0.9)
		brow.rotation = Vector3(0, 0, PI / 2 - 0.15 * side)
		var bf := _add_feature(brow, _surface(0.1 * side, 0.165, -0.004), "brow")
		brows.append({"f": bf, "side": side})

		var cheek := _blob(0.05, Color(1.0, 0.55, 0.55), Vector3(1.2, 0.8, 0.35), 0.8)
		_add_feature(cheek, _surface(0.17 * side, -0.06, 0.0), "cheek")

		var ear := _blob(0.085, SKIN.darkened(0.03), Vector3(0.45, 1.0, 0.8))
		var inner := _blob(0.05, Color(0.95, 0.6, 0.55), Vector3(0.5, 0.9, 0.6))
		inner.position = Vector3(0.012 * side, 0, 0.02)
		ear.add_child(inner)
		ears_f.append(_add_feature(ear, Vector3(0.31 * side, 0.02, -0.02), "ear", true))

	var nose := _blob(0.075, Color(1.0, 0.55, 0.6), Vector3(1.1, 0.95, 1.0), 0.35)
	nose_f = _add_feature(nose, _surface(0.0, -0.01, -0.03), "nose", true)

	mouth = _blob(0.1, Color(0.45, 0.08, 0.12), Vector3(1.3, 0.35, 0.4))
	_add_feature(mouth, _surface(0.0, -0.15, 0.02), "mouth")
	teeth = MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.06, 0.035, 0.02)
	teeth.mesh = tb
	teeth.material_override = _mat(Color(1, 1, 0.97), 0.3)
	teeth.position = Vector3(0, 0.022, 0.035)
	mouth.add_child(teeth)

	# A tuft of orange hair.
	var hair := Node3D.new()
	var hm := _mat(Color(1.0, 0.5, 0.12), 0.8)
	for i in 7:
		var c := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.05
		cm.height = 0.2
		c.mesh = cm
		c.material_override = hm
		var a := (i - 3) * 0.32
		c.position = Vector3(sin(a) * 0.12, 0.06, cos(a) * 0.05 - 0.02)
		c.rotation = Vector3(-0.3 + 0.1 * absf(i - 3), 0, -a * 0.8)
		hair.add_child(c)
	_add_feature(hair, Vector3(0, RADII.y - 0.03, -0.02), "hair", true)


# ---------------------------------------------------------------- mesh springs

func _rebuild_mesh() -> void:
	var v := PackedVector3Array(rest)
	for i in v.size():
		v[i] += disp[i]
	arrays[Mesh.ARRAY_VERTEX] = v
	head_mesh.clear_surfaces()
	head_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh_dirty = false


func _step_springs(dt: float) -> void:
	var energy := 0.0
	for i in disp.size():
		var a := (targets[i] - disp[i]) * SPRING_K - vel[i] * SPRING_DAMP
		vel[i] += a * dt
		disp[i] += vel[i] * dt
		energy += disp[i].length_squared() + vel[i].length_squared() * 0.01
	if energy > 1e-7 or mesh_dirty:
		_rebuild_mesh()
	for f in features:
		var base: Vector3 = f.rest + disp[f.anchor]
		if f.spring:
			var tgt := Vector3.ZERO
			if not grab.is_empty() and grab.feature == f.name and is_same(grab.get("f"), f):
				tgt = grab.offset - disp[f.anchor]
			var a: Vector3 = (tgt - f.d) * (SPRING_K * 0.7) - f.v * (SPRING_DAMP * 0.8)
			f.v += a * dt
			f.d += f.v * dt
			base += f.d
		if f.name == "brow":
			base.y += brow_lift
		f.node.position = base
		if f.tube:
			var a: Vector3 = f.rest + disp[f.anchor]
			var len := a.distance_to(base)
			f.tube.visible = len > 0.02
			if f.tube.visible:
				var thin := maxf(0.35, 1.0 - len * 2.0)
				f.tube.position = (a + base) * 0.5
				f.tube.basis = Basis(Quaternion(Vector3.UP, (base - a) / len)) * Basis.from_scale(Vector3(thin, len, thin))


# ---------------------------------------------------------------- grabbing

func on_button(button: String, hand: String) -> bool:
	if button != "trigger_click" or not grab.is_empty():
		return button == "trigger_click"
	var ray: Array = ctx.hand_ray(hand)
	var hit := _hit_test(ray[0], ray[1])
	if hit.is_empty():
		return true
	grab = hit
	grab.hand = hand
	grab.offset = Vector3.ZERO
	if grab.feature != "face":
		# Pull the skin around a grabbed nose/ear/hair along with it.
		grab.weights = _weights_around(grab.f.rest, 0.13)
	ctx.sfx.play("stretch")
	match grab.feature:
		"nose":
			ctx.sfx.play("honk")
			_say("HONK! Hey, that's my nose!", true)
		"ear":
			_say("Owww, my ear!", true)
		"hair":
			_say("Not the hair!", true)
		_:
			_say(["Hehe, that tickles!", "Stretchy!", "Whoa, careful!"].pick_random(), true)
	return true


func on_button_release(button: String, hand: String) -> void:
	if button != "trigger_click" or grab.is_empty() or grab.hand != hand:
		return
	var pulled: float = grab.offset.length()
	grab = {}
	targets.fill(Vector3.ZERO)
	if pulled > 0.04:
		ctx.sfx.play("boing")
		_say("BOING!", true)


func _hit_test(origin: Vector3, dir: Vector3) -> Dictionary:
	var inv := head.global_transform.affine_inverse()
	var o := inv * origin
	var d := (inv.basis * dir).normalized()
	# Spring features first (nose, ears, hair), as spheres.
	var best_t := INF
	var hit := {}
	for f in features:
		if not f.spring:
			continue
		var c: Vector3 = f.node.position
		var r := 0.1 if f.name != "hair" else 0.14
		var t := _ray_sphere(o, d, c, r)
		if t < best_t:
			best_t = t
			hit = {"feature": f.name, "f": f, "local": c, "dist": (head.global_transform * (o + d * t)).distance_to(origin)}
	if not hit.is_empty():
		return hit
	# The head itself (ellipsoid).
	var os := o / RADII
	var ds := d / RADII
	var a := ds.dot(ds)
	var b := 2.0 * os.dot(ds)
	var cc := os.dot(os) - 1.0
	var disc := b * b - 4.0 * a * cc
	if disc < 0.0:
		return {}
	var t := (-b - sqrt(disc)) / (2.0 * a)
	if t < 0.0:
		return {}
	var local := o + d * t
	return {"feature": "face", "local": local, "dist": (head.global_transform * local).distance_to(origin), "weights": _weights_around(local, 0.15)}


func _weights_around(local: Vector3, radius: float) -> Array:
	var weights: Array = []
	for i in rest.size():
		var dd := rest[i].distance_to(local)
		if dd < radius:
			weights.append([i, smoothstep(radius, 0.0, dd)])
	return weights


static func _ray_sphere(o: Vector3, d: Vector3, c: Vector3, r: float) -> float:
	var oc := o - c
	var b := oc.dot(d)
	var disc := b * b - (oc.dot(oc) - r * r)
	if disc < 0.0:
		return INF
	var t := -b - sqrt(disc)
	return t if t > 0.0 else INF


func _update_grab() -> void:
	if grab.is_empty():
		return
	var ray: Array = ctx.hand_ray(grab.hand)
	var world: Vector3 = ray[0] + ray[1] * grab.dist
	var local := head.global_transform.affine_inverse() * world
	var off: Vector3 = (local - grab.local).limit_length(MAX_PULL)
	grab.offset = off
	targets.fill(Vector3.ZERO)
	var skin_follow := 1.0 if grab.feature == "face" else 0.5
	for pair in grab.weights:
		targets[pair[0]] = off * pair[1] * skin_follow
	mouth_open = maxf(mouth_open, clampf(off.length() / 0.15, 0.0, 1.0))


# ---------------------------------------------------------------- mirroring

func _mirror(delta: float) -> void:
	# Head rotation relative to how the player faced at the start.
	var hb := gaze.head_basis
	var fwd := -hb.z
	var yaw_right := -wrapf(UI.yaw_of(fwd) - base_yaw, -PI, PI)
	var pitch_up := asin(clampf(fwd.y, -1.0, 1.0))
	var roll_right := atan2(-hb.x.y, hb.y.y)
	# A reflection turns, nods and tilts toward the same side as you, from your view.
	var target := Vector3(-pitch_up, yaw_right, -roll_right)
	smoothed_rot = smoothed_rot.lerp(target, 1.0 - exp(-delta * 18.0))
	neck.rotation = Vector3(clampf(smoothed_rot.x, -0.9, 0.9), clampf(smoothed_rot.y, -1.2, 1.2), clampf(smoothed_rot.z, -0.8, 0.8))

	# Lean: your head moving sideways, up/down, or toward the face.
	var dpos := gaze.head_origin - start_head
	# The face's +X is the player's right; its +Z points at the player. A
	# reflection moves to the same side as you, and toward you when you lean in.
	var off := Vector3(dpos.dot(base_basis.x), dpos.y, dpos.dot(-base_basis.z))
	lean.position = off.limit_length(0.25)

	# Eyes: eye-in-head angles (exaggerated a bit so it reads).
	var ang := gaze.to_head_angles(gaze.raw_dir if gaze.source == "eyes" else gaze.dir)
	for e in eyes:
		e.pivot.rotation = Vector3(deg_to_rad(-ang.y * 1.3), deg_to_rad(ang.x * 1.3), 0.0)

	# Eyelids: from OSC eyelid data if present, else blinks from tracking gaps.
	var lids := osc.eyelids()
	for k in 2:
		var closure := 0.0
		if lids.x >= 0.0:
			var open: float = lids.x if eyes[k].side < 0.0 else lids.y
			closure = clampf(1.0 - open, 0.0, 1.0)
			var sq := osc.squint()
			if sq.x >= 0.0:
				closure = maxf(closure, 0.55 * (sq.x if eyes[k].side < 0.0 else sq.y))
		elif gaze.source == "mouse":
			closure = 1.0 if Input.is_key_pressed(KEY_SPACE) else 0.0
		elif gaze.source == "eyes":
			closure = 1.0 if (not gaze.eye_fresh and gaze.eye_gap > 0.03) else 0.0
		lid_closure[k] = lerpf(lid_closure[k], closure, 1.0 - exp(-delta * 30.0))
		# Lid swings from up-and-back (open) to covering the front (closed).
		eyes[k].lid.rotation = Vector3(lerpf(-1.25, 1.62, lid_closure[k]), 0, 0)

	# Brows ride up when looking up or opening wide, down when squinting.
	brow_lift = clampf(ang.y / 25.0, -0.5, 1.0) * 0.02
	if lids.x >= 0.0:
		# Partly closed eyes (squint) pull the brows down; wide eyes push them up.
		var open_avg := (lids.x + lids.y) * 0.5
		if open_avg > 0.3:
			brow_lift -= clampf((0.9 - open_avg) * 0.06, 0.0, 0.025)
		var wd := osc.widen()
		if wd.x >= 0.0:
			brow_lift += maxf(wd.x, wd.y) * 0.03

	# Mouth: opens when you move your head fast, grins otherwise.
	head_speed = rad_to_deg(gaze.head_dir.angle_to(prev_head_dir)) / maxf(delta, 1e-4)
	prev_head_dir = gaze.head_dir
	mouth_open = lerpf(mouth_open, clampf((head_speed - 40.0) / 150.0, 0.0, 1.0), 1.0 - exp(-delta * 6.0))
	mouth.scale = Vector3(1.3 - 0.35 * mouth_open, 0.3 + 0.75 * mouth_open, 0.4)
	teeth.visible = mouth_open < 0.7
	if head_speed > 160.0:
		_say("Wheeee!")


# ---------------------------------------------------------------- reactions

func _say(line: String, force := false) -> void:
	if not force and clock - last_line_t < 2.2:
		return
	last_line_t = clock
	bubble.set_text(line)
	bubble.visible = true
	bubble_t = 2.4
	print("[gus] ", line)


func _react(e: Dictionary) -> void:
	match e.kind:
		"stare":
			contest = true
			_say("Staring contest! First to blink loses…", true)
		"blink", "double_blink":
			if contest:
				contest = false
				_say("HA! You blinked! I win!", true)
				ctx.sfx.play("win")
			elif e.kind == "double_blink":
				_say("Is that Morse code?")
		"stare_end":
			if contest:
				contest = false
				_say("You looked away… I'll call it a draw.")
		"roll":
			_say("Hey! Don't roll your eyes at me!", true)
		"closed":
			_say("Hellooo? Anybody in there?")
		"opened":
			_say("Oh, you're back!")
		"edge":
			_say("Ooh, what's over there?")
		"vor":
			_say("Neat trick, keeping your eyes still like that.")
		"wink":
			_say("Oh! *winks back*", true)
		"squint":
			_say("Why so suspicious?")
		"wide":
			_say("Whoa, big eyes!")
		"saccade":
			if randf() < 0.15:
				_say(["What was that?!", "Look at you, darting around!"].pick_random())


# ---------------------------------------------------------------- loop

func tick(delta: float) -> void:
	clock += delta
	var dt := minf(delta, 1.0 / 45.0)
	_mirror(delta)
	_update_grab()
	_step_springs(dt)

	var valid := gaze.eye_fresh if gaze.source == "eyes" else (gaze.source == "mouse" and not Input.is_key_pressed(KEY_SPACE))
	var ang := gaze.to_head_angles(gaze.raw_dir if gaze.source == "eyes" else gaze.dir)
	for e in signals.push(delta, valid, ang, head_speed, gaze.dir, osc.eyelids(), osc.squint(), osc.widen()):
		_react(e)

	if bubble.visible:
		bubble_t -= delta
		if bubble_t <= 0.0:
			bubble.visible = false
