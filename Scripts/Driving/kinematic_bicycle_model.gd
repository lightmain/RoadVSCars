class_name KinematicBicycleModel
extends RefCounted

const MIN_WHEEL_BASE: float = 0.0001
const MAX_PREDICTION_STEP: float = 1.0


static func predict(
	state: Dictionary,
	steering_command: float,
	acceleration: float,
	delta: float,
	wheel_base: float,
	max_steer_angle: float
) -> Dictionary:
	var position := _finite_vector(state.get("position", Vector3.ZERO))
	var heading := _finite_float(state.get("heading", 0.0))
	var speed := maxf(_finite_float(state.get("speed", 0.0)), 0.0)
	var step := clampf(
		_finite_float(delta),
		0.0,
		MAX_PREDICTION_STEP
	)
	var next_speed := maxf(
		speed + _finite_float(acceleration) * step,
		0.0
	)
	var average_speed := (speed + next_speed) * 0.5
	var safe_wheel_base := maxf(
		_finite_float(wheel_base),
		MIN_WHEEL_BASE
	)
	var steer_angle := (
		clampf(_finite_float(steering_command), -1.0, 1.0)
		* maxf(_finite_float(max_steer_angle), 0.0)
	)
	var yaw_rate := -average_speed * tan(steer_angle) / safe_wheel_base
	var next_heading := wrapf(
		heading + yaw_rate * step,
		-PI,
		PI
	)
	var midpoint_heading := heading + yaw_rate * step * 0.5
	position += Vector3(
		sin(midpoint_heading),
		0.0,
		cos(midpoint_heading)
	) * average_speed * step
	return {
		"position": position,
		"heading": next_heading,
		"speed": next_speed,
	}


static func _finite_float(value: Variant) -> float:
	var number := float(value)
	return number if is_finite(number) else 0.0


static func _finite_vector(value: Variant) -> Vector3:
	if not value is Vector3:
		return Vector3.ZERO
	var vector: Vector3 = value
	if vector.is_finite():
		return vector
	return Vector3.ZERO
