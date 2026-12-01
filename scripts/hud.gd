extends CanvasLayer
## Health (with rally in orange) and stamina top-left, flasks and weapon below them, the
## boss bar along the bottom (with a running damage count), the lock-on reticle, the boss's
## title card when it wakes, a red vignette when you're hurt or low, and the death /
## victory banners.
## The menus are in menus.gd.

signal retry_ready

@export var player: Player
@export var camera_rig: CameraRig
## The boss this fight is against (a Golem or a Hunter); main.gd calls bind_boss().
var boss: Node3D

var hp_bar: StatBar
var st_bar: StatBar
var boss_box: Control
var boss_bar: StatBar
var boss_label: Label
var banner: ColorRect
var banner_label: Label
var prompt: Label
var reticle: Control
var flask_label: Label
var bullets_label: Label
var blood_bar: StatBar
var skill_label: Label
var buff_label: Label
var mark_label: Label  ## "Marked for execution": the Executioner has picked this knight
var weapon_label: Label
var _serif: SystemFont
## Only the first ending gets a banner (a Moonlight Wave can still fell the boss after you die).
var _outcome_shown := false
var vignette: TextureRect
var boss_title: Label
var boss_damage: Label
var _clock := 0.0
var _hurt_flash := 0.0
var _player_hp := 0.0
var _boss_hp := 0.0
var _boss_max := 0.0
var _boss_dealt := 0.0
var _boss_dealt_left := 0.0
## Online: each teammate's name and health, under your own readouts.
var _team := {}  # knight -> {"label": Label, "bar": StatBar}
var _team_box: VBoxContainer
var waiting: Label
var watching: Label


func _ready() -> void:
	_serif = UiStyle.serif()

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# a red edge that pulses when you're low and flashes when you're hit (behind everything else)
	vignette = TextureRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	var g := Gradient.new()
	g.set_color(0, Color(0.45, 0.0, 0.0, 0.0))
	g.add_point(0.5, Color(0.45, 0.0, 0.0, 0.0))
	g.set_color(g.get_point_count() - 1, Color(0.55, 0.0, 0.02, 1.0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.2, 0.5)
	vignette.texture = tex
	vignette.modulate.a = 0.0
	root.add_child(vignette)

	reticle = Control.new()
	reticle.set_anchors_preset(Control.PRESET_FULL_RECT)
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reticle.draw.connect(_draw_reticle)
	root.add_child(reticle)

	hp_bar = StatBar.new()
	hp_bar.position = Vector2(36, 32)
	hp_bar.size = Vector2(player.max_health * 3.4, 14)
	root.add_child(hp_bar)
	st_bar = StatBar.new()
	st_bar.fill = Color(0.24, 0.55, 0.26)
	st_bar.position = Vector2(36, 52)
	st_bar.size = Vector2(player.max_stamina * 2.8, 10)
	root.add_child(st_bar)
	blood_bar = StatBar.new()
	blood_bar.fill = Color(0.62, 0.05, 0.12)
	blood_bar.trail_color = Color(0.62, 0.05, 0.12)
	blood_bar.position = Vector2(36, 67)
	blood_bar.size = Vector2(player.max_blood * 2.2, 7)
	root.add_child(blood_bar)
	blood_bar.set_values(player.blood, player.max_blood)
	flask_label = _label("", 20, Color(1.0, 0.72, 0.36))
	flask_label.position = Vector2(36, 80)
	root.add_child(flask_label)
	_set_flasks(player.flasks)
	bullets_label = _label("", 18, Color(0.82, 0.84, 0.88))
	bullets_label.position = Vector2(220, 82)
	root.add_child(bullets_label)
	weapon_label = _label("", 18, Color(0.9, 0.86, 0.78), _serif)
	weapon_label.position = Vector2(36, 106)
	root.add_child(weapon_label)
	skill_label = _label("", 15, Color(0.85, 0.82, 0.75, 0.8))
	skill_label.position = Vector2(36, 130)
	root.add_child(skill_label)
	buff_label = _label("", 16, Color(1.0, 0.62, 0.3))
	buff_label.position = Vector2(36, 152)
	root.add_child(buff_label)
	_set_weapon(player.weapon, player.form)
	hp_bar.set_values(player.health, player.max_health)
	st_bar.set_values(player.stamina, player.max_stamina)

	boss_box = Control.new()
	boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_box.visible = false
	root.add_child(boss_box)
	boss_label = _label("", 24, Color(0.93, 0.89, 0.8), _serif)
	boss_box.add_child(boss_label)
	boss_bar = StatBar.new()
	boss_bar.fill = Color(0.55, 0.08, 0.06)
	boss_box.add_child(boss_bar)
	# the damage of the current run of hits, souls-style, by the boss's name
	boss_damage = _label("", 20, Color(1.0, 0.82, 0.55))
	boss_damage.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	boss_box.add_child(boss_damage)
	boss_title = _label("", 60, Color(0.95, 0.9, 0.8), _serif)
	boss_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boss_title.modulate.a = 0.0
	root.add_child(boss_title)

	banner = ColorRect.new()
	banner.color = Color(0, 0, 0, 0.6)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.visible = false
	root.add_child(banner)
	banner_label = _label("", 96, Color(0.7, 0.08, 0.06), _serif)
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.add_child(banner_label)
	prompt = _label("Attack or roll to try again  ·  Pause for the menu", 20, Color(0.85, 0.82, 0.75))
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.visible = false
	root.add_child(prompt)

	_team_box = VBoxContainer.new()
	_team_box.position = Vector2(36, 180)
	_team_box.add_theme_constant_override("separation", 4)
	_team_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_team_box)
	waiting = _label("Waiting for everyone to arrive...", 26, Color(0.95, 0.9, 0.8), _serif)
	waiting.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	waiting.visible = false
	root.add_child(waiting)
	watching = _label("", 18, Color(0.85, 0.82, 0.75, 0.85))
	watching.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	watching.visible = false
	root.add_child(watching)
	mark_label = _label("Marked for execution", 26, Color(1.0, 0.22, 0.16), _serif)
	mark_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark_label.visible = false
	root.add_child(mark_label)


	player.health_changed.connect(hp_bar.set_values)
	_player_hp = player.health
	player.health_changed.connect(func(v: float, _m: float) -> void:
		if v < _player_hp:
			_hurt_flash = 0.5
		_player_hp = v)
	player.stamina_changed.connect(st_bar.set_values)
	player.flasks_changed.connect(_set_flasks)
	player.rally_changed.connect(hp_bar.set_extra)
	player.weapon_changed.connect(_set_weapon)
	player.bullets_changed.connect(func(_c: int) -> void: _update_bullets())
	player.blood_changed.connect(func(v: float, m: float) -> void:
		blood_bar.set_values(v, m)
		_update_skill())
	player.buff_changed.connect(func(n: String, left: float) -> void:
		buff_label.text = "%s  %ds" % [n, ceili(left)] if left > 0.0 else "")
	player.refused.connect(_on_refused)
	player.marked_changed.connect(func(on: bool) -> void: mark_label.visible = on)
	get_viewport().size_changed.connect(_layout)
	_layout()


## Show this boss's name and health, and follow its signals (health_changed, awakened, died,
## phase_changed: the Golem and the Hunter both have them).
func bind_boss(b: Node3D) -> void:
	boss = b
	boss_label.text = b.display_name
	boss_label.add_theme_color_override("font_color", Color(0.93, 0.89, 0.8))  # a rush's next boss starts in phase one colours
	boss_bar.fill = Color(0.55, 0.08, 0.06)
	boss_box.visible = false
	boss_bar.set_values(b.health, b.max_health)
	b.health_changed.connect(boss_bar.set_values)
	_boss_hp = b.health
	_boss_max = b.max_health
	b.health_changed.connect(_on_boss_health)
	b.awakened.connect(_on_boss_awake)
	b.phase_changed.connect(_on_boss_phase)


## Online: a name and a health bar for each teammate (everyone but `player`).
func bind_party(knights: Array[Player]) -> void:
	for k in knights:
		if k == player or _team.has(k):
			continue
		var id := String(k.name).trim_prefix("Knight_").to_int()
		var colour: Color = Net.SLOT_COLOURS[Net.slot_of(id) % Net.SLOT_COLOURS.size()].lightened(0.5)
		var l := _label(Net.name_of(id), 15, colour)
		_team_box.add_child(l)
		var bar := StatBar.new()
		bar.custom_minimum_size = Vector2(180, 8)
		bar.set_values(k.health, k.max_health)
		_team_box.add_child(bar)
		k.health_changed.connect(bar.set_values)
		var name_line := func() -> void:
			l.text = Net.name_of(id) + ("  (fallen)" if not k.is_alive() else "  (marked: stagger the boss)" if k.marked else "")
		k.died.connect(name_line)
		k.marked_changed.connect(func(_on: bool) -> void: name_line.call())
		_team[k] = {"label": l, "bar": bar}


func unbind_knight(k: Player) -> void:
	if _team.has(k):
		_team[k].label.queue_free()
		_team[k].bar.queue_free()
		_team.erase(k)


func show_waiting(on: bool) -> void:
	waiting.visible = on


## What the end-of-fight prompt says (online, only the host can start again).
func set_prompt(text: String) -> void:
	prompt.text = text


func _label(text: String, size: int, color: Color, font: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	if font:
		l.add_theme_font_override("font", font)
	return l


func _set_flasks(count: int) -> void:
	flask_label.text = "Flask  " + "●".repeat(count) + "○".repeat(maxi(player.max_flasks - count, 0))


func _set_weapon(weapon: StringName, form: StringName) -> void:
	if weapon == &"":
		return
	var f: Dictionary = WeaponData.FORMS[form]
	weapon_label.text = f.name + ("  ·  two-handed" if f.two_handed else ("  ·  dual" if f.has("offhand") else ""))
	blood_bar.mark = WeaponData.SKILLS[form].blood
	blood_bar.queue_redraw()
	_update_skill()
	_update_bullets()


func _update_skill() -> void:
	if player.weapon == &"":
		return
	var s: Dictionary = player.skill_data()
	var ready: bool = player.blood >= s.blood
	skill_label.text = "Skill: %s  ·  %d blood" % [s.name, int(s.blood)]
	skill_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4) if ready else Color(0.85, 0.82, 0.75, 0.6))


func _update_bullets() -> void:
	if player.weapon == &"":
		return
	if player.gun_away():
		bullets_label.text = "Gun holstered"
		bullets_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.62, 0.7))
	else:
		bullets_label.text = "Bullets  %d" % player.bullets
		bullets_label.add_theme_color_override("font_color", Color(0.82, 0.84, 0.88))


## A press that couldn't happen: flash the readout that says why.
func _on_refused(reason: StringName) -> void:
	var c: CanvasItem
	match reason:
		&"blood":
			c = blood_bar
		&"bullets", &"gun_holstered":
			c = bullets_label
		&"flasks":
			c = flask_label
		_:
			return
	Sfx.play(&"ui_back", null, -14.0, 0.0)
	var t := c.create_tween()
	c.modulate = Color(1.0, 0.35, 0.3)
	t.tween_property(c, "modulate", Color.WHITE, 0.35)


func _layout() -> void:
	var vp := get_viewport().get_visible_rect().size
	var w := minf(960.0, vp.x - 120.0)
	boss_box.position = Vector2((vp.x - w) * 0.5, vp.y - 110.0)
	boss_box.size = Vector2(w, 60)
	boss_label.position = Vector2(0, 0)
	boss_bar.position = Vector2(0, 38)
	boss_bar.size = Vector2(w, 12)
	banner.position = Vector2(0, vp.y * 0.5 - 90.0)
	banner.size = Vector2(vp.x, 180)
	banner_label.position = Vector2.ZERO
	banner_label.size = banner.size
	prompt.position = Vector2(0, vp.y * 0.5 + 110.0)
	prompt.size = Vector2(vp.x, 30)
	boss_damage.position = Vector2(w - 200.0, 6)
	boss_damage.size = Vector2(200, 26)
	boss_title.position = Vector2(0, vp.y * 0.3)
	boss_title.size = Vector2(vp.x, 80)
	waiting.position = Vector2(0, vp.y * 0.42)
	waiting.size = Vector2(vp.x, 40)
	watching.position = Vector2(0, vp.y - 150.0)
	watching.size = Vector2(vp.x, 26)
	mark_label.position = Vector2(0, 60)
	mark_label.size = Vector2(vp.x, 36)


func _process(delta: float) -> void:
	reticle.queue_redraw()
	_clock += delta
	# fallen while teammates fight on: say whose eyes you're watching through
	var watched: Node3D = camera_rig.player if camera_rig else null
	watching.visible = watched != null and watched != player and not _outcome_shown
	if watching.visible:
		watching.text = "You have fallen. Watching " + Net.name_of(String(watched.name).trim_prefix("Knight_").to_int())
	# low on health: a slow red pulse at the edges; a hit: a quick flash
	var frac := player.health / maxf(player.max_health, 1.0)
	var low := clampf((0.4 - frac) / 0.25, 0.0, 1.0) if player.is_alive() else 0.0  # full strength at 15%
	_hurt_flash = maxf(_hurt_flash - delta * 1.6, 0.0)
	vignette.modulate.a = maxf(low * (0.6 + 0.2 * sin(_clock * 5.0)), _hurt_flash)
	if mark_label.visible:
		mark_label.modulate.a = 0.65 + 0.35 * sin(_clock * 6.0)
	if _boss_dealt_left > 0.0:
		_boss_dealt_left -= delta
		if _boss_dealt_left <= 0.0:
			var t := boss_damage.create_tween()
			t.tween_property(boss_damage, "modulate:a", 0.0, 0.4)
			_boss_dealt = 0.0


## Adds a hit to the running count by the boss's name; it fades after a pause in the hits.
func _on_boss_health(value: float, max_value: float) -> void:
	# a change of maximum (scaling to the party) isn't damage
	if value < _boss_hp and is_equal_approx(max_value, _boss_max):
		_boss_dealt += _boss_hp - value
		_boss_dealt_left = 1.6
		boss_damage.text = "%d" % roundi(_boss_dealt)
		boss_damage.modulate.a = 1.0
	_boss_hp = value
	_boss_max = max_value


func _draw_reticle() -> void:
	if player.lock_target == null or camera_rig == null:
		return
	var cam := camera_rig.camera
	var p: Vector3 = player.lock_target.get_lock_point()
	if cam.is_position_behind(p):
		return
	var s := cam.unproject_position(p)
	reticle.draw_circle(s, 5.0, Color(1, 1, 1, 0.9))
	reticle.draw_arc(s, 11.0, 0.0, TAU, 32, Color(1.0, 0.85, 0.6, 0.75), 2.0)


func _on_boss_awake() -> void:
	boss_box.visible = true
	boss_box.modulate.a = 0.0
	create_tween().tween_property(boss_box, "modulate:a", 1.0, 0.8)
	_layout()
	# its name across the screen for a moment, as the fight begins
	boss_title.text = boss.display_name if boss else ""
	var t := create_tween()
	t.tween_property(boss_title, "modulate:a", 1.0, 0.7)
	t.tween_interval(1.4)
	t.tween_property(boss_title, "modulate:a", 0.0, 1.0)


func _on_boss_phase(_phase: int) -> void:
	boss_bar.fill = Color(0.85, 0.22, 0.04)
	boss_bar.queue_redraw()
	boss_label.add_theme_color_override("font_color", Color(1.0, 0.7, 0.45))


## The fight is over (main.gd decides when): the defeat or victory banner.
func show_outcome(victory: bool) -> void:
	if victory:
		_on_boss_died()
	else:
		_on_player_died()


func _on_player_died() -> void:
	_banner("YOU DIED", Color(0.72, 0.08, 0.06), 1.0, &"you_died")


func _on_boss_died() -> void:
	_banner("GREAT ENEMY FELLED", Color(0.92, 0.78, 0.42), 1.4, &"victory")


## Between the bosses of a rush: the banner comes and goes, and the fight carries on.
func show_interlude(text: String, sub: String) -> void:
	Sfx.play(&"victory", null, -6.0, 0.0)
	banner_label.text = text + "\n" + sub
	banner_label.add_theme_color_override("font_color", Color(0.92, 0.78, 0.42))
	banner.visible = true
	banner.modulate.a = 0.0
	var t := create_tween()
	t.tween_property(banner, "modulate:a", 1.0, 0.8)
	t.tween_interval(1.8)
	t.tween_property(banner, "modulate:a", 0.0, 0.8)
	t.tween_callback(func() -> void:
		if not _outcome_shown:
			banner.visible = false)


## A tween rather than awaited timers: it pauses with the game and dies with the scene,
## so restarting from the pause menu mid-banner can't resume it on a freed HUD.
func _banner(text: String, color: Color, delay: float, sound: StringName) -> void:
	if _outcome_shown:
		return
	_outcome_shown = true
	var t := create_tween()
	t.tween_interval(delay)
	t.tween_callback(func() -> void:
		Sfx.play(sound, null, -2.0, 0.0)
		banner_label.text = text
		banner_label.add_theme_color_override("font_color", color)
		banner.visible = true
		banner.modulate.a = 0.0)
	t.tween_property(banner, "modulate:a", 1.0, 1.4)
	t.tween_interval(0.8)
	t.tween_callback(func() -> void:
		prompt.visible = true
		retry_ready.emit())
