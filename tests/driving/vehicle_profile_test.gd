class_name VehicleProfileTest
extends GdUnitTestSuite

const VehicleProfileScript = preload(
	"res://Scripts/Driving/vehicle_profile.gd"
)
const VehicleProfileValidator = preload(
	"res://Scripts/Driving/vehicle_profile_validator.gd"
)
const BALANCED_PROFILE_PATH := (
	"res://Resources/Vehicles/trackmania_balanced.tres"
)


func test_default_profile_passes_validation() -> void:
	var profile = VehicleProfileScript.new()

	assert_array(VehicleProfileValidator.validate(profile)).is_empty()


func test_validator_reports_each_invalid_parameter_group() -> void:
	var profile = VehicleProfileScript.new()
	profile.mass_kg = 0.0
	profile.wheel_base_m = 0.0
	profile.suspension_stiffness = -1.0
	profile.lateral_grip = -1.0
	profile.max_drive_force = INF
	profile.max_steer_angle = 0.0
	profile.drag_coefficient = -1.0
	profile.yaw_damping = -1.0

	var error_text := "\n".join(
		VehicleProfileValidator.validate(profile)
	)

	for field in [
		"mass_kg",
		"wheel_base_m",
		"suspension_stiffness",
		"lateral_grip",
		"max_drive_force",
		"max_steer_angle",
		"drag_coefficient",
		"yaw_damping",
	]:
		assert_str(error_text).contains(field)


func test_validator_rejects_missing_profile_and_non_finite_vector() -> void:
	assert_str("\n".join(
		VehicleProfileValidator.validate(null)
	)).contains("profile")

	var profile = VehicleProfileScript.new()
	profile.center_of_mass_offset = Vector3(NAN, 0.0, 0.0)

	assert_str("\n".join(
		VehicleProfileValidator.validate(profile)
	)).contains("center_of_mass_offset")


func test_balanced_profile_loads_through_resource_system() -> void:
	var profile := load(BALANCED_PROFILE_PATH) as VehicleProfile

	assert_bool(profile != null).is_true()
	assert_array(VehicleProfileValidator.validate(profile)).is_empty()
	assert_float(profile.mass_kg).is_equal_approx(900.0, 0.001)
	assert_float(profile.max_speed_mps).is_equal_approx(85.0, 0.001)
