extends GdUnitTestSuite

## The turn toast is a PresentationGate source while it shows
## (hunterdurbin/godzilla-sim-issue-tracker#256): bots wait for it to fade.
## Bounded by time, so a toast that never reports its end fails, not hangs.


func test_the_gate_is_busy_while_the_turn_toast_shows() -> void:
	var toast: TurnToast = auto_free(TurnToast.new())
	add_child(toast)
	var gate := PresentationGate.new()
	gate.watch(&"turn_toast", toast.showing_changed, toast.is_showing())
	assert_bool(gate.is_busy()).is_false()

	toast.show_turn_toast("Your Turn")
	assert_bool(gate.is_busy()).is_true()
	# A second toast while one shows keeps the gate busy, with no extra change.
	var changes: Array[bool] = []
	gate.busy_changed.connect(func(busy: bool) -> void: changes.append(busy))
	toast.show_turn_toast("Bot's Turn")
	assert_bool(gate.is_busy()).is_true()

	var started := Time.get_ticks_msec()
	while gate.is_busy() and Time.get_ticks_msec() - started < 3000:
		await get_tree().process_frame
	assert_bool(gate.is_busy()).is_false()
	assert_bool(toast.is_showing()).is_false()
	assert_array(changes).is_equal([false])
