class_name MpcPathController
extends "res://Scripts/Driving/path_controller.gd"

const BicycleModel = preload(
	"res://Scripts/Driving/kinematic_bicycle_model.gd"
)
const MAX_HORIZON_STEPS: int = 12
const MAX_CANDIDATES: int = 15
const MAX_TRAJECTORY_POINTS: int = 64
const MIN_UPDATE_INTERVAL: float = 0.05
const COMMAND_CANDIDATES: Array[Vector2] = [
	Vector2(0.0, 0.0),
	Vector2(-0.5, 0.0),
	Vector2(0.5, 0.0),
	Vector2(0.0, 1.0),
	Vector2(0.0, -1.0),
	Vector2(-0.5, 1.0),
	Vector2(0.5, 1.0),
	Vector2(-0.5, -1.0),
	Vector2(0.5, -1.0),
	Vector2(-1.0, 0.0),
	Vector2(1.0, 0.0),
	Vector2(-1.0, 1.0),
	Vector2(1.0, 1.0),
	Vector2(-1.0, -1.0),
	Vector2(1.0, -1.0),
]

var horizon_steps: int = 6
var max_candidate_count: int = MAX_CANDIDATES
var prediction_step: float = 0.15
var update_interval: float = 0.1
var max_acceleration: float = 8.0
var max_deceleration: float = 12.0
var path_error_weight: float = 2.0
var heading_error_weight: float = 1.5
var speed_error_weight: float = 0.08
var control_weight: float = 0.05
var steering_change_weight: float = 0.15
var road_edge_weight: float = 20.0

var _elapsed: float = INF
var _previous_steering: float = 0.0
var _held_command: Dictionary = {}


func controller_id() -> StringName:
	return &"mpc"


func calculate(input: Dictionary) -> Dictionary:
	var trajectory := _bounded_trajectory(input)
	var target := _target_from_trajectory(
		trajectory,
		_finite_float(input.get("target_s", 0.0))
	)
	if target.is_empty() or trajectory.is_empty():
		_held_command.clear()
		return _neutral_result(input)

	_elapsed += maxf(_finite_float(input.get("delta", 0.0)), 0.0)
	if (
		not _held_command.is_empty()
		and _elapsed < maxf(
			_finite_float(update_interval),
			MIN_UPDATE_INTERVAL
		)
	):
		var held := _held_command.duplicate(true)
		held["planned"] = false
		held["planning_time_usec"] = 0
		return held

	var planning_started := Time.get_ticks_usec()
	var steps := clampi(horizon_steps, 1, MAX_HORIZON_STEPS)
	var configured_candidate_limit := clampi(
		max_candidate_count,
		1,
		MAX_CANDIDATES
	)
	var candidate_limit := configured_candidate_limit
	if candidate_limit > 1 and candidate_limit % 2 == 0:
		candidate_limit -= 1
	var initial_state := _initial_state(input)
	var wheel_base := maxf(
		_finite_float(input.get("wheel_base", 0.0)),
		0.0001
	)
	var max_steer_angle := maxf(
		_finite_float(input.get("max_steer_angle", 0.0)),
		0.0
	)
	var best_cost := INF
	var best_steering := 0.0
	var best_longitudinal := 0.0
	var candidate_count := 0
	for candidate_index in candidate_limit:
		var candidate := COMMAND_CANDIDATES[candidate_index]
		candidate_count += 1
		var cost := _candidate_cost(
			initial_state,
			trajectory,
			candidate.x,
			candidate.y,
			steps,
			wheel_base,
			max_steer_angle,
			input
		)
		if cost < best_cost:
			best_cost = cost
			best_steering = candidate.x
			best_longitudinal = candidate.y

	var command := sanitize_command({
		"steering": best_steering,
		"throttle": maxf(best_longitudinal, 0.0),
		"brake": maxf(-best_longitudinal, 0.0),
		"target_speed": _finite_float(target.get("target_speed", 0.0)),
		"path_distance": _finite_float(input.get("current_s", 0.0)),
		"controller_id": controller_id(),
	})
	command["candidate_count"] = candidate_count
	command["prediction_steps"] = steps
	command["trajectory_point_count"] = trajectory.size()
	command["planning_time_usec"] = (
		Time.get_ticks_usec() - planning_started
	)
	command["planned"] = true
	_previous_steering = command["steering"]
	_held_command = command.duplicate(true)
	_elapsed = 0.0
	return command


func _candidate_cost(
	initial_state: Dictionary,
	trajectory: Array[Dictionary],
	steering: float,
	longitudinal: float,
	steps: int,
	wheel_base: float,
	max_steer_angle: float,
	input: Dictionary
) -> float:
	var state := initial_state.duplicate(true)
	var safe_max_acceleration := maxf(
		_finite_float(max_acceleration),
		0.0
	)
	var safe_max_deceleration := maxf(
		_finite_float(max_deceleration),
		0.0
	)
	var acceleration := (
		longitudinal * safe_max_acceleration
		if longitudinal >= 0.0
		else longitudinal * safe_max_deceleration
	)
	var step_delta := clampf(_finite_float(prediction_step), 0.01, 1.0)
	var cost := (
		control_weight * (steering * steering + longitudinal * longitudinal)
		+ steering_change_weight
		* (steering - _previous_steering) ** 2
	)
	for _step in steps:
		state = BicycleModel.predict(
			state,
			steering,
			acceleration,
			step_delta,
			wheel_base,
			max_steer_angle
		)
		var target := _nearest_point(state["position"], trajectory)
		cost += _state_cost(state, target, input)
	return cost


func _state_cost(
	state: Dictionary,
	target: Dictionary,
	input: Dictionary
) -> float:
	var position: Vector3 = state["position"]
	var target_position := _finite_vector(
		target.get("position", Vector3.ZERO)
	)
	var horizontal_error := Vector2(
		position.x - target_position.x,
		position.z - target_position.z
	)
	var tangent := _finite_vector(
		target.get("tangent", Vector3.BACK)
	)
	var target_heading := atan2(tangent.x, tangent.z)
	var heading_error := wrapf(
		_finite_float(state.get("heading", 0.0)) - target_heading,
		-PI,
		PI
	)
	var speed_error := (
		_finite_float(state.get("speed", 0.0))
		- maxf(_finite_float(target.get("target_speed", 0.0)), 0.0)
	)
	var edge_excess := _road_edge_excess(
		position,
		target,
		maxf(_finite_float(input.get("road_offset_limit", 0.0)), 0.0)
	)
	return (
		path_error_weight * horizontal_error.length_squared()
		+ heading_error_weight * heading_error * heading_error
		+ speed_error_weight * speed_error * speed_error
		+ road_edge_weight * edge_excess * edge_excess
	)


func _road_edge_excess(
	position: Vector3,
	target: Dictionary,
	offset_limit: float
) -> float:
	if offset_limit <= 0.0:
		return 0.0
	var tangent := _finite_vector(
		target.get("road_tangent", target.get("tangent", Vector3.BACK))
	)
	var road_right := Vector3.UP.cross(tangent)
	if road_right.length_squared() <= MIN_VECTOR_LENGTH:
		return 0.0
	road_right = road_right.normalized()
	var target_position := _finite_vector(
		target.get("position", Vector3.ZERO)
	)
	var target_offset := _finite_float(
		target.get("lateral_offset", 0.0)
	)
	var center_position := target_position - road_right * target_offset
	var road_offset := (position - center_position).dot(road_right)
	return maxf(absf(road_offset) - offset_limit, 0.0)


func _nearest_point(
	position: Vector3,
	trajectory: Array[Dictionary]
) -> Dictionary:
	var nearest: Dictionary = trajectory.front()
	var nearest_distance := INF
	for point in trajectory:
		var target_position := _finite_vector(
			point.get("position", Vector3.ZERO)
		)
		var distance := Vector2(
			position.x - target_position.x,
			position.z - target_position.z
		).length_squared()
		if distance < nearest_distance:
			nearest_distance = distance
			nearest = point
	return nearest


func _bounded_trajectory(input: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var value: Variant = input.get("trajectory", [])
	if not value is Array:
		return result
	var trajectory: Array = value
	for index in mini(trajectory.size(), MAX_TRAJECTORY_POINTS):
		if trajectory[index] is Dictionary:
			result.append(trajectory[index])
	return result


func _target_from_trajectory(
	trajectory: Array[Dictionary],
	target_s: float
) -> Dictionary:
	var fallback: Dictionary = {}
	for point in trajectory:
		fallback = point
		var point_s := _finite_float(
			point.get("s", point.get("distance", 0.0))
		)
		if point_s >= target_s:
			return point
	return fallback


func _initial_state(input: Dictionary) -> Dictionary:
	var forward := _finite_vector(
		input.get("vehicle_forward", Vector3.BACK)
	)
	var heading := 0.0
	if Vector2(forward.x, forward.z).length_squared() > MIN_VECTOR_LENGTH:
		heading = atan2(forward.x, forward.z)
	return {
		"position": _finite_vector(
			input.get("vehicle_position", Vector3.ZERO)
		),
		"heading": heading,
		"speed": maxf(_finite_float(input.get("speed", 0.0)), 0.0),
	}


func _neutral_result(input: Dictionary) -> Dictionary:
	var command := neutral_command(
		controller_id(),
		_finite_float(input.get("current_s", 0.0))
	)
	command["candidate_count"] = 0
	command["prediction_steps"] = 0
	command["trajectory_point_count"] = 0
	command["planning_time_usec"] = 0
	command["planned"] = false
	return command
