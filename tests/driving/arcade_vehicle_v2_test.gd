class_name ArcadeVehicleV2Test
extends GdUnitTestSuite

const DriveVehicleContract = preload(
	"res://Scenes/Entities/drive_vehicle_3d.gd"
)
const VehicleProfileValidator = preload(
	"res://Scripts/Driving/vehicle_profile_validator.gd"
)
const VEHICLE_SCENE_PATH := "res://Scenes/Entities/ArcadeVehicleV2.tscn"
const LevelScene = preload("res://Scenes/Levels/level.tscn")


func test_scene_satisfies_vehicle_contract_without_native_wheels() -> void:
	var packed_scene := load(VEHICLE_SCENE_PATH) as PackedScene

	assert_bool(packed_scene != null).is_true()
	var vehicle: Node = auto_free(packed_scene.instantiate())
	assert_bool(vehicle is RigidBody3D).is_true()
	assert_array(DriveVehicleContract.validate(vehicle)).is_empty()
	assert_int(
		vehicle.find_children("*", "VehicleWheel3D", true, false).size()
	).is_zero()


func test_scene_has_valid_profile_and_four_configured_wheel_probes() -> void:
	var packed_scene := load(VEHICLE_SCENE_PATH) as PackedScene

	assert_bool(packed_scene != null).is_true()
	var vehicle: Node = auto_free(packed_scene.instantiate())
	var profile := vehicle.get("profile") as VehicleProfile
	var probes := vehicle.find_children("*", "RayCast3D", true, false)

	assert_bool(profile != null).is_true()
	assert_array(VehicleProfileValidator.validate(profile)).is_empty()
	assert_float(
		vehicle.call(&"get_maximum_steer_angle")
	).is_equal_approx(profile.max_steer_angle, 0.0001)
	assert_int(probes.size()).is_equal(4)

	var wheel_quadrants: Array[Vector2] = []
	for probe: RayCast3D in probes:
		assert_bool(probe.enabled).is_true()
		assert_bool(probe.target_position.y < 0.0).is_true()
		assert_bool(probe.get("wheel_visual") is Node3D).is_true()
		assert_float(absf(probe.position.x)).is_equal_approx(
			profile.track_width_m * 0.5,
			0.001
		)
		assert_float(absf(probe.position.z)).is_equal_approx(
			profile.wheel_base_m * 0.5,
			0.001
		)
		wheel_quadrants.append(Vector2(
			signf(probe.position.x),
			signf(probe.position.z)
		))

	assert_array(wheel_quadrants).contains_exactly_in_any_order([
		Vector2(-1.0, -1.0),
		Vector2(-1.0, 1.0),
		Vector2(1.0, -1.0),
		Vector2(1.0, 1.0),
	])


func test_variant_can_be_configured_before_vehicle_enters_tree() -> void:
	var packed_scene := load(VEHICLE_SCENE_PATH) as PackedScene
	var vehicle: Node = auto_free(packed_scene.instantiate())

	vehicle.call(&"configure_variant", {"color": Color.RED})

	var body_mesh := vehicle.get_node("CarBodyMesh") as MeshInstance3D
	var material := body_mesh.material_override as StandardMaterial3D
	assert_bool(material != null).is_true()
	assert_str(material.albedo_color.to_html()).is_equal(Color.RED.to_html())


func test_scene_uses_shared_ai_with_neutral_command_without_a_road() -> void:
	var packed_scene := load(VEHICLE_SCENE_PATH) as PackedScene
	var vehicle: RigidBody3D = auto_free(packed_scene.instantiate())
	add_child(vehicle)
	var ai := vehicle.get_node_or_null("BasicAI") as BasicAI

	assert_bool(ai != null).is_true()
	assert_object(ai.vehicle).is_same(vehicle)
	var command: Dictionary = ai.get_control(0.016)
	assert_float(command["throttle"]).is_equal(0.0)
	assert_float(command["steering"]).is_equal(0.0)
	assert_float(command["brake"]).is_equal(0.0)


func test_fleet_can_spawn_arcade_vehicles_and_bind_ui() -> void:
	var packed_scene := load(VEHICLE_SCENE_PATH) as PackedScene
	var level: Node3D = auto_free(LevelScene.instantiate())
	var fleet: VehicleFleet = level.get_node("Entities")
	fleet.vehicle_scene = packed_scene
	fleet.vehicle_count = 2
	fleet.observation_random_seed = 1
	add_child(level)
	await get_tree().process_frame

	assert_array(fleet.get_vehicle_alive_states()).contains_exactly([
		true,
		true,
	])
	var vehicle := fleet.observed_vehicle as ArcadeVehicleV2
	assert_bool(vehicle != null).is_true()
	assert_object(vehicle.dynamic_road).is_same(
		level.get_node("Environment/DynamicRoad")
	)

	vehicle.set_control_command(0.4, -0.25, 0.1)
	vehicle._emit_telemetry()
	var ui: Control = level.get_node("UI")
	var throttle: ProgressBar = ui.get_node(
		"ControlMonitor/VBoxContainer/ThrottleRow/Throttle"
	)
	var brake: ProgressBar = ui.get_node(
		"ControlMonitor/VBoxContainer/BrakeRow/Brake"
	)
	assert_float(throttle.value).is_equal_approx(0.4, 0.001)
	assert_float(brake.value).is_equal_approx(0.1, 0.001)

	fleet.select_camera_mode(&"observer")
	assert_bool(vehicle.observer_camera.current).is_true()

	var observed_index := fleet.observed_vehicle_index
	vehicle.queue_free()
	await get_tree().process_frame
	assert_bool(fleet.get_vehicle_alive_states()[observed_index]).is_false()
	assert_bool(is_instance_valid(fleet.observed_vehicle)).is_true()


func test_arcade_vehicle_supports_off_road_cleanup() -> void:
	var packed_scene := load(VEHICLE_SCENE_PATH) as PackedScene
	var level: Node3D = auto_free(LevelScene.instantiate())
	var fleet: VehicleFleet = level.get_node("Entities")
	fleet.vehicle_scene = packed_scene
	fleet.vehicle_count = 1
	add_child(level)
	var vehicle := fleet.primary_vehicle as ArcadeVehicleV2

	if not _has_property(vehicle, &"off_road_check_interval"):
		assert_bool(false).override_failure_message(
			"ArcadeVehicleV2 must expose off-road cleanup settings."
		).is_true()
		return
	vehicle.set(&"off_road_check_interval", 0.0)
	vehicle.set(&"off_road_grace_time", 0.0)
	vehicle.global_position.y -= 20.0
	vehicle._physics_process(0.1)

	assert_bool(vehicle.is_queued_for_deletion()).is_true()


func _has_property(object: Object, property_name: StringName) -> bool:
	for property: Dictionary in object.get_property_list():
		if StringName(property["name"]) == property_name:
			return true
	return false
