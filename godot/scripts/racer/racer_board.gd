class_name RacerBoard
extends RefCounted
## Lane Racer leaderboard, stored on this PC (user://laneracer_board.cfg), one
## list per level. Ranked by TOTAL = race time + CRASH_PENALTY seconds per
## crash; lower is better (ties go to the faster raw time).

const FILE := "user://laneracer_board.cfg"
const CRASH_PENALTY := 10.0
const KEEP := 50          # entries kept per level
const SHOW := 10          # rows shown on the result screen
const API_URL := "https://steamframeeyes-board.sorryaboutyourcats.workers.dev"
const CLIENT_KEY := "6e905387dd4cc55202d6ee3b078e6320ab22a5fbc86fb071"
const GAME_VERSION := "1.0"
const ONLINE_TIMEOUT := 6.0

static var online_cache: Dictionary = {}  # board_key -> {entries: Array, total_count: int}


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


## The rank (1-based) a run with this value (see value()) and time would get inside `a`.
static func rank_in(level: int, a: Array, v: float, time := 0.0) -> int:
	var r := 1
	var nip := mode(level) == "nip"
	for e: Dictionary in a:
		if nip:
			if value(level, e) > v or (is_equal_approx(value(level, e), v) and float(e.get("time", 0.0)) <= time):
				r += 1
		elif float(e.get("total", 0.0)) <= v:
			r += 1
	return r


## The rank (1-based) a run with this value (see value()) and time would get right now.
static func rank_for(level: int, v: float, time := 0.0) -> int:
	return rank_in(level, entries(level), v, time)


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
	if a.is_empty():
		return {}
	var bdef: Dictionary = board_defs(level)[0]
	var sorted := entries_for(level, bdef)
	return sorted[0] if not sorted.is_empty() else a[0]


static func board_defs(level: int) -> Array:
	match level:
		1:
			return [
				{"slot": "a", "title": "Fastest (Auto)", "rule": "time + 10 s / crash", "sort": "time", "filter_manual": 0},
				{"slot": "b", "title": "Fastest (Manual)", "rule": "time + 10 s / crash", "sort": "time", "filter_manual": 1},
			]
		2:
			return [
				{"slot": "a", "title": "Fastest Time", "rule": "time + 10 s / crash", "sort": "time"},
				{"slot": "b", "title": "Most Leaps", "rule": "leaps, then time", "sort": "leaps"},
			]
		3:
			return [
				{"slot": "a", "title": "Most Catnip", "rule": "catnip - 100 m / crash", "sort": "nip"},
				{"slot": "b", "title": "Fastest Time", "rule": "time + 10 s / crash", "sort": "time_nip"},
			]
	return []


static func applies(bdef: Dictionary, entry: Dictionary) -> bool:
	if bdef.has("filter_manual"):
		return (1 if bool(entry.get("manual", false)) else 0) == int(bdef.filter_manual)
	return true


static func _cmp_view(x: Dictionary, y: Dictionary, sort_kind: String) -> bool:
	match sort_kind:
		"leaps":
			var lx := int(x.get("leaps", 0))
			var ly := int(y.get("leaps", 0))
			if lx != ly:
				return lx > ly
		"nip":
			var sx := int(x.get("score", 0))
			var sy := int(y.get("score", 0))
			if sx != sy:
				return sx > sy
			return float(x.get("time", 0.0)) < float(y.get("time", 0.0))
		"time_nip":
			var tx := float(x.get("total", 0.0))
			var ty := float(y.get("total", 0.0))
			if not is_equal_approx(tx, ty):
				return tx < ty
			var sx := int(x.get("score", 0))
			var sy := int(y.get("score", 0))
			if sx != sy:
				return sx > sy
			return float(x.get("time", 0.0)) < float(y.get("time", 0.0))
	var tx2 := float(x.get("total", 0.0))
	var ty2 := float(y.get("total", 0.0))
	if not is_equal_approx(tx2, ty2):
		return tx2 < ty2
	return float(x.get("time", 0.0)) < float(y.get("time", 0.0))


static func sort_entries(a: Array, bdef: Dictionary) -> Array:
	var out: Array = []
	for e: Dictionary in a:
		if applies(bdef, e):
			out.append(e)
	var sk: String = str(bdef.get("sort", "time"))
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return _cmp_view(x, y, sk))
	return out


static func entries_for(level: int, bdef: Dictionary) -> Array:
	return sort_entries(entries(level), bdef)


static func rank_in_view(a: Array, bdef: Dictionary, entry: Dictionary) -> int:
	if not applies(bdef, entry):
		return 0
	var sorted := sort_entries(a, bdef)
	var eid := str(entry.get("id", ""))
	if eid != "":
		for i in sorted.size():
			if str(sorted[i].get("id", "")) == eid:
				return i + 1
	var sk: String = str(bdef.get("sort", "time"))
	var r := 1
	for e: Dictionary in sorted:
		if not _cmp_view(entry, e, sk):
			r += 1
	return r


static func add_dual(level: int, entry: Dictionary) -> Dictionary:
	var a := entries(level)
	entry.id = "%d-%d" % [Time.get_ticks_usec(), randi()]
	a.append(entry)
	var defs := board_defs(level)
	var kept: Array = []
	var seen := {}
	var ranks := {"a": 0, "b": 0}
	for bdef: Dictionary in defs:
		var slot := str(bdef.slot)
		var sorted := sort_entries(a, bdef)
		if applies(bdef, entry):
			ranks[slot] = rank_in_view(sorted, bdef, entry)
		for i in mini(sorted.size(), KEEP):
			var e: Dictionary = sorted[i]
			var eid := str(e.get("id", ""))
			if not seen.has(eid):
				seen[eid] = true
				kept.append(e)
	var cf := ConfigFile.new()
	cf.load(FILE)
	cf.set_value(key(level), "entries", kept)
	cf.save(FILE)
	return ranks


static func view_best(level: int, a: Array, bdef: Dictionary) -> Dictionary:
	var sorted := sort_entries(a, bdef)
	return sorted[0] if not sorted.is_empty() else {}


static func online_view_entries(level: int, slot: String) -> Array:
	var cached: Dictionary = online_cache.get(key(level), {})
	var boards: Dictionary = cached.get("boards", {})
	var view: Dictionary = boards.get(slot, {})
	if not view.is_empty():
		return view.get("entries", [])
	return cached.get("entries", []) if slot == "a" else []


static func rows_for_view(level: int, bdef: Dictionary, a: Array, highlight_id := "", count := 8, extra_entry := {}, extra_rank := 0) -> Array:
	var sk: String = str(bdef.get("sort", "time"))
	var sorted := sort_entries(a, bdef)
	var out: Array = []
	var make_row := func(rank_num: int, e: Dictionary, is_me: bool) -> Dictionary:
		var crashes := int(e.get("crashes", 0))
		var main_txt := ""
		var sub_txt := ""
		match sk:
			"leaps":
				main_txt = "%d" % int(e.get("leaps", 0))
				sub_txt = fmt(float(e.get("total", e.get("time", 0.0))))
			"nip":
				main_txt = "%s m" % thousands(float(e.get("score", 0)))
				sub_txt = fmt(float(e.get("time", 0.0)))
			"time_nip":
				main_txt = fmt(float(e.get("total", e.get("time", 0.0))))
				sub_txt = "%s m" % thousands(float(e.get("score", 0)))
			_:
				main_txt = fmt(float(e.get("total", e.get("time", 0.0))))
				sub_txt = ("+%d" % crashes) if crashes > 0 else ""
		return {"rank": rank_num, "name": str(e.get("name", "???")), "main": main_txt, "sub": sub_txt, "me": is_me}
	var shown := false
	for i in mini(sorted.size(), count):
		var e: Dictionary = sorted[i]
		var is_me := highlight_id != "" and str(e.get("id", "")) == highlight_id
		out.append(make_row.call(i + 1, e, is_me))
		shown = shown or is_me
	if highlight_id != "" and not shown:
		for i in sorted.size():
			if str(sorted[i].get("id", "")) == highlight_id:
				out.pop_back()
				out.append({"gap": true})
				out.append(make_row.call(i + 1, sorted[i], true))
				shown = true
				break
	if not shown and not extra_entry.is_empty() and extra_rank > 0:
		if out.size() >= count:
			out.pop_back()
		if extra_rank > out.size() + 1:
			out.append({"gap": true})
		out.append(make_row.call(extra_rank, extra_entry, true))
	return out


static func online_best(level: int) -> Dictionary:
	var cached: Dictionary = online_cache.get(key(level), {})
	var a: Array = cached.get("entries", [])
	return a[0] if not a.is_empty() else {}


## Build display rows from an entry array, optionally appending `extra_entry` at `extra_rank` after a gap row
## when the player's run placed outside the first `count` rows.
static func rows_from(level: int, a: Array, highlight_id := "", count := 8, extra_entry := {}, extra_rank := 0) -> Array:
	var nip := mode(level) == "nip"
	var out: Array = []
	var make_row := func(rank_num: int, e: Dictionary, is_me: bool) -> Dictionary:
		var crashes := int(e.get("crashes", 0))
		var sub := fmt(float(e.get("time", 0.0))) if nip else (("+%d" % crashes) if crashes > 0 else "")
		if not nip and bool(e.get("manual", false)):
			sub = (sub + " M").strip_edges()
		return {"rank": rank_num, "name": str(e.get("name", "???")), "main": show(level, value(level, e)), "sub": sub, "me": is_me}
	var shown := false
	for i in mini(a.size(), count):
		var e: Dictionary = a[i]
		var is_me := highlight_id != "" and str(e.get("id", "")) == highlight_id
		out.append(make_row.call(i + 1, e, is_me))
		shown = shown or is_me
	if highlight_id != "" and not shown:
		for i in a.size():
			if str(a[i].get("id", "")) == highlight_id:
				out.pop_back()      # (keep the table the same height)
				out.append({"gap": true})
				out.append(make_row.call(i + 1, a[i], true))
				shown = true
				break
	if not shown and not extra_entry.is_empty() and extra_rank > 0:
		if out.size() >= count:
			out.pop_back()
		if extra_rank > out.size() + 1:
			out.append({"gap": true})
		out.append(make_row.call(extra_rank, extra_entry, true))
	return out


## The board as rows for the result screen's table: [{rank, name, main, sub, me}] (and {gap: true} before a
## run that is outside the first `count`). `main` is what the level is ranked by; `sub` a small second
## number: the time for catnip boards, else crashes ("+2") and M for manual gears.
static func rows(level: int, highlight_id := "", count := 8) -> Array:
	return rows_from(level, entries(level), highlight_id, count)


static func _request_json(host: Node, method: HTTPClient.Method, path: String, payload: Dictionary, auth_key: bool, on_done: Callable) -> void:
	if API_URL == "" or OS.has_feature("headless") or not is_instance_valid(host):
		on_done.call(false, {})
		return
	var req := HTTPRequest.new()
	req.timeout = ONLINE_TIMEOUT
	host.add_child(req)
	req.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		if is_instance_valid(req):
			req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
			on_done.call(false, {})
			return
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if typeof(parsed) != TYPE_DICTIONARY or not bool(parsed.get("ok", false)):
			on_done.call(false, parsed if typeof(parsed) == TYPE_DICTIONARY else {})
			return
		on_done.call(true, parsed), CONNECT_ONE_SHOT)
	var headers := PackedStringArray(["Accept: application/json"])
	var body_str := ""
	if method != HTTPClient.METHOD_GET:
		headers.append("Content-Type: application/json")
		body_str = JSON.stringify(payload)
	if auth_key and CLIENT_KEY != "":
		headers.append("X-Game-Key: " + CLIENT_KEY)
	var err := req.request(API_URL + path, headers, method, body_str)
	if err != OK:
		if is_instance_valid(req):
			req.queue_free()
		on_done.call(false, {})


static func fetch_online(host: Node, level: int, on_done: Callable) -> void:
	var k := key(level)
	_request_json(host, HTTPClient.METHOD_GET, "/scores?board=%s&limit=%d" % [k, SHOW], {}, false, func(ok: bool, data: Dictionary) -> void:
		if ok:
			online_cache[k] = {"entries": data.get("entries", []), "total_count": int(data.get("total_count", 0)), "boards": data.get("boards", {})}
		on_done.call(ok, data))


static func start_online_run(host: Node, level: int, on_done: Callable) -> void:
	_request_json(host, HTTPClient.METHOD_POST, "/run/start", {"board": key(level)}, true, func(ok: bool, data: Dictionary) -> void:
		on_done.call(str(data.get("run_id", "")) if ok else ""))


static func submit_online(host: Node, level: int, run_id: String, payload: Dictionary, on_done: Callable) -> void:
	var k := key(level)
	var body := payload.duplicate()
	body["board"] = k
	body["run_id"] = run_id
	body["version"] = GAME_VERSION
	_request_json(host, HTTPClient.METHOD_POST, "/scores", body, true, func(ok: bool, data: Dictionary) -> void:
		if ok:
			online_cache[k] = {"entries": data.get("entries", []), "total_count": int(data.get("total_count", 0)), "boards": data.get("boards", {})}
		on_done.call(ok, data))
