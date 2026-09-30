class_name RacingLinePlannerTest
extends GdUnitTestSuite

const RacingLinePlanner = preload(
	"res://Scripts/Driving/racing_line_planner.gd"
)


func test_mirrored_turns_generate_mirrored_outside_inside_outside_lines() -> void:
	var right_samples := _samples_for_curvatures([
		0.0,
		0.02,
		0.1,
		0.02,
		0.0,
	])
	var left_samples := _samples_for_curvatures([
		0.0,
		-0.02,
		-0.1,
		-0.02,
		0.0,
	])

	var right_line: Array = RacingLinePlanner.plan(
		right_samples,
		10.0,
		1.0,
		2.0,
		0.0,
		10.0
	)
	var left_line: Array = RacingLinePlanner.plan(
		left_samples,
		10.0,
		1.0,
		2.0,
		0.0,
		10.0
	)

	assert_float(right_line[1]["lateral_offset"]).is_less(0.0)
	assert_float(right_line[2]["lateral_offset"]).is_greater(0.0)
	assert_float(right_line[3]["lateral_offset"]).is_less(0.0)
	for index in right_line.size():
		assert_float(right_line[index]["lateral_offset"]).is_equal_approx(
			-left_line[index]["lateral_offset"],
			0.0001
		)


func test_apex_uses_the_peak_signed_curvature_direction() -> void:
	var samples := _samples_for_curvatures([
		0.0,
		0.02,
		0.09,
		0.04,
		0.0,
	])

	var line: Array = RacingLinePlanner.plan(
		samples,
		10.0,
		1.0,
		2.0,
		0.0,
		10.0
	)

	assert_float(line[1]["lateral_offset"]).is_less(0.0)
	assert_float(line[2]["lateral_offset"]).is_equal_approx(7.0, 0.001)
	assert_float(line[3]["lateral_offset"]).is_less(0.0)


func test_offsets_respect_vehicle_clearance_and_change_rate() -> void:
	var samples := _samples_for_curvatures([
		0.0,
		0.03,
		0.12,
		0.03,
		0.0,
	], 2.0)
	var max_offset_rate := 0.5

	var line: Array = RacingLinePlanner.plan(
		samples,
		8.0,
		1.5,
		2.0,
		0.0,
		max_offset_rate
	)

	for index in line.size():
		assert_float(absf(line[index]["lateral_offset"])).is_less_equal(4.5)
		if index == 0:
			continue
		var delta_s: float = line[index]["s"] - line[index - 1]["s"]
		var delta_d: float = absf(
			line[index]["lateral_offset"]
			- line[index - 1]["lateral_offset"]
		)
		assert_float(delta_d).is_less_equal(
			max_offset_rate * delta_s + 0.0001
		)


func test_s_curve_transition_does_not_jump_across_the_road() -> void:
	var samples := _samples_for_curvatures([
		0.0,
		0.02,
		0.1,
		0.02,
		-0.02,
		-0.1,
		-0.02,
		0.0,
	], 2.0)
	var max_offset_rate := 4.0

	var line: Array = RacingLinePlanner.plan(
		samples,
		9.0,
		1.0,
		2.0,
		0.0,
		max_offset_rate
	)

	assert_float(line[2]["lateral_offset"]).is_greater(0.0)
	assert_float(line[5]["lateral_offset"]).is_less(0.0)
	for index in range(1, line.size()):
		var delta_s: float = line[index]["s"] - line[index - 1]["s"]
		assert_float(absf(
			line[index]["lateral_offset"]
			- line[index - 1]["lateral_offset"]
		)).is_less_equal(max_offset_rate * delta_s + 0.0001)


func test_incomplete_curve_returns_smoothly_toward_center() -> void:
	var samples := _samples_for_curvatures([
		0.0,
		0.02,
		0.08,
		0.1,
	], 2.0)

	var line: Array = RacingLinePlanner.plan(
		samples,
		10.0,
		1.0,
		2.0,
		4.0,
		0.5
	)

	assert_float(line.front()["lateral_offset"]).is_equal_approx(4.0, 0.001)
	assert_float(line.back()["lateral_offset"]).is_equal_approx(1.0, 0.001)
	for index in range(1, line.size()):
		assert_float(line[index]["lateral_offset"]).is_less_equal(
			line[index - 1]["lateral_offset"]
		)


func test_curve_already_in_progress_keeps_planning_toward_its_exit() -> void:
	var samples := _samples_for_curvatures([
		0.1,
		0.06,
		0.02,
		0.0,
	], 2.0)

	var line: Array = RacingLinePlanner.plan(
		samples,
		10.0,
		1.0,
		2.0,
		4.0,
		10.0
	)

	assert_float(line.front()["lateral_offset"]).is_equal_approx(4.0, 0.001)
	assert_float(line[1]["lateral_offset"]).is_less(4.0)
	assert_float(line[2]["lateral_offset"]).is_less(0.0)


func test_planned_samples_follow_the_shared_trajectory_contract() -> void:
	var samples := _samples_for_curvatures([0.0, 0.0])

	var line: Array = RacingLinePlanner.plan(
		samples,
		10.0,
		1.0,
		2.0,
		0.0,
		1.0,
		0.001,
		30.0
	)

	assert_int(line.size()).is_equal(2)
	for point in line:
		assert_bool(point.has("position")).is_true()
		assert_bool(point.has("tangent")).is_true()
		assert_bool(point.has("road_tangent")).is_true()
		assert_bool(point.has("curvature")).is_true()
		assert_bool(point.has("signed_curvature")).is_true()
		assert_bool(point.has("distance")).is_true()
		assert_bool(point.has("s")).is_true()
		assert_bool(point.has("lateral_offset")).is_true()
		assert_float(point["target_speed"]).is_equal_approx(30.0, 0.001)


func test_planned_geometry_uses_offset_positions_not_centerline_tangents() -> void:
	var samples := _samples_for_curvatures([
		0.0,
		0.02,
		0.1,
		0.02,
		0.0,
	])

	var line: Array = RacingLinePlanner.plan(
		samples,
		10.0,
		1.0,
		2.0,
		0.0,
		10.0
	)

	assert_float(line[1]["tangent"].distance_to(Vector3.BACK)).is_greater(
		0.1
	)
	assert_vector(line[1]["road_tangent"]).is_equal_approx(
		Vector3.BACK,
		Vector3.ONE * 0.001
	)
	assert_bool(is_finite(line[2]["signed_curvature"])).is_true()


func test_planned_curvature_uses_offset_path_distance() -> void:
	var samples := _samples_for_curvatures([
		0.0,
		0.02,
		0.1,
		0.02,
		0.0,
	])
	var line: Array = RacingLinePlanner.plan(
		samples,
		10.0,
		1.0,
		2.0,
		0.0,
		10.0
	)
	var from_tangent: Vector3 = line[1]["tangent"]
	var to_tangent: Vector3 = line[2]["tangent"]
	var from_flat := Vector3(from_tangent.x, 0.0, from_tangent.z).normalized()
	var to_flat := Vector3(to_tangent.x, 0.0, to_tangent.z).normalized()
	var position_delta: Vector3 = (
		line[2]["position"] - line[1]["position"]
	)
	var horizontal_distance := Vector2(
		position_delta.x,
		position_delta.z
	).length()
	var expected_curvature := atan2(
		from_flat.cross(to_flat).dot(Vector3.UP),
		from_flat.dot(to_flat)
	) / horizontal_distance

	assert_float(line[2]["signed_curvature"]).is_equal_approx(
		expected_curvature,
		0.0001
	)


func _samples_for_curvatures(
	curvatures: Array,
	spacing: float = 10.0
) -> Array[Dictionary]:
	var samples: Array[Dictionary] = []
	for index in curvatures.size():
		var signed_curvature: float = curvatures[index]
		var distance := index * spacing
		samples.append({
			"position": Vector3(0.0, 0.0, distance),
			"tangent": Vector3.BACK,
			"curvature": absf(signed_curvature),
			"signed_curvature": signed_curvature,
			"distance": distance,
			"index": index,
		})
	return samples
