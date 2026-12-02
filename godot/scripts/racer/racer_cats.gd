class_name RacerCats
extends RefCounted
## Level 3 (cats mowing catnip): the player's cat and the traffic. Same
## interface as RacerCars. Every cat is a MowCat (upright, pushing a push
## mower) facing -Z with the origin on the ground under its middle.
##
## Unlike cars, the traffic is alive: the game calls tick() for every cat each
## frame (its walk follows its speed; honkable cats sleep-walk slumped over
## their mower until they are honked awake).

const KINDS := ["cat", "small", "big"]
const LENGTH := {"cat": 3.2, "small": 2.9, "big": 3.6, "player": 3.2}
const SIZE := {"cat": 1.5, "small": 1.32, "big": 1.68, "player": 1.5}
const CAT_Z := 0.7            # the cat stands this far behind the node's origin (the mower is in front)
const CUT := 1.4              # the mower's cut line, metres ahead of the origin
const SWATH_HW := 0.84        # half-width of the mowed swath
const LOD := 95.0             # beyond this a cat is three blobs
const NAME_RANGE := 30.0      # names only show on cats this close
## Calm coats (drawn as the "car colour").
const COLORS := [Color(0.95, 0.87, 0.7), Color(0.52, 0.55, 0.6), Color(0.36, 0.44, 0.62), Color(0.43, 0.29, 0.21),
	Color(0.17, 0.17, 0.2), Color(0.94, 0.94, 0.92), Color(0.74, 0.68, 0.84), Color(0.6, 0.56, 0.5)]
## Muted mower colours (the "bus colour" draw). Only the player's mower is red.
const BUS_COLORS := [Color(0.35, 0.5, 0.72), Color(0.45, 0.62, 0.45), Color(0.88, 0.7, 0.3), Color(0.62, 0.42, 0.62)]
## Names (the "bus route" draw).
const BUS_ROUTES := ["Callisto", "Garfunkle", "Indigo", "Lucid", "Mikesaid", "Mimi", "Mocha", "Morris", "Mumu", "Nadia", "Nibbler", "Pluto", "Polly", "Spotty"]
## Coat patterns (the "truck logo" draw): solid or two-tone, nothing loud.
const TRUCK_LOGOS := ["solid", "solid", "solid", "tux", "tux", "bib", "calico"]
const PLAYER_LOOK := {"furr": {"mode": 8, "a": Color(0.95, 0.56, 0.18), "b": Color(1, 1, 1), "c": Color(0.8, 0.4, 0.1)},
	"paws": Color(1, 1, 1), "muzzle": Color(1, 1, 1), "bandana": Color(0.1, 0.55, 0.6), "shoes": "paws", "mower_col": Color(0.86, 0.1, 0.08)}
const GREEN := Color(0.2, 1.0, 0.4)


## Final colour and text for a kind, from the values the game drew. The text
## packs what else the cat needs: "name|pattern|mower colour".
static func dress(_kind: String, col: Color, bus_col: Color, route: String, logo: String) -> Array:
	return [col, "%s|%s|%s" % [route, logo, bus_col.to_html(false)]]


## A MowCat look for a coat colour and pattern.
static func look_for(col: Color, pattern: String, mower := Color(0.4, 0.5, 0.6)) -> Dictionary:
	var pale := col.lerp(Color(1, 1, 1), 0.75)
	var look := {"shoes": "paws", "mower_col": mower}
	match pattern:
		"tux":
			look.merge({"furr": {"mode": 5, "a": col, "b": Color(1, 1, 1)}, "paws": Color(1, 1, 1), "muzzle": Color(1, 1, 1)})
		"bib":
			look.merge({"furr": {"mode": 8, "a": col, "b": pale, "c": col.darkened(0.25)}, "paws": pale, "muzzle": pale})
		"calico":
			look.merge({"furr": {"mode": 9, "a": Color(0.98, 0.97, 0.94), "b": Color(0.74, 0.63, 0.5), "c": col.darkened(0.3)}})
		_:
			look.merge({"furr": {"mode": 0, "a": col}})
	return look


static func _shadow(style: RacerStyle, parent: Node3D, size: float) -> MeshInstance3D:
	var key := "cat_shadow"
	if not RacerGeo._cache.has(key):
		var q := PlaneMesh.new()
		q.size = Vector2(1, 1)
		RacerGeo._cache[key] = q
	var sh := MeshInstance3D.new()
	sh.mesh = RacerGeo._cache[key]
	sh.scale = Vector3(1.7 * size / 1.5, 1.0, 3.3 * size / 1.5)
	sh.position = Vector3(0, 0.03, -0.1)
	sh.material_override = style.meadow("shadow")
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(sh)
	return sh


## The player: a ginger tabby with a white chest and paws and a teal bandana,
## pushing a red mower. Returns the same dictionary as RacerCars.player, plus
## "cat" and "clip" (the clippings) for animate().
static func player(style: RacerStyle) -> Dictionary:
	var root := Node3D.new()
	var body := Node3D.new()
	root.add_child(body)
	var cat := MowCat.new()
	cat.look = PLAYER_LOOK
	cat.scale = Vector3.ONE * float(SIZE.player)
	cat.position.z = CAT_Z
	cat.phase = 0.3
	body.add_child(cat)
	cat.build()
	# Braking: dust at the heels.
	var brake := Node3D.new()
	root.add_child(brake)
	for q: float in [-1.0, 1.0]:
		MowCat.part(brake, "blob", style.lit(Color(0.72, 0.62, 0.46)), Vector3(q * 0.4, 0.2, CAT_Z + 0.55), Vector3(0.55, 0.36, 0.6))
	brake.visible = false
	# Clippings fly off the mower and are swept back (they are gone before they reach the player's eyes).
	var nips: Array = RacerStyle.pal("nips")
	var clip := CPUParticles3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.07, 0.14, 0.07)
	clip.mesh = bm
	clip.material_override = style.emit(nips[0])
	clip.amount = 20
	clip.lifetime = 0.5
	clip.local_coords = false
	clip.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	clip.emission_box_extents = Vector3(0.5, 0.1, 0.15)
	clip.direction = Vector3(0.0, 1.0, 0.5)
	clip.spread = 50.0
	clip.initial_velocity_min = 2.0
	clip.initial_velocity_max = 4.4
	clip.gravity = Vector3(0, -9.0, 12.0)
	clip.angular_velocity_min = -400.0
	clip.angular_velocity_max = 400.0
	clip.scale_amount_min = 0.5
	clip.scale_amount_max = 1.2
	clip.position = Vector3(0, 0.3, -CUT + 0.3)
	clip.emitting = false
	root.add_child(clip)
	var sh := _shadow(style, root, SIZE.player)
	return {"root": root, "body": body, "mirror": null, "brake": brake, "ground_fx": [sh], "cat": cat, "clip": clip}


## How hard a cat runs (MowCat.speed, 0..1) at a game speed in m/s: a walk at
## traffic pace, a jog in the middle gears, a flat-out sprint at the top.
static func gait(speed: float) -> float:
	return pow(clampf(speed / 85.0, 0.0, 1.0), 0.75)


## Called every frame: the walk cycle follows the game speed (gradually), clippings fly while mowing.
static func animate(p: Dictionary, delta: float, speed: float, braking: bool) -> void:
	var cat: MowCat = p.cat
	cat.speed = move_toward(cat.speed, gait(speed) * (0.6 if braking else 1.0), delta * 1.6)
	cat.advance(delta)
	var clip: CPUParticles3D = p.clip
	clip.emitting = speed > 3.0 and (p.root as Node3D).position.y < 0.3


## A traffic cat as a node. Meta "cat" (its MowCat), "blinkers" (two amber
## arrows that flash on the side it is moving to), "name".
static func traffic(style: RacerStyle, kind: String, col: Color, _brake := false, text := "") -> Node3D:
	var bits := text.split("|")
	var cat_name: String = bits[0] if bits.size() > 0 else ""
	var pattern: String = bits[1] if bits.size() > 1 else "solid"
	var mower := Color.html(bits[2]) if bits.size() > 2 else Color(0.4, 0.5, 0.6)
	var size: float = SIZE[kind]
	var root := Node3D.new()
	var cat := MowCat.new()
	cat.look = look_for(col, pattern, mower)
	cat.simple = true
	cat.scale = Vector3.ONE * size
	cat.position.z = CAT_Z
	cat.phase = fposmod(float(hash(text) % 997) / 997.0, 1.0)
	cat.speed = 0.3
	root.add_child(cat)
	cat.build()
	_set_range(cat, 0.0, LOD)
	_shadow(style, root, size).visibility_range_end = LOD
	# Far away: three blobs (coat, head, mower).
	var coat := style.lit(col)
	for part: Array in [["blob", coat, Vector3(0, 0.95, CAT_Z), Vector3(0.42, 1.25, 0.4)], ["blob", coat, Vector3(0, 1.55, CAT_Z - 0.1), Vector3(0.5, 0.45, 0.46)],
			["box", style.lit(mower), Vector3(0, 0.3, CAT_Z - 1.0), Vector3(0.66, 0.4, 0.8)]]:
		var mi := MowCat.part(root, part[0], part[1], (part[2] as Vector3) * size, (part[3] as Vector3) * size)
		mi.visibility_range_begin = LOD
	if cat_name != "":
		var lab := style.label(cat_name, 0.24, Color(1, 1, 1), true)
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.position = Vector3(0, 2.3 * size, CAT_Z)
		lab.visibility_range_end = NAME_RANGE
		root.add_child(lab)
	var bl: Array = []
	for sx: float in [-1.0, 1.0]:
		var m := MowCat.part(root, "cone5", style.emit(Color(1.0, 0.75, 0.2)), Vector3(sx * 1.25, 1.3 * size, CAT_Z), Vector3(0.55, 0.6, 0.14), Vector3(0, 0, -sx * PI / 2))
		m.visible = false
		bl.append(m)
	root.set_meta("blinkers", bl)
	root.set_meta("cat", cat)
	return root


static func _set_range(n: Node, from: float, to: float) -> void:
	for c in n.get_children():
		if c is GeometryInstance3D:
			(c as GeometryInstance3D).visibility_range_begin = from
			(c as GeometryInstance3D).visibility_range_end = to
		_set_range(c, from, to)


## The "it will move over if you honk" cue, sized to read from 30 m and more:
## a big green gem on a thin beam above a cat that is asleep over its mower,
## Zs, and a green ring on the ground. It pulses like a beacon (see tick) so it
## cannot be mistaken for something to collect. The swath behind the cat is
## tinted green by the world (RacerMeadow).
static func mark_honkable(node: Node3D, kind: String, style: RacerStyle) -> void:
	var cue := Node3D.new()
	node.add_child(cue)
	var g := MowCat.solid(GREEN, {"amb": 1.0, "emit": 0.5, "tint": Vector3(1, 1, 1), "fog_range": Vector2(900.0, 5000.0)})
	var gem := Node3D.new()
	gem.position = Vector3(0, 5.0, CAT_Z)
	cue.add_child(gem)
	for q: float in [-1.0, 1.0]:
		MowCat.part(gem, "cone5", g, Vector3(0, q * 0.6, 0), Vector3(1.4, 1.2, 1.4), Vector3(PI if q < 0.0 else 0.0, 0, 0))
	MowCat.part(cue, "cyl6", g, Vector3(0, 3.1, CAT_Z), Vector3(0.08, 1.5, 0.08))
	var ring := MowCat.part(cue, "torus", g, Vector3(0, 0.08, -0.2), Vector3(3.3, 0.3, 5.0))
	for z: Array in [["z", Vector3(0.9, 2.5, CAT_Z), 0.34], ["Z", Vector3(1.4, 3.2, CAT_Z), 0.5]]:
		var lab := style.label(z[0], z[2], Color(0.45, 1.0, 0.55), true)
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.position = z[1]
		lab.visibility_range_end = 70.0
		cue.add_child(lab)
	node.set_meta("cue", cue)
	node.set_meta("gem", gem)
	node.set_meta("ring", ring)
	_sleep(node.get_meta("cat"), 1.0)


static func _sleep(cat: MowCat, k: float) -> void:
	cat.lean_extra = 0.42 * k
	cat.head_drop = 0.75 * k
	cat.tail_droop = k


## Called by the game every frame for every traffic cat (`t` = its traffic
## entry): walk at its own pace, sleep or wake, pulse the honk cue.
## `near` = close enough to be worth animating.
static func tick(node: Node3D, t: Dictionary, delta: float, near: bool) -> void:
	var cat: MowCat = node.get_meta("cat")
	var asleep: bool = t.honkable and not t.yielded and not t.knocked
	if node.has_meta("cue"):
		var cue: Node3D = node.get_meta("cue")
		cue.visible = asleep
		if asleep:
			var clock := Time.get_ticks_msec() / 1000.0
			var gem: Node3D = node.get_meta("gem")
			var beat := 0.5 + 0.5 * sin(clock * 5.0)
			gem.scale = Vector3.ONE * (0.9 + 0.2 * beat)
			gem.rotation.y = clock * 1.2
			(node.get_meta("ring") as Node3D).scale = Vector3(3.3, 0.3, 5.0) * (0.92 + 0.16 * beat)
		elif cat.tail_droop > 0.0:
			_sleep(cat, move_toward(cat.tail_droop, 0.0, delta * 4.0))      # honked awake: it straightens up
	if not near:
		return
	var want := 0.0 if t.speed < 0.5 else (0.14 if asleep else gait(t.speed) + 0.12)
	cat.speed = move_toward(cat.speed, want, delta * 1.5)
	cat.advance(delta)
