extends Resource

class_name VehicleProfile

@export_group("Mass and Geometry")
@export var mass_kg: float = 900.0
@export var center_of_mass_offset: Vector3 = Vector3(0.0, -0.35, 0.0)
@export var wheel_base_m: float = 2.8
@export var track_width_m: float = 1.8
@export var wheel_radius_m: float = 0.34

@export_group("Suspension")
@export var suspension_rest_length_m: float = 0.4
@export var suspension_travel_m: float = 0.25
@export var suspension_stiffness: float = 30000.0
@export var compression_damping: float = 4000.0
@export var rebound_damping: float = 5000.0
@export var max_suspension_force: float = 18000.0

@export_group("Tires")
@export var longitudinal_grip: float = 1.5
@export var lateral_grip: float = 1.8

@export_group("Power and Brakes")
@export var max_drive_force: float = 12000.0
@export var max_brake_force: float = 18000.0
@export var max_speed_mps: float = 85.0

@export_group("Steering")
@export var max_steer_angle: float = 0.610865
@export var steering_response: float = 5.0

@export_group("Aerodynamics")
@export var drag_coefficient: float = 0.35
@export var downforce_coefficient: float = 1.8

@export_group("Stability Assistance")
@export var yaw_damping: float = 2500.0
@export var upright_strength: float = 10000.0
@export var max_upright_torque: float = 8000.0
@export var landing_assist_duration: float = 0.35
@export var max_landing_torque: float = 6000.0
