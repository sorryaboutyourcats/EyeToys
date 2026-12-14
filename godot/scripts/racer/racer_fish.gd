class_name RacerFish
extends RefCounted
## Level 2 (Koi River): the player's koi and the river traffic. Same interface
## as RacerCars. Everything faces -Z with the origin on the water under its
## centre. Fish are lofted bodies with flat fins; they sway in the INK_FISH
## vertex shader.

const KINDS := ["carp", "small", "gold", "turtle", "pads", "catfish"]
## Same lengths as the city's sedan / hatch / taxi / van / truck / bus, so the traffic rules feel the same.
const LENGTH := {"carp": 4.5, "small": 3.9, "gold": 4.5, "turtle": 5.0, "pads": 7.4, "catfish": 11.0, "player": 4.5}
const COLORS := [Color(0.42, 0.43, 0.46), Color(0.30, 0.31, 0.34), Color(0.52, 0.52, 0.54), Color(0.36, 0.38, 0.44),
	Color(0.46, 0.44, 0.42), Color(0.26, 0.27, 0.3), Color(0.56, 0.57, 0.6), Color(0.38, 0.36, 0.36)]
const GOLD := Color(0.86, 0.66, 0.3)
const BUS_COLORS := [Color(0.2, 0.2, 0.23), Color(0.26, 0.24, 0.24), Color(0.22, 0.25, 0.28)]
const BUS_ROUTES := [""]
const TRUCK_LOGOS := [""]
const VERMILION := Color(0.82, 0.2, 0.1)


## Final colour and text for a kind, from the values the game drew.
static func dress(kind: String, col: Color, bus_col: Color, _route: String, _logo: String) -> Array:
	match kind:
		"gold": return [GOLD, ""]
		"catfish": return [bus_col, ""]
	return [col, ""]


## A fish mesh along Z. o: head (0..1 how blunt / wide the head is), tail (tail fan size), barbels.
static func _fish_mesh(key: String, length: float, width: float, height: float, o := {}) -> ArrayMesh:
	if RacerGeo._cache.has(key):
		return RacerGeo._cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var blunt: float = o.get("head", 0.0)
	var ts := [0.0, 0.04, 0.12, 0.25, 0.4, 0.55, 0.7, 0.82, 0.9, 0.955]
	var ws := [lerpf(0.12, 0.5, blunt), lerpf(0.5, 0.85, blunt), lerpf(0.82, 1.0, blunt), 1.0, 0.96, 0.8, 0.56, 0.34, 0.2, 0.11]
	var hs := [0.16, 0.52, 0.85, 1.0, 0.96, 0.82, 0.62, 0.44, 0.32, 0.24]
	var segs := 12
	var hl := length * 0.5
	var point := func(i: int, s: int) -> Array:
		var a := TAU * s / segs
		var w: float = ws[i] * width * 0.5
		var h: float = hs[i] * height * 0.5
		var z: float = -hl + float(ts[i]) * length
		return [Vector3(cos(a) * w, height * 0.5 + sin(a) * h, z), Vector3(cos(a) * h, sin(a) * w, 0).normalized(), Vector2(float(s) / segs, ts[i])]
	for i in ts.size() - 1:
		for s in segs:
			for v in [[i, s], [i, s + 1], [i + 1, s + 1], [i, s], [i + 1, s + 1], [i + 1, s]]:
				var pv: Array = point.call(v[0], v[1])
				st.set_normal(pv[1])
				st.set_uv(pv[2])
				st.add_vertex(pv[0])
	# Fins: flat, UV.x = 2 marks them, UV.y runs across for the rays.
	var fin := func(pts: Array, n: Vector3) -> void:
		for k in range(1, pts.size() - 1):
			for j in [0, k, k + 1]:
				var p: Vector3 = pts[j]
				st.set_normal(n)
				st.set_uv(Vector2(2.0, float(j) / (pts.size() - 1)))
				st.add_vertex(p)
	var tz := -hl + 0.93 * length
	var tl: float = length * 0.24 * float(o.get("tail", 1.0))
	var tw: float = width * 0.62 * float(o.get("tail", 1.0))
	var ty := height * 0.5
	# Tail: a wide forked fan, tips lifted so it reads from behind.
	fin.call([Vector3(0, ty, tz), Vector3(-tw * 0.55, ty + 0.1, tz + tl * 0.45), Vector3(-tw, ty + 0.3, tz + tl), Vector3(-tw * 0.45, ty + 0.16, tz + tl * 0.8), Vector3(0, ty, tz + tl * 0.5)], Vector3.UP)
	fin.call([Vector3(0, ty, tz), Vector3(0, ty, tz + tl * 0.5), Vector3(tw * 0.45, ty + 0.16, tz + tl * 0.8), Vector3(tw, ty + 0.3, tz + tl), Vector3(tw * 0.55, ty + 0.1, tz + tl * 0.45)], Vector3.UP)
	for q: float in [-1.0, 1.0]:
		# Pectoral fins: big fans, the "wings" of the silhouette.
		var pz := -hl + 0.2 * length
		var px := q * width * 0.42
		var pw: float = width * 0.75 * float(o.get("pect", 1.0))
		var pl: float = length * 0.2 * float(o.get("pect", 1.0))
		fin.call([Vector3(px, height * 0.34, pz), Vector3(px + q * pw * 0.8, height * 0.3, pz + pl * 0.15), Vector3(px + q * pw, height * 0.28, pz + pl * 0.6),
			Vector3(px + q * pw * 0.6, height * 0.28, pz + pl), Vector3(q * width * 0.36, height * 0.34, pz + pl * 0.55)], Vector3.UP)
		# Ventral fins: small.
		var vz := -hl + 0.56 * length
		fin.call([Vector3(q * width * 0.3, height * 0.3, vz), Vector3(q * width * 0.72, height * 0.26, vz + length * 0.06), Vector3(q * width * 0.55, height * 0.26, vz + length * 0.13), Vector3(q * width * 0.22, height * 0.3, vz + length * 0.09)], Vector3.UP)
		if o.get("barbels", false):
			var bz := -hl + 0.03 * length
			fin.call([Vector3(q * width * 0.25, height * 0.35, bz), Vector3(q * width * 1.1, height * 0.3, bz - length * 0.05), Vector3(q * width * 1.25, height * 0.3, bz + length * 0.04), Vector3(q * width * 0.3, height * 0.35, bz + 0.12)], Vector3.UP)
	# Dorsal fin: a low sail along the back.
	var d0 := -hl + 0.32 * length
	var d1 := -hl + 0.64 * length
	fin.call([Vector3(0, height * 0.97, d0), Vector3(0, height * 1.28, d0 + (d1 - d0) * 0.3), Vector3(0, height * 1.18, d1), Vector3(0, height * 0.86, d1 + length * 0.04)], Vector3.RIGHT)
	var m := RacerGeo.commit_mesh(st)
	RacerGeo._cache[key] = m
	return m


static func _eyes(b: RacerGeo.Batch, length: float, width: float, height: float) -> void:
	var dark := b.style.lit(Color(0.05, 0.05, 0.06))
	for q: float in [-1.0, 1.0]:
		b.add(RacerGeo.sphere(0.09), Transform3D(Basis.IDENTITY, Vector3(q * width * 0.3, height * 0.66, -length * 0.5 + length * 0.1)), dark)


## The player's koi: white with vermilion patches (kohaku). Returns the same
## dictionary as RacerCars.player, plus "mat" (its sway is driven by animate())
## and "cool" (the material of the leap's recharge ring).
static func player(style: RacerStyle) -> Dictionary:
	var root := Node3D.new()
	var body := Node3D.new()
	root.add_child(body)
	# Longer and flatter than a real koi, with butterfly-koi fins: from 10 m behind
	# and above, only width, fins and the S-curve of the body survive the foreshortening.
	var length := 6.4
	var width := 1.7
	var height := 0.85
	var mat := style.fish(Color(1, 1, 1), VERMILION, length * 0.5, {"patches": 1.0, "bright": 1.22, "rate": 0.0, "unique": true, "amp": 0.3})
	var b := RacerGeo.Batch.new(style)
	b.add(_fish_mesh("koi_player", length, width, height, {"tail": 1.5, "pect": 1.35}), Transform3D(Basis.IDENTITY, Vector3(0, 0.12, 0)), mat)
	b.xf = Transform3D(Basis.IDENTITY, Vector3(0, 0.12, 0))
	_eyes(b, length, width, height)
	b.build(body)
	# Braking: a ring of indigo spreads around the koi.
	var brake := Node3D.new()
	root.add_child(brake)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.9
	ring.outer_radius = 1.0
	ring.rings = 40
	ring.ring_segments = 4
	var bm := MeshInstance3D.new()
	bm.mesh = ring
	bm.scale = Vector3(2.3, 0.03, 3.4)
	bm.position = Vector3(0, 0.05, 0)
	bm.material_override = style.emit(Color(0.2, 0.28, 0.62))
	brake.add_child(bm)
	brake.visible = false
	# On the water (they stay there when the koi leaps): its shadow and the bow ripples.
	var fx: Array = []
	var sh := MeshInstance3D.new()
	sh.mesh = RacerGeo.sphere(1.0)
	sh.scale = Vector3(1.1, 0.01, 3.5)
	sh.position = Vector3(0.45, 0.03, 0.5)
	sh.material_override = style.lit(Color(0.62, 0.63, 0.67), 0.0)
	root.add_child(sh)
	for k in 2:
		var rp := MeshInstance3D.new()
		rp.mesh = ring
		rp.scale = Vector3(1.5 + k * 1.0, 0.02, 0.9 + k * 0.55)
		rp.position = Vector3(0, 0.03, -3.6 - k * 0.3)
		rp.material_override = style.lit(Color(0.45 + k * 0.14, 0.46 + k * 0.14, 0.52 + k * 0.12), 0.0)
		root.add_child(rp)
		fx.append(rp)
	# The leap's recharge ring, on the water around the koi (the game sets its `fill`).
	var cool := style.cool_ring()
	var cq := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, 1)
	cq.mesh = pm
	cq.scale = Vector3(5.8, 1.0, 8.6)
	cq.position = Vector3(0, 0.035, 0)
	cq.material_override = cool
	cq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(cq)
	# "water_fx" stay on the water while the koi is in the air (its shadow shows how high it is).
	return {"root": root, "body": body, "mirror": null, "brake": brake, "ground_fx": fx, "water_fx": [sh, cq], "mat": mat, "phase": 0.0, "cool": cool}


## Called every frame: the body and tail sway faster (and a little wider) the faster the koi swims.
static func animate(p: Dictionary, delta: float, speed: float, _braking: bool) -> void:
	p.phase = fmod(float(p.phase) + delta * (2.2 + speed * 0.2), TAU * 16.0)
	var m: ShaderMaterial = p.mat
	m.set_shader_parameter("phase", p.phase)
	m.set_shader_parameter("amp", 0.26 + 0.34 * clampf(speed / 90.0, 0.0, 1.0))


static func vehicle_parts(style: RacerStyle, kind: String, col: Color, brake := false, text := "") -> Dictionary:
	var key := "F%s%s" % [kind, col.to_html()]
	if style.cache.has(key):
		return style.cache[key]
	var b := RacerGeo.Batch.new(style)
	var length: float = LENGTH[kind]
	var up := Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 0))
	match kind:
		"turtle":
			var shell := style.lit(col.darkened(0.25), 0.0)
			var skin := style.lit(col.lightened(0.15), 0.0)
			b.add(RacerGeo.sphere(1.0, 0.5), Transform3D(Basis.IDENTITY.scaled(Vector3(1.45, 1.5, 1.9)), Vector3(0, 0.5, 0.2)), shell)
			b.add(RacerGeo.sphere(1.0, 0.25), Transform3D(Basis.IDENTITY.scaled(Vector3(1.6, 1.0, 2.05)), Vector3(0, 0.3, 0.2)), style.lit(col.lightened(0.35), 0.0))
			b.add(RacerGeo.sphere(0.42), Transform3D(Basis.IDENTITY, Vector3(0, 0.45, -2.05)), skin)
			for q: float in [-1.0, 1.0]:
				b.box(Vector3(1.3, 0.12, 0.6), Vector3(q * 1.75, 0.25, -0.9), skin, Basis(Vector3.UP, q * 0.5))
				b.box(Vector3(0.9, 0.12, 0.5), Vector3(q * 1.5, 0.25, 1.6), skin, Basis(Vector3.UP, -q * 0.6))
				b.add(RacerGeo.sphere(0.07), Transform3D(Basis.IDENTITY, Vector3(q * 0.3, 0.6, -2.3)), style.lit(Color(0.05, 0.05, 0.06)))
		"pads":
			# A raft of lily pads with a lotus: long, flat, slow.
			var r := RandomNumberGenerator.new()
			r.seed = hash(key)
			for k in 7:
				var rad := r.randf_range(0.85, 1.35)
				var p := Vector3(r.randf_range(-0.7, 0.7), 0.06, -3.0 + k * 1.0)
				b.cyl(rad, 0.06, p, style.lit(col.lerp(Color(0.4, 0.5, 0.42), 0.5), 0.0), "y", 12)
				b.cyl(rad * 0.5, 0.07, p + Vector3(rad * 0.15, 0.01, 0), style.lit(col.lerp(Color(0.3, 0.4, 0.34), 0.5), 0.0), "y", 10)
			for k in 2:
				var lp := Vector3(-0.4 + k * 0.9, 0.3, -1.6 + k * 3.0)
				b.add(RacerGeo.sphere(0.42, 0.7), Transform3D(Basis.IDENTITY, lp), style.emit(Color(0.9, 0.55, 0.62)))
				b.add(RacerGeo.sphere(0.2), Transform3D(Basis.IDENTITY, lp + Vector3(0, 0.22, 0)), style.emit(Color(0.92, 0.8, 0.4)))
		"catfish":
			b.add(_fish_mesh("catfish", length, 2.3, 1.15, {"head": 1.0, "tail": 0.7, "barbels": true}), up, style.fish(col, col.darkened(0.5), length * 0.5, {"amp": 0.42, "rate": 2.2, "seed": 3.0}))
			b.xf = up
			_eyes(b, length, 2.3, 1.15)
		"small":
			b.add(_fish_mesh("carp_small", length, 1.15, 0.8), up, style.fish(col, col.darkened(0.5), length * 0.5, {"amp": 0.32, "rate": 6.0, "seed": 1.0}))
			b.xf = up
			_eyes(b, length, 1.15, 0.8)
		"gold":
			b.add(_fish_mesh("carp", length, 1.4, 0.95), up, style.fish(col, Color(0.6, 0.36, 0.14), length * 0.5, {"amp": 0.36, "rate": 4.6, "seed": 2.0, "bright": 1.1}))
			b.xf = up
			_eyes(b, length, 1.4, 0.95)
		_:
			b.add(_fish_mesh("carp", length, 1.4, 0.95), up, style.fish(col, col.darkened(0.55), length * 0.5, {"amp": 0.36, "rate": 4.2, "seed": 0.0}))
			b.xf = up
			_eyes(b, length, 1.4, 0.95)
	# Its shadow on the water.
	b.xf = Transform3D.IDENTITY
	b.add(RacerGeo.sphere(1.0), Transform3D(Basis.IDENTITY.scaled(Vector3(0.75 if kind != "catfish" else 1.2, 0.01, length * 0.5)), Vector3(0.4, 0.02, 0.4)), style.lit(Color(0.66, 0.67, 0.7), 0.0))
	var p := b.parts()
	style.cache[key] = p
	return p


## A traffic fish as a node. Meta "blinkers": two vermilion ticks that flash on the side it is moving to.
static func traffic(style: RacerStyle, kind: String, col: Color, brake := false, text := "") -> Node3D:
	var root := Node3D.new()
	RacerGeo.instance_parts(vehicle_parts(style, kind, col, brake, text), root, style)
	var bl: Array = []
	var length: float = LENGTH[kind]
	for sx: float in [-1.0, 1.0]:
		var m := MeshInstance3D.new()
		m.mesh = RacerGeo.box(Vector3(0.9, 0.06, 0.2))
		m.material_override = style.emit(VERMILION)
		m.position = Vector3(sx * 1.6, 0.08, -length * 0.2)
		m.rotation.y = -sx * 0.7
		m.visible = false
		root.add_child(m)
		bl.append(m)
	root.set_meta("blinkers", bl)
	return root


## Level 2 has no horn any more (the left wink is the leap), so no fish is ever marked.
static func mark_honkable(_node: Node3D, _kind: String, _style: RacerStyle) -> void:
	pass
