class_name RoadPath
extends RefCounted

const MIN_SPACING: float = 0.01
const MIN_SEGMENT_LENGTH: float = 0.0001

var _sample_spacing: float
var _samples: Array[Dictionary] = []
var _last_input_position: Vector3 = Vector3.ZERO
var _last_input_tangent: Vector3 = Vector3.FORWARD
var _distance_since_sample: float = 0.0
var _next_index: int = 0


func _init(sample_spacing: float = 2.0) -> void:
	_sample_spacing = maxf(sample_spacing, MIN_SPACING)


func reset(position: Vector3, tangent: Vector3) -> void:
	_samples.clear()
	_last_input_position = position
	_last_input_tangent = _safe_tangent(tangent, Vector3.FORWARD)
	_distance_since_sample = 0.0
	_next_index = 0
	_append_sample(position, _last_input_tangent)


func append_control_point(position: Vector3, tangent: Vector3) -> void:
	if _samples.is_empty():
		reset(position, tangent)
		return

	var segment := position - _last_input_position
	var segment_length := segment.length()
	if segment_length <= MIN_SEGMENT_LENGTH:
		_last_input_tangent = _safe_tangent(tangent, _last_input_tangent)
		return

	var direction := segment / segment_length
	var end_tangent := _safe_tangent(tangent, direction)
	var cursor := _last_input_position
	var remaining := segment_length
	var travelled := 0.0
	var distance_to_next := _sample_spacing - _distance_since_sample

	while remaining + MIN_SEGMENT_LENGTH >= distance_to_next:
		cursor += direction * distance_to_next
		travelled += distance_to_next
		remaining -= distance_to_next
		var weight := clampf(travelled / segment_length, 0.0, 1.0)
		var sample_tangent := _interpolate_tangent(
			_last_input_tangent,
			end_tangent,
			weight,
			direction
		)
		_append_sample(cursor, sample_tangent)
		_distance_since_sample = 0.0
		distance_to_next = _sample_spacing

	_distance_since_sample += maxf(remaining, 0.0)
	_last_input_position = position
	_last_input_tangent = end_tangent


func get_samples() -> Array:
	return _samples.duplicate(true)


func get_samples_between(
	from_distance: float,
	to_distance: float
) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if _samples.is_empty():
		return result

	var lower := minf(from_distance, to_distance)
	var upper := maxf(from_distance, to_distance)
	var start_index := 0
	while (
		start_index < _samples.size()
		and _samples[start_index]["distance"] < lower
	):
		start_index += 1
	start_index = clampi(start_index - 1, 0, _samples.size() - 1)

	var end_index := start_index
	while (
		end_index < _samples.size()
		and _samples[end_index]["distance"] <= upper
	):
		end_index += 1
	end_index = mini(end_index, _samples.size() - 1)
	for index in range(start_index, end_index + 1):
		result.append(_samples[index].duplicate(true))
	return result


func get_sample_count() -> int:
	return _samples.size()


func get_end_distance() -> float:
	if _samples.is_empty():
		return 0.0
	return _samples.back()["distance"]


func project(position: Vector3, hint_index: int = 0) -> Dictionary:
	if _samples.is_empty():
		return _invalid_result()
	if _samples.size() == 1:
		return _single_sample_projection(_samples.front(), position)

	var start := _local_index_for_global_hint(hint_index)
	start = maxi(start - 1, 0)
	var best_squared_distance := INF
	var best_result := _invalid_result()

	for local_index in range(start, _samples.size() - 1):
		var first: Dictionary = _samples[local_index]
		var second: Dictionary = _samples[local_index + 1]
		var segment: Vector3 = second["position"] - first["position"]
		var length_squared := segment.length_squared()
		if length_squared <= MIN_SEGMENT_LENGTH * MIN_SEGMENT_LENGTH:
			continue
		var weight := clampf(
			(position - first["position"]).dot(segment) / length_squared,
			0.0,
			1.0
		)
		var projected: Vector3 = first["position"] + segment * weight
		var squared_distance := position.distance_squared_to(projected)
		if squared_distance < best_squared_distance:
			best_squared_distance = squared_distance
			var projected_tangent := _interpolate_tangent(
				first["tangent"],
				second["tangent"],
				weight,
				segment
			)
			var road_distance := lerpf(
				first["distance"],
				second["distance"],
				weight
			)
			best_result = {
				"valid": true,
				"position": projected,
				"tangent": projected_tangent,
				"curvature": lerpf(
					first["curvature"],
					second["curvature"],
					weight
				),
				"signed_curvature": lerpf(
					first["signed_curvature"],
					second["signed_curvature"],
					weight
				),
				"distance": road_distance,
				"s": road_distance,
				"d": _signed_lateral_offset(
					position,
					projected,
					projected_tangent
				),
				"segment_index": first["index"],
			}

	return best_result


func sample_at_distance(distance: float) -> Dictionary:
	if _samples.is_empty():
		return _invalid_result()
	if distance <= _samples.front()["distance"]:
		return _sample_result(_samples.front(), _samples.front()["position"])
	if distance >= _samples.back()["distance"]:
		return _sample_result(_samples.back(), _samples.back()["position"])

	for index in range(_samples.size() - 1):
		var first: Dictionary = _samples[index]
		var second: Dictionary = _samples[index + 1]
		if distance > second["distance"]:
			continue
		var span: float = second["distance"] - first["distance"]
		var weight := clampf((distance - first["distance"]) / maxf(span, MIN_SPACING), 0.0, 1.0)
		var tangent := _interpolate_tangent(
			first["tangent"],
			second["tangent"],
			weight,
			first["tangent"]
		)
		return {
			"valid": true,
			"position": first["position"].lerp(second["position"], weight),
			"tangent": tangent,
			"curvature": lerpf(first["curvature"], second["curvature"], weight),
			"signed_curvature": lerpf(
				first["signed_curvature"],
				second["signed_curvature"],
				weight
			),
			"distance": distance,
			"s": distance,
			"d": 0.0,
			"index": first["index"],
		}

	return _sample_result(_samples.back(), _samples.back()["position"])


func max_curvature_between(from_distance: float, to_distance: float) -> float:
	if _samples.is_empty():
		return 0.0
	var lower := minf(from_distance, to_distance)
	var upper := maxf(from_distance, to_distance)
	var maximum := 0.0
	for sample in _samples:
		if sample["distance"] < lower or sample["distance"] > upper:
			continue
		maximum = maxf(maximum, sample["curvature"])
	return maximum


func get_curvature_profile_between(
	from_distance: float,
	to_distance: float
) -> Array[Dictionary]:
	var profile: Array[Dictionary] = []
	if _samples.is_empty():
		return profile
	var lower := minf(from_distance, to_distance)
	var upper := maxf(from_distance, to_distance)
	for sample in _samples:
		if sample["distance"] < lower or sample["distance"] > upper:
			continue
		profile.append({
			"distance": sample["distance"],
			"curvature": sample["curvature"],
			"signed_curvature": sample["signed_curvature"],
		})
	return profile


func prune_before_distance(distance: float) -> void:
	while _samples.size() > 2 and _samples[1]["distance"] <= distance:
		_samples.pop_front()


func _append_sample(position: Vector3, tangent: Vector3) -> void:
	var safe_tangent := _safe_tangent(tangent, Vector3.FORWARD)
	var signed_curvature := 0.0
	var cumulative_distance := 0.0
	if not _samples.is_empty():
		var previous: Dictionary = _samples.back()
		cumulative_distance = previous["distance"] + _sample_spacing
		signed_curvature = _horizontal_signed_curvature(
			previous["tangent"],
			safe_tangent,
			_sample_spacing
		)

	_samples.append({
		"position": position,
		"tangent": safe_tangent,
		"curvature": absf(signed_curvature),
		"signed_curvature": signed_curvature,
		"distance": cumulative_distance,
		"index": _next_index,
	})
	_next_index += 1


func _local_index_for_global_hint(hint_index: int) -> int:
	for index in range(_samples.size()):
		if _samples[index]["index"] >= hint_index:
			return index
	return maxi(_samples.size() - 1, 0)


func _sample_result(sample: Dictionary, position: Vector3) -> Dictionary:
	return {
		"valid": true,
		"position": position,
		"tangent": sample["tangent"],
		"curvature": sample["curvature"],
		"signed_curvature": sample["signed_curvature"],
		"distance": sample["distance"],
		"s": sample["distance"],
		"d": 0.0,
		"index": sample["index"],
	}


func _single_sample_projection(sample: Dictionary, query: Vector3) -> Dictionary:
	var result := _sample_result(sample, sample["position"])
	result["d"] = _signed_lateral_offset(
		query,
		sample["position"],
		sample["tangent"]
	)
	result["segment_index"] = sample["index"]
	return result


func _invalid_result() -> Dictionary:
	return {
		"valid": false,
		"position": Vector3.ZERO,
		"tangent": Vector3.FORWARD,
		"curvature": 0.0,
		"signed_curvature": 0.0,
		"distance": 0.0,
		"s": 0.0,
		"d": 0.0,
		"index": -1,
		"segment_index": -1,
	}


func _safe_tangent(value: Vector3, fallback: Vector3) -> Vector3:
	if value.length_squared() > MIN_SEGMENT_LENGTH * MIN_SEGMENT_LENGTH:
		return value.normalized()
	if fallback.length_squared() > MIN_SEGMENT_LENGTH * MIN_SEGMENT_LENGTH:
		return fallback.normalized()
	return Vector3.FORWARD


func _interpolate_tangent(
	from: Vector3,
	to: Vector3,
	weight: float,
	fallback: Vector3
) -> Vector3:
	var blended := from.lerp(to, weight)
	return _safe_tangent(blended, fallback)


func _horizontal_signed_curvature(
	from: Vector3,
	to: Vector3,
	distance: float
) -> float:
	var from_flat := Vector3(from.x, 0.0, from.z)
	var to_flat := Vector3(to.x, 0.0, to.z)
	if from_flat.length_squared() <= MIN_SEGMENT_LENGTH * MIN_SEGMENT_LENGTH:
		return 0.0
	if to_flat.length_squared() <= MIN_SEGMENT_LENGTH * MIN_SEGMENT_LENGTH:
		return 0.0
	from_flat = from_flat.normalized()
	to_flat = to_flat.normalized()
	var signed_angle := atan2(
		from_flat.cross(to_flat).dot(Vector3.UP),
		from_flat.dot(to_flat)
	)
	return signed_angle / maxf(
		distance,
		MIN_SPACING
	)


func _signed_lateral_offset(
	position: Vector3,
	road_position: Vector3,
	tangent: Vector3
) -> float:
	# +d and +curvature both point toward road right; forward remains local +Z.
	var road_right := Vector3.UP.cross(tangent)
	if road_right.length_squared() <= MIN_SEGMENT_LENGTH * MIN_SEGMENT_LENGTH:
		return 0.0
	return (position - road_position).dot(road_right.normalized())
