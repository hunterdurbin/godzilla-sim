class_name PresentationGate
extends RefCounted

## Whether the board is a Quiet board (GLOSSARY): no card flight or other
## one-off board effect still playing. A board builds one and hands it to its
## GameSession (`GameSession.presentation_gate`) before the session sets up
## its bots; each bot waits for it before every answer
## (BotPlayer._wait_for_quiet_board; ADR 0012;
## hunterdurbin/godzilla-sim-issue-tracker#256). No gate (the sims, the KAIJU
## rollouts, the unit tests, the headless server) is never busy.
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
## `busy_changed`) as `source`, starting from `busy_now`.
func watch(source: StringName, changed: Signal, busy_now: bool = false) -> void:
	changed.connect(func(busy: bool) -> void: set_busy(source, busy))
	set_busy(source, busy_now)
