class_name RacerCity
extends RefCounted
## Builds the city along a RacerTrack in chunks of CH metres. Everything is
## placed in track coordinates and parented to one `world` node; the game
## scrolls and turns that node so the player's car stays put.
##
## Chunks are built lazily ahead of the player (one per call to update()) and
## freed behind, each as a handful of merged meshes (see RacerGeo.Batch), so
## the node and draw-call counts stay small. Chunk contents come from seeded
## RNGs: rebuilding after a style switch gives the same city.

const CH := 120.0
const AHEAD := 560.0
const BEHIND := 90.0
const NEON := [Color(1.0, 0.15, 0.6), Color(0.1, 0.9, 1.0), Color(1.0, 0.85, 0.1), Color(0.3, 1.0, 0.4), Color(1.0, 0.45, 0.1), Color(0.65, 0.3, 1.0), Color(1.0, 0.15, 0.15)]
const SHOPS := ["MOW MEOW", "MOWMEOW.NET", "COMFY CRAWLER", "WORLD 95", "BOPDOT STUDIO", "R.I.P. MIXER", "SORRYABOUTYOURCATS", "MIXER ARCADE", "WORLD 95 BAR", "CRAWLER CAFE", "MOW & CO", "BOPDOT RECORDS", "CATNIP CLUB", "ASCII DINER", "MIXER LOUNGE", "COMFY BOOKS"]
const BLADES := ["MOWMEOW", "MIXER", "WORLD95", "BOPDOT", "COMFY", "CATS", "ASCII", "CRAWL", "BEATS", "OPEN"]
const BILLBOARDS := [["MOWMEOW.NET", "mow the meadow"], ["R.I.P. MIXER", "streamed till 2020"], ["COMFY CRAWLER", "cozy dungeon delve"], ["WORLD 95", "pure ascii mmorpg"], ["BOPDOT", "feel every beat"], ["SORRYABOUTYOURCATS", "vr eye toys"]]
const FLUSH := 70                # parts copied into a chunk's mesh per frame while racing
const CROSS_HW := 7.0            # half the gap a cross street leaves between the buildings
const CROSS_LEN := 62.0          # how far a side street runs before a block closes the view
const TRAIN_CARS := 14
const TRAIN_PITCH := 16.0

var track: RacerTrack
var style: RacerStyle
var world: Node3D
var race_len := 4000.0
var chunks := {}                 # chunk index -> Node3D
var train_cars: Array[Node3D] = []
var flashers: Array = []         # [node A, node B] pairs that blink alternately
var _bld := [[], []]             # per side: {s, d, w, h, i}
var _median: Array = []
var _features: Array = []        # [s, kind, data]
var _job: Array = []             # the chunk being built: its remaining steps (Callables)
var _job_root: Node3D
var obstacles: Array = []        # things to leap over (level 2)
var cutting_baby := false        # ... and it is baby catnip (worth double)
var mowed_fresh := 0.0           # metres of first-growth catnip mowed
var mowed_baby := 0.0            # metres of regrown (baby) catnip mowed; counts double in `mowed`
var cutting := false             # the player's mower is in fresh catnip right now (level 3)
var mowed := 0.0                 # metres of fresh catnip the player has mowed (level 3)
var pickups: Array = []          # {s0, s1, lane, taken}: stretches that give a speed kick when driven over (level 3)


func _init(p_track: RacerTrack, p_race_len: float) -> void:
	track = p_track
	race_len = p_race_len
	_plan()


## Decide where everything goes (seeded, so it is the same every time).
## RacerRiver replaces this and the chunk contents.
func _plan() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var T := RacerTrack
	for side in 2:
		var s := -60.0
		var i := side * 5
		while s < track.total - 30.0:
			var d := rng.randf_range(12.0, 22.0)
			var h := rng.randf_range(11.0, 40.0)
			if rng.randf() < 0.2:
				h = rng.randf_range(45.0, 70.0)
			var gap := 0.0 if rng.randf() < 0.6 else rng.randf_range(2.0, 5.0)
			if absf(s + d * 0.5 - track.jump_s) > d * 0.5 + 10.0 and not in_cross(s + d * 0.5, d * 0.5 + CROSS_HW):
				_bld[side].append({"s": s + d * 0.5, "d": d, "w": rng.randf_range(12.0, 20.0), "h": h, "i": i})
			i += 1
			s += d + gap
	var ms: float = track.fork[1] + 16.0
	var mi := 3
	while ms < track.fork[2] - 16.0:
		var d := rng.randf_range(14.0, 22.0)
		_median.append({"s": ms + d * 0.5, "d": d, "w": 14.0, "h": rng.randf_range(14.0, 46.0), "i": mi})
		mi += 1
		ms += d + rng.randf_range(4.0, 9.0)

	_features = [
		[40.0, "start", null],
		[440.0, "gantry", [["MOWMEOW.NET", "keep left"], ["WORLD 95", "2 km"], ["COMFY CRAWLER", "exit 7"]]],
		[1800.0, "gantry", [["BOPDOT", "next exit"], ["MIXER MEMORIAL", "1 km"], ["WORLD 95", "exit 12"]]],
		[race_len - 500.0, "gantry", [["SORRYABOUTYOURCATS", "keep left"], ["FINISH", "500 m"], ["MOWMEOW.NET", "exit 15"]]],
		[track.fork[0] - 170.0, "fork_sign", "ROAD SPLITS  150 m"], [track.fork[0] - 50.0, "fork_sign", "ROAD SPLITS"],
		[track.fork[0] + 26.0, "fork_nose", null],
		[track.jump_s - 400.0, "train_sign", "400 m"], [track.jump_s - 200.0, "train_sign", "200 m"], [track.jump_s - 70.0, "train_sign", "NOW"],
		[track.jump_s, "crossing", null],
		[620.0, "bridge", null], [race_len - 280.0, "bridge", null],
		[race_len, "finish", null],
	]
	if track.cross.is_empty():      # (no side streets: just the four traffic lights)
		for ls: float in [190.0, 760.0, 1960.0, 2880.0]:
			_features.append([ls, "light", null])
	for ci in track.cross.size():
		_features.append([track.cross[ci], "cross", ci])
	var st := 70.0
	var k := 0
	while st < track.total:
		if absf(st - track.jump_s) > 60.0 and not in_cross(st, 10.0):
			_features.append([st, "steam", [0.0, -3.6, 3.6, 12.6, -12.6][k % 5]])
		k += 1
		st += 170.0 + (k % 3) * 45.0


func set_style(p_style: RacerStyle, p_world: Node3D) -> void:
	clear()
	style = p_style
	world = p_world


func clear() -> void:
	for i in chunks:
		var n: Node3D = chunks[i]
		if is_instance_valid(n):
			n.queue_free()
	chunks.clear()
	_job.clear()
	train_cars.clear()
	flashers.clear()


## The level's obstacles ({s, depth, lanes, kind}; level 2). Called once, right after _init.
func set_obstacles(a: Array) -> void:
	obstacles = a


## Called every frame with the game (level 3 keeps its mowing up to date here).
func tick(_delta: float, _game: Node) -> void:
	pass


## True if s is within `margin` metres of the middle of a cross street.
func in_cross(s: float, margin: float) -> bool:
	for c: float in track.cross:
		if absf(s - c) < margin:
			return true
	return false


## Keep chunks around `dist` alive. Builds at most `max_new` chunks per call.
func update(dist: float, max_new := 1) -> void:
	var first := int(floor((dist - BEHIND) / CH))
	var last := int(floor(minf(dist + AHEAD, track.total - 1.0) / CH))
	for i in chunks.keys():
		if i < first or i > last:
			var n: Node3D = chunks[i]
			if n == _job_root:
				_job.clear()
			n.queue_free()
			chunks.erase(i)
	if max_new > 1:      # (start, style switch) build everything that is missing right now
		_run_job(999)
		for i in range(first, last + 1):
			if not chunks.has(i):
				_start_chunk(i)
				_run_job(999)
		return
	# While racing: a chunk is built in small steps, one step a frame, far ahead in the fog. A whole chunk in
	# one frame took 15-35 ms (several dropped frames in the headset every 120 m).
	if _job.is_empty():
		for i in range(first, last + 1):
			if not chunks.has(i):
				_start_chunk(i)
				break
	_run_job(1)


func _start_chunk(i: int) -> void:
	var root := Node3D.new()
	root.name = "chunk%d" % i
	world.add_child(root)
	chunks[i] = root
	_job_root = root
	_job = _chunk_steps(i, root)


func _flush_step(b: RacerGeo.Batch) -> void:
	if b.flush(FLUSH) > 0:
		_job.push_front(_flush_step.bind(b))


func _build_step(b: RacerGeo.Batch, root: Node3D, st: Dictionary) -> void:
	if st.is_empty():
		st.merge(b.begin_build(root))
	if b.build_step(st, 10, 6):
		_job.push_front(_build_step.bind(b, root, st))


func _run_job(steps: int) -> void:
	while steps > 0 and not _job.is_empty():
		var c0 := Time.get_ticks_usec()
		(_job.pop_front() as Callable).call()
		RacerGeo.prof.append("chunk step -%d %.1f ms" % [_job.size(), (Time.get_ticks_usec() - c0) / 1000.0])
		steps -= 1


# ---------------------------------------------------------------- chunk

## The steps that build chunk i under `root`, in the order the one-go builder used (so the result is the same).
func _chunk_steps(i: int, root: Node3D) -> Array:
	var s0 := i * CH
	var s1 := s0 + CH
	var b := RacerGeo.Batch.new(style)
	var steps: Array = _ground_steps(root, s0, s1)
	for side in 2:
		# Buildings: a few per step.
		var mine: Array = []
		for bd in _bld[side]:
			if bd.s >= s0 and bd.s < s1:
				mine.append(bd)
		for k in range(0, mine.size(), 3):
			var part: Array = mine.slice(k, k + 3)
			steps.append(func() -> void:
				for bd in part:
					_building(b, -1.0 if side == 0 else 1.0, bd))
	steps.append(func() -> void:
		for bd in _median:
			if bd.s >= s0 and bd.s < s1:
				_median_building(b, bd))
	steps.append(func() -> void: _furniture(b, i, s0, s1))
	steps.append(func() -> void:
		for f in _features:
			var fs: float = f[0]
			if fs >= s0 and fs < s1:
				_feature(b, root, fs, f[1], f[2]))
	# Copy the parts into the merged mesh, FLUSH at a time (this step repeats itself until all are in).
	steps.append(_flush_step.bind(b))
	steps.append(_build_step.bind(b, root, {}))
	return steps


# ---------------------------------------------------------------- ground ribbons

static func _lamp_light(s: float, x: float) -> float:
	var ds := fposmod(s - 20.0 + 20.0, 40.0) - 20.0
	var dx := absf(x) - 8.2
	var d := sqrt(ds * ds + dx * dx + 74.0)
	var att := maxf(0.0, 1.0 - d / 24.0)
	return att * att * 8.6 / d


## rows[r][c] = [lateral, y, uv.x]; one row per s in `ss`.
func _strip(st: SurfaceTool, ss: PackedFloat32Array, rows: Array, bake_lamps := false) -> void:
	var pts: Array = []
	for r in ss.size():
		var row: Array = rows[r]
		var out: Array = []
		for c in row:
			var lat: float = c[0]
			var y: float = c[1]
			var u: float = c[2]
			out.append([track.point(ss[r], lat, y), Vector2(u, ss[r]), Vector2(track.split(ss[r]), _lamp_light(ss[r], u) if bake_lamps else 0.0)])
		pts.append(out)
	for r in ss.size() - 1:
		var ra: Array = pts[r]
		var rb: Array = pts[r + 1]
		for c in ra.size() - 1:
			var qa: Array = ra[c]
			var qb: Array = ra[c + 1]
			var qc: Array = rb[c + 1]
			var qd: Array = rb[c]
			var pa: Vector3 = qa[0]
			var pb: Vector3 = qb[0]
			var pc: Vector3 = qc[0]
			var order := [qa, qb, qc, qa, qc, qd]
			if (pc - pa).cross(pb - pa).y < 0.0:      # keep the top face clockwise (front)
				order = [qa, qc, qb, qa, qd, qc]
			for v in order:
				st.set_normal(Vector3.UP)
				st.set_uv(v[1])
				st.set_uv2(v[2])
				st.add_vertex(v[0])


func _ground_steps(root: Node3D, s0: float, s1: float) -> Array:
	var gd := _ground_prep(s0, s1)
	return [
		func() -> void: _ground_side(gd, -1.0),
		func() -> void:
			_ground_side(gd, 1.0)
			_ground_commit(root, gd),
	]


func _ground_prep(s0: float, s1: float) -> Dictionary:
	var ss := PackedFloat32Array()
	var s := s0
	while s <= s1 + 0.01:
		ss.append(s)
		s += 4.0
	return {"ss": ss, "tools": {}, "ps1": style.id == "ps1", "has_median": false}


func _ground_side(gd: Dictionary, side: float) -> void:
	var ss: PackedFloat32Array = gd.ss
	var tools: Dictionary = gd.tools
	var ps1: bool = gd.ps1
	var mk := func(mat: Material) -> SurfaceTool:
		if not tools.has(mat):
			var t := SurfaceTool.new()
			t.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[mat] = t
		return tools[mat]
	var road: Array = []
	var walk: Array = []
	var curb: Array = []
	var ground: Array = []
	for sv in ss:
		var m := track.split(sv)
		var k := minf(m, 0.6)      # each branch keeps a 0.6 m shoulder past the centre line
		gd.has_median = gd.has_median or m > 0.9
		var fx := track.fork_x      # the fork opens along this line (0 = the middle)
		var row: Array = [[fx - side * k + side * m, 0.0, fx - side * k]]
		for q: float in [0.25, 0.5, 0.75, 1.0]:
			var x := fx + (side * 10.0 - fx) * q
			row.append([x + side * m, 0.0, x])
		road.append(row)
		walk.append([[side * (10.0 + m), 0.16, 0.0], [side * (12.3 + m), 0.16, 2.3], [side * (14.6 + m), 0.16, 4.6]])
		curb.append([[side * (9.82 + m), 0.165, 0.0], [side * (10.05 + m), 0.165, 0.25]])
		ground.append([[side * (10.0 + m), 0.0, 0.0], [side * (260.0 + m), 0.0, 250.0]])
	_strip(mk.call(style.road()), ss, road, ps1)
	_strip(mk.call(style.walk()), ss, walk, ps1)
	_strip(mk.call(style.curb()), ss, curb)
	_strip(mk.call(style.ground()), ss, ground)


func _ground_commit(root: Node3D, gd: Dictionary) -> void:
	var ss: PackedFloat32Array = gd.ss
	var tools: Dictionary = gd.tools
	if gd.has_median:
		var walk_mat := style.walk()
		if not tools.has(walk_mat):
			var t := SurfaceTool.new()
			t.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[walk_mat] = t
		var isl: Array = []
		for sv in ss:
			var m := track.split(sv)
			var w := maxf(0.0, m - 0.6) if m > 0.9 else 0.0
			var fx := track.fork_x
			isl.append([[fx - w, 0.16, fx - w], [fx, 0.16, fx], [fx + w, 0.16, fx + w]])
		_strip(tools[walk_mat], ss, isl, false)
	var mesh := ArrayMesh.new()
	for mat in tools:
		var t: SurfaceTool = tools[mat]
		t.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	root.add_child(mi)


func _ground(root: Node3D, s0: float, s1: float) -> void:
	var gd := _ground_prep(s0, s1)
	_ground_side(gd, -1.0)
	_ground_side(gd, 1.0)
	_ground_commit(root, gd)


# ---------------------------------------------------------------- buildings

func _building(b: RacerGeo.Batch, sx: float, bd: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7000 + int(bd.i) * 31 + int(sx)
	var w: float = bd.w
	var d: float = bd.d
	var h: float = bd.h
	var bi: int = bd.i
	b.xf = track.xf(bd.s, sx)
	var fx := sx * 14.6
	b.box(Vector3(w, h, d), Vector3(sx * (14.6 + w * 0.5), h * 0.5, 0), style.building(bi))
	if rng.randf() < 0.5 and h < 45.0:      # roof clutter
		var grey := style.lit(Color(0.2, 0.2, 0.26))
		b.box(Vector3(2.4, 1.6, 2.4), Vector3(sx * (14.6 + w * 0.5), h + 0.8, 2.0), grey)
		b.box(Vector3(0.12, 3.5, 0.12), Vector3(sx * (14.6 + w * 0.3), h + 1.75, -2.0), grey)
		b.box(Vector3(0.2, 0.2, 0.2), Vector3(sx * (14.6 + w * 0.3), h + 3.6, -2.0), style.emit(Color(1.0, 0.1, 0.1), 1.5))
	_storefront(b, rng, sx, fx, d, bi)
	if rng.randf() < 0.6:
		_blade_sign(b, rng, sx, fx, rng.randf_range(-2.0, 2.0), minf(h - 2.0, rng.randf_range(7.0, 11.0)), bi)
	if rng.randf() < 0.4 and h < 34.0:
		_billboard(b, rng, sx, Vector3(sx * (14.6 + 4.5), h, 0), bi)
	# Second row: taller blocks behind.
	var h2 := rng.randf_range(40.0, 110.0)
	var w2 := rng.randf_range(16.0, 28.0)
	b.box(Vector3(w2, h2, d + 2.0), Vector3(sx * (14.6 + w + 6.0 + w2 * 0.5), h2 * 0.5, 0), style.building(bi + 3, true))


func _median_building(b: RacerGeo.Batch, bd: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9000 + int(bd.i)
	var w: float = bd.w
	var d: float = bd.d
	var h: float = bd.h
	b.xf = track.xf(bd.s, 0.0)
	b.box(Vector3(w, h, d), Vector3(0, h * 0.5, 0), style.building(bd.i))
	for sx: float in [-1.0, 1.0]:
		# Shop windows facing each branch.
		var warm: Color = [Color(1.0, 0.85, 0.55), Color(0.6, 0.9, 1.0), Color(1.0, 0.7, 0.85)][rng.randi() % 3]
		b.box(Vector3(0.1, 2.3, d - 3.0), Vector3(sx * (w * 0.5 + 0.06), 1.8, 0), style.emit(warm, 0.8))
		b.halo(Vector3(sx * (w * 0.5 + 1.0), 1.8, 0), warm, 8.0, 0.22)
		var c: Color = NEON[rng.randi() % NEON.size()]
		b.box(Vector3(0.14, 0.1, d - 2.0), Vector3(sx * (w * 0.5 + 0.08), 3.4, 0), style.emit(c, 1.3))
	if rng.randf() < 0.7:
		_billboard(b, rng, 0.0, Vector3(0, h, 0), bd.i)


func _storefront(b: RacerGeo.Batch, rng: RandomNumberGenerator, sx: float, fx: float, d: float, bi: int) -> void:
	var c: Color = NEON[rng.randi() % NEON.size()]
	var shop: String = SHOPS[(bi * 7 + int(sx + 1)) % SHOPS.size()]
	var warm: Color = [Color(1.0, 0.85, 0.55), Color(0.6, 0.9, 1.0), Color(1.0, 0.7, 0.85)][rng.randi() % 3]
	var frame := style.lit(Color(0.06, 0.06, 0.1))
	b.box(Vector3(0.3, 4.4, d - 0.4), Vector3(fx - sx * 0.1, 2.2, 0), style.lit(Color(0.09, 0.09, 0.14)))
	b.box(Vector3(0.1, 2.3, d - 3.0), Vector3(fx - sx * 0.28, 1.8, 0), style.emit(warm, 0.8))
	var n := maxi(1, int((d - 3.0) / 2.4))
	for i in n + 1:
		b.box(Vector3(0.14, 2.3, 0.14), Vector3(fx - sx * 0.3, 1.8, -(d - 3.0) * 0.5 + i * (d - 3.0) / n), frame)
	b.box(Vector3(0.14, 2.1, 1.1), Vector3(fx - sx * 0.32, 1.2, (d - 3.0) * 0.25), style.lit(Color(0.12, 0.1, 0.12)))   # door
	b.box(Vector3(1.6, 0.1, d - 2.0), Vector3(fx - sx * 0.95, 3.25, 0), style.lit(c.darkened(0.25)), Basis(Vector3.BACK, sx * 0.3))   # awning
	var sw := minf(d - 3.0, 9.0)
	b.box(Vector3(0.22, 1.1, sw), Vector3(fx - sx * 0.28, 4.75, 0), style.lit(Color(0.05, 0.05, 0.09)))
	for yy: float in [4.2, 5.3]:
		b.box(Vector3(0.08, 0.07, sw), Vector3(fx - sx * 0.42, yy, 0), style.emit(c, 1.3))
	b.label(shop, Vector3(fx - sx * 0.41, 4.75, 0), _fit_label_h(shop, sw * 0.88, 0.62), c, -sx * PI / 2.0)
	b.halo(Vector3(fx - sx * 1.2, 4.75, 0), c, 9.0, 0.28)
	b.halo(Vector3(fx - sx * 1.0, 1.8, 0), warm, 8.0, 0.22)


## Fit single-line bold label height cleanly inside `max_w` (accounts for wide letters like M/W).
static func _fit_label_h(text: String, max_w: float, max_h: float) -> float:
	var units := 0.0
	for i in text.length():
		var ch := text[i]
		if ch in "MWmw":
			units += 0.96
		elif ch in "Iil1.,!|' ":
			units += 0.36
		else:
			units += 0.72
	return minf(max_h, max_w / maxf(units, 1.0))


func _blade_sign(b: RacerGeo.Batch, rng: RandomNumberGenerator, sx: float, fx: float, z: float, y: float, bi: int) -> void:
	var c: Color = NEON[rng.randi() % NEON.size()]
	var text: String = BLADES[(bi * 3 + int(sx + 1)) % BLADES.size()]
	var hgt := 0.95 * text.length() + 0.6
	var x := fx - sx * 1.25
	var arm := style.lit(Color(0.1, 0.1, 0.14))
	b.box(Vector3(0.5, 0.12, 0.12), Vector3(fx - sx * 0.3, y + hgt * 0.35, z), arm)
	b.box(Vector3(0.5, 0.12, 0.12), Vector3(fx - sx * 0.3, y - hgt * 0.35, z), arm)
	b.box(Vector3(1.5, hgt, 0.3), Vector3(x, y, z), style.emit(c, 1.2))
	b.box(Vector3(1.24, hgt - 0.26, 0.34), Vector3(x, y, z), style.emit(Color(0.07, 0.04, 0.14)))
	var stacked := ""
	for i in text.length():
		stacked += text[i] + ("\n" if i < text.length() - 1 else "")
	b.label(stacked, Vector3(x, y, z + 0.18), 0.86, c.lightened(0.35), 0.0, false, -0.23)
	b.halo(Vector3(x, y, z + 0.4), c, hgt * 1.7, 0.5)


func _billboard(b: RacerGeo.Batch, rng: RandomNumberGenerator, sx: float, base: Vector3, bi: int) -> void:
	var c: Color = NEON[rng.randi() % NEON.size()]
	var t: Array = BILLBOARDS[bi % BILLBOARDS.size()]
	var keep := b.xf
	b.xf = keep * Transform3D(Basis(Vector3.UP, -sx * deg_to_rad(38.0)), base)
	var frame := style.lit(Color(0.12, 0.12, 0.16))
	for lx: float in [-3.0, 3.0]:
		b.box(Vector3(0.25, 2.2, 0.25), Vector3(lx, 1.1, -0.2), frame)
	b.box(Vector3(10.4, 5.0, 0.3), Vector3(0, 4.6, -0.1), frame)
	b.box(Vector3(10.0, 4.6, 0.1), Vector3(0, 4.6, 0.1), style.emit(c.darkened(0.15), 0.8))
	b.box(Vector3(10.0, 1.3, 0.12), Vector3(0, 2.95, 0.11), style.emit(Color(0.06, 0.04, 0.12)))
	var t0: String = t[0]
	var t1: String = t[1]
	b.label(t0, Vector3(0, 5.3, 0.18), _fit_label_h(t0, 8.8, 1.5), Color(1, 1, 1), 0.0, true)
	b.label(t1, Vector3(0, 2.95, 0.19), _fit_label_h(t1, 8.8, 0.7), c.lightened(0.4))
	b.halo(Vector3(0, 4.6, 0.6), c, 16.0, 0.4)
	b.xf = keep


# ---------------------------------------------------------------- street furniture

func _person(b: RacerGeo.Batch, pos: Vector3, c: Color) -> void:
	b.box(Vector3(0.36, 0.82, 0.22), pos + Vector3(0, 0.41, 0), style.lit(Color(0.1, 0.1, 0.16)))
	b.box(Vector3(0.46, 0.66, 0.26), pos + Vector3(0, 1.15, 0), style.lit(c))
	b.sphere(0.14, pos + Vector3(0, 1.64, 0), style.lit(Color(0.85, 0.65, 0.5)))


func _lamp(b: RacerGeo.Batch, sx: float, banner: int) -> void:
	var pole := style.lit(Color(0.16, 0.16, 0.2))
	var x := sx * 10.5
	b.box(Vector3(0.22, 8.6, 0.22), Vector3(x, 4.46, 0), pole)
	b.box(Vector3(0.4, 0.5, 0.4), Vector3(x, 0.41, 0), pole)
	b.box(Vector3(2.5, 0.14, 0.14), Vector3(x - sx * 1.2, 8.71, 0), pole)
	b.box(Vector3(0.9, 0.16, 0.42), Vector3(x - sx * 2.2, 8.58, 0), style.emit(Color(1.0, 0.72, 0.32), 2.2))
	b.halo(Vector3(x - sx * 2.2, 8.46, 0), Color(1.0, 0.6, 0.25), 7.0, 0.8)
	if banner >= 0:
		b.box(Vector3(0.9, 1.8, 0.05), Vector3(x + sx * 0.6, 6.56, 0), style.emit(NEON[banner % NEON.size()], 0.5))


func _tree(b: RacerGeo.Batch, x: float, lights: bool) -> void:
	b.box(Vector3(1.5, 0.5, 1.5), Vector3(x, 0.41, 0), style.lit(Color(0.3, 0.3, 0.36)))
	b.box(Vector3(0.24, 2.6, 0.24), Vector3(x, 1.9, 0), style.lit(Color(0.28, 0.18, 0.12)))
	var leaf := style.lit(Color(0.12, 0.5, 0.32) if style.id != "rain" else Color(0.05, 0.16, 0.1))
	b.sphere(1.5, Vector3(x, 4.0, 0), leaf, 0.85)
	b.sphere(1.05, Vector3(x + 0.5, 5.0, 0.3), leaf, 0.85)
	b.sphere(0.95, Vector3(x - 0.7, 4.7, -0.4), leaf, 0.85)
	if lights:
		for k in 6:
			b.box(Vector3(0.1, 0.1, 0.1), Vector3(x + cos(k * 1.1) * 1.4, 3.5 + k * 0.28, sin(k * 1.1) * 1.4), style.emit(Color(1.0, 0.9, 0.5), 2.0))


func _furniture(b: RacerGeo.Batch, ci: int, s0: float, s1: float) -> void:
	var T := RacerTrack
	var rng := RandomNumberGenerator.new()
	rng.seed = 500 + ci
	var s := ceilf(s0 / 20.0) * 20.0
	while s < s1:
		var n := int(round(s / 20.0))
		var near_train := absf(s - track.jump_s) < 16.0
		for sx: float in [-1.0, 1.0]:
			if near_train or in_cross(s, CROSS_HW + 1.0):
				continue
			b.xf = track.xf(s, sx)
			if n % 2 != 0:
				_lamp(b, sx, (n / 2 + int(sx)) if n % 4 == 1 else -1)
			else:
				_tree(b, sx * 12.3, n % 6 == 0)
		# Fork median: trees and low lights down the middle.
		var m := track.split(s)
		if m > 2.5 and (m < track.fork_m - 0.1 or n % 2 == 0):
			b.xf = track.xf(s, 0.0)
			var has_bld := false
			for bd in _median:
				if absf(bd.s - s) < bd.d * 0.5 + 2.0:
					has_bld = true
			if m > 6.0:
				# Glowing kerb posts along both edges of the island.
				for q: float in [-1.0, 1.0]:
					b.box(Vector3(0.22, 0.7, 0.22), Vector3(q * (m - 1.2), 0.51, 0), style.emit(Color(1.0, 0.45, 0.1), 1.3))
					b.box(Vector3(1.2, 0.4, 5.0), Vector3(q * (m - 2.4), 0.36, 6.0), style.lit(Color(0.3, 0.3, 0.36)))
					b.box(Vector3(0.9, 0.5, 4.6), Vector3(q * (m - 2.4), 0.7, 6.0), style.lit(Color(0.1, 0.42, 0.28) if style.id != "rain" else Color(0.05, 0.16, 0.1)))
			if not has_bld:
				if n % 2 == 0:
					_tree(b, 0.0, true)
				else:
					b.box(Vector3(0.3, 1.0, 0.3), Vector3(0, 0.66, 0), style.lit(Color(0.16, 0.16, 0.2)))
					b.box(Vector3(0.4, 0.4, 0.4), Vector3(0, 1.3, 0), style.emit(Color(0.3, 0.95, 1.0), 1.4))
					b.halo(Vector3(0, 1.3, 0), Color(0.3, 0.95, 1.0), 4.0, 0.5)
		s += 20.0
	for sx: float in [-1.0, 1.0]:
		# Parked cars.
		var pz := s0 + rng.randf_range(2.0, 6.0)
		while pz < s1 - 3.0:
			var skip := absf(pz - track.jump_s) < 40.0 or in_cross(pz, CROSS_HW + 4.0)
			for f in _features:
				if f[1] == "light" and absf(pz - float(f[0])) < 9.0:
					skip = true
			if rng.randf() < 0.36 and not skip:
				var kinds := ["sedan", "hatch", "van", "sedan", "hatch"]
				var kind: String = kinds[rng.randi() % kinds.size()]
				b.xf = track.xf(pz, sx)
				b.add_parts(RacerCars.vehicle_parts(style, kind, RacerCars.COLORS[rng.randi() % RacerCars.COLORS.size()]),
					Transform3D(Basis.IDENTITY, Vector3(sx * 8.75, 0, 0)))
			pz += rng.randf_range(6.2, 7.5)
		# Hydrants, bins, pedestrians.
		for i in 6:
			var z := s0 + (i + rng.randf()) * CH / 6.0
			if absf(z - track.jump_s) < 14.0 or in_cross(z - 1.5, CROSS_HW + 3.0):
				continue
			b.xf = track.xf(z, sx)
			var kind := rng.randi() % 3
			if kind == 0:
				b.box(Vector3(0.3, 0.7, 0.3), Vector3(sx * 10.9, 0.51, 0), style.lit(Color(0.85, 0.15, 0.12)))
				b.box(Vector3(0.5, 0.14, 0.14), Vector3(sx * 10.9, 0.62, 0), style.lit(Color(0.85, 0.15, 0.12)))
			elif kind == 1:
				b.box(Vector3(0.6, 1.0, 0.6), Vector3(sx * 13.7, 0.66, 0), style.lit(Color(0.15, 0.35, 0.3)))
			_person(b, Vector3(sx * rng.randf_range(11.4, 13.6), 0.16, -3.0), NEON[rng.randi() % NEON.size()].darkened(0.3))
			if rng.randf() < 0.5:
				_person(b, Vector3(sx * rng.randf_range(11.4, 13.6), 0.16, -3.6), RacerCars.COLORS[rng.randi() % RacerCars.COLORS.size()])
	# One bus shelter with a lit ad per chunk, alternating sides.
	var shs := s0 + 47.0
	if absf(shs - track.jump_s) > 40.0 and not in_cross(shs, CROSS_HW + 4.0):
		var sx := 1.0 if ci % 2 == 0 else -1.0
		b.xf = track.xf(shs, sx) * Transform3D(Basis.IDENTITY, Vector3(sx * 12.2, 0.16, 0))
		var pole := style.lit(Color(0.16, 0.16, 0.2))
		b.box(Vector3(1.8, 0.1, 4.2), Vector3(0, 2.6, 0), pole)
		b.box(Vector3(0.1, 2.6, 0.1), Vector3(sx * 0.8, 1.3, 2.0), pole)
		b.box(Vector3(0.1, 2.6, 0.1), Vector3(sx * 0.8, 1.3, -2.0), pole)
		b.box(Vector3(1.5, 2.0, 0.12), Vector3(0.0, 1.4, 2.05), style.emit(Color(0.3, 0.95, 1.0), 1.0))
		b.label("MOW\nMEOW", Vector3(0.0, 1.4, 2.13), 0.5, Color(0.05, 0.05, 0.2))
		b.halo(Vector3(0, 1.4, 2.4), Color(0.3, 0.95, 1.0), 5.0, 0.4)
		b.box(Vector3(0.5, 0.08, 3.0), Vector3(sx * 0.4, 0.5, 0), pole)


# ---------------------------------------------------------------- landmarks

func _feature(b: RacerGeo.Batch, root: Node3D, s: float, kind: String, data: Variant) -> void:
	b.xf = track.xf(s, 0.0)
	match kind:
		"light": _traffic_light(b)
		"cross": _cross(b, data)
		"gantry": _gantry(b, data)
		"fork_sign": _fork_sign(b, data)
		"fork_nose": _fork_nose(b, s)
		"train_sign": _train_sign(b, root, data)
		"crossing": _crossing(b, root)
		"bridge": _bridge(b)
		"finish": _finish(b, "FINISH")
		"start": _finish(b, "START")
		"steam":
			b.xf = track.xf(s, signf(data))
			_steam(b, data)


func _steam(b: RacerGeo.Batch, x: float) -> void:
	var y0 := 0.16 if absf(x) > 10.0 else 0.0
	b.cyl(0.45, 0.02, Vector3(x, y0 + 0.012, 0), style.lit(Color(0.05, 0.05, 0.07)), "y", 10)
	var r := RandomNumberGenerator.new()
	r.seed = int(b.xf.origin.z * 13.0)
	if style.id == "cel":
		var m := style.lit(Color(0.86, 0.84, 1.0))
		for i in 6:
			var t := i / 5.0
			b.sphere(0.22 + 0.36 * t, Vector3(x + r.randf_range(-0.3, 0.3) * (1 + t) - 0.7 * t * t, y0 + 0.2 + 1.7 * t, r.randf_range(-0.3, 0.3)), m)
	elif style.id == "ps1":
		var m := style.lit(Color(0.7, 0.68, 0.85))
		for i in 4:
			var t := i / 3.0
			b.box(Vector3.ONE * (0.35 + 0.4 * t), Vector3(x + r.randf_range(-0.2, 0.2) - 0.5 * t * t, y0 + 0.3 + 1.9 * t, r.randf_range(-0.2, 0.2)), m, Basis(Vector3(1, 1, 0).normalized(), 0.6 + t))
	else:
		for i in 6:
			var t := i / 5.0
			b.halo(Vector3(x + r.randf_range(-0.3, 0.3) * (1 + t) + 0.8 * t * t, y0 + 0.4 + 3.4 * t, r.randf_range(-0.3, 0.3)), Color(0.5, 0.38, 0.5), 1.0 + 2.4 * t, 0.5 * (1.0 - 0.6 * t))


func _traffic_light(b: RacerGeo.Batch) -> void:
	var pole := style.lit(Color(0.14, 0.14, 0.18))
	var paint := style.road_paint()
	for i in 12:
		b.box(Vector3(0.62, 0.02, 3.2), Vector3(-6.6 + i * 1.2, 0.012, 4.0), paint)
	b.box(Vector3(14.4, 0.02, 0.35), Vector3(0, 0.012, 7.4), paint)
	for sx: float in [-1.0, 1.0]:
		b.box(Vector3(0.26, 6.8, 0.26), Vector3(sx * 10.4, 3.56, 0), pole)
		b.box(Vector3(7.2, 0.18, 0.18), Vector3(sx * 6.9, 6.7, 0), pole)
		for hx: float in [4.4, 7.4]:
			var p := Vector3(sx * hx, 6.0, 0)
			b.box(Vector3(0.5, 1.4, 0.4), p, style.lit(Color(0.06, 0.06, 0.08)))
			b.box(Vector3(0.7, 1.6, 0.06), p + Vector3(0, 0, -0.2), style.lit(Color(0.85, 0.7, 0.1)))
			var cols := [Color(0.3, 0.03, 0.03), Color(0.3, 0.2, 0.02), Color(0.15, 1.0, 0.45)]
			for i in 3:
				var cc: Color = cols[i]
				b.box(Vector3(0.3, 0.3, 0.06), p + Vector3(0, 0.43 - i * 0.43, 0.22), style.emit(cc, 2.2 if i == 2 else 0.3))
			b.halo(p + Vector3(0, -0.43, 0.4), Color(0.1, 1.0, 0.4), 3.0, 0.9)
		b.box(Vector3(0.4, 0.4, 0.2), Vector3(sx * 10.4, 2.6, 0.25), style.emit(Color(1.0, 0.25, 0.1), 1.2))


## A cross street: traffic lights and a zebra crossing on the main road, and on each side a gap between
## the buildings with a side road (centre dashes, stop line, zebra, two lamps) that a far block closes off.
## Traffic turns off into these (lane_racer.gd).
func _cross(b: RacerGeo.Batch, index: int) -> void:
	_traffic_light(b)
	var asphalt := style.lit(Color(0.035, 0.035, 0.055) if style.id == "rain" else Color(0.09, 0.09, 0.13))
	var paint := style.road_paint()
	var pole := style.lit(Color(0.14, 0.14, 0.18))
	var rng := RandomNumberGenerator.new()
	rng.seed = 6100 + index
	for sx: float in [-1.0, 1.0]:
		b.box(Vector3(CROSS_LEN, 0.05, 11.0), Vector3(sx * (9.8 + CROSS_LEN * 0.5), 0.165, 0), asphalt)
		for k in 7:
			b.box(Vector3(2.6, 0.02, 0.16), Vector3(sx * (18.0 + k * 7.0), 0.2, 0), paint)
		b.box(Vector3(0.35, 0.02, 5.0), Vector3(sx * 15.6, 0.2, sx * 2.75), paint)      # their stop line
		for k in 8:
			b.box(Vector3(2.6, 0.02, 0.62), Vector3(sx * 12.9, 0.2, -4.6 + k * 1.31), paint)
		for k in 2:
			var lx := sx * (25.0 + k * 24.0)
			var lz := 6.1 if k == 0 else -6.1
			var c: Color = NEON[rng.randi() % NEON.size()]
			b.box(Vector3(0.2, 5.6, 0.2), Vector3(lx, 2.96, lz), pole)
			b.box(Vector3(0.5, 0.2, 1.0), Vector3(lx, 5.7, lz * 0.92), style.emit(Color(1.0, 0.8, 0.5), 1.4))
			b.halo(Vector3(lx, 5.5, lz * 0.9), Color(1.0, 0.8, 0.5), 7.0, 0.5)
			b.box(Vector3(3.0, 0.5, 0.12), Vector3(lx, 3.6, signf(lz) * 6.95), style.emit(c, 1.2))
		var h := rng.randf_range(40.0, 80.0)
		b.box(Vector3(30.0, h, 44.0), Vector3(sx * (9.8 + CROSS_LEN + 15.0), h * 0.5, 0), style.building(index * 2 + int(sx) + 5, true))


func _gantry_frame(b: RacerGeo.Batch, half := 9.9) -> void:
	var steel := style.lit(Color(0.22, 0.24, 0.3))
	for sx: float in [-1.0, 1.0]:
		b.box(Vector3(0.4, 8.6, 0.4), Vector3(sx * half, 4.3, 0), steel)
	b.box(Vector3(half * 2.0 + 0.4, 0.3, 0.3), Vector3(0, 8.5, 0), steel)
	b.box(Vector3(half * 2.0 + 0.4, 0.3, 0.3), Vector3(0, 6.4, 0), steel)


func _sign_panel(b: RacerGeo.Batch, x: float, w: float, line1: String, line2: String, bg := Color(0.05, 0.42, 0.25), c2 := Color(1.0, 0.9, 0.3)) -> void:
	b.box(Vector3(w + 0.2, 2.5, 0.12), Vector3(x, 7.45, 0.2), style.emit(Color(0.9, 0.9, 0.9), 0.5))
	b.box(Vector3(w, 2.3, 0.14), Vector3(x, 7.45, 0.2), style.emit(bg, 0.55))
	b.label(line1, Vector3(x, 7.85 if line2 != "" else 7.45, 0.3), _fit_label_h(line1, w * 0.88, 0.6), Color(1, 1, 1))
	if line2 != "":
		b.label(line2, Vector3(x, 6.95, 0.3), _fit_label_h(line2, w * 0.88, 0.5), c2)
	b.box(Vector3(0.5, 0.14, 0.3), Vector3(x, 8.9, 0.5), style.emit(Color(1.0, 0.95, 0.8), 1.5))


func _gantry(b: RacerGeo.Batch, signs: Array) -> void:
	_gantry_frame(b)
	var xs := [-5.4, 0.0, 5.4]
	for i in 3:
		var sg: Array = signs[i]
		_sign_panel(b, xs[i], 4.8, sg[0], sg[1])


## Arrow made of boxes (fonts may lack arrow glyphs). dir: -1 left, 1 right, 0 down.
func _arrow(b: RacerGeo.Batch, pos: Vector3, size: float, dir: float, mat: Material) -> void:
	if dir == 0.0:
		b.box(Vector3(size * 0.22, size * 0.7, 0.06), pos + Vector3(0, size * 0.15, 0), mat)
		for k: float in [-1.0, 1.0]:
			b.box(Vector3(size * 0.22, size * 0.55, 0.06), pos + Vector3(k * size * 0.17, -size * 0.22, 0), mat, Basis(Vector3.BACK, k * 0.75))
		return
	b.box(Vector3(size * 0.8, size * 0.22, 0.06), pos - Vector3(dir * size * 0.12, 0, 0), mat)
	for k: float in [-1.0, 1.0]:
		b.box(Vector3(size * 0.55, size * 0.22, 0.06), pos + Vector3(dir * size * 0.26, k * size * 0.17, 0), mat, Basis(Vector3.BACK, -k * dir * 0.75))


func _fork_sign(b: RacerGeo.Batch, text: String) -> void:
	_gantry_frame(b)
	var white := style.emit(Color(1, 1, 1), 1.2)
	_sign_panel(b, -5.4, 6.6, "LEFT 2 LANES", "HARBOR SIDE", Color(0.05, 0.25, 0.6))
	_sign_panel(b, 5.4, 6.6, "RIGHT 2 LANES", "MARKET SIDE", Color(0.05, 0.25, 0.6))
	_arrow(b, Vector3(-8.0, 5.6, 0.3), 1.3, -1.0, white)
	_arrow(b, Vector3(8.0, 5.6, 0.3), 1.3, 1.0, white)
	b.box(Vector3(7.0, 1.0, 0.14), Vector3(0, 9.4, 0.1), style.emit(Color(1.0, 0.8, 0.1), 1.0))
	b.label(text, Vector3(0, 9.4, 0.2), 0.62, Color(0.05, 0.05, 0.05))
	for sx: float in [-1.0, 1.0]:
		b.halo(Vector3(sx * 5.4, 7.45, 0.6), Color(0.3, 0.5, 1.0), 9.0, 0.3)


## Chevron boards and a lit bollard where the median starts.
func _fork_nose(b: RacerGeo.Batch, s: float) -> void:
	var yellow := style.emit(Color(1.0, 0.8, 0.1), 1.2)
	for k in 4:
		var ss := s + k * 9.0
		var m := track.split(ss)
		b.xf = track.xf(ss, 0.0)
		var w := clampf(m * 1.4, 1.2, 3.2)
		b.box(Vector3(w * 2.0, 1.5, 0.2), Vector3(0, 1.3, 0), yellow)
		b.box(Vector3(0.2, 0.9, 0.2), Vector3(0, 0.45, 0), style.lit(Color(0.16, 0.16, 0.2)))
		var blk := style.emit(Color(0.04, 0.04, 0.04))
		_arrow(b, Vector3(-w * 0.5, 1.3, 0.12), minf(1.2, w * 0.8), -1.0, blk)
		_arrow(b, Vector3(w * 0.5, 1.3, 0.12), minf(1.2, w * 0.8), 1.0, blk)
		b.halo(Vector3(0, 1.3, 0.4), Color(1.0, 0.8, 0.1), 5.0, 0.4)


## Overhead warning: lane signals (red X on lanes 0-2, green arrow on the ramp lane) + flashers.
func _train_sign(b: RacerGeo.Batch, root: Node3D, dist_text: String) -> void:
	_gantry_frame(b)
	b.box(Vector3(11.2, 2.5, 0.12), Vector3(-2.6, 7.45, 0.2), style.emit(Color(0.9, 0.9, 0.9), 0.5))
	b.box(Vector3(11.0, 2.3, 0.14), Vector3(-2.6, 7.45, 0.2), style.emit(Color(0.75, 0.1, 0.08), 0.7))
	b.label("TRAIN CROSSING  %s" % dist_text, Vector3(-2.6, 7.95, 0.3), 0.66, Color(1, 1, 1))
	b.label("TAKE THE RAMP", Vector3(-2.6, 6.95, 0.3), 0.7, Color(1.0, 0.9, 0.3))
	var red := style.emit(Color(1.0, 0.1, 0.1), 2.0)
	var green := style.emit(Color(0.15, 1.0, 0.4), 2.2)
	for lane in 4:
		var x: float = [-5.4, -1.8, 1.8, 5.4][lane]
		b.box(Vector3(1.5, 1.5, 0.2), Vector3(x, 5.5, 0.1), style.lit(Color(0.04, 0.04, 0.06)))
		if lane < 3:
			for k: float in [-1.0, 1.0]:
				b.box(Vector3(1.3, 0.22, 0.06), Vector3(x, 5.5, 0.22), red, Basis(Vector3.BACK, k * PI / 4.0))
			b.halo(Vector3(x, 5.5, 0.5), Color(1.0, 0.1, 0.1), 3.0, 0.6)
		else:
			_arrow(b, Vector3(x, 5.5, 0.22), 1.25, 0.0, green)
			b.halo(Vector3(x, 5.5, 0.5), Color(0.1, 1.0, 0.4), 4.0, 0.8)
	# Big green panel over the ramp lane.
	b.box(Vector3(3.6, 2.3, 0.14), Vector3(7.0, 7.45, 0.2), style.emit(Color(0.05, 0.5, 0.25), 0.8))
	b.label("JUMP", Vector3(7.0, 7.45, 0.3), 0.85, Color(1, 1, 1))
	_flasher_pair(root, b.xf, Vector3(-9.2, 9.3, 0.2), Vector3(-7.6, 9.3, 0.2), Color(1.0, 0.6, 0.05))
	_flasher_pair(root, b.xf, Vector3(7.6, 9.3, 0.2), Vector3(9.2, 9.3, 0.2), Color(1.0, 0.6, 0.05))


func _flasher_pair(root: Node3D, xf: Transform3D, pa: Vector3, pb: Vector3, c: Color) -> void:
	var pair: Array = []
	for p in [pa, pb]:
		var pp: Vector3 = p
		var n := Node3D.new()
		n.transform = xf * Transform3D(Basis.IDENTITY, pp)
		root.add_child(n)
		var fb := RacerGeo.Batch.new(style)
		fb.cyl(0.42, 0.2, Vector3.ZERO, style.emit(c, 2.4), "z", 10)
		fb.halo(Vector3(0, 0, 0.3), c, 5.0, 1.0)
		fb.build(n)
		pair.append(n)
	flashers.append(pair)


func _crossing(b: RacerGeo.Batch, root: Node3D) -> void:
	var T := RacerTrack
	var steel := style.lit(Color(0.45, 0.45, 0.5), 1.0)
	var bed := style.lit(Color(0.13, 0.11, 0.1))
	# Rail bed and rails (local X = along the railway).
	b.box(Vector3(320.0, 0.04, 4.6), Vector3(0, 0.02, 0), bed)
	for i in 80:
		b.box(Vector3(0.3, 0.06, 2.8), Vector3(-158.0 + i * 4.0, 0.05, 0), style.lit(Color(0.22, 0.16, 0.12)))
	for rz: float in [-0.75, 0.75]:
		b.box(Vector3(320.0, 0.12, 0.1), Vector3(0, 0.1, rz), steel)
	# Stop line + gate over lanes 0-2 (the three left lanes).
	var paint := style.road_paint()
	b.box(Vector3(11.0, 0.02, 0.4), Vector3(-1.9, 0.012, T.GATE + 2.4), paint)
	var red := style.emit(Color(0.95, 0.1, 0.1), 1.3)
	var white := style.emit(Color(0.95, 0.95, 0.95), 0.9)
	for i in 13:
		b.box(Vector3(1.0, 0.22, 0.16), Vector3(-8.9 + i * 1.0, 1.15, T.GATE), red if i % 2 == 0 else white)
		if i % 3 == 1:
			b.box(Vector3(0.14, 0.14, 0.1), Vector3(-8.9 + i * 1.0, 1.36, T.GATE + 0.06), style.emit(Color(1.0, 0.15, 0.1), 2.4))
			b.halo(Vector3(-8.9 + i * 1.0, 1.36, T.GATE + 0.3), Color(1.0, 0.1, 0.1), 2.0, 0.7)
	b.box(Vector3(0.4, 1.4, 0.4), Vector3(-9.7, 0.7, T.GATE), style.lit(Color(0.85, 0.7, 0.1)))
	b.box(Vector3(0.12, 1.1, 0.12), Vector3(3.55, 0.55, T.GATE), style.lit(Color(0.85, 0.7, 0.1)))
	# Crossbucks with flashing lights on both sides.
	for sx: float in [-1.0, 1.0]:
		var x := sx * 10.6
		b.box(Vector3(0.2, 5.0, 0.2), Vector3(x, 2.66, T.GATE + 1.0), style.lit(Color(0.75, 0.75, 0.8)))
		for k: float in [-1.0, 1.0]:
			b.box(Vector3(2.2, 0.3, 0.06), Vector3(x, 4.7, T.GATE + 1.12), white, Basis(Vector3.BACK, k * 0.6))
		b.box(Vector3(1.9, 0.6, 0.12), Vector3(x, 3.5, T.GATE + 1.08), style.lit(Color(0.05, 0.05, 0.06)))
		_flasher_pair(root, b.xf, Vector3(x - 0.55, 3.5, T.GATE + 1.2), Vector3(x + 0.55, 3.5, T.GATE + 1.2), Color(1.0, 0.1, 0.08))
	# The ramp: right lane only.
	var rl: float = T.RAMP_START - T.RAMP_END
	var orange := style.lit(Color(0.95, 0.5, 0.08))
	b.add(RacerGeo.loft("ramp", [
		[-rl * 0.5, RacerGeo.ring(0.0, T.RAMP_H * 0.5, T.RAMP_H, 1.75, 1.75, 1.75)],
		[rl * 0.5, RacerGeo.ring(0.0, 0.01, 0.03, 1.75, 1.75, 1.75)]]), Transform3D(Basis.IDENTITY, Vector3(5.4, 0, (T.RAMP_START + T.RAMP_END) * 0.5)), orange)
	var slope := Basis(Vector3.RIGHT, atan2(T.RAMP_H, rl))
	var green := style.emit(Color(0.2, 1.0, 0.45), 1.8)
	for k in 4:
		var f := (k + 0.6) / 4.6
		var cz: float = lerpf(T.RAMP_START, T.RAMP_END, f)
		var cy: float = T.RAMP_H * f + 0.05
		for q: float in [-1.0, 1.0]:
			b.box(Vector3(1.5, 0.04, 0.4), Vector3(5.4 + q * 0.55, cy, cz), green, slope * Basis(Vector3.UP, q * 0.6))
	for q: float in [-1.0, 1.0]:
		b.box(Vector3(0.12, 0.3, rl), Vector3(5.4 + q * 1.75, T.RAMP_H * 0.5 + 0.2, (T.RAMP_START + T.RAMP_END) * 0.5), style.emit(Color(1.0, 0.85, 0.1), 1.2), slope)
		b.halo(Vector3(5.4 + q * 1.75, T.RAMP_H + 0.3, T.RAMP_END), Color(0.2, 1.0, 0.45), 4.0, 0.7)
	b.box(Vector3(3.5, T.RAMP_H, 0.3), Vector3(5.4, T.RAMP_H * 0.5, T.RAMP_END - 0.15), style.lit(Color(0.2, 0.2, 0.24)))
	# Landing zone markings.
	for k in 3:
		b.box(Vector3(2.6, 0.02, 0.5), Vector3(5.4, 0.012, -26.0 - k * 4.0), style.emit(Color(0.2, 1.0, 0.45), 0.8))
	# The train: identical lit carriages, moved by the game along local X.
	var tb := RacerGeo.Batch.new(style)
	var hull := style.lit(Color(0.7, 0.72, 0.8))
	tb.box(Vector3(15.0, 2.3, 2.9), Vector3(0, 1.75, 0), hull)
	tb.box(Vector3(13.6, 0.85, 2.96), Vector3(0, 2.2, 0), style.emit(Color(1.0, 0.95, 0.7), 0.9))
	tb.box(Vector3(15.02, 0.3, 2.96), Vector3(0, 1.1, 0), style.lit(Color(0.9, 0.3, 0.2)))
	for k in 6:
		tb.box(Vector3(0.3, 0.85, 3.0), Vector3(-6.0 + k * 2.4, 2.2, 0), hull)
	for bx: float in [-5.0, 5.0]:
		tb.box(Vector3(3.0, 0.6, 2.4), Vector3(bx, 0.42, 0), style.lit(Color(0.06, 0.06, 0.08)))
	tb.box(Vector3(0.9, 0.14, 0.5), Vector3(0, 2.97, 0), style.lit(Color(0.3, 0.3, 0.35)))
	var parts := tb.parts()
	var train := Node3D.new()
	train.transform = b.xf
	root.add_child(train)
	train_cars.clear()
	for i in TRAIN_CARS:
		var car := Node3D.new()
		RacerGeo.instance_parts(parts, car, style)
		train.add_child(car)
		train_cars.append(car)
	set_train_phase(0.0)


## Slide the (endless) train along the rails.
func set_train_phase(x: float) -> void:
	var span := TRAIN_CARS * TRAIN_PITCH
	for i in train_cars.size():
		if is_instance_valid(train_cars[i]):
			train_cars[i].position.x = fposmod(i * TRAIN_PITCH + x, span) - span * 0.5


## Elevated rail bridge with a parked train and a district sign.
func _bridge(b: RacerGeo.Batch) -> void:
	var conc := style.lit(Color(0.3, 0.3, 0.38) if style.id != "rain" else Color(0.12, 0.12, 0.15))
	var steel := style.lit(Color(0.22, 0.24, 0.3))
	b.box(Vector3(90.0, 1.8, 9.0), Vector3(0, 11.4, 0), conc)
	for px: float in [-30.0, -12.0, 12.0, 30.0]:
		b.box(Vector3(1.6, 10.5, 3.0), Vector3(px, 5.25, 0), conc)
	b.box(Vector3(90.0, 0.12, 0.12), Vector3(0, 10.4, 4.55), style.emit(Color(0.1, 0.9, 1.0), 1.5))
	b.box(Vector3(90.0, 0.9, 0.2), Vector3(0, 12.6, 4.4), steel)
	b.label("LYCHI DISTRICT", Vector3(0, 11.45, 4.56), 1.3, Color(1.0, 0.3, 0.7))
	var hull := style.lit(Color(0.7, 0.72, 0.8))
	for i in 4:
		var tx := -26.0 + i * 16.6
		b.box(Vector3(16.0, 3.2, 3.0), Vector3(tx, 14.6, 0), hull)
		b.box(Vector3(14.6, 1.1, 3.06), Vector3(tx, 15.1, 0), style.emit(Color(1.0, 0.95, 0.7), 1.0))
		b.box(Vector3(16.02, 0.3, 3.06), Vector3(tx, 13.6, 0), style.lit(Color(0.9, 0.3, 0.2)))
		for k in 6:
			b.box(Vector3(0.3, 1.1, 3.1), Vector3(tx - 6.0 + k * 2.4, 15.1, 0), hull)


func _finish(b: RacerGeo.Batch, text: String) -> void:
	var white := style.emit(Color(1, 1, 1), 1.3)
	var dark := style.emit(Color(0.04, 0.04, 0.04))
	for sx: float in [-1.0, 1.0]:
		b.box(Vector3(0.5, 8.0, 0.5), Vector3(sx * 9.6, 4.0, 0), white)
		b.halo(Vector3(sx * 9.6, 7.5, 0.5), Color(1, 1, 1), 6.0, 0.5)
	for i in 19:
		for r in 2:
			b.box(Vector3(1.0, 0.6, 0.3), Vector3(-9.0 + i * 1.0, 7.3 + r * 0.6, 0), white if (i + r) % 2 == 0 else dark)
	b.box(Vector3(8.0, 1.3, 0.2), Vector3(0, 9.3, 0), style.emit(Color(1.0, 0.15, 0.6), 1.2))
	b.label(text, Vector3(0, 9.3, 0.12), 1.0, Color(1, 1, 1), 0.0, true)
	# Chequered line on the road.
	var paint := style.road_paint()
	for i in 15:
		for r in 2:
			if (i + r) % 2 == 0:
				b.box(Vector3(1.0, 0.02, 1.0), Vector3(-7.0 + i * 1.0, 0.012, -0.5 + r * 1.0), paint)


# ---------------------------------------------------------------- skyline

## Distant skyline ring; the game parents it to a node that only turns with the track.
func build_skyline(parent: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var b := RacerGeo.Batch.new(style)
	for i in 72:
		var a := TAU * i / 72.0 + rng.randf_range(-0.02, 0.02)
		var r := rng.randf_range(620.0, 760.0)
		var h := rng.randf_range(60.0, 170.0)
		var w := rng.randf_range(24.0, 48.0)
		b.xf = Transform3D(Basis(Vector3.UP, -a), Vector3(sin(a) * r, 0, -cos(a) * r))
		b.box(Vector3(w, h, w), Vector3(0, h * 0.5, 0), style.building(i, true))
		if rng.randf() < 0.35:
			b.box(Vector3(1.6, 1.6, 1.6), Vector3(0, h + 7.0, 0), style.emit(Color(1.0, 0.1, 0.1), 2.0))
			b.box(Vector3(0.6, 7.0, 0.6), Vector3(0, h + 3.5, 0), style.lit(Color(0.1, 0.1, 0.14)))
	b.build(parent)
