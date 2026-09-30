class_name MpcPathControllerTest
extends GdUnitTestSuite

const KinematicBicycleModel = preload(
	"res://Scripts/Driving/kinematic_bicycle_model.gd"
)
const MpcPathController = preload(
	"res://Scripts/Driving/mpc_path_controller.gd"
)


func test_bicycle_model_predicts_straight_motion() -> void:
	var state: Dictionary = KinematicBicycleModel.predict(
		{
			"position": Vector3.ZERO,
			"heading": 0.0,
			"speed": 10.0,
		},
		0.0,
		0.0,
		1.0,
		3.0,
		deg_to_rad(40.0)
	)

	assert_vector(state["position"]).is_equal_approx(
		Vector3(0.0, 0.0, 10.0),
		Vector3.ONE * 0.001
	)
	assert_float(state["heading"]).is_equal_approx(0.0, 0.001)
	assert_float(state["speed"]).is_equal_approx(10.0, 0.001)


func test_bicycle_model_mirrors_left_and_right_steering() -> void:
	var input_state := {
		"position": Vector3.ZERO,
		"heading": 0.0,
		"speed": 15.0,
	}
	var left: Dictionary = KinematicBicycleModel.predict(
		input_state,
		1.0,
		0.0,
		0.2,
		3.0,
		deg_to_rad(40.0)
	)
	var right: Dictionary = KinematicBicycleModel.predict(
		input_state,
		-1.0,
		0.0,
		0.2,
		3.0,
		deg_to_rad(40.0)
	)

	assert_float(left["position"].x).is_less(0.0)
	assert_float(right["position"].x).is_greater(0.0)
	assert_float(left["position"].x).is_equal_approx(
		-right["position"].x,
		0.001
	)


func test_bicycle_model_sanitizes_degenerate_input() -> void:
	var state: Dictionary = KinematicBicycleModel.predict(
		{
			"position": Vector3(NAN, INF, NAN),
			"heading": NAN,
			"speed": INF,
		},
		NAN,
		INF,
		-1.0,
		0.0,
		NAN
	)

	assert_bool(state["position"].is_finite()).is_true()
	assert_bool(is_finite(state["heading"])).is_true()
	assert_bool(is_finite(state["speed"])).is_true()


func test_mpc_search_is_deterministic_and_bounded() -> void:
	var first = MpcPathController.new()
	var second = MpcPathController.new()
	first.horizon_steps = 100
	second.horizon_steps = 100
	first.max_candidate_count = 4
	second.max_candidate_count = 4
	var input := _controller_input()
	for index in 100:
		input["trajectory"].append(_trajectory_point(
			40.0 + index * 10.0,
			Vector3(0.0, 0.0, 40.0 + index * 10.0)
		))

	var first_command: Dictionary = first.calculate(input)
	var second_command: Dictionary = second.calculate(input)

	assert_float(first_command["steering"]).is_equal_approx(
		second_command["steering"],
		0.0001
	)
	assert_float(first_command["throttle"]).is_equal_approx(
		second_command["throttle"],
		0.0001
	)
	assert_int(first_command["candidate_count"]).is_equal(3)
	assert_int(first_command["candidate_count"]).is_less_equal(
		first.max_candidate_count
	)
	assert_int(first_command["prediction_steps"]).is_equal(12)
	assert_int(first_command["trajectory_point_count"]).is_equal(64)


func test_mpc_steers_toward_an_offset_trajectory() -> void:
	var right_controller = MpcPathController.new()
	var left_controller = MpcPathController.new()
	var right_input := _controller_input()
	var left_input := _controller_input()
	for point in right_input["trajectory"]:
		point["position"].x = 5.0
		point["lateral_offset"] = 5.0
	for point in left_input["trajectory"]:
		point["position"].x = -5.0
		point["lateral_offset"] = -5.0

	var right_command: Dictionary = right_controller.calculate(right_input)
	var left_command: Dictionary = left_controller.calculate(left_input)

	assert_float(right_command["steering"]).is_less(0.0)
	assert_float(left_command["steering"]).is_greater(0.0)
	assert_float(right_command["steering"]).is_equal_approx(
		-left_command["steering"],
		0.0001
	)


func test_mpc_heading_cost_uses_the_planned_trajectory_tangent() -> void:
	var controller = MpcPathController.new()
	var line_tangent := Vector3(1.0, 0.0, 1.0).normalized()
	var target := _trajectory_point(0.0, Vector3.ZERO)
	target["tangent"] = line_tangent
	target["road_tangent"] = Vector3.BACK
	target["target_speed"] = 10.0
	var line_aligned_state := {
		"position": Vector3.ZERO,
		"heading": atan2(line_tangent.x, line_tangent.z),
		"speed": 10.0,
	}
	var road_aligned_state := {
		"position": Vector3.ZERO,
		"heading": 0.0,
		"speed": 10.0,
	}

	var line_aligned_cost: float = controller._state_cost(
		line_aligned_state,
		target,
		{}
	)
	var road_aligned_cost: float = controller._state_cost(
		road_aligned_state,
		target,
		{}
	)

	assert_float(line_aligned_cost).is_less(road_aligned_cost)


func test_mpc_road_edge_cost_uses_the_centerline_tangent() -> void:
	var controller = MpcPathController.new()
	var target := _trajectory_point(0.0, Vector3(2.0, 0.0, 0.0))
	target["tangent"] = Vector3(1.0, 0.0, 1.0).normalized()
	target["road_tangent"] = Vector3.BACK
	target["lateral_offset"] = 2.0

	var excess: float = controller._road_edge_excess(
		Vector3(5.0, 0.0, 0.0),
		target,
		4.0
	)

	assert_float(excess).is_equal_approx(1.0, 0.0001)


func test_mpc_holds_command_between_planning_updates() -> void:
	var controller = MpcPathController.new()
	controller.update_interval = 1.0
	var first_input := _controller_input()
	first_input["delta"] = 1.0
	var first: Dictionary = controller.calculate(first_input)
	var changed_input := _controller_input()
	changed_input["delta"] = 0.1
	for point in changed_input["trajectory"]:
		point["position"].x = -8.0

	var held: Dictionary = controller.calculate(changed_input)

	assert_float(held["steering"]).is_equal_approx(
		first["steering"],
		0.0001
	)
	assert_float(held["throttle"]).is_equal_approx(
		first["throttle"],
		0.0001
	)
	assert_bool(held["planned"]).is_false()


func test_mpc_enforces_a_minimum_planning_interval() -> void:
	var controller = MpcPathController.new()
	controller.update_interval = 0.0
	var first_input := _controller_input()
	first_input["delta"] = 1.0
	var first: Dictionary = controller.calculate(first_input)
	var changed_input := _controller_input()
	changed_input["delta"] = 0.02
	for point in changed_input["trajectory"]:
		point["position"].x = -8.0

	var held: Dictionary = controller.calculate(changed_input)

	assert_float(held["steering"]).is_equal_approx(
		first["steering"],
		0.0001
	)
	assert_bool(held["planned"]).is_false()


func test_mpc_reports_neutral_for_an_empty_trajectory() -> void:
	var controller = MpcPathController.new()
	var command: Dictionary = controller.calculate({
		"trajectory": [],
		"current_s": NAN,
		"delta": 0.1,
	})

	assert_float(command["steering"]).is_equal(0.0)
	assert_float(command["throttle"]).is_equal(0.0)
	assert_float(command["brake"]).is_equal(0.0)
	assert_int(command["candidate_count"]).is_equal(0)


func _controller_input() -> Dictionary:
	return {
		"trajectory": [
			_trajectory_point(0.0, Vector3.ZERO),
			_trajectory_point(10.0, Vector3(0.0, 0.0, 10.0)),
			_trajectory_point(20.0, Vector3(0.0, 0.0, 20.0)),
			_trajectory_point(30.0, Vector3(0.0, 0.0, 30.0)),
		],
		"target_s": 10.0,
		"current_s": 0.0,
		"vehicle_position": Vector3.ZERO,
		"vehicle_forward": Vector3.BACK,
		"speed": 10.0,
		"wheel_base": 3.0,
		"max_steer_angle": deg_to_rad(40.0),
		"road_offset_limit": 7.0,
		"delta": 0.1,
	}


func _trajectory_point(distance: float, position: Vector3) -> Dictionary:
	return {
		"position": position,
		"tangent": Vector3.BACK,
		"road_tangent": Vector3.BACK,
		"curvature": 0.0,
		"signed_curvature": 0.0,
		"distance": distance,
		"s": distance,
		"lateral_offset": 0.0,
		"target_speed": 30.0,
	}
