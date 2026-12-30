class_name UpdateInstaller
extends Node
## In-app updater for the desktop zip builds (Windows / macOS / Linux) and the
## Android .apk.
##
## Pipeline: download the release zip into a staging dir INSIDE the install
## dir (so the final rename never crosses filesystems) -> verify size/sha256
## -> extract -> wait for the player -> swap + relaunch.
##
## The swap is deferred to restart() on purpose: Godot reads the PCK lazily
## by path, so once the running exe/bundle is renamed (or replaced) any
## not-yet-cached resource load would read the wrong file. Swapping right
## before create_process + quit leaves no window for that.
##
## Swap contract: move the running target (and, on a channel switch, any
## install already at the new name) into `.update_staging/replaced/`, move
## the new payload to its final path, roll back on failure. Same-channel
## updates keep the running file's name (players rename exes); a channel
## switch installs under the payload's own name (godzilla_tcg_sim.exe/.app).
## The next boot deletes the staging dir via cleanup_leftovers().
##
## Android can't swap: the .apk is staged in the game's own folder, checked the
## same way, and open_package() hands it to Android's installer, which asks the
## player. The game keeps running meanwhile, so it can be opened again until
## cancel() or the next boot deletes it.

signal progress(downloaded: int, total: int)
signal status_changed(stage: String)
signal failed(reason: String)
signal ready_to_restart()

const STAGING_DIR_NAME := ".update_staging"
const REPLACED_DIR_NAME := "replaced"
## Pre-channel-switch builds parked the old target at `<target>.old`; still
## swept by cleanup_leftovers().
const OLD_SUFFIX := ".old"
const TRANSLOCATION_DIR := "AppTranslocation/"
## Kind of an Android install target; the others are "bundle" and "file".
const KIND_APK := "apk"
const STAGE_DOWNLOADING := "downloading"
const STAGE_INSTALLING := "installing"
const EXEC_PERMISSIONS := FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER \
		| FileAccess.UNIX_EXECUTE_OWNER | FileAccess.UNIX_READ_GROUP \
		| FileAccess.UNIX_EXECUTE_GROUP | FileAccess.UNIX_READ_OTHER \
		| FileAccess.UNIX_EXECUTE_OTHER

## Stand-ins for tests: the platform, whether this is an exported build, and
## the OS call that opens the .apk.
static var _os_name: String = OS.get_name()
static var _exported: bool = OS.has_feature("template") and not OS.has_feature("editor")
static var _shell_open: Callable = Callable(OS, "shell_open")

var busy: bool = false

var _http: HTTPRequest
var _info: Dictionary = {}
var _target: Dictionary = {}
var _staging: String = ""
var _payload: String = ""
var _final_path: String = ""


# -- Static helpers -----------------------------------------------------------

## True when this build can update itself: an exported desktop zip build,
## outside the Flatpak sandbox, with a writable install dir, or an exported
## Android build.
static func can_self_update() -> bool:
	if not _exported:
		return false
	if not _os_name in ["Windows", "macOS", "Linux", "Android"]:
		return false
	if FileAccess.file_exists("/.flatpak-info"):
		return false
	return can_replace(install_target(OS.get_executable_path(), _os_name))


## True when `offer` (one UpdateChecker offer) installs from inside the game;
## the rest open in the browser. On Android the other channel does: it is a
## separate app with its own data, not an update of this one.
static func can_install(offer: Dictionary) -> bool:
	if String(offer.get("download_url", "")).is_empty():
		return false
	if _os_name == "Android" and bool(offer.get("switch_channel", false)):
		return false
	return can_self_update()


## False too when the install is no longer at `target`: a translocated bundle
## keeps naming the place it was opened from after the player moves it, and an
## update there would leave the moved one as it is.
static func can_replace(target: Dictionary) -> bool:
	return not target.is_empty() and _path_exists(target["path"]) and is_dir_writable(target["dir"])


## What gets replaced. Windows/Linux: the exe itself (PCK is embedded).
## macOS: the whole .app bundle (exe lives at X.app/Contents/MacOS/<exe>).
## Android: nothing in place; `path` and `dir` are the game's own folder, which
## Godot may share with Android's installer.
## A Gatekeeper-translocated bundle resolves to its original location;
## `mount_table` is `mount` output (read lazily when empty).
static func install_target(exe_path: String = OS.get_executable_path(), os_name: String = OS.get_name(), mount_table: String = "") -> Dictionary:
	if os_name == "Android":
		return {"kind": KIND_APK, "path": "user://", "dir": "user://"}
	if exe_path.is_empty():
		return {}
	if os_name == "macOS":
		var bundle := exe_path.get_base_dir().get_base_dir().get_base_dir()
		if not bundle.ends_with(".app"):
			return {}
		if bundle.contains(TRANSLOCATION_DIR):
			if mount_table.is_empty():
				mount_table = _read_mount_table()
			bundle = translocated_original(bundle, mount_table)
			if bundle.is_empty():
				return {}
		return {"kind": "bundle", "path": bundle, "dir": bundle.get_base_dir()}
	return {"kind": "file", "path": exe_path, "dir": exe_path.get_base_dir()}


## macOS runs a quarantined app opened from where it was unzipped (e.g.
## ~/Downloads) from a read-only nullfs mount at
## `$TMPDIR/AppTranslocation/<UUID>/d/X.app`, so the install dir is never
## writable there. `mount` lists `<original X.app> on <.../AppTranslocation/<UUID>>`;
## match on the `AppTranslocation/<UUID>` segment (the exe path may carry a
## /private prefix the mount line lacks, or vice versa). Returns "" when
## no line matches.
static func translocated_original(bundle: String, mount_table: String) -> String:
	var at := bundle.find(TRANSLOCATION_DIR)
	if at == -1:
		return ""
	var key := TRANSLOCATION_DIR + bundle.substr(at + TRANSLOCATION_DIR.length()).get_slice("/", 0)
	for line in mount_table.split("\n", false):
		var on_at := line.find(" on /")
		if on_at == -1:
			continue
		var mount_point := line.substr(on_at + 4).get_slice(" (", 0)
		if mount_point.ends_with(key):
			var original := line.substr(0, on_at)
			return original if original.ends_with(".app") else ""
	return ""


static func _read_mount_table() -> String:
	var out: Array = []
	if OS.execute("/sbin/mount", [], out) != 0 or out.is_empty():
		return ""
	return String(out[0])


static func is_dir_writable(dir_path: String) -> bool:
	var probe := dir_path.path_join(".update_probe")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.close()
	DirAccess.remove_absolute(probe)
	return true


## The single top-level payload in an extracted release zip: a `*.app` dir
## for bundles, else a `*.exe` (Windows) / `*.x86_64` (Linux) file. Returns
## "" when there is none or more than one (ambiguous — refuse to guess).
static func find_payload(extract_dir: String, kind: String, os_name: String = OS.get_name()) -> String:
	var dir := DirAccess.open(extract_dir)
	if dir == null:
		return ""
	var found: Array[String] = []
	if kind == "bundle":
		for d in dir.get_directories():
			if d.ends_with(".app"):
				found.append(d)
	else:
		var ext := "exe" if os_name == "Windows" else "x86_64"
		for f in dir.get_files():
			if f.get_extension() == ext:
				found.append(f)
	if found.size() != 1:
		return ""
	return extract_dir.path_join(found[0])


## Extracts every entry of `zip_path` under `dest_dir`. Rejects absolute and
## parent-escaping entry names. Returns "" on success, else a reason.
static func extract_zip(zip_path: String, dest_dir: String) -> String:
	var reader := ZIPReader.new()
	if reader.open(zip_path) != OK:
		return "could not open the downloaded archive"
	DirAccess.make_dir_recursive_absolute(dest_dir)
	for entry in reader.get_files():
		if entry.is_absolute_path() or entry.begins_with("/") or ".." in entry.split("/"):
			reader.close()
			return "archive contains an unsafe path: %s" % entry
		var out_path := dest_dir.path_join(entry)
		if entry.ends_with("/"):
			DirAccess.make_dir_recursive_absolute(out_path)
			continue
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f == null:
			reader.close()
			return "could not write %s" % entry
		f.store_buffer(reader.read_file(entry))
		f.close()
	reader.close()
	return ""


## ZIPReader doesn't restore Unix modes; re-mark the launchable files.
static func restore_exec_bits(payload: String, kind: String) -> void:
	if kind == "bundle":
		var macos_dir := payload.path_join("Contents/MacOS")
		var dir := DirAccess.open(macos_dir)
		if dir == null:
			return
		for f in dir.get_files():
			FileAccess.set_unix_permissions(macos_dir.path_join(f), EXEC_PERMISSIONS)
	elif OS.get_name() != "Windows":
		FileAccess.set_unix_permissions(payload, EXEC_PERMISSIONS)


## Where the payload lands: the running target's own path for a
## same-channel update, the payload's name beside it for a channel switch.
static func final_path_for(target: Dictionary, payload: String, switch_channel: bool) -> String:
	if switch_channel:
		return String(target["dir"]).path_join(payload.get_file())
	return target["path"]


## Moves `target_path` (and `final_path`, if something else already lives
## there) into `replaced_dir`, then `new_path` to `final_path`. Rolls every
## move back on failure. Refuses when nothing is at `target_path` (the player
## moved the install meanwhile). Returns "" on success, else a reason.
static func swap_in(target_path: String, new_path: String, final_path: String, replaced_dir: String) -> String:
	if not _path_exists(target_path):
		return "the game was moved while it was open"
	remove_recursive(replaced_dir)
	DirAccess.make_dir_recursive_absolute(replaced_dir)
	var moved: Array[PackedStringArray] = []
	for path in ([target_path] if final_path == target_path else [target_path, final_path]):
		if not _path_exists(path):
			continue
		var aside := replaced_dir.path_join(path.get_file())
		if DirAccess.rename_absolute(path, aside) != OK:
			_roll_back(moved)
			return "could not move the current install aside"
		moved.append(PackedStringArray([path, aside]))
	if DirAccess.rename_absolute(new_path, final_path) != OK:
		_roll_back(moved)
		return "could not move the new version into place"
	return ""


static func _roll_back(moved: Array[PackedStringArray]) -> void:
	for i in range(moved.size() - 1, -1, -1):
		DirAccess.rename_absolute(moved[i][1], moved[i][0])


static func _path_exists(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)


## Deletes what a previous update left behind: the staging dir (holding
## the replaced install) and any legacy `<target>.old`. Safe to call every boot; failures (e.g. the old Windows exe
## still exiting) are retried next boot.
static func cleanup_leftovers(target: Dictionary = {}) -> void:
	if target.is_empty():
		if not _exported:
			return
		target = install_target(OS.get_executable_path(), _os_name)
		if target.is_empty():
			return
	if target["kind"] != KIND_APK:
		remove_recursive(String(target["path"]) + OLD_SUFFIX)
	remove_recursive(String(target["dir"]).path_join(STAGING_DIR_NAME))


static func remove_recursive(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
		return
	var dir := DirAccess.open(path)
	if dir == null:
		return
	# Finder drops .DS_Store into browsed bundles; a skipped hidden file
	# leaves the dir non-empty and the final remove fails.
	dir.include_hidden = true
	for f in dir.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for d in dir.get_directories():
		remove_recursive(path.path_join(d))
	DirAccess.remove_absolute(path)


# -- Pipeline -----------------------------------------------------------------

## `info` = one UpdateChecker offer ({download_url, size, sha256, switch_channel, ...}).
func start(info: Dictionary) -> void:
	if busy:
		return
	_info = info
	_target = install_target(OS.get_executable_path(), _os_name)
	if not can_replace(_target):
		failed.emit("unsupported install layout")
		return
	busy = true
	_staging = String(_target["dir"]).path_join(STAGING_DIR_NAME)
	remove_recursive(_staging)
	DirAccess.make_dir_recursive_absolute(_staging)

	_http = HTTPRequest.new()
	_http.use_threads = true
	_http.download_file = _package_path()
	_http.request_completed.connect(_on_download_completed)
	add_child(_http)
	var err := _http.request(String(info.get("download_url", "")))
	if err != OK:
		_fail("download could not start (error %d)" % err)
		return
	status_changed.emit(STAGE_DOWNLOADING)
	set_process(true)


## True when the last step is Android's installer (open_package), not a swap
## and relaunch (restart).
func opens_package() -> bool:
	return _target.get("kind", "") == KIND_APK


func cancel() -> void:
	if _http:
		_http.cancel_request()
	_reset()


## Swaps the staged payload in and relaunches. Only valid after
## ready_to_restart. On success this quits the app; on failure it emits
## `failed` with the install rolled back.
func restart() -> void:
	# Audio first, as a best effort (AppQuit.release_audio): the quit below
	# cannot wait on frames, the new process is already running. If the swap
	# finishes before the mixer's next pass, a --verbose run may print a leak
	# line at exit; nothing else.
	AppQuit.release_audio()
	var reason := swap_in(_target["path"], _payload, _final_path, _staging.path_join(REPLACED_DIR_NAME))
	if not reason.is_empty():
		MusicManager.set_volume(GameSettings.music_volume) # the music back on
		_fail(reason)
		return
	var path := _final_path
	if _target["kind"] == "bundle":
		OS.create_process("/usr/bin/open", ["-n", path])
	else:
		OS.create_process(path, [])
	get_tree().quit() # check_bare_quit.py ALLOWED: audio released above


## Opens the checked .apk in Android's installer. Only valid after
## ready_to_restart, as often as the player asks: nobody tells the game whether
## they confirmed there, and an update that goes through ends the game. Emits
## `failed` when the file is gone or Android opens nothing for it.
func open_package() -> void:
	if _payload.is_empty():
		return
	# Android reports no error for a path with no file behind it.
	if not FileAccess.file_exists(_payload):
		_fail("the downloaded file is gone")
		return
	var err: Error = _shell_open.call(ProjectSettings.globalize_path(_payload))
	if err != OK:
		_fail("Android's installer could not be opened (error %d)" % err)


func _ready() -> void:
	set_process(false)


func _process(_delta: float) -> void:
	if _http == null:
		return
	var total := _http.get_body_size()
	if total <= 0:
		total = int(_info.get("size", 0))
	progress.emit(_http.get_downloaded_bytes(), total)


func _on_download_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	set_process(false)
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_fail("download failed (result %d, HTTP %d)" % [result, response_code])
		return
	if not opens_package():
		status_changed.emit(STAGE_INSTALLING)
	# Let the label repaint before the synchronous verify/extract.
	await get_tree().process_frame
	var package := _package_path()

	var expected_size := int(_info.get("size", 0))
	if expected_size > 0:
		var f := FileAccess.open(package, FileAccess.READ)
		var actual := f.get_length() if f else -1
		if f:
			f.close()
		if actual != expected_size:
			_fail("download is incomplete (%d of %d bytes)" % [actual, expected_size])
			return
	var expected_sha := String(_info.get("sha256", ""))
	if not expected_sha.is_empty() and FileAccess.get_sha256(package) != expected_sha.to_lower():
		_fail("download is corrupted (checksum mismatch)")
		return

	if opens_package():
		_payload = package
		ready_to_restart.emit()
		return

	var extract_dir := _staging.path_join("extract")
	var reason := extract_zip(package, extract_dir)
	if not reason.is_empty():
		_fail(reason)
		return
	DirAccess.remove_absolute(package)
	_payload = find_payload(extract_dir, _target["kind"])
	if _payload.is_empty():
		_fail("the downloaded archive has no game for this platform")
		return
	restore_exec_bits(_payload, _target["kind"])
	_final_path = final_path_for(_target, _payload, bool(_info.get("switch_channel", false)))
	ready_to_restart.emit()


## Where the download goes. Android picks what opens the file by its `.apk`.
func _package_path() -> String:
	return _staging.path_join("update.apk" if opens_package() else "pkg.zip")


func _fail(reason: String) -> void:
	push_warning("[UpdateInstaller] " + reason)
	_reset()
	failed.emit(reason)


func _reset() -> void:
	set_process(false)
	busy = false
	_payload = ""
	if _http:
		_http.queue_free()
		_http = null
	if not _staging.is_empty():
		remove_recursive(_staging)
