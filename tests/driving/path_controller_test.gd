class_name PathControllerTest
extends GdUnitTestSuite

const PurePursuitController = preload(
	"res://Scripts/Driving/pure_pursuit_controller.gd"
)
const FeedforwardFeedbackController = preload(
	"res://Scripts/Driving/feedforward_feedback_controller.gd"
)
const MpcPathController = preload(
	"res://Scripts/Driving/mpc_path_controller.gd"
)
const BasicAIScript = preload("res://Scenes/Entities/basic_ai.gd")
const BasicVehicleScene = preload("res://Scenes/Entities/BasicVehicle.tscn")
const DynamicRoadScript = preload("res://Scenes/Levels/dynamic_road.gd")
const RoadPathScript = preload("res://Scripts/Driving/road_path.gd")


func test_controllers_follow_the_same_bounded_command_contract() -> void:
	for controller in _controllers():
		var command: Dictionary = controller.calculate(_controller_input())

		assert_bool(is_finite(command["steering"])).is_true()
		assert_bool(is_finite(command["throttle"])).is_true()
		assert_bool(is_finite(command["brake"])).is_true()
		assert_float(absf(command["steering"])).is_less_equal(1.0)
		assert_float(command["throttle"]).is_between(0.0, 1.0)
		assert_float(command["brake"]).is_between(0.0, 1.0)
		assert_bool(
			command["throttle"] <= 0.0 or command["brake"] <= 0.0
		).is_true()
		assert_bool(command["controller_id"] != &"").is_true()


func test_controllers_return_neutral_finite_commands_for_empty_input() -> void:
	for controller in _controllers():
		var command: Dictionary = controller.calculate({
			"trajectory": [],
			"speed": NAN,
			"target_s": INF,
		})

		assert_float(command["steering"]).is_equal(0.0)
		assert_float(command["throttle"]).is_equal(0.0)
		assert_float(command["brake"]).is_equal(0.0)
		assert_bool(is_finite(command["target_speed"])).is_true()


func test_pure_pursuit_steers_toward_the_trajectory_target() -> void:
	var controller = PurePursuitController.new()
	var input := _controller_input()
	input["trajectory"][1]["position"] = Vector3(3.0, 0.0, 10.0)

	var command: Dictionary = controller.calculate(input)

	assert_float(command["steering"]).is_less(0.0)
	assert_str(command["controller_id"]).is_equal("pure_pursuit")


func test_feedforward_steering_matches_signed_curvature_direction() -> void:
	var controller = FeedforwardFeedbackController.new()
	var right_input := _controller_input()
	right_input["trajectory"][1]["signed_curvature"] = 0.08
	right_input["trajectory"][1]["curvature"] = 0.08
	var left_input := _controller_input()
	left_input["trajectory"][1]["signed_curvature"] = -0.08
	left_input["trajectory"][1]["curvature"] = 0.08

	var right_command: Dictionary = controller.calculate(right_input)
	var left_command: Dictionary = controller.calculate(left_input)

	assert_float(right_command["steering"]).is_less(0.0)
	assert_float(left_command["steering"]).is_greater(0.0)
	assert_float(right_command["steering"]).is_equal_approx(
		-left_command["steering"],
		0.0001
	)


func test_feedback_corrects_lateral_and_heading_error() -> void:
	var controller = FeedforwardFeedbackController.new()
	var right_of_line := _controller_input()
	right_of_line["lateral_error"] = 2.0
	var pointing_right := _controller_input()
	pointing_right["heading_error"] = 0.2

	var lateral_command: Dictionary = controller.calculate(right_of_line)
	var heading_command: Dictionary = controller.calculate(pointing_right)

	assert_float(lateral_command["steering"]).is_greater(0.0)
	assert_float(heading_command["steering"]).is_greater(0.0)


func test_feedforward_feedback_is_stable_at_zero_error() -> void:
	var controller = FeedforwardFeedbackController.new()
	var input := _controller_input()

	for iteration in 5:
		var command: Dictionary = controller.calculate(input)
		assert_float(command["steering"]).is_equal_approx(0.0, 0.0001)


func test_speed_control_never_requests_throttle_and_brake_together() -> void:
	for controller in _controllers():
		var accelerate_input := _controller_input()
		accelerate_input["speed"] = 5.0
		var brake_input := _controller_input()
		brake_input["speed"] = 40.0

		var accelerate: Dictionary = controller.calculate(accelerate_input)
		var brake: Dictionary = controller.calculate(brake_input)

		assert_float(accelerate["throttle"]).is_greater(0.0)
		assert_float(accelerate["brake"]).is_equal(0.0)
		assert_float(brake["throttle"]).is_equal(0.0)
		assert_float(brake["brake"]).is_greater(0.0)


func test_basic_ai_exposes_explicit_controller_selection() -> void:
	var ai = auto_free(BasicAIScript.new())

	assert_str(ai.get_controller_id()).is_equal("pure_pursuit")
	ai.controller_mode = ai.CONTROLLER_FEEDFORWARD_FEEDBACK
	assert_str(ai.get_controller_id()).is_equal("feedforward_feedback")
	ai.controller_mode = ai.CONTROLLER_MPC
	assert_str(ai.get_controller_id()).is_equal("mpc")


func test_racing_line_mode_replaces_the_fixed_lateral_offset() -> void:
	var path = RoadPathScript.new(1.0)
	path.reset(Vector3.ZERO, Vector3.BACK)
	path.append_control_point(Vector3(0.0, 0.0, 10.0), Vector3.BACK)
	var ai = auto_free(BasicAIScript.new())
	ai.target_lateral_offset = 4.0

	var fixed_line: Array = ai._build_trajectory(
		path,
		20.0,
		5.0,
		30.0,
		0.1
	)
	ai.racing_line_enabled = true
	var racing_line: Array = ai._build_trajectory(
		path,
		20.0,
		5.0,
		30.0,
		0.1
	)

	assert_float(fixed_line.back()["lateral_offset"]).is_equal_approx(
		4.0,
		0.001
	)
	assert_float(racing_line.back()["lateral_offset"]).is_equal_approx(
		0.0,
		0.001
	)
	assert_vector(fixed_line.back()["road_tangent"]).is_equal_approx(
		Vector3.BACK,
		Vector3.ONE * 0.001
	)


func test_feedback_heading_uses_the_active_racing_line_tangent() -> void:
	var vehicle: BasicVehicle = auto_free(BasicVehicleScene.instantiate())
	var road: DynamicRoad = auto_free(DynamicRoadScript.new())
	var path = RoadPathScript.new(2.0)
	path.reset(Vector3.ZERO, Vector3.BACK)
	path.append_control_point(Vector3(0.0, 0.0, 30.0), Vector3.BACK)
	road.road_path = path
	road.road_width = 40.0
	vehicle.dynamic_road = road
	add_child(vehicle)
	vehicle.set_physics_process(false)
	var ai: BasicAI = vehicle.ai
	var line_tangent := Vector3(1.0, 0.0, 1.0).normalized()
	ai.controller_mode = ai.CONTROLLER_FEEDFORWARD_FEEDBACK
	ai.racing_line_enabled = true
	ai.minimum_lookahead = 10.0
	ai.maximum_lookahead = 10.0
	ai.wheel_base = 0.0
	ai.lateral_error_gain = 0.0
	ai.heading_error_gain = 1.0
	ai._racing_line_elapsed = 0.0
	ai._racing_line_trajectory = [
		_trajectory_point(0.0, Vector3.ZERO, line_tangent),
		_trajectory_point(
			10.0,
			Vector3(10.0, 0.0, 10.0),
			line_tangent
		),
	]

	var command: Dictionary = ai.get_control(0.016)

	assert_float(command["steering"]).is_less(0.0)


func _controllers() -> Array:
	var mpc = MpcPathController.new()
	return [
		PurePursuitController.new(),
		FeedforwardFeedbackController.new(),
		mpc,
	]


func _controller_input() -> Dictionary:
	return {
		"trajectory": [
			_trajectory_point(0.0, Vector3.ZERO),
			_trajectory_point(10.0, Vector3(0.0, 0.0, 10.0)),
		],
		"target_s": 10.0,
		"current_s": 0.0,
		"vehicle_position": Vector3.ZERO,
		"vehicle_forward": Vector3.BACK,
		"speed": 10.0,
		"speed_integral": 0.0,
		"wheel_base": 3.0,
		"max_steer_angle": deg_to_rad(40.0),
		"max_lateral_accel": 9.0,
		"speed_kp": 0.1,
		"speed_ki": 0.02,
		"brake_gain": 1.2,
		"lateral_error": 0.0,
		"heading_error": 0.0,
		"delta": 1.0,
	}


func _trajectory_point(
	distance: float,
	position: Vector3,
	tangent: Vector3 = Vector3.BACK
) -> Dictionary:
	return {
		"position": position,
		"tangent": tangent,
		"road_tangent": Vector3.BACK,
		"curvature": 0.0,
		"signed_curvature": 0.0,
		"distance": distance,
		"s": distance,
		"lateral_offset": 0.0,
		"target_speed": 30.0,
	}
