extends CanvasLayer
## Every menu screen: title, boss select, loadout (weapon picker), online (host or join),
## the co-op lobby, pause, settings and controls.
## Works with mouse, keyboard and gamepad (focus moves with the arrows / D-pad / W-S,
## Enter / Space / A confirms, Esc / B goes back). Keeps running while the game is paused.
## main.gd listens to the signals and drives the flow.

signal start_pressed
signal boss_chosen(index: int)
signal loadout_chosen(index: int)
signal resume_pressed
signal restart_pressed
signal quit_to_title_pressed
## Back from the boss select when it was opened straight after a fight (no title behind it).
signal title_requested
signal online_pressed
signal host_requested(knight_name: String, port: int)
signal join_requested(knight_name: String, address: String, port: int)
signal relay_host_requested(knight_name: String)
signal relay_join_requested(knight_name: String, room_code: String)
signal lobby_weapon_pressed
signal lobby_boss_pressed
signal lobby_mode_pressed
signal lobby_start_pressed
signal lobby_leave_pressed

const INK := Color(0.9, 0.86, 0.78)
const GOLD := Color(0.88, 0.7, 0.4)

var _serif := UiStyle.serif()
var _screens := {}
var _current := &""
var _history: Array[StringName] = []
var _loadout_buttons: Array[Button] = []
var _boss_buttons: Array[Button] = []
var _notice: Label
## The title screen's version line and its update button (driven by the Updater autoload).
var _version_label: Label
var _update_button: Button
var _name_edit: LineEdit
var _address_edit: LineEdit
var _port_edit: LineEdit
var _code_edit: LineEdit
var _online_status: Label
var _lobby_status: Label
var _lobby_code: Label
var _lobby_list: VBoxContainer
var _lobby_weapon: Button
var _lobby_boss: Button
var _lobby_mode: Button
var _mode_button: Button
var _lobby_start: Button
var _restart_button: Button
var _back_allowed := {}


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_title()
	_build_boss_select()
	_build_loadout()
	_build_pause()
	_build_settings()
	_build_controls()
	_build_online()
	_build_lobby()
	hide_all()


# ------------------------------------------------------------------ navigation

func show_screen(screen: StringName, remember := true) -> void:
	if remember and _current != &"" and _current != screen:
		_history.append(_current)
	for k in _screens:
		_screens[k].visible = k == screen
	if _current != screen:
		# a short fade in as each screen opens
		var s: Control = _screens[screen]
		s.modulate.a = 0.0
		s.create_tween().tween_property(s, "modulate:a", 1.0, 0.14)
	_current = screen
	var focus := _first_focus(_screens[screen])
	if focus:
		focus.grab_focus()


func hide_all() -> void:
	for k in _screens:
		_screens[k].visible = false
	_current = &""
	_history.clear()


func is_open() -> bool:
	return _current != &""


func current() -> StringName:
	return _current


func back() -> void:
	if _current == &"" or not _back_allowed.get(_current, false):
		return
	Sfx.play(&"ui_back")
	if _current == &"pause":
		resume_pressed.emit()
		return
	if _current == &"lobby":
		lobby_leave_pressed.emit()
		return
	if _history.is_empty():
		# a retry (or a new boss) opens the loadout with nothing behind it: back goes to the
		# boss select, and from there to the title
		if _current == &"loadout":
			show_boss_select(BossData.index_of(Game.boss_id), false)
		elif _current == &"boss_select":
			title_requested.emit()
		return
	show_screen(_history.pop_back(), false)


func show_title() -> void:
	_history.clear()
	show_screen(&"title", false)


func show_boss_select(selected: int, remember := true) -> void:
	for i in _boss_buttons.size():
		_boss_buttons[i].text = _boss_text(i)
	show_screen(&"boss_select", remember)
	_boss_buttons[clampi(selected, 0, _boss_buttons.size() - 1)].grab_focus()


func show_loadout(selected: int) -> void:
	show_screen(&"loadout")
	_loadout_buttons[clampi(selected, 0, _loadout_buttons.size() - 1)].grab_focus()


## Online, only the host can restart (for everyone), and quitting to the title leaves the session.
func show_pause(online := false, host := false) -> void:
	_restart_button.visible = not online or host
	_restart_button.text = "Restart fight for everyone" if online else "Restart fight"
	_history.clear()
	show_screen(&"pause", false)


## A message on the title screen (why an online session ended), fading after a few seconds.
func show_notice(text: String) -> void:
	_notice.text = text
	_notice.modulate.a = 1.0
	var t := _notice.create_tween()
	t.tween_interval(5.0)
	t.tween_property(_notice, "modulate:a", 0.0, 1.0)


func show_online() -> void:
	_online_status.text = ""
	show_screen(&"online", _current == &"title")


func set_online_status(text: String) -> void:
	_online_status.text = text


## The lobby, filled in from Net: everyone's name and weapon, the boss, and (for the host) Start.
func show_lobby() -> void:
	refresh_lobby()
	if _current != &"lobby":
		show_screen(&"lobby", false)
		_history = [&"title"]


func refresh_lobby() -> void:
	for c in _lobby_list.get_children():
		c.queue_free()
	var ids := Net.roster.keys()
	ids.sort()
	for id in ids:
		var r: Dictionary = Net.roster[id]
		var w: Dictionary = WeaponData.WEAPONS[WeaponData.ORDER[clampi(int(r.weapon), 0, WeaponData.ORDER.size() - 1)]]
		var you := "  (you)" if id == Net.my_id() else ""
		var host := "  · host" if id == 1 else ""
		var l := _text("%s%s%s   —   %s" % [r.name, you, host, w.name], 19, Net.SLOT_COLOURS[int(r.slot) % 4].lightened(0.5))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_lobby_list.add_child(l)
	var mine: Dictionary = Net.roster.get(Net.my_id(), {"weapon": Game.weapon_index})
	_lobby_weapon.text = "Weapon: " + WeaponData.WEAPONS[WeaponData.ORDER[clampi(int(mine.weapon), 0, WeaponData.ORDER.size() - 1)]].name
	_lobby_boss.text = "Boss: " + BossData.BOSSES[Net.boss_id].name
	_lobby_boss.disabled = not Net.is_host()
	_lobby_mode.text = "Mode: " + BossData.MODES[Net.mode].name
	_lobby_mode.disabled = not Net.is_host()
	_lobby_start.visible = Net.is_host()
	_lobby_code.visible = Net.relay_code != ""
	_lobby_code.text = Net.relay_code
	if Net.relay_code != "":
		_lobby_status.text = "The room code: friends choose Online co-op and join with it." if Net.is_host() \
			else "Waiting for the host to start the fight."
	else:
		_lobby_status.text = ("Hosting on port %d. Friends join with this computer's IP address." % Net.PORT) if Net.is_host() \
			else "Connected. Waiting for the host to start the fight."


func _unhandled_input(event: InputEvent) -> void:
	if _current == &"":
		return
	if event.is_action_pressed("ui_cancel") or (event.is_action_pressed("pause") and _current == &"pause"):
		back()
		get_viewport().set_input_as_handled()
		return
	if _current in [&"loadout", &"boss_select"] and event is InputEventKey and event.pressed and not event.echo:
		var n: int = event.physical_keycode - KEY_1
		var count := _loadout_buttons.size() if _current == &"loadout" else _boss_buttons.size()
		if n >= 0 and n < count:
			if _current == &"loadout":
				_choose_weapon(n)
			else:
				_choose_boss(n)
			get_viewport().set_input_as_handled()
			return
	# W / S (and the left stick) move through a menu too, not only the arrows and D-pad
	var dir := 0
	if event.is_action_pressed("move_back"):
		dir = 1
	elif event.is_action_pressed("move_forward"):
		dir = -1
	if dir != 0:
		var owner_ := get_viewport().gui_get_focus_owner()
		if owner_:
			var next := owner_.find_valid_focus_neighbor(SIDE_BOTTOM if dir > 0 else SIDE_TOP)
			if next:
				next.grab_focus()
				get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ building blocks

func _screen(screen_name: StringName, dim := 0.72, can_go_back := true) -> VBoxContainer:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.025, 0.025, dim)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(center)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	center.add_child(col)
	_screens[screen_name] = bg
	_back_allowed[screen_name] = can_go_back
	return col


func _title(text: String, size := 44) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", _serif)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", INK)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_y", 3)
	return l


## A gold rule with a diamond at its middle, under a screen's title.
func _divider(width := 320.0) -> Control:
	var d := Control.new()
	d.custom_minimum_size = Vector2(width, 14)
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	d.draw.connect(func() -> void:
		var mid := d.size * 0.5
		var half := minf(width, d.size.x) * 0.5
		d.draw_line(mid - Vector2(half, 0), mid - Vector2(9, 0), Color(GOLD, 0.0), 1.5)
		d.draw_line(mid - Vector2(half * 0.6, 0), mid - Vector2(9, 0), Color(GOLD, 0.7), 1.5)
		d.draw_line(mid + Vector2(9, 0), mid + Vector2(half * 0.6, 0), Color(GOLD, 0.7), 1.5)
		d.draw_colored_polygon(PackedVector2Array([mid + Vector2(0, -5), mid + Vector2(5, 0), mid + Vector2(0, 5), mid + Vector2(-5, 0)]), GOLD))
	return d


func _text(text: String, size := 16, color := Color(0.85, 0.82, 0.75, 0.75)) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _style(c: Control) -> void:
	for state_name in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.12, 0.1, 0.09, 0.95) if state_name == "normal" else Color(0.22, 0.17, 0.12, 0.98)
		sb.border_color = GOLD if state_name in ["focus", "hover"] else Color(0.4, 0.35, 0.3)
		sb.set_border_width_all(2)
		sb.set_content_margin_all(10)
		c.add_theme_stylebox_override(state_name, sb)
	c.add_theme_color_override("font_color", Color(0.85, 0.82, 0.75))
	c.add_theme_color_override("font_focus_color", Color(1.0, 0.92, 0.75))
	c.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.75))
	c.focus_entered.connect(func() -> void: Sfx.play(&"ui_move", null, -6.0, 0.0))


func _button(parent: Control, text: String, action: Callable, width := 360) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 48)
	b.add_theme_font_size_override("font_size", 20)
	_style(b)
	b.pressed.connect(func() -> void:
		Sfx.play(&"ui_select")
		action.call())
	parent.add_child(b)
	return b


func _first_focus(root: Node) -> Control:
	for c in root.find_children("*", "", true, false):
		if c is Control and c.focus_mode == Control.FOCUS_ALL and c.is_visible_in_tree():
			return c
	return null


# ------------------------------------------------------------------ screens

func _build_title() -> void:
	var col := _screen(&"title", 0.35, false)
	col.add_theme_constant_override("separation", 14)
	col.add_child(_title("Darkbloodsouls Ring", 64))
	col.add_child(_divider())
	col.add_child(_text("A soulslike boss fight", 22, GOLD))
	col.add_child(_text(" ", 10))
	_button(col, "Fight", func() -> void: start_pressed.emit())
	_button(col, "Online co-op", func() -> void: online_pressed.emit())
	_button(col, "Settings", func() -> void: show_screen(&"settings"))
	_button(col, "Controls", func() -> void: show_screen(&"controls"))
	_button(col, "Quit", func() -> void: get_tree().quit())
	_notice = _text("", 18, Color(1.0, 0.7, 0.5))
	col.add_child(_notice)
	_update_button = _button(col, "", _on_update_pressed)
	_update_button.visible = false
	_version_label = _text("", 15)
	col.add_child(_version_label)
	Updater.state_changed.connect(_show_update_state)
	_show_update_state()


## The version under the title-screen buttons, and what the updater has found.
func _show_update_state() -> void:
	var v: String = Updater.current_version()
	var here := ("v" + v) if Updater.is_release() else "development build"
	var newer := "v" + str(Updater.latest.get("version", ""))
	_update_button.visible = Updater.status in [Updater.Status.AVAILABLE, Updater.Status.NEEDS_DOWNLOAD]
	match Updater.status:
		Updater.Status.CHECKING:
			_version_label.text = here + "  ·  checking for updates..."
		Updater.Status.UP_TO_DATE:
			_version_label.text = here + "  ·  up to date"
		Updater.Status.AVAILABLE:
			_version_label.text = here + "  ·  %s is out" % newer
			_update_button.text = "Update to " + newer
		Updater.Status.NEEDS_DOWNLOAD:
			_version_label.text = here + "  ·  %s needs a fresh download (a new engine)" % newer
			_update_button.text = "Get " + newer
		Updater.Status.DOWNLOADING:
			_version_label.text = "Downloading %s...  %d%%" % [newer, roundi(Updater.progress * 100.0)]
		Updater.Status.RESTARTING:
			_version_label.text = "Restarting on %s..." % newer
		Updater.Status.FAILED:
			_version_label.text = here + "  ·  " + Updater.message
		_:
			_version_label.text = here


func _on_update_pressed() -> void:
	if Updater.status == Updater.Status.NEEDS_DOWNLOAD:
		Updater.open_releases_page()
	else:
		Updater.download()

func _build_loadout() -> void:
	var col := _screen(&"loadout", 0.78)
	col.custom_minimum_size = Vector2(660, 0)
	col.add_child(_title("Choose your weapon", 40))
	col.add_child(_divider())
	for i in WeaponData.ORDER.size():
		var w: Dictionary = WeaponData.WEAPONS[WeaponData.ORDER[i]]
		var forms: Array = w.forms
		var b := Button.new()
		b.text = "%d   %s\n      %s  ⇄  %s\n      %s" % [i + 1, w.name, WeaponData.FORMS[forms[0]].name,
			WeaponData.FORMS[forms[1]].name, w.blurb]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(660, 96)
		b.add_theme_font_size_override("font_size", 17)
		_style(b)
		b.pressed.connect(_choose_weapon.bind(i))
		col.add_child(b)
		_loadout_buttons.append(b)
	col.add_child(_text("W / S or arrows to choose  ·  Enter, Space or click to fight  ·  Esc back  ·  pad: D-pad, A, B", 15))


func _build_boss_select() -> void:
	var col := _screen(&"boss_select", 0.78)
	col.custom_minimum_size = Vector2(660, 0)
	col.add_child(_title("Choose your foe", 40))
	col.add_child(_divider())
	for i in BossData.ORDER.size() + 1:  # the bosses, then the boss rush
		var button := Button.new()
		button.text = _boss_text(i)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size = Vector2(660, 92)
		button.add_theme_font_size_override("font_size", 17)
		_style(button)
		button.pressed.connect(_choose_boss.bind(i))
		col.add_child(button)
		_boss_buttons.append(button)
	_mode_button = _button(col, "", cycle_mode, 660)
	_mode_button.text = _mode_text()
	_mode_button.add_theme_font_size_override("font_size", 16)
	_mode_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mode_button.custom_minimum_size = Vector2(660, 56)
	col.add_child(_text("W / S or arrows to choose  ·  Enter, Space or click to pick  ·  Esc back  ·  pad: D-pad, A, B", 15))


## The mode switch under the boss cards: Normal, Nightmare, Unhealing (Game.mode).
func cycle_mode() -> void:
	var i := (BossData.MODE_ORDER.find(Game.mode) + 1) % BossData.MODE_ORDER.size()
	Game.mode = BossData.MODE_ORDER[i]
	Sfx.play(&"ui_move")
	_mode_button.text = _mode_text()
	for k in _boss_buttons.size():
		_boss_buttons[k].text = _boss_text(k)


func _mode_text() -> String:
	var m: Dictionary = BossData.MODES[Game.mode]
	return "Mode:  %s   —   %s" % [m.name, m.blurb]


## A boss's card (or, after the bosses, the boss rush's): number, name, which modes you've felled
## it in, and its description.
func _boss_text(i: int) -> String:
	var rush := i >= BossData.ORDER.size()
	var id: StringName = &"rush" if rush else BossData.ORDER[i]
	var b: Dictionary = BossData.RUSH if rush else BossData.BOSSES[id]
	var done := []
	for m in BossData.MODE_ORDER:
		if Game.felled.has(BossData.felled_key(id, m)):
			done.append(String(BossData.MODES[m].name).to_lower())
	var mark := ("      — felled (%s)" % ", ".join(done)) if not done.is_empty() else ""
	return "%d   %s%s\n      %s" % [i + 1, b.name, mark, b.blurb]


func _choose_boss(index: int) -> void:
	if _current != &"boss_select":
		return
	Sfx.play(&"ui_select")
	boss_chosen.emit(index)


func _choose_weapon(index: int) -> void:
	if _current != &"loadout":
		return
	Sfx.play(&"ui_select")
	hide_all()
	loadout_chosen.emit(index)


func _build_pause() -> void:
	var col := _screen(&"pause", 0.6)
	col.add_child(_title("Paused", 48))
	col.add_child(_divider())
	_button(col, "Resume", func() -> void: resume_pressed.emit())
	_button(col, "Settings", func() -> void: show_screen(&"settings"))
	_button(col, "Controls", func() -> void: show_screen(&"controls"))
	_restart_button = _button(col, "Restart fight", func() -> void: restart_pressed.emit())
	_button(col, "Quit to title", func() -> void: quit_to_title_pressed.emit())
	_button(col, "Quit game", func() -> void: get_tree().quit())


func _build_settings() -> void:
	var col := _screen(&"settings", 0.8)
	col.custom_minimum_size = Vector2(560, 0)
	col.add_child(_title("Settings", 44))
	col.add_child(_divider())
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 12)
	col.add_child(grid)
	_slider(grid, "Mouse sensitivity", "mouse_sensitivity", 0.2, 3.0, 0.05)
	_slider(grid, "Stick sensitivity", "stick_sensitivity", 0.2, 3.0, 0.05)
	_check(grid, "Invert camera Y", "invert_y")
	_slider(grid, "Camera shake", "camera_shake", 0.0, 1.5, 0.05)
	_slider(grid, "Master volume", "master_volume", 0.0, 1.0, 0.02)
	_slider(grid, "Effects volume", "sfx_volume", 0.0, 1.0, 0.02)
	_slider(grid, "Music volume", "music_volume", 0.0, 1.0, 0.02)
	_check(grid, "Fullscreen", "fullscreen")
	_check(grid, "Check for updates", "check_updates")
	_button(col, "Back", back, 560)


func _slider(grid: GridContainer, label: String, key: String, lo: float, hi: float, step: float) -> void:
	var l := _text(label, 18, INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	grid.add_child(l)
	var row := HBoxContainer.new()
	var s := HSlider.new()
	s.name = "Setting_" + key
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = Game.settings[key]
	s.custom_minimum_size = Vector2(240, 32)
	s.focus_mode = Control.FOCUS_ALL
	_style(s)
	# volumes read as percentages, the rest as multipliers
	var fmt := func(v: float) -> String: return "%d%%" % roundi(v * 100.0) if key.ends_with("volume") else "%.2f×" % v
	var value := _text(fmt.call(s.value), 16, INK)
	value.custom_minimum_size = Vector2(64, 0)
	s.value_changed.connect(func(v: float) -> void:
		value.text = fmt.call(v)
		Game.set_setting(key, v))
	row.add_child(s)
	row.add_child(value)
	grid.add_child(row)


func _check(grid: GridContainer, label: String, key: String) -> void:
	var l := _text(label, 18, INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	grid.add_child(l)
	var c := CheckButton.new()
	c.name = "Setting_" + key
	c.button_pressed = Game.settings[key]
	c.text = "On" if c.button_pressed else "Off"  # the styled box hides the switch, so say it
	c.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	c.custom_minimum_size = Vector2(110, 36)
	c.add_theme_font_size_override("font_size", 16)
	_style(c)
	c.toggled.connect(func(on: bool) -> void:
		c.text = "On" if on else "Off"
		Sfx.play(&"ui_select")
		Game.set_setting(key, on))
	grid.add_child(c)


func _build_controls() -> void:
	var col := _screen(&"controls", 0.85)
	col.add_child(_title("Controls", 44))
	col.add_child(_divider())
	var rows := [
		["", "Keyboard + mouse", "Gamepad"],
		["Move", "WASD", "Left stick"],
		["Camera", "Mouse", "Right stick"],
		["Dodge (tap) / sprint (hold)", "Space", "B"],
		["Locked on: quickstep", "Space + direction", "B + direction"],
		["Backstep (not locked on)", "Space, no direction held", "B, no direction held"],
		["Light attack", "Left click", "RB"],
		["Heavy attack (hold to charge)", "Shift + left click", "RT"],
		["Transform weapon", "Right click or F", "LB"],
		["Shoot (parry)", "E", "LT"],
		["Weapon skill", "C", "Y"],
		["Drink from flask", "R", "X"],
		["Lock on", "Middle click or Q", "R3"],
		["Switch target", "Mouse wheel", "Flick right stick"],
		["Pause", "Esc", "Start"],
		["Show hitboxes", "F1", "Back"],
	]
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 32)
	grid.add_theme_constant_override("v_separation", 6)
	col.add_child(grid)
	for r in rows:
		for i in 3:
			var l := _text(r[i], 17, GOLD if r[0] == "" else (INK if i == 0 else Color(0.85, 0.82, 0.75)))
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			grid.add_child(l)
	col.add_child(_text("Transform mid-combo for a transform attack.  Shoot a foe in its windup to parry: the golem's sweeps and charge,\nthe Hunter's attacks and drinks. The Hunter can do the same to you.", 15))
	_button(col, "Back", back, 560)


func _build_online() -> void:
	var col := _screen(&"online", 0.8)
	col.custom_minimum_size = Vector2(620, 0)
	col.add_child(_title("Online co-op", 44))
	col.add_child(_divider())
	col.add_child(_text("Fight a boss with up to three friends. One of you hosts a room;\nthe others join it with its four-letter code.", 15))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 10)
	col.add_child(grid)
	_name_edit = _field(grid, "Your name", "Knight")
	_code_edit = _field(grid, "Room code", "")
	_code_edit.placeholder_text = "ABCD"
	_code_edit.max_length = 4
	_button(col, "Host a room", func() -> void: relay_host_requested.emit(_name_edit.text), 620)
	_button(col, "Join with the code", func() -> void: relay_join_requested.emit(_name_edit.text, _code_edit.text), 620)
	_online_status = _text("", 16, Color(1.0, 0.75, 0.5))
	col.add_child(_online_status)
	# without the relay: straight to the host's IP address (a LAN, a forwarded port, or a VPN)
	col.add_child(_text("Direct connection, without the relay: on the same network, or if the host forwards UDP port %d." % Net.PORT, 14))
	var direct := GridContainer.new()
	direct.columns = 2
	direct.add_theme_constant_override("h_separation", 20)
	direct.add_theme_constant_override("v_separation", 8)
	col.add_child(direct)
	_address_edit = _field(direct, "Host's address", "127.0.0.1")
	_port_edit = _field(direct, "Port", str(Net.PORT))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	_button(row, "Host directly", func() -> void:
		host_requested.emit(_name_edit.text, _port_edit.text.to_int() if _port_edit.text.is_valid_int() else Net.PORT), 304)
	_button(row, "Join directly", func() -> void:
		join_requested.emit(_name_edit.text, _address_edit.text.strip_edges(), _port_edit.text.to_int() if _port_edit.text.is_valid_int() else Net.PORT), 304)
	_button(col, "Back", back, 620)


func _field(grid: GridContainer, label: String, value: String) -> LineEdit:
	var l := _text(label, 18, INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	grid.add_child(l)
	var e := LineEdit.new()
	e.text = value
	e.custom_minimum_size = Vector2(320, 40)
	e.add_theme_font_size_override("font_size", 18)
	_style(e)
	grid.add_child(e)
	return e


func _build_lobby() -> void:
	var col := _screen(&"lobby", 0.8)
	col.custom_minimum_size = Vector2(620, 0)
	col.add_child(_title("Co-op lobby", 44))
	col.add_child(_divider())
	_lobby_code = _title("", 54)
	_lobby_code.add_theme_color_override("font_color", GOLD)
	col.add_child(_lobby_code)
	_lobby_status = _text("", 15)
	col.add_child(_lobby_status)
	_lobby_list = VBoxContainer.new()
	_lobby_list.add_theme_constant_override("separation", 6)
	_lobby_list.custom_minimum_size = Vector2(620, 130)
	col.add_child(_lobby_list)
	_lobby_weapon = _button(col, "Weapon", func() -> void: lobby_weapon_pressed.emit(), 620)
	_lobby_boss = _button(col, "Boss", func() -> void: lobby_boss_pressed.emit(), 620)
	_lobby_mode = _button(col, "Mode", func() -> void: lobby_mode_pressed.emit(), 620)
	_lobby_start = _button(col, "Start the fight", func() -> void: lobby_start_pressed.emit(), 620)
	_button(col, "Leave", func() -> void: lobby_leave_pressed.emit(), 620)
