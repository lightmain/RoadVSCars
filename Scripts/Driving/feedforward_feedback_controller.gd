class_name FeedforwardFeedbackController
extends "res://Scripts/Driving/path_controller.gd"

var lateral_error_gain: float = 0.12
var heading_error_gain: float = 1.0


func controller_id() -> StringName:
	return &"feedforward_feedback"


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
	var signed_curvature := _finite_float(
		target.get("signed_curvature", 0.0)
	)
	var steering := 0.0
	if max_steer_angle > 0.0:
		# Positive path curvature is rightward, while positive steering is left.
		steering = (
			-atan(wheel_base * signed_curvature) / max_steer_angle
			+ lateral_error_gain
			* _finite_float(input.get("lateral_error", 0.0))
			+ heading_error_gain
			* _finite_float(input.get("heading_error", 0.0))
		)

	var speed := maxf(_finite_float(input.get("speed", 0.0)), 0.0)
	steering = VehicleControlMath.limit_steering_for_speed(
		steering,
		speed,
		wheel_base,
		max_steer_angle,
		maxf(_finite_float(input.get("max_lateral_accel", 0.0)), 0.0)
	)
	return _build_command(steering, input, target)
