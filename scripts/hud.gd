extends CanvasLayer
## Health (with rally in orange) and stamina top-left, flasks and weapon below them, the
## boss bar along the bottom, the lock-on reticle, the death / victory banners, and the
## loadout screen shown before each fight.

signal retry_ready
signal loadout_chosen(index: int)

@export var player: Player
@export var golem: Golem
@export var camera_rig: CameraRig
@export var boss_name := "The Mossbound Colossus"

var hp_bar: StatBar
var st_bar: StatBar
var boss_box: Control
var boss_bar: StatBar
var boss_label: Label
var banner: ColorRect
var banner_label: Label
var prompt: Label
var hints: Label
var reticle: Control
var flask_label: Label
var weapon_label: Label
var loadout: Control
var _loadout_buttons: Array[Button] = []
var _serif: SystemFont


func _ready() -> void:
	_serif = SystemFont.new()
	_serif.font_names = PackedStringArray(["Cinzel", "Trajan Pro", "Georgia", "Times New Roman", "serif"])

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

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
	flask_label = _label("", 20, Color(1.0, 0.72, 0.36))
	flask_label.position = Vector2(36, 70)
	root.add_child(flask_label)
	_set_flasks(player.flasks)
	weapon_label = _label("", 18, Color(0.9, 0.86, 0.78), _serif)
	weapon_label.position = Vector2(36, 96)
	root.add_child(weapon_label)
	_set_weapon(player.weapon, player.form)
	hp_bar.set_values(player.health, player.max_health)
	st_bar.set_values(player.stamina, player.max_stamina)

	boss_box = Control.new()
	boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_box.visible = false
	root.add_child(boss_box)
	boss_label = _label(boss_name, 24, Color(0.93, 0.89, 0.8), _serif)
	boss_box.add_child(boss_label)
	boss_bar = StatBar.new()
	boss_bar.fill = Color(0.55, 0.08, 0.06)
	boss_box.add_child(boss_bar)
	boss_bar.set_values(golem.health, golem.max_health)

	banner = ColorRect.new()
	banner.color = Color(0, 0, 0, 0.6)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.visible = false
	root.add_child(banner)
	banner_label = _label("", 96, Color(0.7, 0.08, 0.06), _serif)
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.add_child(banner_label)
	prompt = _label("Press attack or roll to try again", 20, Color(0.85, 0.82, 0.75))
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.visible = false
	root.add_child(prompt)

	hints = _label("WASD move  ·  Space roll / backstep (hold: sprint)  ·  LMB attack  ·  Shift+LMB heavy (hold to charge)  ·  RMB / F transform  ·  R flask  ·  MMB / Q lock on  ·  F1 hitboxes\n"
		+ "Pad: stick move  ·  B roll (hold: sprint)  ·  RB attack  ·  RT heavy  ·  LB transform  ·  X flask  ·  R3 lock on  ·  Back hitboxes", 14, Color(0.85, 0.82, 0.75, 0.6))
	root.add_child(hints)
	_build_loadout(root)

	player.health_changed.connect(hp_bar.set_values)
	player.stamina_changed.connect(st_bar.set_values)
	player.died.connect(_on_player_died)
	player.flasks_changed.connect(_set_flasks)
	player.rally_changed.connect(hp_bar.set_extra)
	player.weapon_changed.connect(_set_weapon)
	golem.health_changed.connect(boss_bar.set_values)
	golem.awakened.connect(_on_boss_awake)
	golem.died.connect(_on_boss_died)
	get_viewport().size_changed.connect(_layout)
	_layout()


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
	weapon_label.text = f.name + ("  ·  two-handed" if f.two_handed else "")


# ------------------------------------------------------------------ loadout screen

func _build_loadout(root: Control) -> void:
	loadout = ColorRect.new()
	loadout.color = Color(0.03, 0.025, 0.025, 0.78)
	loadout.set_anchors_preset(Control.PRESET_FULL_RECT)
	loadout.visible = false
	root.add_child(loadout)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	loadout.add_child(center)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	col.custom_minimum_size = Vector2(640, 0)
	center.add_child(col)
	var title := _label("Choose your weapon", 40, Color(0.93, 0.89, 0.8), _serif)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	for i in WeaponData.ORDER.size():
		var w: Dictionary = WeaponData.WEAPONS[WeaponData.ORDER[i]]
		var forms: Array = w.forms
		var b := Button.new()
		b.text = "%d   %s\n      %s  ⇄  %s\n      %s" % [i + 1, w.name, WeaponData.FORMS[forms[0]].name,
			WeaponData.FORMS[forms[1]].name, w.blurb]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(640, 96)
		b.add_theme_font_size_override("font_size", 17)
		for state_name in ["normal", "hover", "pressed", "focus"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.12, 0.1, 0.09, 0.95) if state_name == "normal" else Color(0.22, 0.17, 0.12, 0.98)
			sb.border_color = Color(0.85, 0.65, 0.35) if state_name in ["focus", "hover"] else Color(0.4, 0.35, 0.3)
			sb.set_border_width_all(2)
			sb.set_content_margin_all(12)
			b.add_theme_stylebox_override(state_name, sb)
		b.add_theme_color_override("font_color", Color(0.85, 0.82, 0.75))
		b.add_theme_color_override("font_focus_color", Color(1.0, 0.92, 0.75))
		b.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.75))
		b.pressed.connect(_choose.bind(i))
		col.add_child(b)
		_loadout_buttons.append(b)
	var help := _label("W / S or arrows to choose  ·  Enter, Space or click to fight  ·  pad: D-pad, A", 15,
		Color(0.85, 0.82, 0.75, 0.7))
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(help)


func show_loadout(selected: int) -> void:
	loadout.visible = true
	_loadout_buttons[clampi(selected, 0, _loadout_buttons.size() - 1)].grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not loadout.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var n: int = event.physical_keycode - KEY_1
		if n >= 0 and n < _loadout_buttons.size():
			_choose(n)
			get_viewport().set_input_as_handled()
			return
	var focused := _loadout_buttons.find(get_viewport().gui_get_focus_owner())
	if event.is_action_pressed("move_back") and focused >= 0:
		_loadout_buttons[(focused + 1) % _loadout_buttons.size()].grab_focus()
	elif event.is_action_pressed("move_forward") and focused >= 0:
		_loadout_buttons[(focused - 1 + _loadout_buttons.size()) % _loadout_buttons.size()].grab_focus()


func _choose(index: int) -> void:
	if not loadout.visible:
		return
	loadout.visible = false
	loadout_chosen.emit(index)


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
	hints.position = Vector2(36, vp.y - 160.0) if boss_box.visible else Vector2(36, vp.y - 64.0)


func _process(_delta: float) -> void:
	reticle.queue_redraw()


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


func _on_player_died() -> void:
	_banner("YOU DIED", Color(0.72, 0.08, 0.06), 1.0)


func _on_boss_died() -> void:
	_banner("GREAT ENEMY FELLED", Color(0.92, 0.78, 0.42), 1.4)


func _banner(text: String, color: Color, delay: float) -> void:
	await get_tree().create_timer(delay).timeout
	banner_label.text = text
	banner_label.add_theme_color_override("font_color", color)
	banner.visible = true
	banner.modulate.a = 0.0
	create_tween().tween_property(banner, "modulate:a", 1.0, 1.4)
	await get_tree().create_timer(2.2).timeout
	prompt.visible = true
	retry_ready.emit()
