extends RacerCity
## Level 2 (Koi River): the world as an ink-wash painting. It reuses RacerCity's
## chunking and ground ribbons (with the ink style the "road" is the river, the
## "sidewalk" the bank, the "curb" the shoreline stroke) and replaces what
## stands on it: rocks, pines, reeds and canyon walls instead of buildings, a
## red bridge at the finish. There is no ramp: the level's obstacles (a weir
## right across, a fallen log in the three-lane branch of the fork, rock bars
## in the one-lane branch) are leapt over, and each is marked by two tall
## vermilion pennants so it reads from far away.

const INK := Color(0.12, 0.12, 0.13)
const GREY := Color(0.32, 0.32, 0.34)
const RED := Color(0.8, 0.2, 0.1)


func _plan() -> void:
	_features = [
		[40.0, "banner", "START"],
		[track.fork[0] - 170.0, "fork_sign", "RIVER PARTS:  3 LEFT  ·  1 RIGHT"], [track.fork[0] - 50.0, "fork_sign", "3 LEFT  ·  1 RIGHT"],
		[track.jump_s - 400.0, "weir_sign", "400"], [track.jump_s - 200.0, "weir_sign", "200"], [track.jump_s - 70.0, "weir_sign", "NOW"],
		[track.jump_s, "weir", null],
		[race_len, "bridge", "FINISH"],
	]
	var s := 300.0
	while s < track.total:
		if absf(s - track.jump_s) > 420.0 and absf(s - race_len) > 120.0 and track.split(s) < 0.1 and track.split(s + 180.0) < 0.1:
			_features.append([s, "torii", null])
		s += 520.0


func set_train_phase(_x: float) -> void:
	pass


func set_obstacles(a: Array) -> void:
	super(a)
	for o: Dictionary in a:
		if o.kind != "weir":
			_features.append([o.s, "obstacle", o])


func set_style(p_style: RacerStyle, p_world: Node3D) -> void:
	super(p_style, p_world)
	(style.road() as ShaderMaterial).set_shader_parameter("fork_x", track.fork_x)


# ---------------------------------------------------------------- pieces

static func _ridge_mesh(seed_v: int) -> ArrayMesh:
	var key := "ridge%d" % seed_v
	if RacerGeo._cache.has(key):
		return RacerGeo._cache[key]
	var r := RandomNumberGenerator.new()
	r.seed = 900 + seed_v
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 22
	var tops := PackedFloat32Array()
	var peak := 0.3
	for i in n + 1:
		var t := float(i) / n
		peak = lerpf(peak, r.randf_range(0.25, 1.0), 0.55)
		tops.append(clampf(peak * (0.3 + 0.7 * sin(t * PI)) * (1.0 + r.randf_range(-0.18, 0.18)), 0.03, 1.0))
	for i in n:
		var xa := float(i) / n - 0.5
		var xb := float(i + 1) / n - 0.5
		RacerGeo.quad(st, Vector3(xa, 0, 0), Vector3(xb, 0, 0), Vector3(xb, tops[i + 1], 0), Vector3(xa, tops[i], 0), Vector3.BACK,
			Vector2(xa, 0), Vector2(xb, 0), Vector2(xb, tops[i + 1]), Vector2(xa, tops[i]))
	var m := RacerGeo.commit_mesh(st)
	RacerGeo._cache[key] = m
	return m


func _rock(b: RacerGeo.Batch, pos: Vector3, size: Vector3, dark := true) -> void:
	b.add(RacerGeo.sphere(1.0), Transform3D(Basis(Vector3.UP, pos.x * 1.7 + pos.z).scaled_local(size), pos), style.lit(INK if dark else GREY))


func _pine(b: RacerGeo.Batch, pos: Vector3, s: float) -> void:
	var ink := style.lit(Color(0.16, 0.16, 0.17), 0.0)
	b.box(Vector3(0.28, 4.2, 0.28) * s, pos + Vector3(0.3 * s, 2.1 * s, 0), ink, Basis(Vector3.BACK, -0.14))
	for k in 4:
		b.add(RacerGeo.sphere(1.0), Transform3D(Basis(Vector3.BACK, 0.08).scaled_local(Vector3(2.0 - k * 0.3, 0.34, 1.3) * s),
			pos + Vector3((0.5 - k * 0.1 + (k % 2) * 0.8) * s, (2.3 + k * 0.85) * s, 0)), style.lit(Color(0.2, 0.22, 0.2), 0.0))


func _post(b: RacerGeo.Batch, pos: Vector3, h: float, r := 0.16) -> void:
	b.cyl(r, h, pos + Vector3(0, h * 0.5, 0), style.lit(Color(0.2, 0.17, 0.15), 0.0), "y", 6)


## A cloth banner with words (vermilion with pale text, or pale with dark text).
func _cloth(b: RacerGeo.Batch, pos: Vector3, size: Vector2, text: String, red := true, text_h := 0.0) -> void:
	b.box(Vector3(size.x, size.y, 0.06), pos, style.emit(RED) if red else style.emit(Color(0.92, 0.9, 0.84)))
	if text != "":
		var th := text_h if text_h > 0.0 else minf(size.y * 0.62, size.x * 0.9 / maxf(1.0, text.length() * 0.62))
		b.label(text, pos + Vector3(0, 0, 0.05), th, Color(0.95, 0.92, 0.84) if red else Color(0.1, 0.1, 0.12))


func _furniture(b: RacerGeo.Batch, ci: int, s0: float, s1: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7700 + ci
	var s := s0
	while s < s1:
		var near_weir := absf(s - track.jump_s) < 20.0
		for sx: float in [-1.0, 1.0]:
			b.xf = track.xf(s, sx)
			# Rocks along the shore, reeds in the shallows, pines behind.
			var size := Vector3(rng.randf_range(0.8, 2.0), rng.randf_range(0.5, 1.2), rng.randf_range(0.9, 2.2))
			_rock(b, Vector3(sx * (10.6 + rng.randf() * 1.8), 0.25, rng.randf_range(-2.0, 2.0)), size, rng.randf() < 0.65)
			if rng.randf() < 0.5 and not near_weir:
				for q in 6:
					b.box(Vector3(0.06, rng.randf_range(1.4, 2.8), 0.06), Vector3(sx * (9.0 + rng.randf() * 0.8), 1.0, rng.randf_range(-2.5, 2.5)),
						style.lit(Color(0.2, 0.22, 0.2), 0.0), Basis(Vector3.BACK, rng.randf_range(-0.3, 0.3)))
			if rng.randf() < 0.42:
				_pine(b, Vector3(sx * (14.5 + rng.randf() * 7.0), 0.16, rng.randf_range(-3.0, 3.0)), rng.randf_range(1.3, 2.2))
			if rng.randf() < 0.12:      # a stone lantern
				var lx := sx * 12.6
				b.box(Vector3(0.5, 1.2, 0.5), Vector3(lx, 0.76, 3.0), style.lit(GREY))
				b.box(Vector3(0.9, 0.5, 0.9), Vector3(lx, 1.6, 3.0), style.lit(GREY))
				b.box(Vector3(0.4, 0.3, 0.4), Vector3(lx, 1.6, 3.0), style.emit(Color(0.9, 0.62, 0.25)))
				b.box(Vector3(1.3, 0.2, 1.3), Vector3(lx, 1.95, 3.0), style.lit(INK))
		# The island in the fork: rocks at the water's edge, pines down the middle.
		var m := track.split(s)
		if m > 1.5:
			b.xf = track.xf(s, 0.0, track.fork_x)
			for q: float in [-1.0, 1.0]:
				_rock(b, Vector3(q * maxf(m - 1.3, 0.2), 0.3, rng.randf_range(-2.0, 2.0)), Vector3(rng.randf_range(0.9, 1.7), rng.randf_range(0.6, 1.5), rng.randf_range(1.2, 2.4)), true)
			if m > 5.0 and rng.randf() < 0.75:
				_pine(b, Vector3(rng.randf_range(-0.45, 0.45) * (m - 3.0), 0.16, 0), rng.randf_range(1.5, 2.8))
			elif m <= 5.0:
				_rock(b, Vector3(0, 0.4, 0), Vector3(m * 0.5, rng.randf_range(0.8, 1.8), 2.4), true)
		s += 10.0
	# Canyon walls: flats of ink that dissolve into mist, three depths either side.
	for sx: float in [-1.0, 1.0]:
		for k in 3:
			var zs := s0 + 20.0 + k * 40.0 + (10.0 if sx > 0.0 else 0.0)
			var near := 26.0 + rng.randf_range(0.0, 10.0) + track.split(zs)
			var w := rng.randf_range(60.0, 110.0)
			var h := rng.randf_range(34.0, 78.0)
			b.xf = track.xf(zs, 0.0)
			b.add(_ridge_mesh(ci * 3 + k + (50 if sx > 0.0 else 0)), Transform3D(Basis.IDENTITY.scaled(Vector3(w, h, 1.0)), Vector3(sx * (near + w * 0.5), 0, 0)),
				style.ridge(rng.randf_range(0.42, 0.66)))


func _feature(b: RacerGeo.Batch, root: Node3D, s: float, kind: String, data: Variant) -> void:
	b.xf = track.xf(s, 0.0)
	match kind:
		"banner": _banner(b, data)
		"fork_sign": _fork_sign(b, data)
		"weir_sign": _weir_sign(b, data)
		"weir": _weir(b)
		"obstacle": _obstacle(b, data)
		"bridge": _arch_bridge(b, data)
		"torii": _torii(b, "")


## A gate over the river: two posts and two beams (the frame every sign hangs from).
func _gate_frame(b: RacerGeo.Batch, red: bool) -> void:
	var m := style.emit(RED) if red else style.lit(Color(0.2, 0.17, 0.15), 0.0)
	for sx: float in [-1.0, 1.0]:
		b.box(Vector3(0.6, 9.4, 0.6), Vector3(sx * 10.6, 4.7, 0), m, Basis(Vector3.BACK, -sx * 0.035))
	b.box(Vector3(25.0, 0.6, 0.8), Vector3(0, 9.3, 0), m)
	b.box(Vector3(22.4, 0.4, 0.5), Vector3(0, 7.6, 0), m)
	b.box(Vector3(27.0, 0.3, 1.0), Vector3(0, 9.75, 0), style.lit(INK, 0.0))


func _torii(b: RacerGeo.Batch, _text: String) -> void:
	_gate_frame(b, true)


func _banner(b: RacerGeo.Batch, text: String) -> void:
	_gate_frame(b, false)
	_cloth(b, Vector3(0, 6.5, 0.1), Vector2(8.0, 1.8), text)


func _fork_sign(b: RacerGeo.Batch, text: String) -> void:
	_gate_frame(b, false)
	_cloth(b, Vector3(0, 6.45, 0.1), Vector2(9.5, 1.5), text, false)
	var ink := style.lit(INK, 0.0)
	_arrow(b, Vector3(-6.4, 6.45, 0.1), 1.4, -1.0, ink)
	_arrow(b, Vector3(6.4, 6.45, 0.1), 1.4, 1.0, ink)


## The warning before the weir: a banner on a gate.
func _weir_sign(b: RacerGeo.Batch, dist_text: String) -> void:
	_gate_frame(b, false)
	_cloth(b, Vector3(0, 6.5, 0.1), Vector2(13.0, 1.7), "WEIR  %s   WINK LEFT TO LEAP" % dist_text, false)


## Two tall vermilion pennants, one at each end of an obstacle (local x0..x1).
func _pennants(b: RacerGeo.Batch, x0: float, x1: float, z: float) -> void:
	for x: float in [x0, x1]:
		_post(b, Vector3(x, 0, z), 6.4, 0.1)
		b.box(Vector3(0.9, 2.4, 0.06), Vector3(x + 0.5, 5.0, z), style.emit(RED))


## The weir: rock right across the river, white water tumbling over it. Leap it.
func _weir(b: RacerGeo.Batch) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var foam := style.emit(Color(0.96, 0.96, 0.94))
	var stroke := style.lit(Color(0.45, 0.46, 0.5), 0.0)
	for row in 2:
		var z := 1.6 - row * 2.4
		for k in 24:
			var x := -10.6 + k * 0.92
			_rock(b, Vector3(x, 0.4, z + rng.randf_range(-0.5, 0.5)), Vector3(rng.randf_range(0.8, 1.2), rng.randf_range(0.7, 1.5) * (1.0 if row == 1 else 0.7), rng.randf_range(0.9, 1.4)), rng.randf() < 0.8)
			if row == 1:
				b.box(Vector3(0.6, 0.05, 1.6), Vector3(x, 0.06, -3.0 - rng.randf()), foam)
			else:
				for q in 2:
					b.box(Vector3(0.07, 0.03, rng.randf_range(1.6, 3.4)), Vector3(x + rng.randf_range(-0.4, 0.4), 0.05, 4.6 + q * 1.4), stroke)
	_pennants(b, -10.9, 10.4, 0.5)


## An obstacle in one branch of the fork: a fallen log across the three left
## lanes, or a bar of rocks across the single right lane.
func _obstacle(b: RacerGeo.Batch, o: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5151 + int(o.s)
	var right: bool = 3 in o.lanes
	b.xf = track.xf(float(o.s) + float(o.depth) * 0.5, 1.0 if right else -1.0)
	var foam := style.emit(Color(0.96, 0.96, 0.94))
	if o.kind == "log":
		var bark := style.lit(Color(0.2, 0.17, 0.15), 0.0)
		b.cyl(0.62, 13.6, Vector3(-3.3, 0.45, 0), bark, "x", 8)
		for k in 4:      # broken branches
			b.box(Vector3(0.16, 1.5 + k * 0.3, 0.16), Vector3(-8.0 + k * 3.3, 1.2, 0.1), bark, Basis(Vector3.BACK, 0.5 - k * 0.3) * Basis(Vector3.RIGHT, 0.3))
		for k in 12:
			b.box(Vector3(0.7, 0.05, 0.5), Vector3(-9.4 + k * 1.1 + rng.randf_range(-0.2, 0.2), 0.06, -1.0 - rng.randf() * 0.5), foam)
		_rock(b, Vector3(-9.9, 0.4, 0), Vector3(1.0, 1.3, 1.2), true)
		_rock(b, Vector3(3.3, 0.4, 0), Vector3(0.8, 1.0, 1.1), true)
		_pennants(b, -10.3, 3.3, 0.3)
	else:
		for k in 8:
			var x := 3.3 + k * 0.92
			_rock(b, Vector3(x, 0.4, rng.randf_range(-0.5, 0.5)), Vector3(rng.randf_range(0.8, 1.1), rng.randf_range(0.8, 1.5), rng.randf_range(0.9, 1.4)), rng.randf() < 0.8)
			b.box(Vector3(0.6, 0.05, 1.3), Vector3(x, 0.06, -1.6 - rng.randf() * 0.6), foam)
		_pennants(b, 3.0, 10.2, 0.3)


## The finish: a red arched bridge with a banner.
func _arch_bridge(b: RacerGeo.Batch, text: String) -> void:
	var red := style.emit(RED)
	var dark := style.lit(INK, 0.0)
	var n := 16
	for k in n:
		var a0 := PI * k / n
		var a1 := PI * (k + 1) / n
		var p0 := Vector3(-cos(a0) * 13.0, 1.0 + sin(a0) * 4.6, 0)
		var p1 := Vector3(-cos(a1) * 13.0, 1.0 + sin(a1) * 4.6, 0)
		var mid := (p0 + p1) * 0.5
		var ang := atan2(p1.y - p0.y, p1.x - p0.x)
		b.box(Vector3(p0.distance_to(p1) + 0.05, 0.5, 4.4), mid, red, Basis(Vector3.BACK, ang))
		for q: float in [-1.0, 1.0]:
			b.box(Vector3(p0.distance_to(p1) + 0.05, 0.16, 0.16), mid + Vector3(0, 1.3, q * 2.1), red, Basis(Vector3.BACK, ang))
			b.box(Vector3(0.16, 1.3, 0.16), mid + Vector3(0, 0.65, q * 2.1), red)
	for sx: float in [-1.0, 1.0]:
		b.box(Vector3(1.2, 2.6, 5.0), Vector3(sx * 13.2, 1.0, 0), dark)
		b.box(Vector3(0.5, 3.2, 0.5), Vector3(sx * 12.6, 2.6, 2.1), red)
		b.box(Vector3(0.9, 0.3, 0.9), Vector3(sx * 12.6, 4.3, 2.1), dark)
	_cloth(b, Vector3(0, 4.3, 2.4), Vector2(8.5, 1.9), text, false)
	# A chequered ripple line on the water.
	for i in 15:
		for r in 2:
			if (i + r) % 2 == 0:
				b.box(Vector3(1.0, 0.03, 1.0), Vector3(-7.0 + i * 1.0, 0.04, 4.5 + r * 1.0), style.lit(Color(0.3, 0.31, 0.35), 0.0))


# ---------------------------------------------------------------- far mountains

## Layered mountains in mist and the red sun; the game parents this to a node that only turns with the river.
func build_skyline(parent: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 78
	var b := RacerGeo.Batch.new(style)
	for layer in 3:
		var count := 14 + layer * 4
		for i in count:
			var a := TAU * i / count + rng.randf_range(-0.08, 0.08)
			var r := 900.0 - layer * 190.0 + rng.randf_range(-40.0, 40.0)
			var w := rng.randf_range(300.0, 520.0) - layer * 60.0
			var h := rng.randf_range(150.0, 300.0) - layer * 45.0
			b.xf = Transform3D(Basis(Vector3.UP, -a), Vector3(sin(a) * r, -4.0, -cos(a) * r))
			b.add(_ridge_mesh(200 + layer * 30 + i), Transform3D(Basis.IDENTITY.scaled(Vector3(w, h, 1.0)), Vector3.ZERO), style.ridge(0.16 + layer * 0.11))
	var sun_dir := Vector3(-0.28, 0.2, -1.0).normalized()
	b.xf = Transform3D(Basis.looking_at(-sun_dir, Vector3.UP), sun_dir * 1100.0)
	b.cyl(46.0, 1.0, Vector3.ZERO, style.emit(Color(0.84, 0.25, 0.14)), "z", 28)
	b.build(parent)
