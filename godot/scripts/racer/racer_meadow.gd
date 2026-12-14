extends RacerCity
## Level 3 (cats mowing catnip): a calm late-afternoon meadow. It reuses
## RacerCity's chunking and replaces everything else: the four lanes are beds of
## catnip, the fork goes around an island with a pond and a mushroom house, the
## jump is a river (a dock ramp in the right lane, a picket fence across the
## others), the finish is a chequered banner between two giant mushrooms.
##
## Catnip: the beds are ribbons in the chunks (all you see far away). Near the
## player each lane gets a MultiMesh of clumps per SEG metres, sharing a few
## prebuilt layouts (LAYOUTS); they sink into the bed between 40 and 60 m.
##
## Mowing: behind every mower (the player's and every traffic cat's) the earth
## is bare for a second, then BABY CATNIP grows in: shorter, lime with pink
## tips, and worth double when the player mows it. tick() keeps, per lane, the
## stretches that were ever mowed (merged; that is where baby catnip grows) and
## the short bare / growing band behind each mower, in track coordinates, and
## hands both to the bed shader (as far as you can see) and the catnip shader.
## A lime stripe ahead of you means a slower cat in that lane, and double catnip.

const LANES := [-5.4, -1.8, 1.8, 5.4]
const BED_HW := 1.5
const SEG := 20.0             # length of one catnip strip
const SPACING := 0.36         # between clumps
const LAYOUTS := 3
const NEAR := 66.0            # catnip strips exist this far ahead of the player (blades are gone by 60 m from the eye)
const MAX_CUTS := 64
const MAX_BARE := 24
const REGROW := 1.0            # seconds the earth stays bare behind a mower
const GROW_IN := 0.5           # ... and the baby catnip then takes to grow in
const KEEP_BEHIND := 700.0     # mowed stretches are kept this far behind the player (the fog ends at 650 m)
const ZOOM_LEN := 9.0
const WOOD := Color(0.62, 0.36, 0.16)
const WOOD_DARK := Color(0.36, 0.2, 0.09)
const TERRA := Color(0.7, 0.38, 0.3)          # muted terracotta: every mushroom cap
const CREAM := Color(0.93, 0.88, 0.76)
const WHITE := Color(0.95, 0.95, 0.93)
const DUCK := Color(0.84, 0.72, 0.34)

var river := Vector2.ZERO        # the river's banks (s)
var _fields: Array = []          # s where the catnip changes colour
var _segs := {}                  # index -> [Node3D, materials]
var _layouts: Array = []
var _cheer: Array = []
var _done: Array = [[], [], [], []]      # per lane: finished mowed stretches (Vector2 from, to), merged and sorted
var _live := {}                  # traffic id -> Vector3(lane, from, to): the stretch each cat is mowing
var _prev: Array = [[], [], [], []]      # (dev check) last frame's merged stretches
var _ghosts: Array = []          # [lane, cut line, speed, clock]: where a mower stopped mowing less than 1.5 s ago
var _clock := 0.0
var _my_v := 2.0
var _probe := {}
var _baby_logged := false
var _max_bare := 0
var _max_cuts := 0
var _dropped := 0
var _regrown := 0
var _my_lane := -2
var _my_s0 := 0.0
var _last_front := 0.0
var _bed: ShaderMaterial


func _plan() -> void:
	river = Vector2(track.jump_s - 4.5, track.jump_s + 12.0)      # (the lowest, slowest hop lands 16 m past the rails)
	var mid: float = (float(track.fork[1]) + float(track.fork[2])) * 0.5
	_features = [
		[40.0, "banner", "START"],
		[track.fork[0] - 170.0, "fork_sign", "PATH SPLITS"], [track.fork[0] - 50.0, "fork_sign", "KEEP YOUR SIDE"],
		[track.fork[0] + 48.0, "signpost", null], [track.fork[1] + 30.0, "pond", null], [mid, "house", null], [mid + 46.0, "grove", null],
		[track.jump_s - 400.0, "river_sign", "400"], [track.jump_s - 200.0, "river_sign", "200"], [track.jump_s - 70.0, "river_sign", "NOW"],
		[track.jump_s, "river", null],
		[race_len, "finish", null],
	]
	var rng := RandomNumberGenerator.new()
	rng.seed = 3131
	# Catnip patches: the colour changes every few strips.
	var s := 0.0
	while s < track.total:
		s += SEG * float(rng.randi_range(5, 11))
		_fields.append(s)
	# Zoomies: a short stretch of blossoming nip now and then (sparse).
	s = 300.0
	while s < race_len - 200.0:
		var lane := rng.randi() % 4
		var gap := rng.randf_range(330.0, 470.0)
		if s > track.jump_s - 460.0 and s < track.jump_s:
			lane = (lane + 1) % 4 if lane == track.ramp_lane else lane       # the ramp lane stays plain in the run-up
		if absf(s - track.jump_s) > 60.0:
			pickups.append({"s0": s, "s1": s + ZOOM_LEN, "lane": lane, "taken": false, "node": null})
			_features.append([s, "zoom", pickups.size() - 1])
		s += gap


func set_train_phase(_x: float) -> void:
	pass


func _field(s: float) -> int:
	var k := 0
	for f: float in _fields:
		if s < f:
			break
		k += 1
	return k % 2


func set_style(p_style: RacerStyle, p_world: Node3D) -> void:
	super(p_style, p_world)
	_bed = style.meadow("bed", {"gap": river + Vector2(-0.5, 0.5), "swath_hw": RacerCats.SWATH_HW})


func clear() -> void:
	super()
	for i in _segs:
		var n: Node3D = _segs[i][0]
		if is_instance_valid(n):
			n.queue_free()
	_segs.clear()
	_cheer.clear()
	for p in pickups:
		p.node = null


# ---------------------------------------------------------------- ground

func _ground_steps(root: Node3D, s0: float, s1: float) -> Array:
	return [func() -> void: _ground(root, s0, s1)]


func _ground(root: Node3D, s0: float, s1: float) -> void:
	var st_g := SurfaceTool.new()
	st_g.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_b := SurfaceTool.new()
	st_b.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := s0
	while s < s1 - 0.01:
		var sn := minf(s + 4.0, s1)
		_quad_s(st_g, s, sn, -260.0, 260.0, -0.02)
		var ma := track.split(s)
		var mb := track.split(sn)
		for i in 4:
			var x: float = LANES[i]
			var sg := signf(x)
			var la := x + sg * ma
			var lb := x + sg * mb
			var a := [track.point(s, la - BED_HW), track.point(s, la + BED_HW), track.point(sn, lb + BED_HW), track.point(sn, lb - BED_HW)]
			var uv := [Vector2(-BED_HW, s), Vector2(BED_HW, s), Vector2(BED_HW, sn), Vector2(-BED_HW, sn)]
			var fa := Vector2(i, _field(s))
			var fb := Vector2(i, _field(sn))
			_flat_quad(st_b, a, uv, [fa, fa, fb, fb])
		s = sn
	var mesh := ArrayMesh.new()
	st_g.commit(mesh)
	mesh.surface_set_material(0, style.meadow("ground"))
	st_b.commit(mesh)
	mesh.surface_set_material(1, _bed)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	root.add_child(mi)


## Two triangles for a flat quad, wound so the top is the front face.
static func _flat_quad(st: SurfaceTool, p: Array, uv: Array, uv2: Array = []) -> void:
	var order := [0, 1, 2, 0, 2, 3]
	if ((p[2] as Vector3) - (p[0] as Vector3)).cross((p[1] as Vector3) - (p[0] as Vector3)).y < 0.0:
		order = [0, 2, 1, 0, 3, 2]
	for k: int in order:
		st.set_normal(Vector3.UP)
		st.set_uv(uv[k])
		if not uv2.is_empty():
			st.set_uv2(uv2[k])
		st.add_vertex(p[k])


## A flat quad across the track between two distances; UV = (lateral, s).
func _quad_s(st: SurfaceTool, sa: float, sb: float, l0: float, l1: float, y: float) -> void:
	_flat_quad(st, [track.point(sa, l0, y), track.point(sa, l1, y), track.point(sb, l1, y), track.point(sb, l0, y)],
		[Vector2(l0, sa), Vector2(l1, sa), Vector2(l1, sb), Vector2(l0, sb)])


# ---------------------------------------------------------------- catnip

## One clump: five chunky blades, the first one the tallest (UV.x = 1).
static func _clump_mesh() -> ArrayMesh:
	var key := "catnip_clump"
	if RacerGeo._cache.has(key):
		return RacerGeo._cache[key]
	var r := RandomNumberGenerator.new()
	r.seed = 77
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 5:
		var a := r.randf() * TAU
		var rad := 0.0 if k == 0 else r.randf_range(0.07, 0.15)
		var hh := r.randf_range(0.34, 0.52) * (1.15 if k == 0 else 0.8)
		var w := 0.05 * r.randf_range(0.85, 1.15)
		var bx := Basis(Vector3.UP, r.randf_range(-0.4, 0.4))
		var c := Vector3(cos(a) * rad, 0, sin(a) * rad)
		var cs: Array[Vector3] = []
		for q: Array in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
			cs.append(c + bx * Vector3(q[0] * w, 0, q[1] * w))
		var up := Vector3(0, hh, 0)
		var tall := 1.0 if k == 0 else 0.0
		for e in 4:
			var p0 := cs[e]
			var p1 := cs[(e + 1) % 4]
			var n := ((p0 + p1) * 0.5 - c).normalized()
			for v: Array in [[p0, 0.0], [p0 + up, 1.0], [p1 + up, 1.0], [p0, 0.0], [p1 + up, 1.0], [p1, 0.0]]:
				st.set_normal(n)
				st.set_uv(Vector2(tall, v[1]))
				st.add_vertex(v[0])
		for v: Vector3 in [cs[0], cs[1], cs[2], cs[0], cs[2], cs[3]]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(tall, 1.0))
			st.add_vertex(v + up)
	var m := RacerGeo.commit_mesh(st)
	RacerGeo._cache[key] = m
	return m


## A few layouts of clumps for one lane strip (SEG long, the bed wide), built once and shared.
func _layout(i: int) -> MultiMesh:
	if _layouts.is_empty():
		for v in LAYOUTS:
			var r := RandomNumberGenerator.new()
			r.seed = 500 + v
			var xfs: Array[Transform3D] = []
			var data: Array[Color] = []
			var z := -SEG * 0.5 + SPACING * 0.5
			while z < SEG * 0.5:
				var x := -BED_HW + SPACING * 0.5
				while x < BED_HW - 0.1:
					var px := clampf(x + r.randf_range(-0.3, 0.3) * SPACING, -BED_HW + 0.14, BED_HW - 0.14)
					var pz := z + r.randf_range(-0.3, 0.3) * SPACING
					var sc := r.randf_range(0.85, 1.15)
					xfs.append(Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(sc, r.randf_range(0.88, 1.12), sc)), Vector3(px, 0.0, pz)))
					data.append(Color(pz, px, 1.0 if r.randf() < 0.22 else 0.0, r.randf_range(0.94, 1.05)))
					x += SPACING
				z += SPACING
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = _clump_mesh()
			mm.instance_count = xfs.size()
			for k in xfs.size():
				mm.set_instance_transform(k, xfs[k])
				mm.set_instance_color(k, Color(data[k].a, data[k].a, data[k].a))
				mm.set_instance_custom_data(k, Color(data[k].r, data[k].g, data[k].b, 0.0))
			mm.custom_aabb = AABB(Vector3(-BED_HW, 0, -SEG * 0.5), Vector3(BED_HW * 2.0, 0.8, SEG))
			_layouts.append(mm)
	return _layouts[posmod(i, LAYOUTS)]


## Clumps per strip and blades per clump (for the performance note in the README).
func catnip_stats() -> Dictionary:
	return {"clumps_per_strip": _layout(0).instance_count, "strips": _segs.size() * 4, "tris_per_clump": 50}


func _build_seg(i: int) -> Array:
	var root := Node3D.new()
	root.name = "nip%d" % i
	world.add_child(root)
	var mid := (i + 0.5) * SEG
	var nips: Array = RacerStyle.pal("nips")
	var flowers: Array = RacerStyle.pal("flowers")
	var k := _field(mid)
	var mats: Array = []
	for lane in 4:
		var x: float = LANES[lane]
		var m: ShaderMaterial = style.meadow("catnip").duplicate()
		m.set_shader_parameter("lane", float(lane))
		m.set_shader_parameter("base_s", mid)
		m.set_shader_parameter("nip", nips[k])
		m.set_shader_parameter("flower", flowers[k])
		m.set_shader_parameter("swath_hw", RacerCats.SWATH_HW)
		# No catnip in the river, nor under the dock ramp.
		m.set_shader_parameter("hole", Vector2(river.x - (27.0 if lane == track.ramp_lane else 1.0), river.y + 1.0))
		for p in pickups:
			if p.lane == lane and p.s1 > mid - SEG * 0.5 and p.s0 < mid + SEG * 0.5:
				m.set_shader_parameter("zoom", Vector2(p.s0, p.s1))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = _layout(i * 4 + lane)
		mi.material_override = m
		mi.transform = track.xf(mid, signf(x), x)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		mats.append(m)
	return [root, mats]


func update(dist: float, max_new := 1) -> void:
	super(dist, max_new)
	var first := int(floor((dist - 30.0) / SEG))
	var last := int(floor(minf(dist + NEAR, track.total - 1.0) / SEG))
	for i in _segs.keys():
		if i < first or i > last:
			(_segs[i][0] as Node3D).queue_free()
			_segs.erase(i)
	for i in range(first, last + 1):
		if not _segs.has(i):
			_segs[i] = _build_seg(i)
			RacerGeo.prof.append("catnip strip")
			if max_new <= 1:
				return


# ---------------------------------------------------------------- mowing

## Add a finished stretch to a lane's list, merging it with any it touches.
func _add_done(lane: int, s0: float, s1: float) -> void:
	if lane < 0 or s1 <= s0:
		return
	var list: Array = _done[lane]
	list.append(Vector2(s0, s1))
	_done[lane] = _merge(list)


## Sort stretches (Vector2 from, to) and join those that overlap or touch (within a metre).
static func _merge(list: Array) -> Array:
	list.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var out: Array = []
	for v: Vector2 in list:
		if not out.is_empty() and v.x <= (out[-1] as Vector2).y + 1.0:
			out[-1] = Vector2((out[-1] as Vector2).x, maxf((out[-1] as Vector2).y, v.y))
		else:
			out.append(v)
	return out


static func _covered(list: Array, s: float) -> bool:
	for v: Vector2 in list:
		if s > v.x and s < v.y:
			return true
	return false


## What the autopilot's check saw: the most stretches ever handed to the shaders, and how often catnip un-mowed.
func mow_report() -> String:
	return "catnip: most mowed stretches at once %d (room for %d), dropped %d, most bare bands %d (room for %d), turned fresh again %d" % [_max_cuts, MAX_CUTS, _dropped, _max_bare, MAX_BARE, _regrown]


## The band behind a mower's cut line `front` (it moves at v m/s; `age` = seconds since it stopped
## mowing there): Vector4(lane, grown again from, bare from, front). Bare for REGROW seconds, then the
## baby catnip grows in over GROW_IN.
static func _band(lane: int, front: float, v: float, age: float) -> Vector4:
	var bare_from := front - v * (REGROW - age)
	return Vector4(lane, bare_from - v * GROW_IN, bare_from, front)


## What grows at (lane, s): "fresh" catnip, "bare" earth (just mowed), "growing", or "baby" catnip.
static func _state(bands: Array, mown: Array, lane: int, s: float) -> String:
	for b: Vector4 in bands:
		if int(b.x) == lane and s > b.y and s < b.w:
			return "bare" if s > b.z else "growing"
	return "baby" if _covered(mown[lane], s) else "fresh"


func tick(delta: float, g: Node) -> void:
	_clock += delta
	var dist: float = g.dist
	var cut: float = RacerCats.CUT
	# The player's swath: one stretch per lane visit.
	var lane := -1
	if not g.airborne and not g.on_ramp and g.car_y < 0.3:
		for i in 4:
			if absf(g.car_x - LANES[i]) < 1.1:
				lane = i
	var front := dist + cut
	if _my_lane == -2:
		_my_lane = lane
		_my_s0 = -60.0
	elif lane != _my_lane:
		_add_done(_my_lane, _my_s0, front)
		if _my_lane >= 0:
			_ghosts.append([_my_lane, front, _my_v, _clock])
		_my_lane = lane
		_my_s0 = front - 0.6
	_my_v = maxf(g.speed, 2.0)
	# Every traffic cat mows too. A cat that was already on its way when it came into view has a swath behind it.
	# Whatever was mowed stays mowed-once for good: a second later baby catnip grows there.
	var open: Array = [[], [], [], []]
	var bands: Array = []      # the bare / growing band behind every mower (and where one has just left)
	if _my_lane >= 0:
		open[_my_lane].append(Vector2(_my_s0, front))
	var seen := {}
	for t: Dictionary in g.traffic:
		var s: float = dist + (g.CAR_Z - t.z)
		var v: float = maxf(t.speed, 2.0)
		var tl := -1
		if not t.knocked:
			tl = 0
			for i in 4:
				if absf(t.x - LANES[i]) < absf(t.x - LANES[tl]):
					tl = i
		if not t.has("mow_lane"):
			t["mow_lane"] = tl
			t["mow_s0"] = s - (25.0 if t.cruise <= 0.0 else 40.0 + 80.0 * float(t.roll))
		elif t.mow_lane != tl:
			_add_done(t.mow_lane, t.mow_s0, s + cut)
			if t.mow_lane >= 0:
				_ghosts.append([t.mow_lane, s + cut, v, _clock])
			t["mow_lane"] = tl
			t["mow_s0"] = s + cut - 0.6
		if tl >= 0:
			open[tl].append(Vector2(t.mow_s0, s + cut))
			seen[t.id] = [tl, t.mow_s0, s + cut, v]
			bands.append(_band(tl, s + cut, v, 0.0))
	for id in _live:
		if not seen.has(id):
			var gone: Array = _live[id]
			_add_done(gone[0], gone[1], gone[2])
			_ghosts.append([gone[0], gone[2], gone[3], _clock])
	_live = seen
	for i in range(_ghosts.size() - 1, -1, -1):
		var gh: Array = _ghosts[i]
		var age: float = _clock - float(gh[3])
		if age > REGROW + GROW_IN:
			_ghosts.remove_at(i)
		else:
			bands.append(_band(gh[0], gh[1], gh[2], age))
	# Everything ever mowed, per lane, merged into as few stretches as possible. Only what lies further behind
	# than KEEP_BEHIND (beyond the fog) is forgotten.
	var near: Array[Vector4] = []
	var far: Array[Vector4] = []
	var now: Array = [[], [], [], []]
	for l in 4:
		var list: Array = _done[l]
		while not list.is_empty() and (list[0] as Vector2).y < dist - KEEP_BEHIND:
			list.pop_front()
		var all: Array = list.duplicate()
		all.append_array(open[l])
		now[l] = _merge(all)
		for v2: Vector2 in now[l]:
			var c := Vector4(l, v2.x, v2.y, 0.0)
			if v2.y > dist - 35.0 and v2.x < dist + NEAR + 10.0:
				near.append(c)
			else:
				far.append(c)
	# What is the player's mower in? Fresh catnip counts once, baby catnip double, bare earth (right behind
	# another mower) nothing.
	var st := "none"
	if _my_lane >= 0 and g.state == "race" and not (front > river.x - (27.0 if _my_lane == track.ramp_lane else 1.0) and front < river.y + 1.0):
		st = _state(bands, now, _my_lane, front + 0.05)
	var step := front - _last_front
	_last_front = front
	cutting = (st == "fresh" or st == "baby") and step > 0.01
	cutting_baby = cutting and st == "baby"
	if cutting and step < 5.0:      # (a step, not a jump in distance)
		if st == "baby":
			mowed_baby += step
		else:
			mowed_fresh += step
		mowed = mowed_fresh + 2.0 * mowed_baby
	if _my_lane >= 0:
		bands.append(_band(_my_lane, front, _my_v, 0.0))
	if g.autopilot:
		_dev_checks(g, bands, now, st, front)
	far.sort_custom(func(a: Vector4, b: Vector4) -> bool: return absf(a.y - dist) < absf(b.y - dist))
	var n_near := mini(near.size(), MAX_CUTS)
	near.append_array(far)
	var n := mini(near.size(), MAX_CUTS)
	_max_cuts = maxi(_max_cuts, near.size())
	_dropped += near.size() - n
	var arr := PackedVector4Array()
	arr.resize(MAX_CUTS)
	for i in n:
		arr[i] = near[i]
	bands.sort_custom(func(a: Vector4, b: Vector4) -> bool: return absf(a.w - dist) < absf(b.w - dist))
	var nb := mini(bands.size(), MAX_BARE)
	_max_bare = maxi(_max_bare, bands.size())
	var barr := PackedVector4Array()
	barr.resize(MAX_BARE)
	for i in nb:
		barr[i] = bands[i]
	_bed.set_shader_parameter("cuts", arr)
	_bed.set_shader_parameter("n_cuts", n)
	_bed.set_shader_parameter("bare", barr)
	_bed.set_shader_parameter("n_bare", nb)
	for i in _segs:
		for m: ShaderMaterial in _segs[i][1]:
			m.set_shader_parameter("cuts", arr)
			m.set_shader_parameter("n_cuts", n_near)
			m.set_shader_parameter("bare", barr)
			m.set_shader_parameter("n_bare", nb)
	# Zoomies sparkles disappear once mowed; the crowd at the finish waves.
	for p in pickups:
		if p.taken and p.node != null and is_instance_valid(p.node):
			(p.node as Node3D).visible = false
	for c in _cheer:
		if is_instance_valid(c):
			(c as MowCat).advance(delta)


## (dev, autopilot) Proof that the catnip behaves: nothing mowed ever turns back into first-growth catnip;
## one spot the player mowed is followed from bare earth to baby catnip; the first baby catnip mowed is logged.
func _dev_checks(g: Node, bands: Array, now: Array, st: String, front: float) -> void:
	var dist: float = g.dist
	for l in 4:
		for v: Vector2 in _prev[l]:
			var a := maxf(v.x, dist - KEEP_BEHIND + 30.0)
			if v.y - a > 2.0 and not (_covered(now[l], a + 1.0) and _covered(now[l], (a + v.y) * 0.5) and _covered(now[l], v.y - 1.0)):
				_regrown += 1
				print("[racer] CATNIP TURNED FRESH AGAIN in lane %d between %.0f and %.0f (we are at %.0f)" % [l, a, v.y, dist])
	_prev = now
	if _probe.is_empty() and g.race_t > 6.0 and st == "fresh" and cutting:
		_probe = {"lane": _my_lane, "s": front - 0.2, "t": _clock, "last": "fresh"}
		print("[racer] catnip probe: lane %d at s %.0f is fresh catnip; we mow it now" % [_my_lane, front])
	elif not _probe.is_empty() and _probe.last != "baby":
		var ps := _state(bands, now, _probe.lane, _probe.s)
		if ps != _probe.last:
			_probe.last = ps
			print("[racer] catnip probe: %s %.2f s after it was mowed" % [ps, _clock - float(_probe.t)])
	if cutting_baby and not _baby_logged:
		_baby_logged = true
		print("[racer] first baby catnip mowed at s %.0f in lane %d: it counts double" % [front, _my_lane])



# ---------------------------------------------------------------- pieces

## A flat-shaded surface of revolution around Y from a profile of [radius, y] (bottom first).
static func _rev(key: String, prof: Array, segs: int) -> ArrayMesh:
	if RacerGeo._cache.has(key):
		return RacerGeo._cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y0: float = prof[0][1]
	var y1: float = prof[-1][1]
	var c := Vector3(0, (y0 + y1) * 0.5, 0)
	for i in prof.size() - 1:
		for s in segs:
			var a0 := TAU * s / segs
			var a1 := TAU * (s + 1) / segs
			var ra: float = prof[i][0]
			var rb: float = prof[i + 1][0]
			var ya: float = prof[i][1]
			var yb: float = prof[i + 1][1]
			RacerGeo.oquad(st, Vector3(cos(a0) * ra, ya, sin(a0) * ra), Vector3(cos(a1) * ra, ya, sin(a1) * ra),
				Vector3(cos(a1) * rb, yb, sin(a1) * rb), Vector3(cos(a0) * rb, yb, sin(a0) * rb), c)
	var r0: float = prof[0][0]
	for s in segs:
		var a0 := TAU * s / segs
		var a1 := TAU * (s + 1) / segs
		RacerGeo.quad(st, Vector3(0, y0, 0), Vector3(cos(a0) * r0, y0, sin(a0) * r0), Vector3(cos(a1) * r0, y0, sin(a1) * r0), Vector3(cos(a1) * r0, y0, sin(a1) * r0), Vector3.DOWN)
	var m := RacerGeo.commit_mesh(st)
	RacerGeo._cache[key] = m
	return m


static func _cone() -> ArrayMesh:
	return _rev("m_cone", [[0.5, -0.5], [0.0, 0.5]], 7)


static func _dome() -> ArrayMesh:
	return _rev("m_dome", [[0.5, 0.0], [0.46, 0.2], [0.3, 0.4], [0.0, 0.5]], 9)


func _pine(b: RacerGeo.Batch, pos: Vector3, s: float, shade: float) -> void:
	b.cyl(0.25 * s, 1.8 * s, pos + Vector3(0, 0.9 * s, 0), style.lit(Color(0.4, 0.27, 0.18)), "y", 6)
	var g := style.lit(Color(0.2, 0.33, 0.2) * shade)
	for k in 3:
		var r := (3.4 - k * 0.85) * s
		b.add(_cone(), Transform3D(Basis(Vector3.UP, k * 0.5).scaled(Vector3(r, 2.8 * s, r)), pos + Vector3(0, (2.4 + k * 1.6) * s, 0)), g)


func _mushroom(b: RacerGeo.Batch, pos: Vector3, s: float) -> void:
	b.cyl(0.07 * s, 0.4 * s, pos + Vector3(0, 0.2 * s, 0), style.lit(CREAM), "y", 6)
	b.add(_dome(), Transform3D(Basis.IDENTITY.scaled(Vector3(0.5, 0.52, 0.5) * s), pos + Vector3(0, 0.36 * s, 0)), style.lit(TERRA))
	for k in 4:
		var a := k * TAU / 4.0 + pos.x
		b.box(Vector3(0.07, 0.03, 0.07) * s, pos + Vector3(cos(a) * 0.14, 0.555, sin(a) * 0.14) * s, style.lit(WHITE))


## A mushroom with a door: the meadow's houses. `s` scales it (1 = a 5 m cap).
func _house(b: RacerGeo.Batch, pos: Vector3, s: float, yaw := 0.0) -> void:
	var keep := b.xf
	b.xf = b.xf * Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), pos)
	b.cyl(1.3, 2.2, Vector3(0, 1.1, 0), style.lit(Color(0.93, 0.8, 0.62)), "y", 10)
	b.cyl(1.8, 0.25, Vector3(0, 2.25, 0), style.lit(Color(0.82, 0.68, 0.5)), "y", 10)
	b.add(_dome(), Transform3D(Basis.IDENTITY.scaled(Vector3(5.0, 4.2, 5.0)), Vector3(0, 2.3, 0)), style.lit(TERRA))
	for k in 7:      # pale spots on the cap
		var a := k * TAU / 7.0 + 0.3
		var up := 0.62 if k % 2 == 1 else 0.3
		var rr := 2.5 * sqrt(maxf(0.0, 1.0 - up * up)) * 0.93
		b.add(RacerGeo.sphere(0.36, 0.35), Transform3D(Basis.IDENTITY, Vector3(cos(a) * rr, 2.3 + 2.1 * up + 0.06, sin(a) * rr)), style.lit(Color(0.95, 0.9, 0.86)))
	var plum := style.lit(Color(0.4, 0.22, 0.4))
	b.box(Vector3(0.85, 1.5, 0.14), Vector3(0, 0.75, 1.28), plum)
	b.cyl(0.42, 0.14, Vector3(0, 1.5, 1.28), plum, "z", 10)
	b.sphere(0.06, Vector3(0.25, 0.8, 1.38), style.emit(Color(0.95, 0.8, 0.3)))
	b.cyl(0.27, 0.1, Vector3(0.95, 1.4, 0.92), style.emit(Color(1.0, 0.92, 0.6)), "z", 8)
	b.box(Vector3(0.4, 1.4, 0.4), Vector3(-1.1, 4.0, -0.3), style.lit(Color(0.5, 0.3, 0.2)), Basis(Vector3.BACK, 0.15))
	b.xf = keep


## A wooden dock along z from za to zb, ya..yb high (a ramp when they differ). Green planks = "this way".
func _dock(b: RacerGeo.Batch, cx: float, hw: float, za: float, zb: float, ya: float, yb: float, arrows := false) -> void:
	var woods := [style.lit(WOOD), style.lit(Color(0.55, 0.3, 0.12)), style.lit(Color(0.68, 0.42, 0.2))]
	var dark := style.lit(WOOD_DARK)
	var length := absf(zb - za)
	var n := int(ceil(length / 0.55))
	var pitch := atan2(yb - ya, length)
	var slope := Basis(Vector3.RIGHT, pitch if zb < za else -pitch)
	for k in n:
		var t := (k + 0.5) / n
		var m: Material = woods[k % 3]
		if arrows and k % 4 == 1:
			m = style.emit(Color(0.3, 0.85, 0.4))
		b.box(Vector3(hw * 2.0, 0.1, length / n * 0.92 / cos(pitch)), Vector3(cx, lerpf(ya, yb, t), lerpf(za, zb, t)), m, slope)
	var posts := int(ceil(length / 3.0)) + 1
	for k in posts:
		var t := float(k) / float(posts - 1)
		var y := lerpf(ya, yb, t)
		for q: float in [-1.0, 1.0]:
			b.cyl(0.1, y + 1.35, Vector3(cx + q * (hw + 0.08), (y + 0.75) * 0.5 - 0.3, lerpf(za, zb, t)), dark, "y", 6)
	for q: float in [-1.0, 1.0]:
		b.box(Vector3(0.09, 0.09, length / cos(pitch)), Vector3(cx + q * (hw + 0.08), (ya + yb) * 0.5 + 0.65, (za + zb) * 0.5), style.lit(Color(0.75, 0.5, 0.25)), slope)


func _duck(b: RacerGeo.Batch, pos: Vector3, s: float, yaw: float) -> void:
	var keep := b.xf
	b.xf = b.xf * Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), pos)
	var y := style.lit(DUCK)
	b.add(RacerGeo.sphere(0.5), Transform3D(Basis.IDENTITY.scaled(Vector3(0.7, 0.5, 0.9)), Vector3(0, 0.25, 0)), y)
	b.sphere(0.22, Vector3(0, 0.62, -0.3), y)
	b.box(Vector3(0.16, 0.08, 0.2), Vector3(0, 0.58, -0.55), style.lit(Color(0.8, 0.45, 0.2)))
	b.box(Vector3(0.3, 0.2, 0.2), Vector3(0, 0.42, 0.42), y, Basis(Vector3.RIGHT, 0.6))
	b.xf = keep


## A tall wooden frame over the track; every sign hangs from one.
func _frame(b: RacerGeo.Batch) -> void:
	var wood := style.lit(WOOD_DARK)
	for sx: float in [-1.0, 1.0]:
		b.cyl(0.28, 9.2, Vector3(sx * 10.6, 4.6, 0), wood, "y", 7)
	b.box(Vector3(22.6, 0.5, 0.5), Vector3(0, 8.9, 0), wood)


func _board(b: RacerGeo.Batch, pos: Vector3, size: Vector2, text: String, col := Color(0.86, 0.72, 0.5), text_col := Color(0.2, 0.12, 0.06), text_h := 0.0) -> void:
	b.box(Vector3(size.x, size.y, 0.12), pos, style.lit(col))
	for q: float in [-1.0, 1.0]:      # the ropes it hangs from
		b.box(Vector3(0.06, maxf(0.05, 8.7 - pos.y - size.y * 0.5), 0.06), Vector3(pos.x + q * size.x * 0.4, (8.7 + pos.y + size.y * 0.5) * 0.5, pos.z), style.lit(WOOD_DARK))
	if text != "":
		var th := text_h if text_h > 0.0 else minf(size.y * 0.6, size.x * 0.9 / maxf(1.0, text.length() * 0.6))
		b.label(text, pos + Vector3(0, 0, 0.08), th, text_col)


func _furniture(b: RacerGeo.Batch, ci: int, s0: float, s1: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8800 + ci
	# Calm and sparse: a pine cluster or two, a few small mushrooms, now and then a mushroom house.
	for sx: float in [-1.0, 1.0]:
		var s := s0 + rng.randf_range(10.0, 110.0)
		var near_river := s > river.x - 45.0 and s < river.y + 25.0
		if rng.randf() < 0.75 and not near_river:
			b.xf = track.xf(s, sx)
			var cx := sx * rng.randf_range(22.0, 46.0)
			for k in 3 + rng.randi() % 2:
				_pine(b, Vector3(cx + rng.randf_range(-5.0, 5.0), 0, rng.randf_range(-5.0, 5.0)), rng.randf_range(0.9, 1.5), rng.randf_range(0.92, 1.08))
		s = s0 + rng.randf_range(10.0, 110.0)
		if rng.randf() < 0.4 and not (s > river.x - 14.0 and s < river.y + 4.0):
			b.xf = track.xf(s, sx)
			for k in 2 + rng.randi() % 2:
				_mushroom(b, Vector3(sx * (9.4 + rng.randf() * 1.6), 0, rng.randf_range(-1.4, 1.4)), rng.randf_range(0.9, 1.7))
		s = s0 + rng.randf_range(10.0, 110.0)
		if rng.randf() < 0.16 and not (s > river.x - 20.0 and s < river.y + 12.0):
			b.xf = track.xf(s, sx)
			_house(b, Vector3(sx * rng.randf_range(17.0, 24.0), 0, 0), rng.randf_range(1.3, 1.7), -sx * 0.9)


func _feature(b: RacerGeo.Batch, root: Node3D, s: float, kind: String, data: Variant) -> void:
	b.xf = track.xf(s, 0.0)
	match kind:
		"banner":
			_frame(b)
			_board(b, Vector3(0, 7.2, 0.1), Vector2(8.0, 1.8), data)
		"fork_sign":
			_frame(b)
			_board(b, Vector3(0, 7.2, 0.1), Vector2(10.0, 1.6), data)
			for q: float in [-1.0, 1.0]:
				b.add(_cone(), Transform3D(Basis(Vector3.BACK, -q * PI / 2.0).scaled_local(Vector3(1.3, 1.5, 0.12)), Vector3(q * 6.6, 7.2, 0.1)), style.emit(WHITE))
		"signpost":
			b.cyl(0.11, 2.4, Vector3(0, 1.2, 0), style.lit(WOOD_DARK), "y", 6)
			for q: float in [-1.0, 1.0]:
				b.box(Vector3(1.5, 0.5, 0.1), Vector3(q * 0.85, 2.1, 0.05), style.lit(Color(0.82, 0.62, 0.38)))
				b.add(_cone(), Transform3D(Basis(Vector3.BACK, -q * PI / 2.0).scaled_local(Vector3(0.8, 0.6, 0.1)), Vector3(q * 1.85, 2.1, 0.05)), style.lit(Color(0.82, 0.62, 0.38)))
			for k in 3:
				_mushroom(b, Vector3(-1.0 + k * 1.0, 0, -4.5 - (k % 2) * 1.2), 1.0 + k * 0.3)
		"pond": _pond(b, root, s)
		"house": _house(b, Vector3.ZERO, 2.6)
		"grove":
			for k in 4:
				_pine(b, Vector3(-5.0 + k * 3.4, 0, (k % 2) * 5.0 - 2.0), 1.1 + (k % 3) * 0.2, 1.0)
			for k in 3:
				_mushroom(b, Vector3(-2.0 + k * 2.2, 0, 9.0 + (k % 2) * 1.0), 1.4)
		"river_sign": _river_sign(b, data)
		"river": _river(b, root)
		"finish": _finish_line(b, root, s)
		"zoom": _zoom(root, s, data)


## The pond on the island, with a dock and a duck.
func _pond(b: RacerGeo.Batch, root: Node3D, s: float) -> void:
	var r := 6.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var f := track.xf(s, 0.0)
	var ps := []
	var us := []
	for k: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		ps.append(f * Vector3(k.x * r, 0.03, k.y * r))
		us.append(k * r)
	_flat_quad(st, ps, us)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = style.meadow("water", {"round_r": r})
	root.add_child(mi)
	_dock(b, 0.0, 1.2, 8.5, -1.5, 0.4, 0.4)
	_duck(b, Vector3(-3.4, 0.03, -1.0), 1.3, 2.4)


## The warning before the river: a board, white crosses over the closed lanes, a green "DOCK" arrow over the dock's lane.
func _river_sign(b: RacerGeo.Batch, dist_text: String) -> void:
	_frame(b)
	var rx: float = LANES[track.ramp_lane]
	_board(b, Vector3(0, 8.2, 0.1), Vector2(13.0, 1.1), "RIVER  %s   TAKE THE DOCK" % dist_text)
	var white := style.emit(WHITE)
	for lane in 4:
		if lane == track.ramp_lane:
			continue
		for k: float in [-1.0, 1.0]:
			b.box(Vector3(1.5, 0.26, 0.08), Vector3(LANES[lane], 6.5, 0.1), white, Basis(Vector3.BACK, k * PI / 4.0))
	_board(b, Vector3(rx, 6.6, 0.1), Vector2(3.0, 1.9), "", Color(0.2, 0.6, 0.32))
	b.label("DOCK", Vector3(rx, 7.1, 0.18), 0.6, Color(1, 1, 1))
	b.add(_cone(), Transform3D(Basis(Vector3.BACK, PI).scaled_local(Vector3(1.3, 0.9, 0.1)), Vector3(rx, 6.25, 0.18)), white)


## The river. A white picket fence closes every lane but one (the "gate"); in that lane a dock ramps up to the jump.
func _river(b: RacerGeo.Batch, root: Node3D) -> void:
	var T := RacerTrack
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := river.x
	while s < river.y - 0.01:
		var sn := minf(s + 4.0, river.y)
		_quad_s(st, s, sn, -260.0, 260.0, 0.03)
		s = sn
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = style.meadow("water", {"span": river})
	root.add_child(mi)
	var white := style.lit(WHITE)
	var rx: float = LANES[track.ramp_lane]
	for span: Array in [[-7.4, rx - 1.75], [rx + 1.75, 7.4]]:      # the fence, either side of the dock
		var w: float = float(span[1]) - float(span[0])
		if w < 0.5:
			continue
		var n := int(round(w / 0.72)) + 1
		for k in n:
			b.box(Vector3(0.34, 1.4, 0.1), Vector3(lerpf(span[0], span[1], float(k) / (n - 1)), 0.7, T.GATE), white)
		for y: float in [0.5, 1.05]:
			b.box(Vector3(w + 0.3, 0.16, 0.08), Vector3((float(span[0]) + float(span[1])) * 0.5, y, T.GATE - 0.08), white)
	_dock(b, rx, 1.55, T.RAMP_START, T.RAMP_END, 0.05, T.RAMP_H, true)
	# Rubber ducks drifting on the water (muted, so the dock stays the brightest thing).
	for d: Array in [[-6.0, -3.0, 1.3, 0.5], [0.5, -8.0, 1.0, 2.6], [11.0, -5.0, 1.1, 3.6], [-14.0, -9.0, 1.2, 4.4]]:
		_duck(b, Vector3(d[0], 0.03, d[1]), d[2], d[3])
	for k in 3:
		_mushroom(b, Vector3(-9.4 - k * 0.9, 0, T.GATE + 2.0 + k), 1.2 + k * 0.2)


## The finish: a chequered banner between two giant mushrooms, a few cats cheering.
func _finish_line(b: RacerGeo.Batch, root: Node3D, s: float) -> void:
	for q: float in [-1.0, 1.0]:
		b.cyl(0.75, 7.2, Vector3(q * 9.6, 3.6, 0), style.lit(CREAM), "y", 10)
		b.add(_dome(), Transform3D(Basis.IDENTITY.scaled(Vector3(6.0, 5.0, 6.0)), Vector3(q * 9.6, 6.6, 0)), style.lit(TERRA))
	for j in 2:
		for k in 16:
			b.box(Vector3(1.2, 0.9, 0.12), Vector3(-9.0 + k * 1.2, 5.3 + j * 0.9, 0), style.emit(Color(0.14, 0.15, 0.18) if (j + k) % 2 == 0 else WHITE))
	_house(b, Vector3(-24.0, 0, -34.0), 2.2, 0.6)
	var coats := RacerCats.COLORS
	var spots := [[-8.9, 9.0, 1, "tux"], [8.9, 7.0, 0, "calico"], [-9.1, 2.5, 2, "solid"], [9.3, 1.5, 6, "bib"]]
	for k in spots.size():
		var sp: Array = spots[k]
		var c := MowCat.new()
		c.look = RacerCats.look_for(coats[sp[2]], sp[3])
		c.with_mower = false
		c.clock = k * 1.3
		c.transform = track.xf(s - float(sp[1]), 0.0, sp[0]) * Transform3D(Basis(Vector3.UP, -signf(sp[0]) * 1.25).scaled(Vector3.ONE * 1.5), Vector3.ZERO)
		root.add_child(c)
		_cheer.append(c)


## A zoomies patch: the blossoming nip itself is drawn by the catnip strips; this adds three small sparkles over it.
func _zoom(root: Node3D, s: float, index: int) -> void:
	var p: Dictionary = pickups[index]
	var x: float = LANES[p.lane]
	var n := Node3D.new()
	n.transform = track.xf(s + ZOOM_LEN * 0.5, signf(x), x)
	root.add_child(n)
	var zc: Color = RacerStyle.pal("zoom")
	var m := style.emit(zc.lerp(Color(1, 1, 1), 0.3))
	for k in 3:
		for q: float in [-1.0, 1.0]:
			MowCat.part(n, "cone5", m, Vector3((k - 1) * 0.7, 1.05 + q * 0.09 + (k % 2) * 0.2, (k - 1) * -2.6), Vector3(0.16, 0.18, 0.16), Vector3(PI if q < 0.0 else 0.0, 0, 0))
	p.node = n if not p.taken else null
	n.visible = not p.taken


# ---------------------------------------------------------------- far hills

## Soft hills all around; the game parents this to a node that only turns with the track.
func build_skyline(parent: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 79
	var grass: Array = RacerStyle.pal("grass")
	var hor: Color = RacerStyle.pal("sky_hor")
	var count := 13
	for i in count:
		var a := TAU * i / count + rng.randf_range(-0.12, 0.12)
		var r := rng.randf_range(520.0, 760.0)
		var w := rng.randf_range(190.0, 320.0)
		var h := rng.randf_range(28.0, 56.0)
		var c := (grass[0] as Color).lerp(hor, rng.randf_range(0.5, 0.68))
		var m := MowCat.solid(c, {"amb": 0.9, "sun": 0.14, "tint": Vector3(1, 1, 1), "fog_range": Vector2(4000.0, 20000.0)})
		var mi := MeshInstance3D.new()
		mi.mesh = _dome()
		mi.material_override = m
		mi.transform = Transform3D(Basis(Vector3.UP, a).scaled(Vector3(w, h * 2.0, w * 0.8)), Vector3(sin(a) * r, -2.0, -cos(a) * r))
		parent.add_child(mi)
