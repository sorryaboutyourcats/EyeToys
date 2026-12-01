extends Node3D
## LANE RACER - an eyes-only street race through night traffic.
##   Eyes open = throttle (the wider, the more gas). Squint = ease off.
##   Both eyes closed = hard brake.
##   Look at a lane = the car slides over to it, lane by lane.
##   Optional manual gears: wink your RIGHT eye to shift up. Shift in the
##   green zone for a Perfect Shift (speed kick).
## Near misses (passing close at speed) give a speed kick: risk vs. reward.
## Race 4 km as fast as you can. Desktop: mouse = gaze, Space = brake,
## S = squint, G = right wink.

const ID := "laneracer"
const TITLE := "Lane Racer"
const BLURB := "Eyes open = gas, closed = brake.\nLook at a lane to switch lanes.\nWeave through traffic, 4 km."

const LANES := [-5.4, -1.8, 1.8, 5.4]
const CAR_Z := -7.0
const RACE_LEN := 4000.0
const GEARS := [16.0, 28.0, 41.0, 55.0, 72.0, 92.0]      # top speed per gear, m/s
const GEAR_ACCEL := [15.0, 12.5, 10.0, 8.2, 6.6, 5.0]
const BRAKE := 30.0
const SPAWN_Z := -330.0
const SHIFT_GREEN := [7600.0, 8800.0]
const TRAFFIC_COLORS := [Color(0.85, 0.85, 0.88), Color(0.15, 0.15, 0.17), Color(0.7, 0.1, 0.1), Color(0.1, 0.3, 0.7), Color(0.9, 0.75, 0.2), Color(0.25, 0.5, 0.3), Color(0.55, 0.55, 0.6)]

var ctx
var gaze: Gaze
var center: Vector3
var base_yaw: float
var state := "intro"      # intro | countdown | race | finish
var state_t := 0.0
var manual := false

var speed := 0.0
var dist := 0.0
var race_t := 0.0
var gear := 0
var rpm := 1000.0
var throttle := 0.0
var braking := false
var top_speed := 0.0
var crashes := 0
var near_misses := 0
var perfect_shifts := 0
var invuln := 0.0
var wink_t := 0.0
var wink_cool := 0.0

var car: Node3D
var car_body: Node3D
var brake_mats: Array[StandardMaterial3D] = []
var car_x := -1.8
var car_vx := 0.0
var lane_target := 1
var gaze_lane := 1
var gaze_lane_t := 0.0
var rig_x := -1.8
var crash_flash := 0.0

var traffic: Array = []
var next_row := 140.0
var buildings: Array = []
var lights: Array = []
var road_mat: ShaderMaterial
var lane_marker: MeshInstance3D
var finish_arch: Node3D
var anchor: Node3D          # follows the rig sideways; holds the dashboard
var dash: GazePanel
var msg_panel: GazePanel
var msg_t := 0.0
var rpm_fill: MeshInstance3D
var rpm_fill_mat: StandardMaterial3D
var green_zone: MeshInstance3D
var intro_panel: GazePanel
var intro_cards: Array[GazePanel] = []
var engine: EngineSound


func start(p_ctx) -> void:
	ctx = p_ctx
	gaze = ctx.gaze
	center = gaze.head_origin
	base_yaw = 0.0   # the road runs along -Z; the player faces it
	manual = UI.get_setting("laneracer", "manual", false)
	ctx.set_env_props_visible(false)
	var env: Environment = ctx.environment
	env.background_color = Color(0.03, 0.02, 0.07)
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.15
	env.ambient_light_energy = 0.35

	_build_world()
	car = _make_car(Color(0.45, 0.1, 0.75), true)
	add_child(car)
	anchor = Node3D.new()
	add_child(anchor)
	_build_dashboard()
	engine = EngineSound.new()
	add_child(engine)
	ctx.set_rig_offset(Vector3(rig_x, 0, 0))
	_show_intro()


func stop() -> void:
	engine.stop()


# ---------------------------------------------------------------- world

const ROAD_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float offset = 0.0;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	float s = offset - wpos.z;           // distance along the track
	float x = wpos.x;
	vec3 col = vec3(0.055, 0.055, 0.07) + hash(floor(vec2(x * 6.0, s * 6.0))) * 0.025;
	// Pools of orange street light at the edges every 40 m.
	float pool = exp(-pow(mod(s, 40.0) - 20.0, 2.0) / 60.0);
	col += vec3(0.5, 0.28, 0.08) * pool * (0.25 + 0.75 * smoothstep(3.0, 8.0, abs(x)));
	// Dashed lane lines and solid edges.
	float dash = step(mod(s, 12.0), 6.0);
	for (int i = -1; i <= 1; i++) {
		float lx = float(i) * 3.6;
		col = mix(col, vec3(0.85), dash * (1.0 - smoothstep(0.06, 0.1, abs(x - lx))));
	}
	col = mix(col, vec3(0.9, 0.9, 0.85), 1.0 - smoothstep(0.08, 0.12, abs(abs(x) - 7.3)));
	// Fade into the dark far away.
	col *= mix(1.0, 0.15, smoothstep(120.0, 320.0, -wpos.z));
	ALBEDO = col;
}
"""

const BUILDING_SHADER := """
shader_type spatial;
render_mode unshaded;
instance uniform float seed = 0.0;
varying vec3 lpos;
varying vec3 wpos;
void vertex() { lpos = VERTEX; wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233)) + seed * 17.0) * 43758.5453); }
void fragment() {
	vec2 g = vec2(lpos.z * 3.0 + lpos.x * 3.0, lpos.y * 2.2);
	vec2 cell = floor(g);
	vec2 f = fract(g);
	float win = step(0.2, f.x) * step(f.x, 0.8) * step(0.25, f.y) * step(f.y, 0.75);
	float lit = step(0.74, hash(cell));
	vec3 warm = mix(vec3(1.0, 0.75, 0.4), vec3(0.5, 0.8, 1.0), step(0.85, hash(cell + 3.1)));
	vec3 col = vec3(0.025, 0.025, 0.04) + win * lit * warm * 1.6;
	col *= mix(1.0, 0.2, smoothstep(150.0, 330.0, -wpos.z));
	ALBEDO = col;
}
"""


func _build_world() -> void:
	road_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = ROAD_SHADER
	road_mat.shader = sh
	var road := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 420)
	pm.subdivide_depth = 40
	road.mesh = pm
	road.material_override = road_mat
	road.position = Vector3(0, 0.0, -190)
	add_child(road)

	var bsh := Shader.new()
	bsh.code = BUILDING_SHADER
	var bmat := ShaderMaterial.new()
	bmat.shader = bsh
	for side in [-1.0, 1.0]:
		var z := 20.0
		while z > -360.0:
			var b := MeshInstance3D.new()
			var bm := BoxMesh.new()
			var w := randf_range(10.0, 20.0)
			var d := randf_range(14.0, 26.0)
			var h := randf_range(14.0, 60.0)
			bm.size = Vector3(w, h, d)
			b.mesh = bm
			b.material_override = bmat
			b.set_instance_shader_parameter("seed", randf() * 100.0)
			b.position = Vector3(side * (20.0 + w * 0.5 + randf_range(0, 8)), h * 0.5, z - d * 0.5)
			add_child(b)
			buildings.append({"node": b, "depth": d + randf_range(2, 8)})
			z -= d + randf_range(2.0, 8.0)

	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.15, 0.15, 0.18)
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamp_mat.albedo_color = Color(3.0, 1.6, 0.6)
	for side in [-1.0, 1.0]:
		for i in 9:
			var pole := Node3D.new()
			var p := MeshInstance3D.new()
			var pb := BoxMesh.new()
			pb.size = Vector3(0.25, 9.0, 0.25)
			p.mesh = pb
			p.material_override = pole_mat
			p.position = Vector3(0, 4.5, 0)
			pole.add_child(p)
			var arm := MeshInstance3D.new()
			var ab := BoxMesh.new()
			ab.size = Vector3(2.2, 0.15, 0.15)
			arm.mesh = ab
			arm.material_override = pole_mat
			arm.position = Vector3(-side * 1.0, 8.9, 0)
			pole.add_child(arm)
			var lamp := MeshInstance3D.new()
			var lb := BoxMesh.new()
			lb.size = Vector3(0.9, 0.18, 0.45)
			lamp.mesh = lb
			lamp.material_override = lamp_mat
			lamp.position = Vector3(-side * 1.9, 8.8, 0)
			pole.add_child(lamp)
			pole.position = Vector3(side * 8.6, 0, -20.0 - i * 40.0)
			add_child(pole)
			lights.append(pole)

	lane_marker = MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(1.4, 0.02, 4.0)
	lane_marker.mesh = lm
	var lmm := StandardMaterial3D.new()
	lmm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lmm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lmm.albedo_color = Color(0.3, 1.6, 2.0, 0.55)
	lane_marker.material_override = lmm
	add_child(lane_marker)


func _emissive(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## A car facing -Z (its rear faces the player). Player car gets a spoiler and underglow.
func _make_car(color: Color, player := false, kind := "sedan") -> Node3D:
	var root := Node3D.new()
	var body := Node3D.new()
	root.add_child(body)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.metallic = 0.6
	paint.roughness = 0.25
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.05, 0.07, 0.1)
	glass.roughness = 0.05
	var tyre := StandardMaterial3D.new()
	tyre.albedo_color = Color(0.03, 0.03, 0.03)
	var length := 4.4 if kind == "sedan" else 6.5
	var height := 0.8 if kind == "sedan" else 2.0
	_box(body, Vector3(1.9, height, length), Vector3(0, 0.25 + height * 0.5, 0), paint)
	if kind == "sedan":
		_box(body, Vector3(1.65, 0.55, 2.1), Vector3(0, 0.25 + height + 0.27, 0.25), glass)
	for wx in [-0.88, 0.88]:
		for wz in [-length * 0.32, length * 0.32]:
			var w := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.36
			cyl.bottom_radius = 0.36
			cyl.height = 0.3
			w.mesh = cyl
			w.material_override = tyre
			w.rotation = Vector3(0, 0, PI / 2)
			w.position = Vector3(wx, 0.36, wz)
			body.add_child(w)
	var tail := _emissive(Color(2.2, 0.08, 0.08))
	for tx in [-0.7, 0.7]:
		_box(body, Vector3(0.45, 0.14, 0.05), Vector3(tx, 0.25 + height * 0.75, length * 0.5 + 0.02), tail)
	if player:
		brake_mats.append(tail)
		_box(body, Vector3(1.9, 0.06, 0.4), Vector3(0, 0.25 + height + 0.45, length * 0.5 - 0.15), paint)   # spoiler
		_box(body, Vector3(0.08, 0.4, 0.08), Vector3(-0.7, 0.25 + height + 0.2, length * 0.5 - 0.15), paint)
		_box(body, Vector3(0.08, 0.4, 0.08), Vector3(0.7, 0.25 + height + 0.2, length * 0.5 - 0.15), paint)
		var glow := MeshInstance3D.new()
		var q := PlaneMesh.new()
		q.size = Vector2(2.6, 5.2)
		glow.mesh = q
		var gm := _emissive(Color(0.2, 1.4, 2.2, 0.6))
		gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		glow.material_override = gm
		glow.position = Vector3(0, 0.03, 0)
		body.add_child(glow)
		car_body = body
	else:
		root.set_meta("blinkers", [])
		var blink := _emissive(Color(2.5, 1.2, 0.0))
		for bx in [-0.9, 0.9]:
			var bl := _box(body, Vector3(0.12, 0.12, 0.06), Vector3(bx, 0.25 + height * 0.55, length * 0.5 + 0.03), blink)
			bl.visible = false
			root.get_meta("blinkers").append(bl)
	return root


# ---------------------------------------------------------------- HUD

func _build_dashboard() -> void:
	dash = GazePanel.new(Vector2(1.3, 0.2), "", 34, Color(0.02, 0.02, 0.05, 0.65))
	anchor.add_child(dash)
	dash.position = UI.place(Vector3(0, center.y, 0), 0.0, 0.0, 15.0, 3.2)
	dash.look_at(Vector3(0, center.y, 0), Vector3.UP, true)
	var bar_bg := _box(dash, Vector3(1.1, 0.045, 0.005), Vector3(0, -0.14, 0), _emissive(Color(0.12, 0.12, 0.15)))
	bar_bg.name = "rpm_bg"
	green_zone = _box(dash, Vector3(1.1 * (SHIFT_GREEN[1] - SHIFT_GREEN[0]) / 8000.0, 0.05, 0.004), Vector3(-0.55 + 1.1 * ((SHIFT_GREEN[0] + SHIFT_GREEN[1]) * 0.5 - 1000.0) / 8000.0, -0.14, 0.002), _emissive(Color(0.1, 0.6, 0.2)))
	rpm_fill_mat = _emissive(Color(1.5, 1.2, 0.3))
	rpm_fill = _box(dash, Vector3(1.1, 0.03, 0.006), Vector3(0, -0.14, 0.006), rpm_fill_mat)
	msg_panel = GazePanel.new(Vector2(1.6, 0.22), "", 64, Color(0, 0, 0, 0))
	anchor.add_child(msg_panel)
	msg_panel.position = UI.place(Vector3(0, center.y, 0), 0.0, 0.0, 6.0, 3.0)
	msg_panel.look_at(Vector3(0, center.y, 0), Vector3.UP, true)


func _msg(text: String, secs := 1.2, color := Color(1, 1, 1)) -> void:
	msg_panel.set_text(text)
	msg_panel.label.modulate = color
	msg_t = secs


func _update_dashboard() -> void:
	var kmh := speed * 3.6
	var left := maxf(0.0, RACE_LEN - dist)
	var gear_txt := "%d%s" % [gear + 1, " (wink R)" if manual else ""]
	dash.set_text("%3d km/h    gear %s\n%.2f km left    %s    crashes %d" % [roundi(kmh), gear_txt, left / 1000.0, _fmt_time(race_t), crashes])
	var frac := clampf((rpm - 1000.0) / 8000.0, 0.0, 1.0)
	rpm_fill.scale = Vector3(maxf(frac, 0.001), 1, 1)
	rpm_fill.position.x = -0.55 + 0.55 * frac
	var in_green := rpm >= SHIFT_GREEN[0] and rpm <= SHIFT_GREEN[1]
	rpm_fill_mat.albedo_color = Color(0.3, 2.0, 0.5) if (manual and in_green) else (Color(2.5, 0.2, 0.2) if rpm > 8800.0 else Color(1.5, 1.2, 0.3))
	green_zone.visible = manual


static func _fmt_time(t: float) -> String:
	return "%d:%04.1f" % [int(t) / 60, fmod(t, 60.0)]


# ---------------------------------------------------------------- intro

func _show_intro() -> void:
	state = "intro"
	var lids_ok: bool = ctx.has_eyelid_data() or not gaze.xr_active
	var note := "" if lids_ok else "\n(No eyelid data: gas is automatic, close your eyes to brake.\nTurn on OSC in SteamVR's Steam Link settings for full control.)"
	intro_panel = GazePanel.new(Vector2(1.5, 0.42), "LANE RACER\nEyes open = gas.  Squint = ease off.  Close both eyes = BRAKE.\nLook at a lane to move into it.%s" % note, 30)
	anchor.add_child(intro_panel)
	intro_panel.position = UI.place(Vector3(0, center.y, 0), 0.0, 0.0, 6.0, 2.4)
	intro_panel.look_at(Vector3(0, center.y, 0), Vector3.UP, true)
	var start_card := GazePanel.new(Vector2(0.5, 0.18), "Start", 40)
	var gears_card := GazePanel.new(Vector2(0.62, 0.18), "", 28)
	var set_gears_text := func():
		gears_card.set_text("Gears: MANUAL\n(wink your right eye)" if manual else "Gears: AUTO")
	set_gears_text.call()
	ctx.add_card(anchor, start_card, 0.8, _start_countdown)
	ctx.add_card(anchor, gears_card, 0.8, func():
		manual = not manual
		UI.set_setting("laneracer", "manual", manual)
		set_gears_text.call())
	start_card.position = UI.place(Vector3(0, center.y, 0), 0.0, -9.0, -5.0, 2.4)
	gears_card.position = UI.place(Vector3(0, center.y, 0), 0.0, 9.0, -5.0, 2.4)
	for c in [start_card, gears_card]:
		c.look_at(Vector3(0, center.y, 0), Vector3.UP, true)
		intro_cards.append(c)


func _start_countdown() -> void:
	if state != "intro":
		return
	for c in intro_cards:
		ctx.remove_card(c)
	intro_cards.clear()
	intro_panel.queue_free()
	state = "countdown"
	state_t = 0.0
	print("[racer] start (manual gears: %s, eyelid data: %s)" % [manual, ctx.has_eyelid_data()])


# ---------------------------------------------------------------- input

func _eyes() -> void:
	var op: Vector2 = ctx.eye_openness()
	braking = op.x < 0.3 and op.y < 0.3
	# Throttle follows the more-open eye, so a wink doesn't cut the gas.
	throttle = 0.0 if braking else clampf((maxf(op.x, op.y) - 0.3) / 0.5, 0.0, 1.0)
	# Right-eye wink: right shut, left open.
	var winking := op.y < 0.3 and op.x > 0.7
	wink_cool = maxf(0.0, wink_cool - get_process_delta_time())
	if winking:
		wink_t += get_process_delta_time()
		if wink_t > 0.07 and wink_cool <= 0.0 and manual and state == "race":
			wink_cool = 0.45
			_shift_up()
	else:
		wink_t = 0.0


func _gaze_lane() -> int:
	var o := gaze.origin
	var d := gaze.dir
	var x: float
	if d.y < -0.012:
		x = (o + d * (-o.y / d.y)).x
	elif d.z < -0.05:
		x = o.x + d.x * (150.0 / -d.z)
	else:
		return -1
	var best := 0
	for i in LANES.size():
		if absf(x - LANES[i]) < absf(x - LANES[best]):
			best = i
	return best


func _shift_up() -> void:
	if gear >= GEARS.size() - 1:
		return
	var r := rpm
	gear += 1
	if r >= SHIFT_GREEN[0] and r <= SHIFT_GREEN[1]:
		perfect_shifts += 1
		speed += 2.5
		_msg("PERFECT SHIFT!", 0.9, Color(0.4, 1.0, 0.5))
		ctx.sfx.play("pop", 8)
	elif r > SHIFT_GREEN[1]:
		_msg("Late shift", 0.7, Color(1, 0.6, 0.4))
	elif r >= 6400.0:
		_msg("Good shift", 0.7)
	else:
		_msg("Early shift", 0.7, Color(1, 0.8, 0.4))
	print("[racer] shift to %d at %d rpm" % [gear + 1, r])


# ---------------------------------------------------------------- loop

func tick(delta: float) -> void:
	state_t += delta
	_eyes()

	match state:
		"countdown":
			var n := 3 - int(state_t)
			if n > 0:
				if msg_panel.label.text != str(n):
					_msg(str(n), 1.0, Color(1, 0.4, 0.3))
					ctx.sfx.play("tick")
			else:
				state = "race"
				_msg("GO!", 0.8, Color(0.4, 1, 0.5))
				ctx.sfx.play("start")
		"race":
			race_t += delta
			_drive(delta)
		"finish":
			speed = maxf(0.0, speed - 12.0 * delta)
			if state_t > 2.5:
				_finish()
				return

	dist += speed * delta
	top_speed = maxf(top_speed, speed)
	_steer(delta)
	_scroll(delta)
	_update_traffic(delta)
	_update_car_visuals(delta)

	rig_x = lerpf(rig_x, car_x, 1.0 - exp(-delta * 2.5))
	ctx.set_rig_offset(Vector3(rig_x, 0, 0))
	anchor.position = Vector3(rig_x, 0, 0)

	engine.rpm = rpm
	engine.throttle = throttle if state == "race" else 0.2
	msg_t -= delta
	msg_panel.visible = msg_t > 0.0
	_update_dashboard()


func _drive(delta: float) -> void:
	if braking:
		speed = maxf(0.0, speed - BRAKE * delta)
	else:
		var a: float = GEAR_ACCEL[gear] * throttle
		if speed >= GEARS[gear]:
			a = 0.0   # rev limiter
		speed += a * delta
		if not manual and rpm > 8400.0 and gear < GEARS.size() - 1:
			gear += 1
	speed -= (0.00016 * speed * speed + (2.5 if throttle < 0.1 else 0.0)) * delta
	speed = maxf(speed, 0.0)
	while gear > 0 and speed < GEARS[gear - 1] * 0.55:
		gear -= 1
	rpm = 1000.0 + clampf(speed / GEARS[gear], 0.0, 1.0) * 8000.0
	if speed >= GEARS[gear] - 0.1 and throttle > 0.2:
		rpm += randf_range(-250.0, 0.0)   # bouncing off the limiter
	invuln = maxf(0.0, invuln - delta)

	if dist >= RACE_LEN:
		state = "finish"
		state_t = 0.0
		_msg("FINISH!  %s" % _fmt_time(race_t), 3.0, Color(1, 0.85, 0.3))
		ctx.sfx.play("win")
		print("[racer] finish time=%.2f crashes=%d near=%d perfect=%d top=%d km/h" % [race_t, crashes, near_misses, perfect_shifts, roundi(top_speed * 3.6)])


func _steer(delta: float) -> void:
	var gl := _gaze_lane()
	if gl >= 0 and state != "intro":
		if gl == gaze_lane:
			gaze_lane_t += delta
		else:
			gaze_lane = gl
			gaze_lane_t = 0.0
		if gaze_lane_t > 0.12:
			lane_target = gaze_lane
	var target_x: float = LANES[lane_target]
	var dx := target_x - car_x
	var max_vx := clampf(speed * 0.3, 0.0, 11.0)
	var want := signf(dx) * minf(max_vx, absf(dx) * 6.0)
	car_vx = move_toward(car_vx, want, 45.0 * delta)
	car_x += car_vx * delta
	lane_marker.position = Vector3(target_x, 0.02, CAR_Z - 16.0)
	lane_marker.visible = state != "intro"


func _scroll(delta: float) -> void:
	road_mat.set_shader_parameter("offset", dist)
	var dz := speed * delta
	for b in buildings:
		var n: Node3D = b.node
		n.position.z += dz
		if n.position.z > 40.0:
			n.position.z -= 400.0
	for p in lights:
		p.position.z += dz
		if p.position.z > 20.0:
			p.position.z -= 360.0
	if finish_arch == null and RACE_LEN - dist < 320.0:
		finish_arch = _make_finish()
		add_child(finish_arch)
	if finish_arch:
		finish_arch.position.z = CAR_Z - (RACE_LEN - dist)


func _make_finish() -> Node3D:
	var arch := Node3D.new()
	var mat := _emissive(Color(2.0, 2.0, 2.0))
	var dark := _emissive(Color(0.05, 0.05, 0.05))
	_box(arch, Vector3(0.5, 7.0, 0.5), Vector3(-7.6, 3.5, 0), mat)
	_box(arch, Vector3(0.5, 7.0, 0.5), Vector3(7.6, 3.5, 0), mat)
	for i in 16:
		_box(arch, Vector3(1.0, 0.5, 0.3), Vector3(-7.5 + i * 1.0, 6.75 + (0.5 if i % 2 == 0 else 0.0), 0), mat if i % 2 == 0 else dark)
		_box(arch, Vector3(1.0, 0.5, 0.3), Vector3(-7.5 + i * 1.0, 6.75 + (0.0 if i % 2 == 0 else 0.5), 0), dark if i % 2 == 0 else mat)
	return arch


# ---------------------------------------------------------------- traffic

func _spawn_row() -> void:
	var p := clampf(dist / RACE_LEN, 0.0, 1.0)
	var n := 1 + int(randf() < 0.3 + p * 0.6) + int(randf() < p * 0.45)   # 1..3, never all 4 lanes
	var lanes := [0, 1, 2, 3]
	lanes.shuffle()
	for i in n:
		var kind := "van" if randf() < 0.18 else "sedan"
		var c := _make_car(TRAFFIC_COLORS.pick_random(), false, kind)
		add_child(c)
		var lane: int = lanes[i]
		var t := {"node": c, "lane": lane, "x": LANES[lane], "z": SPAWN_Z + randf_range(-12.0, 12.0),
			"speed": randf_range(20.0, 33.0), "knocked": false, "passed": false, "vy": 0.0, "spin": 0.0,
			"change_at": randf_range(-170.0, -70.0) if (p > 0.25 and randf() < 0.25) else 1e9, "target": -1, "blink": 0.0,
			"len": 6.5 if kind == "van" else 4.4}
		traffic.append(t)
	next_row = dist + lerpf(80.0, 34.0, p) * randf_range(0.8, 1.3)


func _lane_free(lane: int, z: float, ignore: Dictionary) -> bool:
	for o in traffic:
		if not is_same(o, ignore) and absf(o.z - z) < 14.0 and absf(o.x - LANES[lane]) < 2.5:
			return false
	return true


func _update_traffic(delta: float) -> void:
	if state == "race" and dist >= next_row and dist < RACE_LEN - 250.0:
		_spawn_row()
	for i in range(traffic.size() - 1, -1, -1):
		var t: Dictionary = traffic[i]
		var node: Node3D = t.node
		if t.knocked:
			t.z += (speed - t.speed * 0.3) * delta
			t.vy -= 20.0 * delta
			node.position.y = maxf(0.0, node.position.y + t.vy * delta)
			node.rotation.y += t.spin * delta
			t.x += signf(t.x - car_x + 0.01) * 6.0 * delta
		else:
			t.z += (speed - t.speed) * delta
			# Occasional lane changes (with blinkers) later in the race.
			if t.target < 0 and t.z > t.change_at:
				var opts := []
				for dl in [-1, 1]:
					var nl: int = t.lane + dl
					if nl >= 0 and nl < 4 and _lane_free(nl, t.z, t):
						opts.append(nl)
				t.change_at = 1e9
				if not opts.is_empty():
					t.target = opts.pick_random()
					t.blink = 1.0
			if t.target >= 0:
				var bl: Array = node.get_meta("blinkers")
				var side := 0 if LANES[t.target] < t.x else 1
				bl[side].visible = fmod(Time.get_ticks_msec() / 1000.0, 0.5) < 0.25
				if t.blink > 0.0:
					t.blink -= delta
				else:
					t.x = move_toward(t.x, LANES[t.target], 2.2 * delta)
					if absf(t.x - LANES[t.target]) < 0.01:
						t.lane = t.target
						t.target = -1
						bl[0].visible = false
						bl[1].visible = false
			# Collision / near miss with the player.
			var dz: float = t.z - CAR_Z
			var reach: float = (t.len + 4.4) * 0.5
			if state == "race" and invuln <= 0.0 and absf(dz) < reach and absf(t.x - car_x) < 1.9:
				_crash(t)
			elif not t.passed and dz > reach:
				t.passed = true
				var lat := absf(t.x - car_x)
				if state == "race" and lat < 3.1 and speed - t.speed > 12.0:
					near_misses += 1
					speed += 3.0
					_msg("NEAR MISS!", 0.7, Color(0.4, 0.9, 1.0))
					ctx.sfx.play("blink")
		node.position.x = t.x
		node.position.z = t.z
		if t.z > 25.0 or t.z < SPAWN_Z - 60.0:
			node.queue_free()
			traffic.remove_at(i)


func _crash(t: Dictionary) -> void:
	crashes += 1
	invuln = 1.3
	t.knocked = true
	t.vy = 5.0
	t.spin = randf_range(-6.0, 6.0)
	speed = minf(speed, t.speed * 0.55)
	crash_flash = 1.0
	_msg("CRASH!", 1.0, Color(1, 0.3, 0.2))
	ctx.sfx.play("bad")
	print("[racer] crash #%d at %.0f m" % [crashes, dist])


func _update_car_visuals(delta: float) -> void:
	car.position = Vector3(car_x, 0, CAR_Z)
	car_body.rotation = Vector3(0, -car_vx * 0.03, car_vx * 0.012)
	crash_flash = maxf(0.0, crash_flash - delta * 2.0)
	car_body.position = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * 0.08 * crash_flash
	car.visible = invuln <= 0.0 or fmod(invuln, 0.2) < 0.13
	for m in brake_mats:
		m.albedo_color = Color(5.0, 0.15, 0.15) if braking else Color(2.2, 0.08, 0.08)


func _finish() -> void:
	var score := int(maxf(0.0, (150.0 - race_t) * 40.0 + near_misses * 25.0 + perfect_shifts * 20.0 - crashes * 100.0))
	ctx.finish_game(score, "Time %s   top %d km/h\n%d crashes · %d near misses%s" % [
		_fmt_time(race_t), roundi(top_speed * 3.6), crashes, near_misses,
		(" · %d perfect shifts" % perfect_shifts) if manual else ""])
