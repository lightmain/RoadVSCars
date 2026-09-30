class_name DynamicRoadTest
extends GdUnitTestSuite

const DynamicRoadScript = preload("res://Scenes/Levels/dynamic_road.gd")
const LevelScene = preload("res://Scenes/Levels/level.tscn")
const RoadPathScript = preload("res://Scripts/Driving/road_path.gd")


func test_project_runs_physics_at_120_ticks_per_second() -> void:
	assert_int(Engine.physics_ticks_per_second).is_equal(120)


func test_center_line_uses_nine_meter_dashes_and_six_meter_gaps() -> void:
	assert_float(DynamicRoadScript.CENTER_DASH_LENGTH).is_equal_approx(
		9.0,
		0.001
	)
	assert_float(DynamicRoadScript.CENTER_DASH_GAP).is_equal_approx(
		6.0,
		0.001
	)


func test_segment_uvs_preserve_cumulative_road_distance() -> void:
	var first: PackedVector2Array = DynamicRoadScript.build_surface_uvs(
		12.0,
		14.5
	)
	var second: PackedVector2Array = DynamicRoadScript.build_surface_uvs(
		14.5,
		17.0
	)

	assert_int(first.size()).is_equal(6)
	assert_vector(first[0]).is_equal(Vector2(0.0, 12.0))
	assert_vector(first[1]).is_equal(Vector2(1.0, 12.0))
	assert_vector(first[2]).is_equal(Vector2(1.0, 14.5))
	assert_vector(first[5]).is_equal(Vector2(0.0, 14.5))
	assert_vector(second[0]).is_equal(first[5])


func test_level_uses_one_full_width_shader_surface() -> void:
	var level: Node3D = auto_free(LevelScene.instantiate())
	var dynamic_road: DynamicRoad = level.get_node(
		"Environment/DynamicRoad"
	)
	var starting_road: StaticBody3D = level.get_node(
		"Environment/StartingRoad"
	)
	var collision := (
		starting_road.get_node("CollisionShape3D") as CollisionShape3D
	).shape as BoxShape3D
	var mesh_instance := starting_road.get_node(
		"MeshInstance3D"
	) as MeshInstance3D
	var road_mesh := mesh_instance.mesh as BoxMesh

	assert_bool(dynamic_road.road_material is ShaderMaterial).is_true()
	assert_bool(mesh_instance.material_override is ShaderMaterial).is_true()
	var dynamic_material := dynamic_road.road_material as ShaderMaterial
	var starting_material := (
		mesh_instance.material_override as ShaderMaterial
	)
	assert_float(dynamic_material.get_shader_parameter(
		"dash_length"
	)).is_equal_approx(9.0, 0.001)
	assert_float(dynamic_material.get_shader_parameter(
		"dash_gap"
	)).is_equal_approx(6.0, 0.001)
	assert_bool(starting_material.get_shader_parameter(
		"use_world_coordinates"
	)).is_true()
	assert_float(road_mesh.size.x).is_equal_approx(collision.size.x, 0.001)
	assert_float(collision.size.x).is_equal_approx(
		dynamic_road.road_width,
		0.001
	)


func test_dynamic_road_root_has_identity_transform() -> void:
	var level: Node3D = auto_free(LevelScene.instantiate())
	var dynamic_road: DynamicRoad = level.get_node(
		"Environment/DynamicRoad"
	)

	assert_vector(dynamic_road.position).is_equal(Vector3.ZERO)
	assert_vector(dynamic_road.rotation).is_equal(Vector3.ZERO)
	assert_vector(dynamic_road.scale).is_equal(Vector3.ONE)


func test_runtime_path_tangent_matches_camera_travel_direction() -> void:
	var level: Node3D = auto_free(LevelScene.instantiate())
	add_child(level)
	var dynamic_road: DynamicRoad = level.get_node(
		"Environment/DynamicRoad"
	)
	var road_camera: Camera3D = level.get_node("Camera3D")
	var first_sample: Dictionary = (
		dynamic_road.get_road_path().sample_at_distance(0.0)
	)

	assert_vector(first_sample["tangent"]).is_equal_approx(
		road_camera.global_basis.z.normalized(),
		Vector3.ONE * 0.001
	)


func test_visual_segments_and_collision_chunks_are_independent() -> void:
	var road: DynamicRoad = auto_free(DynamicRoadScript.new())
	var road_basis := Basis(
		Vector3.LEFT,
		Vector3.DOWN,
		Vector3.BACK
	)
	road.road_width = 4.0
	road.collision_segments_per_chunk = 2
	road.road_path = RoadPathScript.new(2.0)
	road.road_path.reset(Vector3.ZERO, Vector3.BACK)
	road.segments.append({
		"instance": null,
		"position": Vector3.ZERO,
		"basis": road_basis,
		"pitch": 0.0,
		"index": 0,
		"path_distance": 0.0,
		"road_distance": 0.0,
	})
	road._start_collision_chunk(
		road._build_road_boundary(Vector3.ZERO, road_basis, 0.0)
	)

	road._create_road_segment(
		Vector3(0.0, 0.0, 2.0),
		road_basis,
		0.0
	)

	var visual_segment := road.segments.back()["instance"] as Node3D
	var collision_body := (
		road.collision_chunks.back()["instance"] as StaticBody3D
	)
	var collision_shape := collision_body.get_node(
		"RoadCollision"
	) as CollisionShape3D
	var shape := collision_shape.shape as ConcavePolygonShape3D
	assert_bool(visual_segment is StaticBody3D).is_false()
	assert_bool(visual_segment.has_node("RoadCollision")).is_false()
	assert_bool(shape != null).is_true()
	assert_int(shape.get_faces().size()).is_equal(6)
