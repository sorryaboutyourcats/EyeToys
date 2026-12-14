class_name OscReceiver
extends Node
## Listens for OSC (Open Sound Control) messages on this PC. SteamVR sends the
## Steam Frame's eye data this way while streaming.
##
## What we've seen from SteamVR 2.19.5 (default OSC port 9000):
##   /avatar/parameters/LeftEyeLid, RightEyeLid   closed amount (0 = open!), same
##                                                 values as EyesClosedL/R below
##   /sl/xrfb/facew/EyesClosedL, EyesClosedR       closed amount, 0..1
##   /tracking/eye/EyesClosedAmount                closed amount, both eyes
##   /avatar/parameters/*EyeLidExpandedSqueeze     0.8 when relaxed (VRCFT style)
##   /avatar/parameters/*EyeSqueezeToggle, *EyeWidenToggle  ints
##   /avatar/parameters/LeftEyeX/Y, /sl/eyeTrackedGazePoint, /tracking/eye/CenterVecFull
## With SteamVR Settings > SteamLink > OSC Port = "Custom", Steam Link sends the
## full Meta-style face set on port 9015, which includes LidTightenerL/R
## (squint) and UpperLidRaiserL/R (wide eyes), if the headset provides them.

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


func close_ports() -> void:
	for p in _peers:
		(p.udp as PacketPeerUDP).close()
	_peers.clear()
	ports_open.clear()


func _exit_tree() -> void:
	close_ports()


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
					if seen.size() <= 200:
						print("[osc] new address %s = %s (port %d)" % [addr, args, p.port])
				seen[addr] += 1
				if not args.is_empty():
					values[addr] = args[0]


func receiving() -> bool:
	return Time.get_ticks_msec() - _last_packet_ms < STALE_AFTER * 1000.0


## First value of the first address ending with any of `suffixes` (case-insensitive), or null.
func value_ending(suffixes: Array) -> Variant:
	for suffix in suffixes:
		var sl: String = suffix.to_lower()
		for addr in values:
			if (addr as String).to_lower().ends_with(sl):
				return values[addr]
	return null


func _pair(left: Array, right: Array) -> Vector2:
	var l: Variant = value_ending(left)
	var r: Variant = value_ending(right)
	if l == null or r == null:
		return Vector2(-1, -1)
	return Vector2(float(l), float(r))


## Eyelid OPENNESS per eye, Vector2(left, right): 1 = open, 0 = shut.
## (-1, -1) when no eyelid data is arriving.
func eyelids() -> Vector2:
	if not receiving():
		return Vector2(-1, -1)
	var closed := _pair(["facew/EyesClosedL"], ["facew/EyesClosedR"])
	if closed.x < 0.0:
		closed = _pair(["/LeftEyeLid"], ["/RightEyeLid"])   # same closed-amount values on SteamVR 2.19
	if closed.x < 0.0:
		var both: Variant = value_ending(["EyesClosedAmount"])
		if both == null:
			return Vector2(-1, -1)
		closed = Vector2(float(both), float(both))
	return Vector2(1.0 - clampf(closed.x, 0.0, 1.0), 1.0 - clampf(closed.y, 0.0, 1.0))


## Squint strength per eye (0..1) from LidTightener (full face set on the
## "Custom" OSC port), or (-1, -1) if not sent.
func squint() -> Vector2:
	if not receiving():
		return Vector2(-1, -1)
	return _pair(["facew/LidTightenerL"], ["facew/LidTightenerR"])


## Wide-eye strength per eye (0..1) from UpperLidRaiser, or (-1, -1).
func widen() -> Vector2:
	if not receiving():
		return Vector2(-1, -1)
	return _pair(["facew/UpperLidRaiserL"], ["facew/UpperLidRaiserR"])


## Live values of eye-related addresses, for on-screen debugging.
func eye_debug_lines() -> PackedStringArray:
	var out := PackedStringArray()
	var keys := values.keys()
	keys.sort()
	for addr in keys:
		var a: String = addr
		var low := a.to_lower()
		if low.contains("lid") or low.contains("closed") or low.contains("squeeze") or low.contains("widen") or low.contains("brow") or low.contains("cheekraiser"):
			var v: Variant = values[addr]
			var shown := "%.2f" % float(v) if (v is float or v is int) else str(v)
			out.append("%s %s" % [a.get_file(), shown])
	return out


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
