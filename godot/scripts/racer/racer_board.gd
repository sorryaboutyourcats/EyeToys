class_name RacerBoard
extends RefCounted
## Lane Racer leaderboard, stored on this PC (user://laneracer_board.cfg), one
## list per level. Ranked by TOTAL = race time + CRASH_PENALTY seconds per
## crash; lower is better (ties go to the faster raw time).

const FILE := "user://laneracer_board.cfg"
const CRASH_PENALTY := 10.0
const KEEP := 50          # entries kept per level
const SHOW := 10          # rows shown on the result screen


static func total(time: float, crashes: int) -> float:
	return time + CRASH_PENALTY * crashes


static func fmt(t: float) -> String:
	return "%d:%04.1f" % [int(t) / 60, fmod(t, 60.0)]


## The section a level's runs are stored under. A level whose rules changed gets
## a new key (RacerLevel `board`), so old times do not mix with new ones.
static func key(level: int) -> String:
	return RacerLevel.def(level).get("board", "level%d" % level)


## How a level is ranked (RacerLevel `rank`): "time" = time + 10 s per crash, lowest first;
## "nip" = catnip mowed minus `crash_nip` metres per crash (entry field `score`), most first.
static func mode(level: int) -> String:
	return RacerLevel.def(level).get("rank", "time")


## The number a run is ranked by, from its entry.
static func value(level: int, e: Dictionary) -> float:
	return float(e.get("score", 0)) if mode(level) == "nip" else float(e.total)


## That number as text.
static func show(level: int, v: float) -> String:
	return ("%s m" % thousands(v)) if mode(level) == "nip" else fmt(v)


## 12345.6 -> "12,345"
static func thousands(v: float) -> String:
	var s := str(int(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


static func entries(level: int) -> Array:
	var cf := ConfigFile.new()
	if cf.load(FILE) != OK:
		return []
	var a: Array = cf.get_value(key(level), "entries", [])
	return a


static func _better(a: Dictionary, b: Dictionary) -> bool:
	if not is_equal_approx(a.total, b.total):
		return a.total < b.total
	return a.time < b.time


## The rank (1-based) a run with this value (see value()) and time would get right now.
static func rank_for(level: int, v: float, time := 0.0) -> int:
	var r := 1
	for e in entries(level):
		if mode(level) == "nip":
			if value(level, e) > v or (is_equal_approx(value(level, e), v) and float(e.time) <= time):
				r += 1
		elif e.total <= v:
			r += 1
	return r


## Adds a run and returns its rank (0 if it fell off the kept list).
static func add(level: int, entry: Dictionary) -> int:
	var a := entries(level)
	entry.id = "%d-%d" % [Time.get_ticks_usec(), randi()]
	a.append(entry)
	if mode(level) == "nip":      # most catnip first; ties go to the faster time
		a.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
			if int(x.get("score", 0)) != int(y.get("score", 0)):
				return int(x.get("score", 0)) > int(y.get("score", 0))
			return float(x.time) < float(y.time))
	else:
		a.sort_custom(_better)
	var rank := 0
	for i in a.size():
		if a[i].id == entry.id:
			rank = i + 1
	if a.size() > KEEP:
		a.resize(KEEP)
	var cf := ConfigFile.new()
	cf.load(FILE)
	cf.set_value(key(level), "entries", a)
	cf.save(FILE)
	return rank if rank <= KEEP else 0


static func best(level: int) -> Dictionary:
	var a := entries(level)
	return a[0] if not a.is_empty() else {}


## The board as rows for the result screen's table: [{rank, name, main, sub, me}] (and {gap: true} before a
## run that is outside the first `count`). `main` is what the level is ranked by; `sub` a small second
## number: the time for catnip boards, else crashes ("+2") and M for manual gears.
static func rows(level: int, highlight_id := "", count := 8) -> Array:
	var a := entries(level)
	var nip := mode(level) == "nip"
	var out: Array = []
	var row := func(i: int) -> Dictionary:
		var e: Dictionary = a[i]
		var sub := fmt(e.time) if nip else (("+%d" % e.crashes) if e.crashes > 0 else "")
		if not nip and e.get("manual", false):
			sub = (sub + " M").strip_edges()
		return {"rank": i + 1, "name": e.name, "main": show(level, value(level, e)), "sub": sub, "me": e.id == highlight_id}
	var shown := false
	for i in mini(a.size(), count):
		out.append(row.call(i))
		shown = shown or a[i].id == highlight_id
	if highlight_id != "" and not shown:
		for i in a.size():
			if a[i].id == highlight_id:
				out.pop_back()      # (keep the table the same height)
				out.append({"gap": true})
				out.append(row.call(i))
	return out
