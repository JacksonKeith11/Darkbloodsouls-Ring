class_name BossData
extends RefCounted
## The bosses on the boss select screen. main.gd spawns the chosen one (Game.boss_id) where
## the golem stands in scenes/main.tscn; the golem is the default, so the tests and a fresh
## game start against it.

const ORDER: Array[StringName] = [&"golem", &"hunter", &"executioner", &"clockwork"]

const BOSSES := {
	&"golem": {
		"name": "The Mossbound Colossus",
		"blurb": "A walking ruin with a molten core. Slow, huge, and it hits like a landslide. Learn its windups, punish its recoveries, shoot its sweeps.",
		"scene": "res://scenes/golem.tscn",
		"music": &"golem",
	},
	&"hunter": {
		"name": "The Fallen Hunter",
		"blurb": "A knight who walked this road before you, with your own tools: a trick weapon, a gun and a flask. Quick, cunning, and it dodges back.",
		"scene": "res://scenes/hunter.tscn",
		"music": &"hunter",
	},
	&"executioner": {
		"name": "The Hollow Executioner",
		"blurb": "A headsman in an iron cage, dragging a crescent axe. Patient and cruel: it feints, it waits you out, and in co-op it marks one of you for the block.",
		"scene": "res://scenes/executioner.tscn",
		"music": &"executioner",
	},
	&"clockwork": {
		"name": "The Clockwork Knight",
		"blurb": "A brass automaton behind a tower shield. Swings that meet the shield bounce off. It winds faster as the fight goes on; strike the key in its back.",
		"scene": "res://scenes/clockwork.tscn",
		"music": &"clockwork",
	},
}


## Ways to fight them, picked on the boss select (and in the online lobby). Game.mode holds the pick.
const MODE_ORDER: Array[StringName] = [&"normal", &"nightmare", &"unhealing"]
const MODES := {
	&"normal": {"name": "Normal", "blurb": "The fight as it was made."},
	&"nightmare": {"name": "Nightmare",
		"blurb": "It wakes already in its second phase, with 35% more health, 30% harder blows and a quicker pace."},
	&"unhealing": {"name": "Unhealing", "blurb": "No flasks. Rally is the only way to win health back."},
}
## Boss Rush: every boss in ORDER, one after another, in the chosen mode. Your health comes back
## between fights; your flasks don't. Offline only.
const RUSH := {
	"name": "Boss Rush",
	"blurb": "All four, one after another. Your health comes back between them, but your flasks don't.",
}

## Bosses felled in a mode are remembered under a key: the boss's id ("rush" for the rush), plus
## ":mode" for any mode but normal.
static func felled_key(id: StringName, mode: StringName) -> StringName:
	return id if mode == &"normal" else StringName("%s:%s" % [id, mode])


static func index_of(id: StringName) -> int:
	return maxi(ORDER.find(id), 0)
