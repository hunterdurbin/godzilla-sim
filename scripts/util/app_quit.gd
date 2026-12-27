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

## The longest quit() waits for the playbacks: a mixer that has stopped (the
## machine asleep) never drops them, and the app must still quit.
const MAX_WAIT_MS := 1000

static var _quitting: bool = false
static var _exit_code: int = 0
static var _unfinished: Callable
static var _unfinished_stall_ms: int = 0


## Whether a quit has started: SfxManager and MusicManager start no new
## sound once it has, so nothing registers a playback the wait missed.
static func is_quitting() -> bool:
	return _quitting


## Something to finish before any quit (a last send reaching its peer):
## a quit first asks [param unfinished] () -> int, how much is left, every
## frame until it says 0, and gives up once that number has not changed for
## [param stall_ms]. The first call may start the work; a 0 there costs the
## quit nothing. One at a time, the latest; it ends with the object it
## belongs to.
static func finish_first(unfinished: Callable, stall_ms: int) -> void:
	_unfinished = unfinished
	_unfinished_stall_ms = stall_ms


## Quit [param tree] with [param code] once the audio playbacks are
## released (at once when none plays, after MAX_WAIT_MS at the latest). A
## second call while the first waits starts no second wait; the highest exit
## code wins. It waits for what finish_first registered at the same time,
## with that one's own limit.
static func quit(tree: SceneTree, code: int = 0) -> void:
	_exit_code = maxi(_exit_code, code)
	if _quitting:
		return
	_quitting = true
	var pending := release_audio()
	var start := Time.get_ticks_msec()
	await _finish(tree) # the mixer drops the playbacks meanwhile
	while _alive_count(pending) > 0:
		if Time.get_ticks_msec() - start >= MAX_WAIT_MS:
			push_warning("[AppQuit] quitting with %d audio playback(s) the mixer has not dropped in %d ms (they leak at exit)"
					% [_alive_count(pending), MAX_WAIT_MS])
			break
		await tree.process_frame
	tree.quit(_exit_code)


## Record the playback [param player] has just started in [param playbacks],
## dropping the refs already freed. Recorded at the start, because a stopped
## or finished player no longer has its playback while the AudioServer may.
static func track_playback(playbacks: Array[WeakRef], player: AudioStreamPlayer) -> void:
	for i in range(playbacks.size() - 1, -1, -1):
		if playbacks[i].get_ref() == null:
			playbacks.remove_at(i)
	if player.has_stream_playback():
		playbacks.append(weakref(player.get_stream_playback()))


## Stop every sound and the music, through SfxManager's and MusicManager's
## release_playbacks, and return weak refs to their playbacks, those stopped
## earlier and not yet freed included. For a
## quit that cannot wait on frames (UpdateInstaller.restart releases first,
## swaps the install in, then quits at once).
static func release_audio() -> Array[WeakRef]:
	var released: Array[WeakRef] = SfxManager.release_playbacks()
	released.append_array(MusicManager.release_playbacks())
	return released


static func _unfinished_count() -> int:
	return _unfinished.call() if _unfinished.is_valid() else 0


## Returns in the same frame when nothing is unfinished.
static func _finish(tree: SceneTree) -> void:
	var left := _unfinished_count()
	var moved_ms := Time.get_ticks_msec()
	while left > 0 and Time.get_ticks_msec() - moved_ms < _unfinished_stall_ms:
		await tree.process_frame
		var now_left := _unfinished_count()
		if now_left != left:
			left = now_left
			moved_ms = Time.get_ticks_msec()


static func _alive_count(refs: Array[WeakRef]) -> int:
	var count := 0
	for ref: WeakRef in refs:
		if ref.get_ref() != null:
			count += 1
	return count
