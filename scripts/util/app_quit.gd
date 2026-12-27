class_name AppQuit
extends RefCounted

## The one way the app and its test drivers quit
## (hunterdurbin/godzilla-sim-issue-tracker#313). A sound or music playback
## still registered with the AudioServer at quit is reported as a leaked
## AudioStreamPlaybackWAV + AudioStreamWAV at exit, and stopping a player
## only drops its playback on the mixer's NEXT pass: a bare
## get_tree().quit() while a sound plays leaks it, headless (the Dummy
## driver mixes too) or not. quit() asks SfxManager and MusicManager to
## release their playbacks, waits for the mixer to drop them, then quits.
## scripts/tools/check_bare_quit.py keeps every other quit out.

## The shortest quit() waits, released or not: a coroutine still awaiting a
## SceneTreeTimer at quit leaks the timer, and work deferred a frame or two
## settles first (hunterdurbin/godzilla-sim-issue-tracker#317).
const MIN_WAIT_MS := 50
## The longest quit() waits for the playbacks: a mixer that has stopped (the
## machine asleep) never drops them, and the app must still quit.
const MAX_WAIT_MS := 1000

static var _quitting: bool = false
static var _exit_code: int = 0
static var _unfinished: Callable
static var _unfinished_max_ms: int = 0


## Whether a quit has started: SfxManager and MusicManager start no new
## sound once it has, so nothing registers a playback the wait missed.
static func is_quitting() -> bool:
	return _quitting


## Something to finish before any quit (a last send reaching its peer):
## a quit first asks [param unfinished] () -> bool, every frame, until it says
## false, for at most [param max_ms]. The first call may start the work; a
## false one costs the quit nothing. One at a time, the latest; it ends with
## the object it belongs to.
static func finish_first(unfinished: Callable, max_ms: int) -> void:
	_unfinished = unfinished
	_unfinished_max_ms = max_ms


## Quit [param tree] with [param code] once the audio playbacks are
## released (between MIN_WAIT_MS and MAX_WAIT_MS). A second call while the
## first waits starts no second wait; the highest exit code wins. It waits
## for what finish_first registered at the same time, with that one's own
## limit.
static func quit(tree: SceneTree, code: int = 0) -> void:
	_exit_code = maxi(_exit_code, code)
	if _quitting:
		return
	_quitting = true
	var pending := release_audio()
	var start := Time.get_ticks_msec()
	await _finish(tree) # the mixer drops the playbacks meanwhile
	while true:
		var elapsed := Time.get_ticks_msec() - start
		if elapsed >= MAX_WAIT_MS:
			push_warning("[AppQuit] quitting with %d audio playback(s) the mixer has not dropped in %d ms (they leak at exit)"
					% [_alive_count(pending), MAX_WAIT_MS])
			break
		if elapsed >= MIN_WAIT_MS and _alive_count(pending) == 0:
			break
		await tree.process_frame
	tree.quit(_exit_code)


## Stop every sound and the music, through SfxManager's and MusicManager's
## release_playbacks, and return weak refs to the playbacks they had. For a
## quit that cannot wait on frames (UpdateInstaller.restart releases first,
## swaps the install in, then quits at once).
static func release_audio() -> Array[WeakRef]:
	var released: Array[WeakRef] = SfxManager.release_playbacks()
	released.append_array(MusicManager.release_playbacks())
	return released


static func _is_unfinished() -> bool:
	return _unfinished.is_valid() and _unfinished.call()


## Returns in the same frame when nothing is unfinished.
static func _finish(tree: SceneTree) -> void:
	var start := Time.get_ticks_msec()
	while _is_unfinished() and Time.get_ticks_msec() - start < _unfinished_max_ms:
		await tree.process_frame


static func _alive_count(refs: Array[WeakRef]) -> int:
	var count := 0
	for ref: WeakRef in refs:
		if ref.get_ref() != null:
			count += 1
	return count
