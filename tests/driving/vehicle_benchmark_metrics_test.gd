class_name VehicleBenchmarkMetricsTest
extends GdUnitTestSuite

const Metrics = preload(
	"res://Scripts/Driving/vehicle_benchmark_metrics.gd"
)


func test_metric_names_and_units_are_stable() -> void:
	var units: Dictionary = Metrics.metric_units()

	assert_str(units["lateral_error_rms_m"]).is_equal("m")
	assert_str(units["lateral_error_peak_m"]).is_equal("m")
	assert_str(units.get("heading_error_rms_rad", "")).is_equal("rad")
	assert_str(units.get("heading_error_peak_rad", "")).is_equal("rad")
	assert_str(units["angular_speed_peak_rad_s"]).is_equal("rad/s")
	assert_str(units["landing_recovery_time_s"]).is_equal("s")
	assert_str(units.get("speed_min_mps", "")).is_equal("m/s")
	assert_str(units.get("speed_p50_mps", "")).is_equal("m/s")
	assert_str(units.get("duration_s", "")).is_equal("s")
	assert_str(units["physics_step_p50_ms"]).is_equal("ms")
	assert_str(units["physics_step_p95_ms"]).is_equal("ms")
	assert_str(units["planning_step_p50_ms"]).is_equal("ms")
	assert_str(units["planning_step_p95_ms"]).is_equal("ms")
	assert_str(
		units.get("planning_candidate_count_peak", "")
	).is_equal("count")
	assert_str(units.get("planning_update_count", "")).is_equal("count")
	assert_str(units["sample_count"]).is_equal("count")


func test_summarizes_stability_recovery_and_duration_percentiles() -> void:
	var samples: Array[Dictionary] = [
		_sample(0.0, 3.0, 1.0, 1.0, false, true, 0.2),
		_sample(1.0, -4.0, 5.0, 2.0, true, false),
		_sample(2.0, 0.0, 3.0, 3.0, true, false, 0.6),
		_sample(3.0, 1.0, 2.0, 4.0, false, false),
		_sample(4.25, -2.0, 4.0, 5.0, false, true),
	]

	var result: Dictionary = Metrics.summarize(samples)
	var metrics: Dictionary = result["metrics"]

	assert_bool(result["valid"]).is_true()
	assert_float(metrics["lateral_error_rms_m"]).is_equal_approx(
		sqrt(30.0 / 5.0),
		0.0001
	)
	assert_float(metrics["lateral_error_peak_m"]).is_equal_approx(4.0, 0.0001)
	assert_float(metrics["angular_speed_peak_rad_s"]).is_equal_approx(
		5.0,
		0.0001
	)
	assert_float(metrics["landing_recovery_time_s"]).is_equal_approx(
		1.25,
		0.0001
	)
	assert_float(metrics["physics_step_p50_ms"]).is_equal_approx(3.0, 0.0001)
	assert_float(metrics["physics_step_p95_ms"]).is_equal_approx(4.8, 0.0001)
	assert_float(metrics["planning_step_p50_ms"]).is_equal_approx(0.4, 0.0001)
	assert_float(metrics["planning_step_p95_ms"]).is_equal_approx(0.58, 0.0001)
	assert_int(metrics["sample_count"]).is_equal(5)


func test_summarizes_heading_speed_duration_and_planning_workload() -> void:
	var result: Dictionary = Metrics.summarize([
		_sample(10.0, 0.0, 0.0, 1.0, false, true, 0.2, 0.1, 50.0, 15),
		_sample(12.0, 0.0, 0.0, 1.0, false, true, 0.4, -0.2, 60.0, 9),
	])
	var metrics: Dictionary = result["metrics"]

	assert_float(metrics["heading_error_rms_rad"]).is_equal_approx(
		sqrt(0.025),
		0.0001
	)
	assert_float(metrics["heading_error_peak_rad"]).is_equal_approx(0.2, 0.0001)
	assert_float(metrics["speed_min_mps"]).is_equal_approx(50.0, 0.0001)
	assert_float(metrics["speed_p50_mps"]).is_equal_approx(55.0, 0.0001)
	assert_float(metrics["duration_s"]).is_equal_approx(2.0, 0.0001)
	assert_int(metrics["planning_candidate_count_peak"]).is_equal(15)
	assert_int(metrics["planning_update_count"]).is_equal(2)


func test_reports_not_applicable_when_no_landing_occurs() -> void:
	var result: Dictionary = Metrics.summarize([
		_sample(0.0, 0.0, 0.0, 1.0, false, true),
		_sample(1.0, 0.0, 0.0, 1.0, false, true),
	])

	assert_bool(result["valid"]).is_true()
	assert_float(
		result["metrics"]["landing_recovery_time_s"]
	).is_equal_approx(-1.0, 0.0001)


func test_classifies_failure_reasons_into_stable_categories() -> void:
	var result: Dictionary = Metrics.summarize(
		[_sample(0.0, 0.0, 0.0, 1.0, false, true)],
		[
			{"reason": "non_finite_state"},
			{"reason": "rollover"},
			{"reason": "off_road"},
			{"reason": "landing_timeout"},
			{"reason": "scenario_timeout"},
			{"reason": "unrecognized"},
			{"reason": "rollover"},
		]
	)
	var failures: Dictionary = result["failures"]

	assert_int(result["failure_count"]).is_equal(7)
	assert_int(failures["non_finite"]).is_equal(1)
	assert_int(failures["rollover"]).is_equal(2)
	assert_int(failures["off_road"]).is_equal(1)
	assert_int(failures["landing_recovery"]).is_equal(1)
	assert_int(failures["timeout"]).is_equal(1)
	assert_int(failures["other"]).is_equal(1)


func test_empty_samples_return_an_explicit_failure() -> void:
	var result: Dictionary = Metrics.summarize([])

	assert_bool(result["valid"]).is_false()
	assert_str(result["error_code"]).is_equal("empty_samples")
	assert_bool(result["metrics"].is_empty()).is_true()


func test_empty_samples_preserve_failures_that_happened_during_warmup() -> void:
	var result: Dictionary = Metrics.summarize(
		[],
		[{"reason": "off_road", "time_s": 2.0}]
	)

	assert_bool(result["valid"]).is_false()
	assert_str(result["error_code"]).is_equal("empty_samples")
	assert_int(result["failure_count"]).is_equal(1)
	assert_int(result["failures"]["off_road"]).is_equal(1)


func test_missing_required_field_returns_sample_location() -> void:
	var sample: Dictionary = _sample(0.0, 0.0, 0.0, 1.0, false, true)
	sample.erase("lateral_error_m")

	var result: Dictionary = Metrics.summarize([sample])

	assert_bool(result["valid"]).is_false()
	assert_str(result["error_code"]).is_equal("invalid_sample")
	assert_int(result["sample_index"]).is_equal(0)
	assert_str(result["field"]).is_equal("lateral_error_m")


func test_non_finite_sample_returns_sample_location() -> void:
	var result: Dictionary = Metrics.summarize([
		_sample(0.0, NAN, 0.0, 1.0, false, true),
	])

	assert_bool(result["valid"]).is_false()
	assert_str(result["error_code"]).is_equal("non_finite_sample")
	assert_int(result["sample_index"]).is_equal(0)
	assert_str(result["field"]).is_equal("lateral_error_m")


func test_non_monotonic_time_is_rejected() -> void:
	var result: Dictionary = Metrics.summarize([
		_sample(1.0, 0.0, 0.0, 1.0, false, true),
		_sample(0.5, 0.0, 0.0, 1.0, false, true),
	])

	assert_bool(result["valid"]).is_false()
	assert_str(result["error_code"]).is_equal("invalid_sample")
	assert_int(result["sample_index"]).is_equal(1)
	assert_str(result["field"]).is_equal("time_s")


func _sample(
	time_s: float,
	lateral_error_m: float,
	angular_speed_rad_s: float,
	physics_step_ms: float,
	airborne: bool,
	stable: bool,
	planning_step_ms: Variant = null,
	heading_error_rad: float = 0.0,
	speed_mps: float = 0.0,
	planning_candidate_count: Variant = null
) -> Dictionary:
	var sample := {
		"time_s": time_s,
		"lateral_error_m": lateral_error_m,
		"heading_error_rad": heading_error_rad,
		"angular_speed_rad_s": angular_speed_rad_s,
		"speed_mps": speed_mps,
		"physics_step_ms": physics_step_ms,
		"airborne": airborne,
		"stable": stable,
	}
	if planning_step_ms != null:
		sample["planning_step_ms"] = planning_step_ms
	if planning_candidate_count != null:
		sample["planning_candidate_count"] = planning_candidate_count
	return sample
