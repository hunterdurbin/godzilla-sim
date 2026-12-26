extends GdUnitTestSuite

## PresentationGate.wait_change survives the gate being freed before its
## timer fires (a board torn down while a bot waits for a Quiet board:
## Rematch, Extras/F4 load, lesson change;
## hunterdurbin/godzilla-sim-issue-tracker#349). The wait still completes
## and logs no error.

var _done: bool = false


func _start_and_drop_gate() -> void:
	var gate := PresentationGate.new()
	var waiting := gate.wait_change(get_tree(), 0.05)
	waiting.connect(func() -> void: _done = true)
	# `gate` goes out of scope here: the last reference, so it is freed.


func _wait_for_timer() -> void:
	_start_and_drop_gate()
	await get_tree().create_timer(0.2).timeout


func test_wait_completes_after_gate_freed_without_error() -> void:
	_done = false
	@warning_ignore("redundant_await")
	await assert_error(_wait_for_timer).is_success()
	assert_bool(_done).is_true()


func test_change_then_timer_completes_once_without_error() -> void:
	var gate := PresentationGate.new()
	var count := [0]
	gate.wait_change(get_tree(), 0.05).connect(func() -> void: count[0] += 1)
	@warning_ignore("redundant_await")
	await assert_error(func() -> void:
		gate.set_busy(&"a", true)
		await get_tree().create_timer(0.2).timeout).is_success()
	assert_int(count[0]).is_equal(1)
