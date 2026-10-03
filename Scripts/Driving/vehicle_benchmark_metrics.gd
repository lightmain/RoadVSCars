class_name VehicleBenchmarkMetrics
extends RefCounted

# Public result keys include their units so benchmark files remain self-describing.
const METRIC_UNITS: Dictionary = {
	"lateral_error_rms_m": "m",
	"lateral_error_peak_m": "m",
	"heading_error_rms_rad": "rad",
	"heading_error_peak_rad": "rad",
	"angular_speed_peak_rad_s": "rad/s",
	"landing_recovery_time_s": "s",
	"speed_min_mps": "m/s",
	"speed_p50_mps": "m/s",
	"duration_s": "s",
	"physics_step_p50_ms": "ms",
	"physics_step_p95_ms": "ms",
	"planning_step_p50_ms": "ms",
	"planning_step_p95_ms": "ms",
	"planning_candidate_count_peak": "count",
	"planning_update_count": "count",
	"sample_count": "count",
}

const FAILURE_CATEGORIES: Array[StringName] = [
	&"non_finite",
	&"rollover",
	&"off_road",
	&"landing_recovery",
	&"timeout",
	&"other",
]

const REQUIRED_NUMBER_FIELDS: Array[StringName] = [
	&"time_s",
	&"lateral_error_m",
	&"heading_error_rad",
	&"angular_speed_rad_s",
	&"speed_mps",
	&"physics_step_ms",
]

const REQUIRED_BOOL_FIELDS: Array[StringName] = [
	&"airborne",
	&"stable",
]


static func metric_units() -> Dictionary:
	return METRIC_UNITS.duplicate(true)


static func summarize(
	samples: Array,
	failure_events: Array = []
) -> Dictionary:
	var failure_validation := _validate_failure_events(failure_events)
	if not failure_validation["valid"]:
		return failure_validation

	if samples.is_empty():
		return _error_result(
			&"empty_samples",
			-1,
			&"",
			failure_events
		)
	var validation := _validate_samples(samples)
	if not validation["valid"]:
		return _add_failure_summary(validation, failure_events)

	var lateral_squared_sum: float = 0.0
	var lateral_peak: float = 0.0
	var heading_squared_sum: float = 0.0
	var heading_peak: float = 0.0
	var angular_speed_peak: float = 0.0
	var speeds: Array[float] = []
	var physics_step_times: Array[float] = []
	var planning_step_times: Array[float] = []
	var planning_candidate_count_peak: int = 0
	var landing_time: float = -1.0
	var landing_recovery_time: float = -1.0
	var was_airborne: bool = false

	for sample_value in samples:
		var sample := sample_value as Dictionary
		var lateral_error: float = float(sample["lateral_error_m"])
		var heading_error: float = float(sample["heading_error_rad"])
		var angular_speed: float = float(sample["angular_speed_rad_s"])
		var is_airborne: bool = sample["airborne"]
		var is_stable: bool = sample["stable"]

		lateral_squared_sum += lateral_error * lateral_error
		lateral_peak = maxf(lateral_peak, absf(lateral_error))
		heading_squared_sum += heading_error * heading_error
		heading_peak = maxf(heading_peak, absf(heading_error))
		angular_speed_peak = maxf(angular_speed_peak, angular_speed)
		speeds.append(float(sample["speed_mps"]))
		physics_step_times.append(float(sample["physics_step_ms"]))
		if sample.has("planning_step_ms"):
			planning_step_times.append(float(sample["planning_step_ms"]))
		if sample.has("planning_candidate_count"):
			planning_candidate_count_peak = maxi(
				planning_candidate_count_peak,
				int(sample["planning_candidate_count"])
			)

		if landing_time < 0.0 and was_airborne and not is_airborne:
			landing_time = float(sample["time_s"])
		if (
			landing_time >= 0.0
			and landing_recovery_time < 0.0
			and not is_airborne
			and is_stable
		):
			landing_recovery_time = float(sample["time_s"]) - landing_time
		was_airborne = is_airborne

	var metrics := {
		"lateral_error_rms_m": sqrt(
			lateral_squared_sum / float(samples.size())
		),
		"lateral_error_peak_m": lateral_peak,
		"heading_error_rms_rad": sqrt(
			heading_squared_sum / float(samples.size())
		),
		"heading_error_peak_rad": heading_peak,
		"angular_speed_peak_rad_s": angular_speed_peak,
		"landing_recovery_time_s": landing_recovery_time,
		"speed_min_mps": _minimum(speeds),
		"speed_p50_mps": _percentile(speeds, 0.50),
		"duration_s": (
			float(samples.back()["time_s"])
			- float(samples.front()["time_s"])
		),
		"physics_step_p50_ms": _percentile(physics_step_times, 0.50),
		"physics_step_p95_ms": _percentile(physics_step_times, 0.95),
		"planning_step_p50_ms": _percentile(planning_step_times, 0.50),
		"planning_step_p95_ms": _percentile(planning_step_times, 0.95),
		"planning_candidate_count_peak": planning_candidate_count_peak,
		"planning_update_count": planning_step_times.size(),
		"sample_count": samples.size(),
	}
	return {
		"valid": true,
		"error_code": "",
		"sample_index": -1,
		"field": "",
		"metrics": metrics,
		"metric_units": metric_units(),
		"failure_count": failure_events.size(),
		"failures": _failure_counts(failure_events),
	}


static func classify_failure(reason: StringName) -> StringName:
	match reason:
		&"non_finite_state", &"non_finite_command", &"non_finite_force":
			return &"non_finite"
		&"rollover":
			return &"rollover"
		&"off_road", &"despawned_off_road":
			return &"off_road"
		&"landing_timeout", &"landing_not_recovered":
			return &"landing_recovery"
		&"scenario_timeout", &"duration_timeout":
			return &"timeout"
		_:
			return &"other"


static func _validate_samples(samples: Array) -> Dictionary:
	var previous_time: float = -1.0
	for index in range(samples.size()):
		var sample_value: Variant = samples[index]
		if typeof(sample_value) != TYPE_DICTIONARY:
			return _error_result(&"invalid_sample", index, &"sample")
		var sample := sample_value as Dictionary

		for field in REQUIRED_NUMBER_FIELDS:
			if not sample.has(field):
				return _error_result(&"invalid_sample", index, field)
			if not _is_finite_number(sample[field]):
				return _error_result(&"non_finite_sample", index, field)

		for field in REQUIRED_BOOL_FIELDS:
			if not sample.has(field) or typeof(sample[field]) != TYPE_BOOL:
				return _error_result(&"invalid_sample", index, field)

		var time_s: float = float(sample["time_s"])
		if time_s < 0.0 or time_s < previous_time:
			return _error_result(&"invalid_sample", index, &"time_s")
		if float(sample["angular_speed_rad_s"]) < 0.0:
			return _error_result(
				&"invalid_sample",
				index,
				&"angular_speed_rad_s"
			)
		if float(sample["speed_mps"]) < 0.0:
			return _error_result(&"invalid_sample", index, &"speed_mps")
		if float(sample["physics_step_ms"]) < 0.0:
			return _error_result(&"invalid_sample", index, &"physics_step_ms")
		if sample.has("planning_step_ms"):
			if not _is_finite_number(sample["planning_step_ms"]):
				return _error_result(
					&"non_finite_sample",
					index,
					&"planning_step_ms"
				)
			if float(sample["planning_step_ms"]) < 0.0:
				return _error_result(
					&"invalid_sample",
					index,
					&"planning_step_ms"
				)
		if sample.has("planning_candidate_count"):
			if (
				not _is_finite_number(sample["planning_candidate_count"])
				or int(sample["planning_candidate_count"]) < 0
			):
				return _error_result(
					&"invalid_sample",
					index,
					&"planning_candidate_count"
				)
		previous_time = time_s

	return {"valid": true}


static func _validate_failure_events(failure_events: Array) -> Dictionary:
	for index in range(failure_events.size()):
		var event_value: Variant = failure_events[index]
		if typeof(event_value) != TYPE_DICTIONARY:
			return _error_result(&"invalid_failure_event", index, &"event")
		var event := event_value as Dictionary
		if not event.has("reason"):
			return _error_result(&"invalid_failure_event", index, &"reason")
		if (
			typeof(event["reason"]) != TYPE_STRING
			and typeof(event["reason"]) != TYPE_STRING_NAME
		):
			return _error_result(&"invalid_failure_event", index, &"reason")
	return {"valid": true}


static func _is_finite_number(value: Variant) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	return is_finite(float(value))


static func _percentile(values: Array[float], ratio: float) -> float:
	if values.is_empty():
		return -1.0
	var sorted_values := values.duplicate()
	sorted_values.sort()
	var rank := clampf(ratio, 0.0, 1.0) * float(sorted_values.size() - 1)
	var lower_index := int(floor(rank))
	var upper_index := int(ceil(rank))
	if lower_index == upper_index:
		return sorted_values[lower_index]
	return lerpf(
		sorted_values[lower_index],
		sorted_values[upper_index],
		rank - float(lower_index)
	)


static func _minimum(values: Array[float]) -> float:
	if values.is_empty():
		return -1.0
	var result: float = values.front()
	for value in values:
		result = minf(result, value)
	return result


static func _empty_failure_counts() -> Dictionary:
	var counts: Dictionary = {}
	for category in FAILURE_CATEGORIES:
		counts[category] = 0
	return counts


static func _failure_counts(failure_events: Array) -> Dictionary:
	var counts := _empty_failure_counts()
	for event_value in failure_events:
		var event := event_value as Dictionary
		var category := classify_failure(StringName(event["reason"]))
		counts[category] = int(counts[category]) + 1
	return counts


static func _add_failure_summary(
	result: Dictionary,
	failure_events: Array
) -> Dictionary:
	result["failure_count"] = failure_events.size()
	result["failures"] = _failure_counts(failure_events)
	return result


static func _error_result(
	error_code: StringName,
	sample_index: int,
	field: StringName,
	failure_events: Array = []
) -> Dictionary:
	return {
		"valid": false,
		"error_code": String(error_code),
		"sample_index": sample_index,
		"field": String(field),
		"metrics": {},
		"metric_units": metric_units(),
		"failure_count": failure_events.size(),
		"failures": _failure_counts(failure_events),
	}
