class_name WeaponData
extends RefCounted
## The trick weapons. Each weapon has a normal form and a trick form; transforming swaps
## the model in the knight's hand and the moveset.
##
## A form: name, two_handed (picks the two-handed idle/run), offhand (optional: a second mesh for the
## left hand, on the knight's sword.L bone; the form is dual-wielded, uses the one-handed stance and
## puts the gun away), mesh (node in
## assets/weapons/weapons.glb), hitbox [centre along the weapon, length, width] in metres,
## rally (multiplier on health regained per hit), and its moveset, built the way the souls games
## build theirs:
##   light: the combo chain, three to five swings that build to a finisher (more damage, poise and
##     commitment); pressing on past the finisher starts the chain again
##   heavy: two chargeable heavies; a second heavy press during the first follows up with the other
##   transform_attack: the swing used when you transform *into* this form mid-combo
##   roll_attack: attacking out of a roll or a quickstep
##   backstep_attack: attacking out of a backstep (usually a lunging thrust)
##   sprint_attack: attacking (light or heavy) while sprinting (a leap)
## After a heavy, a transform attack or any of the dodge and sprint attacks, a light press carries
## on into the chain's second swing, so moves flow into each other.
##
## A move: anim, windup / active / recovery (seconds), damage, poise (poise damage),
## lunge (forward speed, peaking as the windup ends), cost (stamina). Optional: charge (seconds of
## extra hold on a heavy, for up to +50%); armor (1: hits that would only flinch you don't
## interrupt it during its windup and live frames; knockdowns still do); plant (how much of the
## lunge is felt at the start: low plants the feet, high carries a dodge's or sprint's momentum).

## Display order on the loadout screen.
const ORDER: Array[StringName] = [&"saw_cleaver", &"holy_sword", &"threaded_cane", &"hunter_axe",
	&"bellbreaker", &"reapers_crook", &"twin_fangs"]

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
	&"bellbreaker": {
		"name": "Bellbreaker",
		"blurb": "A broad longsword; slot its blade into the bronze bell for a two-handed hammer that breaks poise like nothing else.",
		"forms": [&"bell_sword", &"bell_hammer"],
	},
	&"reapers_crook": {
		"name": "Reaper's Crook",
		"blurb": "A hooked sickle that drinks deep (great rally); it unfolds into a long scythe with sweeping reach.",
		"forms": [&"sickle", &"scythe"],
	},
	&"twin_fangs": {
		"name": "Twin Fangs",
		"blurb": "A quick curved dagger; split it in two for whirling dual-blade flurries (the gun goes away).",
		"forms": [&"fang", &"fangs"],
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
	&"Light3": [0.267, 0.4, 0.933],
	&"Heavy2": [0.4, 0.533, 1.133],
	&"RollSlash": [0.167, 0.3, 0.8],
	&"Leap": [0.333, 0.467, 1.067],
	&"TwoH_Overhead": [0.3, 0.433, 1.0],
	&"TwoH_Heavy2": [0.467, 0.633, 1.267],
	&"TwoH_Rising": [0.2, 0.333, 0.9],
	&"TwoH_Leap": [0.367, 0.5, 1.2],
	&"TwoH_Thrust": [0.233, 0.367, 0.833],
	&"Twin_Cross": [0.2, 0.333, 0.8],
	&"Twin_Rend": [0.3, 0.433, 1.0],
	&"Transform": [0.267, 0.3, 0.5],
	&"Shoot": [0.167, 0.2, 0.6],
	&"Frenzy": [0.4, 0.5, 1.2],  # the Fallen Hunter's phase-two roar
}


static func move(anim: StringName, windup: float, active: float, recovery: float, damage: float,
		poise: float, lunge: float, cost: float, charge := 0.0) -> Dictionary:
	return {"anim": anim, "windup": windup, "active": active, "recovery": recovery, "damage": damage,
		"poise": poise, "lunge": lunge, "cost": cost, "charge": charge}


## A copy of a move with extra fields (armor, plant).
static func with_extra(m: Dictionary, extra: Dictionary) -> Dictionary:
	var out := m.duplicate()
	out.merge(extra, true)
	return out


## Hyper armour: shrugs off flinching hits while it winds up and swings.
static func armored(m: Dictionary) -> Dictionary:
	return with_extra(m, {"armor": 1})


## Out of a roll, backstep or sprint: carries the momentum instead of planting.
static func carried(m: Dictionary) -> Dictionary:
	return with_extra(m, {"plant": 0.8})


static var FORMS := {
	# quick, short and cheap; the best rally. A four-swing chain ending in an overhead chop
	&"cleaver": {
		"name": "Saw Cleaver", "two_handed": false, "mesh": "cleaver",
		"hitbox": [0.4, 0.62, 0.18], "rally": 1.3,
		"light": [
			move(&"Light2", 0.20, 0.10, 0.38, 32, 10, 2.2, 12),
			move(&"Light1", 0.20, 0.10, 0.38, 34, 10, 2.0, 12),
			move(&"Light2", 0.18, 0.10, 0.38, 34, 10, 2.0, 12),
			move(&"Light3", 0.28, 0.12, 0.50, 46, 22, 2.6, 16),
		],
		"heavy": [
			armored(move(&"Heavy", 0.42, 0.16, 0.50, 72, 34, 1.6, 24, 0.6)),
			armored(move(&"Heavy2", 0.36, 0.14, 0.50, 66, 30, 2.0, 22, 0.5)),
		],
		"transform_attack": move(&"Light1", 0.24, 0.12, 0.44, 40, 18, 2.0, 14),
		"roll_attack": carried(move(&"RollSlash", 0.16, 0.10, 0.42, 36, 12, 3.0, 14)),
		"backstep_attack": carried(move(&"Thrust", 0.20, 0.10, 0.44, 38, 12, 5.0, 14)),
		"sprint_attack": carried(armored(move(&"Leap", 0.32, 0.12, 0.55, 55, 26, 5.5, 20))),
	},
	# the saw unfolded: wide two-handed sweeps, a three-swing chain ending overhead
	&"cleaver_ext": {
		"name": "Saw Cleaver (extended)", "two_handed": true, "mesh": "cleaver_ext",
		"hitbox": [0.95, 1.2, 0.2], "rally": 1.3,
		"light": [
			move(&"TwoH_Sweep", 0.32, 0.14, 0.52, 46, 18, 2.4, 18),
			move(&"TwoH_Slash", 0.30, 0.14, 0.52, 50, 18, 2.2, 18),
			armored(move(&"TwoH_Overhead", 0.36, 0.14, 0.60, 64, 30, 2.6, 22)),
		],
		"heavy": [
			armored(move(&"TwoH_Heavy", 0.52, 0.17, 0.65, 98, 48, 1.6, 30, 0.6)),
			armored(move(&"TwoH_Heavy2", 0.46, 0.17, 0.60, 90, 44, 2.0, 28, 0.5)),
		],
		"transform_attack": move(&"TwoH_Sweep", 0.26, 0.14, 0.50, 55, 24, 2.6, 18),
		"roll_attack": carried(move(&"TwoH_Rising", 0.22, 0.13, 0.50, 48, 18, 3.0, 18)),
		"backstep_attack": carried(move(&"TwoH_Thrust", 0.24, 0.13, 0.50, 50, 18, 5.0, 18)),
		"sprint_attack": carried(armored(move(&"TwoH_Leap", 0.38, 0.15, 0.62, 72, 36, 5.5, 24))),
	},
	# a thrusting longsword: reach and long lunges, four swings ending in an overhead
	&"sword": {
		"name": "Holy Moonsword", "two_handed": false, "mesh": "sword",
		"hitbox": [0.55, 0.95, 0.14], "rally": 1.0,
		"light": [
			move(&"Thrust", 0.25, 0.12, 0.44, 38, 12, 2.8, 14),
			move(&"Light2", 0.22, 0.12, 0.46, 42, 14, 2.4, 14),
			move(&"Thrust", 0.22, 0.12, 0.44, 40, 12, 2.8, 14),
			move(&"Light3", 0.30, 0.12, 0.52, 52, 24, 2.6, 18),
		],
		"heavy": [
			armored(move(&"Heavy", 0.45, 0.16, 0.55, 80, 36, 1.6, 26, 0.6)),
			armored(move(&"Heavy2", 0.40, 0.15, 0.52, 74, 32, 2.0, 24, 0.5)),
		],
		"transform_attack": move(&"Thrust", 0.22, 0.12, 0.44, 48, 16, 3.2, 16),
		"roll_attack": carried(move(&"RollSlash", 0.18, 0.11, 0.44, 40, 14, 3.0, 14)),
		"backstep_attack": carried(move(&"Thrust", 0.20, 0.12, 0.46, 46, 16, 6.0, 16)),
		"sprint_attack": carried(armored(move(&"Leap", 0.34, 0.12, 0.56, 60, 28, 5.5, 22))),
	},
	# the greatsword: slow, everything armoured, the poise breaker
	&"greatsword": {
		"name": "Holy Moonsword (sheathed)", "two_handed": true, "mesh": "greatsword",
		"hitbox": [0.95, 1.7, 0.26], "rally": 0.9,
		"light": [
			armored(move(&"TwoH_Slash", 0.38, 0.16, 0.62, 62, 24, 2.2, 22)),
			armored(move(&"TwoH_Sweep", 0.36, 0.16, 0.62, 66, 26, 2.2, 22)),
			armored(move(&"TwoH_Overhead", 0.44, 0.16, 0.70, 84, 40, 2.4, 26)),
		],
		"heavy": [
			armored(move(&"TwoH_Heavy", 0.60, 0.18, 0.70, 125, 60, 1.4, 34, 0.6)),
			armored(move(&"TwoH_Heavy2", 0.54, 0.18, 0.68, 115, 55, 1.8, 32, 0.5)),
		],
		"transform_attack": armored(move(&"TwoH_Heavy", 0.44, 0.18, 0.64, 95, 50, 1.8, 26)),
		"roll_attack": carried(armored(move(&"TwoH_Rising", 0.28, 0.15, 0.56, 62, 26, 3.0, 22))),
		"backstep_attack": carried(move(&"TwoH_Thrust", 0.28, 0.14, 0.56, 64, 26, 5.0, 22)),
		"sprint_attack": carried(armored(move(&"TwoH_Leap", 0.42, 0.16, 0.68, 92, 46, 5.5, 28))),
	},
	# quick and light, low poise damage: a five-swing chain of thrusts and flicks
	&"cane": {
		"name": "Threaded Cane", "two_handed": false, "mesh": "cane",
		"hitbox": [0.45, 0.95, 0.1], "rally": 1.0,
		"light": [
			move(&"Thrust", 0.18, 0.10, 0.36, 28, 6, 2.6, 10),
			move(&"Light2", 0.17, 0.10, 0.36, 30, 6, 2.2, 10),
			move(&"Light1", 0.17, 0.10, 0.36, 30, 6, 2.0, 10),
			move(&"Thrust", 0.16, 0.10, 0.36, 30, 6, 2.6, 10),
			move(&"Light3", 0.24, 0.11, 0.46, 38, 12, 2.4, 14),
		],
		"heavy": [
			move(&"Heavy", 0.38, 0.14, 0.45, 60, 20, 1.8, 20, 0.6),
			move(&"Heavy2", 0.34, 0.13, 0.45, 56, 18, 2.0, 18, 0.5),
		],
		"transform_attack": move(&"Thrust", 0.20, 0.10, 0.38, 36, 10, 3.0, 12),
		"roll_attack": carried(move(&"RollSlash", 0.15, 0.10, 0.40, 32, 8, 3.0, 12)),
		"backstep_attack": carried(move(&"Thrust", 0.18, 0.10, 0.40, 34, 8, 5.5, 12)),
		"sprint_attack": carried(move(&"Leap", 0.30, 0.11, 0.50, 46, 16, 5.5, 18)),
	},
	# the whip: enormous reach, two lashes and a spin
	&"whip": {
		"name": "Threaded Cane (whip)", "two_handed": false, "mesh": "whip",
		"hitbox": [1.55, 2.8, 0.28], "rally": 1.1,
		"light": [
			move(&"Lash", 0.28, 0.20, 0.48, 34, 6, 1.6, 16),
			move(&"Lash", 0.26, 0.20, 0.48, 34, 6, 1.6, 16),
			move(&"Spin", 0.26, 0.47, 0.40, 42, 12, 0.4, 20),
		],
		"heavy": [
			move(&"Spin", 0.30, 0.47, 0.40, 50, 16, 0.4, 26, 0.6),
			move(&"Spin", 0.26, 0.47, 0.40, 46, 14, 0.4, 24, 0.5),
		],
		"transform_attack": move(&"Lash", 0.24, 0.20, 0.46, 42, 10, 1.2, 16),
		"roll_attack": carried(move(&"Lash", 0.22, 0.20, 0.46, 36, 8, 2.0, 16)),
		"backstep_attack": carried(move(&"Lash", 0.22, 0.20, 0.46, 36, 8, 2.4, 16)),
		"sprint_attack": carried(move(&"Lash", 0.30, 0.20, 0.52, 46, 14, 4.0, 18)),
	},
	# the hand axe: hard, deliberate chops, three swings ending overhead
	&"axe": {
		"name": "Hunter Axe", "two_handed": false, "mesh": "axe",
		"hitbox": [0.32, 0.56, 0.3], "rally": 1.0,
		"light": [
			move(&"Light2", 0.24, 0.12, 0.44, 42, 14, 2.2, 14),
			move(&"Light1", 0.26, 0.12, 0.44, 46, 16, 2.2, 14),
			move(&"Light3", 0.32, 0.12, 0.56, 58, 26, 2.6, 18),
		],
		"heavy": [
			armored(move(&"Heavy", 0.48, 0.16, 0.55, 86, 40, 1.6, 26, 0.6)),
			armored(move(&"Heavy2", 0.42, 0.15, 0.55, 80, 36, 2.0, 24, 0.5)),
		],
		"transform_attack": move(&"Light1", 0.24, 0.12, 0.44, 50, 20, 2.0, 16),
		"roll_attack": carried(move(&"RollSlash", 0.18, 0.11, 0.46, 44, 16, 3.0, 16)),
		"backstep_attack": carried(move(&"Light2", 0.22, 0.12, 0.46, 44, 16, 4.5, 16)),
		"sprint_attack": carried(armored(move(&"Leap", 0.34, 0.12, 0.58, 64, 30, 5.5, 22))),
	},
	# the poleaxe: sweeping two-handed arcs, and heavies that spin and spin again
	&"poleaxe": {
		"name": "Hunter Axe (poleaxe)", "two_handed": true, "mesh": "poleaxe",
		"hitbox": [1.05, 1.0, 0.34], "rally": 1.0,
		"light": [
			move(&"TwoH_Sweep", 0.36, 0.15, 0.56, 56, 20, 2.0, 20),
			move(&"TwoH_Slash", 0.36, 0.15, 0.56, 58, 22, 2.0, 20),
			armored(move(&"TwoH_Overhead", 0.40, 0.15, 0.64, 72, 34, 2.4, 24)),
		],
		"heavy": [
			armored(move(&"Spin", 0.32, 0.47, 0.45, 100, 50, 0.4, 32, 0.6)),
			armored(move(&"Spin", 0.28, 0.47, 0.45, 90, 44, 0.4, 30, 0.5)),
		],
		"transform_attack": move(&"TwoH_Sweep", 0.30, 0.15, 0.54, 62, 26, 2.2, 20),
		"roll_attack": carried(move(&"TwoH_Rising", 0.24, 0.14, 0.52, 54, 20, 3.0, 20)),
		"backstep_attack": carried(move(&"TwoH_Thrust", 0.26, 0.14, 0.52, 56, 20, 5.0, 20)),
		"sprint_attack": carried(armored(move(&"TwoH_Leap", 0.40, 0.15, 0.64, 80, 40, 5.5, 26))),
	},
	# Bellbreaker: a broad slashing longsword, steady poise; four swings ending overhead
	&"bell_sword": {
		"name": "Bellbreaker", "two_handed": false, "mesh": "bell_sword",
		"hitbox": [0.56, 0.95, 0.16], "rally": 1.0,
		"light": [
			move(&"Light2", 0.22, 0.12, 0.44, 40, 14, 2.4, 14),
			move(&"Light1", 0.22, 0.12, 0.44, 42, 14, 2.2, 14),
			move(&"Light2", 0.20, 0.12, 0.44, 42, 14, 2.2, 14),
			move(&"Light3", 0.30, 0.12, 0.54, 56, 26, 2.6, 18),
		],
		"heavy": [
			armored(move(&"Heavy", 0.46, 0.16, 0.55, 84, 40, 1.6, 26, 0.6)),
			armored(move(&"Heavy2", 0.40, 0.15, 0.52, 78, 36, 2.0, 24, 0.5)),
		],
		"transform_attack": move(&"Light3", 0.26, 0.12, 0.48, 52, 24, 2.2, 16),
		"roll_attack": carried(move(&"RollSlash", 0.18, 0.11, 0.44, 42, 14, 3.0, 14)),
		"backstep_attack": carried(move(&"Thrust", 0.20, 0.12, 0.46, 44, 16, 5.5, 16)),
		"sprint_attack": carried(armored(move(&"Leap", 0.34, 0.12, 0.56, 60, 28, 5.5, 22))),
	},
	# the blade in the bell: a slow two-handed hammer, armoured throughout, the heaviest poise damage
	&"bell_hammer": {
		"name": "Bellbreaker (hammer)", "two_handed": true, "mesh": "bell_hammer",
		"hitbox": [1.08, 0.95, 0.44], "rally": 0.9,
		"light": [
			armored(move(&"TwoH_Overhead", 0.46, 0.17, 0.72, 78, 44, 2.0, 26)),
			armored(move(&"TwoH_Sweep", 0.42, 0.17, 0.68, 74, 40, 2.0, 26)),
			armored(move(&"TwoH_Overhead", 0.50, 0.18, 0.78, 96, 56, 2.2, 30)),
		],
		"heavy": [
			armored(move(&"TwoH_Heavy", 0.66, 0.20, 0.75, 140, 75, 1.2, 36, 0.7)),
			armored(move(&"TwoH_Heavy2", 0.58, 0.20, 0.72, 128, 68, 1.6, 34, 0.6)),
		],
		"transform_attack": armored(move(&"TwoH_Heavy", 0.48, 0.20, 0.68, 110, 60, 1.6, 28)),
		"roll_attack": carried(armored(move(&"TwoH_Rising", 0.32, 0.16, 0.60, 70, 34, 3.0, 26))),
		"backstep_attack": carried(move(&"TwoH_Thrust", 0.30, 0.15, 0.60, 66, 30, 5.0, 24)),
		"sprint_attack": carried(armored(move(&"TwoH_Leap", 0.46, 0.18, 0.72, 104, 58, 5.5, 30))),
	},
	# Reaper's Crook, folded: quick hooking cuts and the best rally; five swings
	&"sickle": {
		"name": "Reaper's Crook", "two_handed": false, "mesh": "sickle",
		"hitbox": [0.42, 0.52, 0.32], "rally": 1.4,
		"light": [
			move(&"Light2", 0.17, 0.10, 0.36, 28, 8, 2.4, 11),
			move(&"Light1", 0.17, 0.10, 0.36, 30, 8, 2.2, 11),
			move(&"Light2", 0.16, 0.10, 0.36, 30, 8, 2.2, 11),
			move(&"Light1", 0.16, 0.10, 0.36, 30, 8, 2.2, 11),
			move(&"Light3", 0.24, 0.11, 0.46, 40, 16, 2.4, 14),
		],
		"heavy": [
			move(&"Heavy", 0.38, 0.14, 0.46, 62, 24, 1.8, 20, 0.6),
			move(&"Heavy2", 0.34, 0.13, 0.46, 58, 22, 2.0, 18, 0.5),
		],
		"transform_attack": move(&"Light1", 0.20, 0.10, 0.40, 38, 14, 2.2, 13),
		"roll_attack": carried(move(&"RollSlash", 0.15, 0.10, 0.40, 32, 10, 3.0, 12)),
		"backstep_attack": carried(move(&"Light2", 0.18, 0.10, 0.40, 32, 10, 4.5, 12)),
		"sprint_attack": carried(move(&"Leap", 0.30, 0.11, 0.50, 46, 18, 5.5, 18)),
	},
	# unfolded into a scythe: long reach, wide sweeps, a spinning finisher
	&"scythe": {
		"name": "Reaper's Crook (scythe)", "two_handed": true, "mesh": "scythe",
		"hitbox": [1.2, 1.5, 0.5], "rally": 1.2,
		"light": [
			move(&"TwoH_Sweep", 0.36, 0.16, 0.58, 52, 18, 1.8, 20),
			move(&"TwoH_Sweep", 0.34, 0.16, 0.58, 54, 18, 1.8, 20),
			move(&"TwoH_Slash", 0.34, 0.16, 0.58, 56, 20, 2.0, 20),
			armored(move(&"Spin", 0.30, 0.47, 0.45, 64, 26, 0.4, 24)),
		],
		"heavy": [
			armored(move(&"TwoH_Heavy2", 0.54, 0.18, 0.66, 96, 40, 1.6, 30, 0.6)),
			armored(move(&"Spin", 0.30, 0.47, 0.45, 88, 36, 0.4, 28, 0.5)),
		],
		"transform_attack": move(&"TwoH_Sweep", 0.30, 0.16, 0.54, 60, 24, 2.2, 20),
		"roll_attack": carried(move(&"TwoH_Rising", 0.24, 0.14, 0.52, 52, 20, 3.0, 20)),
		"backstep_attack": carried(move(&"TwoH_Thrust", 0.26, 0.14, 0.52, 54, 20, 5.0, 20)),
		"sprint_attack": carried(armored(move(&"TwoH_Leap", 0.40, 0.15, 0.64, 76, 36, 5.5, 26))),
	},
	# Twin Fangs: one dagger, the fastest swings and the shortest reach; five swings
	&"fang": {
		"name": "Twin Fangs", "two_handed": false, "mesh": "fang",
		"hitbox": [0.36, 0.64, 0.16], "rally": 1.2,
		"light": [
			move(&"Light2", 0.14, 0.09, 0.32, 22, 5, 3.3, 9),
			move(&"Thrust", 0.14, 0.09, 0.32, 23, 5, 2.8, 9),
			move(&"Thrust", 0.13, 0.09, 0.32, 24, 5, 2.8, 9),
			move(&"Light2", 0.13, 0.09, 0.32, 24, 5, 3.3, 9),
			move(&"Light3", 0.20, 0.10, 0.42, 32, 10, 2.6, 12),
		],
		"heavy": [
			move(&"Heavy", 0.34, 0.13, 0.42, 52, 18, 2.0, 18, 0.6),
			move(&"Heavy2", 0.30, 0.12, 0.42, 48, 16, 2.2, 16, 0.5),
		],
		"transform_attack": move(&"Twin_Cross", 0.18, 0.10, 0.38, 36, 10, 2.6, 12),
		"roll_attack": carried(move(&"RollSlash", 0.13, 0.09, 0.36, 28, 6, 3.2, 10)),
		"backstep_attack": carried(move(&"Thrust", 0.15, 0.09, 0.36, 30, 6, 6.0, 10)),
		"sprint_attack": carried(move(&"Leap", 0.28, 0.10, 0.46, 42, 14, 5.5, 16)),
	},
	# split in two: a blade in each hand (the gun goes away), cross-cuts and a rending finisher
	&"fangs": {
		"name": "Twin Fangs (split)", "two_handed": false, "mesh": "fangs", "offhand": "fangs_offhand",
		"hitbox": [0.36, 0.64, 0.2], "rally": 1.3,
		"light": [
			move(&"Twin_Cross", 0.16, 0.10, 0.34, 26, 6, 2.6, 10),
			move(&"Light2", 0.14, 0.09, 0.32, 22, 5, 3.3, 9),
			move(&"Twin_Cross", 0.15, 0.10, 0.34, 26, 6, 2.6, 10),
			move(&"Thrust", 0.14, 0.09, 0.32, 23, 5, 2.8, 9),
			move(&"Twin_Rend", 0.22, 0.11, 0.46, 40, 14, 2.8, 14),
		],
		"heavy": [
			move(&"Twin_Rend", 0.36, 0.14, 0.44, 58, 20, 2.0, 18, 0.6),
			move(&"Twin_Cross", 0.32, 0.13, 0.44, 54, 18, 2.2, 16, 0.5),
		],
		"transform_attack": move(&"Light2", 0.16, 0.09, 0.34, 30, 8, 3.3, 11),
		"roll_attack": carried(move(&"RollSlash", 0.13, 0.09, 0.36, 28, 6, 3.2, 10)),
		"backstep_attack": carried(move(&"Thrust", 0.15, 0.09, 0.36, 30, 6, 6.0, 10)),
		"sprint_attack": carried(move(&"Twin_Rend", 0.28, 0.11, 0.48, 46, 16, 5.5, 16)),
	},
}


## Weapon skills, one per form (C / Y). A skill is a move (see move()) paid for with blood
## (the bar that fills as you land hits) instead of mostly stamina, plus:
##   name, blood: its cost
##   hits: the live frames hit this many times (rearming the hitbox between)
##   repeat: replay the strike for each hit (flurries), rather than one long swing
##   projectile: {damage, poise, speed, range}: fires a crescent wave when the windup ends
##   buff: {damage, poise, rally, time}: multiplies your attacks for `time` seconds
##   reach: stretches the weapon's hitbox while it swings
##   no_hit: the move itself can't hit (a buff)
static func skill(skill_name: String, blood: float, m: Dictionary, extra := {}) -> Dictionary:
	var out := m.duplicate()
	out.merge(extra)
	out["name"] = skill_name
	out["blood"] = blood
	out["skill"] = true
	return out


static var SKILLS := {
	&"cleaver": skill("Serrated Flurry", 35, move(&"Light2", 0.14, 0.36, 0.35, 22, 6, 3.0, 10), {"hits": 3, "repeat": true}),
	&"cleaver_ext": skill("Saw Grind", 50, move(&"TwoH_Sweep", 0.26, 0.60, 0.45, 20, 8, 1.0, 16), {"hits": 5}),
	&"sword": skill("Moonlight Thrust", 40, move(&"Thrust", 0.30, 0.16, 0.50, 95, 40, 7.0, 18)),
	&"greatsword": skill("Moonlight Wave", 60, move(&"TwoH_Heavy", 0.55, 0.18, 0.70, 70, 40, 1.4, 22),
		{"projectile": {"damage": 90.0, "poise": 30.0, "speed": 16.0, "range": 16.0}}),
	&"cane": skill("Needle Flurry", 35, move(&"Thrust", 0.12, 0.40, 0.32, 18, 4, 2.6, 10), {"hits": 4, "repeat": true}),
	&"whip": skill("Whip Crack", 45, move(&"Lash", 0.30, 0.20, 0.50, 70, 45, 1.0, 18), {"reach": 1.35}),
	&"axe": skill("Hunter's Rally", 50, move(&"Transform", 0.30, 0.05, 0.40, 0, 0, 0.0, 0),
		{"no_hit": true, "buff": {"damage": 1.3, "poise": 1.3, "rally": 1.5, "time": 15.0}}),
	&"poleaxe": skill("Whirlwind", 55, move(&"Spin", 0.25, 0.60, 0.50, 45, 18, 0.6, 24), {"hits": 3}),
	&"bell_sword": skill("Tolling Edge", 45, move(&"Transform", 0.30, 0.05, 0.40, 0, 0, 0.0, 0),
		{"no_hit": true, "buff": {"damage": 1.2, "poise": 1.6, "rally": 1.0, "time": 12.0}}),
	&"bell_hammer": skill("Great Toll", 60, armored(move(&"TwoH_Heavy", 0.58, 0.20, 0.72, 90, 60, 1.2, 24)),
		{"projectile": {"damage": 80.0, "poise": 60.0, "speed": 12.0, "range": 9.0}}),
	&"sickle": skill("Bloodletting", 35, move(&"Light2", 0.14, 0.36, 0.36, 22, 6, 3.0, 10), {"hits": 3, "repeat": true}),
	&"scythe": skill("Harvest", 55, move(&"Spin", 0.26, 0.64, 0.50, 40, 16, 0.6, 24), {"hits": 4}),
	&"fang": skill("Viper Flurry", 35, move(&"Thrust", 0.12, 0.45, 0.30, 16, 3, 2.6, 10), {"hits": 5, "repeat": true}),
	&"fangs": skill("Twin Tempest", 40, move(&"Twin_Cross", 0.14, 0.44, 0.36, 20, 5, 2.6, 10), {"hits": 4, "repeat": true}),
}
