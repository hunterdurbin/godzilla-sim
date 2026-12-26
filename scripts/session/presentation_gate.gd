class_name PresentationGate
extends RefCounted

## Whether the board is a Quiet board (GLOSSARY): no card flight or other
## one-off board effect still playing. A board builds one and hands it to its
## GameSession (`GameSession.presentation_gate`) before the session sets up
## its bots; each bot waits for it before every answer (BotPlayer._delay;
## ADR 0012; hunterdurbin/godzilla-sim-issue-tracker#256). No gate (the sims,
## the KAIJU rollouts, the unit tests, the headless server) is never busy.
##
## Each board effect with a duration reports itself as a named source
## (`watch` a busy signal, or `set_busy`); the gate is busy while any source
## is. Hover and highlight reactions are not sources.

## The gate turned busy (some source started) or quiet (the last one ended).
signal busy_changed(busy: bool)

var _busy_sources: Dictionary[StringName, bool] = {}


## Whether some source is still playing.
func is_busy() -> bool:
	return not _busy_sources.is_empty()


## Report `source` playing (`busy`) or done.
func set_busy(source: StringName, busy: bool) -> void:
	var was_busy := is_busy()
	if busy:
		_busy_sources[source] = true
	else:
		_busy_sources.erase(source)
	if is_busy() != was_busy:
		busy_changed.emit(is_busy())


## Follow `changed` (a `signal (busy: bool)`, such as FlightQueue's
## `busy_changed`) as `source`, starting from `busy_now`. Once per source,
## for the board's lifetime: one gate per board, and a watch is never undone.
func watch(source: StringName, changed: Signal, busy_now: bool = false) -> void:
	changed.connect(func(busy: bool) -> void: set_busy(source, busy))
	set_busy(source, busy_now)


## A signal that fires once, at the gate's next change or after `seconds` on
## `tree`, whichever comes first; await it. It wakes the waiter inside the
## code that changed the gate, so look again (`is_busy`) a frame on.
func wait_change(tree: SceneTree, seconds: float) -> Signal:
	return ChangeWait.start(busy_changed, tree, seconds)


## One `wait_change`. Teardown can free the gate while this wait's timer is
## pending, so `_fire` never assumes the gate is alive. Only its timer holds
## the wait (neither the gate nor the awaiting coroutine holds it or the
## timer), so a wait cut short by quitting frees with the scene tree's timers
## instead of leaking in a cycle.
class ChangeWait extends RefCounted:
	signal done

	var _changed: Signal
	var _fired: bool = false

	static func start(changed: Signal, tree: SceneTree, seconds: float) -> Signal:
		var wait := ChangeWait.new()
		wait._changed = changed
		changed.connect(wait._on_changed)
		tree.create_timer(seconds).timeout.connect(func() -> void: wait._fire())
		return wait.done

	func _on_changed(_busy: bool) -> void:
		_fire()

	func _fire() -> void:
		if _fired:
			return
		_fired = true
		# The gate may be freed by now (a board torn down mid-wait): a freed
		# object has nothing left to disconnect from.
		if _changed.get_object() != null and _changed.is_connected(_on_changed):
			_changed.disconnect(_on_changed)
		done.emit()
