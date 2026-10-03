class_name BasicAI
extends Node

const VehicleControlMath = preload("res://Scripts/Driving/vehicle_control.gd")
const RacingLinePlannerMath = preload(
	"res://Scripts/Driving/racing_line_planner.gd"
)
const PurePursuitControllerScript = preload(
	"res://Scripts/Driving/pure_pursuit_controller.gd"
)
const FeedforwardFeedbackControllerScript = preload(
	"res://Scripts/Driving/feedforward_feedback_controller.gd"
)
const MpcPathControllerScript = preload(
	"res://Scripts/Driving/mpc_path_controller.gd"
)

const CONTROLLER_PURE_PURSUIT: int = 0
const CONTROLLER_FEEDFORWARD_FEEDBACK: int = 1
const CONTROLLER_MPC: int = 2

@export_group("Path Tracking")
@export var wheel_base: float = 3.3
@export var minimum_lookahead: float = 7.0
@export var maximum_lookahead: float = 24.0
@export var lookahead_time: float = 0.65
@export var curvature_horizon: float = 200.0
@export var target_lateral_offset: float = 0.0
@export var target_longitudinal_offset: float = 0.0

@export_group("Racing Line")
@export var racing_line_enabled: bool = false
@export var vehicle_half_width: float = 1.0
@export var racing_line_safety_margin: float = 2.0
@export var racing_line_max_offset_rate: float = 0.5
@export var racing_line_curvature_threshold: float = 0.001
@export var racing_line_update_interval: float = 0.1

@export_group("Controller")
@export_enum("Pure Pursuit", "Feedforward + Feedback", "MPC")
var controller_mode: int = CONTROLLER_PURE_PURSUIT
@export var lateral_error_gain: float = 0.12
@export var heading_error_gain: float = 1.0
@export_range(1, 12, 1) var mpc_horizon_steps: int = 6
@export_range(1, 15, 1) var mpc_max_candidate_count: int = 15
@export var mpc_prediction_step: float = 0.15
@export_range(0.05, 1.0, 0.01) var mpc_update_interval: float = 0.1

@export_group("Heading Recovery")
@export_range(0.0, 180.0, 1.0) var heading_recovery_enter_degrees: float = 80.0
@export_range(0.0, 180.0, 1.0) var heading_recovery_exit_degrees: float = 65.0
@export var heading_recovery_target_speed: float = 8.0

@export_group("Speed Planning")
@export var maximum_speed: float = 80.0
@export var maximum_lateral_acceleration: float = 9.0
@export_range(0.1, 1.0) var curve_speed_safety_factor: float = 0.6
@export var path_end_margin: float = 15.0
@export var comfortable_deceleration: float = 10.0

@export_group("Speed Control")
@export var speed_kp: float = 0.12
@export var speed_ki: float = 0.025
@export var speed_integral_limit: float = 12.0
@export var brake_gain: float = 1.4
@export var speed_deadband: float = 0.25

@onready var vehicle: RigidBody3D = get_parent() as RigidBody3D

var _path_distance: float = 0.0
var _path_index: int = 0
var _speed_integral: float = 0.0
var _previous_speed_error: float = 0.0
var _heading_recovery_active: bool = false
var _racing_line_offset: float = 0.0
var _racing_line_elapsed: float = INF
var _racing_line_trajectory: Array[Dictionary] = []
var _pure_pursuit_controller = PurePursuitControllerScript.new()
var _feedforward_feedback_controller = (
	FeedforwardFeedbackControllerScript.new()
)
var _mpc_controller = MpcPathControllerScript.new()
var command_diagnostics_enabled: bool = false
var _last_control_command: Dictionary = {}


func _ready() -> void:
	if not vehicle or not vehicle.has_method(&"get_maximum_steer_angle"):
		push_error("BasicAI: Compatible vehicle parent not found.")
		set_physics_process(false)


func get_control(delta: float) -> Dictionary:
	var neutral := _neutral_control()
	if not vehicle:
		return _record_command(neutral)
	var dynamic_road := vehicle.get(&"dynamic_road") as DynamicRoad
	if not dynamic_road:
		return _record_command(neutral)

	var path: RefCounted = dynamic_road.get_road_path()
	if not path or path.get_sample_count() < 2:
		_reset_speed_controller()
		return _record_command(neutral)

	var projection: Dictionary = path.project(vehicle.global_position, _path_index)
	if not projection["valid"]:
		_reset_speed_controller()
		return _record_command(neutral)

	_path_distance = maxf(_path_distance, projection["distance"])
	_path_index = maxi(_path_index, projection["segment_index"])

	var travel_speed := VehicleControlMath.travel_speed(vehicle.linear_velocity)
	var lookahead := clampf(
		minimum_lookahead + travel_speed * lookahead_time,
		minimum_lookahead,
		maximum_lookahead
	)
	var target_distance := maxf(
		_path_distance + lookahead + target_longitudinal_offset,
		_path_distance
	)
	var target_speed := _calculate_target_speed(path)
	var trajectory := _build_trajectory(
		path,
		dynamic_road.road_width,
		target_distance,
		target_speed,
		delta
	)
	var target := _trajectory_sample_at_or_after(
		trajectory,
		target_distance
	)
	if target.is_empty():
		_reset_speed_controller()
		return _record_command(neutral)

	var local_target := vehicle.to_local(target["position"])
	var recovery := VehicleControlMath.heading_recovery_control(
		local_target,
		_heading_recovery_active,
		deg_to_rad(heading_recovery_enter_degrees),
		deg_to_rad(heading_recovery_exit_degrees),
		target_speed,
		heading_recovery_target_speed
	)
	var next_recovery_active: bool = recovery["active"]
	if next_recovery_active != _heading_recovery_active:
		_reset_speed_controller()
	_heading_recovery_active = next_recovery_active
	if _heading_recovery_active:
		target_speed = recovery["target_speed"]

	var speed_error := target_speed - travel_speed
	_update_speed_integral(speed_error, delta)
	_set_trajectory_target_speed(trajectory, target_speed)
	var maximum_steer_angle := float(
		vehicle.call(&"get_maximum_steer_angle")
	)
	var current_line_point := _trajectory_sample_at_or_after(
		trajectory,
		_path_distance
	)
	var line_offset := 0.0
	var tracking_tangent: Vector3 = projection["tangent"]
	if not current_line_point.is_empty():
		line_offset = current_line_point["lateral_offset"]
		tracking_tangent = current_line_point.get(
			"tangent",
			tracking_tangent
		)
		if racing_line_enabled:
			_racing_line_offset = line_offset
	var controller = _selected_controller()
	var command: Dictionary = controller.calculate({
		"trajectory": trajectory,
		"target_s": target_distance,
		"current_s": _path_distance,
		"vehicle_position": vehicle.global_position,
		"vehicle_forward": vehicle.global_transform.basis.z,
		"local_target": local_target,
		"speed": travel_speed,
		"speed_integral": _speed_integral,
		"wheel_base": wheel_base,
		"max_steer_angle": maximum_steer_angle,
		"max_lateral_accel": maximum_lateral_acceleration,
		"speed_kp": speed_kp,
		"speed_ki": speed_ki,
		"brake_gain": brake_gain,
		"lateral_error": projection["d"] - line_offset,
		"heading_error": _signed_heading_error(
			tracking_tangent,
			vehicle.global_transform.basis.z
		),
		"road_offset_limit": maxf(
			dynamic_road.road_width * 0.5
			- vehicle_half_width
			- racing_line_safety_margin,
			0.0
		),
		"delta": delta,
	})
	if _heading_recovery_active:
		command["steering"] = recovery["steering"]
	command["planned_lateral_offset"] = line_offset
	return _record_command(command)


func get_controller_id() -> StringName:
	return _selected_controller().controller_id()


func get_last_control_command() -> Dictionary:
	return _last_control_command.duplicate(true)


func _record_command(command: Dictionary) -> Dictionary:
	if command_diagnostics_enabled:
		_last_control_command = command.duplicate(true)
	return command


func _build_trajectory(
	path: RefCounted,
	road_width: float,
	target_distance: float,
	target_speed: float,
	delta: float
) -> Array[Dictionary]:
	if not racing_line_enabled:
		_racing_line_trajectory.clear()
		_racing_line_offset = 0.0
		return _fixed_offset_trajectory(
			path,
			target_distance,
			target_speed
		)

	_racing_line_elapsed += maxf(delta, 0.0)
	var needs_update := (
		_racing_line_trajectory.is_empty()
		or _racing_line_elapsed >= maxf(racing_line_update_interval, 0.0)
		or target_distance
		> float(_racing_line_trajectory.back().get("s", 0.0))
	)
	if needs_update:
		var samples: Array = path.get_samples_between(
			_path_distance,
			_path_distance + curvature_horizon
		)
		var current_sample: Dictionary = path.sample_at_distance(
			_path_distance
		)
		while (
			not samples.is_empty()
			and float(samples.front()["distance"]) <= _path_distance
		):
			samples.pop_front()
		if current_sample["valid"]:
			samples.push_front(current_sample)
		_racing_line_trajectory = RacingLinePlannerMath.plan(
			samples,
			maxf(road_width, 0.0) * 0.5,
			vehicle_half_width,
			racing_line_safety_margin,
			_racing_line_offset,
			racing_line_max_offset_rate,
			racing_line_curvature_threshold,
			target_speed
		)
		_racing_line_elapsed = 0.0
	return _racing_line_trajectory


func _fixed_offset_trajectory(
	path: RefCounted,
	target_distance: float,
	target_speed: float
) -> Array[Dictionary]:
	var trajectory: Array[Dictionary] = []
	var current: Dictionary = path.sample_at_distance(_path_distance)
	var target: Dictionary = path.sample_at_distance(target_distance)
	if not current["valid"] or not target["valid"]:
		return trajectory
	trajectory.append(_offset_trajectory_sample(
		current,
		target_lateral_offset,
		target_speed
	))
	trajectory.append(_offset_trajectory_sample(
		target,
		target_lateral_offset,
		target_speed
	))
	return trajectory


func _offset_trajectory_sample(
	sample: Dictionary,
	lateral_offset: float,
	target_speed: float
) -> Dictionary:
	return {
		"position": VehicleControlMath.offset_path_target(
			sample["position"],
			sample["tangent"],
			lateral_offset
		),
		"tangent": sample["tangent"],
		"road_tangent": sample["tangent"],
		"curvature": sample["curvature"],
		"signed_curvature": sample["signed_curvature"],
		"distance": sample["distance"],
		"s": sample["distance"],
		"lateral_offset": lateral_offset,
		"target_speed": target_speed,
	}


func _trajectory_sample_at_or_after(
	trajectory: Array[Dictionary],
	distance: float
) -> Dictionary:
	var fallback: Dictionary = {}
	for point in trajectory:
		fallback = point
		if float(point["s"]) >= distance:
			return point
	return fallback


func _set_trajectory_target_speed(
	trajectory: Array[Dictionary],
	target_speed: float
) -> void:
	for point in trajectory:
		point["target_speed"] = target_speed


func _selected_controller() -> RefCounted:
	if controller_mode == CONTROLLER_FEEDFORWARD_FEEDBACK:
		_feedforward_feedback_controller.lateral_error_gain = (
			lateral_error_gain
		)
		_feedforward_feedback_controller.heading_error_gain = (
			heading_error_gain
		)
		return _feedforward_feedback_controller
	if controller_mode == CONTROLLER_MPC:
		_mpc_controller.horizon_steps = mpc_horizon_steps
		_mpc_controller.max_candidate_count = mpc_max_candidate_count
		_mpc_controller.prediction_step = mpc_prediction_step
		_mpc_controller.update_interval = mpc_update_interval
		return _mpc_controller
	return _pure_pursuit_controller


func _signed_heading_error(
	path_tangent: Vector3,
	vehicle_forward: Vector3
) -> float:
	var path_flat := Vector3(path_tangent.x, 0.0, path_tangent.z)
	var vehicle_flat := Vector3(vehicle_forward.x, 0.0, vehicle_forward.z)
	if path_flat.length_squared() <= 0.0001:
		return 0.0
	if vehicle_flat.length_squared() <= 0.0001:
		return 0.0
	path_flat = path_flat.normalized()
	vehicle_flat = vehicle_flat.normalized()
	return atan2(
		path_flat.cross(vehicle_flat).dot(Vector3.UP),
		path_flat.dot(vehicle_flat)
	)


func _calculate_target_speed(path: RefCounted) -> float:
	var horizon_end := _path_distance + curvature_horizon
	var curvature_profile: Array = path.get_curvature_profile_between(
		_path_distance,
		horizon_end
	)
	var curve_limit := INF
	for point in curvature_profile:
		var approach_limit := VehicleControlMath.curve_approach_speed_limit(
			point["curvature"],
			maximum_lateral_acceleration * curve_speed_safety_factor,
			point["distance"] - _path_distance,
			comfortable_deceleration
		)
		curve_limit = minf(curve_limit, approach_limit)

	var end_gap: float = maxf(path.get_end_distance() - _path_distance, 0.0)
	var distance_limit: float = VehicleControlMath.distance_target_speed(
		end_gap,
		path_end_margin,
		comfortable_deceleration,
		maximum_speed
	)
	var target_speed: float = distance_limit
	target_speed = minf(target_speed, curve_limit)
	return maxf(target_speed, 0.0)


func _update_speed_integral(speed_error: float, delta: float) -> void:
	if delta <= 0.0 or not is_finite(speed_error):
		return
	if absf(speed_error) <= speed_deadband:
		_speed_integral = move_toward(_speed_integral, 0.0, delta)
		_previous_speed_error = speed_error
		return
	if signf(speed_error) != signf(_previous_speed_error):
		_speed_integral = 0.0
	_speed_integral = clampf(
		_speed_integral + speed_error * delta,
		-speed_integral_limit,
		speed_integral_limit
	)
	_previous_speed_error = speed_error


func _reset_speed_controller() -> void:
	_speed_integral = 0.0
	_previous_speed_error = 0.0


func _neutral_control() -> Dictionary:
	return {
		"throttle": 0.0,
		"brake": 0.0,
		"steering": 0.0,
		"target_speed": 0.0,
		"path_distance": _path_distance,
		"controller_id": get_controller_id(),
		"planned_lateral_offset": 0.0,
	}
