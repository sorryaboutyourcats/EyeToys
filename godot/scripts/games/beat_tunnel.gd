extends Node3D
## BEAT TUNNEL - fly through a neon tunnel to an EDM track you shape with
## your eyes and head (inspired by the idea of performing music, like
## PixelJunk 4am; everything here is original).
##   Gates arrive on the beat: look at each gate as it crosses the guide ring.
##   Stare at an instrument orb (corners) to fade that part in or out.
##   Tilt your head = filter sweep. Nod on the beat = GROOVE multiplier.
##   Close your eyes = reverb wash. Double blink = crash cymbal.
##   Fill the energy bar = DROP (8 bars, double points, new tunnel style).
## 64 bars per set. Desktop: mouse = gaze, Space = close eyes, N = nod.

const ID := "beattunnel"
const TITLE := "Beat Tunnel"
const BLURB := "Look at gates on the beat.\nStare at instruments to mix.\nTilt = filter, nod = groove."
const HIDE_CURSOR := true

const SET_BARS := 64
const D := 6.0              # metres travelled per beat
const HIT_Z := 10.0         # gates are judged as they cross this distance
const R_TUNNEL := 5.2
const R_GATE := 2.4         # ~13.5 deg from the centre at HIT_Z
const N_RINGS := 40
const LOOKAHEAD := 24.0     # beats of gates scheduled ahead
const STEMS := ["kick", "bass", "perc", "lead", "chords", "drop"]
const ORB_STEMS := [1, 2, 3, 4]
const ORB_NAMES := ["BASS", "PERC", "LEAD", "CHORDS"]
const ORB_COLORS := [Color(0.7, 0.3, 1.0), Color(1.0, 0.85, 0.2), Color(0.2, 0.95, 1.0), Color(1.0, 0.35, 0.65)]
const PALETTES := [
	[Color(0.1, 0.9, 1.0), Color(1.0, 0.2, 0.8), Color(0.02, 0.0, 0.06)],
	[Color(1.0, 0.45, 0.05), Color(1.0, 0.1, 0.25), Color(0.06, 0.0, 0.02)],
	[Color(0.3, 1.0, 0.4), Color(0.1, 0.5, 1.0), Color(0.0, 0.04, 0.04)],
	[Color(1.0, 0.95, 0.3), Color(0.6, 0.2, 1.0), Color(0.03, 0.0, 0.06)],
	[Color(1.0, 1.0, 1.0), Color(0.3, 0.6, 1.0), Color(0.0, 0.0, 0.03)],
	[Color(1.0, 0.25, 0.25), Color(1.0, 0.8, 0.2), Color(0.05, 0.01, 0.0)],
]

var ctx
var gaze: Gaze
var center: Vector3
var base_yaw: float
var signals := EyeSignals.new()

# audio
var music: AudioStreamPlayer
var sync_stream: AudioStreamSynchronized
var shots := {}
var shot_players: Array[AudioStreamPlayer] = []
var bus := -1
var stem_on := [true, true, false, false, false, false]
var stem_vol := [1.0, 1.0, 0.0, 0.0, 0.0, 0.0]
var loading := true
var load_task := -1
var load_result := {}
var start_usec := 0
var beat := -8.0            # negative while loading (idle tunnel)

# tunnel
var rings: Array = []       # {node, mesh: ImmediateMesh, k}
var ring_mats := {}         # palette idx -> [matA, matB]
var style_bar := -1
var style := {}
var styles_by_block := {}
var gates: Array = []
var next_gate := 8.0
var last_gate_dir := 0
var guide: MeshInstance3D
var guide_mat: StandardMaterial3D
var reticle: MeshInstance3D

# play state
var score := 0
var energy := 20.0
var groove := 0
var drop_until_bar := -1
var riser_played := false
var drops := 0
var perfects := 0
var goods := 0
var misses := 0
var orbs: Array = []
var hud: GazePanel
var msg: GazePanel
var msg_t := 0.0
var energy_fill: MeshInstance3D
var energy_mat: StandardMaterial3D
var flash := 0.0
var head_hist: Array = []      # [time, y] over the last ~0.6 s
var clock := 0.0
var last_bob_beat := -10.0
var finished := false
var intro: GazePanel


func start(p_ctx) -> void:
	ctx = p_ctx
	gaze = ctx.gaze
	center = gaze.head_origin
	base_yaw = UI.yaw_of(gaze.head_dir)
	ctx.set_env_props_visible(false)
	var env: Environment = ctx.environment
	env.glow_enabled = true
	env.glow_intensity = 1.1
	env.glow_bloom = 0.2
	env.background_color = PALETTES[0][2]
	_setup_bus()
	style = _make_style(0)
	_build_tunnel()
	_build_orbs()
	_build_hud()
	intro = _panel(Vector2(1.6, 0.36), "BEAT TUNNEL\nLook at each gate as it crosses the ring.  Stare at an instrument to mix it in.\nTilt your head = filter.  Nod on the beat = groove.  Close your eyes = reverb.", 26, 0.0, 7.0, 3.0)
	_msg("tuning up…", 3.0)
	load_task = WorkerThreadPool.add_task(func(): load_result = EdmSynth.render_all(), false, "render EDM")


func stop() -> void:
	print("[tunnel] stopped: score=%d perfect=%d good=%d miss=%d drops=%d" % [score, perfects, goods, misses, drops])
	if music:
		music.stop()
	if bus >= 0:
		AudioServer.set_bus_effect_enabled(bus, 0, false)
	if load_task >= 0 and loading:
		WorkerThreadPool.wait_for_task_completion(load_task)


# ---------------------------------------------------------------- audio

func _setup_bus() -> void:
	bus = AudioServer.get_bus_index("Music")
	if bus == -1:
		bus = AudioServer.bus_count
		AudioServer.add_bus(bus)
		AudioServer.set_bus_name(bus, "Music")
		AudioServer.set_bus_send(bus, "Master")
		var lpf := AudioEffectLowPassFilter.new()
		lpf.cutoff_hz = 20000.0
		lpf.resonance = 0.7
		AudioServer.add_bus_effect(bus, lpf, 0)
		var rev := AudioEffectReverb.new()
		rev.room_size = 0.85
		rev.damping = 0.4
		rev.wet = 0.0
		rev.dry = 1.0
		AudioServer.add_bus_effect(bus, rev, 1)
	AudioServer.set_bus_effect_enabled(bus, 0, true)
	(AudioServer.get_bus_effect(bus, 0) as AudioEffectLowPassFilter).cutoff_hz = 20000.0
	(AudioServer.get_bus_effect(bus, 1) as AudioEffectReverb).wet = 0.0
	AudioServer.set_bus_volume_db(bus, -4.0)


func _start_music() -> void:
	sync_stream = AudioStreamSynchronized.new()
	sync_stream.stream_count = STEMS.size()
	for i in STEMS.size():
		sync_stream.set_sync_stream(i, load_result.stems[i])
		sync_stream.set_sync_stream_volume(i, linear_to_db(maxf(stem_vol[i], 0.0001)))
	shots = load_result.shots
	music = AudioStreamPlayer.new()
	music.stream = sync_stream
	music.bus = "Music"
	add_child(music)
	for i in 4:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		add_child(p)
		shot_players.append(p)
	music.play()
	start_usec = Time.get_ticks_usec()
	loading = false
	print("[tunnel] music rendered in %d ms; playing" % load_result.ms)


func _shot(name: String, db := 0.0) -> void:
	if not shots.has(name):
		return
	for p in shot_players:
		if not p.playing:
			p.stream = shots[name]
			p.volume_db = db
			p.play()
			return


func _song_beat() -> float:
	var t := (Time.get_ticks_usec() - start_usec) / 1e6 - AudioServer.get_output_latency()
	return t / EdmSynth.BEAT


# ---------------------------------------------------------------- tunnel

func _make_style(block: int) -> Dictionary:
	if styles_by_block.has(block):
		return styles_by_block[block]
	var sides_opts := [3, 4, 5, 6, 8, 48]
	var s := {"sides": sides_opts[(block * 7 + randi() % 3) % sides_opts.size()],
		"twist": [0.0, 0.08, -0.12, 0.2, 0.04][randi() % 5],
		"pal": block % PALETTES.size(), "width": randf_range(0.12, 0.35),
		"wobble": [0.0, 0.0, 0.35, 0.6][randi() % 4]}
	styles_by_block[block] = s
	return s


func _block_of_beat(k: float) -> int:
	# A new look every 8 bars, and right after each drop.
	return int(floor(k / 32.0)) + drops * 100


func _ring_mats(pal: int) -> Array:
	if not ring_mats.has(pal):
		var mats := []
		for c in [PALETTES[pal][0], PALETTES[pal][1]]:
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = c
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			mats.append(m)
		ring_mats[pal] = mats
	return ring_mats[pal]


func _build_ring_mesh(im: ImmediateMesh, st: Dictionary, k: int) -> void:
	im.clear_surfaces()
	var sides: int = st.sides
	var w: float = st.width
	var wob: float = st.wobble
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in sides + 1:
		var a := TAU * float(i) / sides + PI / 2.0
		var r := R_TUNNEL * (1.0 + wob * 0.12 * sin(a * 3.0 + k * 0.7))
		var d := Vector3(cos(a), sin(a), 0.0)
		im.surface_add_vertex(d * (r - w))
		im.surface_add_vertex(d * r)
	im.surface_end()


func _build_tunnel() -> void:
	for i in N_RINGS:
		var im := ImmediateMesh.new()
		var mi := MeshInstance3D.new()
		mi.mesh = im
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		var ring := {"node": mi, "mesh": im, "k": i - 2}
		_assign_ring(ring, i - 2)
		rings.append(ring)
	# Guide ring at the judgement distance.
	guide = MeshInstance3D.new()
	var gim := ImmediateMesh.new()
	gim.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 65:
		var a := TAU * i / 64.0
		var d := Vector3(cos(a), sin(a), 0)
		gim.surface_add_vertex(d * (R_GATE - 0.03))
		gim.surface_add_vertex(d * (R_GATE + 0.03))
	gim.surface_end()
	guide.mesh = gim
	guide_mat = StandardMaterial3D.new()
	guide_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	guide_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	guide_mat.albedo_color = Color(1, 1, 1, 0.35)
	guide_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	guide.material_override = guide_mat
	guide.position = center + Vector3(0, 0, -HIT_Z)
	add_child(guide)
	# Gaze reticle drawn at the gate distance.
	reticle = MeshInstance3D.new()
	var rim := ImmediateMesh.new()
	rim.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 33:
		var a := TAU * i / 32.0
		var d := Vector3(cos(a), sin(a), 0)
		rim.surface_add_vertex(d * 0.1)
		rim.surface_add_vertex(d * 0.14)
	rim.surface_end()
	reticle.mesh = rim
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = Color(1, 1, 1, 0.5)
	rm.no_depth_test = true
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	reticle.material_override = rm
	add_child(reticle)


func _assign_ring(ring: Dictionary, k: int) -> void:
	ring.k = k
	var st := _make_style(_block_of_beat(k))
	_build_ring_mesh(ring.mesh, st, k)
	ring.node.material_override = _ring_mats(st.pal)[k % 2]
	ring.twist = st.twist


func _update_tunnel() -> void:
	for ring in rings:
		if ring.k < beat - 2.0:
			_assign_ring(ring, ring.k + N_RINGS)
		var z: float = -HIT_Z - (ring.k - beat) * D
		ring.node.position = center + Vector3(0, 0, z)
		ring.node.rotation.z = ring.k * ring.twist + beat * 0.05
	# Beat pulse on every material.
	var fb := fposmod(beat, 1.0)
	var pulse := exp(-fb * 6.0)
	var in_drop := _in_drop()
	var bright := 1.2 + pulse * (2.5 if in_drop else 1.6) + energy * 0.01
	for pal in ring_mats:
		var mats: Array = ring_mats[pal]
		for j in 2:
			var c: Color = PALETTES[pal][j]
			if in_drop:
				c = c.lerp(PALETTES[(pal + int(beat)) % PALETTES.size()][j], 0.5)
			mats[j].albedo_color = c * bright * _filter_dim()
	guide_mat.albedo_color = Color(1, 1, 1, 0.25 + 0.45 * pulse)
	guide.scale = Vector3.ONE * (1.0 + 0.04 * pulse)
	var pal_now: int = _make_style(_block_of_beat(beat)).pal
	ctx.environment.background_color = PALETTES[pal_now][2] + PALETTES[pal_now][0] * (0.03 * pulse + flash * 0.12)


var _filter_amt := 0.0
func _filter_dim() -> float:
	return 1.0 - 0.55 * _filter_amt


# ---------------------------------------------------------------- gates

func _schedule_gates() -> void:
	while next_gate < beat + LOOKAHEAD and next_gate < SET_BARS * 4:
		var k := next_gate
		var bar := int(k) / 4
		var in_beat := int(k) % 4
		var dense := bar >= 8
		var place := true
		if bar < 2:
			place = false
		elif not dense:
			place = in_beat % 2 == 0 and fposmod(k, 1.0) == 0.0
		else:
			place = randf() > 0.15
		if place:
			var dirn := posmod(last_gate_dir + [0, 1, -1, 2, -2, 1, -1].pick_random(), 8)
			last_gate_dir = dirn
			_make_gate(k, dirn)
		# In later bars, sometimes add an off-beat gate (eighth note).
		if dense and bar >= 24 and fposmod(k, 1.0) == 0.0 and randf() < 0.18:
			next_gate = k + 0.5
		else:
			next_gate = floor(k) + 1.0


func _make_gate(k: float, dirn: int) -> void:
	var node := Node3D.new()
	var core := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.36, 0.36, 0.08)
	core.mesh = bm
	core.rotation.z = PI / 4.0
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(3.0, 3.0, 3.0)
	core.material_override = m
	node.add_child(core)
	add_child(node)
	var ang := TAU * dirn / 8.0 + PI / 2.0
	gates.append({"k": k, "ang": ang, "node": node, "mat": m, "best": 999.0, "judged": false, "dead": 0.0})


func _gate_pos(g: Dictionary) -> Vector3:
	return center + Vector3(cos(g.ang) * R_GATE, sin(g.ang) * R_GATE, -HIT_Z - (g.k - beat) * D)


func _update_gates(delta: float) -> void:
	for i in range(gates.size() - 1, -1, -1):
		var g: Dictionary = gates[i]
		var pos := _gate_pos(g)
		g.node.position = pos
		g.node.rotation.z = beat * 1.5
		if g.dead > 0.0:
			g.dead += delta
			g.node.scale = Vector3.ONE * (1.0 + g.dead * 8.0)
			g.mat.albedo_color.a = maxf(0.0, 1.0 - g.dead * 4.0)
			if g.dead > 0.3:
				g.node.queue_free()
				gates.remove_at(i)
			continue
		if not g.judged:
			var dt_beats: float = beat - g.k
			if absf(dt_beats) < 0.2:
				g.best = minf(g.best, gaze.angle_to(pos))
			# Pulse brighter as it approaches the ring.
			var near := clampf(1.0 - absf(dt_beats) / 2.0, 0.0, 1.0)
			var pal: int = _make_style(_block_of_beat(beat)).pal
			g.mat.albedo_color = Color(2.0, 2.0, 2.0) + PALETTES[pal][1] * near * 2.0
			if dt_beats > 0.2:
				_judge(g)
		elif pos.z > center.z + 2.0:
			g.node.queue_free()
			gates.remove_at(i)


func _judge(g: Dictionary) -> void:
	g.judged = true
	var mult := (1.0 + minf(groove, 8) * 0.25) * (2.0 if _in_drop() else 1.0)
	if g.best < 3.5:
		perfects += 1
		score += int(100 * mult)
		energy += 6.0
		_hit_fx(g, "PERFECT")
	elif g.best < 7.0:
		goods += 1
		score += int(50 * mult)
		energy += 3.0
		_hit_fx(g, "good")
	else:
		misses += 1
		energy -= 6.0
		g.mat.albedo_color = Color(0.4, 0.1, 0.1, 0.6)
		g.mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA


func _hit_fx(g: Dictionary, label: String) -> void:
	g.dead = 0.001
	g.mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var bar := int(floor(beat)) / 4
	_shot("stab%d" % (bar % 4), -4.0 if label == "PERFECT" else -9.0)
	if label == "PERFECT":
		flash = maxf(flash, 0.15)


# ---------------------------------------------------------------- orbs

func _build_orbs() -> void:
	var shapes := []
	var ico := SphereMesh.new()
	ico.radius = 0.22
	ico.height = 0.44
	ico.radial_segments = 6
	ico.rings = 3
	shapes.append(ico)
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 0.32
	shapes.append(box)
	var tor := TorusMesh.new()
	tor.inner_radius = 0.12
	tor.outer_radius = 0.24
	shapes.append(tor)
	var sph := SphereMesh.new()
	sph.radius = 0.22
	sph.height = 0.44
	shapes.append(sph)
	var spots := [Vector2(-24, 12), Vector2(24, 12), Vector2(-24, -13), Vector2(24, -13)]
	for i in 4:
		var node := Node3D.new()
		add_child(node)
		node.global_position = UI.place(center, base_yaw, spots[i].x, spots[i].y, 5.0)
		var mi := MeshInstance3D.new()
		mi.mesh = shapes[i]
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.material_override = m
		node.add_child(mi)
		var ring := DwellRing.new(0.36, ORB_COLORS[i])
		node.add_child(ring)
		var label := Label3D.new()
		label.text = ORB_NAMES[i]
		label.font_size = 64
		label.pixel_size = 0.0025
		label.position = Vector3(0, -0.42, 0)
		label.modulate = ORB_COLORS[i]
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		node.add_child(label)
		orbs.append({"node": node, "mesh": mi, "mat": m, "ring": ring, "label": label, "stem": ORB_STEMS[i], "dwell": 0.0, "lock": false})


func _orb_pulse(stem: int, b: float) -> float:
	var f := fposmod(b, 1.0)
	match stem:
		1: return exp(-absf(f - 0.5) * 18.0)                       # bass: offbeat
		2: return exp(-fposmod(b * 4.0, 1.0) * 6.0) * 0.7          # perc: sixteenths
		3: return exp(-fposmod(b * 4.0, 1.0) * 4.0)                # lead: arpeggio
		_: return exp(-fposmod(b / 4.0, 1.0) * 3.0) * 0.6 + 0.3    # chords: per bar


func _update_orbs(delta: float) -> void:
	var in_drop := _in_drop()
	for i in orbs.size():
		var o: Dictionary = orbs[i]
		var on: bool = stem_on[o.stem]
		var looking := gaze.is_looking_at(o.node.global_position, 0.3, 3.0)
		if in_drop:
			o.dwell = 0.0
		elif looking and not o.lock:
			o.dwell += delta
		else:
			o.dwell = maxf(0.0, o.dwell - delta * 2.0)
			if not looking:
				o.lock = false
		o.ring.set_progress(o.dwell / 0.75)
		o.ring.look_at(gaze.head_origin, Vector3.UP, true)
		if o.dwell >= 0.75:
			o.dwell = 0.0
			o.lock = true    # look away before toggling again
			stem_on[o.stem] = not stem_on[o.stem]
			ctx.sfx.play("tick")
			print("[tunnel] %s %s" % [ORB_NAMES[i], "ON" if stem_on[o.stem] else "OFF"])
		var p: float = _orb_pulse(o.stem, beat) * stem_vol[o.stem]
		o.mesh.scale = Vector3.ONE * (1.0 + 0.35 * p)
		o.mesh.rotation += Vector3(0.4, 0.7, 0.2) * delta * (1.0 + 2.0 * stem_vol[o.stem])
		var col: Color = ORB_COLORS[i]
		if on or in_drop:
			o.mat.albedo_color = col * (1.5 + 2.5 * p)
		else:
			o.mat.albedo_color = Color(col.r * 0.5, col.g * 0.5, col.b * 0.5, 0.35)
		o.label.text = "%s %s" % [ORB_NAMES[i], "ON" if on else "off"]


# ---------------------------------------------------------------- HUD

func _panel(size: Vector2, text: String, font: int, yaw: float, pitch: float, dist: float) -> GazePanel:
	var p := GazePanel.new(size, text, font, Color(0.02, 0.0, 0.05, 0.55))
	add_child(p)
	p.global_position = UI.place(center, base_yaw, yaw, pitch, dist)
	p.look_at(center, Vector3.UP, true)
	return p


func _build_hud() -> void:
	hud = _panel(Vector2(1.5, 0.16), "", 30, 0.0, 19.0, 4.0)
	var bg := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.3, 0.04, 0.005)
	bg.mesh = bm
	var bgm := StandardMaterial3D.new()
	bgm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bgm.albedo_color = Color(0.15, 0.15, 0.2)
	bg.material_override = bgm
	bg.position = Vector3(0, -0.11, 0)
	hud.add_child(bg)
	energy_fill = MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(1.3, 0.03, 0.006)
	energy_fill.mesh = fm
	energy_mat = StandardMaterial3D.new()
	energy_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	energy_fill.material_override = energy_mat
	energy_fill.position = Vector3(0, -0.11, 0.004)
	hud.add_child(energy_fill)
	msg = GazePanel.new(Vector2(1.6, 0.25), "", 70, Color(0, 0, 0, 0))
	add_child(msg)
	msg.global_position = UI.place(center, base_yaw, 0.0, 0.0, 6.0)
	msg.look_at(center, Vector3.UP, true)


func _msg(text: String, secs := 1.0) -> void:
	msg.set_text(text)
	msg_t = secs


func _update_hud() -> void:
	var mult := (1.0 + minf(groove, 8) * 0.25) * (2.0 if _in_drop() else 1.0)
	var bar := maxi(0, int(floor(beat)) / 4)
	hud.set_text("%d    x%.2f%s    bar %d/%d" % [score, mult, "  DROP!" if _in_drop() else "", mini(bar + 1, SET_BARS), SET_BARS])
	var e := clampf(energy / 100.0, 0.0, 1.0)
	energy_fill.scale = Vector3(maxf(e, 0.001), 1, 1)
	energy_fill.position.x = -0.65 + 0.65 * e
	energy_mat.albedo_color = Color(3, 1, 3) if _in_drop() else Color(0.4, 1.5, 2.5).lerp(Color(3, 0.6, 2.4), e)


# ---------------------------------------------------------------- head, eyes, mix

func _in_drop() -> bool:
	return drop_until_bar >= 0 and int(floor(beat)) / 4 < drop_until_bar


func _update_head_and_eyes(delta: float) -> void:
	# Filter: tilt either way (roll) closes a low-pass filter.
	var hb := gaze.head_basis
	var roll := rad_to_deg(atan2(-hb.x.y, hb.y.y))
	var target_amt := 0.0 if _in_drop() else clampf((absf(roll) - 4.0) / 22.0, 0.0, 1.0)
	_filter_amt = lerpf(_filter_amt, target_amt, 1.0 - exp(-delta * 10.0))
	var lpf := AudioServer.get_bus_effect(bus, 0) as AudioEffectLowPassFilter
	lpf.cutoff_hz = lerpf(20000.0, 350.0, pow(_filter_amt, 0.6))

	# Reverb: closing your eyes washes the music out.
	var op: Vector2 = ctx.eye_openness()
	var closed := op.x < 0.3 and op.y < 0.3
	var rev := AudioServer.get_bus_effect(bus, 1) as AudioEffectReverb
	rev.wet = lerpf(rev.wet, 0.6 if closed else 0.0, 1.0 - exp(-delta * 4.0))
	rev.dry = 1.0 - rev.wet * 0.5

	# Groove: head nods. A nod's low point that lands on the beat raises the
	# multiplier; off-beat nods lower it; no nods for a while lets it decay.
	clock += delta
	var y := gaze.head_origin.y
	if not gaze.xr_active and Input.is_key_pressed(KEY_N):
		y -= 0.03
	head_hist.append([clock, y])
	while head_hist.size() > 2 and clock - float(head_hist[0][0]) > 0.6:
		head_hist.pop_front()
	var n := head_hist.size()
	if n >= 5:
		var y_prev: float = head_hist[n - 2][1]
		var y_prev2: float = head_hist[n - 3][1]
		var hi := -INF
		for h in head_hist:
			hi = maxf(hi, h[1])
		if y_prev < y_prev2 and y_prev <= y and hi - y_prev > 0.012 and beat - last_bob_beat > 0.4:
			var off := absf(beat - round(beat))
			groove = mini(groove + 1, 8) if off < 0.15 else maxi(groove - 1, 0)
			last_bob_beat = beat
	if beat - last_bob_beat > 2.5 and groove > 0:
		groove -= 1
		last_bob_beat = beat - 1.5

	# Double blink: crash cymbal.
	var ang := gaze.to_head_angles(gaze.raw_dir if gaze.source == "eyes" else gaze.dir)
	var valid := not closed and (gaze.eye_fresh if gaze.source == "eyes" else true)
	for e in signals.push(delta, valid, ang, 0.0, gaze.dir, op if ctx.has_eyelid_data() else Vector2(-1, -1)):
		if e.kind == "double_blink":
			_shot("crash", -3.0)
			flash = 1.0


func _update_mix(delta: float) -> void:
	var in_drop := _in_drop()
	for i in STEMS.size():
		var want: bool
		if i == 0:
			want = true                     # the kick never stops
		elif i == 5:
			want = in_drop                  # the supersaw hook is the drop
		else:
			want = stem_on[i] or in_drop    # the drop brings everything in
		stem_vol[i] = move_toward(stem_vol[i], 1.0 if want else 0.0, delta * 2.0)
		sync_stream.set_sync_stream_volume(i, linear_to_db(maxf(stem_vol[i], 0.0001)))

	var bar := int(floor(beat)) / 4
	if in_drop:
		energy = 100.0
		return
	if drop_until_bar >= 0:
		# A drop just ended: back to building, with a fresh tunnel look.
		drop_until_bar = -1
		energy = 35.0
		riser_played = false
	# Energy builds with a fuller mix (and good hits), and slowly drains.
	var active := 0
	for s_i in ORB_STEMS:
		if stem_on[s_i]:
			active += 1
	energy = clampf(energy + (0.35 * active - 1.2) * delta, 0.0, 100.0)
	if energy >= 85.0 and not riser_played:
		riser_played = true
		_shot("riser", -2.0)
	if energy >= 100.0:
		drop_until_bar = bar + 8
		drops += 1
		_msg("DROP!", 1.5)
		_shot("impact", 0.0)
		flash = 1.0
		print("[tunnel] DROP #%d at bar %d" % [drops, bar + 1])


# ---------------------------------------------------------------- loop

func tick(delta: float) -> void:
	if loading:
		if load_task >= 0 and WorkerThreadPool.is_task_completed(load_task):
			WorkerThreadPool.wait_for_task_completion(load_task)
			_start_music()
		else:
			beat += delta / EdmSynth.BEAT * 0.5
	else:
		beat = _song_beat()
	if finished:
		return

	_update_tunnel()
	reticle.global_position = gaze.point_at(HIT_Z)
	reticle.look_at(gaze.origin, Vector3.UP, true)
	if not loading:
		_schedule_gates()
		_update_gates(delta)
		_update_head_and_eyes(delta)
		_update_mix(delta)
		_update_orbs(delta)
		if intro and beat > 8.0:
			intro.queue_free()
			intro = null
	flash = maxf(0.0, flash - delta * 2.5)
	msg_t -= delta
	msg.visible = msg_t > 0.0
	_update_hud()

	if not loading and beat >= SET_BARS * 4:
		finished = true
		print("[tunnel] set done: score=%d perfect=%d good=%d miss=%d drops=%d" % [score, perfects, goods, misses, drops])
		ctx.finish_game(score, "%d perfect · %d good · %d missed\n%d drops" % [perfects, goods, misses, drops])
