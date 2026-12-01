extends Node
## Game-wide state (autoload "Game"): settings (saved to user://settings.cfg), the chosen
## weapon, whether the title screen has been seen, hit-stop, camera-shake requests and
## debug-box visibility.

signal shake_requested(strength: float)
signal debug_boxes_changed(visible: bool)
signal settings_changed

const SETTINGS_PATH := "user://settings.cfg"
const DEFAULTS := {
	"mouse_sensitivity": 1.0,   # multiplier
	"stick_sensitivity": 1.0,   # multiplier
	"invert_y": false,
	"master_volume": 0.8,       # 0..1
	"sfx_volume": 1.0,          # 0..1
	"music_volume": 0.6,        # 0..1
	"fullscreen": false,
	"camera_shake": 1.0,        # multiplier
	"check_updates": true,      # the title screen asks GitHub for a newer version (updater.gd)
}

var settings := DEFAULTS.duplicate()
var debug_boxes := false
## The weapon picked on the loadout screen (index into WeaponData.ORDER); survives retries.
var weapon_index := 0
## The boss picked on the boss select screen (a key of BossData.BOSSES); survives retries.
var boss_id := &"golem"
## Bosses beaten at least once (BossData.felled_key -> true), saved with the settings; the boss
## select marks them.
var felled := {}
## The fight mode (a key of BossData.MODES) and whether this is a boss rush; both survive retries.
var mode := &"normal"
var rush := false
## The knight this machine controls (shakes and sounds are judged from it).
var local_player: Node3D
## A message for the title screen after a reload (e.g. why an online session ended).
var notice := ""
## After the first fight starts, a retry goes straight to the loadout instead of the title.
var skip_title := false
var _hitstop_token := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_boxes"):
		debug_boxes = not debug_boxes
		debug_boxes_changed.emit(debug_boxes)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	var err := cfg.load(SETTINGS_PATH)
	if err == OK:
		for key in DEFAULTS:
			var v = cfg.get_value("settings", key, DEFAULTS[key])
			if typeof(v) == typeof(DEFAULTS[key]):
				settings[key] = v
			else:
				push_warning("Settings: ignoring %s = %s (expected a %s)" % [key, v, type_string(typeof(DEFAULTS[key]))])
		if cfg.has_section("felled"):
			for id in cfg.get_section_keys("felled"):
				felled[StringName(id)] = true
	elif err != ERR_FILE_NOT_FOUND:
		push_warning("Settings: couldn't read %s (%s); using defaults" % [SETTINGS_PATH, error_string(err)])
	apply_settings()


func save_settings() -> void:
	var cfg := ConfigFile.new()
	for key in settings:
		cfg.set_value("settings", key, settings[key])
	for id in felled:
		cfg.set_value("felled", String(id), true)
	var err := cfg.save(SETTINGS_PATH)
	if err != OK:
		push_warning("Settings: couldn't save %s (%s)" % [SETTINGS_PATH, error_string(err)])


## A boss has been beaten: remember it (saved).
func mark_felled(id: StringName) -> void:
	if not felled.has(id):
		felled[id] = true
		save_settings()


func set_setting(key: String, value: Variant) -> void:
	settings[key] = value
	apply_settings()
	save_settings()


func apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(settings.master_volume, 0.0001)))
	var sfx := AudioServer.get_bus_index(&"SFX")
	if sfx != -1:
		AudioServer.set_bus_volume_db(sfx, linear_to_db(maxf(settings.sfx_volume, 0.0001)))
	var music := AudioServer.get_bus_index(&"Music")
	if music != -1:
		AudioServer.set_bus_volume_db(music, linear_to_db(maxf(settings.music_volume, 0.0001)))
	if DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if settings.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != want:
			DisplayServer.window_set_mode(want)
	settings_changed.emit()


## Freeze the game for a moment so hits land with weight.
func hit_stop(duration: float, scale := 0.05) -> void:
	if Net.active:
		return  # online every machine keeps the same clock
	_hitstop_token += 1
	var token := _hitstop_token
	Engine.time_scale = scale
	await get_tree().create_timer(duration, true, false, true).timeout
	if token == _hitstop_token:
		Engine.time_scale = 1.0


func shake(strength: float) -> void:
	shake_requested.emit(strength * settings.camera_shake)


func _exit_tree() -> void:
	Engine.time_scale = 1.0
