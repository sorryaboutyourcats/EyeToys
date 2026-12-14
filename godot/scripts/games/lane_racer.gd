extends Node3D
## LANE RACER - an eyes-only street race through night traffic.
##   Eyes open = throttle (the wider, the more gas). Squint = ease off.
##   Both eyes closed = hard brake.
##   Look at a lane = the car slides over to it, lane by lane.
##   Optional manual gears: wink your RIGHT eye to shift up. Shift in the
##   green zone for a Perfect Shift (speed kick).
## Near misses (passing close at speed) give a speed kick: risk vs. reward.
## Horn (always on in level 1): wink your LEFT eye to honk. Cars with a green roof light (the
## same cars every run) pull over to the next lane when honked at.
## Leaderboard (scripts/racer/racer_board.gd): time + 10 s per crash (level 3: most catnip).
##
## The course (scripts/racer/racer_track.gd) has gentle curves, a fork where the
## road splits into two 2-lane branches, and a train crossing where the right
## lane has a ramp over the train. The player never steers: the world scrolls
## and turns under the car.
##
## Three looks (scripts/racer/racer_style.gd): cel, ps1, rain. Players get the saved one (rain by
## default); V on desktop cycles them (dev only).
##
## Levels (scripts/racer/racer_level.gd): the same rules in different worlds.
## Level 1 = the city described above. Level 2 = Koi River: a koi in an ink-wash
## painting, carp and catfish as traffic (one look: ink). No ramp and no horn
## there: the left wink is a LEAP (with a cooldown) over logs, rocks and a weir,
## the fork is 3 lanes + 1, and the koi paints a stroke on the water.
## Level 3 = Catnip Meadow: cats pushing mowers through catnip (every mower
## leaves a swath), a river as the jump, zoomies patches (one look: meadow).
## Pick the level with the Level card on the intro (setting laneracer/level);
## each level has its own course, traffic seeds and leaderboard.
## Desktop: mouse = gaze, Space = brake, S = squint, G = right wink.
## Dev: `-- --start=laneracer --racer-auto` drives itself (lane choice only);
## add `--racer-level=2` to pick the level without touching the saved setting.
## `--racer-nojump`: the autopilot never leaps (level 2), to see the obstacle crashes.
## Level 1 tests: `--racer-hold=N` (get into lane N before the ramp's 400 m sign), `--racer-revs` (manual, never
## shifts: the engine smokes, then blows), `--racer-revs-shift` (shifts a second after the smoke starts).

const ID := "laneracer"
const TITLE := "race"
const BLURB := "Eyes open = gas, closed = brake.\nLook at a lane to switch lanes.\nCity · koi river · catnip meadow."

const LANES := [-5.4, -1.8, 1.8, 5.4]
## The camera. These are level 1's and 2's values; a level can set its own (RacerLevel `camera`).
var CAR_Z := -10.0            # the car sits this far ahead of the player
var RIG_Y := 2.2              # the player's rig is raised to look over the car
var DESKTOP_PITCH := -12.0
## A level's traffic is the same every run (fair for the leaderboard): every
## random choice about traffic comes from RNGs seeded by the level
## (traffic_seed / queue_seed in RacerLevel), and rows are scheduled by track
## distance, not by frame timing.
const HONKABLE := 0.4         # share of traffic that pulls over when honked at (chosen by the seed)
const HONK_RANGE := 110.0     # metres ahead that a honk reaches
const HONK_COOL := 0.7
const KEYS := ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N",
	"O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z", "DEL", "OK"]
const GEARS := [16.0, 28.0, 41.0, 55.0, 72.0, 92.0]      # top speed per gear, m/s
const GEAR_ACCEL := [15.0, 12.5, 10.0, 8.2, 6.6, 5.0]
const BRAKE := 30.0
const SPAWN_Z := -330.0
const SHIFT_GREEN := [7600.0, 8800.0]
const JUMP_GRAVITY := 30.0
## Differential wink detector: easy to trigger (even while looking down or with
## sympathetic squint in the other eye), fires once per wink until the eye reopens,
## and suppresses blink/brake onset and asymmetric recovery.
const WINK_SHUT := 0.45
const WINK_OPEN := 0.45
const WINK_DIFF := 0.32
const WINK_REARM_OPEN := 0.58
const WINK_REARM_DIFF := 0.15
const WINK_HOLD := 0.055
const BLINK_VETO := 0.14
const STEER_OPEN_MIN := 0.68  # when open_to_steer is on, both eyes must be at least this open to switch lanes
const ADJACENT_LANES_ONLY := true  # restrict gaze lane switching & floor pads to current/adjacent lanes (±1)
const LANE_PICK_MAX_DX := 2.2  # max lateral distance (m) from a pickable lane center before gaze pick is ignored
const HYBRID_PICK_ZONE := true  # draw adjacent pads beside vehicle + invert unlock buffer so visual far bar always unlocks
## Lane picking: only gaze on the road between PICK_NEAR and PICK_FAR metres ahead of
## the car (the painted zone) changes lanes. Looking further down the road, or up at
## signs, locks the lanes (the zone turns grey) so you can look ahead freely.
## (Per level like the camera: RacerLevel `camera`.)
var PICK_NEAR := -3.0
var PICK_START := 3.5         # where the current-lane painted pad begins (just past the car's nose)
var PICK_ADJ_START := 3.5     # where adjacent-lane pads begin (extended beside vehicle in hybrid mode)
var PICK_FAR := 18.0
var PICK_DRAW_FAR := 18.0     # where the painted pads end (inside PICK_UNLOCK in hybrid mode)
var PICK_UNLOCK := 15.0       # once locked, look this close again to unlock (no flicker at the edge)
var PICK_BAR := 2.5           # depth of the bright line that marks the end of the zone
var PICK_Y := 0.05            # height of the pads above the road
var PICK_PLANE := 0.0         # the gaze is dropped onto this height (level 3: the pads float above the catnip)
var PICK_FRAME := false       # true: each pad is a full frame (near edge and solid sides), not just a fade towards the far bar
## The jump (per level: RacerLevel `jump`): take-off speed upwards = forward speed x JUMP_K, within JUMP_VY.
var JUMP_K := 0.17
var JUMP_VY := Vector2(10.0, 15.0)
var JUMP_G := JUMP_GRAVITY
## The ramp lane (3) stays free of traffic for this far before the rails.
## (Per level: RacerLevel `ramp_clear` / `ramp_evac`; the ramp's lane is the course's `ramp_lane`.)
var RAMP_CLEAR := 1000.0
var RAMP_EVAC := 1250.0       # traffic starts leaving the ramp lane this far out, so it is empty by RAMP_CLEAR
var RAMP_LANE := 3
var EVAC_LANE := 2            # where traffic leaving the ramp lane goes

## Set by main's autotest to try a level without changing the saved setting (0 = use the setting).
static var level_override := 0

var ctx
var level := 1
var L: Dictionary          # the level's definition (RacerLevel.def)
var veh: GDScript          # the level's vehicle builders (RacerCars / RacerFish)
var race_len := 3300.0
var car_p: Dictionary      # what veh.player() returned
var gaze: Gaze
var center: Vector3
var state := "intro"      # intro | countdown | race | finish
var state_t := 0.0
var manual := false
var horn := true            # left wink honks
var open_to_steer := false
var lwink_t := 0.0
var honk_cool := 0.0
var honks := 0
var blink_veto_t := 0.0
var lwink_state := {"t": 0.0, "fired": false}
var rwink_state := {"t": 0.0, "fired": false}
var initials := ""
var initials_typed := false
var name_pointer := ""      # main.pointer_hand as last shown on the initials panel
var name_panel: GazePanel
var name_cards: Array[GazePanel] = []
var online_run_id := ""
var run_splits: Array = []
var split_next := 0
var intro_meta: Dictionary = {}
var race_frames := 0
var race_eye_frames := 0
var race_forced_head := false
var race_used_xr := false
var autopilot := false
var auto_brake := false
var auto_lift := false
var auto_cool := false

var speed := 0.0
var dist := 0.0
var race_t := 0.0
var gear := 0
var rpm := 1000.0
var throttle := 0.0
var braking := false
var top_speed := 0.0
var crashes := 0
var near_misses := 0
var perfect_shifts := 0
var jumps := 0
var pickups := 0
## Level 2: no ramp. The level lists obstacles (RacerLevel `obstacles`) and a left
## wink makes the vehicle leap (RacerLevel `leap`: vy, gravity, cooldown, min_speed, clear, wink_s).
var has_ramp := true        # the level has the ramp / gate crossing at track.jump_s
var leap := {}              # empty = left wink is the horn
var leap_cool := 0.0
## Level 2 counts successful leaps, not crashes. A leap is successful the moment the koi's tail has passed an
## obstacle (or a fish that was right under it) having been high enough all the way across, without a crash on
## it. At most one per leap. Landing on the thing, or leaping near it, never counts.
var leaps_ok := 0
var leap_counted := false   # this leap has already been counted
var warm: Node3D            # shader / mesh warm-up (see _warm_up)
var warm_t := 0.0
var lwink_fired := false
var obstacles: Array = []   # {s, depth, lanes, kind, hit, warned}
var no_jump := false        # dev (--racer-nojump): the autopilot never leaps
## Level 3: the left wink is a boost (RacerLevel `boost`: add m/s, time, cooldown, wink_s).
var boost := {}
var boost_t := 0.0          # seconds left of the current boost
var boost_b := 0.0          # the speed it is adding right now
var boost_cool := 0.0
var boosts := 0
var overlaps := 0           # (dev) traffic-on-traffic overlaps seen by the autopilot's check
var overlap_seen := {}
var frametimes := false     # dev (--racer-frametimes)
var ft: Array = []
var ft_wall: Array = []
var ft_notes: Array = []
var no_gap := false         # dev (--racer-nogap): traffic does not keep its distance (to prove the overlap check)
var turned := 0             # traffic that has turned off into a cross street
var auto_hold := -1         # dev (--racer-hold=N): the autopilot keeps to lane N until the ramp's first warning sign
var warn_logged := -1
## Manual gears: holding the engine on the rev limiter overheats it (smoke, then it blows up).
const HOT_SMOKE := 2.7      # seconds on the limiter before it smokes
const HOT_BLOW := 5.7       # ... before it explodes
var rev_hot := 0.0
var hot_warn_t := 0.0
var blown := 0
var revs_shift := false     # dev (--racer-revs-shift): ... and shifts up one second after the smoke starts
var was_hot := false
var rpm_log_t := 0.0
var hold_revs := false      # dev (--racer-revs): the autopilot plays manual and never shifts up
var smoke: CPUParticles3D
var blast: CPUParticles3D
var ramp_seen := 0.0        # (dev) see _update_traffic
var count_mark := 0         # hundreds of metres counted so far (level 3's catnip)
var count_pulse := 0.0      # the HUD counter glows for a moment at each hundred
var auto_clear := false     # (autopilot) nothing close ahead in our lane: a boost is safe
var paint: MeshInstance3D   # the painted trail (looks with a paint_spec)
var paint_mesh: ImmediateMesh
var paint_pts: Array = []   # [s, x, pen down], newest first
var live_traffic := false   # the level's traffic is animated every frame (veh.tick)
var invuln := 0.0
var wink_t := 0.0
var wink_cool := 0.0

var style: RacerStyle
var track: RacerTrack
var city: RacerCity
var world: Node3D           # everything in track coordinates; scrolled and turned every frame
var sky_ring: Node3D        # distant skyline + moonlight: turns with the track, never moves
var fx: Node3D              # per-style extras (outline pass, rain, lights)
var car: Node3D
var car_body: Node3D
var car_mirror: MeshInstance3D
var car_brake: Node3D
var car_ground_fx: Array = []
var car_x := -1.8
var car_vx := 0.0
var car_y := 0.0
var car_vy := 0.0
var airborne := false
var on_ramp := false
var ramp_decided := false
var gate_hit := false
var land_t := 9.0
var fork_side := -1.0
var lane_target := 1
var gaze_lane := 1
var gaze_lane_t := 0.0
var gaze_ahead := false     # looking past the pick zone: lanes locked
var gaze_hover := -1
var gaze_pick_vis := 0.0  # 0..1 proximity-based indicator visibility (1 in zone, barely visible when looking ahead)
var picker: MeshInstance3D
var picker_mesh: ImmediateMesh
var pick_fill: Array[Color] = [Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0)]
var pick_bar: Array[Color] = [Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0)]
var trail: MeshInstance3D
var trail_mesh: ImmediateMesh
var trail_pts: Array = []   # [time, s, x, y], newest first
var trail_clock := 0.0
var rig_x := -1.8
var crash_flash := 0.0

var traffic: Array = []
var next_row := 140.0
var trng := RandomNumberGenerator.new()    # traffic rows (seeded: same traffic every run)
var qrng := RandomNumberGenerator.new()    # the cars queued at the train gate
var queue_spawned := false
var train_t := 0.0
var bell_t := 0.0
var horn_stage := 0
var anchor: Node3D          # follows the rig; holds the dashboard
var dash: GazePanel
var eye_hud_on := false
var eye_hud: Node3D
var eye_hud_eyes: Array = []
var msg_panel: GazePanel
var msg_t := 0.0
var rpm_fill: MeshInstance3D
var rpm_fill_mat: StandardMaterial3D
var green_zone: MeshInstance3D
var intro_panel: GazePanel
var intro_cards: Array[GazePanel] = []
var engine_level := 1.0     # (fades out past the finish line)
var air_mute := 0.0         # 0..1: the engine sound is muted while the vehicle is in the air
var engine: AudioStreamPlayer    # EngineSound, WaterSound or MowerSound (same controls: rpm, throttle, level)
var _env_saved := {}
var _sun: DirectionalLight3D


func start(p_ctx) -> void:
	ctx = p_ctx
	gaze = ctx.gaze
	center = gaze.head_origin
	autopilot = "--racer-auto" in OS.get_cmdline_user_args()
	no_jump = "--racer-nojump" in OS.get_cmdline_user_args()
	no_gap = "--racer-nogap" in OS.get_cmdline_user_args()
	frametimes = "--racer-frametimes" in OS.get_cmdline_user_args()
	hold_revs = "--racer-revs" in OS.get_cmdline_user_args() or "--racer-revs-shift" in OS.get_cmdline_user_args()
	revs_shift = "--racer-revs-shift" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--racer-hold="):
			auto_hold = int(a.trim_prefix("--racer-hold="))
	level = current_level()
	L = RacerLevel.def(level)
	veh = L.vehicles
	race_len = L.race_len
	var cam: Dictionary = L.get("camera", {})
	CAR_Z = cam.get("car_z", CAR_Z)
	RIG_Y = cam.get("rig_y", RIG_Y)
	DESKTOP_PITCH = cam.get("desktop_pitch", DESKTOP_PITCH)
	PICK_NEAR = cam.get("pick_near", PICK_NEAR)
	PICK_START = cam.get("pick_start", PICK_START)
	PICK_FAR = cam.get("pick_far", PICK_FAR)
	PICK_UNLOCK = cam.get("pick_unlock", PICK_UNLOCK)
	PICK_BAR = cam.get("pick_bar", PICK_BAR)
	PICK_Y = cam.get("pick_y", PICK_Y)
	PICK_FRAME = cam.get("pick_frame", PICK_FRAME)
	var jump: Dictionary = L.get("jump", {})
	JUMP_K = jump.get("k", JUMP_K)
	JUMP_VY = jump.get("vy", JUMP_VY)
	JUMP_G = jump.get("gravity", JUMP_G)
	has_ramp = L.get("ramp", true)
	RAMP_CLEAR = L.get("ramp_clear", RAMP_CLEAR)
	RAMP_EVAC = L.get("ramp_evac", RAMP_EVAC)
	RAMP_LANE = (L.course as Dictionary).get("ramp_lane", 3)
	EVAC_LANE = RAMP_LANE - 1
	PICK_PLANE = cam.get("pick_plane", PICK_PLANE)
	if cam.has("pick_deg"):
		# The pick zone given as angles below the horizon (seen from a standing player's eyes, 1.6 m above
		# the rig): it then takes the same part of the view whatever the camera's height and distance.
		var deg: Dictionary = cam.pick_deg
		var h := RIG_Y + 1.6 - PICK_PLANE
		var ahead := func(a: float) -> float: return h / tan(deg_to_rad(a)) + CAR_Z
		PICK_NEAR = ahead.call(deg.near)
		PICK_START = ahead.call(deg.start)
		PICK_FAR = ahead.call(deg.far)
		PICK_UNLOCK = ahead.call(deg.unlock)
		PICK_BAR = PICK_FAR - float(ahead.call(deg.bar))
		print("[racer] pick zone from angles: near %.1f start %.1f far %.1f unlock %.1f bar %.1f m ahead" % [PICK_NEAR, PICK_START, PICK_FAR, PICK_UNLOCK, PICK_BAR])
	var pz := resolve_pick_zone({
		"near": PICK_NEAR, "start": PICK_START, "far": PICK_FAR, "unlock": PICK_UNLOCK, "bar": PICK_BAR,
	}, HYBRID_PICK_ZONE)
	PICK_NEAR = pz.near
	PICK_START = pz.start
	PICK_ADJ_START = pz.adj_start
	PICK_DRAW_FAR = pz.draw_far
	PICK_UNLOCK = pz.unlock
	PICK_FAR = pz.far
	PICK_BAR = pz.bar
	leap = L.get("leap", {})
	boost = L.get("boost", {})
	JUMP_G = leap.get("gravity", JUMP_G)
	for o: Dictionary in L.get("obstacles", []):
		var ob := o.duplicate()
		ob["hit"] = false
		ob["warned"] = false
		obstacles.append(ob)
	live_traffic = L.get("live_traffic", false)
	manual = L.gears and (UI.get_setting("laneracer", "manual", false) or hold_revs)
	horn = L.get("horn", true)      # where a level has a horn it is always on (no option)
	open_to_steer = bool(UI.get_setting("laneracer", "open_to_steer", false))
	trng.seed = L.traffic_seed
	qrng.seed = L.queue_seed
	ctx.set_env_props_visible(false)
	var env: Environment = ctx.environment
	for p in RacerStyle.ENV_PROPS:
		_env_saved[p] = env.get(p)
	for c in ctx.get_children():
		if c is DirectionalLight3D and c.visible:
			_sun = c
			_sun.visible = false
	if not gaze.xr_active:
		ctx.desktop_camera.rotation.x = deg_to_rad(DESKTOP_PITCH)

	track = RacerTrack.new(race_len + 700.0, L.course)
	city = (L.world as GDScript).new(track, race_len)
	city.set_obstacles(obstacles)
	world = Node3D.new()
	add_child(world)
	sky_ring = Node3D.new()
	add_child(sky_ring)
	anchor = Node3D.new()
	add_child(anchor)
	picker_mesh = ImmediateMesh.new()
	picker = MeshInstance3D.new()
	picker.mesh = picker_mesh
	picker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(picker)
	trail_mesh = ImmediateMesh.new()
	trail = MeshInstance3D.new()
	trail.mesh = trail_mesh
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trail)
	paint_mesh = ImmediateMesh.new()
	paint = MeshInstance3D.new()
	paint.mesh = paint_mesh
	paint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(paint)

	ctx.set_rig_offset(Vector3(rig_x, RIG_Y, 0))
	anchor.position = Vector3(rig_x, RIG_Y, 0)
	var styles: Array = L.styles
	var look: String = L.default_style
	if styles.size() > 1:
		look = UI.get_setting("laneracer", "style", look)      # only level 1 has a choice; it keeps its own setting
		if not look in styles:
			look = L.default_style
	_apply_style(look)
	_build_dashboard()
	if L.gears:
		_build_smoke()
	_warm_up()
	match L.sound.get("engine", "engine"):
		"water": engine = WaterSound.new()
		"mower": engine = MowerSound.new()
		_: engine = EngineSound.new()
	add_child(engine)
	_place_world()
	_show_intro()
	if autopilot:
		_start_countdown()


## The level to play: main's autotest override, `--racer-level=N`, or the saved setting.
static func current_level() -> int:
	var n: int = level_override
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--racer-level="):
			n = int(a.trim_prefix("--racer-level="))
	if n <= 0:
		n = int(UI.get_setting("laneracer", RacerLevel.SETTING, 1))
	return n if RacerLevel.DEFS.has(n) else 1


## Compute effective lane-picking distances from base level camera settings.
## When `hybrid` is true:
##  - adjacent lane pads extend back beside the vehicle (`adj_start`), matching the reliable steep-angle zone
##  - visual pads end (`draw_far`) closer than `unlock`, so glancing at ANY part of a pad (even its bright far bar) unlocks steering
static func resolve_pick_zone(base: Dictionary, hybrid: bool) -> Dictionary:
	var out := {
		"near": float(base.near),
		"start": float(base.start),
		"adj_start": float(base.start),
		"draw_far": float(base.far),
		"unlock": float(base.unlock),
		"far": float(base.far),
		"bar": float(base.bar),
	}
	if hybrid:
		out.adj_start = maxf(float(base.near) + 0.3, -2.5)
		out.draw_far = minf(float(base.far) - 4.0, float(base.unlock) - 1.5)
		out.unlock = float(base.unlock) + 1.5
		out.far = float(base.far) + 2.0
		out.bar = minf(float(base.bar), 2.0)
	return out


## Continuous 0..1 visibility for the lane indicators based on eye distance from the pick zone.
## 1.0 inside the zone; smoothly fades down to ~0.06 ("barely visible") as gaze moves ahead toward the horizon,
## and to 0.0 when looking high above the horizon or far off to the sides.
static func picker_visibility(in_zone: bool, ahead: float, d_y: float, draw_far: float, near: float, lat_err: float) -> float:
	if in_zone:
		return 1.0
	if d_y > -0.012:
		return lerpf(0.06, 0.0, clampf((d_y + 0.012) / 0.18, 0.0, 1.0))
	var over := maxf(0.0, ahead - draw_far)
	var under := maxf(0.0, near - ahead)
	var far_t := pow(1.0 - clampf(over / 35.0, 0.0, 1.0), 1.8)
	var near_t := 1.0 - clampf(under / 4.0, 0.0, 1.0)
	var lat_over := maxf(0.0, lat_err - LANE_PICK_MAX_DX)
	var lat_t := 1.0 - clampf(lat_over / 5.0, 0.0, 1.0)
	return lerpf(0.06, 1.0, far_t * near_t) * lat_t


## Play a level sound: levels can rename the game's sounds (bell -> temple bell, honk -> bloop...).
func _snd(sound: String, n := 1.0) -> void:
	ctx.sfx.play(L.sound.get(sound, sound), n)


func stop() -> void:
	engine.stop()
	var env: Environment = ctx.environment
	for p in _env_saved:
		env.set(p, _env_saved[p])
	if _sun:
		_sun.visible = true
	if not gaze.xr_active:
		ctx.desktop_camera.rotation.x = 0.0


# ---------------------------------------------------------------- style

## (Re)build every visual with the given look. Game state is untouched, so this
## also works in the middle of a race (short hitch).
func _apply_style(id: String) -> void:
	RacerStyle.palette = L.get("palette", {})
	style = RacerStyle.new(id)
	style.apply_environment(ctx.environment)
	city.set_style(style, world)
	city.update(dist, 99)
	for c in sky_ring.get_children():
		c.queue_free()
	city.build_skyline(sky_ring)

	if car:
		car.queue_free()
	var p: Dictionary = veh.player(style)
	car_p = p
	car = p.root
	car_body = p.body
	car_mirror = p.mirror
	car_brake = p.brake
	car_ground_fx = p.ground_fx
	add_child(car)
	for t in traffic:
		(t.node as Node3D).queue_free()
		t.node = _car_node(t)
		world.add_child(t.node)
	picker.material_override = style.ribbon("picker")
	trail.material_override = style.ribbon("trail")
	paint.material_override = style.ribbon("paint")

	if fx:
		fx.queue_free()
	fx = Node3D.new()
	add_child(fx)
	match style.id:
		"cel":
			# Ink outlines: one full-screen pass.
			var q := QuadMesh.new()
			q.size = Vector2(1, 1)
			var o := MeshInstance3D.new()
			o.mesh = q
			var om := ShaderMaterial.new()
			om.shader = RacerStyle.shader("OUTLINE")
			om.render_priority = -20
			o.material_override = om
			o.custom_aabb = AABB(Vector3(-1e4, -1e4, -1e4), Vector3(2e4, 2e4, 2e4))
			o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			fx.add_child(o)
		"rain":
			_build_rain()
	print("[racer] style: ", style.id)


func _build_rain() -> void:
	# Light for the lit (non-emissive) surfaces: cool moon, warm street glow, underglow.
	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-55, 160, 0)
	moon.light_color = Color(0.5, 0.6, 1.0)
	moon.light_energy = 0.85
	fx.add_child(moon)
	for sx: float in [-1.0, 1.0]:
		var ol := OmniLight3D.new()
		ol.light_color = Color(1.0, 0.62, 0.3) if sx < 0 else Color(1.0, 0.3, 0.7)
		ol.light_energy = 4.0
		ol.omni_range = 22.0
		ol.position = Vector3(sx * 7.0, 7.0, CAR_Z - 4.0)
		fx.add_child(ol)
	var ug := OmniLight3D.new()
	ug.light_color = Color(0.1, 0.9, 1.0)
	ug.light_energy = 2.5
	ug.omni_range = 5.0
	ug.position = Vector3(0, 0.3, 0)
	car.add_child(ug)


func _cycle_style() -> void:
	if (L.styles as Array).size() < 2:
		return             # this level has one look
	var id := RacerStyle.next_id(style.id)
	UI.set_setting("laneracer", "style", id)
	_apply_style(id)
	_place_world()
	if state != "intro":
		_msg("Style: %s" % RacerStyle.NAMES[id], 1.0)


## (Dev) V on desktop cycles the look. Players get the saved look (rain by default): there is no style
## card and no controller button any more.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		_cycle_style()


# ---------------------------------------------------------------- world placement

## True when lane is either the current lane or immediately adjacent (±1), or always true when disabled.
static func lane_is_adjacent(lane: int, cur_lane: int, adjacent_only: bool) -> bool:
	return true if not adjacent_only else absi(lane - cur_lane) <= 1


## Nearest lane index to the car's current lateral position.
func _current_lane() -> int:
	var best := 0
	for i in range(1, LANES.size()):
		if absf(car_x - (LANES[i] as float)) < absf(car_x - (LANES[best] as float)):
			best = i
	return best


## True when a lane can currently be picked/shown on the floor indicator.
func _lane_pickable(l: int) -> bool:
	return _lane_ok(l) and lane_is_adjacent(l, _current_lane(), ADJACENT_LANES_ONLY)


## True while the median (or the ramp) walls off some lanes.
func _lane_ok(l: int) -> bool:
	if airborne or on_ramp:
		return l == RAMP_LANE if has_ramp else l == lane_target      # a leap finishes the lane change it started in
	if track.split(dist) > 0.05 and ((LANES[l] as float) > track.fork_x) != (car_x > track.fork_x):
		return false
	var d := track.jump_s - dist
	if ramp_decided and d > -8.0 and l == RAMP_LANE:
		return false       # beside the ramp: its side is a wall
	return true


## Put the world so the car's spot on the track is at (0, 0, CAR_Z), road tangent along -Z.
func _place_world() -> void:
	if absf(car_x - track.fork_x) > 0.3 or track.split(dist) <= 0.05:
		fork_side = -1.0 if car_x < track.fork_x else 1.0
	var frame := track.xf(dist, fork_side)
	world.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0, CAR_Z)) * frame.affine_inverse()
	var yaw := world.transform.basis.get_euler().y
	sky_ring.rotation.y = yaw
	style.set_light_yaw(yaw)
	(ctx.environment as Environment).sky_rotation = Vector3(0, yaw, 0)
	city.update(dist)


## Track distance of something at relative road position z (same convention as traffic.z).
func _s_at(z: float) -> float:
	return dist + (CAR_Z - z)


func _emissive(c: Color, rp := 1) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = c
	m.disable_fog = true
	m.render_priority = rp
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


# ---------------------------------------------------------------- HUD

## Panels hang from `anchor` (which rides with the raised rig). The dashboard sits
## just above the horizon so it never covers the road or the car below.
func _build_dashboard() -> void:
	var c := Vector3(0, center.y, 0)
	if L.get("hud", "") == "count":      # just the count, really big (level 3's catnip)
		dash = GazePanel.new(Vector2(1.3, 0.34), "0", 170, Color(0, 0, 0, 0))
		dash.label.outline_size = 36
		dash.label.outline_modulate = Color(0.1, 0.16, 0.08, 0.9)
	else:
		dash = GazePanel.new(Vector2(1.3, 0.2), "", 34, Color(0.02, 0.02, 0.05, 0.65))
	anchor.add_child(dash)
	dash.position = UI.place(c, 0.0, 0.0, 9.0, 3.2)
	dash.look_at(anchor.to_global(c), Vector3.UP, true)
	var bar_bg := _box(dash, Vector3(1.1, 0.045, 0.005), Vector3(0, -0.14, 0), _emissive(Color(0.12, 0.12, 0.15), 1))
	bar_bg.name = "rpm_bg"
	green_zone = _box(dash, Vector3(1.1 * (SHIFT_GREEN[1] - SHIFT_GREEN[0]) / 8000.0, 0.05, 0.004), Vector3(-0.55 + 1.1 * ((SHIFT_GREEN[0] + SHIFT_GREEN[1]) * 0.5 - 1000.0) / 8000.0, -0.14, 0.002), _emissive(Color(0.1, 0.6, 0.2), 2))
	rpm_fill_mat = _emissive(Color(1.5, 1.2, 0.3), 3)
	rpm_fill = _box(dash, Vector3(1.1, 0.03, 0.006), Vector3(0, -0.14, 0.006), rpm_fill_mat)
	msg_panel = GazePanel.new(Vector2(1.6, 0.22), "", 64, Color(0, 0, 0, 0))
	anchor.add_child(msg_panel)
	msg_panel.position = UI.place(c, 0.0, 0.0, 2.5, 6.0)
	msg_panel.look_at(anchor.to_global(c), Vector3.UP, true)
	msg_panel.label.outline_size = 12
	msg_panel.label.outline_modulate = Color(0, 0, 0, 0.8)
	eye_hud_on = bool(UI.get_setting("laneracer", "eye_hud", false))
	if eye_hud_on:
		_build_eye_hud()


func _eye_hud_quad(parent: Node3D, size: Vector2, pos: Vector3, mat: Material, rp := 1) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	mi.mesh = q
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	if mat is StandardMaterial3D:
		(mat as StandardMaterial3D).render_priority = rp
	return mi


func _build_eye_hud() -> void:
	eye_hud = Node3D.new()
	eye_hud.position = Vector3(0.0, 0.29 if L.get("hud", "") == "count" else 0.22, 0.0)
	dash.add_child(eye_hud)
	eye_hud_eyes.clear()
	_eye_hud_quad(eye_hud, Vector2(0.46, 0.17), Vector3(0, 0, 0.001), UI.unshaded(Color(0.03, 0.04, 0.08, 0.78)), 1)
	for side in [-1.0, 1.0]:
		var ex := Node3D.new()
		ex.position = Vector3(side * 0.115, 0.0, 0.0)
		eye_hud.add_child(ex)
		var rim_mat := UI.unshaded(Color(0.35, 0.9, 1.0))
		_eye_hud_quad(ex, Vector2(0.145, 0.115), Vector3(0, 0, 0.002), rim_mat, 2)
		_eye_hud_quad(ex, Vector2(0.125, 0.095), Vector3(0, 0, 0.003), UI.unshaded(Color(0.95, 0.96, 0.98)), 3)
		var iris := Node3D.new()
		iris.position = Vector3(0, 0, 0.004)
		ex.add_child(iris)
		_eye_hud_quad(iris, Vector2(0.056, 0.056), Vector3.ZERO, UI.unshaded(Color(0.2, 0.7, 0.85)), 4)
		_eye_hud_quad(iris, Vector2(0.028, 0.028), Vector3(0, 0, 0.001), UI.unshaded(Color(0.05, 0.06, 0.09)), 5)
		var lid := _eye_hud_quad(ex, Vector2(0.13, 0.10), Vector3(0, 0.048, 0.006), UI.unshaded(Color(0.16, 0.19, 0.28)), 6)
		lid.scale.y = 0.001
		eye_hud_eyes.append({"rim": rim_mat, "iris": iris, "lid": lid})


func _update_eye_hud() -> void:
	var op: Vector2 = ctx.eye_openness()
	var ang := gaze.to_head_angles(gaze.raw_dir if gaze.source == "eyes" else gaze.dir)
	var px := clampf(ang.x / 22.0, -1.0, 1.0) * 0.030
	var py := clampf(ang.y / 22.0, -1.0, 1.0) * 0.016
	var col := Color(0.35, 0.9, 1.0)
	if braking:
		col = Color(1.0, 0.25, 0.25)
	elif bool(lwink_state.fired) or bool(rwink_state.fired):
		col = Color(0.4, 1.0, 0.55)
	elif throttle < 0.85:
		col = Color(1.0, 0.78, 0.25)
	for i in 2:
		var e: Dictionary = eye_hud_eyes[i]
		var shut := clampf(1.0 - (op.x if i == 0 else op.y), 0.0, 1.0)
		(e.lid as MeshInstance3D).scale.y = maxf(shut, 0.001)
		(e.lid as MeshInstance3D).position.y = 0.048 * (1.0 - shut)
		(e.iris as Node3D).position = Vector3(px, py, 0.004)
		(e.rim as StandardMaterial3D).albedo_color = col


func _msg(text: String, secs := 1.2, color := Color(1, 1, 1)) -> void:
	msg_panel.set_text(text)
	msg_panel.label.modulate = color
	msg_t = secs


func _update_dashboard() -> void:
	var kmh: float = speed * 3.6 * float(L.speed_scale)
	var left := maxf(0.0, race_len - dist)
	if L.get("hud", "") == "count":
		dash.set_text(_thousands(city.mowed))
		count_pulse = maxf(0.0, count_pulse - get_process_delta_time() * 2.5)
		dash.label.modulate = Color(1, 1, 1).lerp(Color(0.8, 1.0, 0.45), count_pulse)
	elif L.gears:
		var show_shift := can_shift_up(manual, gear)
		var gear_txt := "%d%s" % [gear + 1, " (wink R)" if show_shift else ""]
		dash.set_text("%s    gear %s\n%s left    %s    crashes %d" % [UI.fmt_speed(kmh / 3.6), gear_txt, UI.fmt_dist(left), _fmt_time(race_t), crashes])
	else:
		var count: String = ("    %s" % (str(L.text.count) % _thousands(city.mowed))) if L.text.has("count") else ""
		var third := ("leaps %d" % leaps_ok) if L.get("hud", "") == "leaps" else ("crashes %d" % crashes)
		dash.set_text("%s%s\n%s left    %s    %s" % [UI.fmt_speed(kmh / 3.6), count, UI.fmt_dist(left), _fmt_time(race_t), third])
		count_pulse = maxf(0.0, count_pulse - get_process_delta_time() * 2.5)
		dash.label.modulate = Color(1, 1, 1).lerp(Color(0.75, 1.0, 0.5), count_pulse)
	var show_shift := can_shift_up(manual, gear)
	var frac := clampf((rpm - 1000.0) / 8000.0, 0.0, 1.0)
	rpm_fill.scale = Vector3(maxf(frac, 0.001), 1, 1)
	rpm_fill.position.x = -0.55 + 0.55 * frac
	var in_green := rpm >= SHIFT_GREEN[0] and rpm <= SHIFT_GREEN[1]
	rpm_fill_mat.albedo_color = Color(0.3, 2.0, 0.5) if (show_shift and in_green) else (Color(2.5, 0.2, 0.2) if rpm > 8800.0 else Color(1.5, 1.2, 0.3))
	if rev_hot > HOT_SMOKE and fmod(rev_hot, 0.3) < 0.15:      # overheating: the rev bar flashes
		rpm_fill_mat.albedo_color = Color(3.0, 3.0, 3.0)
	green_zone.visible = show_shift
	if not L.gears:      # no gears, no rev counter
		rpm_fill.visible = false
		dash.get_node("rpm_bg").visible = false
	if eye_hud_on and is_instance_valid(eye_hud):
		_update_eye_hud()


## 12345.6 -> "12,345"
static func _thousands(v: float) -> String:
	var s := str(int(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


static func _fmt_time(t: float) -> String:
	return "%d:%04.1f" % [int(t) / 60, fmod(t, 60.0)]


# ---------------------------------------------------------------- intro

func _show_intro() -> void:
	state = "intro"
	ctx.in_game_menu = true
	var c := Vector3(0, center.y, 0)
	var lids_ok: bool = ctx.has_eyelid_data() or not gaze.xr_active
	var note := "" if (level != 1 or lids_ok) else "\n(No eyelid data: gas is automatic, close your eyes to brake.\nTurn on OSC in SteamVR's Steam Link settings for full control.)"
	var best := RacerBoard.best(level)
	var local_txt := "" if best.is_empty() else "Local: %s %s" % [best.name, RacerBoard.show(level, RacerBoard.value(level, best))]
	var rule := "Time + 10 s per crash."
	if RacerBoard.mode(level) == "nip":
		rule = "A crash costs %d m of catnip." % int(L.get("crash_nip", 0))
	intro_meta = {"rule": rule, "local_txt": local_txt, "note": note}
	intro_panel = GazePanel.new(Vector2(1.6, 0.56), _intro_text(), 26)
	anchor.add_child(intro_panel)
	intro_panel.position = UI.place(c, 0.0, 0.0, 11.0, 2.4)
	intro_panel.look_at(anchor.to_global(c), Vector3.UP, true)
	dash.visible = false
	if not autopilot and not ctx.autotest:
		RacerBoard.fetch_online(self, level, func(ok: bool, _data: Dictionary) -> void:
			if ok and state == "intro" and is_instance_valid(intro_panel):
				intro_panel.set_text(_intro_text()))
	# Big cards, well apart: Start in the middle; below it Gears (where the level has them), Next level, and Exit at the bottom.
	var solid := Color(0.08, 0.09, 0.13, 0.96)
	var start_card := GazePanel.new(Vector2(0.8, 0.28), "Start", 64, solid)
	ctx.add_card(anchor, start_card, 1.3, _start_countdown)
	start_card.position = UI.place(c, 0.0, 0.0, -3.5, 2.4)
	intro_cards.append(start_card)
	if L.gears:
		var gears_card := GazePanel.new(Vector2(0.7, 0.24), "", 40, solid)
		var set_gears_text := func():
			gears_card.set_text("Gears: MANUAL" if manual else "Gears: AUTO")
		set_gears_text.call()
		ctx.add_card(anchor, gears_card, 1.3, func():
			manual = not manual
			UI.set_setting("laneracer", "manual", manual)
			set_gears_text.call())
		gears_card.position = UI.place(c, 0.0, -11.0, -12.0, 2.4)
		intro_cards.append(gears_card)
	var level_card := GazePanel.new(Vector2(0.7, 0.24), "Next level", 40, solid)
	ctx.add_card(anchor, level_card, 1.4, _next_level)
	level_card.position = UI.place(c, 0.0, 11.0 if L.gears else 0.0, -12.0, 2.4)
	intro_cards.append(level_card)
	var exit_card := GazePanel.new(Vector2(0.6, 0.22), "Exit", 40, solid)
	ctx.add_card(anchor, exit_card, 1.5, ctx.show_menu)
	exit_card.position = UI.place(c, 0.0, 0.0, -20.0, 2.4)
	intro_cards.append(exit_card)
	for card in intro_cards:
		card.look_at(anchor.to_global(c), Vector3.UP, true)


func _intro_text() -> String:
	var w := RacerBoard.online_best(level)
	var world_txt := "" if w.is_empty() else "World: %s %s" % [str(w.get("name", "???")), RacerBoard.show(level, RacerBoard.value(level, w))]
	var local_txt: String = str(intro_meta.get("local_txt", ""))
	var rec_parts: Array[String] = []
	if world_txt != "":
		rec_parts.append(world_txt)
	if local_txt != "":
		rec_parts.append(local_txt)
	var rec_line := "" if rec_parts.is_empty() else "\n" + "  ·  ".join(rec_parts)
	return "RACE  ·  LEVEL %d: %s\n%s\n%s%s%s" % [level, str(L.name).to_upper(), L.text.intro, str(intro_meta.get("rule", "")), rec_line, str(intro_meta.get("note", ""))]


## The Level card: save the next level and restart the game in it.
func _next_level() -> void:
	if state != "intro":
		return
	var n := level % RacerLevel.COUNT + 1
	UI.set_setting("laneracer", RacerLevel.SETTING, n)
	print("[racer] level -> %d" % n)
	ctx.start_game.call_deferred(ctx.current_game)


func _start_countdown() -> void:
	if state != "intro":
		return
	ctx.in_game_menu = false
	for c in intro_cards:
		ctx.remove_card(c)
	intro_cards.clear()
	intro_panel.queue_free()
	dash.visible = true
	state = "countdown"
	state_t = 0.0
	online_run_id = ""
	run_splits = []
	split_next = 0
	race_frames = 0
	race_eye_frames = 0
	race_forced_head = gaze.force_head
	race_used_xr = gaze.xr_active
	if gaze.xr_active and not gaze.force_head and not autopilot and not ctx.autotest:
		RacerBoard.start_online_run(self, level, func(rid: String) -> void:
			online_run_id = rid)
	print("[racer] start level %d (manual gears: %s, horn: %s, eyelid data: %s, style: %s)" % [level, manual, horn, ctx.has_eyelid_data(), style.id])


# ---------------------------------------------------------------- input

## Single-eye wink step with differential threshold, hysteresis re-arm, and blink veto.
## Returns true once per wink until `shut` reopens past WINK_REARM_OPEN or the asymmetry drops.
static func step_wink(shut: float, open_other: float, dt: float, hold: float, vetoed: bool, s: Dictionary) -> bool:
	var active := not vetoed and shut < WINK_SHUT and open_other > WINK_OPEN and (open_other - shut) > WINK_DIFF
	var triggered := false
	if active:
		s["t"] = float(s.t) + dt
		if float(s.t) > hold and not bool(s.fired):
			s["fired"] = true
			triggered = true
	else:
		s["t"] = maxf(0.0, float(s.t) - dt * 2.0)
		if shut > WINK_REARM_OPEN or (open_other - shut) < WINK_REARM_DIFF:
			s["fired"] = false
	return triggered


static func can_steer_with_eyes(op: Vector2, open_required: bool) -> bool:
	if not open_required:
		return true
	return op.x >= STEER_OPEN_MIN and op.y >= STEER_OPEN_MIN


## True when the player can still shift up (manual mode and below top gear).
static func can_shift_up(is_manual: bool, cur_gear: int) -> bool:
	return is_manual and cur_gear < GEARS.size() - 1


## True while Level 2 leaps can be triggered and counted (during the race and the post-finish coast).
static func leap_active_state(st: String) -> bool:
	return st == "race" or st == "finish"


func _eyes() -> void:
	var dt := get_process_delta_time()
	var op: Vector2 = ctx.eye_openness()
	braking = (op.x < 0.3 and op.y < 0.3) or (autopilot and auto_brake)
	# Throttle follows the more-open eye, so a wink doesn't cut the gas.
	throttle = 0.0 if braking else clampf((maxf(op.x, op.y) - 0.3) / 0.5, 0.0, 1.0)
	if autopilot and auto_lift:
		throttle = 0.0
	if autopilot and auto_cool and not braking:
		throttle = minf(throttle, 0.5)
	var both_shut := op.x < 0.35 and op.y < 0.35
	if both_shut:
		blink_veto_t = BLINK_VETO
		lwink_state["t"] = 0.0
		rwink_state["t"] = 0.0
	else:
		blink_veto_t = maxf(0.0, blink_veto_t - dt)
	var vetoed := both_shut or blink_veto_t > 0.0
	# Right-eye wink: right shut, left open -> manual shift up.
	wink_cool = maxf(0.0, wink_cool - dt)
	if step_wink(op.y, op.x, dt, WINK_HOLD, vetoed, rwink_state) and wink_cool <= 0.0 and manual and state == "race":
		wink_cool = 0.45
		_shift_up()
	# Left-eye wink: left shut, right open -> leap (level 2), boost (level 3), or honk (level 1).
	honk_cool = maxf(0.0, honk_cool - dt)
	var lwink_hold := WINK_HOLD
	if not leap.is_empty():
		lwink_hold = float(leap.get("wink_s", WINK_HOLD))
	elif not boost.is_empty():
		lwink_hold = float(boost.get("wink_s", WINK_HOLD))
	if step_wink(op.x, op.y, dt, lwink_hold, vetoed, lwink_state):
		if not leap.is_empty() and leap_active_state(state):
			_leap()
		elif state == "race" and not boost.is_empty():
			_boost()
		elif state == "race" and honk_cool <= 0.0 and horn:
			honk_cool = HONK_COOL
			_honk()
	lwink_t = float(lwink_state.t)
	lwink_fired = bool(lwink_state.fired)
	wink_t = float(rwink_state.t)


## Boost (level 3): a short burst of speed that eases out, then `cooldown` seconds (from its start) to recharge.
func _boost() -> void:
	if state != "race":
		return
	if boost_cool > 0.0:
		_msg(L.text.get("boost_wait", "NOT YET"), 0.5, Color(0.75, 0.75, 0.8))
		ctx.sfx.play("tick")
		return
	boosts += 1
	boost_cool = boost.cooldown
	boost_t = boost.time
	boost_b = boost.add
	speed += boost_b
	_msg(L.text.get("boost", "BOOST!"), 0.7, Color(1.0, 0.85, 0.4))
	_snd("boost")
	print("[racer] boost #%d at %.0f m, %.0f km/h" % [boosts, dist, speed * 3.6])


## The boost's extra speed fades (slowly at first, then quickly) and is taken back as it does.
func _boost_tick(delta: float) -> void:
	boost_cool = maxf(0.0, boost_cool - delta)
	if boost_t > 0.0:
		boost_t = maxf(0.0, boost_t - delta)
		var u := 1.0 - boost_t / float(boost.time)
		var b: float = float(boost.add) * (1.0 - u * u)
		speed = maxf(0.0, speed + b - boost_b)
		boost_b = b
	if autopilot and state == "race" and boost_cool <= 0.0 and auto_clear and not airborne and not on_ramp and speed > 20.0:
		_boost()


## Leap (level 2): a big jump that carries the koi over an obstacle (or a slow fish). It needs `cooldown` seconds to recharge.
func _leap() -> void:
	if airborne or not leap_active_state(state):
		return
	if leap_cool > 0.0:
		_msg(L.text.get("leap_wait", "NOT YET"), 0.5, Color(0.75, 0.75, 0.8))
		ctx.sfx.play("tick")
		return
	airborne = true
	leap_counted = false
	jumps += 1
	leap_cool = leap.cooldown
	speed = maxf(speed, leap.min_speed)
	car_vy = leap.vy
	_msg(L.text.get("jump", "LEAP!"), 0.8, Color(0.4, 1.0, 0.5))
	_snd("jump")
	print("[racer] leap #%d at %.0f m, %.0f km/h" % [jumps, dist, speed * 3.6])


## Honk: the green-light (honkable) cars ahead in our lane, or the lane we are
## moving into, pull over to a free neighbouring lane, away from us if they can.
func _honk() -> void:
	honks += 1
	_snd("honk")
	var moved := 0
	var T := RacerTrack
	for t in traffic:
		if t.knocked or not t.honkable or t.yielded or t.speed <= 0.0 or t.target >= 0:
			continue
		var ahead: float = CAR_Z - t.z
		if ahead < 3.0 or ahead > HONK_RANGE:
			continue
		if absf(t.x - car_x) > 2.2 and absf(t.x - (LANES[lane_target] as float)) > 2.2:
			continue
		var s := _s_at(t.z)
		var in_fork: bool = s > track.fork[0] - 140.0 and s < track.fork[3]
		var opts := []
		for dl in [-1, 1]:
			var nl: int = t.lane + dl
			var into_ramp: bool = has_ramp and nl == RAMP_LANE and s > track.jump_s - RAMP_EVAC - 100.0 and s < track.jump_s + 40.0
			if nl >= 0 and nl < 4 and nl != lane_target and not into_ramp and _lane_free(nl, t.z, t) and not (in_fork and _other_branch(nl, t.lane)):
				opts.append(nl)
		if opts.is_empty():
			continue
		# Prefer the side away from where we are.
		opts.sort_custom(func(a, b): return absf(LANES[a] - car_x) > absf(LANES[b] - car_x))
		t.target = opts[0]
		t.blink = 0.15
		t.yielded = true
		moved += 1
	if moved > 0:
		_msg(L.text.honk, 0.6, Color(0.5, 1.0, 0.5))
	print("[racer] honk #%d moved %d car(s)" % [honks, moved])


## The lane the player is looking at (-1 = none). The gaze ray is dropped onto
## the road and converted to track coordinates, so it follows curves and the
## fork; only lanes the car can reach right now are offered.
func _gaze_lane() -> int:
	gaze_hover = -1
	gaze_pick_vis = 0.0
	if autopilot:
		gaze_ahead = false
		gaze_pick_vis = 1.0
		return _auto_lane()
	if not can_steer_with_eyes(ctx.eye_openness(), open_to_steer):
		return -1
	var o := gaze.origin
	var d := gaze.dir
	if d.y > -0.012:
		gaze_ahead = d.z < 0.0      # at or above the horizon: looking down the road (or at the HUD)
		gaze_pick_vis = picker_visibility(false, 999.0, d.y, PICK_DRAW_FAR, PICK_NEAR, 0.0) if d.z < 0.0 else 0.0
		return -1
	var hit := o + d * ((PICK_PLANE - o.y) / d.y)
	var p := world.transform.affine_inverse() * hit
	var sl := track.locate(p, _s_at(hit.z))
	# Only the zone just ahead of the car picks lanes; further down the road is "just looking".
	var ahead := sl.x - dist
	var m := track.split(sl.x)
	var x := sl.y
	if m > 0.05:      # fold the two branches back into lane space
		var fx := track.fork_x
		x = (minf(x - fx + m, -0.01) if x < fx else maxf(x - fx - m, 0.01)) + fx
	var best := -1
	for i in LANES.size():
		if _lane_pickable(i) and (best < 0 or absf(x - LANES[i]) < absf(x - LANES[best])):
			best = i
	var lat_err := absf(x - LANES[best]) if best >= 0 else 99.0
	if ahead > (PICK_UNLOCK if gaze_ahead else PICK_FAR):
		gaze_ahead = true
		gaze_pick_vis = picker_visibility(false, ahead, d.y, PICK_DRAW_FAR, PICK_NEAR, lat_err)
		return -1
	gaze_ahead = false
	if ahead < PICK_NEAR:
		gaze_pick_vis = picker_visibility(false, ahead, d.y, PICK_DRAW_FAR, PICK_NEAR, lat_err)
		return -1
	if best >= 0 and ADJACENT_LANES_ONLY and lat_err > LANE_PICK_MAX_DX:
		gaze_pick_vis = picker_visibility(false, ahead, d.y, PICK_DRAW_FAR, PICK_NEAR, lat_err)
		return -1
	gaze_hover = best
	gaze_pick_vis = picker_visibility(best >= 0, ahead, d.y, PICK_DRAW_FAR, PICK_NEAR, lat_err)
	return best


## Dev autopilot: plans lane changes by time-to-collision (used to time the course).
func _auto_lane() -> int:
	var cur := 0
	for i in LANES.size():
		if absf(car_x - LANES[i]) < absf(car_x - LANES[cur]):
			cur = i
	# Seconds until the car would hit something in each lane (0 = someone alongside).
	var ttc := [99.0, 99.0, 99.0, 99.0]
	for t in traffic:
		if t.knocked:
			continue
		var reach: float = (t.len + 4.5) * 0.5
		var gap: float = (CAR_Z - t.z) - reach          # > 0: it is ahead of our nose
		var behind: float = (t.z - CAR_Z) - reach       # > 0: it is behind our tail
		var v := 0.0                                    # alongside
		if gap > 2.0:
			v = gap / (speed - t.speed) if speed > t.speed + 0.5 else 99.0
		elif behind > 2.0:
			v = behind / (t.speed - speed) if t.speed > speed + 0.5 else 99.0
		for i in 4:
			if absf(t.x - LANES[i]) < 2.7 or (t.target >= 0 and t.target == i):
				ttc[i] = minf(ttc[i], v)
	auto_clear = ttc[cur] > 5.0
	var d_train := track.jump_s - dist
	var want_ramp := has_ramp and d_train > 0.0 and d_train < float(L.get("ramp_warn", minf(600.0, RAMP_CLEAR + 40.0)))
	if auto_hold >= 0 and has_ramp and not want_ramp and d_train > 0.0 and d_train < 1000.0 and cur != auto_hold:
		# (dev) get into the lane we are asked to start the ramp run from, one lane at a time, when it is safe
		var nl := cur + signi(auto_hold - cur)
		if _lane_ok(nl) and ttc[nl] > 2.5:
			auto_brake = false
			auto_lift = false
			return nl
	if auto_hold >= 0 and has_ramp and not want_ramp and d_train > 0.0 and d_train < 1000.0 and cur == auto_hold and ttc[cur] > 2.0:
		auto_brake = false
		auto_lift = false
		return cur
	auto_brake = false
	auto_lift = false
	if not want_ramp and ttc[cur] > 4.0:
		return cur
	var best := cur
	var best_v: float = ttc[cur]
	for i in 4:
		if i == cur or not _lane_ok(i) or (want_ramp and absi(i - RAMP_LANE) > absi(cur - RAMP_LANE)):
			continue
		var ok := true
		var step := 1 if i > cur else -1
		var k := 1
		var j := cur + step
		while true:
			if not _lane_ok(j) or ttc[j] < k * 0.5 + (0.45 if j == i else 0.6):
				ok = false
			if j == i:
				break
			j += step
			k += 1
		if not ok:
			continue
		var v: float = ttc[i] - 0.25 * absi(i - cur)
		if want_ramp:
			v = 350.0 - absi(i - RAMP_LANE) * 100.0
		if v > best_v + 0.3:
			best_v = v
			best = i
	if best == cur:
		# Boxed in: ease off, brake only at the last moment (or to reach the ramp lane).
		auto_lift = ttc[cur] < 2.2
		auto_brake = speed > 8.0 and (ttc[cur] < 1.4 or (want_ramp and cur != RAMP_LANE and d_train < 200.0 and speed > 25.0))
	return best


func _shift_up() -> void:
	if gear >= GEARS.size() - 1:
		return
	var r := rpm
	gear += 1
	if r >= SHIFT_GREEN[0] and r <= SHIFT_GREEN[1]:
		perfect_shifts += 1
		speed += 2.5
		_msg("PERFECT SHIFT!", 0.9, Color(0.4, 1.0, 0.5))
		ctx.sfx.play("pop", 8)
	elif r > SHIFT_GREEN[1]:
		_msg("Late shift", 0.7, Color(1, 0.6, 0.4))
	elif r >= 6400.0:
		_msg("Good shift", 0.7)
	else:
		_msg("Early shift", 0.7, Color(1, 0.8, 0.4))
	print("[racer] shift to %d at %d rpm" % [gear + 1, r])


# ---------------------------------------------------------------- loop

## Draw one of everything that otherwise first appears in the middle of a race (traffic of every kind with
## and without brake lights and blinkers, the pads, trails, smoke), small or far away, for the first third
## of a second: the renderer then compiles those materials during the intro instead of mid-race. It also
## fills the vehicle mesh cache. Nothing here uses the traffic RNG.
func _warm_up() -> void:
	warm = Node3D.new()
	add_child(warm)
	var mats: Array = [picker.material_override, trail.material_override, paint.material_override, car_p.get("cool")]
	if smoke:
		mats.append(smoke.material_override)
	var k := 0
	for m: Variant in mats:
		if m == null:
			continue
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.01, 0.01)
		q.mesh = qm
		q.material_override = m
		q.position = Vector3(rig_x - 0.2 + k * 0.05, RIG_Y + 1.3, -4.0)
		warm.add_child(q)
		k += 1
	var kinds: Array = [L.kind_default]
	for kd: Array in L.kinds:
		kinds.append(kd[1])
	for i in kinds.size():
		for brake: bool in [false, true]:
			var node: Node3D = veh.traffic(style, kinds[i], veh.COLORS[0], brake, veh.dress(kinds[i], veh.COLORS[0], veh.BUS_COLORS[0], veh.BUS_ROUTES[0], veh.TRUCK_LOGOS[0])[1])
			if brake:
				veh.mark_honkable(node, kinds[i], style)
			for bl: Node3D in node.get_meta("blinkers"):
				bl.visible = true
			node.position = Vector3(LANES[i % 4], 0.0, CAR_Z - 120.0 - i * 14.0 - (7.0 if brake else 0.0))
			warm.add_child(node)


## Dev (--racer-frametimes): time every frame of the game's own work and report the spikes at the finish.
## Builders add a note to RacerGeo.prof when they do something heavy, so a spike can be traced to its cause.
func tick(delta: float) -> void:
	if not frametimes:
		_tick(delta)
		return
	RacerGeo.prof.clear()
	var t0 := Time.get_ticks_usec()
	var was := state
	_tick(delta)
	var us := Time.get_ticks_usec() - t0
	if was == "race":
		ft.append(us)
		ft_wall.append(delta * 1000.0)
		if not RacerGeo.prof.is_empty() or us > 3000:
			ft_notes.append([us, dist, ", ".join(RacerGeo.prof)])
	if was == "race" and state != "race":
		var sorted := ft.duplicate()
		sorted.sort()
		var med: int = sorted[sorted.size() / 2]
		var over := 0
		for v: int in ft:
			if v > med * 3:
				over += 1
		print("[racer] frame times (script, race only): %d frames, median %.2f ms, p90 %.2f, p99 %.2f, max %.2f; over 3x median: %d" % [ft.size(),
			med / 1000.0, sorted[int(sorted.size() * 0.9)] / 1000.0, sorted[int(sorted.size() * 0.99)] / 1000.0, sorted[-1] / 1000.0, over])
		var wsorted := ft_wall.duplicate()
		wsorted.sort()
		print("[racer] frame times (wall delta, race only): %d frames, median %.2f ms, p90 %.2f, p99 %.2f, max %.2f" % [wsorted.size(),
			wsorted[wsorted.size() / 2], wsorted[int(wsorted.size() * 0.9)], wsorted[int(wsorted.size() * 0.99)], wsorted[-1]])
		ft_notes.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		var br: Array = []
		for nt: Array in ft_notes:
			if str(nt[2]).contains("brake-light") and not str(nt[2]).contains("chunk") and not str(nt[2]).contains("new "):
				br.append(nt[0])
		br.sort()
		if not br.is_empty():
			print("[racer]   frames with only a brake-light rebuild: %d, median %.2f ms, max %.2f ms" % [br.size(), br[br.size() / 2] / 1000.0, br[-1] / 1000.0])
		for i in mini(ft_notes.size(), 12):
			print("[racer]   spike %.2f ms at %.0f m: %s" % [ft_notes[i][0] / 1000.0, ft_notes[i][1], ft_notes[i][2]])


func _tick(delta: float) -> void:
	state_t += delta
	if warm != null:
		warm_t += delta
		if warm_t > 0.35:
			warm.queue_free()
			warm = null
	_eyes()

	match state:
		"countdown":
			var n := 3 - int(state_t)
			if n > 0:
				if msg_panel.label.text != str(n):
					_msg(str(n), 1.0, Color(1, 0.4, 0.3))
					ctx.sfx.play("tick")
			else:
				state = "race"
				_msg("GO!", 0.8, Color(0.4, 1, 0.5))
				ctx.sfx.play("start")
		"race":
			race_t += delta
			race_frames += 1
			if gaze.force_head:
				race_forced_head = true
			if gaze.xr_active and gaze.source == "eyes":
				race_eye_frames += 1
			_drive(delta)
		"name", "done":
			if state == "name" and name_pointer != ctx.pointer_hand:
				_update_name_panel()      # (the note says who is typing: eyes or controller)
			speed = maxf(0.0, speed - 25.0 * delta)
			_follow(delta)
		"finish":
			speed = maxf(0.0, speed - 12.0 * delta)
			_follow(delta)
			engine_level = maxf(0.0, 1.0 - state_t / 1.2)     # engine winds down past the line
			if (state_t > 2.5 and not airborne) or state_t > 4.5:
				_finish()
				return

	dist += speed * delta
	top_speed = maxf(top_speed, speed)
	_steer(delta)
	_train(delta)
	if not obstacles.is_empty():
		_obstacles(delta)
	leap_cool = maxf(0.0, leap_cool - delta)
	if not boost.is_empty():
		_boost_tick(delta)
	_place_world()
	_update_traffic(delta)
	_update_car_visuals(delta)
	city.tick(delta, self)

	rig_x = lerpf(rig_x, car_x, 1.0 - exp(-delta * 2.5))
	ctx.set_rig_offset(Vector3(rig_x, RIG_Y, 0))
	anchor.position = Vector3(rig_x, RIG_Y, 0)

	# In the air the engine (the swimming, the mower) falls silent within a tenth of a second.
	air_mute = move_toward(air_mute, 1.0 if airborne else 0.0, delta / 0.1)
	engine.level = engine_level * (1.0 - air_mute)
	engine.rpm = rpm
	engine.throttle = throttle if state == "race" else 0.2
	msg_t -= delta
	msg_panel.visible = msg_t > 0.0
	_update_dashboard()


## Past the finish line nobody crashes: we brake to stay behind whatever is ahead in our lane.
func _follow(delta: float) -> void:
	for t: Dictionary in traffic:
		if t.knocked or absf(t.x - car_x) > 2.6:
			continue
		var gap: float = (CAR_Z - t.z) - (t.len + 4.4) * 0.5      # bumper to bumper; > 0: it is ahead
		if gap < -t.len:
			continue
		var closing: float = speed - t.speed
		if closing > 0.0 and gap < closing * closing / 60.0 + 5.0:
			speed = move_toward(speed, maxf(t.speed - 1.0, 0.0), 55.0 * delta)
		if gap < 1.5:
			speed = minf(speed, maxf(t.speed - 1.0, 0.0))


## Smoke from the hood (while the engine overheats) and the blast when it blows: two small particle systems.
func _build_smoke() -> void:
	var puff := SphereMesh.new()
	puff.radius = 0.5
	puff.height = 1.0
	puff.radial_segments = 8
	puff.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.disable_fog = true
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(1.0, 1.0))
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(0.62, 0.6, 0.6, 0.0), Color(0.5, 0.49, 0.5, 0.8), Color(0.3, 0.3, 0.33, 0.0)])      # grey, so it shows against the night
	fade.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
	smoke = CPUParticles3D.new()
	smoke.mesh = puff
	smoke.material_override = mat
	smoke.amount = 36
	smoke.lifetime = 0.9
	smoke.local_coords = true
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	smoke.emission_box_extents = Vector3(0.5, 0.05, 0.3)
	smoke.direction = Vector3(0.0, 1.0, 1.6)
	smoke.spread = 18.0
	smoke.initial_velocity_min = 4.0
	smoke.initial_velocity_max = 7.0
	smoke.gravity = Vector3(0, 1.5, 6.0)
	smoke.scale_amount_min = 0.7
	smoke.scale_amount_max = 1.5
	smoke.scale_amount_curve = grow
	smoke.color_ramp = fade
	smoke.emitting = false
	add_child(smoke)
	var fire := Gradient.new()
	fire.colors = PackedColorArray([Color(1.0, 0.95, 0.6, 1.0), Color(1.0, 0.5, 0.1, 1.0), Color(0.5, 0.12, 0.05, 0.9), Color(0.08, 0.08, 0.09, 0.0)])
	fire.offsets = PackedFloat32Array([0.0, 0.25, 0.6, 1.0])
	blast = CPUParticles3D.new()
	blast.mesh = puff
	blast.material_override = mat
	blast.amount = 60
	blast.lifetime = 1.0
	blast.one_shot = true
	blast.explosiveness = 0.95
	blast.local_coords = true
	blast.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	blast.emission_sphere_radius = 0.8
	blast.direction = Vector3(0, 1, 0)
	blast.spread = 75.0
	blast.initial_velocity_min = 4.0
	blast.initial_velocity_max = 13.0
	blast.gravity = Vector3(0, -3.0, 2.0)
	blast.damping_min = 3.0
	blast.damping_max = 5.0
	blast.scale_amount_min = 1.2
	blast.scale_amount_max = 3.2
	blast.scale_amount_curve = grow
	blast.color_ramp = fire
	blast.emitting = false
	add_child(blast)


## The overheated engine blows up: a crash (+10 s), almost a standstill, first gear, and off we go again.
func _blow_up() -> void:
	crashes += 1
	blown += 1
	rev_hot = 0.0
	invuln = 2.5
	speed = minf(speed, 2.0)
	gear = 0
	crash_flash = 1.6
	blast.position = Vector3(car_x, car_y + 0.9, CAR_Z - 1.2)
	blast.restart()
	_msg("ENGINE BLOWN!", 1.8, Color(1, 0.3, 0.2))
	_snd("boom")
	print("[racer] crash #%d: engine blown at %.0f m" % [crashes, dist])


func _drive(delta: float) -> void:
	var top_gear := gear >= GEARS.size() - 1
	if braking:
		speed = maxf(0.0, speed - BRAKE * delta)
	else:
		var a: float = GEAR_ACCEL[gear] * throttle
		var max_v: float = GEARS[gear]
		if L.gears and top_gear and throttle < 0.85:
			max_v = GEARS[gear] * (0.78 + 0.22 * throttle)
		if speed >= max_v:
			a = 0.0   # rev limiter
		speed += a * delta
		if not manual and rpm > 8400.0 and not top_gear:
			gear += 1
	speed -= (0.00016 * speed * speed + (2.5 if throttle < 0.1 else 0.0)) * delta
	speed = maxf(speed, 0.0)
	while gear > 0 and speed < GEARS[gear - 1] * 0.55:
		gear -= 1
	rpm = 1000.0 + clampf(speed / GEARS[gear], 0.0, 1.0) * 8000.0
	# On the limiter: bounces off the limiter and overheats (smoke, then it blows up), in manual gears or
	# when maxed out in top gear on automatic. Shifting up or easing off (squinting) cools it.
	var limit: bool = L.gears and speed >= GEARS[gear] - (0.35 if top_gear else 0.1) and throttle > (0.78 if top_gear else 0.2)
	if limit:
		rpm += randf_range(-250.0, 0.0)
	if limit:
		rev_hot += delta
		if rev_hot > HOT_SMOKE:
			hot_warn_t -= delta
			if hot_warn_t <= 0.0:
				hot_warn_t = 1.1
				_msg("ENGINE HOT - SHIFT!" if (manual and not top_gear) else "ENGINE HOT - EASE OFF!", 0.8, Color(1.0, 0.45, 0.2))
				ctx.sfx.play("tick")
		if rev_hot > HOT_BLOW:
			_blow_up()
	else:
		rev_hot = maxf(0.0, rev_hot - delta * 2.2)      # shifting or easing off cools it in a second or two
		hot_warn_t = 0.0
	if autopilot and L.gears:      # (dev logs and the test autopilot's shifting / cooling)
		if (rev_hot > HOT_SMOKE) != was_hot:
			was_hot = rev_hot > HOT_SMOKE
			print("[racer] engine %s at %.2f s (gear %d, heat %.2f s)" % ["smoking" if was_hot else "no longer smoking", race_t, gear + 1, rev_hot])
		if manual and revs_shift and rev_hot > HOT_SMOKE + 1.0:
			_shift_up()
		if not manual and not hold_revs:
			if rev_hot > HOT_SMOKE * 0.75:
				auto_cool = true
			elif rev_hot < 0.3:
				auto_cool = false
		rpm_log_t -= delta
		if not manual and top_gear and speed >= GEARS[gear] - 0.1 and rpm_log_t <= 0.0:
			rpm_log_t = 0.25
			print("[racer] automatic at top speed: rpm %d, %.1f m/s" % [roundi(rpm), speed])
	invuln = maxf(0.0, invuln - delta)
	# Stretches of the course that give a speed kick when driven over (level 3: zoomies patches).
	for p: Dictionary in city.pickups:
		if not p.taken and dist > p.s0 and dist < p.s1 and absf(car_x - (LANES[p.lane] as float)) < 1.4 and not airborne:
			p.taken = true
			pickups += 1
			speed += 3.0
			_msg(L.text.get("pickup", "BOOST!"), 0.8, Color(1.0, 0.9, 0.45))
			_snd("pickup")
			print("[racer] pickup #%d at %.0f m" % [pickups, dist])

	while split_next < 3 and dist >= race_len * [0.25, 0.5, 0.75][split_next]:
		run_splits.append([snappedf(dist, 0.1), snappedf(race_t, 0.01)])
		split_next += 1
	if dist >= race_len:
		run_splits.append([snappedf(dist, 0.1), snappedf(race_t, 0.01)])
		state = "finish"
		state_t = 0.0
		_msg("FINISH!  %s" % _fmt_time(race_t), 3.0, Color(1, 0.85, 0.3))
		ctx.sfx.play("win")
		print("[racer] finish time=%.2f crashes=%d near=%d perfect=%d jumps=%d top=%d km/h" % [race_t, crashes, near_misses, perfect_shifts, jumps, roundi(top_speed * 3.6)])
		if autopilot:
			print("[racer] traffic overlaps: %d" % overlaps)
			if city.has_method("mow_report"):
				print("[racer] %s" % city.mow_report())
		if not track.cross.is_empty():
			print("[racer] turned off at cross streets: %d, engines blown: %d" % [turned, blown])
		if not boost.is_empty():
			print("[racer] boosts=%d pickups=%d mowed=%d m (fresh %d m + baby %d m x 2)" % [boosts, pickups, int(city.mowed), int(city.mowed_fresh), int(city.mowed_baby)])


func _steer(delta: float) -> void:
	var gl := _gaze_lane()
	if gl >= 0 and (state == "race" or state == "countdown"):
		if gl == gaze_lane:
			gaze_lane_t += delta
		else:
			gaze_lane = gl
			gaze_lane_t = 0.0
		if gaze_lane_t > 0.12 or autopilot:      # (the autopilot acts at once: with a dwell it can dither between two lanes)
			lane_target = gaze_lane
	else:
		gaze_lane = -1         # a glance away restarts the dwell
		gaze_lane_t = 0.0
	# The median / ramp can wall off the target while the car is still on its way.
	if not _lane_ok(lane_target):
		var best := -1
		for i in LANES.size():
			if _lane_ok(i) and (best < 0 or absf(car_x - LANES[i]) < absf(car_x - LANES[best])):
				best = i
		if best >= 0:
			lane_target = best
	var target_x: float = LANES[lane_target]
	var dx := target_x - car_x
	var max_vx := clampf(speed * 0.3, 0.0, 11.0)
	var want := signf(dx) * minf(max_vx, absf(dx) * 6.0)
	car_vx = move_toward(car_vx, want, 45.0 * delta)
	car_x += car_vx * delta
	_draw_picker(delta)


# ---------------------------------------------------------------- lane picker + trail

const _CLEAR := Color(0, 0, 0, 0)

## The lane-picking zone, painted on the road ahead of the car: one pad per lane
## you can reach, fading in towards a bright line at the far end of the zone.
## The pads only appear while your eyes are in the zone (and during the
## countdown, so players learn where it is); looking further ahead hides them,
## which is the "lanes locked" signal. Cyan = your lane, white = the lane you
## are looking at (it becomes your lane a moment later).
func _draw_picker(delta: float) -> void:
	picker_mesh.clear_surfaces()
	if not (state == "race" or state == "countdown"):
		return
	var k := 1.0 - exp(-delta * 12.0)
	var visible_any := false
	var picking := state == "countdown" or (not gaze_ahead and gaze_hover >= 0)
	var vis := 1.0 if state == "countdown" else gaze_pick_vis
	var pc := style.pick_colors()
	for i in 4:
		var fill := _CLEAR
		var bar := _CLEAR
		if not airborne and not on_ramp and _lane_pickable(i):
			if HYBRID_PICK_ZONE:
				if vis > 0.005:
					if i == lane_target:
						fill = pc[0]
						bar = pc[1]
					elif picking and i == gaze_hover:
						fill = pc[2]
						bar = pc[3]
					else:
						fill = pc[4]
						bar = pc[5]
					fill = Color(fill, fill.a * vis)
					bar = Color(bar, bar.a * vis)
			elif picking:
				if i == lane_target:
					fill = pc[0]
					bar = pc[1]
				elif i == gaze_hover:
					fill = pc[2]
					bar = pc[3]
				else:
					fill = pc[4]
					bar = pc[5]
		pick_fill[i] = pick_fill[i].lerp(fill, k)
		pick_bar[i] = pick_bar[i].lerp(bar, k)
		visible_any = visible_any or pick_bar[i].a > 0.01
	if not visible_any:
		return
	picker_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		if pick_bar[i].a <= 0.01:
			continue
		var x: float = LANES[i]
		var f: Color = pick_fill[i]
		var b: Color = pick_bar[i]
		var s0 := dist + (PICK_ADJ_START if HYBRID_PICK_ZONE else PICK_START)
		var s1 := dist + PICK_DRAW_FAR - PICK_BAR
		_road_strip(s0, s1, x, 1.45, Color(f, f.a * 0.35), f, 8)
		# Side edges, so each lane reads as its own pad.
		var side_lo := 0.8 if PICK_FRAME else (0.45 if HYBRID_PICK_ZONE else 0.2)
		var side_hi := 0.9 if PICK_FRAME else 0.7
		for ex: float in [-1.5, 1.5]:
			_road_strip(s0, s1, x + ex, 0.07, Color(b, b.a * side_lo), Color(b, b.a * side_hi), 8)
		if PICK_FRAME or HYBRID_PICK_ZONE:
			_road_strip(s0 - 0.14, s0, x, 1.57, Color(b, b.a * (0.8 if PICK_FRAME else 0.45)), Color(b, b.a * (0.8 if PICK_FRAME else 0.45)), 1)
		_road_strip(s1, dist + PICK_DRAW_FAR, x, 1.57, b, b, 1)
	picker_mesh.surface_end()


## A flat strip on the road along the track, from s0 to s1, centred on lane-space x.
func _road_strip(s0: float, s1: float, x: float, hw: float, c0: Color, c1: Color, steps: int) -> void:
	var side := track.side_of(x)
	var pl := Vector3.ZERO
	var pr := Vector3.ZERO
	var pc := c0
	for j in steps + 1:
		var f := float(j) / steps
		var t := world.transform * track.xf(lerpf(s0, s1, f), side, x, PICK_Y)
		var l := t * Vector3(-hw, 0, 0)
		var r := t * Vector3(hw, 0, 0)
		var c := c0.lerp(c1, f)
		if j > 0:
			_quad(picker_mesh, pl, pr, r, l, pc, pc, c, c)
		pl = l
		pr = r
		pc = c


func _quad(m: ImmediateMesh, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	for v in [[a, ca], [b, cb], [c, cc], [a, ca], [c, cc], [d, cd]]:
		m.surface_set_color(v[1])
		m.surface_add_vertex(v[0])


## Two light ribbons streaming from the tail lights. They live in track
## coordinates, so they bend with lane changes, curves and jumps.
func _draw_trail(delta: float) -> void:
	trail_clock += delta
	var spec := style.trail_spec()      # light ribbons (cars) or a wake on the water (koi)
	var t_max: float = spec.time
	var len_max: float = spec.max
	var tail_s := dist - 2.2
	# Store a point every so often (PS1: long chunky segments); the newest point always follows the car.
	var spacing := 2.5 if style.id == "ps1" else 0.4
	if trail_pts.size() < 2 or absf((trail_pts[1][1] as float) - tail_s) > spacing or absf((trail_pts[1][2] as float) - car_x) > spacing * 0.5:
		trail_pts.push_front([trail_clock, tail_s, car_x, car_y])
	else:
		trail_pts[0] = [trail_clock, tail_s, car_x, car_y]
	while trail_pts.size() > 2 and (trail_clock - (trail_pts[-2][0] as float) > t_max or tail_s - (trail_pts[-2][1] as float) > len_max):
		trail_pts.pop_back()
	if tail_s - (trail_pts[-1][1] as float) > len_max:
		var last: Array = trail_pts[-1]
		var prev: Array = trail_pts[-2]
		var k := clampf((tail_s - len_max - (last[1] as float)) / maxf((prev[1] as float) - (last[1] as float), 0.001), 0.0, 1.0)
		trail_pts[-1] = [lerpf(last[0], prev[0], k), lerpf(last[1], prev[1], k), lerpf(last[2], prev[2], k), lerpf(last[3], prev[3], k)]
	trail_mesh.clear_surfaces()
	if state == "intro" or trail_pts.size() < 2 or speed < 2.0:
		return
	var cols := style.trail_colors()
	var cam := gaze.head_origin
	var n := trail_pts.size()
	var age_total := maxf(trail_clock - (trail_pts[-1][0] as float), 0.001)
	var flat: bool = spec.flat
	var spread: float = spec.spread
	var height: float = spec.height
	var w0: float = spec.w0
	var w1: float = spec.w1
	var alpha: float = spec.alpha
	if (flat and (airborne or car_y > 0.3)) or (spec.offsets as Array).is_empty():
		return             # no wake while the koi is in the air; no trail at all for the mowing cats
	trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for sx: float in spec.offsets:
		var pts: Array[Vector3] = []
		for p in trail_pts:
			var px: float = p[2]
			var age := clampf((trail_clock - (p[0] as float)) / age_total, 0.0, 1.0)
			var y: float = height if flat else (p[3] as float) + height
			pts.append((world.transform * track.xf(p[1], track.side_of(px), px + sx * (1.0 + spread * age), y)).origin)
		var prev_l := Vector3.ZERO
		var prev_r := Vector3.ZERO
		var prev_c := Color()
		for j in n:
			var f := clampf((trail_clock - (trail_pts[j][0] as float)) / age_total, 0.0, 1.0)
			var along: Vector3 = pts[maxi(j - 1, 0)] - pts[mini(j + 1, n - 1)]
			# Face the player so the ribbon reads from above and behind (a wake just lies on the water).
			var across := along.cross(Vector3.UP if flat else cam - pts[j]).normalized() * lerpf(w0, w1, f)
			var a := alpha * pow(1.0 - f, 1.5)
			if style.id == "ps1":
				a = floorf(a * 4.0 + 0.5) / 4.0
			var c: Color = cols[0].lerp(cols[1], f)
			c.a = a
			var l := pts[j] - across
			var r := pts[j] + across
			if j > 0:
				_quad(trail_mesh, prev_l, prev_r, r, l, prev_c, prev_c, c, c)
			prev_l = l
			prev_r = r
			prev_c = c
	trail_mesh.surface_end()


## The painted trail (ink look): a brush stroke left on the water wherever the
## koi has swum, lane changes included, lifted while it leaps. It is kept in
## track coordinates for `len` metres behind and fades over the last `fade`.
func _draw_paint() -> void:
	var spec := style.paint_spec()
	paint_mesh.clear_surfaces()
	if spec.is_empty():
		return
	var tail_s := dist - 2.6
	var down := not airborne and car_y < 0.3 and state != "intro"
	var step: float = spec.step
	if paint_pts.size() < 2 or absf((paint_pts[1][0] as float) - tail_s) > step or absf((paint_pts[1][1] as float) - car_x) > step * 0.25 or paint_pts[1][2] != down:
		paint_pts.push_front([tail_s, car_x, down])
	else:
		paint_pts[0] = [tail_s, car_x, down]
	var keep: float = spec.len
	while paint_pts.size() > 2 and tail_s - (paint_pts[-2][0] as float) > keep:
		paint_pts.pop_back()
	if paint_pts.size() < 2:
		return
	var col: Color = spec.color
	var fade: float = spec.fade
	var w: float = spec.w
	var prev: Array = []
	var any := false
	paint_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Array in paint_pts:
		var s: float = p[0]
		var x: float = p[1]
		var f := world.transform * track.xf(s, track.side_of(x), x, spec.y)
		# The brush swells and thins along the stroke; a thin dry streak runs beside it.
		var ww := w * (0.8 + 0.3 * sin(s * 0.9) + 0.14 * sin(s * 3.7 + 1.0))
		var c := Color(col, col.a * clampf((keep - (tail_s - s)) / fade, 0.0, 1.0) * clampf((tail_s - s + 0.3) / 1.5, 0.0, 1.0))
		var cur := [f * Vector3(-ww, 0, 0), f * Vector3(ww, 0, 0), f * Vector3(ww + 0.16, 0, 0), f * Vector3(ww + 0.23 + 0.05 * sin(s * 2.3), 0, 0), c, p[2]]
		if not prev.is_empty() and cur[5] and prev[5]:
			_quad(paint_mesh, prev[0], prev[1], cur[1], cur[0], prev[4], prev[4], c, c)
			var c2 := Color(c, c.a * 0.55)
			var p2 := Color(prev[4] as Color, (prev[4] as Color).a * 0.55)
			_quad(paint_mesh, prev[2], prev[3], cur[3], cur[2], p2, p2, c2, c2)
			any = true
		prev = cur
	if not any:      # (an empty surface is an error)
		_quad(paint_mesh, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, _CLEAR, _CLEAR, _CLEAR, _CLEAR)
	paint_mesh.surface_end()


# ---------------------------------------------------------------- train crossing

## Ramp, jump, gate and the warning sounds. `d` = metres from the car to the rails.
func _train(delta: float) -> void:
	var T := RacerTrack
	var d := track.jump_s - dist
	train_t += delta
	city.set_train_phase(train_t * 24.0)
	var flash := fmod(train_t, 0.8) < 0.4
	for pair in city.flashers:
		if is_instance_valid(pair[0]):
			pair[0].visible = flash
			pair[1].visible = not flash

	if has_ramp and state == "race" and d < 430.0 and d > -30.0:
		bell_t -= delta
		if bell_t <= 0.0:
			bell_t = L.get("bell_every", 0.42 if level == 1 else 1.1)      # a crossing bell rings fast; a temple bell tolls
			_snd("bell")
		if horn_stage == 0 and d < 400.0:
			horn_stage = 1
			_snd("horn")
			_msg(L.text.warn, 2.2, Color(1.0, 0.85, 0.3))
		elif horn_stage == 1 and d < 150.0:
			horn_stage = 2
			_snd("horn")

	if has_ramp and not ramp_decided and d <= T.RAMP_START and d > T.RAMP_END:
		ramp_decided = true
		on_ramp = absf(car_x - LANES[RAMP_LANE]) < 1.6
		if on_ramp:
			lane_target = RAMP_LANE
	if autopilot and has_ramp and not track.cross.is_empty() and d > 0.0 and d < 500.0 and int(d / 100.0) != warn_logged:
		warn_logged = int(d / 100.0)
		var cnt := [0, 0, 0, 0]
		for t: Dictionary in traffic:
			var ts := _s_at(t.z)
			if not t.knocked and not t.turning and t.speed > 0.0 and ts > dist and ts < track.jump_s:
				cnt[t.lane] += 1
		print("[racer] %d m before the jump: in lane %d at %.0f km/h; moving cars ahead of us before the rails, lanes 0-3: %s" % [(warn_logged + 1) * 100, lane_target, speed * 3.6, cnt])
	if on_ramp:
		if d > T.RAMP_END:
			car_y = T.RAMP_H * (T.RAMP_START - d) / (T.RAMP_START - T.RAMP_END)
		else:
			on_ramp = false
			airborne = true
			jumps += 1
			speed = maxf(speed, 40.0)
			car_vy = clampf(speed * JUMP_K, JUMP_VY.x, JUMP_VY.y)
			_msg(L.text.get("jump", "JUMP!" if level == 1 else "LEAP!"), 1.0, Color(0.4, 1.0, 0.5))
			_snd("jump")
			print("[racer] jump at %.0f km/h" % (speed * 3.6))
			if autopilot:
				print("[racer] ramp lane: free of traffic for the last %.0f m before the jump" % (track.jump_s - ramp_seen))
	elif airborne:
		car_vy -= JUMP_G * delta
		car_y += car_vy * delta
		if car_y <= 0.0:
			car_y = 0.0
			airborne = false
			land_t = 0.0
			_snd("land")
			if has_ramp:       # (a leap you can make any time earns no speed)
				speed += 2.0
				_msg("NICE AIR!", 0.9, Color(0.4, 0.9, 1.0))
	elif ramp_decided and not gate_hit and state == "race" and d < T.GATE + 2.4 and d > 0.0:
		# Any other lane: straight into the gate.
		gate_hit = true
		crashes += 1
		invuln = 2.6
		speed = minf(speed, 7.0)
		crash_flash = 1.5
		_msg(L.text.gate, 2.2, Color(1, 0.3, 0.2))
		_snd("bad")
		print("[racer] crash #%d: train gate" % crashes)
	land_t += delta


# ---------------------------------------------------------------- traffic

static func _pick(a: Array, rng: RandomNumberGenerator) -> Variant:
	return a[rng.randi() % a.size()]


static func _shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var tmp: Variant = a[i]
		a[i] = a[j]
		a[j] = tmp


func _add_traffic(kind: String, lane: int, z: float, spd: float, rng: RandomNumberGenerator, brake := false, honkable := false) -> Dictionary:
	# Always draw the same number of values, whatever the kind, so the sequence never shifts.
	var col: Color = _pick(veh.COLORS, rng)
	var bus_col: Color = _pick(veh.BUS_COLORS, rng)
	var route: String = _pick(veh.BUS_ROUTES, rng)
	var logo: String = _pick(veh.TRUCK_LOGOS, rng)
	var dressed: Array = veh.dress(kind, col, bus_col, route, logo)
	col = dressed[0]
	var text: String = dressed[1]
	var t := {"node": null, "kind": kind, "col": col, "brake": brake, "text": text, "lane": lane, "x": LANES[lane], "z": z,
		"speed": spd, "cruise": spd, "knocked": false, "passed": false, "vy": 0.0, "y": 0.0, "spin": 0.0, "rot": 0.0,
		"change_at": 1e9, "roll": rng.randf(), "target": -1, "blink": 0.0, "len": veh.LENGTH[kind],
		"turn_s": -1.0, "turn_dir": 0.0, "turning": false, "id": traffic.size() + int(dist * 1000.0) * 100,
		"stopping": false, "honked": false, "honkable": honkable, "yielded": false}
	var c0 := Time.get_ticks_usec()
	t.node = _car_node(t)
	world.add_child(t.node)
	RacerGeo.prof.append("new %s %.1f ms" % [kind, (Time.get_ticks_usec() - c0) / 1000.0])
	traffic.append(t)
	return t


## A traffic car's node; honkable cars get a green light bar on the roof.
func _car_node(t: Dictionary) -> Node3D:
	var node: Node3D = veh.traffic(style, t.kind, t.col, t.brake, t.text)
	if t.honkable:
		veh.mark_honkable(node, t.kind, style)
	return node


## Swap a traffic car's brake lights (rebuilds its node from cached meshes).
func _set_brake_lights(t: Dictionary, on: bool) -> void:
	if t.brake == on:
		return
	t.brake = on
	if live_traffic:
		return             # living traffic shows it by itself (veh.tick)
	RacerGeo.prof.append("brake-light rebuild")
	var old: Node3D = t.node
	var node := _car_node(t)
	node.transform = old.transform
	world.add_child(node)
	old.queue_free()
	t.node = node


## One row of traffic, scheduled at track distance `row` (the player's distance
## when it appears); it appears SPAWN_Z ahead. Every value comes from `trng` in a
## fixed order, so the rows are identical every run.
func _spawn_row(row: float) -> void:
	var T := RacerTrack
	var rng := trng
	var p := clampf(row / race_len, 0.0, 1.0)
	next_row = row + lerpf(80.0, 34.0, p) * rng.randf_range(0.8, 1.3)
	# A level can thin its traffic out later on (RacerLevel `thin`): rows further apart, fewer per row. No extra draws.
	var thin: Dictionary = L.get("thin", {})
	var thin_k := 0.0
	if not thin.is_empty() and p > float(thin.from):
		thin_k = (p - float(thin.from)) / (1.0 - float(thin.from))
		next_row = row + (next_row - row) * lerpf(thin.gap0, thin.gap1, thin_k)
	var s := row + (CAR_Z - SPAWN_Z)
	var calm: Dictionary = L.get("calm", {})
	var is_calm: bool = not calm.is_empty() and s < float(calm.until)
	if is_calm:
		next_row = row + (next_row - row) * float(calm.gap)
	var z0 := CAR_Z - (s - dist)        # where that is relative to the car right now
	var n := 1 + int(rng.randf() < 0.3 + p * 0.6) + int(rng.randf() < p * 0.45)   # 1..3, never all 4 lanes
	var fork_l := rng.randi() % 2
	var fork_r := 2 + rng.randi() % 2
	if not thin.is_empty() and p > float(thin.from):
		n = mini(n, thin.max1 if thin_k > float(thin.late) else thin.max0)
	if is_calm:
		n = mini(n, calm.max)
	var cars := []
	for i in 3:
		cars.append([rng.randf(), rng.randf_range(-12.0, 12.0), rng.randf_range(20.0, 33.0), rng.randf(), rng.randf_range(-170.0, -70.0), rng.randf()])
	# Keep the run-up to the train clear: nothing near the crossing, nothing in the ramp lane.
	if has_ramp and s > track.jump_s - 340.0 and s < track.jump_s + 160.0:
		return
	var lanes := [0, 1, 2, 3]
	# Nothing spawns in the ramp lane well before the crossing (spawns drift forward before we reach them).
	var ramp_run := has_ramp and s > track.jump_s - RAMP_EVAC and s < track.jump_s
	if ramp_run:
		lanes.erase(RAMP_LANE)
		n = mini(n, 2)
	_shuffle(lanes, rng)
	if s > track.fork[0] - 220.0 and s < track.fork[3] + 40.0:
		# In the fork each branch has only two lanes: never block both in one row.
		lanes = [fork_l, (5 - RAMP_LANE) if ramp_run else fork_r]
		if track.fork_x != 0.0:
			lanes = [fork_l, 2]      # an uneven fork (three lanes + one): the single lane stays free of traffic
		if rng.randf() < 0.5:
			lanes.reverse()
		n = mini(n, 2)
	for i in n:
		var c: Array = cars[i]
		var r: float = c[0]
		var kind: String = L.kind_default
		for kd in L.kinds:
			if r < float(kd[0]):
				kind = kd[1]
				break
		var t := _add_traffic(kind, lanes[i], z0 + c[1], c[2], rng, false, c[5] < HONKABLE and (L.get("horn", true) or L.has("sleepers")))
		if t.honkable and L.has("sleepers"):       # (level 3) no horn: these are just slow sleep-walkers
			t.speed *= float(L.sleepers)
			t.cruise = t.speed
		var turn_txt := ""
		if not track.cross.is_empty() and L.has("turns"):
			# Decided now, from two numbers drawn for every car: does it turn off, and at which cross street?
			var tu: Dictionary = L.turns
			var u := [rng.randf(), rng.randf()]
			var k := 0
			for cs: float in track.cross:
				if cs < s + c[1] + 70.0 or k > 1:
					continue
				var near_ramp: bool = cs < track.jump_s and cs > track.jump_s - float(tu.zone)
				var pr: float = tu.p
				if near_ramp:
					pr = tu.p_right if lanes[i] >= 2 else tu.p_left
				if float(u[k]) < pr and float(t.turn_s) < 0.0:
					t.turn_s = cs
					t.turn_dir = 1.0 if lanes[i] >= 2 else -1.0
					turn_txt = " turns at %.0f" % cs
				k += 1
		if autopilot:
			print("[racer] row %.1f: %s lane %d at s %.1f, %.1f m/s %s%s%s" % [row, kind, lanes[i], s + c[1], c[2], t.col.to_html(), " honkable" if t.honkable else "", turn_txt])
		if p > 0.25 and c[3] < 0.25:
			t.change_at = c[4]


## True if two lanes are in different branches of the fork.
func _other_branch(a: int, b: int) -> bool:
	return ((LANES[a] as float) > track.fork_x) != ((LANES[b] as float) > track.fork_x)


## Level 2: traffic leaps the obstacles too. Nothing random at run time: each fish takes off at a
## distance fixed by its speed and by `roll`, a number drawn when it was spawned.
func _fish_leap(t: Dictionary, s: float, delta: float) -> void:
	if t.y > 0.0:
		t.vy -= JUMP_G * delta
		t.y += t.vy * delta
		if t.y <= 0.0:
			t.y = 0.0
			t.vy = 0.0
		return
	var lane := 0
	for i in LANES.size():
		if absf(t.x - LANES[i]) < absf(t.x - LANES[lane]):
			lane = i
	var air: float = 2.0 * float(leap.vy) / JUMP_G
	for o: Dictionary in obstacles:
		var d: float = float(o.s) - s
		if d > 0.0 and (lane in o.lanes) and d <= clampf(t.speed, 8.0, 45.0) * air * (0.32 + 0.14 * float(t.roll)) + float(t.len) * 0.5:
			t.vy = leap.vy
			t.y = 0.01
			if autopilot:
				print("[racer] fish leap: %s lane %d at s %.1f (%.1f m before the %s), %.1f m/s" % [t.kind, lane, s, d, o.kind, t.speed])
			return


func _leap_success(what: String) -> void:
	leap_counted = true
	leaps_ok += 1
	count_pulse = 1.0
	print("[racer] leap cleared #%d: over %s (we are at %.0f m, %.1f m up)" % [leaps_ok, what, dist, car_y])


## Level 2: warnings before the obstacles in our branch, the autopilot's leaps, and the crash if we swim into one.
func _obstacles(_delta: float) -> void:
	var lane := 0
	for i in LANES.size():
		if absf(car_x - LANES[i]) < absf(car_x - LANES[lane]):
			lane = i
	var air: float = 2.0 * float(leap.vy) / JUMP_G
	for o: Dictionary in obstacles:
		if not (lane in o.lanes):
			continue
		var d: float = float(o.s) - dist
		if not leap_active_state(state) or d > 320.0 or d < -float(o.depth) - 12.0:
			continue
		if state == "race":
			bell_t -= _delta
			if bell_t <= 0.0:
				bell_t = L.get("bell_every", 1.1)
				_snd("bell")
			if not o.warned and d > 0.0:
				o.warned = true
				_snd("horn")
				_msg(str(L.text.warn) % str(o.kind).to_upper(), 2.0, Color(1.0, 0.85, 0.3))
			# The koi is about 6 m long: nose 2.6 m ahead of its middle, tail 3 m behind.
			if autopilot and not no_jump and not airborne and leap_cool <= 0.0 and d > 2.6 and d - 2.6 <= maxf(speed, leap.min_speed) * air * 0.38:
				_leap()
		# Over it: "ok" only while the koi is in the air and high enough, from the nose reaching it to the tail leaving it.
		var over: bool = dist + 2.6 > float(o.s) and dist - 3.0 < float(o.s) + float(o.depth)
		if over:
			var high: bool = airborne and car_y >= float(leap.clear)
			o["ok"] = high and o.get("ok", true)
		elif o.has("ok") and not o.get("done", false) and dist - 3.0 >= float(o.s) + float(o.depth):
			o["done"] = true
			if o.ok and not o.hit:
				_leap_success("the %s at %.0f m" % [o.kind, float(o.s)])
		if state == "race" and not o.hit and dist + 2.6 > float(o.s) and dist - 3.0 < float(o.s) + float(o.depth) and car_y < float(leap.clear):
			o.hit = true
			crashes += 1
			invuln = 2.6
			speed = minf(speed, 7.0)
			crash_flash = 1.5
			_msg(str(L.text.gate) % str(o.kind).to_upper(), 2.0, Color(1, 0.3, 0.2))
			_snd("bad")
			print("[racer] crash #%d: %s at %.0f m (y %.2f)" % [crashes, o.kind, dist, car_y])


## A car that turns off at a cross street (`t.turn_s`, decided when it was spawned): it signals, gets into
## the outside lane, slows down, swings into the side street and is gone.
func _turn_off(t: Dictionary, node: Node3D, s: float, delta: float) -> void:
	var tu: Dictionary = L.turns
	var d: float = float(t.turn_s) - s
	var out_lane := 3 if t.turn_dir > 0.0 else 0
	if t.turning:
		t.rot = move_toward(t.rot, -t.turn_dir * PI * 0.5, 1.9 * delta)
		var a: float = absf(t.rot)
		t.speed = float(tu.speed) * cos(a)
		t.x += t.turn_dir * float(tu.speed) * sin(a) * delta
		if absf(t.x) > 52.0:
			t.z = 100.0        # (past the removal line: it is down the side street)
		return
	if d < -6.0:               # it never reached the outside lane in time: it drives on
		t.turn_s = -1.0
		t.stopping = true
		var bl0: Array = node.get_meta("blinkers")
		bl0[0].visible = false
		bl0[1].visible = false
		return
	if d > float(tu.signal):
		return
	if t.lane != out_lane and t.target < 0:
		var nl: int = t.lane + int(t.turn_dir)
		if _lane_free(nl, t.z, t) and not (absf(car_x - LANES[nl]) < 2.6 and absf(t.z - CAR_Z) < 30.0):
			t.target = nl
			t.blink = 0.2
	var at_edge: bool = t.lane == out_lane and t.target < 0
	if at_edge and d < float(tu.slow):
		t.speed = move_toward(t.speed, tu.speed, 16.0 * delta)
		_set_brake_lights(t, true)
	var bl: Array = (t.node as Node3D).get_meta("blinkers")
	bl[1 if t.turn_dir > 0.0 else 0].visible = fmod(Time.get_ticks_msec() / 1000.0, 0.5) < 0.25
	if at_edge and d < 2.0:
		t.turning = true
		turned += 1
		if autopilot:
			print("[racer] turn-off #%d: %s from lane %d at s %.0f" % [turned, t.kind, t.lane, s])


## Traffic keeps its distance from traffic: a vehicle never runs into the one ahead in its lane, and it eases
## off for one that is moving into its lane ahead of it (or whose lane it is moving into). The gap it wants
## grows with its speed (a time gap). Free again, it returns to its own cruising speed.
func _keep_gap(t: Dictionary, delta: float, at_gate: bool) -> void:
	if t.turning or no_gap:
		return
	var want_v: float = 1e9
	var tight := false
	for o: Dictionary in traffic:
		if is_same(o, t) or o.knocked or o.z >= t.z:
			continue      # (only what is ahead: smaller z)
		var same: bool = absf(o.x - t.x) < 2.3 or o.target == t.lane or (t.target >= 0 and (o.lane == t.target or o.target == t.target))
		if not same or o.y > 1.5 or t.y > 1.5:
			continue
		var gap: float = (t.z - o.z) - (float(t.len) + float(o.len)) * 0.5
		if gap > 60.0:
			continue
		var room: float = gap - (2.5 + float(t.speed) * 0.5)      # beyond the gap it wants to keep
		want_v = minf(want_v, maxf(0.0, float(o.speed) + room * 1.2))
		if gap < 4.0:
			tight = true
		if gap < 0.6:
			want_v = minf(want_v, maxf(0.0, float(o.speed) - (10.0 if gap < 0.0 else 2.0)))      # hard guarantee: never into its bumper
	if want_v < float(t.speed):
		t.speed = move_toward(t.speed, want_v, (30.0 if tight else 9.0) * delta)      # gently, unless it is close
		t["held"] = true
		if want_v < float(t.speed) - 1.0:
			_set_brake_lights(t, true)
	elif t.get("held", false) and not t.stopping and not at_gate and float(t.turn_s) < 0.0:
		t.speed = move_toward(t.speed, minf(t.cruise, want_v), 7.0 * delta)
		if float(t.speed) >= float(t.cruise) - 0.1:
			t["held"] = false
		if not t.stopping:
			_set_brake_lights(t, false)


## (dev, autopilot) Count pairs of traffic vehicles whose bodies overlap: same lane, both on the ground.
## Only within 260 m ahead: two rows can be spawned on top of each other 320 m out (the spawn layout is fixed);
## the one behind drops back at once and they are apart before they come this close.
func _check_overlaps() -> void:
	for i in traffic.size():
		var a: Dictionary = traffic[i]
		if a.knocked or a.turning or a.y > 0.8 or a.z < CAR_Z - 260.0:
			continue
		for j in range(i + 1, traffic.size()):
			var b: Dictionary = traffic[j]
			if b.knocked or b.turning or b.y > 0.8 or absf(a.x - b.x) > 1.5:
				continue
			if absf(a.z - b.z) < (float(a.len) + float(b.len)) * 0.5 - 0.2:
				var key := "%d-%d" % [a.id, b.id]
				if not overlap_seen.has(key):
					overlap_seen[key] = true
					overlaps += 1
					print("[racer] OVERLAP #%d: %s and %s in lane %d at s %.0f (%.0f m ahead of us)" % [overlaps, a.kind, b.kind, a.lane, _s_at(a.z), CAR_Z - a.z])


func _lane_free(lane: int, z: float, ignore: Dictionary) -> bool:
	for o in traffic:
		if not is_same(o, ignore) and absf(o.z - z) < 14.0 and (absf(o.x - LANES[lane]) < 2.5 or o.target == lane):
			return false
	return true


func _update_traffic(delta: float) -> void:
	if autopilot:
		_check_overlaps()
	var T := RacerTrack
	while state == "race" and dist >= next_row and next_row < race_len - 250.0:
		_spawn_row(next_row)
	# Cars waiting at the crossing gate (lanes 0-2), brake lights on.
	if has_ramp and not queue_spawned and dist > track.jump_s - 430.0 and dist < track.jump_s:
		queue_spawned = true
		for lane in 4:
			if lane == RAMP_LANE:
				continue
			var back: float = T.GATE + 4.0
			for k in 2:
				var kind: String = _pick(L.queue, qrng)
				var vlen: float = veh.LENGTH[kind]
				_add_traffic(kind, lane, CAR_Z - (track.jump_s - back - vlen * 0.5 - dist), 0.0, qrng, true)
				back += vlen + qrng.randf_range(2.0, 3.5)
	for i in range(traffic.size() - 1, -1, -1):
		var t: Dictionary = traffic[i]
		var node: Node3D = t.node
		var s := _s_at(t.z)
		if t.knocked:
			t.z += (speed - t.speed * 0.3) * delta
			t.vy -= 20.0 * delta
			t.y = maxf(0.0, t.y + t.vy * delta)
			t.rot += t.spin * delta
			t.x += signf(t.x - car_x + 0.01) * 6.0 * delta
		else:
			# The ramp lane stays clear for the whole run-up: anything in it (or heading
			# into it) moves over to lane 2, or quietly disappears if it is far off in the fog.
			var in_run: bool = has_ramp and s > track.jump_s - RAMP_CLEAR and s < track.jump_s + 40.0
			var evac: bool = has_ramp and s > track.jump_s - RAMP_EVAC and s < track.jump_s + 40.0
			if evac and t.speed > 0.0 and (t.lane == RAMP_LANE or t.target == RAMP_LANE) and t.target != EVAC_LANE and float(t.turn_s) < s:
				var cuts_us: bool = absf(car_x - LANES[EVAC_LANE]) < 2.6 and t.z > CAR_Z - 45.0
				if _lane_free(EVAC_LANE, t.z, t) and not cuts_us:
					t.target = EVAC_LANE
					t.blink = 0.8
				elif t.z < -180.0:
					t.z = 100.0        # past the removal line below
			# Moving traffic never runs the crossing: it slows to a stop behind the queue (lanes 0-2).
			var at_gate: bool = has_ramp and s < track.jump_s and s > track.jump_s - T.GATE - 60.0
			if t.speed > 0.0 and at_gate:
				t.speed = move_toward(t.speed, 0.0, 22.0 * delta)
			_keep_gap(t, delta, at_gate)
			_stop_short(t, delta, at_gate)
			if not leap.is_empty():
				_fish_leap(t, s, delta)
			node = t.node          # (brake lights may have rebuilt it)
			t.z += (speed - t.speed) * delta
			if autopilot and has_ramp and not t.turning and s < track.jump_s and t.z < CAR_Z - 3.0 and t.z > SPAWN_Z and absf(t.x - LANES[RAMP_LANE]) < 1.7 and t.speed > 0.0:
				ramp_seen = dist      # (dev) the last place from which the ramp lane had traffic ahead
			if autopilot and in_run and t.z < CAR_Z - 3.0 and t.z > SPAWN_Z and absf(t.x - LANES[RAMP_LANE]) < 1.7 and t.speed > 0.0:
				print("[racer] RAMP LANE BLOCKED by %s at %.0f m before the rails (z %.0f)" % [t.kind, track.jump_s - s, t.z])
			# Occasional lane changes (with blinkers) later in the race; never across the fork's median.
			if t.target < 0 and t.z > t.change_at and float(t.turn_s) < 0.0:
				var opts := []
				var in_fork: bool = s > track.fork[0] - 140.0 and s < track.fork[3]
				for dl in [-1, 1]:
					var nl: int = t.lane + dl
					var into_ramp: bool = has_ramp and nl == RAMP_LANE and s > track.jump_s - RAMP_EVAC - 100.0 and s < track.jump_s + 40.0
					# (room in that lane, and not into us: alongside, or coming up behind it within 2.5 s, in or on our way into that lane)
					var ahead_of_us: float = CAR_Z - t.z
					var into_us: bool = nl >= 0 and nl < 4 and ahead_of_us > -16.0 and ahead_of_us < maxf(16.0, (speed - float(t.speed)) * 2.5) \
						and (absf(car_x - LANES[clampi(nl, 0, 3)]) < 2.6 or lane_target == nl)
					if nl >= 0 and nl < 4 and not into_ramp and not into_us and _lane_free(nl, t.z, t) and not (in_fork and _other_branch(nl, t.lane)):
						opts.append(nl)
				if not opts.is_empty():
					t.change_at = 1e9
					t.target = opts[int(t.roll * opts.size()) % opts.size()]
					t.blink = 1.0
					for bq: Node3D in node.get_meta("blinkers"):
						bq.visible = false
				else:
					# No room yet: it waits, signalling, and gives up after a few seconds.
					var wait: float = t.get("wait", 0.0) + delta
					t["wait"] = wait
					var wl: int = t.lane + (1 if (t.roll > 0.5 and t.lane < 3) or t.lane == 0 else -1)
					(node.get_meta("blinkers") as Array)[0 if wl < t.lane else 1].visible = fmod(Time.get_ticks_msec() / 1000.0, 0.5) < 0.25
					if wait > 4.0:
						t.change_at = 1e9
						for bq: Node3D in node.get_meta("blinkers"):
							bq.visible = false
			if t.target >= 0:
				var bl: Array = node.get_meta("blinkers")
				var side := 0 if LANES[t.target] < t.x else 1
				bl[side].visible = fmod(Time.get_ticks_msec() / 1000.0, 0.5) < 0.25
				if t.blink > 0.0:
					t.blink -= delta
				else:
					t.x = move_toward(t.x, LANES[t.target], (5.0 if t.yielded else 2.2) * delta)
					if absf(t.x - LANES[t.target]) < 0.01:
						t.lane = t.target
						t.target = -1
						bl[0].visible = false
						bl[1].visible = false
			if float(t.turn_s) > 0.0:
				_turn_off(t, node, s, delta)
				node = t.node
			# Collision / near miss with the player.
			var dz: float = t.z - CAR_Z
			var reach: float = (t.len + 4.4) * 0.5
			# A car mostly behind us never crashes into us: it stopped short (see _stop_short).
			if not leap.is_empty() and leap_active_state(state) and not t.get("leapt", false):
				# A leap over a fish: it must be right under the koi (where it would have been a crash), the koi
				# high enough for as long as they overlap, and the fish behind us at the end.
				if absf(dz) < reach and absf(t.x - car_x) < 1.9 and t.y < 0.8:
					var high: bool = airborne and car_y >= 0.8
					t["lo"] = high and t.get("lo", true)
				elif t.has("lo"):
					if t.lo and dz >= reach:
						t["leapt"] = true
						_leap_success("a %s" % t.kind)
					t.erase("lo")
			if state == "race" and invuln <= 0.0 and not airborne and car_y < 0.8 and t.y < 0.8 and absf(dz) < reach and dz < reach * 0.35 and absf(t.x - car_x) < 1.9:
				_crash(t)
			elif not t.passed and dz > reach:
				t.passed = true
				var lat := absf(t.x - car_x)
				if state == "race" and lat < 3.1 and speed - t.speed > 12.0 and not airborne:
					near_misses += 1
					speed += 3.0
					_msg("NEAR MISS!", 0.7, Color(0.4, 0.9, 1.0))
					ctx.sfx.play("blink")
		# Place on the (curved, maybe forked) road.
		s = _s_at(t.z)
		node.transform = track.xf(s, track.side_of(t.x), t.x, t.y) * Transform3D(Basis(Vector3.UP, t.rot), Vector3.ZERO)
		if t.y > 0.0 and not t.knocked:      # leaping (level 2): nose up, then down
			node.transform = node.transform * Transform3D(Basis(Vector3.RIGHT, clampf(t.vy * 0.03, -0.4, 0.4)), Vector3.ZERO)
		var mir: MeshInstance3D = node.get_meta("mirror") if node.has_meta("mirror") else null
		if mir:
			mir.position.y = -2.0 * t.y
		if live_traffic:
			veh.tick(node, t, delta, t.z > CAR_Z - 110.0)
		if t.z > 30.0 or t.z < SPAWN_Z - 60.0:
			node.queue_free()
			traffic.remove_at(i)


## If we cut in front of a car (or slow down in front of it), it brakes hard,
## honks and stays behind us instead of hitting us. Afterwards it speeds back up.
func _stop_short(t: Dictionary, delta: float, at_gate: bool) -> void:
	var reach: float = (t.len + 4.4) * 0.5
	var dz: float = t.z - CAR_Z                       # > 0: it is behind us
	var gap: float = dz - reach                       # bumper-to-bumper
	# In our way: in the lane we are in, or the one we are moving into.
	var in_path: bool = absf(t.x - car_x) < 2.6 or (absf(t.x - (LANES[lane_target] as float)) < 2.6 and absf(car_x - t.x) < 4.0)
	# We are signalling into its lane (looking at it, sliding over) and it is alongside, a little behind: it drops back to make room.
	var merging: bool = absf(t.x - (LANES[lane_target] as float)) < 2.6 and absf(car_x - t.x) > 1.9 and absf(car_x - t.x) < 4.0
	var threat: bool = state != "intro" and state != "countdown" and not airborne and dz > reach * (0.0 if merging else 0.35) and in_path and t.speed > speed - 0.5
	if threat:
		var closing: float = t.speed - speed
		if gap < closing * closing / 40.0 + 6.0:
			t.speed = move_toward(t.speed, maxf(speed - 2.0, 0.0), 45.0 * delta)
			if not t.stopping:
				t.stopping = true
				_set_brake_lights(t, true)
				if not t.honked and gap < 12.0:
					t.honked = true
					_snd("cutoff" if L.sound.has("cutoff") else "honk")
		if gap < 0.4:
			# Hard guarantee: never touch our bumper.
			t.speed = minf(t.speed, maxf(speed - 3.0, 0.0))
	elif t.stopping and not at_gate and (not in_path or gap > 20.0):
		t.speed = move_toward(t.speed, t.cruise, 7.0 * delta)
		if t.speed >= t.cruise - 0.1:
			t.stopping = false
			_set_brake_lights(t, false)


func _crash(t: Dictionary) -> void:
	crashes += 1
	invuln = 1.3
	t.knocked = true
	t.vy = 5.0
	t.spin = randf_range(-6.0, 6.0)
	speed = minf(speed, t.speed * 0.55)
	crash_flash = 1.0
	_msg("CRASH!", 1.0, Color(1, 0.3, 0.2))
	_snd("bad")
	print("[racer] crash #%d at %.0f m (lane x %.1f, speed %.0f, hit %s lane %d target %d v %.0f)" % [crashes, dist, car_x, speed, t.kind, t.lane, t.target, t.speed])


func _update_car_visuals(delta: float) -> void:
	car.position = Vector3(car_x, car_y, CAR_Z)
	if smoke:      # overheating: smoke from the hood, thicker the longer it lasts
		var heat := clampf((rev_hot - HOT_SMOKE) / (HOT_BLOW - HOT_SMOKE), 0.0, 1.0)
		smoke.position = Vector3(car_x, car_y + 0.85, CAR_Z - 1.3)
		smoke.emitting = rev_hot > HOT_SMOKE and state == "race"
		smoke.scale_amount_min = 0.5 + 0.6 * heat
		smoke.scale_amount_max = 1.0 + 1.6 * heat
	car_p["boost"] = boost_t > 0.0
	car_p["cutting"] = city.cutting and state == "race"
	car_p["cutting_baby"] = city.cutting_baby
	if engine is MowerSound:
		(engine as MowerSound).cut = 1.0 if (city.cutting and state == "race" and not airborne) else 0.0
	if L.text.has("count") and int(city.mowed / 100.0) > count_mark:      # every 100 m counted: a small "+100" and a soft note
		count_mark = int(city.mowed / 100.0)
		count_pulse = 1.0
		car_p["pop_text"] = "+100"
		_snd("count")
	veh.animate(car_p, delta, speed, braking)
	_draw_trail(delta)
	_draw_paint()
	if car_p.has("cool") and not leap.is_empty():      # the leap's recharge ring
		(car_p.cool as ShaderMaterial).set_shader_parameter("fill", 1.0 - leap_cool / float(leap.cooldown))
	elif car_p.has("cool") and not boost.is_empty():   # the boost's
		(car_p.cool as ShaderMaterial).set_shader_parameter("fill", 1.0 - boost_cool / float(boost.cooldown))
	var pitch := 0.0
	if on_ramp:
		pitch = atan2(RacerTrack.RAMP_H, RacerTrack.RAMP_START - RacerTrack.RAMP_END)
	elif airborne:
		pitch = clampf(car_vy * 0.022, -0.3, 0.3)
	# Landing: a quick squash and rebound.
	var squash := 1.0
	if land_t < 0.5:
		squash = 1.0 - 0.22 * sin(land_t / 0.5 * PI) * exp(-land_t * 5.0) * 2.0
		pitch = -0.1 * sin(land_t / 0.5 * TAU) * (1.0 - land_t / 0.5)
	car_body.rotation = Vector3(pitch, -car_vx * 0.03, car_vx * 0.012)
	car_body.scale = Vector3(1.0 + (1.0 - squash) * 0.3, squash, 1.0)
	crash_flash = maxf(0.0, crash_flash - delta * 2.0)
	car_body.position = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * 0.08 * minf(crash_flash, 1.0)
	car.visible = invuln <= 0.0 or fmod(invuln, 0.2) < 0.13
	car_brake.visible = braking and state == "race"
	if car_mirror:
		car_mirror.position.y = -2.0 * car_y
	# Underglow / headlight pools stay on the road and fade as the car climbs.
	for g in car_ground_fx:
		var gi: MeshInstance3D = g
		gi.position.y = 0.03 - car_y
		gi.visible = car_y < 1.2
	for g: Node3D in car_p.get("water_fx", []):      # (level 2) these never leave the water
		g.position.y = 0.03 - car_y


func _is_eye_tracked_run() -> bool:
	return race_used_xr and gaze.xr_active and not race_forced_head and race_frames > 0 and float(race_eye_frames) / float(race_frames) >= 0.25


func _finish() -> void:
	engine.level = 0.0
	engine.stop()
	var tot := _rank_value()
	var defs := RacerBoard.board_defs(level)
	var probe_entry := {"time": snappedf(race_t, 0.01), "crashes": crashes, "total": snappedf(RacerBoard.total(race_t, crashes), 0.01),
		"manual": manual, "leaps": leaps_ok, "nip": int(city.mowed) if L.text.has("count") else 0, "score": int(tot)}
	var local_all := RacerBoard.entries(level)
	var best_rank := 999
	for bdef: Dictionary in defs:
		var r := RacerBoard.rank_in_view(local_all, bdef, probe_entry)
		if r > 0:
			best_rank = mini(best_rank, r)
		var g_entries := RacerBoard.online_view_entries(level, str(bdef.slot))
		var gr := RacerBoard.rank_in_view(g_entries, bdef, probe_entry)
		if gr > 0:
			best_rank = mini(best_rank, gr)
	var rank := best_rank if best_rank < 999 else 1
	if RacerBoard.mode(level) == "nip":
		print("[racer] ranked by catnip: %d m (%d mowed - %d crashes x %d m), time %.2f, would rank #%d (eye_tracked=%s)" % [int(tot), int(city.mowed), crashes, int(L.get("crash_nip", 0)), race_t, rank, _is_eye_tracked_run()])
	else:
		print("[racer] total %.2f (time %.2f + %d crashes) would rank #%d (eye_tracked=%s)" % [tot, race_t, crashes, rank, _is_eye_tracked_run()])
	var need_initials := str(UI.get_setting("laneracer", "initials", "")).strip_edges() == ""
	if autopilot or ctx.autotest or not _is_eye_tracked_run():
		_submit("")          # non-eye-tracked / dev runs never go on the leaderboard
	elif best_rank <= RacerBoard.SHOW or need_initials:
		_show_name_entry(rank, tot)
	else:
		_submit(str(UI.get_setting("laneracer", "initials", "YOU")))


## What this run is ranked by: time + 10 s per crash, or (RacerLevel `rank: "nip"`) catnip minus the crash cost.
func _rank_value() -> float:
	if RacerBoard.mode(level) == "nip":
		return maxf(0.0, float(int(city.mowed)) - float(L.get("crash_nip", 0)) * crashes)
	return RacerBoard.total(race_t, crashes)


## Arcade initials: a gaze keyboard (look at a letter, or look + trigger).
func _show_name_entry(rank: int, tot: float) -> void:
	state = "name"
	ctx.in_game_menu = true
	dash.visible = false
	msg_t = 0.0
	initials = str(UI.get_setting("laneracer", "initials", ""))
	initials_typed = false
	ctx.hand_cards = true      # a controller that is picked up can type instead of the eyes
	var c := Vector3(0, center.y, 0)
	var crash_txt := "" if crashes == 0 else "  (%s + %d crash%s)" % [_fmt_time(race_t), crashes, "" if crashes == 1 else "es"]
	if RacerBoard.mode(level) == "nip":
		crash_txt = "  in %s" % _fmt_time(race_t)
	name_panel = GazePanel.new(Vector2(1.5, 0.36), "", 32, Color(0.05, 0.05, 0.1, 0.85))
	name_panel.set_meta("head", "%s  #%d!   %s%s" % ["NEW RECORD" if rank == 1 else "TOP %d" % RacerBoard.SHOW, rank, RacerBoard.show(level, tot), crash_txt])
	anchor.add_child(name_panel)
	name_panel.position = UI.place(c, 0.0, 0.0, 13.5, 2.4)
	name_panel.look_at(anchor.to_global(c), Vector3.UP, true)
	name_panel.set_accent(rank == 1)
	for i in KEYS.size():
		var k: String = KEYS[i]
		var card := GazePanel.new(Vector2(0.23, 0.19), k, 40 if k.length() == 1 else 30)
		ctx.add_card(anchor, card, 1.2, _on_key.bind(k))
		card.position = UI.place(c, 0.0, -25.5 + (i % 7) * 8.5, 4.5 - (i / 7) * 7.6, 2.3)
		card.look_at(anchor.to_global(c), Vector3.UP, true)
		name_cards.append(card)
	_update_name_panel()
	ctx.sfx.play("win")


func _update_name_panel() -> void:
	var slots := ""
	for i in 3:
		slots += (initials[i] if i < initials.length() else "_") + " "
	name_pointer = ctx.pointer_hand
	var how := "Controller: point and pull the trigger" if name_pointer != "" else ("look at OK when done" + ("  ·  or point a controller" if gaze.xr_active else ""))
	name_panel.set_text("%s\nYour initials:   %s\n(%s)" % [name_panel.get_meta("head"), slots.strip_edges(), how])


func _on_key(k: String) -> void:
	if state != "name":
		return
	ctx.sfx.play("tick")
	match k:
		"DEL":
			initials_typed = true
			initials = initials.substr(0, maxi(initials.length() - 1, 0))
		"OK":
			if initials.strip_edges() == "":
				return
			UI.set_setting("laneracer", "initials", initials)
			_submit(initials)
			return
		_:
			if not initials_typed:
				initials = ""          # the first letter replaces last time's initials
				initials_typed = true
			if initials.length() < 3:
				initials += k
	_update_name_panel()


## Save the run (unless `who` is empty) and show the result with the board.
func _submit(who: String) -> void:
	for card in name_cards:
		ctx.remove_card(card)
	name_cards.clear()
	ctx.hand_cards = false
	ctx.in_game_menu = false
	if name_panel:
		name_panel.queue_free()
		name_panel = null
	state = "done"
	var tot := _rank_value()
	var nip_rank := RacerBoard.mode(level) == "nip"
	var id := ""
	var rank := 0
	var local_ranks := {"a": 0, "b": 0}
	var entry := {}
	if who != "":
		entry = {"name": who, "time": snappedf(race_t, 0.01), "crashes": crashes, "total": snappedf(RacerBoard.total(race_t, crashes), 0.01),
			"manual": manual, "style": style.id, "leaps": leaps_ok, "date": Time.get_datetime_string_from_system(false, true)}
		if L.text.has("count"):
			entry["nip"] = int(city.mowed)
			entry["score"] = int(tot)
		local_ranks = RacerBoard.add_dual(level, entry)
		rank = int(local_ranks.a) if int(local_ranks.a) > 0 else int(local_ranks.b)
		id = entry.id
		print("[racer] leaderboard: %s %s -> rank #%d" % [who, RacerBoard.show(level, tot), rank])
	# Back to floor level before the result panel is placed in front of the player.
	ctx.set_rig_offset(Vector3.ZERO)
	if not gaze.xr_active:
		ctx.desktop_camera.rotation.x = 0.0
	var will_sync: bool = who != "" and online_run_id != "" and not autopilot and not bool(ctx.autotest) and RacerBoard.API_URL != "" and not OS.has_feature("headless")
	var defs := RacerBoard.board_defs(level)
	var local_all := RacerBoard.entries(level)
	var local_boards := _build_dual_boards(defs, func(bdef: Dictionary) -> Array:
		return RacerBoard.rows_for_view(level, bdef, local_all, id, 8), "Local")
	var best_a := RacerBoard.view_best(level, local_all, defs[0])
	var local_label := "Local: no runs yet" if best_a.is_empty() else "Local: %s %s" % [best_a.name, RacerBoard.show(level, RacerBoard.value(level, best_a))]
	var local_view := {"boards": local_boards, "rank": rank, "is_best": rank == 1, "label": local_label}

	var world_boards := _build_dual_boards(defs, func(bdef: Dictionary) -> Array:
		return RacerBoard.rows_for_view(level, bdef, RacerBoard.online_view_entries(level, str(bdef.slot)), "", 8), "World")
	var w_cached := RacerBoard.online_best(level)
	var has_cached_world := not w_cached.is_empty()
	var world_label := ("World: %s %s" % [str(w_cached.get("name", "???")), RacerBoard.show(level, RacerBoard.value(level, w_cached))]) if has_cached_world else ("World: syncing..." if will_sync else "World: no runs yet")
	var world_view := {"boards": world_boards, "rank": 0, "is_best": false, "label": world_label}

	var note_txt := ""
	if who == "" and not autopilot and not bool(ctx.autotest) and not _is_eye_tracked_run():
		note_txt = "Eye tracking required to submit"

	var active_boards := world_boards if has_cached_world else local_boards
	var res := _result_dict(tot, rank, active_boards, "")
	res["views"] = {"world": world_view, "local": local_view}
	res["active_view"] = "world" if has_cached_world else "local"
	if note_txt != "":
		res["note"] = note_txt
	ctx.finish_game(roundi(tot * 10.0), "", res)
	var seq: int = ctx.result_seq
	if will_sync:
		var my_entry := entry.duplicate()
		var submit_payload := {
			"name": who,
			"time": snappedf(race_t, 0.01),
			"crashes": crashes,
			"manual": manual,
			"leaps": leaps_ok,
			"style": style.id,
			"splits": run_splits,
		}
		if L.text.has("count"):
			submit_payload["nip"] = int(city.mowed)
		RacerBoard.submit_online(ctx, level, online_run_id, submit_payload, func(ok: bool, data: Dictionary) -> void:
			if ok:
				var gid := str(data.get("id", ""))
				var gboards: Dictionary = data.get("boards", {})
				var g_arr: Array = []
				var best_global_rank := 999
				for bdef: Dictionary in defs:
					var slot := str(bdef.slot)
					var bv: Dictionary = gboards.get(slot, {})
					var r_slot := int(bv.get("rank", 0))
					if r_slot > 0:
						best_global_rank = mini(best_global_rank, r_slot)
					var rows_slot := RacerBoard.rows_for_view(level, bdef, bv.get("entries", []), gid, 8, my_entry if r_slot > 0 else {}, r_slot)
					g_arr.append({"board_title": "World: " + str(bdef.title), "rule": str(bdef.rule), "rows": rows_slot})
				var grank := best_global_rank if best_global_rank < 999 else int(data.get("rank", 0))
				var w := RacerBoard.online_best(level)
				var w_lbl := "World: no runs yet" if w.is_empty() else "World: %s %s" % [str(w.get("name", "???")), RacerBoard.show(level, RacerBoard.value(level, w))]
				ctx.update_result_world_view(seq, {"boards": g_arr, "rank": grank, "is_best": grank == 1, "label": w_lbl}, true)
			else:
				world_view["label"] = "World: offline"
				ctx.update_result_world_view(seq, world_view, false))
	elif not autopilot and not bool(ctx.autotest) and not OS.has_feature("headless") and RacerBoard.API_URL != "" and not has_cached_world:
		RacerBoard.fetch_online(ctx, level, func(ok: bool, data: Dictionary) -> void:
			if not ok:
				return
			var gboards: Dictionary = data.get("boards", {})
			var g_arr: Array = []
			for bdef: Dictionary in defs:
				var slot := str(bdef.slot)
				var bv: Dictionary = gboards.get(slot, {})
				var rows_slot := RacerBoard.rows_for_view(level, bdef, bv.get("entries", []), "", 8)
				g_arr.append({"board_title": "World: " + str(bdef.title), "rule": str(bdef.rule), "rows": rows_slot})
			var w := RacerBoard.online_best(level)
			var w_lbl := "World: no runs yet" if w.is_empty() else "World: %s %s" % [str(w.get("name", "???")), RacerBoard.show(level, RacerBoard.value(level, w))]
			ctx.update_result_world_view(seq, {"boards": g_arr, "rank": 0, "is_best": false, "label": w_lbl}, true))


func _build_dual_boards(defs: Array, rows_fn: Callable, prefix: String) -> Array:
	var out: Array = []
	for bdef: Dictionary in defs:
		out.append({"board_title": "%s: %s" % [prefix, str(bdef.title)], "rule": str(bdef.rule), "rows": rows_fn.call(bdef)})
	return out


func _result_dict(tot: float, rank: int, board_list: Array, record_txt: String) -> Dictionary:
	var nip_rank := RacerBoard.mode(level) == "nip"
	var crash_txt := "%d crash%s" % [crashes, "" if crashes == 1 else "es"]
	var res := {"title": str(L.name), "rank": rank, "is_best": rank == 1, "boards": board_list}
	if nip_rank:
		res["hero"] = _thousands(tot)
		res["label"] = "m of catnip"
		res["facts"] = "%s%s" % [_fmt_time(race_t), ("  ·  %s (-%d m)" % [crash_txt, int(L.get("crash_nip", 0)) * crashes]) if crashes > 0 else "  ·  no crashes"]
		res["rule"] = "most catnip"
	else:
		res["hero"] = RacerBoard.fmt(tot)
		res["label"] = "time" if crashes == 0 else "%s + %s × 10 s" % [_fmt_time(race_t), crash_txt]
		res["rule"] = "time + 10 s per crash"
		if L.get("hud", "") == "leaps":
			res["facts"] = "%d leap%s cleared  ·  %s" % [leaps_ok, "" if leaps_ok == 1 else "s", crash_txt if crashes > 0 else "no crashes"]
		else:
			res["facts"] = "top %s  ·  %d near miss%s" % [UI.fmt_speed(top_speed * float(L.speed_scale)), near_misses, "" if near_misses == 1 else "es"]
	if record_txt != "":
		res["record"] = record_txt
	# A card to go straight on to the next level (after the last one: back to level 1).
	var nxt := level % RacerLevel.COUNT + 1
	res["next"] = {"label": "Next level" if nxt > level else "Level 1", "call": _go_level.bind(nxt)}
	return res


func _go_level(n: int) -> void:
	UI.set_setting("laneracer", RacerLevel.SETTING, n)
	print("[racer] level -> %d" % n)
	ctx.start_game.call_deferred(ctx.current_game)
