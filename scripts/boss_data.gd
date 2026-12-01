class_name BossData
extends RefCounted
## The bosses on the boss select screen. main.gd spawns the chosen one (Game.boss_id) where
## the golem stands in scenes/main.tscn; the golem is the default, so the tests and a fresh
## game start against it.

const ORDER: Array[StringName] = [&"golem", &"hunter", &"executioner"]

const BOSSES := {
	&"golem": {
		"name": "The Mossbound Colossus",
		"blurb": "A walking ruin with a molten core. Slow, huge, and it hits like a landslide. Learn its windups, punish its recoveries, shoot its sweeps.",
		"scene": "res://scenes/golem.tscn",
	},
	&"hunter": {
		"name": "The Fallen Hunter",
		"blurb": "A knight who walked this road before you, with your own tools: a trick weapon, a gun and a flask. Quick, cunning, and it dodges back.",
		"scene": "res://scenes/hunter.tscn",
	},
	&"executioner": {
		"name": "The Hollow Executioner",
		"blurb": "A headsman in an iron cage, dragging a crescent axe. Patient and cruel: it feints, it waits you out, and in co-op it marks one of you for the block.",
		"scene": "res://scenes/executioner.tscn",
	},
}


static func index_of(id: StringName) -> int:
	return maxi(ORDER.find(id), 0)
