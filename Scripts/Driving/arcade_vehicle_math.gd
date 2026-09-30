extends RefCounted

class_name ArcadeVehicleMath


static func suspension_force(
	compression_m: float,
	compression_velocity_mps: float,
	profile: VehicleProfile
) -> float:
	if profile == null:
		return 0.0
	var compression := maxf(_finite_or_zero(compression_m), 0.0)
	if is_zero_approx(compression):
		return 0.0
	var compression_velocity := _finite_or_zero(compression_velocity_mps)
	var damping := (
		maxf(profile.compression_damping, 0.0)
		if compression_velocity >= 0.0
		else maxf(profile.rebound_damping, 0.0)
	)
	var force := (
		compression * maxf(profile.suspension_stiffness, 0.0)
		+ compression_velocity * damping
	)
	return clampf(
		_finite_or_zero(force),
		0.0,
		maxf(_finite_or_zero(profile.max_suspension_force), 0.0)
	)


static func limit_tire_force(
	requested_force: Vector2,
	normal_load: float,
	profile: VehicleProfile
) -> Vector2:
	if profile == null:
		return Vector2.ZERO
	var request := _finite_vector2_or_zero(requested_force)
	var load := maxf(_finite_or_zero(normal_load), 0.0)
	var longitudinal_limit := (
		load * maxf(_finite_or_zero(profile.longitudinal_grip), 0.0)
	)
	var lateral_limit := (
		load * maxf(_finite_or_zero(profile.lateral_grip), 0.0)
	)
	if longitudinal_limit <= 0.0 or lateral_limit <= 0.0:
		return Vector2.ZERO

	var limited := Vector2(
		clampf(request.x, -longitudinal_limit, longitudinal_limit),
		clampf(request.y, -lateral_limit, lateral_limit)
	)
	var normalized_length_squared := (
		(limited.x / longitudinal_limit) ** 2
		+ (limited.y / lateral_limit) ** 2
	)
	if normalized_length_squared > 1.0:
		limited /= sqrt(normalized_length_squared)
	return _finite_vector2_or_zero(limited)


static func drive_brake_force(
	throttle_command: float,
	brake_command: float,
	forward_speed_mps: float,
	profile: VehicleProfile
) -> float:
	if profile == null:
		return 0.0
	var throttle := clampf(_finite_or_zero(throttle_command), -1.0, 1.0)
	var brake := clampf(_finite_or_zero(brake_command), 0.0, 1.0)
	var speed := _finite_or_zero(forward_speed_mps)
	var max_speed := maxf(_finite_or_zero(profile.max_speed_mps), 0.0001)
	var drive_factor := clampf(1.0 - absf(speed) / max_speed, 0.0, 1.0)
	var force := (
		throttle
		* maxf(_finite_or_zero(profile.max_drive_force), 0.0)
		* drive_factor
	)
	if not is_zero_approx(speed):
		force -= (
			signf(speed)
			* brake
			* maxf(_finite_or_zero(profile.max_brake_force), 0.0)
		)
	return _finite_or_zero(force)


static func steering_angle(
	current_angle: float,
	command: float,
	delta: float,
	profile: VehicleProfile
) -> float:
	if profile == null:
		return 0.0
	var max_angle := maxf(
		_finite_or_zero(profile.max_steer_angle),
		0.0
	)
	var target := clampf(_finite_or_zero(command), -1.0, 1.0) * max_angle
	var step := (
		maxf(_finite_or_zero(profile.steering_response), 0.0)
		* maxf(_finite_or_zero(delta), 0.0)
	)
	return clampf(
		move_toward(_finite_or_zero(current_angle), target, step),
		-max_angle,
		max_angle
	)


static func drag_force(
	velocity: Vector3,
	profile: VehicleProfile
) -> Vector3:
	if profile == null:
		return Vector3.ZERO
	var safe_velocity := _finite_vector3_or_zero(velocity)
	var speed_squared := safe_velocity.length_squared()
	if not is_finite(speed_squared) or speed_squared <= 0.0:
		return Vector3.ZERO
	var drag := (
		-safe_velocity.normalized()
		* maxf(_finite_or_zero(profile.drag_coefficient), 0.0)
		* speed_squared
	)
	return _finite_vector3_or_zero(drag)


static func downforce_force(
	speed_mps: float,
	up_direction: Vector3,
	profile: VehicleProfile
) -> Vector3:
	if profile == null:
		return Vector3.ZERO
	var speed := absf(_finite_or_zero(speed_mps))
	var speed_squared := speed * speed
	if not is_finite(speed_squared) or speed_squared <= 0.0:
		return Vector3.ZERO
	var safe_up := _finite_vector3_or_zero(up_direction).normalized()
	if safe_up.is_zero_approx():
		safe_up = Vector3.UP
	var downforce := (
		-safe_up
		* maxf(_finite_or_zero(profile.downforce_coefficient), 0.0)
		* speed_squared
	)
	return _finite_vector3_or_zero(downforce)


static func stability_torque(
	up_direction: Vector3,
	angular_velocity: Vector3,
	profile: VehicleProfile
) -> Vector3:
	if profile == null:
		return Vector3.ZERO
	var safe_up := _finite_vector3_or_zero(up_direction).normalized()
	if safe_up.is_zero_approx():
		safe_up = Vector3.UP
	var safe_angular_velocity := _finite_vector3_or_zero(angular_velocity)
	var torque := (
		safe_up.cross(Vector3.UP)
		* maxf(_finite_or_zero(profile.upright_strength), 0.0)
		- safe_up
		* safe_angular_velocity.dot(safe_up)
		* maxf(_finite_or_zero(profile.yaw_damping), 0.0)
	)
	var max_torque := maxf(
		_finite_or_zero(profile.max_upright_torque),
		0.0
	)
	if torque.length_squared() > max_torque * max_torque:
		torque = torque.normalized() * max_torque
	return _finite_vector3_or_zero(torque)


static func _finite_or_zero(value: float) -> float:
	return value if is_finite(value) else 0.0


static func _finite_vector2_or_zero(value: Vector2) -> Vector2:
	if not is_finite(value.x) or not is_finite(value.y):
		return Vector2.ZERO
	return value


static func _finite_vector3_or_zero(value: Vector3) -> Vector3:
	if (
		not is_finite(value.x)
		or not is_finite(value.y)
		or not is_finite(value.z)
	):
		return Vector3.ZERO
	return value
