class_name RacerGeo
extends RefCounted
## Mesh helpers for Lane Racer. Every source mesh has the same format (position,
## flat normal, UV in metres), so Batch can merge hundreds of parts into one
## mesh with one surface per material (few draw calls, no node per box).

static var _cache := {}
static var _cpu := {}          # cached primitive Mesh -> Array of [verts, norms, uvs]
static var prof: Array = []      # dev: notes about heavy work done this frame (see lane_racer.gd tick)


static func _extract_surface(arr: Array) -> Array:
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var uvs: Variant = arr[Mesh.ARRAY_TEX_UV]
	var uv_arr := PackedVector2Array()
	if uvs is PackedVector2Array and (uvs as PackedVector2Array).size() == verts.size():
		uv_arr = uvs
	else:
		uv_arr.resize(verts.size())
	return [verts, norms, uv_arr]


## Commit a SurfaceTool into an ArrayMesh while keeping its CPU vertex/normal/UV arrays
## in `_cpu`, so Batch.flush() never triggers GPU readbacks via SurfaceTool.append_from().
static func commit_mesh(st: SurfaceTool) -> ArrayMesh:
	var arr := st.commit_to_arrays()
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_cpu[m] = [_extract_surface(arr)]
	return m


static func _cpu_surface(mesh: Mesh, surface: int) -> Array:
	if not _cpu.has(mesh):
		var surfs: Array = []
		for si in mesh.get_surface_count():
			surfs.append(_extract_surface(mesh.surface_get_arrays(si)))
		_cpu[mesh] = surfs
	return (_cpu[mesh] as Array)[surface]


static func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
		ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO, ud := Vector2.ZERO) -> void:
	var t := (c - a).cross(b - a)
	if t.length_squared() < 1e-12:
		t = (d - a).cross(c - a)
	var vs := [a, b, c, a, c, d]
	var us := [ua, ub, uc, ua, uc, ud]
	if t.dot(n) < 0.0:
		vs = [a, c, b, a, d, c]
		us = [ua, uc, ub, ua, ud, uc]
	for i in 6:
		st.set_normal(n)
		st.set_uv(us[i])
		st.add_vertex(vs[i])


## Quad whose normal points away from `center`.
static func oquad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, center: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		n = (c - a).cross(d - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	if n.dot((a + b + c + d) * 0.25 - center) < 0.0:
		n = -n
	quad(st, a, b, c, d, n)


## Box with UVs in metres on every face (textures and window grids tile evenly).
static func box(size: Vector3) -> ArrayMesh:
	var key := "box%s" % size
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := size * 0.5
	var faces := [[Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.LEFT, Vector3.BACK, Vector3.UP],
		[Vector3.BACK, Vector3.RIGHT, Vector3.UP], [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP],
		[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.DOWN, Vector3.RIGHT, Vector3.BACK]]
	for f in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var hn: float = absf(n.dot(h))
		var hu: float = absf(u.dot(h))
		var hv: float = absf(v.dot(h))
		var c := n * hn
		quad(st, c - u * hu + v * hv, c + u * hu + v * hv, c + u * hu - v * hv, c - u * hu - v * hv, n,
			Vector2(0, 0), Vector2(2 * hu, 0), Vector2(2 * hu, 2 * hv), Vector2(0, 2 * hv))
	var m := commit_mesh(st)
	_cache[key] = m
	return m


## Flat-shaded cylinder along +Y.
static func cyl(radius: float, length: float, segs := 10) -> ArrayMesh:
	var key := "cyl%.3f_%.3f_%d" % [radius, length, segs]
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := length * 0.5
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var p0 := Vector3(cos(a0) * radius, 0, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, 0, sin(a1) * radius)
		var n := ((p0 + p1) * 0.5).normalized()
		quad(st, p0 + Vector3(0, h, 0), p1 + Vector3(0, h, 0), p1 - Vector3(0, h, 0), p0 - Vector3(0, h, 0), n)
		quad(st, Vector3(0, h, 0), p0 + Vector3(0, h, 0), p1 + Vector3(0, h, 0), p1 + Vector3(0, h, 0), Vector3.UP)
		quad(st, Vector3(0, -h, 0), p0 - Vector3(0, h, 0), p1 - Vector3(0, h, 0), p1 - Vector3(0, h, 0), Vector3.DOWN)
	var m := commit_mesh(st)
	_cache[key] = m
	return m


## Low-poly faceted ball (8 x 4), optionally squashed in Y.
static func sphere(radius: float, squash := 1.0) -> ArrayMesh:
	var key := "sph%.3f_%.2f" % [radius, squash]
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 4
	var segs := 8
	for r in rings:
		var t0 := PI * r / rings
		var t1 := PI * (r + 1) / rings
		for i in segs:
			var a0 := TAU * i / segs
			var a1 := TAU * (i + 1) / segs
			var p := [Vector3(sin(t0) * cos(a0), cos(t0) * squash, sin(t0) * sin(a0)) * radius,
				Vector3(sin(t0) * cos(a1), cos(t0) * squash, sin(t0) * sin(a1)) * radius,
				Vector3(sin(t1) * cos(a1), cos(t1) * squash, sin(t1) * sin(a1)) * radius,
				Vector3(sin(t1) * cos(a0), cos(t1) * squash, sin(t1) * sin(a0)) * radius]
			oquad(st, p[0], p[1], p[2], p[3], Vector3.ZERO)
	var m := commit_mesh(st)
	_cache[key] = m
	return m


## Car cross-section: bottom, belt line and top half-widths / heights.
static func ring(yb: float, ym: float, yt: float, wb: float, wm: float, wt: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(-wb, yb), Vector2(-wm, ym), Vector2(-wt, yt), Vector2(wt, yt), Vector2(wm, ym), Vector2(wb, yb)])


## Skin a list of [z, ring] cross-sections into a flat-shaded shell. `key` caches it.
static func loft(key: String, stations: Array) -> ArrayMesh:
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	var center := Vector3.ZERO
	var count := 0
	for s in stations:
		var z: float = s[0]
		var r: PackedVector2Array = s[1]
		var pts := PackedVector3Array()
		for p in r:
			pts.append(Vector3(p.x, p.y, z))
			center += Vector3(p.x, p.y, z)
			count += 1
		rings.append(pts)
	center /= float(count)
	for i in rings.size() - 1:
		var a: PackedVector3Array = rings[i]
		var b: PackedVector3Array = rings[i + 1]
		var n := a.size()
		for j in n:
			oquad(st, a[j], a[(j + 1) % n], b[(j + 1) % n], b[j], center)
	for e in [0, rings.size() - 1]:
		var rr: PackedVector3Array = rings[e]
		var cc := Vector3.ZERO
		for p in rr:
			cc += p
		cc /= float(rr.size())
		for j in rr.size():
			oquad(st, cc, rr[j], rr[(j + 1) % rr.size()], rr[(j + 1) % rr.size()], center)
	var m := commit_mesh(st)
	_cache[key] = m
	return m


const FLIP_Y := Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1)), Vector3.ZERO)


## Collects parts and builds one MeshInstance3D (one surface per material).
## In the rain style, emissive parts are also written to a second, mirrored
## mesh under the road (the reflection). Halos become one billboard MultiMesh.
class Batch:
	var style: RacerStyle
	var xf := Transform3D.IDENTITY     # parts are placed relative to this
	var _tools := {}                   # Material -> [PackedVector3Array verts, norms, PackedVector2Array uvs]
	var _mirror := {}                  # Material -> [verts, norms, uvs]
	var _halos: Array = []             # [position, color, size]
	var _labels: Array = []            # [text, transform, height, color, outline, line spacing]
	var _ops: Array = []               # parts noted by add(): [tools_dict, material, cpu_surface, transform]
	var _next := 0

	func _init(p_style: RacerStyle) -> void:
		style = p_style

	func _buf(d: Dictionary, mat: Material) -> Array:
		if not d.has(mat):
			d[mat] = [PackedVector3Array(), PackedVector3Array(), PackedVector2Array()]
		return d[mat]

	## Parts are only noted here; the CPU merging happens in flush(), which a
	## builder can call a little at a time, over several frames. The order is kept, so the mesh is the same.
	func add(mesh: Mesh, local: Transform3D, mat: Material) -> void:
		var t := xf * local
		var surf := RacerGeo._cpu_surface(mesh, 0)
		_ops.append([_tools, mat, surf, t])
		if style.reflects(mat):
			_ops.append([_mirror, style.mirror_of(mat), surf, RacerGeo.FLIP_Y * t])

	static func _xform_normals(b: Basis, src_n: PackedVector3Array) -> PackedVector3Array:
		if absf(b.determinant()) < 1e-8:
			return src_n
		if b.is_conformal():
			var s2 := b.x.length_squared()
			if absf(s2 - 1.0) < 1e-4:
				return Transform3D(b, Vector3.ZERO) * src_n
			return Transform3D(b * (1.0 / sqrt(s2)), Vector3.ZERO) * src_n
		var tn: PackedVector3Array = Transform3D(b.inverse().transposed(), Vector3.ZERO) * src_n
		for i in tn.size():
			var v := tn[i]
			var ls := v.length_squared()
			if ls > 1e-12:
				tn[i] = v / sqrt(ls)
		return tn

	## Copy up to `count` noted parts into the merged buffers on CPU. Returns how many are still waiting.
	func flush(count := 1 << 30) -> int:
		var end := mini(_ops.size(), _next + count)
		while _next < end:
			var o: Array = _ops[_next]
			var dst := _buf(o[0], o[1])
			var src: Array = o[2]
			var t: Transform3D = o[3]
			var tv: PackedVector3Array = t * (src[0] as PackedVector3Array)
			var tn := _xform_normals(t.basis, src[1])
			var v: PackedVector3Array = dst[0]
			var n: PackedVector3Array = dst[1]
			var u: PackedVector2Array = dst[2]
			dst[0] = null
			dst[1] = null
			dst[2] = null
			v.append_array(tv)
			n.append_array(tn)
			u.append_array(src[2] as PackedVector2Array)
			dst[0] = v
			dst[1] = n
			dst[2] = u
			_next += 1
		if _next >= _ops.size():
			_ops.clear()
			_next = 0
		return _ops.size() - _next

	func box(size: Vector3, pos: Vector3, mat: Material, rot := Basis.IDENTITY) -> void:
		add(RacerGeo.box(size), Transform3D(rot, pos), mat)

	## axis: "x", "y" or "z".
	func cyl(radius: float, length: float, pos: Vector3, mat: Material, axis := "x", segs := 10) -> void:
		var rot := Basis.IDENTITY
		if axis == "x":
			rot = Basis(Vector3.BACK, PI / 2)
		elif axis == "z":
			rot = Basis(Vector3.RIGHT, PI / 2)
		add(RacerGeo.cyl(radius, length, segs), Transform3D(rot, pos), mat)

	func sphere(radius: float, pos: Vector3, mat: Material, squash := 1.0) -> void:
		add(RacerGeo.sphere(radius, squash), Transform3D(Basis.IDENTITY, pos), mat)

	## Soft additive glow sprite (rain style only).
	func halo(pos: Vector3, c: Color, size: float, strength := 1.0) -> void:
		if style.halos:
			_halos.append([xf * pos, Color(c.r * strength, c.g * strength, c.b * strength), size])

	## Text is stored as data and turned into Label3D nodes when instanced.
	## `spacing` = extra line spacing as a fraction of the text height.
	func label(text: String, pos: Vector3, h: float, col: Color, yaw := 0.0, outline := false, spacing := 0.0) -> void:
		_labels.append([text, xf * Transform3D(Basis(Vector3.UP, yaw), pos), h, col, outline, spacing])

	static func _add_surface(mesh: ArrayMesh, mat: Material, buf: Array) -> void:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = buf[0]
		arr[Mesh.ARRAY_NORMAL] = buf[1]
		arr[Mesh.ARRAY_TEX_UV] = buf[2]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)

	static func _commit(d: Dictionary) -> ArrayMesh:
		if d.is_empty():
			return null
		var mesh := ArrayMesh.new()
		for mat in d:
			_add_surface(mesh, mat, d[mat])
		return mesh

	static func _pack_cpu(d: Dictionary) -> Array:
		var out: Array = []
		for mat in d:
			out.append([mat, d[mat]])
		return out

	## Finish as reusable data instead of nodes: {mesh, mirror, halos, labels, cpu_mesh, cpu_mirror}.
	## Cache it and stamp copies with add_parts() or RacerGeo.instance_parts().
	func parts() -> Dictionary:
		flush()
		return {"mesh": _commit(_tools), "mirror": _commit(_mirror), "halos": _halos, "labels": _labels,
			"cpu_mesh": _pack_cpu(_tools), "cpu_mirror": _pack_cpu(_mirror)}

	## Merge previously built parts into this batch at `local`.
	func add_parts(p: Dictionary, local := Transform3D.IDENTITY) -> void:
		var t := xf * local
		for item: Array in p.cpu_mesh:
			_ops.append([_tools, item[0], item[1], t])
		for item: Array in p.cpu_mirror:
			_ops.append([_mirror, item[0], item[1], t])
		for h in p.halos:
			var hp: Vector3 = h[0]
			_halos.append([t * hp, h[1], h[2]])
		for l in p.labels:
			var lt: Transform3D = l[1]
			_labels.append([l[0], t * lt, l[2], l[3], l[4], l[5]])

	## Prepare an incremental build state so chunk surfaces, halos and Label3Ds can be
	## committed across frames via build_step().
	func begin_build(parent: Node3D) -> Dictionary:
		flush()
		return {
			"parent": parent,
			"mesh": null if _tools.is_empty() else ArrayMesh.new(),
			"mirror": null if _mirror.is_empty() else ArrayMesh.new(),
			"tools": _pack_cpu(_tools),
			"mirrors": _pack_cpu(_mirror),
			"mi_idx": 0,
			"mr_idx": 0,
			"halos_done": false,
			"lab_idx": 0,
		}

	## Perform one incremental slice of committing surfaces / halos / labels. Returns true if more work remains.
	func build_step(st: Dictionary, max_surfs := 10, max_labels := 6) -> bool:
		var parent: Node3D = st.parent
		var tools_list: Array = st.tools
		if st.mi_idx < tools_list.size():
			var end := mini(tools_list.size(), st.mi_idx + max_surfs)
			var m: ArrayMesh = st.mesh
			for k in range(st.mi_idx, end):
				var item: Array = tools_list[k]
				_add_surface(m, item[0], item[1])
			st.mi_idx = end
			if st.mi_idx >= tools_list.size():
				var mi := MeshInstance3D.new()
				mi.mesh = m
				parent.add_child(mi)
			return st.mr_idx < (st.mirrors as Array).size() or not st.halos_done or st.lab_idx < _labels.size()
		var mir_list: Array = st.mirrors
		if st.mr_idx < mir_list.size():
			var end := mini(mir_list.size(), st.mr_idx + max_surfs)
			var mr: ArrayMesh = st.mirror
			for k in range(st.mr_idx, end):
				var item: Array = mir_list[k]
				_add_surface(mr, item[0], item[1])
			st.mr_idx = end
			if st.mr_idx >= mir_list.size():
				var mri := MeshInstance3D.new()
				mri.mesh = mr
				parent.add_child(mri)
			return not st.halos_done or st.lab_idx < _labels.size()
		if not st.halos_done:
			st.halos_done = true
			RacerGeo._add_halos(_halos, parent, style)
			return st.lab_idx < _labels.size()
		if st.lab_idx < _labels.size():
			var end := mini(_labels.size(), st.lab_idx + max_labels)
			for k in range(st.lab_idx, end):
				RacerGeo._add_label(_labels[k], parent, style)
			st.lab_idx = end
			return st.lab_idx < _labels.size()
		return false

	## Adds the merged mesh (plus mirror, halos and labels) under `parent`.
	## Returns the mirror MeshInstance3D (or null) so moving things can offset it.
	func build(parent: Node3D) -> MeshInstance3D:
		return RacerGeo.instance_parts(parts(), parent, style)


static func _add_halos(halos: Array, parent: Node3D, style: RacerStyle) -> void:
	if halos.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = style.halo_mesh()
	mm.instance_count = halos.size()
	for i in halos.size():
		var hsz: float = halos[i][2]
		var hp: Vector3 = halos[i][0]
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * hsz), hp))
		mm.set_instance_color(i, halos[i][1])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = style.halo_material()
	parent.add_child(mmi)


static func _add_label(l: Array, parent: Node3D, style: RacerStyle) -> void:
	var lab := style.label(l[0], l[2], l[3], l[4])
	lab.line_spacing = float(l[5]) * lab.font_size
	lab.transform = l[1]
	parent.add_child(lab)


## Instantiate parts() under `parent` (parts can be cached and stamped many times).
static func instance_parts(p: Dictionary, parent: Node3D, style: RacerStyle) -> MeshInstance3D:
	if p.mesh != null:
		var mi := MeshInstance3D.new()
		mi.mesh = p.mesh
		parent.add_child(mi)
	var mirror: MeshInstance3D = null
	if p.mirror != null:
		mirror = MeshInstance3D.new()
		mirror.mesh = p.mirror
		parent.add_child(mirror)
	_add_halos(p.halos, parent, style)
	for l in p.labels:
		_add_label(l, parent, style)
	return mirror
