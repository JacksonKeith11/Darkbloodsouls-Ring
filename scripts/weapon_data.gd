class_name WeaponData
extends RefCounted
## The trick weapons. Each weapon has a normal form and a trick form; transforming swaps
## the model in the knight's hand and the moveset.
##
## A form: name, two_handed (picks the two-handed idle/run), mesh (node in
## assets/weapons/weapons.glb), hitbox [centre along the weapon, length, width] in metres,
## rally (multiplier on health regained per hit), light (the combo, cycled through),
## heavy (chargeable), transform_attack (the swing used when you transform *into* this
## form mid-combo).
##
## A move: anim, windup / active / recovery (seconds), damage, poise (poise damage),
## lunge (forward speed at the start), cost (stamina). Optional: charge (seconds of extra
## hold on the heavy, for up to +50%).

## Display order on the loadout screen.
const ORDER: Array[StringName] = [&"saw_cleaver", &"holy_sword", &"threaded_cane", &"hunter_axe"]

const WEAPONS := {
	&"saw_cleaver": {
		"name": "Saw Cleaver",
		"blurb": "Fast serrated cleaver that unfolds into a long saw. Great rally.",
		"forms": [&"cleaver", &"cleaver_ext"],
	},
	&"holy_sword": {
		"name": "Holy Moonsword",
		"blurb": "Thrusting longsword; sheathe it in its scabbard for a two-handed greatsword that staggers.",
		"forms": [&"sword", &"greatsword"],
	},
	&"threaded_cane": {
		"name": "Threaded Cane",
		"blurb": "Quick, light cane that uncoils into a whip with enormous reach. Low poise damage.",
		"forms": [&"cane", &"whip"],
	},
	&"hunter_axe": {
		"name": "Hunter Axe",
		"blurb": "Hard-hitting hand axe; the haft extends into a poleaxe with a spinning heavy.",
		"forms": [&"axe", &"poleaxe"],
	},
}

## Animation marks: end of windup, end of the live frames, end (seconds in the animation).
const ANIM_MARKS := {
	&"Light1": [0.2, 0.333, 0.667],
	&"Light2": [0.167, 0.267, 0.7],
	&"Heavy": [0.467, 0.6, 1.167],
	&"Thrust": [0.233, 0.367, 0.733],
	&"Lash": [0.233, 0.433, 0.867],
	&"TwoH_Slash": [0.267, 0.4, 0.867],
	&"TwoH_Sweep": [0.267, 0.4, 0.867],
	&"TwoH_Heavy": [0.533, 0.7, 1.333],
	&"Spin": [0.2, 0.667, 1.0],
}


static func move(anim: StringName, windup: float, active: float, recovery: float, damage: float,
		poise: float, lunge: float, cost: float, charge := 0.0) -> Dictionary:
	return {"anim": anim, "windup": windup, "active": active, "recovery": recovery, "damage": damage,
		"poise": poise, "lunge": lunge, "cost": cost, "charge": charge}


static var FORMS := {
	&"cleaver": {
		"name": "Saw Cleaver", "two_handed": false, "mesh": "cleaver",
		"hitbox": [0.4, 0.62, 0.18], "rally": 1.3,
		"light": [move(&"Light2", 0.14, 0.10, 0.30, 32, 10, 2.2, 12), move(&"Light1", 0.16, 0.10, 0.32, 34, 10, 2.2, 12)],
		"heavy": move(&"Heavy", 0.42, 0.16, 0.50, 72, 34, 1.6, 24, 0.6),
		"transform_attack": move(&"Light1", 0.20, 0.12, 0.40, 40, 18, 2.0, 14),
	},
	&"cleaver_ext": {
		"name": "Saw Cleaver (extended)", "two_handed": true, "mesh": "cleaver_ext",
		"hitbox": [0.95, 1.2, 0.2], "rally": 1.3,
		"light": [move(&"TwoH_Sweep", 0.26, 0.14, 0.45, 46, 18, 2.4, 18), move(&"TwoH_Slash", 0.24, 0.14, 0.45, 50, 18, 2.4, 18)],
		"heavy": move(&"TwoH_Heavy", 0.52, 0.17, 0.65, 98, 48, 1.6, 30, 0.6),
		"transform_attack": move(&"TwoH_Sweep", 0.22, 0.14, 0.45, 55, 24, 2.6, 18),
	},
	&"sword": {
		"name": "Holy Moonsword", "two_handed": false, "mesh": "sword",
		"hitbox": [0.55, 0.95, 0.14], "rally": 1.0,
		"light": [move(&"Thrust", 0.20, 0.12, 0.36, 38, 12, 2.8, 14), move(&"Light2", 0.16, 0.12, 0.40, 42, 14, 2.4, 14)],
		"heavy": move(&"Heavy", 0.45, 0.16, 0.55, 80, 36, 1.6, 26, 0.6),
		"transform_attack": move(&"Thrust", 0.18, 0.12, 0.40, 48, 16, 3.2, 16),
	},
	&"greatsword": {
		"name": "Holy Moonsword (sheathed)", "two_handed": true, "mesh": "greatsword",
		"hitbox": [0.95, 1.7, 0.26], "rally": 0.9,
		"light": [move(&"TwoH_Slash", 0.32, 0.16, 0.55, 62, 24, 2.2, 22), move(&"TwoH_Sweep", 0.30, 0.16, 0.55, 66, 26, 2.2, 22)],
		"heavy": move(&"TwoH_Heavy", 0.60, 0.18, 0.70, 125, 60, 1.4, 34, 0.6),
		"transform_attack": move(&"TwoH_Heavy", 0.40, 0.18, 0.60, 95, 50, 1.8, 26),
	},
	&"cane": {
		"name": "Threaded Cane", "two_handed": false, "mesh": "cane",
		"hitbox": [0.45, 0.95, 0.1], "rally": 1.0,
		"light": [move(&"Thrust", 0.14, 0.10, 0.30, 28, 6, 2.6, 10), move(&"Light2", 0.13, 0.10, 0.30, 30, 6, 2.2, 10)],
		"heavy": move(&"Light1", 0.38, 0.14, 0.45, 60, 20, 1.8, 20, 0.6),
		"transform_attack": move(&"Thrust", 0.16, 0.10, 0.34, 36, 10, 3.0, 12),
	},
	&"whip": {
		"name": "Threaded Cane (whip)", "two_handed": false, "mesh": "whip",
		"hitbox": [1.55, 2.8, 0.28], "rally": 1.1,
		"light": [move(&"Lash", 0.24, 0.20, 0.42, 34, 6, 1.6, 16), move(&"Lash", 0.22, 0.20, 0.42, 34, 6, 1.6, 16)],
		"heavy": move(&"Spin", 0.30, 0.47, 0.40, 50, 16, 0.4, 26, 0.6),
		"transform_attack": move(&"Lash", 0.20, 0.20, 0.42, 42, 10, 1.2, 16),
	},
	&"axe": {
		"name": "Hunter Axe", "two_handed": false, "mesh": "axe",
		"hitbox": [0.32, 0.56, 0.3], "rally": 1.0,
		"light": [move(&"Light2", 0.18, 0.12, 0.38, 42, 14, 2.2, 14), move(&"Light1", 0.20, 0.12, 0.38, 46, 16, 2.2, 14)],
		"heavy": move(&"Heavy", 0.48, 0.16, 0.55, 86, 40, 1.6, 26, 0.6),
		"transform_attack": move(&"Light1", 0.20, 0.12, 0.40, 50, 20, 2.0, 16),
	},
	&"poleaxe": {
		"name": "Hunter Axe (poleaxe)", "two_handed": true, "mesh": "poleaxe",
		"hitbox": [1.05, 1.0, 0.34], "rally": 1.0,
		"light": [move(&"TwoH_Sweep", 0.30, 0.15, 0.50, 56, 20, 2.0, 20), move(&"TwoH_Slash", 0.30, 0.15, 0.50, 58, 22, 2.0, 20)],
		"heavy": move(&"Spin", 0.32, 0.47, 0.45, 100, 50, 0.4, 32, 0.6),
		"transform_attack": move(&"TwoH_Sweep", 0.26, 0.15, 0.50, 62, 26, 2.2, 20),
	},
}
