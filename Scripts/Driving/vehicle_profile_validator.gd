extends RefCounted

class_name VehicleProfileValidator

const POSITIVE_FIELDS := [
	&"mass_kg",
	&"wheel_base_m",
	&"track_width_m",
	&"wheel_radius_m",
	&"suspension_rest_length_m",
	&"suspension_travel_m",
	&"suspension_stiffness",
	&"max_suspension_force",
	&"longitudinal_grip",
	&"lateral_grip",
	&"max_drive_force",
	&"max_brake_force",
	&"max_speed_mps",
	&"max_steer_angle",
	&"steering_response",
]
const NON_NEGATIVE_FIELDS := [
	&"compression_damping",
	&"rebound_damping",
	&"drag_coefficient",
	&"downforce_coefficient",
	&"yaw_damping",
	&"upright_strength",
	&"max_upright_torque",
	&"landing_assist_duration",
	&"max_landing_torque",
]


static func validate(profile: VehicleProfile) -> PackedStringArray:
	var errors := PackedStringArray()
	if profile == null:
		errors.append("profile is required")
		return errors

	for field: StringName in POSITIVE_FIELDS:
		var value := float(profile.get(field))
		if not is_finite(value) or value <= 0.0:
			errors.append("%s must be finite and greater than zero" % field)

	for field: StringName in NON_NEGATIVE_FIELDS:
		var value := float(profile.get(field))
		if not is_finite(value) or value < 0.0:
			errors.append("%s must be finite and non-negative" % field)

	var center := profile.center_of_mass_offset
	if (
		not is_finite(center.x)
		or not is_finite(center.y)
		or not is_finite(center.z)
	):
		errors.append("center_of_mass_offset must be finite")

	if (
		is_finite(profile.max_steer_angle)
		and profile.max_steer_angle > PI * 0.5
	):
		errors.append("max_steer_angle must not exceed PI / 2")

	return errors
