class_name PathController
extends RefCounted

const VehicleControlMath = preload(
	"res://Scripts/Driving/vehicle_control.gd"
)
const MIN_VECTOR_LENGTH: float = 0.0001


func controller_id() -> StringName:
	return &"base"


func calculate(input: Dictionary) -> Dictionary:
	return neutral_command(
		controller_id(),
		_finite_float(input.get("current_s", 0.0))
	)


func _target_sample(input: Dictionary) -> Dictionary:
	var trajectory_value: Variant = input.get("trajectory", [])
	if not trajectory_value is Array:
		return {}
	var trajectory: Array = trajectory_value
	var target_s := _finite_float(input.get("target_s", 0.0))
	var fallback: Dictionary = {}
	for value in trajectory:
		if not value is Dictionary:
			continue
		var point: Dictionary = value
		fallback = point
		var point_s := _finite_float(
			point.get("s", point.get("distance", 0.0))
		)
		if point_s >= target_s:
			return point
	return fallback


func _local_target(input: Dictionary, target: Dictionary) -> Vector3:
	var supplied_local_target := _finite_vector(
		input.get("local_target", Vector3.ZERO)
	)
	if supplied_local_target.length_squared() > MIN_VECTOR_LENGTH:
		return supplied_local_target
	var vehicle_position := _finite_vector(
		input.get("vehicle_position", Vector3.ZERO)
	)
	var vehicle_forward := _finite_vector(
		input.get("vehicle_forward", Vector3.ZERO)
	)
	var target_position := _finite_vector(
		target.get("position", vehicle_position)
	)
	if vehicle_forward.length_squared() <= MIN_VECTOR_LENGTH:
		return Vector3.ZERO
	vehicle_forward = vehicle_forward.normalized()
	var vehicle_right := Vector3.UP.cross(vehicle_forward)
	if vehicle_right.length_squared() <= MIN_VECTOR_LENGTH:
		return Vector3.ZERO
	vehicle_right = vehicle_right.normalized()
	var offset := target_position - vehicle_position
	return Vector3(
		offset.dot(vehicle_right),
		offset.y,
		offset.dot(vehicle_forward)
	)


func _build_command(
	steering: float,
	input: Dictionary,
	target: Dictionary
) -> Dictionary:
	var target_speed := maxf(
		_finite_float(target.get("target_speed", 0.0)),
		0.0
	)
	var speed := maxf(_finite_float(input.get("speed", 0.0)), 0.0)
	var longitudinal := VehicleControlMath.split_speed_control(
		target_speed - speed,
		_finite_float(input.get("speed_integral", 0.0)),
		_finite_float(input.get("speed_kp", 0.0)),
		_finite_float(input.get("speed_ki", 0.0)),
		maxf(_finite_float(input.get("brake_gain", 0.0)), 0.0)
	)
	return sanitize_command({
		"steering": steering,
		"throttle": longitudinal["throttle"],
		"brake": longitudinal["brake"],
		"target_speed": target_speed,
		"path_distance": _finite_float(input.get("current_s", 0.0)),
		"controller_id": controller_id(),
	})


static func neutral_command(
	id: StringName,
	path_distance: float = 0.0
) -> Dictionary:
	return {
		"steering": 0.0,
		"throttle": 0.0,
		"brake": 0.0,
		"target_speed": 0.0,
		"path_distance": path_distance if is_finite(path_distance) else 0.0,
		"controller_id": id,
	}


static func sanitize_command(command: Dictionary) -> Dictionary:
	var steering := clampf(
		_finite_float(command.get("steering", 0.0)),
		-1.0,
		1.0
	)
	var throttle := clampf(
		_finite_float(command.get("throttle", 0.0)),
		0.0,
		1.0
	)
	var brake := clampf(
		_finite_float(command.get("brake", 0.0)),
		0.0,
		1.0
	)
	if throttle > 0.0 and brake > 0.0:
		if throttle >= brake:
			brake = 0.0
		else:
			throttle = 0.0
	return {
		"steering": steering,
		"throttle": throttle,
		"brake": brake,
		"target_speed": maxf(
			_finite_float(command.get("target_speed", 0.0)),
			0.0
		),
		"path_distance": _finite_float(
			command.get("path_distance", 0.0)
		),
		"controller_id": StringName(command.get("controller_id", &"")),
	}


static func _finite_float(value: Variant) -> float:
	var number := float(value)
	return number if is_finite(number) else 0.0


static func _finite_vector(value: Variant) -> Vector3:
	if not value is Vector3:
		return Vector3.ZERO
	var vector: Vector3 = value
	if (
		not is_finite(vector.x)
		or not is_finite(vector.y)
		or not is_finite(vector.z)
	):
		return Vector3.ZERO
	return vector
