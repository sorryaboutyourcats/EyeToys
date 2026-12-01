class_name OscReceiver
extends Node
## Listens for OSC (Open Sound Control) messages on this PC. SteamVR 2.18.2+
## can send the Steam Frame's eyelid openness this way when streaming (enable
## OSC output and "share face tracking data with other apps" in SteamVR's
## Steam Link settings). Community docs list addresses like
## /avatar/parameters/LeftEyeLid and RightEyeLid on port 9000; one guide uses
## port 9015 for per-eye values. We listen on both and log every new address.

const PORTS := [9000, 9015]
const STALE_AFTER := 1.0

var values := {}        # address -> last value (first argument)
var seen := {}          # address -> message count
var packets := 0
var ports_open: Array[int] = []
var _peers: Array = []
var _last_packet_ms := -100000


func _ready() -> void:
	for port in PORTS:
		var udp := PacketPeerUDP.new()
		var err := udp.bind(port, "*")
		if err == OK:
			_peers.append({"port": port, "udp": udp})
			ports_open.append(port)
			print("[osc] listening on UDP port %d" % port)
		else:
			print("[osc] can't listen on UDP port %d (%s); another app (e.g. VRChat) may be using it" % [port, error_string(err)])


func _exit_tree() -> void:
	for p in _peers:
		p.udp.close()
	_peers.clear()


func _process(_delta: float) -> void:
	for p in _peers:
		var udp: PacketPeerUDP = p.udp
		while udp.get_available_packet_count() > 0:
			var data := udp.get_packet()
			packets += 1
			_last_packet_ms = Time.get_ticks_msec()
			for msg in parse(data):
				var addr: String = msg[0]
				var args: Array = msg[1]
				if not seen.has(addr):
					seen[addr] = 0
					if seen.size() <= 60:
						print("[osc] new address %s = %s (port %d)" % [addr, args, p.port])
				seen[addr] += 1
				if not args.is_empty():
					values[addr] = args[0]


func receiving() -> bool:
	return Time.get_ticks_msec() - _last_packet_ms < STALE_AFTER * 1000.0


## Eyelid openness as Vector2(left, right), or (-1, -1) if not available.
## Matches any address containing "EyeLid"/"Openness" plus Left/Right; a
## single unsided value is used for both eyes.
func eyelids() -> Vector2:
	if not receiving():
		return Vector2(-1, -1)
	var l := -1.0
	var r := -1.0
	var both := -1.0
	for addr in values:
		var a: String = addr.to_lower()
		if not (a.contains("eyelid") or a.contains("openness") or a.contains("eyeopen")):
			continue
		var v := float(values[addr])
		if a.contains("left"):
			l = v
		elif a.contains("right"):
			r = v
		else:
			both = v
	if l < 0.0 and r < 0.0 and both >= 0.0:
		return Vector2(both, both)
	if l < 0.0 or r < 0.0:
		return Vector2(-1, -1)
	return Vector2(l, r)


# ---------------------------------------------------------------- parsing

## Parses an OSC packet (message or bundle) into [[address, [args...]], ...].
static func parse(data: PackedByteArray) -> Array:
	var out: Array = []
	_parse_into(data, out)
	return out


static func _parse_into(data: PackedByteArray, out: Array) -> void:
	if data.size() >= 16 and data.slice(0, 7).get_string_from_ascii() == "#bundle":
		var pos := 16  # "#bundle\0" + 8-byte time tag
		while pos + 4 <= data.size():
			var n := _be_int(data, pos)
			pos += 4
			if n <= 0 or pos + n > data.size():
				return
			_parse_into(data.slice(pos, pos + n), out)
			pos += n
		return
	var r := _read_str(data, 0)
	var addr: String = r[0]
	if not addr.begins_with("/"):
		return
	r = _read_str(data, r[1])
	var tags: String = r[0]
	var pos: int = r[1]
	var args: Array = []
	if tags.begins_with(","):
		for c in tags.substr(1):
			match c:
				"f":
					if pos + 4 > data.size(): break
					args.append(_be_float(data, pos))
					pos += 4
				"i":
					if pos + 4 > data.size(): break
					args.append(_be_int(data, pos))
					pos += 4
				"d":
					if pos + 8 > data.size(): break
					var b := data.slice(pos, pos + 8)
					b.reverse()
					args.append(b.decode_double(0))
					pos += 8
				"s":
					var sr := _read_str(data, pos)
					args.append(sr[0])
					pos = sr[1]
				"T": args.append(true)
				"F": args.append(false)
	out.append([addr, args])


static func _read_str(data: PackedByteArray, pos: int) -> Array:
	var end := pos
	while end < data.size() and data[end] != 0:
		end += 1
	var s := data.slice(pos, end).get_string_from_ascii()
	var next := ((end + 1) + 3) & ~3
	return [s, next]


static func _be_int(data: PackedByteArray, pos: int) -> int:
	var b := data.slice(pos, pos + 4)
	b.reverse()
	return b.decode_s32(0)


static func _be_float(data: PackedByteArray, pos: int) -> float:
	var b := data.slice(pos, pos + 4)
	b.reverse()
	return b.decode_float(0)
