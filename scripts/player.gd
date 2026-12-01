class_name Player
extends CharacterBody3D
## The player knight.
##
## Souls-style controls: tap roll to dodge, hold it to sprint. Dodging is Bloodborne's:
## a roll when not locked on (no stick input: backstep), and while locked on a quickstep,
## a fast low dash sideways or back (straight forward still rolls).
## stamina gates rolling, sprinting and attacking; trick weapons (scripts/weapon_data.gd)
## with a light combo, a chargeable heavy and a transform that swaps form, mid-combo as a
## transform attack; rally (win back health you just lost by hitting back); a healing
## flask; lock-on; and a critical hit on an enemy whose poise is broken.
## Early presses are buffered.
##
## The state machine owns all timings. Animations (assets/knight/knight.glb) are played in
## step with it: each move maps its phases onto its animation's keyframes, so changing a
## timing stretches the animation to match.

signal health_changed(value: float, max_value: float)
signal rally_changed(value: float)
signal stamina_changed(value: float, max_value: float)
signal flasks_changed(count: int)
signal weapon_changed(weapon: StringName, form: StringName)
signal lock_changed(target: Node3D)
signal died
signal blood_changed(value: float, max_value: float)
signal bullets_changed(count: int)
signal buff_changed(skill_name: String, time_left: float)
## A press that can't be honoured for want of something: &"blood" (skill), &"bullets",
## &"gun_holstered" (two-handed form), &"flasks". The HUD flashes the matching readout.
signal refused(reason: StringName)
## Online: a move just started (an attack, a dodge, a drink...), with what a replica needs to
## start the same move. KnightNet sends these from the knight's owner; apply_action() replays
## them. Emitted on replicas too, where nobody sends them on.
signal action_started(kind: StringName, data: Dictionary)
## Marked for execution (the Hollow Executioner, in co-op): it hunts this knight, who takes more
## damage from it, until a poise break ends the mark.
signal marked_changed(on: bool)

enum State { MOVE, ROLL, BACKSTEP, QUICKSTEP, ATTACK, SHOOT, TRANSFORM, DRINK, CRITICAL, STAGGER, DEAD }

const DEG := PI / 180.0
const BLEND := 0.08
## Crossfade between idle, run and the eight strafe directions.
const LOCOMOTION_BLEND := 0.18
## Each attack clip has a twin under this suffix: a swing that repeats the clip already playing
## (a lash after a lash) plays the twin, so the two crossfade instead of snapping back to frame 0.
const TWIN := "_b"

@export var camera_rig: CameraRig
## Off while the loadout screen is up.
@export var input_enabled := true
## The hurtbox layers this knight's weapon, gun and waves hit: 16 (enemy hurtboxes) for the
## player, 8 (the player's hurtbox) for the Fallen Hunter, who is this same knight.
@export_flags_3d_physics var target_mask := 16
## Multiplies every hit this knight deals (the Hunter hits softer than its weapon would).
@export var damage_scale := 1.0

@export_group("Movement")
@export var run_speed := 4.8
@export var sprint_speed := 7.2
## Walking speed while locked on (strafing).
@export var locked_speed := 3.8
@export var acceleration := 30.0
@export var turn_speed := 14.0
@export var gravity := 24.0

@export_group("Roll")
## Off: roll when the button is released after a tap, hold it to sprint (Dark Souls / Elden Ring).
## On: roll the moment it's pressed; holding afterwards still sprints.
@export var roll_on_press := false
## A press shorter than this is a roll; longer is a sprint.
@export var tap_window := 0.25
@export var roll_distance := 4.0
## Time spent travelling; the rest of roll_time is recovery.
@export var roll_move_time := 0.42
@export var roll_time := 0.56
## Invincibility window, in seconds from the start of the roll.
@export var iframes_from := 0.03
@export var iframes_to := 0.33
## From here a buffered roll or attack cancels the roll's recovery.
@export var roll_cancel_from := 0.44
@export var roll_cost := 16.0

@export_group("Quickstep")
## Locked on, a dodge is a quickstep unless you're heading straight at the target.
@export var quickstep_when_locked := true
## Within this angle of the target, a locked-on dodge is still a roll.
@export var quickstep_forward_cone_deg := 30.0
@export var quickstep_distance := 2.7
@export var quickstep_move_time := 0.2
@export var quickstep_time := 0.36
@export var quickstep_iframes_from := 0.02
@export var quickstep_iframes_to := 0.2
@export var quickstep_cancel_from := 0.26
@export var quickstep_cost := 13.0

@export_group("Backstep")
@export var backstep_distance := 1.8
@export var backstep_move_time := 0.25
@export var backstep_time := 0.35
@export var backstep_iframes_to := 0.2
@export var backstep_cancel_from := 0.3
@export var backstep_cost := 10.0

@export_group("Stamina")
@export var max_stamina := 100.0
@export var stamina_regen := 50.0
@export var regen_delay := 0.6
@export var sprint_cost := 14.0

@export_group("Health")
@export var max_health := 100.0
@export var stagger_time := 0.45
@export var knockdown_time := 1.15

@export_group("Rally")
## Seconds the lost health stays fully recoverable before it starts draining away.
@export var rally_hold := 1.0
## How fast recoverable health drains away, per second.
@export var rally_drain := 12.0
## Health won back per point of damage dealt (times the weapon form's rally).
@export var rally_ratio := 0.4

@export_group("Flask")
@export var max_flasks := 4
@export var flask_heal := 45.0
@export var drink_time := 1.1
## When the heal lands, from the start of the drink.
@export var drink_heal_at := 0.53
@export var drink_move_speed := 1.0

@export_group("Gun")
## The left-hand pistol (E / LT). Shooting an enemy as it winds up certain attacks
## parries it. Can't be used while the weapon is in a two-handed form.
@export var max_bullets := 20
@export var gun_damage := 12.0
@export var gun_poise := 3.0
@export var gun_range := 22.0
@export var shoot_fire_at := 0.15
@export var shoot_time := 0.55
@export var shoot_cancel_from := 0.35
## A shot from closer than this during your attack's windup staggers you for this long.
@export var shot_parry_range := 9.0
@export var shot_stagger_time := 0.9

@export_group("Skills")
## Blood fills as you land hits and pays for weapon skills (C / Y).
@export var max_blood := 100.0
@export var blood_per_damage := 0.25
@export var blood_per_critical := 30.0

@export_group("Soft-lock")
## Not locked on, attacks and shots turn toward an enemy within this range and this angle
## of where you're pushing (or facing).
@export var soft_lock_range := 6.0
@export var soft_lock_cone_deg := 60.0
@export var soft_lock_gun_range := 22.0
@export var soft_lock_gun_cone_deg := 35.0

@export_group("Weapons")
## Plain transform (not mid-combo): its length and when the weapon changes.
@export var transform_time := 0.5
@export var transform_swap_at := 0.27
@export var transform_move_speed := 2.0
## How long an early press is remembered. During a swing, a press for the next attack is held
## until the swing lets it out (see combo_from), however early it came.
@export var input_buffer := 0.3

@export_group("Melee feel")
## The next swing of a combo (or a heavy, skill or transform attack) starts this far into the
## recovery (0 = as the blade passes, 1 = at the very end). Rolls cancel sooner (roll_cancel_after).
@export var combo_from := 0.4
## A roll can cancel a swing this long after its live frames end.
@export var roll_cancel_after := 0.08
## How long a swing that bounces off a shield staggers you.
@export var deflect_time := 0.45
## Sprinting faster than this, an attack press is the form's sprint attack (a leap).
@export var sprint_attack_speed := 6.0
## While winding up, the stick can still turn the swing this fast (radians a second) when not
## locked on, so each swing of a chain can be aimed.
@export var windup_turn_rate := 5.0
## The lunge: how much of it is felt while the knight plants its feet at the start of the windup
## (the step itself peaks as the blade comes round).
@export var lunge_plant := 0.15
## Hit-stop when your weapon lands (offline only): a light hit, a heavy one (80+ damage, a
## two-handed swing or a heavy attack), and each hit of a multi-hit skill.
@export var hit_stop_light := 0.06
@export var hit_stop_heavy := 0.1
@export var hit_stop_multi := 0.035
## Camera shake when your weapon lands.
@export var hit_shake_light := 0.08
@export var hit_shake_heavy := 0.2
@export var lock_range := 24.0
@export var critical_damage := 280.0
@export var critical_time := 1.3
@export var critical_hit_at := 0.43
## How close to an enemy's critical point you must be to trigger a critical hit.
@export var critical_reach := 2.4

@export_group("Secondary motion")
## The cape's spring bones: how hard each link pulls back to the animated pose, how much
## motion it loses per step, and how strongly it hangs.
@export var cape_stiffness := 1.2
@export var cape_drag := 0.45
@export var cape_gravity := 1.6
## Seconds for the head to turn toward the lock target (and back when the lock drops).
@export var head_turn_time := 0.25

var state := State.MOVE
var state_time := 0.0
var health: float
var rally := 0.0
var stamina: float
var flasks: int
var lock_target: Node3D = null
var weapon := &""
var bullets: int
var blood := 0.0
var pistol: MeshInstance3D
var _gun_attach: BoneAttachment3D
var _bullet: Hitbox
var _shot_fired := false
var _buff := {}
var _buff_left := 0.0
var _buff_name := ""
var _hits_done := 0
var _wave_fired := false
var _buff_applied := false
var form := &""
var form_index := 0

var _buffered := &""
var _buffer_left := 0.0
var _roll_held := -1.0
var _sprinting := false
var _sprint_spent := false
var _regen_wait := 0.0
var _rally_wait := 0.0
var _move_dir := Vector3.FORWARD
var _move := {}          # the attack being swung
var _combo := 0          # the next swing of the form's light chain
var _heavy_combo := 0    # the next of its two heavies
var _last_kind := &""    # what the swing in progress is: light, heavy, transform, dodge (roll, backstep, sprint), skill
var _charge := 0.0
var _charging_done := false
var _heavy_held := false
var _swapped := false
var _knockback := Vector3.ZERO
## Online: this knight belongs to another machine. It's driven by what that machine sends:
## its stick (net_move), its held buttons, its actions (apply_action) and its position
## (apply_snapshot). It never takes hits here; its owner decides those.
var net_puppet := false
## Marked for execution by the Executioner (see set_marked()).
var marked := false
## Multiplies damage this knight takes (1.5 while marked for execution).
var damage_taken_mult := 1.0
var _mark_sigil: MeshInstance3D
var net_move := Vector3.ZERO
var net_heavy := false
var net_sprint := false
var _net_pos := Vector3.ZERO
var _net_vel := Vector3.ZERO
var _net_yaw := 0.0
var _net_age := 0.0
var _net_state := 0
var _net_off_for := 0.0
var _net_has := false
var _stagger_len := 0.0
var _stagger_anim := &"Hit"
var _last_hit_token := -1
var _healed := false
var _crit_target: Node3D
var _crit_dealt := false
var _anim_name := &""
var _meshes := {}
## Dual-wielded forms' second blades, on the off-hand grip (the sword.L bone), by mesh name.
var _offhand_meshes := {}
var _last_step_half := -1
var _swing_sounded := false
var trail: WeaponTrail
var whip_rope: WhipRope
## Where enemies look: about head height. The golem's head tracks it.
var head_point: Marker3D
var cape: SpringBoneSimulator3D
var head_look: LookAtModifier3D
var _look_target: Marker3D

@onready var model: Node3D = $Model
@onready var skeleton: Skeleton3D = $Model.find_children("*", "Skeleton3D", true, false)[0]
@onready var anim: AnimationPlayer = $Model.find_children("*", "AnimationPlayer", true, false)[0]
@onready var hurtbox: Hurtbox = $Hurtbox
var sword_hitbox: Hitbox
var _hitbox_shape: BoxShape3D


func _ready() -> void:
	health = max_health
	stamina = max_stamina
	flasks = max_flasks
	bullets = max_bullets
	ModelUtil.use_vertex_colours(model)
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	for loop_name in [&"Idle", &"Run", &"TwoH_Idle", &"TwoH_Run", &"StrafeL", &"StrafeR", &"TwoH_StrafeL", &"TwoH_StrafeR"]:
		anim.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
	_add_twin_clips()
	_build_weapon_slot()
	_build_secondary_motion()
	equip(WeaponData.ORDER[clampi(Game.weapon_index, 0, WeaponData.ORDER.size() - 1)])
	_play(&"Idle")


## A copy of every attack clip (see TWIN), so repeated swings can blend into each other.
func _add_twin_clips() -> void:
	var lib := anim.get_animation_library(&"")
	if lib == null:
		push_warning("Player: no default animation library; repeated swings won't crossfade")
		return
	for clip in WeaponData.ANIM_MARKS:
		var twin := StringName(String(clip) + TWIN)
		if anim.has_animation(clip) and not lib.has_animation(twin):
			lib.add_animation(twin, anim.get_animation(clip).duplicate())


## The weapon hangs on the knight's "sword" bone (its grip): every form's model sits
## there, and only the current one is shown. One hitbox is resized to fit each form.
func _build_weapon_slot() -> void:
	var attach := BoneAttachment3D.new()
	attach.name = "WeaponAttach"
	attach.bone_name = "sword"
	skeleton.add_child(attach)
	_gun_attach = BoneAttachment3D.new()
	_gun_attach.name = "GunAttach"
	_gun_attach.bone_name = "hand.L"
	skeleton.add_child(_gun_attach)
	var offhand := BoneAttachment3D.new()
	offhand.name = "OffhandAttach"
	offhand.bone_name = "sword.L"
	skeleton.add_child(offhand)
	var models: Node = load("res://assets/weapons/weapons.glb").instantiate()
	for mi in models.find_children("*", "MeshInstance3D", true, false):
		mi.get_parent().remove_child(mi)
		mi.owner = null
		mi.transform = Transform3D.IDENTITY
		if mi.name == "pistol":
			mi.position = Vector3(0, 0.03, 0)
			_gun_attach.add_child(mi)
			pistol = mi
			continue
		mi.visible = false
		if String(mi.name).ends_with("_offhand"):
			offhand.add_child(mi)
			_offhand_meshes[String(mi.name)] = mi
			continue
		attach.add_child(mi)
		_meshes[String(mi.name)] = mi
	models.free()
	ModelUtil.use_vertex_colours(attach)
	ModelUtil.use_vertex_colours(_gun_attach)
	ModelUtil.use_vertex_colours(offhand)

	# carries a bullet's damage into whatever it hits (it never overlaps anything itself)
	_bullet = Hitbox.new()
	_bullet.name = "Bullet"
	_bullet.collision_layer = 0
	_bullet.collision_mask = 0
	_bullet.source = self
	_bullet.stagger = 0
	add_child(_bullet)

	sword_hitbox = Hitbox.new()
	sword_hitbox.name = "WeaponHitbox"
	sword_hitbox.collision_layer = 0
	sword_hitbox.collision_mask = target_mask
	sword_hitbox.source = self
	var cs := CollisionShape3D.new()
	_hitbox_shape = BoxShape3D.new()
	cs.shape = _hitbox_shape
	sword_hitbox.add_child(cs)
	attach.add_child(sword_hitbox)
	sword_hitbox.landed.connect(_on_hit_landed)

	trail = WeaponTrail.new()
	trail.name = "WeaponTrail"
	add_child(trail)
	whip_rope = WhipRope.new()
	whip_rope.name = "WhipRope"
	whip_rope.anchor = attach
	whip_rope.visible = false
	add_child(whip_rope)


## Motion the animations don't author: the cape swings on spring bones (it collides with
## the legs, hips and back), and the head turns toward the lock target. Both are skeleton
## modifiers, applied on top of whatever animation is playing.
func _build_secondary_motion() -> void:
	head_point = Marker3D.new()
	head_point.name = "HeadPoint"
	head_point.position = Vector3(0, 1.6, 0)
	add_child(head_point)

	cape = SpringBoneSimulator3D.new()
	cape.name = "Cape"
	skeleton.add_child(cape)
	cape.setting_count = 1
	cape.set_root_bone_name(0, "cape.1")
	cape.set_end_bone_name(0, "cape.3")
	cape.set_extend_end_bone(0, true)
	cape.set_end_bone_direction(0, SkeletonModifier3D.BONE_DIRECTION_FROM_PARENT)
	cape.set_end_bone_length(0, 0.28)
	cape.set_radius(0, 0.03)
	cape.set_stiffness(0, cape_stiffness)
	cape.set_drag(0, cape_drag)
	cape.set_gravity(0, cape_gravity)
	for side in ["L", "R"]:
		var leg := SpringBoneCollisionCapsule3D.new()
		leg.bone_name = "thigh." + side
		leg.radius = 0.11
		leg.height = 0.6
		leg.position_offset = Vector3(0, 0.21, 0)  # the middle of the thigh, along the bone
		cape.add_child(leg)
	var back := SpringBoneCollisionCapsule3D.new()
	back.bone_name = "spine"
	back.radius = 0.17
	back.height = 0.7
	back.position_offset = Vector3(0, 0.2, 0)
	cape.add_child(back)
	var seat := SpringBoneCollisionSphere3D.new()
	seat.bone_name = "hips"
	seat.radius = 0.2
	cape.add_child(seat)
	cape.set_enable_all_child_collisions(0, true)

	_look_target = Marker3D.new()
	_look_target.name = "LookTarget"
	_look_target.top_level = true
	add_child(_look_target)
	head_look = LookAtModifier3D.new()
	head_look.name = "HeadLook"
	skeleton.add_child(head_look)
	head_look.bone_name = "head"
	head_look.forward_axis = SkeletonModifier3D.BONE_AXIS_PLUS_Z  # the model faces +Z inside its 180° turn
	head_look.primary_rotation_axis = Vector3.AXIS_Y
	head_look.use_secondary_rotation = true
	head_look.use_angle_limitation = true
	head_look.symmetry_limitation = true
	head_look.primary_limit_angle = deg_to_rad(70.0)
	head_look.primary_damp_threshold = 0.6
	head_look.secondary_limit_angle = deg_to_rad(30.0)
	head_look.secondary_damp_threshold = 0.6
	head_look.duration = head_turn_time
	head_look.target_node = head_look.get_path_to(_look_target)
	head_look.influence = 0.0


## The head turns toward the lock target while you're upright and in control of it.
func _update_head_look(delta: float) -> void:
	var want := 0.0
	if lock_target and state in [State.MOVE, State.ATTACK, State.SHOOT, State.DRINK, State.TRANSFORM]:
		want = 1.0
		_look_target.global_position = lock_target.get_lock_point()
	head_look.influence = move_toward(head_look.influence, want, delta / maxf(head_turn_time, 0.01))


## Pick up a weapon (from WeaponData.WEAPONS), in its normal form.
func equip(weapon_id: StringName) -> void:
	weapon = weapon_id
	_set_form(0)


func _set_form(index: int) -> void:
	var forms: Array = WeaponData.WEAPONS[weapon].forms
	form_index = index % forms.size()
	form = forms[form_index]
	var f: Dictionary = WeaponData.FORMS[form]
	for mesh_name in _meshes:
		_meshes[mesh_name].visible = mesh_name == f.mesh
	for mesh_name in _offhand_meshes:
		_offhand_meshes[mesh_name].visible = mesh_name == f.get("offhand", "")
	_fit_hitbox(1.0)
	if pistol:
		pistol.visible = not gun_away()
	whip_rope.visible = form == &"whip"
	whip_rope.straighten()
	_combo = 0
	weapon_changed.emit(weapon, form)


## Size the weapon's hitbox for the current form; `reach` stretches it (Whip Crack).
func _fit_hitbox(reach: float) -> void:
	var hb: Array = WeaponData.FORMS[form].hitbox
	var length: float = hb[1] * reach
	var start: float = hb[0] - hb[1] * 0.5
	var size := Vector3(hb[2], length, hb[2])
	sword_hitbox.position = Vector3(0, start + length * 0.5, 0)  # the grip bone runs along the weapon
	if size != _hitbox_shape.size:
		_hitbox_shape.size = size
		sword_hitbox.refresh_shape()


func skill_data() -> Dictionary:
	return WeaponData.SKILLS[form]


func can_shoot() -> bool:
	return bullets > 0 and not gun_away()


## Two-handed and dual-wielded forms put the gun away (as in Bloodborne).
func gun_away() -> bool:
	var f := form_data()
	return f.two_handed or f.has("offhand")


func form_data() -> Dictionary:
	return WeaponData.FORMS[form]


## Two-handed forms have their own idle, run, strafe and quickstep animations.
func _anim_prefix() -> String:
	return "TwoH_" if form_data().two_handed else ""


func _physics_process(delta: float) -> void:
	state_time += delta
	# a press for the next attack waits out the swing in progress (souls-style queuing)
	if not (state == State.ATTACK and _buffered in [&"attack", &"heavy", &"transform", &"skill", &"shoot"]):
		_buffer_left -= delta
	if _buffer_left <= 0.0:
		_buffered = &""
	_read_buttons(delta)
	_tick_stamina(delta)
	_tick_rally(delta)
	_tick_buff(delta)
	_validate_lock()

	match state:
		State.MOVE:
			_state_move(delta)
		State.ROLL:
			_state_roll(delta)
		State.BACKSTEP:
			_state_backstep(delta)
		State.QUICKSTEP:
			_state_quickstep(delta)
		State.ATTACK:
			_state_attack(delta)
		State.SHOOT:
			_state_shoot(delta)
		State.TRANSFORM:
			_state_transform(delta)
		State.DRINK:
			_state_drink(delta)
		State.CRITICAL:
			_state_critical(delta)
		State.STAGGER:
			_state_stagger(delta)
		State.DEAD:
			_state_dead(delta)

	if is_on_floor():
		velocity.y = maxf(velocity.y, -1.0)
	else:
		velocity.y -= gravity * delta
	move_and_slide()
	if net_puppet:
		_net_correct(delta)

	_update_head_look(delta)

	# the trail follows the blade's edge while it can hit (the whip's cord shows its own motion)
	trail.emitting = sword_hitbox.active and form != &"whip"
	if trail.emitting:
		var half := _hitbox_shape.size.y * 0.5
		var t := sword_hitbox.global_transform
		trail.add_sample(t * Vector3(0, -half, 0), t * Vector3(0, half, 0))


# ------------------------------------------------------------------ input

func _read_buttons(delta: float) -> void:
	if net_puppet:
		_heavy_held = net_heavy
		_sprinting = net_sprint
		return
	if state == State.DEAD or not input_enabled:
		_heavy_held = false
		return
	var shift := Input.is_physical_key_pressed(KEY_SHIFT)
	if Input.is_action_just_pressed("attack"):
		request(&"heavy" if shift else &"attack")
	if Input.is_action_just_pressed("heavy_attack"):
		request(&"heavy")
	_heavy_held = Input.is_action_pressed("heavy_attack") or (shift and Input.is_action_pressed("attack"))
	if Input.is_action_just_pressed("transform"):
		request(&"transform")
	if Input.is_action_just_pressed("use_item"):
		request(&"drink")
	if Input.is_action_just_pressed("shoot"):
		request(&"shoot")
	if Input.is_action_just_pressed("skill"):
		request(&"skill")
	if Input.is_action_just_pressed("target_next"):
		switch_target(1)
	if Input.is_action_just_pressed("target_prev"):
		switch_target(-1)
	if Input.is_action_just_pressed("lock_on"):
		toggle_lock()

	if Input.is_action_just_pressed("roll"):
		_roll_held = 0.0
		_sprint_spent = false
		if roll_on_press:
			request(&"roll")
	if _roll_held >= 0.0:
		if Input.is_action_pressed("roll"):
			_roll_held += delta
		else:
			if not roll_on_press and _roll_held < tap_window:
				request(&"roll")
			_roll_held = -1.0
	_sprinting = _roll_held >= tap_window and not _sprint_spent


## Queue an action (roll, attack, heavy, transform, drink); it fires as soon as the
## current state allows.
func request(action: StringName) -> void:
	var lacking := _lacking(action)
	if lacking != &"":
		refused.emit(lacking)
		return
	_buffered = action
	_buffer_left = input_buffer


## What's missing for this action to ever start, or &"" if nothing is.
func _lacking(action: StringName) -> StringName:
	if weapon == &"":
		return &""
	match action:
		&"skill":
			return &"blood" if blood < skill_data().blood else &""
		&"shoot":
			if gun_away():
				return &"gun_holstered"
			return &"bullets" if bullets <= 0 else &""
		&"drink":
			return &"flasks" if flasks <= 0 else &""
	return &""


func _move_input() -> Vector3:
	if net_puppet:
		return net_move
	if not input_enabled:
		return Vector3.ZERO
	var v := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if v == Vector2.ZERO:
		return Vector3.ZERO
	var basis := camera_rig.yaw_basis() if camera_rig else Basis()
	var dir := basis * Vector3(v.x, 0.0, v.y)
	dir.y = 0.0
	return dir.normalized() * minf(v.length(), 1.0)


## Start a buffered action if this state allows it. Returns true if one started.
## in_combo: true during an attack's recovery, where light presses continue the combo
## and transform becomes a transform attack.
func _try_actions(allow_roll: bool, allow_attack: bool, in_combo := false) -> bool:
	match _buffered:
		&"roll":
			if allow_roll and stamina > 0.0:
				_buffered = &""
				_dodge()
				return true
		&"attack":
			if allow_attack and stamina > 0.0:
				_buffered = &""
				var target := _find_crit_target()
				if target:
					_start_critical(target)
				elif not _start_dodge_attack():
					_start_light(in_combo)
				return true
		&"heavy":
			if allow_attack and stamina > 0.0:
				_buffered = &""
				if not _start_dodge_attack():
					_start_heavy(in_combo)
				return true
		&"transform":
			if in_combo and allow_attack and stamina > 0.0:
				# transform attack: switch form and swing in one motion; the chain carries on after it
				_buffered = &""
				_set_form(form_index + 1)
				Sfx.play(&"transform", self)
				_last_kind = &"transform"
				_combo = 1
				_start_attack(form_data().transform_attack)
				return true
			if not in_combo and allow_attack:
				_buffered = &""
				_start_transform()
				return true
		&"shoot":
			if allow_attack and can_shoot():
				_buffered = &""
				_start_shoot()
				return true
		&"skill":
			if allow_attack and stamina > 0.0 and blood >= skill_data().blood:
				_buffered = &""
				_start_skill()
				return true
		&"drink":
			if not in_combo and flasks > 0:
				_buffered = &""
				_start_drink()
				return true
	return false


## The next swing of the light chain. Mid-combo it carries on (after a heavy, a transform attack or
## a dodge attack, from the chain's second swing); otherwise it starts the chain.
func _start_light(in_combo: bool) -> void:
	var light: Array = form_data().light
	if not in_combo:
		_combo = 0
	elif _last_kind != &"light":
		_combo = maxi(_combo, 1)
	var m: Dictionary = light[_combo % light.size()]
	_combo = (_combo + 1) % light.size()
	_last_kind = &"light"
	_start_attack(m)


## A heavy: the first of the pair, or, pressed again during one, the other.
func _start_heavy(in_combo: bool) -> void:
	var heavy: Array = form_data().heavy
	if not in_combo or _last_kind != &"heavy":
		_heavy_combo = 0
	var m: Dictionary = heavy[_heavy_combo % heavy.size()]
	_heavy_combo = (_heavy_combo + 1) % heavy.size()
	_last_kind = &"heavy"
	_combo = 1
	_start_attack(m)


## Out of a roll or quickstep, a backstep, or a sprint, an attack press gets that move's own attack.
## Returns false when none applies.
func _start_dodge_attack() -> bool:
	var key := ""
	match state:
		State.ROLL, State.QUICKSTEP:
			key = "roll_attack"
		State.BACKSTEP:
			key = "backstep_attack"
		State.MOVE:
			if _sprinting and _horizontal_speed() > sprint_attack_speed:
				key = "sprint_attack"
	if key == "":
		return false
	_last_kind = &"dodge"
	_combo = 1
	_start_attack(form_data()[key])
	return true


# ------------------------------------------------------------------ stamina and rally

func _spend(amount: float) -> void:
	stamina = maxf(stamina - amount, 0.0)
	# running dry costs a longer wait before it refills
	_regen_wait = regen_delay * (1.6 if stamina <= 0.0 else 1.0)
	stamina_changed.emit(stamina, max_stamina)


func _tick_stamina(delta: float) -> void:
	var before := stamina
	if state == State.MOVE and _sprinting and _horizontal_speed() > 0.5:
		stamina = maxf(stamina - sprint_cost * delta, 0.0)
		_regen_wait = regen_delay * 0.5
		if stamina <= 0.0:
			_sprint_spent = true
	elif state in [State.ROLL, State.BACKSTEP, State.QUICKSTEP, State.ATTACK, State.SHOOT, State.CRITICAL]:
		pass
	else:
		_regen_wait -= delta
		if _regen_wait <= 0.0:
			stamina = minf(stamina + stamina_regen * delta, max_stamina)
	if stamina != before:
		stamina_changed.emit(stamina, max_stamina)


func _tick_rally(delta: float) -> void:
	if rally <= 0.0:
		return
	_rally_wait -= delta
	if _rally_wait <= 0.0:
		rally = maxf(rally - rally_drain * delta, 0.0)
		rally_changed.emit(rally)


## Win back recently lost health: `dealt` is damage just done to an enemy.
func _rally_from(dealt: float, multiplier: float) -> void:
	if rally <= 0.0 or state == State.DEAD:
		return
	var regained := minf(rally, dealt * rally_ratio * multiplier * _buff.get("rally", 1.0))
	health = minf(health + regained, max_health)
	rally -= regained
	if regained > 0.5:
		Sfx.play(&"rally", null, -12.0)
	health_changed.emit(health, max_health)
	rally_changed.emit(rally)


func _tick_buff(delta: float) -> void:
	if _buff_left <= 0.0:
		return
	_buff_left -= delta
	if _buff_left <= 0.0:
		_end_buff()
	else:
		buff_changed.emit(_buff_name, _buff_left)


func _end_buff() -> void:
	_buff = {}
	_buff_left = 0.0
	_buff_name = ""
	trail.color = Color(1.0, 0.9, 0.75, 0.28)
	buff_changed.emit("", 0.0)


func _gain_blood(amount: float) -> void:
	blood = minf(blood + amount, max_blood)
	blood_changed.emit(blood, max_blood)


## Damage just dealt by the weapon or a skill's wave: wins back rally and fills blood.
func _on_damage_dealt(dealt: float) -> void:
	_rally_from(dealt, form_data().rally)
	_gain_blood(dealt * blood_per_damage)


## What a blow sounds and looks like where it lands, by the target's `hit_kind`: stone (the golem)
## chips and clacks, metal (the Executioner's iron) sparks and clanks; a knight (no hit_kind)
## plays its own hurt sound and blood in take_hit().
func _hit_effect(hurt: Hurtbox, at: Vector3, toward: Vector3, heavy: bool) -> void:
	match hurt.target.get("hit_kind") if hurt.target else null:
		&"stone":
			Sfx.play(&"hit_stone_heavy" if heavy else &"hit_stone", hurt)
			Fx.burst(get_tree().current_scene, at, &"stone", toward)
		&"metal":
			Sfx.play(&"metal_clank", hurt, 0.0 if heavy else -3.0)
			Fx.burst(get_tree().current_scene, at, &"sparks", toward)


func _on_hit_landed(hurt: Hurtbox) -> void:
	var dealt := sword_hitbox.damage * hurt.damage_multiplier
	_on_damage_dealt(dealt)
	var at := _contact_point(hurt)
	var heavy: bool = dealt >= 80.0 or (state == State.ATTACK and (_move.cost >= 20.0 or form_data().two_handed))
	_hit_effect(hurt, at, (global_position - at).normalized() + Vector3.UP, dealt >= 80.0)
	# weight: a beat of hit-stop and a nudge of the camera, for the knight you control
	if self == Game.local_player and not net_puppet:
		var multi: bool = state == State.ATTACK and _move.has("hits")
		Game.hit_stop(hit_stop_multi if multi else (hit_stop_heavy if heavy else hit_stop_light), 0.08)
		Game.shake(hit_shake_heavy if heavy else hit_shake_light)


## Where the weapon meets a hurtbox: the closest point on the blade to the hurtbox's
## centre, pulled onto its surface.
func _contact_point(hurt: Hurtbox) -> Vector3:
	var t := sword_hitbox.global_transform
	var half := _hitbox_shape.size.y * 0.5
	var a := t * Vector3(0, -half, 0)
	var ab := t * Vector3(0, half, 0) - a
	var c := hurt.global_position
	var p := a + ab * clampf((c - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	var r := 0.4
	for child in hurt.get_children():
		if child is CollisionShape3D and (child.shape is SphereShape3D or child.shape is CapsuleShape3D):
			r = child.shape.radius
	var d := p - c
	return c + d.normalized() * minf(r, d.length()) if d.length() > 0.001 else c


# ------------------------------------------------------------------ states

func _enter(next: State) -> void:
	state = next
	state_time = 0.0


func _state_move(delta: float) -> void:
	if _try_actions(true, true):
		return
	var input := _move_input()
	var sprint := _sprinting and input.length() > 0.1 and stamina > 0.0
	var speed := run_speed
	if sprint:
		speed = sprint_speed
	elif lock_target:
		speed = locked_speed
	var hv := Vector3(velocity.x, 0.0, velocity.z).move_toward(input * speed, acceleration * delta)
	velocity.x = hv.x
	velocity.z = hv.z

	if lock_target and not sprint:
		_face_toward(lock_target.get_lock_point() - global_position, delta)
	elif input.length() > 0.1:
		_face_toward(input, delta)

	_locomotion(hv, sprint)


## Idle, run, or, while locked on, strafe and walk backwards (the run cycle reversed);
## with a footstep on each half of the cycle.
func _locomotion(hv: Vector3, sprint: bool) -> void:
	var prefix := _anim_prefix()
	var speed := hv.length()
	if speed <= 0.4:
		_play(StringName(prefix + "Idle"), false, LOCOMOTION_BLEND)
		_last_step_half = -1
		return
	var local := model.global_basis.inverse() * hv
	var fwd := -local.z
	var side := local.x
	if lock_target and not sprint:
		# locked on: eight directions, crossfading between them
		var dir := _strafe_direction(fwd, side)
		if dir == "Run":
			_play(StringName(prefix + "Run"), false, LOCOMOTION_BLEND)
			anim.speed_scale = clampf(speed / run_speed, 0.5, 1.6)
		elif dir == "Back":
			_play(StringName(prefix + "Run"), true, LOCOMOTION_BLEND)
			anim.speed_scale = clampf(speed / run_speed, 0.5, 1.6)
		else:
			_play(StringName(prefix + dir), false, LOCOMOTION_BLEND)
			var cover := 1.6 if dir.length() == 7 else 2.6  # a side-step covers less ground per cycle than a diagonal
			anim.speed_scale = clampf(speed / cover, 0.6, 2.4)
	else:
		_play(StringName(prefix + "Run"), false, LOCOMOTION_BLEND)
		anim.speed_scale = clampf(speed / run_speed, 0.5, 1.6)
	var length := anim.current_animation_length
	if length > 0.0:
		var half := int(anim.current_animation_position / length * 2.0) % 2
		if _last_step_half != -1 and half != _last_step_half:
			Sfx.play(&"footstep", self, -4.0 if sprint else -9.0, 0.1)
		_last_step_half = half


## Which of eight locomotion clips fits moving `fwd` metres forward and `side` to the right (in the
## knight's frame): Run, StrafeFR, StrafeR, StrafeBR, Back (the run reversed), StrafeBL, StrafeL, StrafeFL.
static func _strafe_direction(fwd: float, side: float) -> String:
	var a := rad_to_deg(atan2(side, fwd))  # 0 ahead, +90 right, +-180 behind
	var names := ["Run", "StrafeFR", "StrafeR", "StrafeBR", "Back", "StrafeBL", "StrafeL", "StrafeFL"]
	return names[posmod(roundi(a / 45.0), 8)]


## Bloodborne's dodge: locked on, quickstep (unless heading straight at the target, which
## rolls); not locked on, roll. With no stick input: a backward quickstep when locked on,
## the backstep otherwise.
func _dodge() -> void:
	var input := _move_input()
	var locked := lock_target != null and quickstep_when_locked
	if input.length() <= 0.1:
		if locked:
			_start_quickstep(-_facing())
		else:
			_start_backstep()
		return
	if locked:
		var to: Vector3 = lock_target.get_lock_point() - global_position
		to.y = 0.0
		if to.length() < 0.01 or input.angle_to(to.normalized()) > deg_to_rad(quickstep_forward_cone_deg):
			_start_quickstep(input)
			return
	_start_roll()


func _start_quickstep(dir: Vector3) -> void:
	_spend(quickstep_cost)
	_move_dir = dir.normalized()
	sword_hitbox.active = false
	# keep facing the target; pick the animation from the dash direction relative to it
	var local := model.global_basis.inverse() * _move_dir
	var which := "B" if local.z > absf(local.x) else ("R" if local.x > 0.0 else "L")
	_anim_name = &""
	_enter(State.QUICKSTEP)
	_play(StringName(_anim_prefix() + "Quickstep" + which))
	Sfx.play(&"quickstep", self, -2.0)
	Fx.burst(get_tree().current_scene, global_position + Vector3.UP * 0.6, &"mist")
	action_started.emit(&"quickstep", {"dir": _move_dir, "yaw": model.rotation.y, "pos": global_position})


func _state_quickstep(delta: float) -> void:
	_travel(_move_dir, quickstep_distance, quickstep_move_time)
	if lock_target:
		_face_toward(lock_target.get_lock_point() - global_position, delta)
	_sync(_anim_name, [quickstep_time], [0.467])
	# the haze it leaves along the way
	if state_time - get_physics_process_delta_time() < 0.1 and state_time >= 0.1:
		Fx.burst(get_tree().current_scene, global_position + Vector3.UP * 0.6, &"mist")
	if state_time >= quickstep_cancel_from and _try_actions(true, true):
		return
	if state_time >= quickstep_time:
		_enter(State.MOVE)


func _start_roll() -> void:
	_spend(roll_cost)
	Sfx.play(&"roll", self, -3.0)
	_move_dir = _move_input().normalized()
	model.rotation.y = atan2(-_move_dir.x, -_move_dir.z)
	sword_hitbox.active = false
	_enter(State.ROLL)
	_play(&"Roll")
	action_started.emit(&"roll", {"dir": _move_dir, "pos": global_position})


func _state_roll(_delta: float) -> void:
	_travel(_move_dir, roll_distance, roll_move_time)
	_sync(&"Roll", [roll_move_time, roll_time], [0.4, 0.567])
	if state_time >= roll_cancel_from and _try_actions(true, true):
		return
	if state_time >= roll_time:
		_enter(State.MOVE)


func _start_backstep() -> void:
	_spend(backstep_cost)
	Sfx.play(&"roll", self, -7.0)
	_move_dir = -_facing()
	sword_hitbox.active = false
	_enter(State.BACKSTEP)
	_play(&"Backstep")
	action_started.emit(&"backstep", {"yaw": model.rotation.y, "pos": global_position})


func _state_backstep(_delta: float) -> void:
	_travel(_move_dir, backstep_distance, backstep_move_time)
	_sync(&"Backstep", [backstep_time], [0.367])
	if state_time >= backstep_cancel_from and _try_actions(true, true):
		return
	if state_time >= backstep_time:
		_enter(State.MOVE)


## Fast out of the gate, easing to a stop: speed ∝ (1 - u²), scaled to cover `distance`.
func _travel(dir: Vector3, distance: float, move_time: float) -> void:
	var speed := 0.0
	if state_time < move_time:
		var u := state_time / move_time
		speed = distance / move_time * 1.5 * (1.0 - u * u)
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed


func _start_attack(m: Dictionary) -> void:
	_spend(m.cost)
	_move = m
	_swing_sounded = false
	_charge = 0.0
	_charging_done = m.charge <= 0.0
	_hits_done = 0
	_wave_fired = false
	_buff_applied = false
	_fit_hitbox(m.get("reach", 1.0))
	sword_hitbox.damage = m.damage * _buff.get("damage", 1.0) * damage_scale
	sword_hitbox.poise_damage = m.poise * _buff.get("poise", 1.0)
	sword_hitbox.stagger = 1
	sword_hitbox.knockback = 1.0
	sword_hitbox.token = Time.get_ticks_usec()
	_aim_at_target(soft_lock_range, soft_lock_cone_deg)
	_anim_name = &""  # restart even if the last swing used the same animation
	_enter(State.ATTACK)
	# blend out of whatever came before (the last swing's recovery, a dodge, a run): long enough to
	# smooth the join, short enough to leave the windup's anticipation readable
	_play(m.anim, false, clampf(float(m.windup) * 0.5, 0.06, 0.14))
	action_started.emit(&"attack", {"move": _move_key(m), "form": form_index, "yaw": model.rotation.y, "pos": global_position})


## A name for a move of the current form, so another machine can find the same one.
func _move_key(m: Dictionary) -> String:
	var f := form_data()
	for i in f.light.size():
		if is_same(f.light[i], m):
			return "light%d" % i
	for i in f.heavy.size():
		if is_same(f.heavy[i], m):
			return "heavy%d" % i
	for key in ["transform_attack", "roll_attack", "backstep_attack", "sprint_attack"]:
		if is_same(f[key], m):
			return key
	if is_same(skill_data(), m):
		return "skill"
	return ""


func _move_from_key(key: String) -> Dictionary:
	var f := form_data()
	if key.begins_with("light"):
		var light: Array = f.light
		return light[clampi(key.substr(5).to_int(), 0, light.size() - 1)]
	if key.begins_with("heavy"):
		var heavy: Array = f.heavy
		return heavy[clampi(key.substr(5).to_int(), 0, heavy.size() - 1)]
	match key:
		"transform_attack", "roll_attack", "backstep_attack", "sprint_attack":
			return f[key]
		"skill":
			return skill_data()
	return {}


func _state_attack(delta: float) -> void:
	var m := _move
	var windup: float = m.windup
	var charging := false
	# heavies hold at the top of the windup while the button stays down
	if not _charging_done and state_time - _charge >= windup:
		if _heavy_held and _charge < m.charge:
			_charge = minf(_charge + delta, m.charge)
			charging = true
		else:
			_charging_done = true
			var bonus: float = 0.5 * (_charge / m.charge)
			sword_hitbox.damage = m.damage * (1.0 + bonus) * _buff.get("damage", 1.0) * damage_scale
			sword_hitbox.poise_damage = m.poise * (1.0 + bonus) * _buff.get("poise", 1.0)
	var t := state_time - _charge
	var active_to: float = windup + m.active
	var total: float = active_to + m.recovery

	var lunge := 0.0
	if t < active_to and not charging:
		lunge = m.lunge * _lunge_shape(t / active_to, 0.8 * windup / active_to, m.get("plant", lunge_plant))
	var fwd := _facing()
	velocity.x = fwd.x * lunge
	velocity.z = fwd.z * lunge
	if (t < windup or charging) and lock_target:
		_face_toward(lock_target.get_lock_point() - global_position, delta * 0.5)
	elif t < windup or charging:
		# not locked on: the stick can still steer the swing a little before it commits
		var input := _move_input()
		if input.length() > 0.1:
			model.rotation.y = rotate_toward(model.rotation.y, atan2(-input.x, -input.z), windup_turn_rate * delta)

	sword_hitbox.active = not charging and t >= windup and t < active_to and not m.get("no_hit", false)
	if sword_hitbox.active and m.has("hits"):
		# multi-hit skills: rearm the blade so it can land again
		var idx := clampi(int((t - windup) / (m.active / m.hits)), 0, m.hits - 1)
		if idx != _hits_done:
			_hits_done = idx
			sword_hitbox.rearm()
	if t >= windup and m.has("projectile") and not _wave_fired:
		_wave_fired = true
		_fire_wave(m.projectile)
	if t >= windup and m.has("buff") and not _buff_applied:
		_buff_applied = true
		_buff = m.buff
		_buff_left = m.buff.time
		_buff_name = m.name
		trail.color = Color(1.0, 0.55, 0.2, 0.4)
		Sfx.play(&"buff", self)
		Fx.burst(get_tree().current_scene, global_position + Vector3.UP * 1.0, &"crit", Vector3.UP)
	if not _swing_sounded and not charging and t >= windup - 0.05 and not m.get("no_hit", false):
		_swing_sounded = true
		var heavy: bool = m.cost >= 20.0 or form_data().two_handed
		Sfx.play(&"swing_whip" if form == &"whip" else (&"swing_heavy" if heavy else &"swing_light"), self, -2.0)
	if charging:
		anim.speed_scale = 0.0
	elif m.get("repeat", false) and t >= windup and t < active_to:
		# a flurry: replay the strike part of the animation once per hit
		var marks: Array = WeaponData.ANIM_MARKS[m.anim]
		var each: float = m.active / m.hits
		var sub := fmod(t - windup, each) / each
		var from_time: float = marks[0] - (marks[1] - marks[0]) * 0.6  # a little before the strike
		anim.speed_scale = 0.0
		anim.seek(lerpf(from_time, marks[1], sub), true)
	else:
		_sync(m.anim, [windup, active_to, total], WeaponData.ANIM_MARKS[m.anim], t)

	# after the swing: roll out once the blade has passed; keep the combo going (or transform-attack,
	# heavy, skill, shoot) once the recovery has had its moment, so a swing has weight to it
	if t >= active_to and _try_actions(t >= active_to + roll_cancel_after, t >= active_to + m.recovery * combo_from, true):
		return
	if t >= total:
		sword_hitbox.active = false
		_fit_hitbox(1.0)
		_enter(State.MOVE)


## The lunge's speed over the windup and live frames (u from 0 to 1), as a multiple of the move's
## `lunge`: planted at first, a step that peaks late in the windup (`peak`, 80% of it, so most of the
## distance is covered as the blade goes live and the reach is as before), then a quick stop by the
## end of the live frames. It covers the same distance as the old straight fade (lunge × time / 2).
func _lunge_shape(u: float, peak: float, plant: float) -> float:
	peak = clampf(peak, 0.05, 0.95)
	var f: float
	if u < peak:
		f = plant + (1.0 - plant) * pow(u / peak, 2.0)
	else:
		f = pow(1.0 - (u - peak) / (1.0 - peak), 2.0)
	var area := peak * (plant + (1.0 - plant) / 3.0) + (1.0 - peak) / 3.0
	return f * 0.5 / area


func _start_skill() -> void:
	var m := skill_data()
	blood -= m.blood
	blood_changed.emit(blood, max_blood)
	_combo = 0
	_last_kind = &"skill"
	_start_attack(m)


## The Moonlight Wave: a crescent that flies straight ahead from the blade.
func _fire_wave(p: Dictionary) -> void:
	var wave := Projectile.new()
	wave.name = "MoonWave"
	wave.collision_layer = 0
	wave.collision_mask = target_mask
	wave.source = self
	wave.damage = p.damage * _buff.get("damage", 1.0) * damage_scale
	wave.poise_damage = p.poise * _buff.get("poise", 1.0)
	wave.stagger = 0
	wave.token = Time.get_ticks_usec()
	wave.setup(_facing(), p.speed, p.range)
	wave.landed.connect(func(hurt: Hurtbox) -> void:
		_on_damage_dealt(wave.damage * hurt.damage_multiplier)
		_hit_effect(hurt, hurt.global_position, Vector3.UP, true))
	get_tree().current_scene.add_child(wave)
	wave.global_position = global_position + Vector3.UP * 1.1 + _facing() * 1.2
	Sfx.play(&"moon_wave", self)


# ------------------------------------------------------------------ the gun

func _start_shoot() -> void:
	bullets -= 1
	bullets_changed.emit(bullets)
	_shot_fired = false
	sword_hitbox.active = false
	_aim_at_target(soft_lock_gun_range, soft_lock_gun_cone_deg)
	_anim_name = &""
	_enter(State.SHOOT)
	_play(&"Shoot")
	action_started.emit(&"shoot", {"yaw": model.rotation.y, "pos": global_position})


func _state_shoot(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, acceleration * delta)
	velocity.z = move_toward(velocity.z, 0.0, acceleration * delta)
	if lock_target and state_time < shoot_fire_at:
		_face_toward(lock_target.get_lock_point() - global_position, delta)
	_sync(&"Shoot", [shoot_fire_at, shoot_time], [0.167, 0.6])
	if not _shot_fired and state_time >= shoot_fire_at:
		_shot_fired = true
		_fire()
	if state_time >= shoot_cancel_from and _try_actions(true, true):
		return
	if state_time >= shoot_time:
		_enter(State.MOVE)


## Hitscan from the muzzle toward the target (or straight ahead). A hit on an enemy that's
## winding up a parryable attack parries it.
func _fire() -> void:
	var muzzle := _gun_attach.global_transform * Vector3(0, 0.4, 0)
	var target := lock_target if lock_target else _soft_target(soft_lock_gun_range, soft_lock_gun_cone_deg)
	var dir := _facing()
	if target:
		dir = (target.get_lock_point() - muzzle).normalized()
	var end := muzzle + dir * gun_range
	var q := PhysicsRayQueryParameters3D.create(muzzle, end, 1 | target_mask)  # the world, then whoever it can hurt
	q.collide_with_areas = true
	q.collide_with_bodies = true
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	Sfx.play(&"gunshot", self)
	Game.shake(0.15)
	Fx.muzzle(get_tree().current_scene, muzzle, dir)
	if not hit.is_empty():
		end = hit.position
		if hit.collider is Hurtbox:
			var hurt: Hurtbox = hit.collider
			_bullet.damage = gun_damage * _buff.get("damage", 1.0) * damage_scale
			_bullet.poise_damage = gun_poise
			_bullet.token = Time.get_ticks_usec()
			_bullet.global_position = end
			hurt.receive(_bullet)
			_hit_effect(hurt, end, -dir + Vector3.UP * 0.5, false)
			if hurt.target and hurt.target.has_method("on_shot"):
				hurt.target.on_shot(self, muzzle.distance_to(end))
	Fx.tracer(get_tree().current_scene, muzzle, end)


# ------------------------------------------------------------------ soft-lock and targets

## Not locked on: an enemy within `reach` and within `cone` degrees of where you're pushing
## (or facing).
func _soft_target(reach: float, cone: float) -> Node3D:
	var ref := _move_input()
	if ref.length() < 0.1:
		ref = _facing()
	ref = ref.normalized()
	var best: Node3D = null
	var best_score := INF
	for n in get_tree().get_nodes_in_group("lock_target"):
		if not n.has_method("get_lock_point") or not n.is_alive():
			continue
		var to: Vector3 = n.global_position - global_position
		to.y = 0.0
		var dist := to.length()
		if dist > reach or dist < 0.01:
			continue
		var angle := ref.angle_to(to.normalized())
		if angle > cone * DEG:
			continue
		var score := angle * 4.0 + dist * 0.3
		if score < best_score:
			best_score = score
			best = n
	return best


## Turn to the lock target, or a soft-lock target, or wherever you're pushing.
func _aim_at_target(reach: float, cone: float) -> void:
	var target := lock_target if lock_target else _soft_target(reach, cone)
	if target:
		var to: Vector3 = target.get_lock_point() - global_position
		_face_toward(to, 1.0, true)
	else:
		var input := _move_input()
		if input.length() > 0.1:
			_face_toward(input, 1.0, true)


## Locked on: move the lock to the next target to the right (+1) or left (-1) on screen.
func switch_target(direction: int) -> void:
	if lock_target == null or camera_rig == null:
		return
	var cam := camera_rig.camera
	var cur_x := cam.unproject_position(lock_target.get_lock_point()).x
	var best: Node3D = null
	var best_dx := INF
	for n in get_tree().get_nodes_in_group("lock_target"):
		if n == lock_target or not n.has_method("get_lock_point") or not n.is_alive():
			continue
		var p: Vector3 = n.get_lock_point()
		if global_position.distance_to(p) > lock_range or cam.is_position_behind(p):
			continue
		var dx := (cam.unproject_position(p).x - cur_x) * direction
		if dx > 0.0 and dx < best_dx:
			best_dx = dx
			best = n
	if best:
		_set_lock(best)


func _start_transform() -> void:
	_swapped = false
	sword_hitbox.active = false
	_anim_name = &""
	_enter(State.TRANSFORM)
	_play(&"Transform")
	action_started.emit(&"transform", {"form": form_index})


## Transforming and drinking: a slow walk, still facing the lock target.
func _slow_walk(speed: float, delta: float) -> void:
	var hv := Vector3(velocity.x, 0.0, velocity.z).move_toward(_move_input() * speed, acceleration * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	if lock_target:
		_face_toward(lock_target.get_lock_point() - global_position, delta)


func _state_transform(delta: float) -> void:
	_slow_walk(transform_move_speed, delta)
	_sync(&"Transform", [transform_swap_at, transform_time], [0.267, 0.5])
	if not _swapped and state_time >= transform_swap_at:
		_swapped = true
		_set_form(form_index + 1)
		Sfx.play(&"transform", self)
	if state_time >= transform_time:
		_enter(State.MOVE)


func _start_drink() -> void:
	flasks -= 1
	flasks_changed.emit(flasks)
	Sfx.play(&"drink", self, -3.0)
	_healed = false
	_enter(State.DRINK)
	_play(&"Drink")
	action_started.emit(&"drink", {})


func _state_drink(delta: float) -> void:
	_slow_walk(drink_move_speed, delta)
	_sync(&"Drink", [drink_heal_at, drink_time], [0.533, 1.1])
	if not _healed and state_time >= drink_heal_at:
		_healed = true
		Sfx.play(&"heal", null, -9.0)
		health = minf(health + flask_heal, max_health)
		rally = minf(rally, max_health - health)
		health_changed.emit(health, max_health)
		rally_changed.emit(rally)
	if state_time >= drink_time:
		_enter(State.MOVE)


## An enemy whose poise is broken, close enough to its critical point.
func _find_crit_target() -> Node3D:
	for n in get_tree().get_nodes_in_group("enemy"):
		if not n.has_method("crit_open") or not n.crit_open():
			continue
		var point: Vector3 = n.get_crit_point()
		if global_position.distance_to(point) <= critical_reach:
			return n
	return null


## `notify`: tell the target (off on replicas: the attacker's own machine tells the boss).
func _start_critical(target: Node3D, notify := true) -> void:
	_crit_target = target
	_crit_dealt = false
	sword_hitbox.active = false
	if notify:
		target.begin_critical()
	_enter(State.CRITICAL)
	_play(&"Critical")
	action_started.emit(&"critical", {"target": String(target.name), "pos": global_position})


func _state_critical(delta: float) -> void:
	# glide onto the critical point over the first 0.2 s, facing the target
	var point: Vector3 = _crit_target.get_crit_point()
	var to := point - global_position
	to.y = 0.0
	var v := to / maxf(0.2 - state_time, delta) if state_time < 0.2 else Vector3.ZERO
	velocity.x = v.x
	velocity.z = v.z
	_face_toward(_crit_target.global_position - global_position, 1.0, true)
	_sync(&"Critical", [critical_hit_at, critical_time], [0.433, 1.3])
	if not _crit_dealt and state_time >= critical_hit_at:
		_crit_dealt = true
		if not net_puppet:
			_crit_target.receive_critical(critical_damage)
		_rally_from(critical_damage, 1.0)
		_gain_blood(blood_per_critical)
		Sfx.play(&"critical", self, 2.0)
		Fx.burst(get_tree().current_scene, _crit_target.get_lock_point(), &"crit", global_position - _crit_target.global_position + Vector3.UP)
		Game.hit_stop(0.12)
		Game.shake(0.5)
	if state_time >= critical_time:
		if not net_puppet:
			_crit_target.end_critical()
		_enter(State.MOVE)


func _state_stagger(_delta: float) -> void:
	var fade := maxf(0.0, 1.0 - state_time / (_stagger_len * 0.6))
	velocity.x = _knockback.x * fade
	velocity.z = _knockback.z * fade
	var length := anim.get_animation(_stagger_anim).length
	_sync(_stagger_anim, [_stagger_len], [length])
	if state_time >= _stagger_len:
		_enter(State.MOVE)


func _state_dead(delta: float) -> void:
	velocity.x = lerpf(velocity.x, 0.0, 1.0 - exp(-6.0 * delta))
	velocity.z = lerpf(velocity.z, 0.0, 1.0 - exp(-6.0 * delta))
	anim.speed_scale = 1.0


# ------------------------------------------------------------------ animation

func _play(anim_name: StringName, backwards := false, blend := BLEND) -> void:
	var key := StringName(String(anim_name) + ("<" if backwards else ""))
	if _anim_name == key:
		return
	_anim_name = key
	anim.speed_scale = 1.0
	var clip := anim_name
	var current := String(anim.current_animation)
	if not backwards and current.trim_suffix(TWIN) == String(anim_name):
		# the same clip again (a repeated swing): play its twin so the two crossfade
		var twin := StringName(String(anim_name) + TWIN)
		if anim.has_animation(twin):
			clip = anim_name if current.ends_with(TWIN) else twin
	if backwards:
		anim.play_backwards(clip, blend)
	else:
		anim.play(clip, blend)


## Keep `anim_name` in step with the state: state_marks are times in the state, anim_marks
## the matching animation times. Sets the playback rate for the current stretch and
## corrects any drift.
func _sync(anim_name: StringName, state_marks: Array, anim_marks: Array, t := -1.0) -> void:
	if t < 0.0:
		t = state_time
	_play(anim_name)
	var s0 := 0.0
	var a0 := 0.0
	var target: float = anim_marks[-1]
	var rate := 1.0
	for i in state_marks.size():
		var s1: float = state_marks[i]
		var a1: float = anim_marks[i]
		if t <= s1:
			rate = (a1 - a0) / maxf(s1 - s0, 0.001)
			target = a0 + (t - s0) * rate
			break
		s0 = s1
		a0 = a1
	anim.speed_scale = rate
	if anim.is_playing() and absf(anim.current_animation_position - target) > 0.05:
		anim.seek(target, true)


# ------------------------------------------------------------------ getting hit

func is_invulnerable() -> bool:
	match state:
		State.ROLL:
			return state_time >= iframes_from and state_time < iframes_to
		State.BACKSTEP:
			return state_time >= 0.02 and state_time < backstep_iframes_to
		State.QUICKSTEP:
			return state_time >= quickstep_iframes_from and state_time < quickstep_iframes_to
		State.STAGGER:
			return _stagger_len >= knockdown_time and state_time > 0.15  # no hits while knocked down
		State.CRITICAL, State.DEAD:
			return true
	return false


## Called by a Hurtbox. Returns false when the hit doesn't count (i-frames, same attack).
func take_hit(hitbox: Hitbox, hurt: Hurtbox) -> bool:
	if net_puppet:
		return false  # its owner's machine decides its hits
	if is_invulnerable():
		return false
	if hitbox.token != 0 and hitbox.token == _last_hit_token:
		return false
	_last_hit_token = hitbox.token
	var damage := minf(hitbox.damage * hurt.damage_multiplier * damage_taken_mult, health)
	var away := global_position - hitbox.global_position
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else -_facing()

	health -= damage
	# rally: the chunk just lost can be won back; whatever was left of the last one is gone
	rally = damage
	_rally_wait = rally_hold
	health_changed.emit(health, max_health)
	rally_changed.emit(rally)
	if health > 0.0 and is_armored_against(hitbox.stagger):
		# hyper armour: the blow lands, but the swing carries on
		Sfx.play(&"player_hurt", self, -4.0)
		Fx.burst(get_tree().current_scene, global_position + Vector3(0, 1.2, 0) - away * 0.2, &"blood", away + Vector3.UP)
		Game.shake(0.15)
		action_started.emit(&"hurt", {"away": away, "heavy": false, "armored": true})
		return true
	_knockback = away * hitbox.knockback
	sword_hitbox.active = false
	model.rotation.y = atan2(away.x, away.z)  # turn to face the blow
	Sfx.play(&"player_hurt", self)
	if hitbox.stagger >= 2:
		Sfx.play(&"knockdown", self, -2.0)
	Fx.burst(get_tree().current_scene, global_position + Vector3(0, 1.2, 0) - away * 0.2, &"blood", away + Vector3.UP)
	Game.hit_stop(0.08)
	Game.shake(0.45 if hitbox.stagger >= 2 else 0.25)
	action_started.emit(&"hurt", {"away": away, "heavy": hitbox.stagger >= 2})

	if health <= 0.0:
		_die()
	elif hitbox.stagger >= 2:
		_stagger(knockdown_time, &"Knockdown")
	elif hitbox.stagger >= 1:
		_stagger(stagger_time, &"Hit")
	return true


## A shield turned the blow aside (the Clockwork Knight's): an unarmoured swing rebounds, a short
## stagger. Armoured moves push through (the shield still takes most of the damage).
func deflect() -> void:
	if state != State.ATTACK or int(_move.get("armor", 0)) > 0:
		return
	sword_hitbox.active = false
	Sfx.play(&"metal_clank", self, 0.0, 0.1)
	Fx.burst(get_tree().current_scene, sword_hitbox.global_position, &"sparks", Vector3.UP)
	_knockback = -_facing() * 2.5
	_stagger(deflect_time, &"Hit")


## Hyper armour: during the windup and live frames of a move with `armor`, a hit with a stagger at
## or below it (a flinch, for armor 1) doesn't interrupt. Knockdowns still do.
func is_armored_against(stagger: int) -> bool:
	var armor := int(_move.get("armor", 0)) if state == State.ATTACK else 0
	if armor <= 0 or stagger > armor:
		return false
	return state_time - _charge < float(_move.windup) + float(_move.active)


func _stagger(duration: float, anim_name: StringName) -> void:
	_stagger_len = duration
	_stagger_anim = anim_name
	_anim_name = &""  # replay even if it's the same reaction
	_enter(State.STAGGER)
	action_started.emit(&"stagger", {"len": duration, "anim": anim_name, "knock": _knockback, "yaw": model.rotation.y})


func _die() -> void:
	if state == State.DEAD:
		return
	rally = 0.0
	rally_changed.emit(rally)
	_end_buff()
	_set_lock(null)
	sword_hitbox.active = false
	_enter(State.DEAD)
	_play(&"Death")
	action_started.emit(&"die", {})
	died.emit()


# ------------------------------------------------------------------ lock-on

func toggle_lock() -> void:
	if lock_target:
		_set_lock(null)
		return
	var best := _find_lock_target()
	if best:
		_set_lock(best)
	elif camera_rig:
		camera_rig.recenter()


func _find_lock_target() -> Node3D:
	var cam_fwd := camera_rig.forward() if camera_rig else _facing()
	var best: Node3D = null
	var best_score := INF
	for n in get_tree().get_nodes_in_group("lock_target"):
		if not n.has_method("get_lock_point") or not n.is_alive():
			continue
		var to: Vector3 = n.get_lock_point() - global_position
		var dist := to.length()
		if dist > lock_range:
			continue
		var flat := Vector3(to.x, 0.0, to.z).normalized()
		var angle := cam_fwd.angle_to(flat)
		if angle > 80.0 * DEG and dist > 6.0:
			continue
		var score := angle * 8.0 + dist * 0.2
		if score < best_score:
			best_score = score
			best = n
	return best


func _set_lock(target: Node3D) -> void:
	if target == lock_target:
		return
	lock_target = target
	lock_changed.emit(target)


func _validate_lock() -> void:
	if lock_target == null:
		return
	if not is_instance_valid(lock_target) or not lock_target.is_alive() \
			or global_position.distance_to(lock_target.get_lock_point()) > lock_range * 1.25:
		_set_lock(null)


# ------------------------------------------------------------------ helpers

func _facing() -> Vector3:
	var f := -model.global_basis.z
	f.y = 0.0
	return f.normalized()


func _face_toward(dir: Vector3, delta: float, instant := false) -> void:
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	var yaw := atan2(-dir.x, -dir.z)
	if instant:
		model.rotation.y = yaw
	else:
		model.rotation.y = lerp_angle(model.rotation.y, yaw, 1.0 - exp(-turn_speed * delta))


func _horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func is_alive() -> bool:
	return state != State.DEAD


## Where an enemy aims and locks on: the middle of the chest.
func get_lock_point() -> Vector3:
	return global_position + Vector3.UP * 1.2


## Shot (by the Fallen Hunter). In an attack's windup, from close enough, the swing is
## knocked out of your hands: a stagger, as the gun parries the golem and the Hunter.
func on_shot(_shooter: Node3D, distance: float) -> void:
	if state != State.ATTACK or distance > shot_parry_range or _move.get("no_hit", false):
		return
	if state_time - _charge >= float(_move.windup):
		return
	Sfx.play(&"parry", self, 2.0, 0.0)
	Fx.burst(get_tree().current_scene, get_lock_point(), &"crit", Vector3.UP)
	sword_hitbox.active = false
	_fit_hitbox(1.0)
	_stagger(shot_stagger_time, &"Hit")


# ------------------------------------------------------------------ online (see docs/online.md)

## Make this knight a replica of one on another machine. `hits_players`: its blows still land
## on knights here (the Fallen Hunter's do; another player's are reported by their own
## machine instead, so here they're only for show).
func make_puppet(hits_players: bool) -> void:
	net_puppet = true
	input_enabled = false
	if not hits_players:
		set_target_mask(0)


func set_target_mask(mask: int) -> void:
	target_mask = mask
	if sword_hitbox:
		sword_hitbox.collision_mask = mask


## What a replica needs each tick: where it is and how it's moving, its stick and buttons,
## its state, health, weapon and lock.
func net_snapshot() -> Dictionary:
	return {"p": global_position, "v": velocity, "y": model.rotation.y, "m": _move_input(), "s": state,
		"h": health, "mh": max_health, "f": form_index, "w": weapon, "hh": _heavy_held, "sp": _sprinting,
		"b": bullets, "fl": flasks, "l": String(lock_target.name) if lock_target else ""}


func apply_snapshot(d: Dictionary) -> void:
	_net_pos = d.p
	_net_vel = d.v
	_net_yaw = d.y
	_net_state = d.s
	_net_age = 0.0
	if not _net_has:
		_net_has = true
		global_position = d.p
		model.rotation.y = d.y
		reset_physics_interpolation()
	net_move = d.m
	net_heavy = d.hh
	net_sprint = d.sp
	bullets = d.b
	flasks = d.fl
	if not is_equal_approx(health, d.h) or not is_equal_approx(max_health, d.mh):
		max_health = d.mh
		health = d.h
		health_changed.emit(health, max_health)
	if state == State.MOVE:
		if StringName(d.w) != weapon:
			equip(StringName(d.w))
		if int(d.f) != form_index:
			_set_form(int(d.f))
	var lock_name: String = d.l
	var want: Node3D = get_parent().get_node_or_null(lock_name) as Node3D if lock_name != "" else null
	if want != lock_target:
		_set_lock(want)


## Replay a move its owner just started (see action_started).
func apply_action(kind: StringName, d: Dictionary) -> void:
	if state == State.DEAD:
		return
	if d.has("pos") and global_position.distance_to(d.pos) > 0.6:
		global_position = d.pos
		reset_physics_interpolation()
	match kind:
		&"attack":
			if int(d.form) != form_index:
				_set_form(int(d.form))
				Sfx.play(&"transform", self)
			var m := _move_from_key(String(d.move))
			if m.is_empty():
				return
			_start_attack(m)
			model.rotation.y = d.yaw
		&"roll":
			net_move = d.dir
			_start_roll()
		&"backstep":
			model.rotation.y = d.yaw
			_start_backstep()
		&"quickstep":
			model.rotation.y = d.yaw
			_start_quickstep(d.dir)
		&"shoot":
			_start_shoot()
			model.rotation.y = d.yaw
		&"transform":
			_start_transform()
		&"drink":
			_start_drink()
		&"critical":
			var t := get_parent().get_node_or_null(String(d.target)) as Node3D
			if t:
				_start_critical(t, false)
		&"stagger":
			_knockback = d.knock
			model.rotation.y = d.yaw
			_stagger(d.len, d.anim)
		&"hurt":
			Sfx.play(&"player_hurt", self)
			if d.heavy:
				Sfx.play(&"knockdown", self, -2.0)
			Fx.burst(get_tree().current_scene, global_position + Vector3(0, 1.2, 0) - d.away * 0.2, &"blood", d.away + Vector3.UP)
		&"die":
			_die()


## Ease a replica toward where its owner says it is (and snap if it's far off), and catch up
## with an ending it missed.
func _net_correct(delta: float) -> void:
	if not _net_has:
		return
	_net_age += delta
	var want := _net_pos + _net_vel * minf(_net_age, 0.25)
	var err := want - global_position
	if err.length() > 2.5:
		global_position = want
		reset_physics_interpolation()
	else:
		global_position += err * minf(1.0, 12.0 * delta)
	if state == State.MOVE:
		model.rotation.y = lerp_angle(model.rotation.y, _net_yaw, minf(1.0, 12.0 * delta))
	if _net_state == State.MOVE and state != State.MOVE and state != State.DEAD:
		_net_off_for += delta
		if _net_off_for > 0.5:
			_net_off_for = 0.0
			sword_hitbox.active = false
			_enter(State.MOVE)
	else:
		_net_off_for = 0.0
	if _net_state == State.DEAD and state != State.DEAD:
		_die()


## Online, each knight's cape takes its slot's colour.
func set_cloth_colour(c: Color) -> void:
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var base: Material = mi.mesh.surface_get_material(i)
			var m := mi.get_surface_override_material(i) as StandardMaterial3D
			if base and m and base.resource_name == "Cloth":
				m.vertex_color_use_as_albedo = false
				m.albedo_color = c


## A name over a teammate's head, in their colour; seen through walls so you can find them.
func show_name_tag(text: String, c: Color) -> void:
	var tag := Label3D.new()
	tag.name = "NameTag"
	tag.text = text
	tag.position = Vector3(0, 2.2, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = true
	tag.pixel_size = 0.0016
	tag.font_size = 30
	tag.outline_size = 8
	tag.modulate = c.lightened(0.45)
	add_child(tag)


## Marked for execution, or not: the damage it takes, and a slowly turning red ring over its head.
func set_marked(on: bool, mult := 1.5) -> void:
	marked = on
	damage_taken_mult = mult if on else 1.0
	if on and _mark_sigil == null:
		_mark_sigil = MeshInstance3D.new()
		_mark_sigil.name = "MarkSigil"
		var ring := TorusMesh.new()
		ring.inner_radius = 0.22
		ring.outer_radius = 0.27
		ring.rings = 24
		ring.ring_segments = 6
		_mark_sigil.mesh = ring
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1.0, 0.12, 0.08)
		m.no_depth_test = true
		_mark_sigil.material_override = m
		_mark_sigil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mark_sigil.position = Vector3(0, 2.35, 0)
		add_child(_mark_sigil)
		var spin := _mark_sigil.create_tween().set_loops()
		spin.tween_property(_mark_sigil, "rotation:y", TAU, 2.0).from(0.0)
	if _mark_sigil:
		_mark_sigil.visible = on
	marked_changed.emit(on)
