extends RefCounted

class_name RoadCollisionChunk

var segment_capacity: int
var _boundaries: Array[Dictionary] = []


func _init(p_segment_capacity: int = 32) -> void:
	segment_capacity = maxi(p_segment_capacity, 1)


func add_boundary(left: Vector3, right: Vector3, distance: float) -> bool:
	if is_complete():
		return false
	if not _boundaries.is_empty() and distance <= get_end_distance():
		return false
	_boundaries.append({
		"left": left,
		"right": right,
		"distance": distance,
	})
	return true


func add_boundary_data(boundary: Dictionary) -> bool:
	var left: Vector3 = boundary["left"]
	var right: Vector3 = boundary["right"]
	var distance: float = boundary["distance"]
	return add_boundary(left, right, distance)


func get_faces() -> PackedVector3Array:
	var faces := PackedVector3Array()
	for index in range(1, _boundaries.size()):
		var previous: Dictionary = _boundaries[index - 1]
		var current: Dictionary = _boundaries[index]
		var previous_left: Vector3 = previous["left"]
		var previous_right: Vector3 = previous["right"]
		var current_left: Vector3 = current["left"]
		var current_right: Vector3 = current["right"]

		faces.append_array(PackedVector3Array([
			previous_left,
			previous_right,
			current_right,
			previous_left,
			current_right,
			current_left,
		]))
	return faces


func get_segment_count() -> int:
	return maxi(_boundaries.size() - 1, 0)


func is_complete() -> bool:
	return get_segment_count() >= segment_capacity


func get_start_boundary() -> Dictionary:
	return _boundaries.front().duplicate()


func get_end_boundary() -> Dictionary:
	return _boundaries.back().duplicate()


func get_end_distance() -> float:
	if _boundaries.is_empty():
		return 0.0
	return _boundaries.back()["distance"]


func can_prune(retained_start_distance: float) -> bool:
	return is_complete() and get_end_distance() <= retained_start_distance
