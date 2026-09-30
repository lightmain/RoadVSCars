class_name ArcadeVehicleV2Test
extends GdUnitTestSuite

const DriveVehicleContract = preload(
	"res://Scenes/Entities/drive_vehicle_3d.gd"
)
const VehicleProfileValidator = preload(
	"res://Scripts/Driving/vehicle_profile_validator.gd"
)
const VEHICLE_SCENE_PATH := "res://Scenes/Entities/ArcadeVehicleV2.tscn"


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
