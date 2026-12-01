extends Node3D
## EYE READER - tells you what it thinks your eyes just did. Detects
## everything the Frame exposes: blinks, closed eyes, stares, quick glances
## (with direction and size), smooth following, eye rolls, far looks, and
## "head moved but eyes stayed locked". With eyelid data from SteamVR (OSC):
## winks, squints and wide eyes too. A pair of mirror eyes copies yours.
## Every event is logged as an [eyes] line. Desktop: mouse = gaze, hold
## Space = eyes closed.

const ID := "eyereader"
const TITLE := "Eye Reader"
const BLURB := "Blink, stare, glance, roll\nyour eyes, squint, wink…\nIt says what it saw."
const ENDLESS := true

const HISTORY := 6

var ctx
var gaze: Gaze
var signals := EyeSignals.new()
var osc: OscReceiver
var center: Vector3
var base_yaw: float
var main_panel: GazePanel
var history_panel: GazePanel
var stats_panel: GazePanel
var osc_panel: GazePanel
var history: Array[String] = []
var flash := 0.0
var stats_timer := 0.0
var fresh_frames := 0
var total_frames := 0
var fresh_rate := 0.0
var prev_head := Vector3.ZERO
var head_speed := 0.0
var mirror_eyes: Array = []   # [{pivot: Node3D, ball: Node3D}]


func start(p_ctx) -> void:
	ctx = p_ctx
	gaze = ctx.gaze
	center = gaze.head_origin
	base_yaw = UI.yaw_of(gaze.head_dir)
	osc = OscReceiver.new()
	add_child(osc)

	main_panel = _panel(Vector2(1.3, 0.32), "I think you just…\n(try something)", 42, 4.0)
	history_panel = _panel(Vector2(1.3, 0.36), "", 26, -7.0)
	stats_panel = _panel(Vector2(1.3, 0.2), "", 22, -16.0)
	# Live eyelid-related OSC values, to the right: squint and watch what moves.
	osc_panel = GazePanel.new(Vector2(0.62, 0.62), "", 20)
	add_child(osc_panel)
	osc_panel.global_position = UI.place(center, base_yaw, 27.0, 2.0, 2.2)
	osc_panel.look_at(center, Vector3.UP, true)
	_build_mirror()
	prev_head = gaze.head_dir
	print("[eyes] Eye Reader started. source=%s" % gaze.source)


func _panel(size: Vector2, text: String, font: int, pitch: float) -> GazePanel:
	var p := GazePanel.new(size, text, font)
	add_child(p)
	p.global_position = UI.place(center, base_yaw, 0.0, pitch, 2.2)
	p.look_at(center, Vector3.UP, true)
	return p


func _build_mirror() -> void:
	var root := Node3D.new()
	add_child(root)
	root.global_position = UI.place(center, base_yaw, 0.0, 14.5, 2.2)
	root.look_at(center, Vector3.UP, true)
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.96, 0.96, 0.94)
	var iris := StandardMaterial3D.new()
	iris.albedo_color = Color(0.25, 0.55, 0.85)
	var pupil := StandardMaterial3D.new()
	pupil.albedo_color = Color(0.02, 0.02, 0.03)
	for side in [-1.0, 1.0]:
		var ball := Node3D.new()        # scaled vertically for eyelids
		ball.position = Vector3(0.1 * side, 0, 0)
		root.add_child(ball)
		var pivot := Node3D.new()       # rotated by gaze
		ball.add_child(pivot)
		var eye := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.065
		sm.height = 0.13
		eye.mesh = sm
		eye.material_override = white
		pivot.add_child(eye)
		var ir := MeshInstance3D.new()
		var im := SphereMesh.new()
		im.radius = 0.03
		im.height = 0.06
		ir.mesh = im
		ir.material_override = iris
		ir.position = Vector3(0, 0, 0.05)
		ir.scale = Vector3(1, 1, 0.4)
		pivot.add_child(ir)
		var pu := MeshInstance3D.new()
		var pm := SphereMesh.new()
		pm.radius = 0.014
		pm.height = 0.028
		pu.mesh = pm
		pu.material_override = pupil
		pu.position = Vector3(0, 0, 0.063)
		pu.scale = Vector3(1, 1, 0.4)
		pivot.add_child(pu)
		mirror_eyes.append({"pivot": pivot, "ball": ball})


func stop() -> void:
	print("[eyes] OSC summary: %d packets, addresses: %s" % [osc.packets, osc.seen])


func tick(delta: float) -> void:
	# Head rotation speed (deg/s).
	head_speed = rad_to_deg(gaze.head_dir.angle_to(prev_head)) / maxf(delta, 1e-4)
	prev_head = gaze.head_dir

	var valid := gaze.eye_fresh
	if gaze.source == "mouse":
		valid = not Input.is_key_pressed(KEY_SPACE)   # desktop: hold Space to "close your eyes"
	elif gaze.source == "head":
		valid = false
	total_frames += 1
	if valid:
		fresh_frames += 1
	var ang := gaze.to_head_angles(gaze.raw_dir if gaze.source == "eyes" else gaze.dir)
	var lids := osc.eyelids()

	for e in signals.push(delta, valid, ang, head_speed, gaze.dir, lids, osc.squint(), osc.widen()):
		_show(e)

	_update_mirror(ang, valid, lids)
	flash = maxf(0.0, flash - delta * 1.5)
	main_panel.set_accent(flash > 0.0)

	stats_timer -= delta
	if stats_timer <= 0.0:
		stats_timer = 0.25
		fresh_rate = float(fresh_frames) / maxf(total_frames, 1)
		fresh_frames = 0
		total_frames = 0
		_update_stats(ang, lids)


func _show(e: Dictionary) -> void:
	print("[eyes] %.2fs %s" % [e.t, e.text])
	main_panel.set_text("I think you just…\n%s" % e.text)
	flash = 1.0
	history.push_front("%5.1fs  %s" % [e.t, e.text])
	if history.size() > HISTORY:
		history.pop_back()
	history_panel.set_text("\n".join(history))
	ctx.sfx.play("tick")


func _update_mirror(ang: Vector2, valid: bool, lids: Vector2) -> void:
	for i in mirror_eyes.size():
		var m: Dictionary = mirror_eyes[i]
		# Exaggerate a little so small eye movements are visible.
		m.pivot.rotation = Vector3(deg_to_rad(-ang.y * 1.4), deg_to_rad(ang.x * 1.4), 0)
		var open := 1.0
		if lids.x >= 0.0:
			open = lids.x if i == 0 else lids.y
		elif not valid:
			open = 0.08
		m.ball.scale = Vector3(1, maxf(0.08, open), 1)


func _update_stats(ang: Vector2, lids: Vector2) -> void:
	var conf: String = ["none", "low", "high"][clampi(gaze.eye_confidence, 0, 2)]
	var lines := PackedStringArray()
	lines.append("source: %s   eye samples: %d%%   confidence: %s" % [gaze.source, roundi(fresh_rate * 100.0), conf])
	lines.append("eyes vs head: yaw %+.1f°  pitch %+.1f°   speed %d°/s   steady %.1fs" % [ang.x, ang.y, roundi(signals.speed), signals.staring_for])
	if lids.x >= 0.0:
		var sq := osc.squint()
		lines.append("eyelids open (OSC): left %.2f  right %.2f%s" % [lids.x, lids.y,
			("   squint L %.2f R %.2f" % [sq.x, sq.y]) if sq.x >= 0.0 else "   (no LidTightener: try OSC Port = Custom)"])
	elif osc.receiving():
		lines.append("OSC data arriving (%d addresses) but no eyelid values. See log." % osc.seen.size())
	else:
		lines.append("no eyelid data: turn on OSC output in SteamVR's Steam Link settings (ports %s)" % [osc.ports_open])
	stats_panel.set_text("\n".join(lines))
	var dbg := osc.eye_debug_lines()
	osc_panel.set_text("Live OSC eye values\n" + ("\n".join(dbg.slice(0, 16)) if dbg.size() > 0 else "(none yet)"))
