class_name VehicleBenchmarkTest
extends GdUnitTestSuite

const Scenarios = preload(
	"res://Scripts/Driving/vehicle_benchmark_scenarios.gd"
)
const BenchmarkRunner = preload(
	"res://Scenes/Benchmarks/vehicle_benchmark.gd"
)
const BenchmarkScene = preload(
	"res://Scenes/Benchmarks/vehicle_benchmark.tscn"
)
const ArcadeVehicleV2Scene = preload(
	"res://Scenes/Entities/ArcadeVehicleV2.tscn"
)


func test_scenario_ids_and_recording_windows_are_fixed() -> void:
	var ids: Array[StringName] = Scenarios.scenario_ids()

	assert_array(ids).contains_exactly([
		&"high_speed_straight",
		&"sustained_curve",
		&"s_curve",
		&"jump_landing",
		&"dynamic_road_long_run",
	])
	for scenario_id in ids:
		var scenario: Dictionary = Scenarios.get_scenario(scenario_id)
		assert_str(scenario["id"]).is_equal(String(scenario_id))
		assert_int(scenario["seed"]).is_greater(0)
		assert_float(scenario["warmup_s"]).is_greater_equal(5.0)
		assert_float(scenario["measurement_s"]).is_greater(0.0)
		assert_float(scenario["timeout_s"]).is_greater(
			scenario["warmup_s"] + scenario["measurement_s"]
		)
		assert_bool(scenario.has("route")).is_true()
		assert_bool(scenario.has("target_speed_mps")).is_true()

	assert_float(
		Scenarios.get_scenario(&"high_speed_straight")["measurement_s"]
	).is_equal_approx(60.0, 0.001)
	assert_float(
		Scenarios.get_scenario(&"high_speed_straight")["warmup_s"]
	).is_equal_approx(20.0, 0.001)
	assert_float(
		Scenarios.get_scenario(&"dynamic_road_long_run")["measurement_s"]
	).is_equal_approx(120.0, 0.001)


func test_scenario_route_input_is_deterministic_for_a_seed() -> void:
	for scenario_id in Scenarios.scenario_ids():
		var scenario: Dictionary = Scenarios.get_scenario(scenario_id)
		var first: Dictionary = Scenarios.road_pose(
			scenario,
			437.25
		)
		var second: Dictionary = Scenarios.road_pose(
			scenario,
			437.25
		)

		assert_vector(first["position"]).is_equal_approx(
			second["position"],
			Vector3.ONE * 0.000001
		)
		assert_vector(first["tangent"]).is_equal_approx(
			second["tangent"],
			Vector3.ONE * 0.000001
		)


func test_dynamic_route_changes_with_seed_but_remains_normalized() -> void:
	var first := Scenarios.get_scenario(&"dynamic_road_long_run", 1201)
	var second := Scenarios.get_scenario(&"dynamic_road_long_run", 1202)

	var first_pose: Dictionary = Scenarios.road_pose(first, 300.0)
	var repeat_pose: Dictionary = Scenarios.road_pose(first, 300.0)
	var second_pose: Dictionary = Scenarios.road_pose(second, 300.0)

	assert_vector(first_pose["position"]).is_equal(repeat_pose["position"])
	assert_vector(first_pose["position"]).is_not_equal(
		second_pose["position"]
	)
	assert_float(first_pose["tangent"].length()).is_equal_approx(1.0, 0.0001)
	assert_float(second_pose["tangent"].length()).is_equal_approx(1.0, 0.0001)


func test_every_route_starts_at_the_existing_road_boundary() -> void:
	for scenario_id in Scenarios.scenario_ids():
		var scenario: Dictionary = Scenarios.get_scenario(scenario_id)
		var pose: Dictionary = Scenarios.road_pose(scenario, 0.0)

		assert_vector(pose["position"]).is_equal_approx(
			Scenarios.ROAD_START,
			Vector3.ONE * 0.000001
		)


func test_straight_route_uses_project_positive_z_forward_convention() -> void:
	var scenario := Scenarios.get_scenario(&"high_speed_straight")
	var pose: Dictionary = Scenarios.road_pose(scenario, 100.0)

	assert_vector(pose["position"]).is_equal_approx(
		Vector3(0.0, 0.0, 125.0),
		Vector3.ONE * 0.000001
	)
	assert_vector(pose["tangent"]).is_equal(Vector3(0.0, 0.0, 1.0))


func test_benchmark_camera_positive_z_matches_scenario_travel_direction() -> void:
	var scenario := Scenarios.get_scenario(&"s_curve")
	var pose: Dictionary = Scenarios.road_pose(scenario, 100.0)
	var camera_transform: Transform3D = (
		BenchmarkRunner.camera_transform_for_road_pose(pose)
	)

	assert_vector(camera_transform.basis.z).is_equal_approx(
		pose["tangent"],
		Vector3.ONE * 0.000001
	)


func test_end_reason_uses_only_explicit_scenario_state() -> void:
	var scenario := Scenarios.get_scenario(&"s_curve")
	var end_time: float = scenario["warmup_s"] + scenario["measurement_s"]

	assert_str(
		Scenarios.end_reason(scenario, end_time - 0.01, true)
	).is_empty()
	assert_str(
		Scenarios.end_reason(scenario, end_time, true)
	).is_equal("completed")
	assert_str(
		Scenarios.end_reason(scenario, 1.0, false)
	).is_equal("vehicle_lost")
	assert_str(
		Scenarios.end_reason(scenario, scenario["timeout_s"], true)
	).is_equal("scenario_timeout")


func test_runner_options_have_deterministic_defaults_and_overrides() -> void:
	var defaults: Dictionary = BenchmarkRunner.parse_options(
		PackedStringArray()
	)
	var options: Dictionary = BenchmarkRunner.parse_options(PackedStringArray([
		"--scenario=s_curve",
		"--seed=9901",
		"--run=3",
		"--label=alpha-1.0",
		"--vehicle=arcade_v2",
		"--controller=mpc",
		"--racing-line=true",
	]))

	assert_str(defaults["scenario"]).is_equal("high_speed_straight")
	assert_int(defaults["run"]).is_equal(1)
	assert_str(defaults.get("vehicle", "")).is_equal("basic")
	assert_str(defaults.get("controller", "")).is_equal("pure_pursuit")
	assert_bool(defaults.get("racing_line", true)).is_false()
	assert_str(options["scenario"]).is_equal("s_curve")
	assert_int(options["seed"]).is_equal(9901)
	assert_int(options["run"]).is_equal(3)
	assert_str(options["label"]).is_equal("alpha-1.0")
	assert_str(options.get("vehicle", "")).is_equal("arcade_v2")
	assert_str(options.get("controller", "")).is_equal("mpc")
	assert_bool(options.get("racing_line", false)).is_true()


func test_runner_options_reject_unknown_comparison_modes() -> void:
	var options: Dictionary = BenchmarkRunner.parse_options(PackedStringArray([
		"--vehicle=hovercraft",
		"--controller=random",
		"--racing-line=sometimes",
	]))

	assert_str(options.get("vehicle", "")).is_equal("basic")
	assert_str(options.get("controller", "")).is_equal("pure_pursuit")
	assert_bool(options.get("racing_line", true)).is_false()


func test_runner_applies_controller_and_racing_line_to_ai() -> void:
	var ai := auto_free(BasicAI.new()) as BasicAI

	BenchmarkRunner.configure_ai(ai, {
		"controller": "feedforward_feedback",
		"racing_line": true,
	})

	assert_int(ai.controller_mode).is_equal(
		BasicAI.CONTROLLER_FEEDFORWARD_FEEDBACK
	)
	assert_bool(ai.racing_line_enabled).is_true()
	assert_bool(ai.command_diagnostics_enabled).is_true()


func test_basic_ai_exposes_its_last_command_without_sharing_mutable_state() -> void:
	var ai := auto_free(BasicAI.new()) as BasicAI
	ai.command_diagnostics_enabled = true
	var command: Dictionary = ai.get_control(0.016)
	var recorded: Dictionary = ai.get_last_control_command()

	command["throttle"] = 1.0

	assert_float(recorded["throttle"]).is_equal(0.0)
	assert_str(recorded["controller_id"]).is_equal("pure_pursuit")


func test_basic_ai_command_diagnostics_are_opt_in() -> void:
	var ai := auto_free(BasicAI.new()) as BasicAI

	ai.get_control(0.016)

	assert_bool(ai.command_diagnostics_enabled).is_false()
	assert_bool(ai.get_last_control_command().is_empty()).is_true()


func test_result_metadata_contains_required_environment_fields() -> void:
	var scenario := Scenarios.get_scenario(&"jump_landing", 4404)
	var metadata: Dictionary = BenchmarkRunner.build_metadata(
		scenario,
		{
			"commit": "abc1234",
			"engine": "4.7.2",
			"platform": "macOS",
			"physics_ticks_per_second": 60,
			"controller": "pure_pursuit",
			"racing_line": false,
			"vehicle_implementation": "BasicVehicle",
			"profile": "legacy_inline",
			"profile_resource_path": "",
			"profile_sha256": "",
			"working_tree_state": "clean",
			"run": 2,
			"label": "alpha-1.0",
		}
	)

	assert_str(metadata["scenario"]).is_equal("jump_landing")
	assert_int(metadata["seed"]).is_equal(4404)
	assert_str(metadata["commit"]).is_equal("abc1234")
	assert_str(metadata["engine"]).is_equal("4.7.2")
	assert_str(metadata["platform"]).is_equal("macOS")
	assert_int(metadata["physics_ticks_per_second"]).is_equal(60)
	assert_str(metadata["controller"]).is_equal("pure_pursuit")
	assert_bool(metadata.get("racing_line", true)).is_false()
	assert_str(metadata["vehicle_implementation"]).is_equal("BasicVehicle")
	assert_str(metadata["profile"]).is_equal("legacy_inline")
	assert_str(metadata["profile_resource_path"]).is_empty()
	assert_str(metadata["profile_sha256"]).is_empty()
	assert_str(metadata["working_tree_state"]).is_equal("clean")
	assert_int(metadata["run"]).is_equal(2)
	assert_str(metadata["label"]).is_equal("alpha-1.0")


func test_comparison_metadata_does_not_require_a_live_vehicle() -> void:
	var metadata: Dictionary = BenchmarkRunner.comparison_metadata({
		"vehicle": "arcade_v2",
		"controller": "mpc",
		"racing_line": true,
	})

	assert_str(metadata["vehicle_implementation"]).is_equal("ArcadeVehicleV2")
	assert_str(metadata["profile"]).is_equal("trackmania_balanced")
	assert_str(metadata["controller"]).is_equal("mpc")
	assert_bool(metadata["racing_line"]).is_true()


func test_comparison_metadata_uses_actual_vehicle_ai_and_profile() -> void:
	var vehicle := auto_free(
		ArcadeVehicleV2Scene.instantiate()
	) as ArcadeVehicleV2
	var ai := vehicle.get_node("BasicAI") as BasicAI
	BenchmarkRunner.configure_ai(ai, {
		"controller": "mpc",
		"racing_line": true,
	})

	var metadata: Dictionary = BenchmarkRunner.actual_comparison_metadata(
		vehicle,
		ai
	)

	assert_str(metadata["vehicle_implementation"]).is_equal("ArcadeVehicleV2")
	assert_str(metadata["vehicle_scene_path"]).is_equal(
		"res://Scenes/Entities/ArcadeVehicleV2.tscn"
	)
	assert_str(metadata["controller"]).is_equal("mpc")
	assert_bool(metadata["racing_line"]).is_true()
	assert_str(metadata["profile"]).is_equal("trackmania_balanced")
	assert_str(metadata["profile_resource_path"]).is_equal(
		"res://Resources/Vehicles/trackmania_balanced.tres"
	)
	assert_int(metadata["profile_sha256"].length()).is_equal(64)


func test_cached_runtime_metadata_survives_vehicle_destruction() -> void:
	var runner := auto_free(
		BenchmarkScene.instantiate()
	) as VehicleBenchmarkRunner
	runner.auto_start = false
	runner._options = {
		"run": 2,
		"label": "metadata-test",
	}
	var vehicle := ArcadeVehicleV2Scene.instantiate() as ArcadeVehicleV2
	var ai := vehicle.get_node("BasicAI") as BasicAI
	BenchmarkRunner.configure_ai(ai, {
		"controller": "mpc",
		"racing_line": true,
	})
	runner._run_configuration_metadata = (
		BenchmarkRunner.actual_comparison_metadata(vehicle, ai)
	)
	vehicle.free()

	var metadata: Dictionary = runner._runtime_metadata()

	assert_str(metadata["vehicle_implementation"]).is_equal("ArcadeVehicleV2")
	assert_str(metadata["controller"]).is_equal("mpc")
	assert_bool(metadata["racing_line"]).is_true()
	assert_str(metadata["profile"]).is_equal("trackmania_balanced")


func test_worktree_state_includes_untracked_files() -> void:
	assert_str(
		BenchmarkRunner.classify_worktree_state(0, ["?? new_script.gd\n"])
	).is_equal("dirty")
	assert_str(
		BenchmarkRunner.classify_worktree_state(0, [""])
	).is_equal("clean")
	assert_str(
		BenchmarkRunner.classify_worktree_state(1, [])
	).is_equal("unknown")


func test_output_path_is_machine_readable_and_scoped_to_benchmarks() -> void:
	var scenario := Scenarios.get_scenario(&"sustained_curve", 2202)
	var path: String = BenchmarkRunner.output_path(
		scenario,
		"alpha-1.0",
		2,
		"mpc",
		"arcade_v2",
		true
	)

	assert_bool(path.begins_with("user://benchmarks/")).is_true()
	assert_bool(path.ends_with(".json")).is_true()
	assert_bool(path.contains("sustained_curve")).is_true()
	assert_bool(path.contains("arcade_v2")).is_true()
	assert_bool(path.contains("mpc")).is_true()
	assert_bool(path.contains("racing-line")).is_true()
	assert_bool(path.contains("seed-2202")).is_true()
	assert_bool(path.contains("run-02")).is_true()


func test_planning_diagnostics_only_record_actual_planning_updates() -> void:
	var planned: Dictionary = BenchmarkRunner.command_diagnostics({
		"planned": true,
		"planning_time_usec": 750,
		"candidate_count": 15,
		"prediction_steps": 6,
		"trajectory_point_count": 24,
	})
	var held: Dictionary = BenchmarkRunner.command_diagnostics({
		"planned": false,
		"planning_time_usec": 0,
		"candidate_count": 15,
	})

	assert_float(planned["planning_step_ms"]).is_equal_approx(0.75, 0.0001)
	assert_int(planned["planning_candidate_count"]).is_equal(15)
	assert_int(planned["planning_prediction_steps"]).is_equal(6)
	assert_int(planned["planning_trajectory_point_count"]).is_equal(24)
	assert_bool(held.is_empty()).is_true()


func test_measurement_sample_limit_uses_physics_tick_count() -> void:
	var straight := Scenarios.get_scenario(&"high_speed_straight")
	var curve := Scenarios.get_scenario(&"sustained_curve")

	assert_int(
		BenchmarkRunner.measurement_sample_limit(straight, 120)
	).is_equal(7200)
	assert_int(
		BenchmarkRunner.measurement_sample_limit(curve, 120)
	).is_equal(3600)


func test_long_run_retains_startup_road_before_exercising_cleanup() -> void:
	var long_run := Scenarios.get_scenario(&"dynamic_road_long_run")
	var straight := Scenarios.get_scenario(&"high_speed_straight")

	assert_int(BenchmarkRunner.road_segment_limit(long_run)).is_equal(1500)
	assert_int(BenchmarkRunner.road_segment_limit(straight)).is_equal(4000)


func test_benchmark_scene_can_be_instantiated() -> void:
	var benchmark: Node = auto_free(BenchmarkScene.instantiate())

	assert_object(benchmark.get_script()).is_same(BenchmarkRunner)
