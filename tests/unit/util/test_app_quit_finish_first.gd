extends GdUnitTestSuite

## AppQuit.finish_first: what a quit finishes before it goes on
## (hunterdurbin/godzilla-sim-issue-tracker#378). The quit itself would end
## the run, so its wait is driven alone.

var _asked: int = 0
var _left: int = 0


func after_test() -> void:
	AppQuit.finish_first(Callable(), 0)


func _busy_for(asks: int) -> Callable:
	_asked = 0
	_left = asks
	return func() -> bool:
		_asked += 1
		_left -= 1
		return _left >= 0


func test_the_wait_ends_when_the_work_is_done() -> void:
	AppQuit.finish_first(_busy_for(3), 5000)

	await AppQuit._finish(get_tree())

	assert_int(_asked).is_equal(4)


func test_the_wait_ends_at_its_limit() -> void:
	AppQuit.finish_first(func() -> bool: return true, 60)
	var start := Time.get_ticks_msec()

	await AppQuit._finish(get_tree())

	assert_int(Time.get_ticks_msec() - start).is_between(60, 1000)


func test_nothing_unfinished_costs_no_frame() -> void:
	AppQuit.finish_first(_busy_for(0), 5000)
	var frame := Engine.get_process_frames()

	await AppQuit._finish(get_tree())

	assert_int(Engine.get_process_frames()).is_equal(frame)


func test_nothing_registered_or_a_freed_owner_is_nothing_unfinished() -> void:
	AppQuit.finish_first(Callable(), 0)
	assert_bool(AppQuit._is_unfinished()).is_false()

	var gone := Node.new()
	AppQuit.finish_first(gone.is_inside_tree, 5000)
	gone.free()
	assert_bool(AppQuit._is_unfinished()).is_false()
