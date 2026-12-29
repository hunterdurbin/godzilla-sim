extends GdUnitTestSuite

## The volume level table shared by the board system menu, main menu and options.


func test_every_level_has_a_label_and_steps_stay_in_range() -> void:
	for i in VolumeLevels.COUNT:
		assert_str(VolumeLevels.label(i)).is_not_empty()
		assert_int(VolumeLevels.step(i, 1)).is_between(0, VolumeLevels.COUNT - 1)
		assert_int(VolumeLevels.step(i, -1)).is_between(0, VolumeLevels.COUNT - 1)


func test_label_translates_off_and_keeps_percentages() -> void:
	assert_str(VolumeLevels.label(0)).is_equal(TranslationServer.translate("STR_VOL_OFF"))
	assert_str(VolumeLevels.label(1)).is_equal("25%")
	assert_str(VolumeLevels.label(VolumeLevels.COUNT - 1)).is_equal("100%")


func test_step_wraps_both_ways() -> void:
	var top := VolumeLevels.COUNT - 1
	assert_int(VolumeLevels.step(top, 1)).is_equal(0)
	assert_int(VolumeLevels.step(0, -1)).is_equal(top)
	assert_int(VolumeLevels.step(2, 1)).is_equal(3)
	assert_int(VolumeLevels.step(2, -1)).is_equal(1)
