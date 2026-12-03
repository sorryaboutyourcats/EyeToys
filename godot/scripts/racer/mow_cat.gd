class_name MowCat
extends Node3D
## A low-poly, faceted cat that stands upright and pushes a push mower (Lane
## Racer level 3). Everything is procedural: no assets, no skeleton.
##
##   var cat := MowCat.new()
##   cat.look = {...}                   # furr / paws / bandana / hat / mower_col, see _build()
##   add_child(cat)
##   cat.speed = 0.6                    # 0 = standing, ~0.1 stroll, 0.5 jog, 1 = frantic sprint
##   cat.advance(delta)
##
## The cat faces -Z, its feet are at y = 0 of this node, the mower is in front.
## Only `speed` drives the cycle: cadence, stride, foot lift, heel kick, forward
## lean, arm pumping, ear and tail angle are all smooth functions of it. The
## node itself never moves: the body bob is applied to the hips inside.
## Materials use the FUR shader (RacerShaders) and are shared between cats.

# ---------------------------------------------------------------- shared mesh / material helpers
static var _mc := {}
static var _mats := {}
static var shader_defaults := {}      # e.g. fog_col / tint for every material made after reset()


## Forget the shared materials (call after changing shader_defaults).
static func reset(defaults: Dictionary) -> void:
	shader_defaults = defaults
	_mats.clear()


## Turn the light with the scrolling world.
static func set_light(dir: Vector3) -> void:
	for k in _mats:
		(_mats[k] as ShaderMaterial).set_shader_parameter("light_dir", dir)


static func furr(mode: int, a: Color, b := Color(1, 1, 1), c := Color(0.1, 0.1, 0.1), o := {}) -> ShaderMaterial:
	var key := "%d%s%s%s%s" % [mode, a.to_html(), b.to_html(), c.to_html(), o]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = RacerStyle.shader("FUR")
	_mats[key] = m
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("a", a)
	m.set_shader_parameter("b", b)
	m.set_shader_parameter("c", c)
	for k in shader_defaults:
		m.set_shader_parameter(k, shader_defaults[k])
	for k in o:
		m.set_shader_parameter(k, o[k])
	return m


static func solid(c: Color, o := {}) -> ShaderMaterial:
	return furr(0, c, c, c, o)


## Turns any mesh into a flat-shaded one (own vertices per triangle, face normals)
## with a random value per face in COLOR, and optionally nudged vertices so the
## facets look a little "broken".
static func facet(src: Mesh, jitter := 0.0, seed_v := 1) -> ArrayMesh:
	var arr := src.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var ov := PackedVector3Array()
	var on := PackedVector3Array()
	var oc := PackedColorArray()
	var r := RandomNumberGenerator.new()
	for t in range(0, idx.size(), 3):
		var p: Array[Vector3] = []
		var navg := Vector3.ZERO
		for k in 3:
			var v := vs[idx[t + k]]
			navg += ns[idx[t + k]]
			if jitter > 0.0:
				r.seed = hash(Vector3i(roundi(v.x * 500.0), roundi(v.y * 500.0), roundi(v.z * 500.0))) + seed_v
				v += Vector3(r.randf() - 0.5, r.randf() - 0.5, r.randf() - 0.5) * 2.0 * jitter
			p.append(v)
		var n := (p[2] - p[0]).cross(p[1] - p[0])
		if n.length() < 1e-9:
			continue
		n = n.normalized()
		if n.dot(navg) < 0.0:
			n = -n
		r.seed = t * 7919 + seed_v * 31
		var col := Color(r.randf(), r.randf(), r.randf(), 1.0)
		for k in 3:
			ov.append(p[k])
			on.append(n)
			oc.append(col)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = ov
	out[Mesh.ARRAY_NORMAL] = on
	out[Mesh.ARRAY_COLOR] = oc
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return m


## Unit meshes (size 1, centred): blob, ball, cyl, cyl6, cone, cone5, box, torus.
static func umesh(kind: String) -> Mesh:
	if _mc.has(kind):
		return _mc[kind]
	var m: Mesh
	match kind:
		"blob":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 7
			s.rings = 3
			m = facet(s, 0.035, 3)
		"ball":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 10
			s.rings = 5
			m = facet(s)
		"dome":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 0.5
			s.is_hemisphere = true
			s.radial_segments = 9
			s.rings = 3
			m = facet(s)
		"cyl", "cyl6", "cone", "cone5":
			var c := CylinderMesh.new()
			c.top_radius = 0.0 if kind.begins_with("cone") else 0.5
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = {"cyl": 10, "cyl6": 6, "cone": 7, "cone5": 5}[kind]
			c.rings = 0
			m = facet(c)
		"torus":
			var t := TorusMesh.new()
			t.inner_radius = 0.38
			t.outer_radius = 0.5
			t.rings = 10
			t.ring_segments = 4
			m = facet(t)
		_:
			m = facet(BoxMesh.new())
	_mc[kind] = m
	return m


static func part(parent: Node3D, kind: String, mat: Material, pos := Vector3.ZERO, size := Vector3.ONE, euler := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = umesh(kind)
	mi.material_override = mat
	mi.transform = Transform3D(Basis.from_euler(euler).scaled_local(size), pos)
	parent.add_child(mi)
	return mi


## Places a unit mesh so that its Y axis runs from a to b (w = width, d = depth,
## local -Z turned towards `fwd`).
static func span(mi: Node3D, a: Vector3, b: Vector3, w: float, d: float, fwd := Vector3(0, 0, -1), over := 1.0) -> void:
	var y := b - a
	var l := maxf(y.length(), 0.001)
	y /= l
	var f := fwd - y * fwd.dot(y)
	if f.length() < 0.01:
		f = Vector3(0, 1, 0) - y * y.y
	var z := -f.normalized()
	var x := y.cross(z)
	mi.transform = Transform3D(Basis(x * w, y * l * over, z * d), (a + b) * 0.5)


static func ik(root: Vector3, target: Vector3, l1: float, l2: float, pole: Vector3) -> Array:
	var d := target - root
	var dist := clampf(d.length(), 0.02, l1 + l2 - 0.002)
	var dn := d.normalized()
	var a := (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var pp := pole - dn * pole.dot(dn)
	pp = pp.normalized() if pp.length() > 0.001 else Vector3(0, 0, -1)
	return [root + dn * a + pp * h, root + dn * dist]


# ---------------------------------------------------------------- the cat
const THIGH := 0.31
const SHIN := 0.31
const ANKLE := 0.085
const TORSO := 0.66
const UPPER := 0.28
const FORE := 0.27
const TAIL_N := 6
const TAIL_SEG := 0.2
const MOW_Z := -1.02

@export_range(0.0, 1.0) var speed := 0.0
var phase := 0.0                 # 0..1, one full stride (left + right step)
var auto := false                # advance in _process
var look := {}
var with_mower := true
var simple := false             # traffic, seen from behind: no face details
var lean_extra := 0.0            # radians, e.g. slumped over the handle
var head_drop := 0.0             # radians
var tail_droop := 0.0            # 0..1, tail hangs down (asleep)
var mow_work := 0.0              # 0..1: the mower is cutting (it rattles and bobs more)
var mower: Node3D
var head: Node3D
var clock := 0.0

var _p := {}
var _wheels: Array[Node3D] = []
var _ears: Array[Node3D] = []
var _roll := 0.0


static func cadence(s: float) -> float:
	## Strides per second (one stride = two steps).
	return smoothstep(0.0, 0.1, s) * lerpf(0.95, 3.3, pow(s, 0.9))


static func stride_len(s: float) -> float:
	return smoothstep(0.0, 0.1, s) * lerpf(0.24, 0.78, s)


static func duty_of(s: float) -> float:
	return lerpf(0.64, 0.38, smoothstep(0.3, 0.85, s))


## Ground speed (m/s) at which the feet do not slide.
static func ground_speed(s: float) -> float:
	return stride_len(s) * cadence(s) / duty_of(s)


func _ready() -> void:
	build()


## Build the parts now (otherwise it happens when the node enters the tree).
func build() -> void:
	if _p.is_empty():
		_build()
		pose()


func _process(dt: float) -> void:
	if auto:
		advance(dt)


func advance(dt: float) -> void:
	clock += dt
	phase = fposmod(phase + cadence(speed) * dt, 1.0)
	_roll += ground_speed(speed) * dt / 0.11
	pose()


func _mi(kind: String, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = umesh(kind)
	mi.material_override = mat
	(parent if parent else self).add_child(mi)
	return mi


func _build() -> void:
	var f: Dictionary = look.get("furr", {"mode": 1})
	var fa: Color = f.get("a", Color(0.9, 0.5, 0.2))
	var fb: Color = f.get("b", Color(1, 1, 1))
	var fcol: Color = f.get("c", Color(0.1, 0.1, 0.1))
	var fo := {"pscale": f.get("pscale", 1.0)}
	var body := furr(f.get("mode", 1), fa, fb, fcol, fo)
	var fo2 := fo.duplicate()
	fo2["bib"] = 1.0
	var front := furr(f.get("mode", 1), fa, fb, fcol, fo2)
	var paw_mat: Material = solid(look["paws"]) if look.has("paws") else body
	_p["pelvis"] = _mi("blob", body)
	_p["torso"] = _mi("blob", front)
	_p["chest"] = _mi("blob", front)
	_p["neck"] = _mi("blob", body)
	for sd in ["L", "R"]:
		_p["upper" + sd] = _mi("blob", body)
		_p["fore" + sd] = _mi("blob", body)
		_p["paw" + sd] = _mi("blob", paw_mat)
		_p["thigh" + sd] = _mi("blob", body)
		_p["shin" + sd] = _mi("blob", body)
		var foot := Node3D.new()
		add_child(foot)
		_p["foot" + sd] = foot
		_shoe(foot, look.get("shoes", "sneakers"), paw_mat)
	for i in TAIL_N:
		_p["tail%d" % i] = _mi("blob", body)
	# head
	head = Node3D.new()
	add_child(head)
	part(head, "blob", front, Vector3(0, 0.0, 0), Vector3(0.42, 0.35, 0.38))
	var muzzle_mat: Material = solid(look["muzzle"]) if look.has("muzzle") else body
	part(head, "blob", muzzle_mat, Vector3(0, -0.06, -0.17), Vector3(0.2, 0.15, 0.16))
	if not simple:
		part(head, "ball", solid(Color(1.0, 0.5, 0.6)), Vector3(0, -0.03, -0.25), Vector3(0.05, 0.035, 0.04))
	for q: float in [-1.0, 1.0]:
		var ear := Node3D.new()
		ear.position = Vector3(q * 0.155, 0.1, 0.03)
		head.add_child(ear)
		part(ear, "cone5", body, Vector3(0, 0.09, 0), Vector3(0.17, 0.26, 0.1), Vector3(0, 0, -q * 0.35))
		part(ear, "cone5", solid(Color(1.0, 0.6, 0.7)), Vector3(0, 0.075, -0.022), Vector3(0.1, 0.17, 0.07), Vector3(0, 0, -q * 0.35))
		_ears.append(ear)
		if simple:
			continue
		var eye_c: Color = look.get("eyes", Color(1, 1, 1))
		part(head, "ball", solid(eye_c, {"amb": 0.9}), Vector3(q * 0.095, 0.03, -0.155), Vector3(0.095, 0.1, 0.06))
		part(head, "ball", solid(Color(0.03, 0.03, 0.05)), Vector3(q * 0.1, 0.03, -0.18), Vector3(0.045, 0.06, 0.03))
	_face_gear(look.get("glasses", ""))
	_hat(look.get("hat", ""), look.get("hat_col", Color(0.85, 0.08, 0.1)), look.get("band_col", Color(0.1, 0.1, 0.12)))
	if look.has("collar"):
		_p["collar"] = _mi("cyl", solid(look["collar"]))
	if look.has("bandana"):
		_p["collar"] = _mi("cyl", solid(look["bandana"]))
		_p["kerchief"] = _mi("cone5", solid(look["bandana"]))
	# mower
	if with_mower:
		mower = Node3D.new()
		add_child(mower)
		_build_mower(look.get("mower_col", Color(0.86, 0.1, 0.08)))


func _shoe(foot: Node3D, kind: String, paw_mat: Material) -> void:
	# The foot node sits at the ankle; the ground is ANKLE below it; toes point -Z.
	if kind == "ducks":
		var y := solid(Color(1.0, 0.85, 0.1), {"amb": 0.75})
		part(foot, "ball", y, Vector3(0, 0.02, -0.03), Vector3(0.22, 0.17, 0.3))
		part(foot, "ball", y, Vector3(0, 0.13, -0.13), Vector3(0.15, 0.14, 0.15))
		part(foot, "cone5", solid(Color(1.0, 0.45, 0.05)), Vector3(0, 0.12, -0.23), Vector3(0.08, 0.08, 0.04), Vector3(-PI / 2, 0, 0))
		part(foot, "box", y, Vector3(0, 0.06, 0.13), Vector3(0.1, 0.07, 0.08), Vector3(0.5, 0, 0))
		return
	if kind == "paws":
		part(foot, "blob", paw_mat, Vector3(0, -0.005, -0.08), Vector3(0.19, 0.13, 0.34))
		return
	var cols: Array = look.get("shoe_cols", [Color(0.95, 0.95, 0.98), Color(0.1, 0.75, 0.7), Color(0.55, 0.25, 0.8)])
	var sole := solid(Color(0.97, 0.97, 0.97), {"amb": 0.8})
	var up := solid(cols[0])
	var acc := solid(cols[1])
	var acc2 := solid(cols[2])
	part(foot, "box", sole, Vector3(0, -0.045, -0.07), Vector3(0.175, 0.05, 0.4))
	part(foot, "box", up, Vector3(0, 0.02, -0.04), Vector3(0.16, 0.09, 0.32))
	part(foot, "box", acc, Vector3(0, 0.0, -0.2), Vector3(0.165, 0.07, 0.11), Vector3(0.25, 0, 0))
	part(foot, "box", acc2, Vector3(0, 0.035, 0.1), Vector3(0.168, 0.11, 0.1))
	part(foot, "box", acc, Vector3(0, 0.07, 0.02), Vector3(0.14, 0.07, 0.17))
	part(foot, "box", acc2, Vector3(0, 0.0, -0.06), Vector3(0.18, 0.035, 0.12), Vector3(0, 0, 0))


func _face_gear(kind: String) -> void:
	if kind == "round":
		var m := solid(Color(1, 1, 1), {"amb": 1.0})
		for q: float in [-1.0, 1.0]:
			part(head, "torus", m, Vector3(q * 0.095, 0.03, -0.2), Vector3(0.14, 0.03, 0.14), Vector3(PI / 2, 0, 0))
		part(head, "box", m, Vector3(0, 0.035, -0.2), Vector3(0.06, 0.012, 0.012))
		for q: float in [-1.0, 1.0]:
			part(head, "box", m, Vector3(q * 0.175, 0.04, -0.08), Vector3(0.012, 0.012, 0.24))
	elif kind == "pixel":
		var k := solid(Color(0.02, 0.02, 0.03), {"amb": 1.0})
		part(head, "box", k, Vector3(0, 0.06, -0.21), Vector3(0.44, 0.03, 0.02))
		for q: float in [-1.0, 1.0]:
			part(head, "box", k, Vector3(q * 0.1, 0.03, -0.21), Vector3(0.16, 0.06, 0.02))
			part(head, "box", k, Vector3(q * 0.09, -0.01, -0.21), Vector3(0.1, 0.03, 0.02))
			part(head, "box", solid(Color(1, 1, 1), {"amb": 1.0}), Vector3(q * 0.1 - 0.03, 0.045, -0.222), Vector3(0.03, 0.015, 0.005))
			part(head, "box", k, Vector3(q * 0.2, 0.06, -0.1), Vector3(0.015, 0.02, 0.24))


func _hat(kind: String, col: Color, band: Color) -> void:
	if kind == "":
		return
	var hat := Node3D.new()
	hat.position = Vector3(0, 0.15, 0.02)
	hat.rotation = Vector3(0.08, 0, -0.1)
	head.add_child(hat)
	var m := solid(col)
	if kind == "top":
		part(hat, "cyl", m, Vector3(0, 0.012, 0), Vector3(0.4, 0.025, 0.4))
		part(hat, "cyl", m, Vector3(0, 0.16, 0), Vector3(0.27, 0.26, 0.27))
		part(hat, "cyl", solid(band), Vector3(0, 0.055, 0), Vector3(0.285, 0.06, 0.285))
	elif kind == "striped":
		part(hat, "cyl", m, Vector3(0, 0.012, 0), Vector3(0.4, 0.025, 0.4))
		var st := furr(6, col, band, band, {"pscale": 1.2})
		part(hat, "cyl", st, Vector3(0, 0.16, 0), Vector3(0.27, 0.3, 0.27))
		part(hat, "cyl", solid(Color(1.0, 0.8, 0.1)), Vector3(0, 0.05, 0), Vector3(0.285, 0.05, 0.285))
	elif kind == "nightcap":
		part(hat, "cyl", solid(Color(1, 1, 1)), Vector3(0, 0.0, 0), Vector3(0.36, 0.07, 0.36))
		part(hat, "cone", m, Vector3(0.0, 0.14, 0.03), Vector3(0.32, 0.3, 0.32), Vector3(0.25, 0, 0))
		part(hat, "cone", m, Vector3(0.0, 0.25, 0.13), Vector3(0.16, 0.26, 0.16), Vector3(1.5, 0, 0))
		part(hat, "ball", solid(Color(1, 1, 1)), Vector3(0.0, 0.2, 0.28), Vector3(0.11, 0.11, 0.11))
	elif kind == "cap":
		part(hat, "dome", m, Vector3(0, -0.01, 0), Vector3(0.3, 0.2, 0.3))
		part(hat, "cyl", m, Vector3(0, 0.0, -0.16), Vector3(0.22, 0.02, 0.2))
	elif kind == "bowler":
		part(hat, "cyl", m, Vector3(0, 0.012, 0), Vector3(0.42, 0.03, 0.42))
		part(hat, "dome", m, Vector3(0, 0.02, 0), Vector3(0.28, 0.36, 0.28))
		part(hat, "cyl", solid(band), Vector3(0, 0.045, 0), Vector3(0.29, 0.04, 0.29))


func _build_mower(col: Color) -> void:
	var red := solid(col)
	var dark := solid(Color(0.12, 0.12, 0.14))
	var grey := solid(Color(0.6, 0.62, 0.65))
	var m := Node3D.new()
	m.name = "deck"
	mower.add_child(m)
	part(m, "box", red, Vector3(0, 0.2, 0), Vector3(0.66, 0.15, 0.78))
	part(m, "box", red, Vector3(0, 0.17, -0.42), Vector3(0.6, 0.1, 0.12), Vector3(0.5, 0, 0))
	part(m, "box", dark, Vector3(0, 0.12, 0.0), Vector3(0.7, 0.04, 0.82))
	part(m, "box", dark, Vector3(0, 0.36, -0.03), Vector3(0.32, 0.2, 0.34))
	part(m, "box", red, Vector3(0, 0.48, -0.03), Vector3(0.36, 0.06, 0.38))
	part(m, "cyl", grey, Vector3(0.0, 0.53, -0.03), Vector3(0.14, 0.05, 0.14))
	part(m, "cyl6", grey, Vector3(0.2, 0.4, -0.2), Vector3(0.06, 0.2, 0.06), Vector3(0.3, 0, 0))
	part(m, "box", dark, Vector3(0.4, 0.2, 0.1), Vector3(0.18, 0.12, 0.3), Vector3(0, 0, -0.3))      # chute
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var w := Node3D.new()
			w.position = Vector3(sx * 0.36, 0.11, sz * 0.3)
			m.add_child(w)
			part(w, "cyl", dark, Vector3.ZERO, Vector3(0.22, 0.08, 0.22), Vector3(0, 0, PI / 2))
			part(w, "cyl6", grey, Vector3(sx * 0.01, 0, 0), Vector3(0.1, 0.085, 0.1), Vector3(0, 0, PI / 2))
			part(w, "box", grey, Vector3(sx * 0.03, 0, 0), Vector3(0.03, 0.17, 0.03))
			_wheels.append(w)
		# handle: from the back of the deck up to the grip bar
		var rod := MeshInstance3D.new()
		rod.mesh = umesh("cyl6")
		rod.material_override = red
		m.add_child(rod)
		span(rod, Vector3(sx * 0.27, 0.24, 0.36), Vector3(sx * 0.24, 1.0, 0.62), 0.04, 0.04)
	part(m, "cyl6", dark, Vector3(0, 1.0, 0.62), Vector3(0.05, 0.56, 0.05), Vector3(0, 0, PI / 2))
	part(m, "cyl6", red, Vector3(0, 0.62, 0.49), Vector3(0.03, 0.5, 0.03), Vector3(0, 0, PI / 2))


func pose() -> void:
	var s := clampf(speed, 0.0, 1.0)
	var amp := smoothstep(0.0, 0.1, s)
	var run := smoothstep(0.3, 0.85, s)
	var p := phase
	var lean := deg_to_rad(lerpf(3.0, 31.0, smoothstep(0.05, 1.0, s))) + lean_extra
	var duty := duty_of(s)
	var stride := stride_len(s)
	var lift := lerpf(0.05, 0.15, s) * amp
	var kick := 0.2 * run
	var toe := deg_to_rad(lerpf(14.0, 50.0, s)) * amp
	var heel := deg_to_rad(lerpf(10.0, 4.0, s)) * amp
	# Small on purpose: the game camera follows this cat.
	var bob := amp * lerpf(0.012, 0.028, s) * -cos(2.0 * TAU * (p - 0.12 * run))
	var breathe := (1.0 - amp) * 0.006 * sin(clock * 2.0)
	var hz := 0.05 + 0.27 * smoothstep(0.05, 1.0, s) + lean_extra * 0.5
	var H := Vector3(amp * 0.02 * (1.0 - run) * sin(TAU * p), 0.635 - 0.06 * run - 0.01 * amp + bob + breathe, hz)
	var up := Vector3(0, cos(lean), -sin(lean))
	var fw := Vector3(0, -sin(lean), -cos(lean))
	var C := H + up * TORSO
	var tw := amp * lerpf(0.12, 0.3, s) * cos(TAU * p)
	var rt := Vector3(cos(tw), 0, -sin(tw))
	var hrt := Vector3(cos(-tw * 0.6), 0, -sin(-tw * 0.6))

	span(_p["pelvis"], H - up * 0.15, H + up * 0.16, 0.39, 0.34, fw)
	span(_p["torso"], H - up * 0.02, C + up * 0.02, 0.33, 0.29, fw)
	span(_p["chest"], C - up * 0.2, C + up * 0.1, 0.41, 0.33, fw)

	# mower: rattles a little with every step
	var grip_l := Vector3(-0.19, 1.0, MOW_Z + 0.62)
	var grip_r := Vector3(0.19, 1.0, MOW_Z + 0.62)
	if mower:
		var shake := amp * run * 0.012 * sin(2.0 * TAU * p + 1.0)
		mower.position = Vector3(0, 0, MOW_Z + amp * lerpf(0.006, 0.02, s) * sin(2.0 * TAU * p))
		mower.rotation = Vector3(shake * 2.0, 0, shake)
		if mow_work > 0.0:
			mower.position.y = mow_work * 0.014 * (1.0 + sin(clock * 41.0))
			mower.rotation += Vector3(0.03 * sin(clock * 29.0), 0, 0.022 * sin(clock * 37.0)) * mow_work
		grip_l = mower.transform * Vector3(-0.19, 1.0, 0.62)
		grip_r = mower.transform * Vector3(0.19, 1.0, 0.62)
		for w in _wheels:
			w.rotation.x = -_roll
	else:
		# no mower (spectators): paws in the air, waving
		grip_l = C + Vector3(-0.34, 0.3 + 0.1 * sin(clock * 6.0), -0.12)
		grip_r = C + Vector3(0.34, 0.3 + 0.1 * sin(clock * 6.0 + 2.0), -0.12)

	# arms: paws stay on the handle, shoulders twist, elbows pump
	for i in 2:
		var q := -1.0 if i == 0 else 1.0
		var sd := "L" if i == 0 else "R"
		var sh := C + rt * (q * 0.17) - up * 0.06
		var grip := grip_l if i == 0 else grip_r
		var pump := amp * lerpf(0.15, 0.45, s) * sin(TAU * p + (0.0 if i == 0 else PI))
		var res := ik(sh, grip + Vector3(0, 0.03, 0.02), UPPER, FORE, Vector3(q * (0.75 + pump), -0.7 + pump * 0.5, 0.45))
		span(_p["upper" + sd], sh, res[0], 0.155, 0.155, fw, 1.15)
		span(_p["fore" + sd], res[0], res[1], 0.13, 0.13, fw, 1.12)
		(_p["paw" + sd] as Node3D).transform = Transform3D(Basis().scaled(Vector3(0.18, 0.15, 0.2)), res[1] + Vector3(0, 0.01, -0.02))

	# legs: each foot follows a stance (on the ground, moving back) and a swing path
	var cz := hz - 0.1 * run
	for i in 2:
		var q := -1.0 if i == 0 else 1.0
		var sd := "L" if i == 0 else "R"
		var ph := fposmod(p + (0.0 if i == 0 else 0.5), 1.0)
		var fz := 0.0
		var fy := 0.0
		var pitch := 0.0
		if ph < duty:
			var u := ph / duty
			fz = lerpf(-0.5, 0.5, u) * stride
			pitch = heel * maxf(0.0, 1.0 - u / 0.2) - toe * smoothstep(0.6, 1.0, u)
		else:
			var u := (ph - duty) / (1.0 - duty)
			fz = lerpf(0.5, -0.5, smoothstep(0.0, 1.0, u)) * stride
			fy = lift * sin(PI * u) + kick * sin(PI * u) * (1.0 - u) * 2.0
			pitch = lerpf(-toe, heel, smoothstep(0.1, 1.0, u)) - run * 0.5 * sin(PI * u) * (1.0 - u)
		var hip := H + hrt * (q * 0.11) - up * 0.04
		var ankle := Vector3(q * lerpf(0.12, 0.08, run), ANKLE + fy + 0.2 * sin(maxf(-pitch, 0.0)), cz + fz)
		var res := ik(hip, ankle, THIGH, SHIN, Vector3(q * 0.15, 0.1, -1.0))
		span(_p["thigh" + sd], hip, res[0], 0.22, 0.22, fw, 1.18)
		span(_p["shin" + sd], res[0], res[1], 0.155, 0.155, fw, 1.15)
		(_p["foot" + sd] as Node3D).transform = Transform3D(Basis(Vector3.RIGHT, pitch).scaled(Vector3(1.25, 1.2, 1.2)), res[1])

	# head: stays level-ish, ears go back when fast
	var hl := lean * 0.3 + head_drop + amp * 0.03 * sin(2.0 * TAU * p)
	var hb := Basis(Vector3.UP, -tw * 0.3) * Basis(Vector3.RIGHT, -hl)
	var hpos := C + up * 0.15 + hb.y * 0.2 + fw * 0.03
	head.transform = Transform3D(hb.scaled(Vector3(1.22, 1.22, 1.22)), hpos)
	span(_p["neck"], C, hpos, 0.21, 0.21, fw)
	if _p.has("collar"):
		span(_p["collar"], C + up * 0.09, C + up * 0.13, 0.26, 0.24, fw)
	if _p.has("kerchief"):
		span(_p["kerchief"], C + up * 0.12 + fw * -0.16, C - up * 0.2 + fw * -0.19, 0.36, 0.06, fw)
	for i in _ears.size():
		_ears[i].rotation.x = run * 0.7 + amp * 0.06 * sin(2.0 * TAU * p + i)

	# tail: tall and upright at a walk, streaming back at a sprint
	var back := smoothstep(0.2, 0.95, s)
	var tp := H - fw * 0.12 - up * 0.02
	for i in TAIL_N:
		var t := float(i) / float(TAIL_N - 1)
		var a_walk := deg_to_rad(6.0 - 14.0 * t + 55.0 * smoothstep(0.6, 1.0, t)) + 0.1 * sin(TAU * p - i * 0.8) * amp + (1.0 - amp) * 0.06 * sin(clock * 1.7 - i * 0.6)
		var a_run := deg_to_rad(86.0 - 10.0 * t) + 0.16 * sin(2.0 * TAU * p - i * 1.1) * t
		var ang := lerpf(a_walk, a_run, back)
		ang = lerpf(ang, deg_to_rad(125.0 + 40.0 * t), tail_droop)
		var sx := 0.2 * sin(TAU * p - i * 0.7) * amp * t * (1.0 - 0.4 * back)
		var nxt := tp + Vector3(sx, cos(ang), sin(ang)).normalized() * TAIL_SEG
		var w := lerpf(0.14, 0.085, t)
		span(_p["tail%d" % i], tp, nxt, w, w, Vector3(0, 0, -1), 1.25)
		tp = nxt
