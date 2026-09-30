class_name RoadCollisionChunkTest
extends GdUnitTestSuite

const RoadCollisionChunkScript = preload(
	"res://Scripts/Driving/road_collision_chunk.gd"
)


func test_builds_only_upward_facing_top_triangles() -> void:
	var chunk = RoadCollisionChunkScript.new(3)
	chunk.add_boundary(Vector3(2.0, 0.0, 0.0), Vector3(-2.0, 0.0, 0.0), 0.0)
	chunk.add_boundary(Vector3(2.0, 0.0, 4.0), Vector3(-2.0, 0.0, 4.0), 4.0)

	var faces: PackedVector3Array = chunk.get_faces()

	assert_int(faces.size()).is_equal(6)
	assert_vector(faces[0]).is_equal(Vector3(2.0, 0.0, 0.0))
	assert_vector(faces[1]).is_equal(Vector3(-2.0, 0.0, 0.0))
	assert_vector(faces[2]).is_equal(Vector3(-2.0, 0.0, 4.0))
	assert_vector(faces[3]).is_equal(Vector3(2.0, 0.0, 0.0))
	assert_vector(faces[4]).is_equal(Vector3(-2.0, 0.0, 4.0))
	assert_vector(faces[5]).is_equal(Vector3(2.0, 0.0, 4.0))
	for index in range(0, faces.size(), 3):
		var normal: Vector3 = (
			(faces[index + 1] - faces[index])
			.cross(faces[index + 2] - faces[index])
		)
		assert_float(normal.y).is_greater(0.0)


func test_each_segment_adds_exactly_two_triangles() -> void:
	var chunk = RoadCollisionChunkScript.new(3)
	chunk.add_boundary(Vector3(-2.0, 0.0, 0.0), Vector3(2.0, 0.0, 0.0), 0.0)
	chunk.add_boundary(Vector3(-2.0, 0.0, 2.0), Vector3(2.0, 0.0, 2.0), 2.0)
	chunk.add_boundary(Vector3(-2.0, 0.0, 4.0), Vector3(2.0, 0.0, 4.0), 4.0)

	assert_int(chunk.get_segment_count()).is_equal(2)
	assert_int(chunk.get_faces().size()).is_equal(12)


func test_adjacent_chunks_can_share_the_exact_boundary() -> void:
	var first = RoadCollisionChunkScript.new(2)
	first.add_boundary(Vector3(-2.0, 0.0, 0.0), Vector3(2.0, 0.0, 0.0), 0.0)
	first.add_boundary(Vector3(-2.0, 0.0, 2.0), Vector3(2.0, 0.0, 2.0), 2.0)
	first.add_boundary(Vector3(-2.0, 0.0, 4.0), Vector3(2.0, 0.0, 4.0), 4.0)
	var second = RoadCollisionChunkScript.new(2)

	assert_bool(first.is_complete()).is_true()
	assert_bool(second.add_boundary_data(first.get_end_boundary())).is_true()
	second.add_boundary(
		Vector3(-2.0, 0.0, 6.0),
		Vector3(2.0, 0.0, 6.0),
		6.0
	)

	var first_end: Dictionary = first.get_end_boundary()
	var second_start: Dictionary = second.get_start_boundary()
	assert_vector(second_start["left"]).is_equal(first_end["left"])
	assert_vector(second_start["right"]).is_equal(first_end["right"])
	assert_float(second_start["distance"]).is_equal(first_end["distance"])


func test_only_completed_chunks_behind_retained_distance_can_be_pruned() -> void:
	var chunk = RoadCollisionChunkScript.new(2)
	chunk.add_boundary(Vector3(-2.0, 0.0, 0.0), Vector3(2.0, 0.0, 0.0), 0.0)
	chunk.add_boundary(Vector3(-2.0, 0.0, 2.0), Vector3(2.0, 0.0, 2.0), 2.0)

	assert_bool(chunk.is_complete()).is_false()
	assert_bool(chunk.can_prune(100.0)).is_false()

	chunk.add_boundary(Vector3(-2.0, 0.0, 4.0), Vector3(2.0, 0.0, 4.0), 4.0)

	assert_bool(chunk.is_complete()).is_true()
	assert_bool(chunk.can_prune(3.99)).is_false()
	assert_bool(chunk.can_prune(4.0)).is_true()
