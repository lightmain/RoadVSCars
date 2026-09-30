class_name RoadPathTest
extends GdUnitTestSuite

const RoadPathScript = preload("res://Scripts/Driving/road_path.gd")


func test_resamples_straight_input_at_fixed_spacing() -> void:
	var path = RoadPathScript.new(2.0)
	path.reset(Vector3.ZERO, Vector3.FORWARD)

	path.append_control_point(Vector3(0.0, 0.0, 5.1), Vector3.FORWARD)
	path.append_control_point(Vector3(0.0, 0.0, 8.2), Vector3.FORWARD)

	var samples: Array = path.get_samples()
	assert_int(samples.size()).is_equal(5)
	for index in range(samples.size()):
		assert_vector(samples[index]["position"]).is_equal_approx(
			Vector3(0.0, 0.0, index * 2.0),
			Vector3.ONE * 0.001
		)
		assert_float(samples[index]["distance"]).is_equal_approx(index * 2.0, 0.001)
		assert_int(samples[index]["index"]).is_equal(index)


func test_projects_onto_path_without_using_world_z_progress() -> void:
	var path = RoadPathScript.new(2.0)
	path.reset(Vector3.ZERO, Vector3.RIGHT)
	path.append_control_point(Vector3(10.0, 0.0, 0.0), Vector3.RIGHT)

	var projection: Dictionary = path.project(Vector3(5.0, 0.0, 3.0), 0)

	assert_bool(projection["valid"]).is_true()
	assert_vector(projection["position"]).is_equal_approx(
		Vector3(5.0, 0.0, 0.0),
		Vector3.ONE * 0.001
	)
	assert_vector(projection["tangent"]).is_equal_approx(
		Vector3.RIGHT,
		Vector3.ONE * 0.001
	)
	assert_float(projection["distance"]).is_equal_approx(5.0, 0.001)


func test_samples_a_lookahead_target_by_arc_length() -> void:
	var path = RoadPathScript.new(2.0)
	path.reset(Vector3.ZERO, Vector3.FORWARD)
	path.append_control_point(Vector3(0.0, 0.0, 10.0), Vector3.FORWARD)
	path.append_control_point(Vector3(6.0, 0.0, 10.0), Vector3.RIGHT)

	var target: Dictionary = path.sample_at_distance(13.0)

	assert_bool(target["valid"]).is_true()
	assert_vector(target["position"]).is_equal_approx(
		Vector3(3.0, 0.0, 10.0),
		Vector3.ONE * 0.001
	)
	assert_float(target["distance"]).is_equal_approx(13.0, 0.001)


func test_distance_stays_uniform_when_a_sample_crosses_a_corner() -> void:
	var path = RoadPathScript.new(2.0)
	path.reset(Vector3.ZERO, Vector3.FORWARD)
	path.append_control_point(Vector3(0.0, 0.0, 3.0), Vector3.FORWARD)
	path.append_control_point(Vector3(3.0, 0.0, 3.0), Vector3.RIGHT)

	var samples: Array = path.get_samples()
	assert_vector(samples[2]["position"]).is_equal_approx(
		Vector3(1.0, 0.0, 3.0),
		Vector3.ONE * 0.001
	)
	assert_float(samples[2]["distance"]).is_equal_approx(4.0, 0.001)


func test_curvature_is_recorded_when_heading_changes() -> void:
	var path = RoadPathScript.new(2.0)
	path.reset(Vector3.ZERO, Vector3.FORWARD)
	path.append_control_point(Vector3(0.0, 0.0, 6.0), Vector3.FORWARD)
	path.append_control_point(Vector3(6.0, 0.0, 6.0), Vector3.RIGHT)

	var max_curvature: float = path.max_curvature_between(4.0, 12.0)

	assert_float(max_curvature).is_greater(0.1)


func test_mirrored_turns_have_opposite_signed_curvature() -> void:
	var right_path = RoadPathScript.new(1.0)
	right_path.reset(Vector3.ZERO, Vector3.BACK)
	right_path.append_control_point(Vector3(0.0, 0.0, 4.0), Vector3.BACK)
	right_path.append_control_point(
		Vector3(4.0, 0.0, 8.0),
		Vector3(1.0, 0.0, 1.0)
	)
	var left_path = RoadPathScript.new(1.0)
	left_path.reset(Vector3.ZERO, Vector3.BACK)
	left_path.append_control_point(Vector3(0.0, 0.0, 4.0), Vector3.BACK)
	left_path.append_control_point(
		Vector3(-4.0, 0.0, 8.0),
		Vector3(-1.0, 0.0, 1.0)
	)

	var right_turn: Dictionary = right_path.sample_at_distance(7.0)
	var left_turn: Dictionary = left_path.sample_at_distance(7.0)

	assert_float(right_turn["signed_curvature"]).is_greater(0.0)
	assert_float(left_turn["signed_curvature"]).is_less(0.0)
	assert_float(right_turn["curvature"]).is_equal_approx(
		absf(right_turn["signed_curvature"]),
		0.0001
	)
	assert_float(left_turn["curvature"]).is_equal_approx(
		absf(left_turn["signed_curvature"]),
		0.0001
	)


func test_s_curve_contains_both_signed_curvature_directions() -> void:
	var path = RoadPathScript.new(1.0)
	path.reset(Vector3.ZERO, Vector3.BACK)
	path.append_control_point(Vector3(0.0, 0.0, 4.0), Vector3.BACK)
	path.append_control_point(
		Vector3(4.0, 0.0, 8.0),
		Vector3(1.0, 0.0, 1.0)
	)
	path.append_control_point(
		Vector3(4.0, 0.0, 12.0),
		Vector3(-1.0, 0.0, 1.0)
	)

	var profile: Array = path.get_curvature_profile_between(
		0.0,
		path.get_end_distance()
	)
	var has_right_turn := false
	var has_left_turn := false
	for point in profile:
		has_right_turn = (
			has_right_turn or point["signed_curvature"] > 0.0001
		)
		has_left_turn = has_left_turn or point["signed_curvature"] < -0.0001

	assert_bool(has_right_turn).is_true()
	assert_bool(has_left_turn).is_true()


func test_projection_returns_signed_road_coordinates() -> void:
	var path = RoadPathScript.new(1.0)
	path.reset(Vector3.ZERO, Vector3.BACK)
	path.append_control_point(Vector3(0.0, 0.0, 10.0), Vector3.BACK)

	var right_projection: Dictionary = path.project(
		Vector3(3.0, 0.0, 5.0)
	)
	var left_projection: Dictionary = path.project(
		Vector3(-2.0, 0.0, 5.0)
	)

	assert_float(right_projection["s"]).is_equal_approx(5.0, 0.001)
	assert_float(right_projection["distance"]).is_equal_approx(5.0, 0.001)
	assert_float(right_projection["d"]).is_equal_approx(3.0, 0.001)
	assert_float(left_projection["d"]).is_equal_approx(-2.0, 0.001)


func test_projection_coordinates_stay_continuous_after_pruning() -> void:
	var path = RoadPathScript.new(1.0)
	path.reset(Vector3.ZERO, Vector3.BACK)
	path.append_control_point(Vector3(0.0, 0.0, 20.0), Vector3.BACK)
	var before: Dictionary = path.project(Vector3(1.5, 0.0, 9.25))

	path.prune_before_distance(8.0)
	var after: Dictionary = path.project(
		Vector3(1.5, 0.0, 9.25),
		before["segment_index"]
	)

	assert_float(after["s"]).is_equal_approx(before["s"], 0.001)
	assert_float(after["d"]).is_equal_approx(before["d"], 0.001)
	assert_int(after["segment_index"]).is_equal(before["segment_index"])


func test_degenerate_path_queries_return_finite_road_coordinates() -> void:
	var path = RoadPathScript.new(1.0)
	path.reset(Vector3.ZERO, Vector3.UP)
	path.append_control_point(Vector3.ZERO, Vector3.ZERO)

	var projection: Dictionary = path.project(Vector3(3.0, 2.0, 1.0))
	var sample: Dictionary = path.sample_at_distance(4.0)

	assert_float(projection["s"]).is_equal(0.0)
	assert_float(projection["d"]).is_equal(0.0)
	assert_float(projection["signed_curvature"]).is_equal(0.0)
	assert_bool(is_finite(projection["d"])).is_true()
	assert_float(sample["signed_curvature"]).is_equal(0.0)


func test_curvature_profile_contains_distances_inside_requested_horizon() -> void:
	var path = RoadPathScript.new(2.0)
	path.reset(Vector3.ZERO, Vector3.FORWARD)
	path.append_control_point(Vector3(0.0, 0.0, 6.0), Vector3.FORWARD)
	path.append_control_point(Vector3(6.0, 0.0, 6.0), Vector3.RIGHT)

	var profile: Array = path.get_curvature_profile_between(5.0, 11.0)

	assert_bool(profile.is_empty()).is_false()
	for point in profile:
		assert_float(point["distance"]).is_greater_equal(5.0)
		assert_float(point["distance"]).is_less_equal(11.0)
	assert_float(profile.front()["distance"]).is_less_equal(
		profile.back()["distance"]
	)


func test_sample_range_keeps_one_context_point_on_each_side() -> void:
	var path = RoadPathScript.new(2.0)
	path.reset(Vector3.ZERO, Vector3.BACK)
	path.append_control_point(Vector3(0.0, 0.0, 10.0), Vector3.BACK)

	var samples: Array = path.get_samples_between(3.0, 7.0)

	assert_int(samples.size()).is_equal(4)
	assert_float(samples[0]["distance"]).is_equal_approx(2.0, 0.001)
	assert_float(samples[1]["distance"]).is_equal_approx(4.0, 0.001)
	assert_float(samples[2]["distance"]).is_equal_approx(6.0, 0.001)
	assert_float(samples[3]["distance"]).is_equal_approx(8.0, 0.001)


func test_pruning_keeps_one_sample_before_requested_distance() -> void:
	var path = RoadPathScript.new(2.0)
	path.reset(Vector3.ZERO, Vector3.FORWARD)
	path.append_control_point(Vector3(0.0, 0.0, 12.0), Vector3.FORWARD)

	path.prune_before_distance(7.0)

	var samples: Array = path.get_samples()
	assert_float(samples.front()["distance"]).is_equal_approx(6.0, 0.001)
	assert_int(samples.front()["index"]).is_equal(3)
	assert_float(samples.back()["distance"]).is_equal_approx(12.0, 0.001)


func test_empty_path_queries_return_invalid_results() -> void:
	var path = RoadPathScript.new(2.0)

	assert_bool(path.project(Vector3.ZERO, 0)["valid"]).is_false()
	assert_bool(path.sample_at_distance(5.0)["valid"]).is_false()
	assert_float(path.max_curvature_between(0.0, 10.0)).is_equal(0.0)
