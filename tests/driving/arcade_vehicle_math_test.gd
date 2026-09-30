class_name ArcadeVehicleMathTest
extends GdUnitTestSuite

const ArcadeVehicleMath = preload(
	"res://Scripts/Driving/arcade_vehicle_math.gd"
)
const VehicleProfileScript = preload(
	"res://Scripts/Driving/vehicle_profile.gd"
)


func test_suspension_force_never_pulls_wheel_toward_road() -> void:
	var profile = VehicleProfileScript.new()

	assert_float(
		ArcadeVehicleMath.suspension_force(0.0, 1.0, profile)
	).is_equal(0.0)
	assert_float(
		ArcadeVehicleMath.suspension_force(0.01, -100.0, profile)
	).is_equal(0.0)
	assert_float(
		ArcadeVehicleMath.suspension_force(10.0, 100.0, profile)
	).is_equal(profile.max_suspension_force)


func test_tire_force_uses_a_combined_grip_limit() -> void:
	var profile = VehicleProfileScript.new()
	profile.longitudinal_grip = 1.0
	profile.lateral_grip = 1.0

	var force := ArcadeVehicleMath.limit_tire_force(
		Vector2(1000.0, 1000.0),
		1000.0,
		profile
	)

	assert_float(force.length()).is_equal_approx(1000.0, 0.01)
	assert_float(force.x).is_greater(0.0)
	assert_float(force.y).is_greater(0.0)
	assert_vector(
		ArcadeVehicleMath.limit_tire_force(
			Vector2(1000.0, 1000.0),
			0.0,
			profile
		)
	).is_equal(Vector2.ZERO)


func test_drive_and_brake_force_opposes_current_motion() -> void:
	var profile = VehicleProfileScript.new()

	var accelerating := ArcadeVehicleMath.drive_brake_force(
		1.0,
		0.0,
		20.0,
		profile
	)
	var braking_forward := ArcadeVehicleMath.drive_brake_force(
		0.0,
		1.0,
		20.0,
		profile
	)
	var braking_reverse := ArcadeVehicleMath.drive_brake_force(
		0.0,
		1.0,
		-20.0,
		profile
	)

	assert_float(accelerating).is_greater(0.0)
	assert_float(accelerating).is_less_equal(profile.max_drive_force)
	assert_float(braking_forward).is_equal(-profile.max_brake_force)
	assert_float(braking_reverse).is_equal(profile.max_brake_force)


func test_steering_is_rate_limited_and_clamped() -> void:
	var profile = VehicleProfileScript.new()
	profile.max_steer_angle = 0.6
	profile.steering_response = 2.0

	var first := ArcadeVehicleMath.steering_angle(
		0.0,
		2.0,
		0.1,
		profile
	)
	var settled := ArcadeVehicleMath.steering_angle(
		first,
		2.0,
		1.0,
		profile
	)

	assert_float(first).is_equal_approx(0.2, 0.001)
	assert_float(settled).is_equal_approx(0.6, 0.001)


func test_aerodynamic_forces_oppose_motion_and_point_down() -> void:
	var profile = VehicleProfileScript.new()
	var drag: Vector3 = ArcadeVehicleMath.drag_force(
		Vector3(0.0, 0.0, 20.0),
		profile
	)
	var downforce: Vector3 = ArcadeVehicleMath.downforce_force(
		20.0,
		Vector3.UP,
		profile
	)

	assert_float(drag.z).is_less(0.0)
	assert_float(downforce.y).is_less(0.0)


func test_stability_torque_is_bounded() -> void:
	var profile = VehicleProfileScript.new()
	profile.max_upright_torque = 500.0

	var torque := ArcadeVehicleMath.stability_torque(
		Vector3.RIGHT,
		Vector3(0.0, 20.0, 0.0),
		profile
	)

	assert_float(torque.length()).is_less_equal(500.001)


func test_non_finite_inputs_return_finite_outputs() -> void:
	var profile = VehicleProfileScript.new()

	var suspension := ArcadeVehicleMath.suspension_force(
		NAN,
		INF,
		profile
	)
	var tire := ArcadeVehicleMath.limit_tire_force(
		Vector2(NAN, INF),
		INF,
		profile
	)
	var drag: Vector3 = ArcadeVehicleMath.drag_force(
		Vector3(NAN, INF, 0.0),
		profile
	)
	var downforce: Vector3 = ArcadeVehicleMath.downforce_force(
		INF,
		Vector3(NAN, 0.0, 0.0),
		profile
	)

	assert_bool(is_finite(suspension)).is_true()
	assert_bool(is_finite(tire.x) and is_finite(tire.y)).is_true()
	assert_bool(_vector_is_finite(drag)).is_true()
	assert_bool(_vector_is_finite(downforce)).is_true()


func _vector_is_finite(value: Vector3) -> bool:
	return (
		is_finite(value.x)
		and is_finite(value.y)
		and is_finite(value.z)
	)
