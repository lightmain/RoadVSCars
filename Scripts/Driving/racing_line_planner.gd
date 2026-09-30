class_name RacingLinePlanner
extends RefCounted

const MIN_DISTANCE: float = 0.0001
const DEFAULT_CURVATURE_THRESHOLD: float = 0.001


static func plan(
	samples: Array,
	road_half_width: float,
	vehicle_half_width: float,
	safety_margin: float,
	previous_offset: float = 0.0,
	max_offset_rate: float = 0.5,
	curvature_threshold: float = DEFAULT_CURVATURE_THRESHOLD,
	target_speed: float = 0.0
) -> Array[Dictionary]:
	var trajectory: Array[Dictionary] = []
	if samples.is_empty():
		return trajectory

	var offset_limit := maxf(
		_finite_or_zero(road_half_width)
		- maxf(_finite_or_zero(vehicle_half_width), 0.0)
		- maxf(_finite_or_zero(safety_margin), 0.0),
		0.0
	)
	var desired_offsets := PackedFloat64Array()
	desired_offsets.resize(samples.size())
	_write_complete_curve_offsets(
		samples,
		desired_offsets,
		offset_limit,
		maxf(absf(_finite_or_zero(curvature_threshold)), MIN_DISTANCE)
	)

	var offset := clampf(
		_finite_or_zero(previous_offset),
		-offset_limit,
		offset_limit
	)
	var safe_offset_rate := maxf(_finite_or_zero(max_offset_rate), 0.0)
	var safe_target_speed := maxf(_finite_or_zero(target_speed), 0.0)
	var previous_distance := _sample_distance(samples.front(), 0.0)
	for index in samples.size():
		var sample: Dictionary = samples[index]
		var distance := _sample_distance(sample, previous_distance)
		if index > 0:
			var distance_step := maxf(distance - previous_distance, 0.0)
			offset = move_toward(
				offset,
				clampf(desired_offsets[index], -offset_limit, offset_limit),
				safe_offset_rate * distance_step
			)
		trajectory.append(_trajectory_sample(
			sample,
			distance,
			offset,
			safe_target_speed
		))
		previous_distance = distance
	_recalculate_trajectory_geometry(trajectory)
	return trajectory


static func _write_complete_curve_offsets(
	samples: Array,
	desired_offsets: PackedFloat64Array,
	offset_limit: float,
	curvature_threshold: float
) -> void:
	var group_start := -1
	var group_sign := 0.0
	for index in range(samples.size() + 1):
		var curvature_sign := 0.0
		if index < samples.size():
			var signed_curvature := _sample_signed_curvature(samples[index])
			if absf(signed_curvature) >= curvature_threshold:
				curvature_sign = signf(signed_curvature)

		if group_start < 0 and curvature_sign != 0.0:
			group_start = index
			group_sign = curvature_sign
			continue
		if group_start < 0 or curvature_sign == group_sign:
			continue

		var group_end := index - 1
		if (
			group_end < samples.size() - 1
			and group_end - group_start >= 2
		):
			_write_curve_offsets(
				samples,
				desired_offsets,
				group_start,
				group_end,
				group_sign,
				offset_limit
			)
		group_start = index if curvature_sign != 0.0 else -1
		group_sign = curvature_sign


static func _write_curve_offsets(
	samples: Array,
	desired_offsets: PackedFloat64Array,
	start_index: int,
	end_index: int,
	curve_sign: float,
	offset_limit: float
) -> void:
	var apex_index := start_index
	var peak_curvature := 0.0
	for index in range(start_index, end_index + 1):
		var curvature := absf(_sample_signed_curvature(samples[index]))
		if curvature > peak_curvature:
			peak_curvature = curvature
			apex_index = index

	var outside_offset := -curve_sign * offset_limit
	var inside_offset := curve_sign * offset_limit
	for index in range(start_index, apex_index + 1):
		var weight := _distance_weight(
			samples,
			start_index,
			apex_index,
			index
		)
		desired_offsets[index] = lerpf(
			outside_offset,
			inside_offset,
			_smoothstep(weight)
		)
	for index in range(apex_index, end_index + 1):
		var weight := _distance_weight(
			samples,
			apex_index,
			end_index,
			index
		)
		desired_offsets[index] = lerpf(
			inside_offset,
			outside_offset,
			_smoothstep(weight)
		)


static func _distance_weight(
	samples: Array,
	start_index: int,
	end_index: int,
	index: int
) -> float:
	if start_index == end_index:
		return 1.0
	var start_distance := _sample_distance(samples[start_index], 0.0)
	var end_distance := _sample_distance(samples[end_index], start_distance)
	var distance_span := end_distance - start_distance
	if distance_span <= MIN_DISTANCE:
		return float(index - start_index) / float(end_index - start_index)
	var distance := _sample_distance(samples[index], start_distance)
	return clampf(
		(distance - start_distance) / distance_span,
		0.0,
		1.0
	)


static func _smoothstep(weight: float) -> float:
	var clamped := clampf(weight, 0.0, 1.0)
	return clamped * clamped * (3.0 - 2.0 * clamped)


static func _trajectory_sample(
	sample: Dictionary,
	distance: float,
	lateral_offset: float,
	target_speed: float
) -> Dictionary:
	var position: Vector3 = sample.get("position", Vector3.ZERO)
	var tangent: Vector3 = sample.get("tangent", Vector3.BACK)
	var road_right := Vector3.UP.cross(tangent)
	if road_right.length_squared() > MIN_DISTANCE:
		position += road_right.normalized() * lateral_offset
	var signed_curvature := _sample_signed_curvature(sample)
	return {
		"position": position,
		"tangent": tangent,
		"road_tangent": tangent,
		"curvature": absf(signed_curvature),
		"signed_curvature": signed_curvature,
		"distance": distance,
		"s": distance,
		"lateral_offset": lateral_offset,
		"target_speed": target_speed,
	}


static func _recalculate_trajectory_geometry(
	trajectory: Array[Dictionary]
) -> void:
	if trajectory.size() < 2:
		return
	var tangents: Array[Vector3] = []
	for index in trajectory.size():
		var previous_index := maxi(index - 1, 0)
		var next_index := mini(index + 1, trajectory.size() - 1)
		var direction: Vector3 = (
			trajectory[next_index]["position"]
			- trajectory[previous_index]["position"]
		)
		var fallback: Vector3 = trajectory[index]["road_tangent"]
		tangents.append(
			direction.normalized()
			if direction.length_squared() > MIN_DISTANCE
			else fallback
		)
	for index in trajectory.size():
		trajectory[index]["tangent"] = tangents[index]
		if index == 0:
			trajectory[index]["curvature"] = 0.0
			trajectory[index]["signed_curvature"] = 0.0
			continue
		var position_delta: Vector3 = (
			trajectory[index]["position"]
			- trajectory[index - 1]["position"]
		)
		var distance_step := maxf(
			Vector2(position_delta.x, position_delta.z).length(),
			MIN_DISTANCE
		)
		var signed_curvature := _horizontal_signed_curvature(
			tangents[index - 1],
			tangents[index],
			distance_step
		)
		trajectory[index]["curvature"] = absf(signed_curvature)
		trajectory[index]["signed_curvature"] = signed_curvature


static func _horizontal_signed_curvature(
	from: Vector3,
	to: Vector3,
	distance: float
) -> float:
	var from_flat := Vector3(from.x, 0.0, from.z)
	var to_flat := Vector3(to.x, 0.0, to.z)
	if from_flat.length_squared() <= MIN_DISTANCE:
		return 0.0
	if to_flat.length_squared() <= MIN_DISTANCE:
		return 0.0
	from_flat = from_flat.normalized()
	to_flat = to_flat.normalized()
	return atan2(
		from_flat.cross(to_flat).dot(Vector3.UP),
		from_flat.dot(to_flat)
	) / maxf(distance, MIN_DISTANCE)


static func _sample_distance(sample: Dictionary, fallback: float) -> float:
	var distance := float(sample.get("distance", fallback))
	return distance if is_finite(distance) else fallback


static func _sample_signed_curvature(sample: Dictionary) -> float:
	var curvature := float(sample.get("signed_curvature", 0.0))
	return curvature if is_finite(curvature) else 0.0


static func _finite_or_zero(value: float) -> float:
	return value if is_finite(value) else 0.0
