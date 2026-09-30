class_name ArcadeWheelProbe
extends RayCast3D

@export var steering_enabled: bool = false
@export var drive_enabled: bool = true
@export var wheel_visual: Node3D

var grounded: bool = false
var contact_point: Vector3 = Vector3.ZERO
var contact_normal: Vector3 = Vector3.UP
var suspension_compression_m: float = 0.0
var suspension_velocity_mps: float = 0.0

var _had_contact: bool = false
var _previous_compression_m: float = 0.0


func configure(profile: VehicleProfile) -> void:
	if profile == null:
		return
	target_position = Vector3.DOWN * (
		profile.suspension_rest_length_m
		+ profile.suspension_travel_m
		+ profile.wheel_radius_m
	)
	_update_wheel_visual(
		profile.suspension_rest_length_m + profile.suspension_travel_m
	)


func sample_contact(delta: float, profile: VehicleProfile) -> void:
	if profile == null:
		_clear_contact()
		return

	force_raycast_update()
	if not is_colliding():
		_clear_contact()
		_update_wheel_visual(
			profile.suspension_rest_length_m
			+ profile.suspension_travel_m
		)
		return

	grounded = true
	contact_point = get_collision_point()
	contact_normal = get_collision_normal().normalized()
	if contact_normal.is_zero_approx():
		contact_normal = Vector3.UP

	var wheel_center_distance := clampf(
		global_position.distance_to(contact_point) - profile.wheel_radius_m,
		0.0,
		profile.suspension_rest_length_m + profile.suspension_travel_m
	)
	suspension_compression_m = clampf(
		profile.suspension_rest_length_m - wheel_center_distance,
		0.0,
		profile.suspension_travel_m
	)
	suspension_velocity_mps = 0.0
	if _had_contact and delta > 0.0:
		suspension_velocity_mps = (
			suspension_compression_m - _previous_compression_m
		) / delta
	_previous_compression_m = suspension_compression_m
	_had_contact = true
	_update_wheel_visual(wheel_center_distance)


func _clear_contact() -> void:
	grounded = false
	contact_point = Vector3.ZERO
	contact_normal = Vector3.UP
	suspension_compression_m = 0.0
	suspension_velocity_mps = 0.0
	_previous_compression_m = 0.0
	_had_contact = false


func _update_wheel_visual(wheel_center_distance: float) -> void:
	if wheel_visual:
		wheel_visual.position = Vector3.DOWN * maxf(
			wheel_center_distance,
			0.0
		)
