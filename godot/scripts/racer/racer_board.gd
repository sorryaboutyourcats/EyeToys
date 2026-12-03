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


## The rank (1-based) a run with this total would get right now.
static func rank_for(level: int, p_total: float) -> int:
	var r := 1
	for e in entries(level):
		if e.total <= p_total:
			r += 1
	return r


## Adds a run and returns its rank (0 if it fell off the kept list).
static func add(level: int, entry: Dictionary) -> int:
	var a := entries(level)
	entry.id = "%d-%d" % [Time.get_ticks_usec(), randi()]
	a.append(entry)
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


## Top rows as text. `highlight_id` marks the new run with arrows.
static func text(level: int, highlight_id := "") -> String:
	var a := entries(level)
	var lines: PackedStringArray = ["LEADERBOARD  ·  LEVEL %d" % level, "time + %d s per crash" % int(CRASH_PENALTY), ""]
	if a.is_empty():
		lines.append("(no runs yet)")
	var shown := false
	for i in mini(a.size(), SHOW):
		lines.append(_row(i + 1, a[i], a[i].id == highlight_id))
		shown = shown or a[i].id == highlight_id
	if highlight_id != "" and not shown:
		for i in a.size():
			if a[i].id == highlight_id:
				lines.append("…")
				lines.append(_row(i + 1, a[i], true))
	lines.append("")
	lines.append("M = manual gears   H = horn on" if level == 1 else "")
	return "\n".join(lines)


static func _row(rank: int, e: Dictionary, mark: bool) -> String:
	var crash := ""
	if e.crashes > 0:
		crash = "  (%s +%d)" % [fmt(e.time), e.crashes]
	var tags := ("M" if e.get("manual", false) else "") + ("H" if e.get("horn", false) else "")
	var s := "%d. %s  %s%s%s" % [rank, e.name, fmt(e.total), crash, ("  " + tags) if tags != "" else ""]
	if e.has("nip"):      # (level 3) catnip mowed, for show: it does not change the ranking
		s += "  · nip %d m" % int(e.nip)
	return ("▶ " + s + " ◀") if mark else s
