class_name RacerLevel
extends RefCounted
## Lane Racer's levels. The rules are the same in every level; a level only
## says which course, world, vehicles, sounds and words to use.
##
##   1  City       cars at night (looks: cel / ps1 / rain), train crossing
##   2  Koi River  a koi in an ink-wash painting (one look: ink); it leaps logs, rocks and a weir
##   3  Catnip     cats pushing mowers through catnip (one look: meadow), a river
##
## Fields:
##   course      {curves, fork, fork_m, fork_x, jump_s} for RacerTrack (empty = level 1's)
##   race_len    metres; traffic_seed / queue_seed make the traffic identical every run
##   world       script with RacerCity's interface (set_style, update, build_skyline, ...)
##   vehicles    script with RacerCars' interface (player, traffic, mark_honkable, LENGTH, COLORS, ...)
##   styles      looks the player can cycle through; the first is the default
##   kinds       traffic mix: [threshold, kind] pairs tried in order against a random 0..1, else `kind_default`
##   queue       kinds waiting at the jump's gate
##   sound       game sound name -> sfx name; "engine" picks the continuous sound
##   text        words shown to the player
## Optional (levels 1 and 2 use the game's defaults):
##   camera      where the player sits and where lanes are picked, in metres:
##               car_z (the vehicle, negative = ahead), rig_y (the rig is raised by this; the eye is about 1.6 m above),
##               desktop_pitch (degrees), pick_near..pick_far (gaze this far ahead of the vehicle picks lanes),
##               pick_start (where the painted pads begin), pick_unlock, pick_bar, pick_y (height of the pads)
##   palette     colours and numbers of the look (see RacerStyle.MEADOW for the keys)
##               pick_frame (true: pads are full frames); or pick_deg {near, start, far, unlock, bar}: the same
##               zone as angles below the horizon (overrides the metres), pick_plane (height the gaze is dropped onto)
##   ramp_clear  the ramp lane is free of traffic for this many metres before the jump; ramp_evac: traffic starts
##               leaving it this far out. (The ramp's lane is the course's `ramp_lane`, default 3.)
##   jump        {k, vy, gravity}: upward take-off speed = forward speed x k, within vy (Vector2 min, max)
##   ramp        false = no ramp / gate at jump_s; `obstacles` ([{s, depth, lanes, kind}]) are leapt over instead
##   leap        {vy, gravity, cooldown, min_speed, clear, wink_s}: the left wink is a leap, not the horn
##   horn        false = no horn, no honkable traffic
##   board       leaderboard key (default "level<N>")
##   thin        {from, gap0, gap1, max0, max1, late}: traffic thins out after `from` (0..1 of the course)
##   boost       {add, time, cooldown, wink_s}: the left wink is a speed boost, not the horn
##   sleepers    with `horn: false`: the would-be honkable share become slow sleep-walkers (speed factor)
##   calm        {until, gap, max}: sparser traffic for rows before distance `until`
##   turns       turning traffic at the course's `cross` streets (see level 1)
##   rank        "time" (default: time + 10 s per crash) or "nip" (most catnip; `crash_nip` metres off per crash)
##   hud         "count" = the race HUD shows only the level's count (catnip), big; "leaps" = it shows
##               successful leaps instead of crashes
##   live_traffic  true = the game calls vehicles.tick() for every traffic vehicle each frame
##   bell_every  seconds between warning bells before the jump

const COUNT := 3
const SETTING := "level"

const DEFS := {
	1: {
		"name": "City",
		# Cross streets: side roads that traffic turns off into. None in the fork (1020-1580) or at the crossing (2400).
		"course": {"cross": [190.0, 500.0, 760.0, 1700.0, 1960.0, 2100.0, 2650.0, 2880.0, 3100.0]},
		"race_len": 3300.0,
		"traffic_seed": 1001,
		"queue_seed": 2002,
		"world": preload("res://scripts/racer/racer_city.gd"),
		"vehicles": preload("res://scripts/racer/racer_cars.gd"),
		"styles": ["cel", "ps1", "rain"],
		"default_style": "rain",
		"gears": true,
		"board": "level1c",         # cross streets, turning traffic and fewer cars before the ramp: a fresh leaderboard
		# Fewer cars before the train crossing: rows `gap` times as far apart and at most `max` cars per row until `until`.
		"calm": {"until": 2400.0, "gap": 1.7, "max": 2},
		# Turning traffic. Each car draws two numbers when it is spawned, one for each of the next two cross streets:
		# it turns off there if the number is under `p`, or, at a cross street in the last `zone` metres before
		# the jump, under `p_right` (lanes 2-3, which turn right) / `p_left` (lanes 0-1). So the right lanes empty
		# out before the ramp. Turning cars signal from `signal` m, slow to `speed` m/s over the last `slow` m.
		"turns": {"p": 0.22, "zone": 520.0, "p_right": 0.85, "p_left": 0.45, "signal": 150.0, "slow": 32.0, "speed": 13.0},
		"ramp_warn": 400.0,         # (autopilot) it heads for the ramp lane from the "400 m" sign
		# The ramp lane is only kept clear for the last stretch: 220 m is 2.4 s at top speed (3.7 s at 60 m/s), just
		# before the "200 m" sign, and traffic starts leaving it 120 m earlier. Before that it has traffic like any lane.
		"ramp_clear": 220.0,
		"ramp_evac": 340.0,
		"kinds": [[0.12, "van"], [0.2, "truck"], [0.27, "bus"], [0.42, "taxi"], [0.65, "hatch"]],
		"kind_default": "sedan",
		"queue": ["sedan", "hatch", "taxi", "van"],
		"speed_scale": 1.0,
		"sound": {"engine": "engine"},
		"text": {
			"intro": "Eyes open = gas.  Squint = ease off.  Close both eyes = BRAKE.\nLook at a lane just ahead of the car to move into it.\nWink your LEFT eye to HONK: cars with a green light pull over.\nThe road forks and a train crosses: take the RAMP in the right lane.",
			"warn": "TRAIN!  RAMP: RIGHT LANE", "gate": "CRASH!  RAMP = RIGHT LANE", "honk": "BEEP BEEP!",
			"jumped": "jumped the train", "horn_on": "Horn: ON (wink LEFT eye)\ngreen-light cars pull over", "honks": "honk",
		},
	},
	2: {
		"name": "Koi River",
		"course": {
			"curves": [[240.0, 560.0, -0.0020], [620.0, 900.0, 0.0020], [1380.0, 1700.0, 0.0012],
				[1760.0, 2060.0, -0.0020], [2100.0, 2360.0, 0.0018], [2760.0, 3040.0, 0.0020], [3080.0, 3240.0, -0.0014]],
			"fork": [960.0, 1130.0, 1530.0, 1700.0],
			"fork_m": 12.0,
			"fork_x": 3.6,          # the river parts between lanes 2 and 3: three lanes left, one right
			"jump_s": 2560.0,       # (the weir; only the signs use it here)
		},
		"race_len": 3400.0,
		"traffic_seed": 3003,
		"queue_seed": 4004,
		"world": preload("res://scripts/racer/racer_river.gd"),
		"vehicles": preload("res://scripts/racer/racer_fish.gd"),
		"styles": ["ink"],
		"default_style": "ink",
		"gears": false,
		"kinds": [[0.12, "turtle"], [0.2, "pads"], [0.27, "catfish"], [0.42, "gold"], [0.65, "small"]],
		"kind_default": "carp",
		"queue": ["carp", "small", "gold", "turtle"],
		"speed_scale": 0.25,
		"board": "level2c",         # a little less traffic (and leap instead of ramp before that): a fresh leaderboard
		"calm": {"until": 1e9, "gap": 1.25, "max": 3},      # a little less traffic: every row 1.25 times as far apart
		"ramp": false,
		"horn": false,              # the left wink is the leap here
		"hud": "leaps",             # the race HUD counts leaps that cleared something instead of crashes
		# The leap: up at `vy` m/s under `gravity` (about 2.9 m high, 1.05 s in the air: 63 m at 60 m/s; it stays
		# below the player's eyes, 3.8 m up, so the koi is seen from above all the way), then
		# `cooldown` seconds (from take-off) before the next. `clear` = how high the koi must be over an
		# obstacle, `min_speed` = a leap always carries at least this fast, `wink_s` = how long the left eye must stay shut.
		"leap": {"vy": 11.0, "gravity": 21.0, "cooldown": 2.8, "min_speed": 18.0, "clear": 1.0, "wink_s": 0.1},
		# Things to leap over: `depth` metres from `s`, across these lanes. In the fork the left branch
		# (lanes 0-2, with traffic) has one log; the right branch (lane 3, no traffic) has two rock bars.
		"obstacles": [
			{"s": 1180.0, "depth": 2.6, "lanes": [3], "kind": "rocks"},
			{"s": 1340.0, "depth": 2.6, "lanes": [0, 1, 2], "kind": "log"},
			{"s": 1490.0, "depth": 2.6, "lanes": [3], "kind": "rocks"},
			{"s": 2557.0, "depth": 5.0, "lanes": [0, 1, 2, 3], "kind": "weir"},
		],
		"sound": {"engine": "water", "bell": "temple", "horn": "gong", "honk": "bloop", "jump": "leap", "land": "splash", "bad": "thud"},
		"text": {
			"intro": "Eyes open = swim.  Squint = ease off.  Close both eyes = BRAKE.\nLook at a lane just ahead of the koi to move into it.\nWINK your LEFT eye to LEAP over logs, rocks and the weir.\nThe leap needs a moment to recharge: the ring around the koi turns red when it is ready.",
			"warn": "%s AHEAD:  WINK LEFT TO LEAP", "gate": "%s!  WINK LEFT TO LEAP", "honk": "BLOOP!", "jump": "LEAP!", "leap_wait": "NOT YET",
			"jumped": "leapt", "jumps": "leaps", "horn_on": "", "honks": "splash",
		},
	},
	3: {
		"name": "Catnip Meadow",
		"course": {
			"curves": [[220.0, 520.0, 0.0018], [580.0, 840.0, -0.0020], [1340.0, 1640.0, -0.0014],
				[1700.0, 2000.0, 0.0020], [2040.0, 2340.0, -0.0016], [2900.0, 3180.0, -0.0018], [3220.0, 3460.0, 0.0018], [3500.0, 3760.0, -0.0012]],
			"fork": [900.0, 1070.0, 1290.0, 1460.0],
			"fork_m": 14.0,
			"jump_s": 2700.0,
			"ramp_lane": 2,         # the dock is in the third lane from the left
		},
		"race_len": 3950.0,
		"traffic_seed": 5005,
		"queue_seed": 6006,
		"world": preload("res://scripts/racer/racer_meadow.gd"),
		"vehicles": preload("res://scripts/racer/racer_cats.gd"),
		"styles": ["meadow"],
		"default_style": "meadow",
		"gears": false,
		"kinds": [[0.2, "big"], [0.45, "small"]],
		"kind_default": "cat",
		"queue": ["cat", "small", "big"],
		"speed_scale": 0.2,
		"live_traffic": true,
		"bell_every": 0.9,
		"board": "level3d",         # ranked by catnip now (baby catnip counts double): a fresh leaderboard
		"rank": "nip",              # the leaderboard: most catnip first (ties: the faster time)
		"crash_nip": 100,           # ... and every crash costs this many metres of catnip
		"hud": "count",             # the race HUD is just the catnip count, big
		"ramp_clear": 220.0,        # (as in level 1)
		"ramp_evac": 340.0,
		"horn": false,              # the left wink is the boost here
		"sleepers": 0.6,            # the share of cats that would be honkable are sleep-walkers at this share of their speed
		# Traffic thins out: from 40 % of the course the rows are gap0 (rising to gap1 at the finish) times as far apart,
		# with at most max0 cats per row, max1 after `late` (0..1 of that stretch).
		"thin": {"from": 0.4, "gap0": 1.3, "gap1": 2.6, "max0": 2, "max1": 1, "late": 0.4},
		# The boost: +add m/s that eases out over `time` seconds; `cooldown` seconds (from its start) before the next.
		"boost": {"add": 12.0, "time": 1.5, "cooldown": 4.0, "wink_s": 0.1},
		"sound": {"engine": "mower", "bell": "chime", "horn": "quack", "cutoff": "meow", "jump": "hop", "land": "thump",
			"bad": "yowl", "pickup": "sparkle", "boost": "purrzoom", "count": "nip"},
		"text": {
			"intro": "Eyes open = mow.  Squint = ease off.  Close both eyes = BRAKE.\nLook at a lane just ahead of your cat to move into it.\nWINK your LEFT eye for a BOOST; the ring around the cat turns gold when it is ready.\nMOST CATNIP WINS: fresh catnip counts once, the lime BABY catnip that grows back behind every mower counts DOUBLE.\nThe path splits around a pond, then a river: take the DOCK in the THIRD lane (the signs point at it).",
			"warn": "RIVER!  DOCK: 3RD LANE", "gate": "FENCE!  DOCK = 3RD LANE", "jump": "HOP!",
			"jumped": "hopped the river", "boost": "ZOOM!", "boost_wait": "NOT YET",
			"count": "nip %s m", "counted": "%s m of catnip",
			"pickup": "ZOOMIES!  ¢50", "pickups": "zoomies",
		},
		# Closer than the other levels: the cat is small. The cat sits about 29 degrees below the horizon and the pads
		# (more than the project's +-15 degree comfort rule; to be judged in the headset); the lane pads are 8-16 degrees down.
		"camera": {"car_z": -6.0, "rig_y": 3.2, "desktop_pitch": -18.0,
			# The pick zone as angles below the horizon, the same band of the view as in levels 1 and 2 (there, in
			# metres: -3 .. 18 m ahead of a car 10 m away, seen from 3.8 m up). The pads float above the catnip
			# (`pick_y`), and the gaze is dropped onto that height (`pick_plane`), not onto the ground under it.
			"pick_deg": {"near": 28.5, "start": 15.7, "far": 7.7, "unlock": 8.6, "bar": 8.4},
			"pick_y": 0.68, "pick_plane": 0.68, "pick_frame": true},
		# A low hop: the eye is not raised for the jump, and the cat must not fly up out of view.
		"jump": {"k": 0.06, "vy": Vector2(4.0, 5.5), "gravity": 30.0},
		# Late afternoon: sage and blue-sage catnip with amber tips on a dark bed, light-brown swaths, a peach sky.
		"palette": {
			"sky_top": Color(0.4, 0.55, 0.85), "sky_hor": Color(1.0, 0.85, 0.66), "cloud_lit": Color(1.0, 0.92, 0.8), "cloud_shade": Color(0.86, 0.68, 0.64),
			"cloud_scale": 0.45, "cloud_cover": 0.66, "cloud_soft": 0.06,
			"grass": [Color(0.33, 0.4, 0.2), Color(0.37, 0.44, 0.22)],
			"nips": [Color(0.36, 0.56, 0.36), Color(0.3, 0.52, 0.46)], "flowers": [Color(0.56, 0.68, 0.42), Color(0.5, 0.68, 0.56)],
			"rim": Color(0.2, 0.13, 0.0), "bed": 0.6, "zoom": Color(0.9, 0.86, 0.6),
			"swath": [Color(0.6, 0.46, 0.32), Color(0.66, 0.51, 0.35)], "cue": Color(0.3, 1.0, 0.45),
			# Baby catnip (regrown a second after any mower passed): lime with pink tips, the bed under it lighter.
			"baby": Color(0.7, 0.92, 0.4), "baby_tip": Color(1.0, 0.62, 0.78), "baby_bed": Color(0.42, 0.52, 0.2),
			"water": [Color(0.3, 0.5, 0.68), Color(0.36, 0.56, 0.72)], "foam": Color(0.9, 0.93, 0.95),
			"tint": Vector3(1.1, 0.98, 0.84), "amb": 0.6, "sun": 0.55, "fog": Vector2(90.0, 650.0), "blade_fade": Vector2(40.0, 60.0),
		},
	},
}


static func def(level: int) -> Dictionary:
	return DEFS[level if DEFS.has(level) else 1]


static func label(level: int) -> String:
	return "Level %d: %s" % [level, def(level).name]
