class_name PurePursuitController
extends "res://Scripts/Driving/path_controller.gd"


func controller_id() -> StringName:
	return &"pure_pursuit"


func calculate(input: Dictionary) -> Dictionary:
	var target := _target_sample(input)
	if target.is_empty():
		return neutral_command(
			controller_id(),
			_finite_float(input.get("current_s", 0.0))
		)

	var wheel_base := maxf(
		_finite_float(input.get("wheel_base", 0.0)),
		0.0
	)
	var max_steer_angle := maxf(
		_finite_float(input.get("max_steer_angle", 0.0)),
		0.0
	)
	var speed := maxf(_finite_float(input.get("speed", 0.0)), 0.0)
	var steering := VehicleControlMath.pure_pursuit_steering(
		_local_target(input, target),
		wheel_base,
		max_steer_angle
	)
	steering = VehicleControlMath.limit_steering_for_speed(
		steering,
		speed,
		wheel_base,
		max_steer_angle,
		maxf(_finite_float(input.get("max_lateral_accel", 0.0)), 0.0)
	)
	return _build_command(steering, input, target)
