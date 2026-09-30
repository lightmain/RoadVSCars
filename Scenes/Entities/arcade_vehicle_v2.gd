class_name ArcadeVehicleV2
extends RigidBody3D

signal telemetry_updated(
	speed: float,
	camera_speed: float,
	steering_command: float,
	throttle_command: float,
	brake_command: float
)

const ArcadeMath = preload(
	"res://Scripts/Driving/arcade_vehicle_math.gd"
)
const VehicleControlMath = preload(
	"res://Scripts/Driving/vehicle_control.gd"
)
const ProfileValidator = preload(
	"res://Scripts/Driving/vehicle_profile_validator.gd"
)
const CAMERA_ROAD: StringName = &"road"
const CAMERA_CHASE: StringName = &"chase"
const CAMERA_OBSERVER: StringName = &"observer"
const LATERAL_VELOCITY_RESPONSE: float = 4.0

@export_group("Vehicle")
@export var profile: VehicleProfile
@export var dynamic_road: DynamicRoad

@export_group("Control Settings")
@export var third_camera_available: bool = true
@export var manual_control: bool = false
@export var interface_enabled: bool = true

@export_group("Observer Camera")
@export var observer_camera_enabled: bool = true
@export var observer_camera_offset: Vector3 = Vector3(0.0, 3.0, 8.0)

@export_group("Camera")
@export var camera_lerp_speed: float = 20.0

@export_group("Off-road Cleanup")
@export var off_road_despawn_enabled: bool = true
@export_range(0.0, 5.0, 0.05) var off_road_check_interval: float = 0.25
@export_range(0.0, 10.0, 0.1) var off_road_grace_time: float = 1.0
@export_range(0.0, 20.0, 0.5) var off_road_lateral_margin: float = 5.0
@export_range(0.0, 50.0, 0.5) var off_road_vertical_drop: float = 6.0

@onready var camera_pivot: Node3D = $CameraPivot
@onready var camera_3d: Camera3D = $CameraPivot/Camera3D
@onready var reverse_camera: Camera3D = $CameraPivot/ReverseCamera
@onready var observer_camera: Camera3D = $ObserverCamera
@onready var ai: BasicAI = $BasicAI
@onready var wheel_probes: Array[ArcadeWheelProbe] = [
	$FrontLeft,
	$FrontRight,
	$RearLeft,
	$RearRight,
]

var is_grounded: bool = false
var landing_assist_remaining: float = 0.0

var _camera_mode: StringName = &""
var _look_at_target: Vector3 = Vector3.ZERO
var _steering_angle: float = 0.0
var _throttle_command: float = 0.0
var _steering_command: float = 0.0
var _brake_command: float = 0.0
var _off_road_check_elapsed: float = 0.0
var _off_road_elapsed: float = 0.0
var _off_road_path_index: int = 0


func _ready() -> void:
	var profile_errors: PackedStringArray = ProfileValidator.validate(profile)
	if not profile_errors.is_empty():
		push_error(
			"ArcadeVehicleV2: Invalid vehicle profile: %s"
			% ", ".join(profile_errors)
		)
		set_physics_process(false)
		return

	mass = profile.mass_kg
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = profile.center_of_mass_offset
	_look_at_target = global_position
	for probe in wheel_probes:
		probe.configure(profile)
	ai.wheel_base = profile.wheel_base_m

	if observer_camera_enabled:
		select_camera(CAMERA_OBSERVER)
	elif third_camera_available:
		select_camera(CAMERA_CHASE)
	else:
		_disable_vehicle_cameras()


func _process(_delta: float) -> void:
	if _camera_mode == CAMERA_OBSERVER:
		_update_observer_camera()


func _physics_process(delta: float) -> void:
	if profile == null or delta <= 0.0:
		return
	if _despawn_if_off_road(delta):
		return
	if manual_control:
		set_control_command(
			Input.get_axis("Backward", "Forward"),
			Input.get_axis("Turn left", "Turn right"),
			1.0 if Input.is_action_pressed("Brake") else 0.0
		)
	else:
		var command: Dictionary = ai.get_control(delta)
		set_control_command(
			command["throttle"],
			command["steering"],
			command["brake"]
		)

	_steering_angle = ArcadeMath.steering_angle(
		_steering_angle,
		-_steering_command,
		delta,
		profile
	)
	for probe in wheel_probes:
		probe.rotation.y = _steering_angle if probe.steering_enabled else 0.0
		probe.sample_contact(delta, profile)

	_update_ground_state(delta)
	_apply_wheel_forces()
	_apply_body_forces()
	_update_chase_camera(delta)
	_emit_telemetry()


func _despawn_if_off_road(delta: float) -> bool:
	if not off_road_despawn_enabled or not dynamic_road:
		_off_road_check_elapsed = 0.0
		_off_road_elapsed = 0.0
		return false

	_off_road_check_elapsed += maxf(delta, 0.0)
	if _off_road_check_elapsed < maxf(off_road_check_interval, 0.0):
		return false

	var sample_duration := _off_road_check_elapsed
	_off_road_check_elapsed = 0.0
	var path: RefCounted = dynamic_road.get_road_path()
	if not path or path.get_sample_count() == 0:
		_off_road_elapsed = 0.0
		return false

	var projection: Dictionary = path.project(
		global_position,
		_off_road_path_index
	)
	if not projection["valid"]:
		_off_road_elapsed = 0.0
		return false
	_off_road_path_index = projection.get(
		"segment_index",
		projection.get("index", _off_road_path_index)
	)

	var is_outside := VehicleControlMath.is_outside_road_bounds(
		global_position,
		projection["position"],
		projection["tangent"],
		dynamic_road.road_width,
		off_road_lateral_margin,
		off_road_vertical_drop
	)
	if not is_outside:
		_off_road_elapsed = 0.0
		return false

	_off_road_elapsed += sample_duration
	if _off_road_elapsed < maxf(off_road_grace_time, 0.0):
		return false

	if (
		interface_enabled
		and dynamic_road.camera
		and (camera_3d.current or reverse_camera.current or observer_camera.current)
	):
		dynamic_road.camera.make_current()
	queue_free()
	return true


func set_control_command(
	throttle_command: float,
	steering_command: float,
	brake_command: float
) -> void:
	_throttle_command = clampf(throttle_command, -1.0, 1.0)
	_steering_command = clampf(steering_command, -1.0, 1.0)
	_brake_command = clampf(brake_command, 0.0, 1.0)


func _update_ground_state(delta: float) -> void:
	var grounded_now := false
	for probe in wheel_probes:
		grounded_now = grounded_now or probe.grounded

	if grounded_now and not is_grounded:
		landing_assist_remaining = profile.landing_assist_duration
	elif landing_assist_remaining > 0.0:
		landing_assist_remaining = maxf(
			landing_assist_remaining - delta,
			0.0
		)
	is_grounded = grounded_now


func _apply_wheel_forces() -> void:
	var driven_wheel_count := 0
	for probe in wheel_probes:
		if probe.grounded and probe.drive_enabled:
			driven_wheel_count += 1

	var forward_speed := linear_velocity.dot(
		global_transform.basis.z.normalized()
	)
	var total_longitudinal_force := ArcadeMath.drive_brake_force(
		_throttle_command,
		_brake_command,
		forward_speed,
		profile
	)
	var per_wheel_mass := profile.mass_kg / maxf(
		float(wheel_probes.size()),
		1.0
	)

	for probe in wheel_probes:
		if not probe.grounded:
			continue
		var normal_load := ArcadeMath.suspension_force(
			probe.suspension_compression_m,
			probe.suspension_velocity_mps,
			profile
		)
		var force_offset := probe.contact_point - global_position
		apply_force(probe.contact_normal * normal_load, force_offset)
		if normal_load <= 0.0:
			continue

		var wheel_forward := global_transform.basis.z.normalized()
		if probe.steering_enabled:
			wheel_forward = wheel_forward.rotated(
				global_transform.basis.y.normalized(),
				_steering_angle
			)
		wheel_forward = wheel_forward.slide(probe.contact_normal).normalized()
		if wheel_forward.is_zero_approx():
			continue
		var wheel_right := probe.contact_normal.cross(
			wheel_forward
		).normalized()
		wheel_forward = wheel_right.cross(probe.contact_normal).normalized()

		var point_velocity := (
			linear_velocity + angular_velocity.cross(force_offset)
		)
		var requested_longitudinal := 0.0
		if probe.drive_enabled and driven_wheel_count > 0:
			requested_longitudinal = (
				total_longitudinal_force / float(driven_wheel_count)
			)
		var requested_lateral := (
			-point_velocity.dot(wheel_right)
			* per_wheel_mass
			* LATERAL_VELOCITY_RESPONSE
		)
		var tire_force := ArcadeMath.limit_tire_force(
			Vector2(requested_longitudinal, requested_lateral),
			normal_load,
			profile
		)
		apply_force(
			wheel_forward * tire_force.x + wheel_right * tire_force.y,
			force_offset
		)


func _apply_body_forces() -> void:
	apply_central_force(ArcadeMath.drag_force(linear_velocity, profile))
	apply_central_force(ArcadeMath.downforce_force(
		linear_velocity.length(),
		global_transform.basis.y,
		profile
	))
	apply_torque(ArcadeMath.stability_torque(
		global_transform.basis.y,
		angular_velocity,
		profile
	))
	if is_grounded and landing_assist_remaining > 0.0:
		apply_torque(_landing_assist_torque())


func _landing_assist_torque() -> Vector3:
	if angular_velocity.is_zero_approx():
		return Vector3.ZERO
	var torque := -angular_velocity * profile.yaw_damping
	return torque.limit_length(maxf(profile.max_landing_torque, 0.0))


func _emit_telemetry() -> void:
	if not interface_enabled:
		return
	var camera_speed := 0.0
	if dynamic_road and dynamic_road.camera:
		camera_speed = dynamic_road.camera.backward_speed
	telemetry_updated.emit(
		linear_velocity.length() * 3.6,
		camera_speed * 3.6,
		_steering_command,
		_throttle_command,
		_brake_command
	)


func _update_chase_camera(delta: float) -> void:
	if _camera_mode != CAMERA_CHASE:
		return
	camera_pivot.global_position = camera_pivot.global_position.slerp(
		global_position,
		clampf(delta * camera_lerp_speed, 0.0, 1.0)
	)
	camera_pivot.transform = camera_pivot.transform.interpolate_with(
		transform,
		clampf(delta * 4.0, 0.0, 1.0)
	)
	_look_at_target = _look_at_target.lerp(
		global_position + linear_velocity,
		clampf(delta * 5.0, 0.0, 1.0)
	)
	_look_at_if_valid(camera_3d, _look_at_target)
	_look_at_if_valid(reverse_camera, _look_at_target)
	_check_camera_switch()


func _update_observer_camera() -> void:
	observer_camera.global_position = (
		global_position + observer_camera_offset
	)
	_look_at_if_valid(observer_camera, global_position)


func _look_at_if_valid(camera: Camera3D, target: Vector3) -> void:
	var direction := target - camera.global_position
	if direction.length_squared() <= 0.0001:
		return
	if absf(direction.normalized().dot(Vector3.UP)) >= 0.999:
		return
	camera.look_at(target)


func _check_camera_switch() -> void:
	var use_forward_camera := (
		linear_velocity.dot(global_transform.basis.z) > 0.0
		or linear_velocity.length() < 3.0
	)
	camera_3d.current = use_forward_camera
	reverse_camera.current = not use_forward_camera


func get_maximum_steer_angle() -> float:
	return profile.max_steer_angle if profile else 0.0


func select_camera(camera_mode: StringName) -> void:
	if camera_mode not in [CAMERA_ROAD, CAMERA_CHASE, CAMERA_OBSERVER]:
		push_warning(
			"ArcadeVehicleV2: Unknown camera mode '%s'." % camera_mode
		)
		return

	var road_camera: Camera3D = dynamic_road.camera if dynamic_road else null
	if camera_mode == CAMERA_ROAD and not road_camera:
		push_warning("ArcadeVehicleV2: Road camera is not available.")
		return

	_camera_mode = camera_mode
	_disable_vehicle_cameras()
	if road_camera:
		road_camera.current = false

	match _camera_mode:
		CAMERA_ROAD:
			road_camera.make_current()
		CAMERA_CHASE:
			_check_camera_switch()
		CAMERA_OBSERVER:
			_update_observer_camera()
			observer_camera.make_current()


func release_camera() -> void:
	_camera_mode = &""
	_disable_vehicle_cameras()


func _disable_vehicle_cameras() -> void:
	camera_3d.current = false
	reverse_camera.current = false
	observer_camera.current = false


func configure_variant(variant: Dictionary) -> void:
	var body_color: Color = variant.get("color", Color.WHITE)
	_apply_body_color(
		get_node("CarBodyMesh") as MeshInstance3D,
		body_color
	)
	_apply_body_color(
		get_node("CabinMesh") as MeshInstance3D,
		body_color.lightened(0.18)
	)
	var variant_ai := get_node("BasicAI") as BasicAI
	variant_ai.maximum_speed = variant.get(
		"maximum_speed",
		variant_ai.maximum_speed
	)
	variant_ai.maximum_lateral_acceleration = variant.get(
		"maximum_lateral_acceleration",
		variant_ai.maximum_lateral_acceleration
	)
	variant_ai.lookahead_time = variant.get(
		"lookahead_time",
		variant_ai.lookahead_time
	)
	variant_ai.speed_kp = variant.get("speed_kp", variant_ai.speed_kp)
	variant_ai.brake_gain = variant.get(
		"brake_gain",
		variant_ai.brake_gain
	)
	variant_ai.target_lateral_offset = variant.get(
		"target_lateral_offset",
		0.0
	)
	variant_ai.target_longitudinal_offset = variant.get(
		"target_longitudinal_offset",
		0.0
	)


func _apply_body_color(mesh_instance: MeshInstance3D, color: Color) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.18
	material.roughness = 0.42
	mesh_instance.material_override = material
