extends Node
## In-game updates (autoload "Updater"). See docs/release.md.
##
## Each release publishes the game as a .pck (everything but the engine) and an update.json
## manifest beside the zip. The title screen asks GitHub for the latest manifest; if it's newer and
## built with this engine, "Update" downloads the pack into user://update, checks its SHA-256 and
## restarts the game on it (`--main-pack <pack> -- --updated`). From then on, launching the exe
## switches to the newest downloaded pack at once, until a newer exe (a fresh zip) catches up.
##
## Safety: before the game first starts on a pack it records the attempt ("tried"); the pack
## confirms once the title screen is up ("ok", via confirm_started()). A pack that was tried but
## never confirmed is skipped next time, so a broken download can't stop the game starting: it
## falls back to the version built into the exe.
##
## It's off in development (no `application/config/version`, which tools/build-release.sh stamps
## into release builds), in the editor and headless, and when the player turns off "Check for
## updates". DBR_UPDATE_URL, DBR_UPDATE_DIR and DBR_UPDATE_TEST point it elsewhere for
## tools/update-test.sh.

signal state_changed

const MANIFEST_URL := "https://github.com/JacksonKeith11/darkbloodsouls-ring/releases/latest/download/update.json"
const RELEASES_PAGE := "https://github.com/JacksonKeith11/darkbloodsouls-ring/releases/latest"

enum Status { OFF, CHECKING, UP_TO_DATE, AVAILABLE, NEEDS_DOWNLOAD, DOWNLOADING, FAILED, RESTARTING }

var status := Status.OFF
## The latest release's manifest: version, pck (file name), sha256, size, engine.
var latest := {}
## 0..1 while downloading.
var progress := 0.0
## What went wrong, for the title screen (FAILED).
var message := ""

var _http: HTTPRequest
var _dir := "user://update"
var _test := false
var _on_pack := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_test = OS.get_environment("DBR_UPDATE_TEST") != ""
	if OS.get_environment("DBR_UPDATE_DIR") != "":
		_dir = OS.get_environment("DBR_UPDATE_DIR")
	_on_pack = "--updated" in OS.get_cmdline_user_args()
	if not is_release():
		return  # a development build: nothing to update
	DirAccess.make_dir_recursive_absolute(_dir)
	if not _on_pack:
		# launched from the exe: if a newer pack is waiting (and isn't one that failed), switch to it
		var path := pack_to_start(_load_state(), current_version())
		if path != "":
			_restart_into(path)
			return
	_http = HTTPRequest.new()
	_http.timeout = 20.0
	add_child(_http)
	if _test:
		confirm_started()  # (the game's main scene does this; the test has none)
	if checks_allowed():
		check.call_deferred()


## This build's version ("0.3.0"), stamped by tools/build-release.sh; "" in development.
func current_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))


func is_release() -> bool:
	return parse_version(current_version()).size() == 3


## Whether to ask GitHub: a release build, not the editor or a headless run (except the update
## test), and the player hasn't turned it off.
func checks_allowed() -> bool:
	if not is_release():
		return false
	if OS.has_feature("editor") and not _test:
		return false  # (the editor binary reports "editor" even when it runs a pack: the update test does)
	if DisplayServer.get_name() == "headless" and not _test:
		return false
	return bool(Game.settings.get("check_updates", true))


func manifest_url() -> String:
	var url := OS.get_environment("DBR_UPDATE_URL")
	return url if url != "" else MANIFEST_URL


## "0.12.3" -> [0, 12, 3]; anything else -> [].
static func parse_version(v: String) -> Array[int]:
	var out: Array[int] = []
	var parts := v.strip_edges().trim_prefix("v").split(".")
	if parts.size() != 3:
		return out
	for p in parts:
		if not p.is_valid_int():
			return [] as Array[int]
		out.append(p.to_int())
	return out


## Is version `a` newer than `b`? False if either isn't a version.
static func is_newer(a: String, b: String) -> bool:
	var x := parse_version(a)
	var y := parse_version(b)
	if x.is_empty() or y.is_empty():
		return false
	for i in 3:
		if x[i] != y[i]:
			return x[i] > y[i]
	return false


## The engine this build runs on ("4.7.2"): a pack only works on the engine it was exported with.
static func engine_version() -> String:
	var e := Engine.get_version_info()
	return "%d.%d.%d" % [e.major, e.minor, e.patch]


## Which downloaded pack to start on, from the saved state: the newest one, if it's newer than
## `current` (this exe's version), its file is there, and it isn't a pack that was tried and never
## confirmed. "" for none.
func pack_to_start(state: ConfigFile, current: String) -> String:
	var path := str(state.get_value("pack", "file", ""))
	var v := str(state.get_value("pack", "version", ""))
	if path == "" or not is_newer(v, current) or not FileAccess.file_exists(path):
		return ""
	var ok := str(state.get_value("pack", "ok", ""))
	var tried := str(state.get_value("pack", "tried", ""))
	if ok != v and tried == v:
		push_warning("Updater: v%s didn't start last time; running the built-in v%s" % [v, current])
		return ""
	return path


## The game reached its title screen on this pack: it works, keep using it. (main.gd calls this.)
func confirm_started() -> void:
	if not _on_pack or not is_release():
		return
	var state := _load_state()
	if str(state.get_value("pack", "ok", "")) != current_version():
		state.set_value("pack", "ok", current_version())
		_save_state(state)
	_remove_old_packs(str(state.get_value("pack", "file", "")))
	if _test:
		var f := FileAccess.open(_dir + "/test_result.txt", FileAccess.WRITE)
		f.store_string(current_version())
		f.close()
		get_tree().quit()  # the update test only needs to know which version came up


# ------------------------------------------------------------------ checking and downloading

## Ask for the latest release's manifest.
func check() -> void:
	if _http == null or status in [Status.CHECKING, Status.DOWNLOADING, Status.RESTARTING]:
		return
	_set_status(Status.CHECKING)
	_http.download_file = ""
	if _http.request_completed.is_connected(_on_downloaded):
		_http.request_completed.disconnect(_on_downloaded)
	_http.request_completed.connect(_on_manifest, CONNECT_ONE_SHOT)
	var err := _http.request(manifest_url())
	if err != OK:
		_fail("Couldn't check for updates (%s)." % error_string(err))


func _on_manifest(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_fail("Couldn't check for updates (%s)." % ("HTTP %d" % code if result == HTTPRequest.RESULT_SUCCESS else "no connection"))
		return
	var m = JSON.parse_string(body.get_string_from_utf8())
	if not valid_manifest(m):
		_fail("The update information didn't make sense.")
		return
	latest = m
	if not is_newer(str(m.version), current_version()):
		_set_status(Status.UP_TO_DATE)
	elif str(m.engine) != engine_version():
		_set_status(Status.NEEDS_DOWNLOAD)  # a new engine: the exe itself must be replaced
	else:
		_set_status(Status.AVAILABLE)
		if _test:
			download()


static func valid_manifest(m: Variant) -> bool:
	if typeof(m) != TYPE_DICTIONARY:
		return false
	for key in ["version", "pck", "sha256", "engine"]:
		if not m.has(key) or typeof(m[key]) != TYPE_STRING:
			return false
	var pck_name: String = m.pck
	return parse_version(m.version).size() == 3 and pck_name.ends_with(".pck") and pck_name.get_file() == pck_name \
		and m.sha256.length() == 64


## Download the new pack, check it, and restart the game on it.
func download() -> void:
	if status != Status.AVAILABLE or _http == null:
		return
	_set_status(Status.DOWNLOADING)
	progress = 0.0
	var part := "%s/%s.part" % [_dir, latest.pck]
	_http.download_file = part
	_http.request_completed.connect(_on_downloaded, CONNECT_ONE_SHOT)
	var err := _http.request(manifest_url().get_base_dir() + "/" + str(latest.pck))
	if err != OK:
		_fail("Couldn't start the download (%s)." % error_string(err))


func _process(_delta: float) -> void:
	if status == Status.DOWNLOADING and _http:
		var total := _http.get_body_size()
		if total > 0:
			var p := float(_http.get_downloaded_bytes()) / total
			if absf(p - progress) > 0.01:
				progress = p
				state_changed.emit()


func _on_downloaded(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	var part := "%s/%s.part" % [_dir, latest.pck]
	var final := "%s/%s" % [_dir, latest.pck]
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		DirAccess.remove_absolute(part)
		_fail("The download didn't finish (%s)." % ("HTTP %d" % code if result == HTTPRequest.RESULT_SUCCESS else "connection lost"))
		return
	if file_sha256(part) != str(latest.sha256).to_lower():
		DirAccess.remove_absolute(part)
		_fail("The download was damaged (its checksum didn't match). Try again.")
		return
	if FileAccess.file_exists(final):
		DirAccess.remove_absolute(final)
	DirAccess.rename_absolute(part, final)
	var state := _load_state()
	state.set_value("pack", "file", final)
	state.set_value("pack", "version", str(latest.version))
	state.set_value("pack", "tried", str(latest.version))
	_save_state(state)
	_set_status(Status.RESTARTING)
	_restart_into.call_deferred(final)


static func file_sha256(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		h.update(f.get_buffer(1 << 20))
	return h.finish().hex_encode()


## Start the game again on `path` and quit this one.
func _restart_into(path: String) -> void:
	var state := _load_state()
	var v := str(state.get_value("pack", "version", ""))
	if str(state.get_value("pack", "ok", "")) != v:
		state.set_value("pack", "tried", v)  # if it never confirms, it's skipped next launch
		_save_state(state)
	var args := PackedStringArray(["--main-pack", ProjectSettings.globalize_path(path)])
	if DisplayServer.get_name() == "headless":
		args.append("--headless")  # (the update test runs without a display)
	args.append_array(["--", "--updated"])
	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid <= 0:
		_fail("Couldn't restart the game on the update. Restart it yourself to use it.")
		return
	get_tree().quit()


## Open the release page in the browser (a new engine needs the new zip).
func open_releases_page() -> void:
	OS.shell_open(RELEASES_PAGE)


# ------------------------------------------------------------------ the saved state

func _load_state() -> ConfigFile:
	var c := ConfigFile.new()
	var err := c.load(_dir + "/state.cfg")
	if err != OK and err != ERR_FILE_NOT_FOUND:
		push_warning("Updater: couldn't read %s/state.cfg (%s)" % [_dir, error_string(err)])
	return c


func _save_state(c: ConfigFile) -> void:
	var err := c.save(_dir + "/state.cfg")
	if err != OK:
		push_warning("Updater: couldn't save %s/state.cfg (%s)" % [_dir, error_string(err)])


## Delete downloaded packs other than `keep` (Windows locks the one in use, so they pile up).
func _remove_old_packs(keep: String) -> void:
	var d := DirAccess.open(_dir)
	if d == null:
		return
	for f in d.get_files():
		var path := _dir + "/" + f
		if f.ends_with(".pck") and path != keep:
			if d.remove(f) != OK:
				push_warning("Updater: couldn't remove the old %s" % path)


func _set_status(s: Status) -> void:
	status = s
	state_changed.emit()
	if _test and s in [Status.UP_TO_DATE, Status.NEEDS_DOWNLOAD, Status.FAILED]:
		# the update test: record how it ended, and stop (there's no player to press anything)
		var f := FileAccess.open(_dir + "/test_status.txt", FileAccess.WRITE)
		f.store_string("%s %s" % [Status.keys()[s], message])
		f.close()
		get_tree().quit()


func _fail(why: String) -> void:
	message = why
	push_warning("Updater: " + why)
	_set_status(Status.FAILED)
