class_name RacerCars
extends RefCounted
## Car builders for Lane Racer. All cars face -Z with the origin on the ground
## under their centre. Bodies are lofted cross-sections (see RacerGeo.loft).

const KINDS := ["sedan", "hatch", "taxi", "van", "truck", "bus"]
const LENGTH := {"sedan": 4.5, "hatch": 3.9, "taxi": 4.5, "van": 5.0, "truck": 7.4, "bus": 11.0, "player": 4.5}
const COLORS := [Color(0.85, 0.85, 0.88), Color(0.48, 0.52, 0.62), Color(0.75, 0.12, 0.12), Color(0.12, 0.35, 0.8),
	Color(0.2, 0.6, 0.55), Color(0.3, 0.55, 0.3), Color(0.6, 0.6, 0.65), Color(0.85, 0.45, 0.1)]
const TAXI := Color(1.0, 0.78, 0.1)
const BUS_COLORS := [Color(0.2, 0.45, 0.9), Color(0.85, 0.2, 0.25), Color(0.2, 0.6, 0.4)]
const TRUCK_LOGOS := ["MOWMEOW\n.NET", "COMFY\nCRAWLER", "WORLD 95", "BOPDOT"]
const BUS_ROUTES := ["95 WORLD 95", "42 MOW MEOW", "7 MIXER AVE"]


static func _wheels(b: RacerGeo.Batch, half_track: float, zs: Array, radius: float, width := 0.26) -> void:
	var tyre := b.style.lit(Color(0.04, 0.04, 0.05))
	var rim := b.style.lit(Color(0.7, 0.72, 0.78), 1.0)
	for sx: float in [-1.0, 1.0]:
		for z in zs:
			var zz: float = z
			b.cyl(radius, width, Vector3(sx * half_track, radius, zz), tyre, "x", 10)
			b.cyl(radius * 0.6, 0.04, Vector3(sx * (half_track + width * 0.5), radius, zz), rim, "x", 8)


static func _tail_lights(b: RacerGeo.Batch, xs: float, y: float, z: float, size: Vector3, brake: bool) -> void:
	var m := b.style.emit(Color(1.0, 0.12, 0.12) if brake else Color(1.0, 0.14, 0.16), 2.8 if brake else 1.75)
	var sz := Vector3(size.x * 1.15, size.y * 1.2, size.z)
	for sx: float in [-1.0, 1.0]:
		b.box(sz, Vector3(sx * xs, y, z), m)
		b.halo(Vector3(sx * xs, y, z + 0.1), Color(1.0, 0.12, 0.12), 3.2 if brake else 2.0, 1.0 if brake else 0.85)


static func _plate(b: RacerGeo.Batch, y: float, z: float, text := "") -> void:
	b.box(Vector3(0.5, 0.15, 0.03), Vector3(0, y, z), b.style.emit(Color(0.85, 0.85, 0.75), 0.85))
	if text != "":
		b.label(text, Vector3(0, y, z + 0.02), 0.1, Color(0.05, 0.05, 0.1))


## The player's car: an original wedge coupe. Returns {root, body, mirror, brake}.
## `body` takes roll / shake; `brake` is shown while braking.
static func player(style: RacerStyle) -> Dictionary:
	var root := Node3D.new()
	var body := Node3D.new()
	root.add_child(body)
	var b := RacerGeo.Batch.new(style)
	var paint := style.lit(Color(0.55, 0.12, 0.92), 1.0)
	var dark := style.lit(Color(0.05, 0.05, 0.08))
	var glass := style.glass()
	var R := RacerGeo
	# Body: wedge nose, wide rear haunches.
	b.add(R.loft("player_body", [
		[-2.3, R.ring(0.24, 0.36, 0.44, 0.62, 0.74, 0.60)],
		[-1.95, R.ring(0.17, 0.42, 0.56, 0.86, 0.93, 0.78)],
		[-0.95, R.ring(0.16, 0.52, 0.74, 0.90, 0.96, 0.84)],
		[0.5, R.ring(0.16, 0.56, 0.80, 0.90, 0.97, 0.86)],
		[1.6, R.ring(0.18, 0.62, 0.88, 0.92, 1.03, 0.90)],
		[2.2, R.ring(0.30, 0.62, 0.86, 0.84, 0.97, 0.86)]]), Transform3D.IDENTITY, paint)
	# Greenhouse: raked windshield, fastback rear window.
	b.add(R.loft("player_cabin", [
		[-1.0, R.ring(0.72, 0.74, 0.76, 0.80, 0.80, 0.78)],
		[-0.1, R.ring(0.78, 0.98, 1.17, 0.83, 0.76, 0.60)],
		[0.7, R.ring(0.80, 0.98, 1.16, 0.84, 0.76, 0.60)],
		[1.75, R.ring(0.84, 0.87, 0.90, 0.80, 0.76, 0.66)]]), Transform3D.IDENTITY, glass)
	b.box(Vector3(1.18, 0.04, 0.9), Vector3(0, 1.175, 0.3), paint)                        # roof
	for sx: float in [-1.0, 1.0]:
		b.box(Vector3(0.1, 0.045, 0.9), Vector3(sx * 0.18, 1.18, 0.3), style.emit(Color(0.3, 0.95, 1.0), 0.8))   # stripes
		b.box(Vector3(0.07, 0.3, 0.07), Vector3(sx * 0.66, 1.02, 0.95), paint, Basis(Vector3.RIGHT, -0.9))    # C-pillars
		b.box(Vector3(0.22, 0.1, 0.13), Vector3(sx * 1.04, 0.88, -0.72), paint)           # mirrors
		b.box(Vector3(0.1, 0.05, 0.05), Vector3(sx * 0.93, 0.86, -0.72), dark)
		b.box(Vector3(0.06, 0.12, 2.3), Vector3(sx * 0.95, 0.2, 0.0), dark)               # side skirts
		for wz: float in [-1.38, 1.38]:
			b.cyl(0.43, 0.1, Vector3(sx * 0.93, 0.4, wz), dark, "x", 10)                # arches
		b.box(Vector3(0.3, 0.06, 0.04), Vector3(sx * 0.5, 0.47, -2.3), style.emit(Color(1.0, 0.98, 0.85), 2.0))   # headlights
	_wheels(b, 0.9, [-1.38, 1.38], 0.35, 0.28)
	# Rear: full-width light bar, diffuser, twin exhausts, plate.
	var tail := style.emit(Color(1.0, 0.08, 0.12), 1.3)
	b.box(Vector3(1.66, 0.22, 0.04), Vector3(0, 0.71, 2.2), dark)
	b.box(Vector3(1.56, 0.07, 0.05), Vector3(0, 0.73, 2.22), tail)
	for sx: float in [-1.0, 1.0]:
		b.box(Vector3(0.3, 0.15, 0.05), Vector3(sx * 0.63, 0.72, 2.225), tail)
		b.halo(Vector3(sx * 0.63, 0.72, 2.35), Color(1.0, 0.1, 0.15), 1.6, 0.6)
		b.cyl(0.075, 0.24, Vector3(sx * 0.42, 0.3, 2.2), style.lit(Color(0.75, 0.75, 0.8), 1.0), "z", 8)
		b.cyl(0.055, 0.02, Vector3(sx * 0.42, 0.3, 2.325), style.emit(Color(1.0, 0.5, 0.1), 1.5), "z", 8)
		b.box(Vector3(0.06, 0.32, 0.22), Vector3(sx * 0.6, 1.04, 2.02), dark)             # wing struts
		b.box(Vector3(0.04, 0.24, 0.46), Vector3(sx * 0.97, 1.2, 2.05), paint)            # end plates
	b.box(Vector3(1.5, 0.16, 0.3), Vector3(0, 0.25, 2.08), dark)                          # diffuser
	for fx: float in [-0.2, 0.0, 0.2]:
		b.box(Vector3(0.03, 0.14, 0.32), Vector3(fx, 0.25, 2.1), style.lit(Color(0.3, 0.3, 0.35)))
	b.box(Vector3(1.9, 0.05, 0.38), Vector3(0, 1.22, 2.05), paint)                        # wing
	_plate(b, 0.5, 2.23, "EYE-4U")
	var mirror := b.build(body)
	if mirror:
		body.remove_child(mirror)
		root.add_child(mirror)

	# Brake lights: brighter bar + glow, shown while braking.
	var bb := RacerGeo.Batch.new(style)
	var hot := style.emit(Color(1.0, 0.25, 0.2), 2.4)
	bb.box(Vector3(1.6, 0.11, 0.05), Vector3(0, 0.73, 2.235), hot)
	for sx: float in [-1.0, 1.0]:
		bb.box(Vector3(0.34, 0.19, 0.05), Vector3(sx * 0.63, 0.72, 2.24), hot)
		bb.halo(Vector3(sx * 0.63, 0.72, 2.4), Color(1.0, 0.1, 0.1), 3.2, 1.0)
	var brake := Node3D.new()
	body.add_child(brake)
	bb.build(brake)
	brake.visible = false

	var glow := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(3.6, 6.4)
	glow.mesh = q
	glow.material_override = style.add(Color(0.1, 0.9, 1.0, 1.0))
	glow.position = Vector3(0, 0.03, 0)
	root.add_child(glow)
	var beam := MeshInstance3D.new()
	var bq := PlaneMesh.new()
	bq.size = Vector2(4.2, 16.0)
	beam.mesh = bq
	beam.material_override = style.add(Color(1.0, 0.95, 0.75, 0.3 if style.id == "cel" else 0.5), "beam")
	beam.position = Vector3(0, 0.04, -10.2)
	root.add_child(beam)
	return {"root": root, "body": body, "mirror": mirror, "brake": brake, "ground_fx": [glow, beam]}


## Cached, reusable geometry for a traffic / parked vehicle (see RacerGeo.Batch.parts()).
static func vehicle_parts(style: RacerStyle, kind: String, col: Color, brake := false, text := "") -> Dictionary:
	var key := "V%s%s%s%s" % [kind, col.to_html(), brake, text]
	if style.cache.has(key):
		return style.cache[key]
	var b := RacerGeo.Batch.new(style)
	_vehicle(b, kind, col, brake, text)
	var p := b.parts()
	style.cache[key] = p
	return p


## A traffic car as a node. Meta: "mirror" (MeshInstance3D or null), "blinkers" ([left, right]).
static func traffic(style: RacerStyle, kind: String, col: Color, brake := false, text := "") -> Node3D:
	var root := Node3D.new()
	var mirror := RacerGeo.instance_parts(vehicle_parts(style, kind, col, brake, text), root, style)
	if mirror:
		root.set_meta("mirror", mirror)
	var bl: Array = []
	var rear: float = LENGTH[kind] * 0.5
	var bx: float = {"van": 0.8, "truck": 0.95, "bus": 1.08}.get(kind, 0.82)
	var by: float = {"van": 0.8, "truck": 1.02, "bus": 0.68}.get(kind, 0.5)
	for sx: float in [-1.0, 1.0]:
		var m := MeshInstance3D.new()
		m.mesh = RacerGeo.box(Vector3(0.18, 0.18, 0.06))
		m.material_override = style.emit(Color(1.0, 0.6, 0.0), 2.0)
		m.position = Vector3(sx * bx, by, rear + 0.05)
		m.visible = false
		root.add_child(m)
		bl.append(m)
	root.set_meta("blinkers", bl)
	return root


## Final colour and text for a kind, from the values the game drew (taxis are yellow, buses show a route).
static func dress(kind: String, col: Color, bus_col: Color, route: String, logo: String) -> Array:
	match kind:
		"taxi": return [TAXI, ""]
		"bus": return [bus_col, route]
		"truck": return [col, logo]
	return [col, ""]


## The "it will pull over if you honk" cue: a green light bar on the roof.
static func mark_honkable(node: Node3D, kind: String, style: RacerStyle) -> void:
	var roof: float = {"van": 2.15, "truck": 3.3, "bus": 3.2, "taxi": 1.75}.get(kind, 1.5)
	var bar := MeshInstance3D.new()
	bar.mesh = RacerGeo.box(Vector3(1.5, 0.22, 0.6))
	bar.material_override = style.emit(Color(0.2, 1.0, 0.35), 3.0)
	bar.position = Vector3(0, roof + 0.05, 0.3)
	node.add_child(bar)


## Per-frame animation hook (cars have none; see RacerFish).
static func animate(_p: Dictionary, _delta: float, _speed: float, _braking: bool) -> void:
	pass


static func _vehicle(b: RacerGeo.Batch, kind: String, col: Color, brake: bool, text: String) -> void:
	var style := b.style
	var R := RacerGeo
	var paint := style.lit(col, 0.6)
	var dark := style.lit(Color(0.05, 0.05, 0.08))
	var glass := style.glass()
	var I := Transform3D.IDENTITY
	match kind:
		"sedan", "taxi", "hatch":
			var hl := 2.25 if kind != "hatch" else 1.95
			b.add(R.loft("car_body%.2f" % hl, [
				[-hl, R.ring(0.30, 0.5, 0.62, 0.72, 0.82, 0.72)],
				[-hl + 0.35, R.ring(0.22, 0.55, 0.76, 0.84, 0.89, 0.80)],
				[hl - 0.35, R.ring(0.22, 0.60, 0.84, 0.84, 0.90, 0.82)],
				[hl, R.ring(0.32, 0.60, 0.82, 0.78, 0.86, 0.80)]]), I, paint)
			if kind == "hatch":
				b.add(R.loft("hatch_cabin", [
					[-0.8, R.ring(0.74, 0.76, 0.78, 0.76, 0.76, 0.74)],
					[-0.2, R.ring(0.78, 1.1, 1.42, 0.80, 0.74, 0.62)],
					[1.35, R.ring(0.80, 1.1, 1.42, 0.80, 0.74, 0.62)],
					[1.9, R.ring(0.80, 0.86, 0.92, 0.80, 0.78, 0.72)]]), I, glass)
				b.box(Vector3(1.22, 0.04, 1.5), Vector3(0, 1.43, 0.58), paint)
			else:
				b.add(R.loft("sedan_cabin", [
					[-0.95, R.ring(0.74, 0.76, 0.78, 0.76, 0.76, 0.74)],
					[-0.3, R.ring(0.78, 1.1, 1.36, 0.80, 0.74, 0.60)],
					[0.85, R.ring(0.80, 1.1, 1.36, 0.80, 0.74, 0.60)],
					[1.55, R.ring(0.82, 0.84, 0.86, 0.78, 0.76, 0.70)]]), I, glass)
				b.box(Vector3(1.18, 0.04, 1.1), Vector3(0, 1.37, 0.28), paint)
			_wheels(b, 0.82, [-hl + 0.85, hl - 0.85], 0.32)
			b.box(Vector3(1.7, 0.14, 0.08), Vector3(0, 0.34, hl), dark)
			_tail_lights(b, 0.6, 0.7, hl + 0.02, Vector3(0.42, 0.15, 0.05), brake)
			if brake:
				b.box(Vector3(0.5, 0.05, 0.04), Vector3(0, 1.3 if kind == "hatch" else 1.02, hl - 0.14 if kind == "hatch" else hl - 0.42), style.emit(Color(1.0, 0.08, 0.1), 2.0))
			_plate(b, 0.5, hl + 0.02)
			if kind == "taxi":
				b.box(Vector3(0.62, 0.2, 0.26), Vector3(0, 1.5, 0.2), style.emit(Color(1.0, 0.9, 0.3), 1.2))
				b.label("TAXI", Vector3(0, 1.5, 0.34), 0.16, Color(0.05, 0.05, 0.05))
				b.halo(Vector3(0, 1.5, 0.3), Color(1.0, 0.8, 0.2), 1.6, 0.5)
				for i in 8:
					if i % 2 == 0:
						b.box(Vector3(0.2, 0.1, 0.03), Vector3(-0.7 + i * 0.2, 0.84, hl + 0.01), dark)
						for sx: float in [-1.0, 1.0]:
							b.box(Vector3(0.03, 0.1, 0.3), Vector3(sx * 0.905, 0.6, -1.2 + i * 0.3), dark)
		"van":
			b.add(R.loft("van_low", [
				[-2.5, R.ring(0.30, 0.6, 0.9, 0.80, 0.90, 0.85)],
				[-2.1, R.ring(0.25, 0.7, 1.0, 0.90, 0.95, 0.93)],
				[2.5, R.ring(0.25, 0.7, 1.0, 0.90, 0.95, 0.93)]]), I, paint)
			b.add(R.loft("van_top", [
				[-2.15, R.ring(1.0, 1.02, 1.05, 0.92, 0.92, 0.90)],
				[-1.4, R.ring(1.0, 1.5, 1.95, 0.93, 0.92, 0.84)],
				[2.5, R.ring(1.0, 1.5, 1.95, 0.93, 0.92, 0.84)]]), I, paint)
			b.box(Vector3(1.3, 0.5, 0.04), Vector3(0, 1.5, 2.51), glass)
			b.box(Vector3(0.03, 1.5, 0.03), Vector3(0, 1.05, 2.51), dark)
			b.box(Vector3(1.8, 0.16, 0.1), Vector3(0, 0.36, 2.5), dark)
			_wheels(b, 0.86, [-1.6, 1.6], 0.34)
			_tail_lights(b, 0.8, 1.15, 2.52, Vector3(0.14, 0.5, 0.05), brake)
			_plate(b, 0.62, 2.52)
		"truck":
			b.box(Vector3(2.0, 0.3, 7.2), Vector3(0, 0.62, 0), dark)
			b.add(R.loft("truck_cab", [
				[-3.7, R.ring(0.5, 1.2, 1.5, 1.0, 1.08, 1.0)],
				[-3.3, R.ring(0.45, 1.6, 2.5, 1.08, 1.1, 1.0)],
				[-2.0, R.ring(0.45, 1.6, 2.5, 1.08, 1.1, 1.0)]]), I, paint)
			b.box(Vector3(2.4, 2.7, 5.4), Vector3(0, 2.15, 0.9), style.lit(Color(0.82, 0.82, 0.8)))
			b.box(Vector3(2.4, 0.5, 5.42), Vector3(0, 1.3, 0.9), paint)                 # livery stripe
			for i in 5:
				b.box(Vector3(2.1, 0.03, 0.02), Vector3(0, 1.9 + i * 0.3, 3.61), style.lit(Color(0.4, 0.4, 0.42)))
			for sx: float in [-1.0, 1.0]:
				b.box(Vector3(0.08, 2.7, 0.04), Vector3(sx * 1.16, 2.15, 3.61), dark)
				b.box(Vector3(0.5, 0.46, 0.03), Vector3(sx * 0.85, 0.4, 3.3), dark)
				b.box(Vector3(0.12, 0.08, 0.04), Vector3(sx * 1.1, 3.44, 3.62), style.emit(Color(1.0, 0.2, 0.1), 1.2))
			var logo := text if text != "" else "MOWMEOW\n.NET"
			var max_len := 1
			for line in logo.split("\n"):
				max_len = maxi(max_len, line.length())
			var logo_h := minf(0.32, 2.0 / (float(max_len) * 0.85))
			var logo_y := 2.82 if "\n" in logo else 2.75
			b.label(logo, Vector3(0, logo_y, 3.63), logo_h, col.darkened(0.2), 0.0, false, -0.15)
			b.label("sorryaboutyourcats", Vector3(0, 2.28, 3.63), 0.145, Color(0.2, 0.2, 0.25))
			b.box(Vector3(2.3, 0.14, 0.1), Vector3(0, 0.55, 3.64), style.lit(Color(0.5, 0.5, 0.55)))
			b.box(Vector3(0.3, 0.08, 0.04), Vector3(0, 3.44, 3.62), style.emit(Color(1.0, 0.2, 0.1), 1.2))
			_wheels(b, 0.95, [-2.8, 2.0, 2.9], 0.46, 0.34)
			_tail_lights(b, 0.95, 0.85, 3.63, Vector3(0.3, 0.16, 0.05), brake)
			_plate(b, 0.85, 3.63)
		"bus":
			b.box(Vector3(2.5, 1.15, 11.0), Vector3(0, 0.925, 0), paint)
			b.box(Vector3(2.44, 0.95, 10.9), Vector3(0, 1.975, 0), style.emit(Color(1.0, 0.92, 0.7), 0.55))   # lit interior
			b.box(Vector3(2.5, 0.6, 11.0), Vector3(0, 2.75, 0), paint)
			for i in 9:
				for sx: float in [-1.0, 1.0]:
					b.box(Vector3(0.06, 0.95, 0.16), Vector3(sx * 1.23, 1.975, -5.2 + i * 1.3), paint)
			for sx: float in [-1.0, 1.0]:
				b.box(Vector3(0.3, 0.95, 0.06), Vector3(sx * 1.1, 1.975, 5.48), paint)
			for px: float in [-0.6, 0.1, 0.65]:       # passengers in the rear window
				b.sphere(0.16, Vector3(px, 1.85, 5.2), dark)
				b.box(Vector3(0.4, 0.3, 0.1), Vector3(px, 1.6, 5.2), dark)
			b.box(Vector3(1.7, 0.36, 0.04), Vector3(0, 2.76, 5.51), dark)
			b.label(text if text != "" else "95 WORLD 95", Vector3(0, 2.76, 5.535), 0.18, Color(1.0, 0.6, 0.1))
			b.box(Vector3(1.7, 0.6, 0.04), Vector3(0, 1.08, 5.51), style.emit(Color(1.0, 0.3, 0.6), 0.7))     # ad panel
			b.label("BOPDOT", Vector3(0, 1.08, 5.535), 0.3, Color(1, 1, 1))
			b.box(Vector3(2.5, 0.18, 0.1), Vector3(0, 0.4, 5.5), dark)
			_wheels(b, 1.1, [-3.6, 3.4], 0.48, 0.34)
			_tail_lights(b, 1.08, 1.05, 5.52, Vector3(0.16, 0.5, 0.05), brake)
			_plate(b, 0.62, 5.52)
	if style.halos:
		b.halo(Vector3(0, 0.5, float(LENGTH[kind]) * 0.5 + 1.2), Color(0.35, 0.4, 0.55), 4.0, 0.3)   # tyre spray
