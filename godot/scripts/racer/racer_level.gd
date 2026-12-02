class_name RacerLevel
extends RefCounted
## Lane Racer's levels. The rules are the same in every level; a level only
## says which course, world, vehicles, sounds and words to use.
##
##   1  City       cars at night (looks: cel / ps1 / rain), train crossing
##   2  Koi River  a koi in an ink-wash painting (one look: ink), a weir
##   (3 is planned: cats mowing catnip. Add its definition here.)
##
## Fields:
##   course      {curves, fork, fork_m, jump_s} for RacerTrack (empty = level 1's)
##   race_len    metres; traffic_seed / queue_seed make the traffic identical every run
##   world       script with RacerCity's interface (set_style, update, build_skyline, ...)
##   vehicles    script with RacerCars' interface (player, traffic, mark_honkable, LENGTH, COLORS, ...)
##   styles      looks the player can cycle through; the first is the default
##   kinds       traffic mix: [threshold, kind] pairs tried in order against a random 0..1, else `kind_default`
##   queue       kinds waiting at the jump's gate
##   sound       game sound name -> sfx name; "engine" picks the continuous sound
##   text        words shown to the player

const COUNT := 2
const SETTING := "level"

const DEFS := {
	1: {
		"name": "City",
		"course": {},
		"race_len": 3300.0,
		"traffic_seed": 1001,
		"queue_seed": 2002,
		"world": preload("res://scripts/racer/racer_city.gd"),
		"vehicles": preload("res://scripts/racer/racer_cars.gd"),
		"styles": ["cel", "ps1", "rain"],
		"default_style": "rain",
		"gears": true,
		"kinds": [[0.12, "van"], [0.2, "truck"], [0.27, "bus"], [0.42, "taxi"], [0.65, "hatch"]],
		"kind_default": "sedan",
		"queue": ["sedan", "hatch", "taxi", "van"],
		"speed_scale": 1.0,
		"sound": {"engine": "engine"},
		"text": {
			"intro": "Eyes open = gas.  Squint = ease off.  Close both eyes = BRAKE.\nLook at a lane just ahead of the car to move into it.\nThe road forks and a train crosses: take the RAMP in the right lane.",
			"warn": "TRAIN!  RAMP: RIGHT LANE", "gate": "CRASH!  RAMP = RIGHT LANE", "honk": "BEEP BEEP!",
			"jumped": "jumped the train", "horn_on": "Horn: ON (wink LEFT eye)\ngreen-light cars pull over", "honks": "honk",
		},
	},
	2: {
		"name": "Koi River",
		"course": {
			"curves": [[240.0, 560.0, -0.0020], [620.0, 900.0, 0.0020], [1380.0, 1700.0, 0.0012],
				[1760.0, 2060.0, -0.0020], [2100.0, 2360.0, 0.0018], [2760.0, 3040.0, 0.0020], [3080.0, 3240.0, -0.0014]],
			"fork": [960.0, 1130.0, 1330.0, 1500.0],
			"fork_m": 12.0,
			"jump_s": 2560.0,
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
		"sound": {"engine": "water", "bell": "temple", "horn": "gong", "honk": "bloop", "jump": "leap", "land": "splash", "bad": "thud"},
		"text": {
			"intro": "Eyes open = swim.  Squint = ease off.  Close both eyes = BRAKE.\nLook at a lane just ahead of the koi to move into it.\nThe river parts around an island, then a weir: LEAP from the right lane.",
			"warn": "WEIR!  LEAP: RIGHT LANE", "gate": "ROCKS!  LEAP = RIGHT LANE", "honk": "BLOOP!",
			"jumped": "leapt the weir", "horn_on": "Splash: ON (wink LEFT eye)\nred-ring fish move over", "honks": "splash",
		},
	},
}


static func def(level: int) -> Dictionary:
	return DEFS[level if DEFS.has(level) else 1]


static func label(level: int) -> String:
	return "Level %d: %s" % [level, def(level).name]
