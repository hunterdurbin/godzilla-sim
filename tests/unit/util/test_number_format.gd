extends GdUnitTestSuite
## NumberFormat.thousands: comma-grouped integers for CP / threat displays.


func test_zero() -> void:
	assert_str(NumberFormat.thousands(0)).is_equal("0")


func test_below_one_thousand_has_no_separator() -> void:
	assert_str(NumberFormat.thousands(7)).is_equal("7")
	assert_str(NumberFormat.thousands(999)).is_equal("999")


func test_one_thousand_boundary() -> void:
	assert_str(NumberFormat.thousands(1000)).is_equal("1,000")
	assert_str(NumberFormat.thousands(12000)).is_equal("12,000")
	assert_str(NumberFormat.thousands(999999)).is_equal("999,999")
	assert_str(NumberFormat.thousands(1000000)).is_equal("1,000,000")


func test_large_values() -> void:
	assert_str(NumberFormat.thousands(1234567890)).is_equal("1,234,567,890")
	assert_str(NumberFormat.thousands(9223372036854775807)).is_equal("9,223,372,036,854,775,807")


func test_negatives_keep_sign_outside_grouping() -> void:
	assert_str(NumberFormat.thousands(-1)).is_equal("-1")
	assert_str(NumberFormat.thousands(-999)).is_equal("-999")
	assert_str(NumberFormat.thousands(-1000)).is_equal("-1,000")
	assert_str(NumberFormat.thousands(-2000)).is_equal("-2,000")
	assert_str(NumberFormat.thousands(-1234567)).is_equal("-1,234,567")


func test_most_negative_int_does_not_overflow() -> void:
	# str() of INT_MIN keeps its sign prefix; the sign must come out exactly once.
	assert_str(NumberFormat.thousands(-9223372036854775808)).is_equal("-9,223,372,036,854,775,808")
