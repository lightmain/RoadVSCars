class_name VehicleBenchmarkRunner
extends Node3D

const LevelScene = preload("res://Scenes/Levels/level.tscn")
const BasicVehicleScene = preload(
	"res://Scenes/Entities/BasicVehicle.tscn"
)
const ArcadeVehicleV2Scene = preload(
	"res://Scenes/Entities/ArcadeVehicleV2.tscn"
)
const Metrics = preload(
	"res://Scripts/Driving/vehicle_benchmark_metrics.gd"
)
const Scenarios = preload(
	"res://Scripts/Driving/vehicle_benchmark_scenarios.gd"
)

const BENCHMARK_DIRECTORY: String = "user://benchmarks"
const ROAD_BUILD_STEP_M: float = 3.0
const DEFAULT_ROAD_SEGMENT_LIMIT: int = 4000
const LONG_RUN_ROAD_SEGMENT_LIMIT: int = 1500
const LANDING_RECOVERY_LIMIT_S: float = 2.0
const STABLE_BODY_ANGLE_RAD: float = 0.174533
const STABLE_HEADING_ERROR_RAD: float = 0.174533
const WHEEL_PATHS: Array[NodePath] = [
	^"FrontLeft",
	^"FrontRight",
	^"BackLeft",
	^"BackRight",
	^"RearLeft",
	^"RearRight",
]
const VEHICLE_IDS: Array[String] = [
	"basic",
	"arcade_v2",
]
const CONTROLLER_IDS: Array[String] = [
	"pure_pursuit",
	"feedforward_feedback",
	"mpc",
]

@export var auto_start: bool = true

var _options: Dictionary
var _scenario: Dictionary
var _level: Node3D
var _dynamic_road: DynamicRoad
var _road_camera: RoadBuilderCamera
var _vehicle: RigidBody3D
var _vehicle_ai: BasicAI
var _run_configuration_metadata: Dictionary = {}
var _samples: Array[Dictionary] = []
var _failures: Array[Dictionary] = []
var _elapsed_s: float = 0.0
var _measurement_sample_limit: int = 0
var _road_distance_m: float = 0.0
var _projection_hint: int = 0
var _vehicle_alive: bool = false
var _previous_airborne: bool = false
var _landing_elapsed_s: float = -1.0
var _rollover_elapsed_s: float = 0.0
var _finalized: bool = false


func _ready() -> void:
	if not auto_start:
		return
	_options = parse_options(OS.get_cmdline_user_args())
	_scenario = Scenarios.get_scenario(
		StringName(_options["scenario"]),
		int(_options["seed"])
	)
	_options["seed"] = _scenario["seed"]
	_measurement_sample_limit = measurement_sample_limit(
		_scenario,
		Engine.physics_ticks_per_second
	)
	_initialize_level()


func _physics_process(delta: float) -> void:
	if not auto_start or _finalized or not _vehicle_alive:
		if auto_start and not _finalized and not _vehicle_alive:
			_failures.append({"reason": "off_road", "time_s": _elapsed_s})
			_finalize(&"vehicle_lost")
		return

	_elapsed_s += maxf(delta, 0.0)
	_advance_road(float(_scenario["road_build_speed_mps"]) * delta)

	var sample := _capture_sample()
	if sample.is_empty():
		_failures.append({
			"reason": "non_finite_state",
			"time_s": _elapsed_s,
		})
		_finalize(&"non_finite_state")
		return

	var is_airborne: bool = sample["airborne"]
	var is_stable: bool = sample["stable"]
	var monitors_landing := (
		StringName(_scenario["id"]) == &"jump_landing"
		and _elapsed_s >= float(_scenario["warmup_s"])
	)
	if monitors_landing:
		if _previous_airborne and not is_airborne:
			_landing_elapsed_s = 0.0
		elif _landing_elapsed_s >= 0.0 and not is_stable:
			_landing_elapsed_s += delta
			if _landing_elapsed_s > LANDING_RECOVERY_LIMIT_S:
				_failures.append({
					"reason": "landing_timeout",
					"time_s": _elapsed_s,
				})
				_finalize(&"landing_timeout")
				return
		elif _landing_elapsed_s >= 0.0 and is_stable:
			_landing_elapsed_s = -1.0
	else:
		_landing_elapsed_s = -1.0
	_previous_airborne = is_airborne

	var up_alignment := _vehicle.global_basis.y.normalized().dot(Vector3.UP)
	_rollover_elapsed_s = (
		_rollover_elapsed_s + delta if up_alignment < 0.0 else 0.0
	)
	if _rollover_elapsed_s >= 0.5:
		_failures.append({"reason": "rollover", "time_s": _elapsed_s})
		_finalize(&"rollover")
		return

	if _elapsed_s >= float(_scenario["warmup_s"]):
		if _samples.size() < _measurement_sample_limit:
			_samples.append(sample)
		if _samples.size() >= _measurement_sample_limit:
			_finalize(&"completed")
			return

	var reason := Scenarios.end_reason(
		_scenario,
		_elapsed_s,
		_vehicle_alive
	)
	if not reason.is_empty():
		if reason == &"completed":
			return
		if reason == &"scenario_timeout":
			_failures.append({
				"reason": "scenario_timeout",
				"time_s": _elapsed_s,
			})
		_finalize(reason)


func _initialize_level() -> void:
	_level = LevelScene.instantiate() as Node3D
	var fleet := _level.get_node("Entities") as VehicleFleet
	_dynamic_road = _level.get_node(
		"Environment/DynamicRoad"
	) as DynamicRoad
	_road_camera = _level.get_node("Camera3D") as RoadBuilderCamera

	fleet.vehicle_count = 1
	fleet.observation_random_seed = int(_scenario["seed"])
	fleet.target_random_seed = int(_scenario["seed"])
	fleet.target_lateral_radius = 0.0
	fleet.target_longitudinal_radius = 0.0
	fleet.vehicle_scene = vehicle_scene_for_id(
		String(_options["vehicle"])
	)
	_road_camera.mouse_input_enabled = false
	_road_camera.backward_speed_start = float(_scenario["target_speed_mps"])
	_road_camera.backward_speed_max = float(_scenario["target_speed_mps"])
	_road_camera.backward_acceleration = 0.0
	_set_road_camera_pose(Scenarios.road_pose(_scenario, 0.0))
	_dynamic_road.max_segments = road_segment_limit(_scenario)

	add_child(_level)
	_road_camera.set_process(false)
	_dynamic_road.set_process(false)
	_road_camera.backward_speed = float(_scenario["target_speed_mps"])
	_vehicle = fleet.primary_vehicle as RigidBody3D
	if not is_instance_valid(_vehicle):
		push_error("VehicleBenchmarkRunner: benchmark vehicle was not created.")
		_vehicle_alive = false
		return
	_vehicle_ai = _vehicle.get_node_or_null("BasicAI") as BasicAI
	if not is_instance_valid(_vehicle_ai):
		push_error("VehicleBenchmarkRunner: benchmark vehicle has no BasicAI.")
		_vehicle_alive = false
		return
	configure_ai(_vehicle_ai, _options)
	_run_configuration_metadata = actual_comparison_metadata(
		_vehicle,
		_vehicle_ai
	)
	_vehicle_alive = true
	_vehicle.tree_exiting.connect(_on_vehicle_tree_exiting)
	_vehicle.position = Vector3(0.0, 0.7, 15.0)
	_vehicle.rotation = Vector3.ZERO
	_vehicle.linear_velocity = Vector3.ZERO
	_vehicle.angular_velocity = Vector3.ZERO
	_vehicle.set(&"interface_enabled", false)
	if _vehicle is BasicVehicle:
		(_vehicle as BasicVehicle).log_maximum_deceleration = false
	_build_initial_road(float(_scenario["initial_road_ahead_m"]))


func _build_initial_road(distance_m: float) -> void:
	while _road_distance_m + 0.0001 < distance_m:
		_advance_road(minf(
			ROAD_BUILD_STEP_M,
			distance_m - _road_distance_m
		))


func _advance_road(distance_m: float) -> void:
	var remaining := maxf(distance_m, 0.0)
	while remaining > 0.0001:
		var step := minf(ROAD_BUILD_STEP_M, remaining)
		_road_distance_m += step
		_set_road_camera_pose(
			Scenarios.road_pose(_scenario, _road_distance_m)
		)
		_dynamic_road._process(0.0)
		remaining -= step


func _set_road_camera_pose(pose: Dictionary) -> void:
	_road_camera.global_transform = camera_transform_for_road_pose(pose)


func _capture_sample() -> Dictionary:
	if not is_instance_valid(_vehicle) or not is_instance_valid(_dynamic_road):
		return {}
	if not _vector_is_finite(_vehicle.global_position):
		return {}
	if not _vector_is_finite(_vehicle.linear_velocity):
		return {}
	if not _vector_is_finite(_vehicle.angular_velocity):
		return {}

	var path: RefCounted = _dynamic_road.get_road_path()
	if not path:
		return {}
	var projection: Dictionary = path.project(
		_vehicle.global_position,
		_projection_hint
	)
	if not projection["valid"]:
		return {}
	_projection_hint = projection.get(
		"segment_index",
		projection.get("index", _projection_hint)
	)

	var road_tangent: Vector3 = projection["tangent"]
	var lateral_error: float = projection["d"]
	var vehicle_forward := _vehicle.global_basis.z.normalized()
	var heading_error := road_tangent.signed_angle_to(
		vehicle_forward,
		Vector3.UP
	)
	var euler := _vehicle.global_basis.get_euler()
	var wheel_state := _capture_wheel_state()
	var grounded_wheels: int = wheel_state["grounded_wheels"]
	var suspension_compression: Array = wheel_state[
		"suspension_compression_m"
	]

	var is_airborne := grounded_wheels == 0
	var is_stable := (
		not is_airborne
		and absf(euler.x) <= STABLE_BODY_ANGLE_RAD
		and absf(euler.z) <= STABLE_BODY_ANGLE_RAD
		and absf(heading_error) <= STABLE_HEADING_ERROR_RAD
	)
	var local_velocity := _vehicle.global_basis.inverse() * (
		_vehicle.linear_velocity
	)
	var physics_step_ms := float(Performance.get_monitor(
		Performance.TIME_PHYSICS_PROCESS
	)) * 1000.0
	var command := _vehicle_ai.get_last_control_command()
	var sample := {
		"time_s": _elapsed_s,
		"position_m": _vector_to_array(_vehicle.global_position),
		"speed_mps": _vehicle.linear_velocity.length(),
		"local_velocity_mps": _vector_to_array(local_velocity),
		"heading_error_rad": heading_error,
		"angular_velocity_rad_s": _vector_to_array(
			_vehicle.angular_velocity
		),
		"angular_speed_rad_s": _vehicle.angular_velocity.length(),
		"roll_rad": euler.z,
		"pitch_rad": euler.x,
		"grounded_wheels": grounded_wheels,
		"suspension_compression_m": suspension_compression,
		"steering": clampf(float(command.get("steering", 0.0)), -1.0, 1.0),
		"throttle": clampf(float(command.get("throttle", 0.0)), 0.0, 1.0),
		"brake": clampf(float(command.get("brake", 0.0)), 0.0, 1.0),
		"path_distance_m": float(projection["distance"]),
		"lateral_error_m": lateral_error,
		"physics_step_ms": maxf(physics_step_ms, 0.0),
		"airborne": is_airborne,
		"stable": is_stable,
	}
	sample.merge(command_diagnostics(command))
	return sample


func _capture_wheel_state() -> Dictionary:
	var grounded_wheels := 0
	var suspension_compression: Array[float] = []
	for wheel_path in WHEEL_PATHS:
		var wheel := _vehicle.get_node_or_null(wheel_path)
		if wheel is VehicleWheel3D:
			var native_wheel := wheel as VehicleWheel3D
			if native_wheel.is_in_contact():
				grounded_wheels += 1
				var distance_to_contact := absf(
					(
						native_wheel.get_contact_point()
						- native_wheel.global_position
					).dot(-_vehicle.global_basis.y.normalized())
				)
				suspension_compression.append(clampf(
					native_wheel.wheel_rest_length
						+ native_wheel.wheel_radius
						- distance_to_contact,
					0.0,
					native_wheel.suspension_travel
				))
			else:
				suspension_compression.append(0.0)
		elif wheel is ArcadeWheelProbe:
			var probe := wheel as ArcadeWheelProbe
			if probe.grounded:
				grounded_wheels += 1
			suspension_compression.append(probe.suspension_compression_m)
	return {
		"grounded_wheels": grounded_wheels,
		"suspension_compression_m": suspension_compression,
	}


func _finalize(reason: StringName) -> void:
	if _finalized:
		return
	_finalized = true
	var summary: Dictionary = Metrics.summarize(_samples, _failures)
	var runtime := _runtime_metadata()
	var metadata := build_metadata(_scenario, runtime)
	var result := {
		"schema_version": 1,
		"metadata": metadata,
		"scenario": _scenario,
		"termination_reason": String(reason),
		"summary": summary,
		"road": {
			"generated_distance_m": _road_distance_m,
			"retained_segment_count": _dynamic_road.segments.size(),
			"max_segments": _dynamic_road.max_segments,
		},
		"samples": _samples,
		"failure_events": _failures,
	}
	var path := output_path(
		_scenario,
		String(_options["label"]),
		int(_options["run"]),
		String(_options["controller"]),
		String(_options["vehicle"]),
		bool(_options["racing_line"])
	)
	var write_error := write_result(path, result)
	if write_error == OK:
		print("BENCHMARK_RESULT=%s" % ProjectSettings.globalize_path(path))
	else:
		push_error(
			"VehicleBenchmarkRunner: failed to write '%s' (%d)."
			% [path, write_error]
		)
	get_tree().quit(0 if write_error == OK and summary["valid"] else 2)


func _runtime_metadata() -> Dictionary:
	var runtime := {
		"commit": _git_commit(),
		"engine": Engine.get_version_info()["string"],
		"platform": OS.get_name(),
		"physics_ticks_per_second": Engine.physics_ticks_per_second,
		"working_tree_state": _git_worktree_state(),
		"run": int(_options["run"]),
		"label": String(_options["label"]),
	}
	if _run_configuration_metadata.is_empty():
		runtime.merge(comparison_metadata(_options))
	else:
		runtime.merge(_run_configuration_metadata)
	return runtime


func _git_commit() -> String:
	var output: Array = []
	var exit_code := OS.execute(
		"git",
		PackedStringArray(["rev-parse", "--short", "HEAD"]),
		output,
		true
	)
	if exit_code != 0 or output.is_empty():
		return "unknown"
	return String(output.front()).strip_edges()


func _git_worktree_state() -> String:
	var output: Array = []
	var exit_code := OS.execute(
		"git",
		PackedStringArray(["status", "--porcelain"]),
		output,
		true
	)
	return classify_worktree_state(exit_code, output)


static func classify_worktree_state(
	exit_code: int,
	output: Array
) -> String:
	if exit_code != 0:
		return "unknown"
	for chunk in output:
		if not String(chunk).strip_edges().is_empty():
			return "dirty"
	return "clean"


func _on_vehicle_tree_exiting() -> void:
	_vehicle_alive = false


static func parse_options(arguments: PackedStringArray) -> Dictionary:
	var options := {
		"scenario": String(Scenarios.DEFAULT_SCENARIO),
		"seed": 0,
		"run": 1,
		"label": "working-tree",
		"vehicle": "basic",
		"controller": "pure_pursuit",
		"racing_line": false,
	}
	for argument in arguments:
		if not argument.begins_with("--") or not argument.contains("="):
			continue
		var separator := argument.find("=")
		var key := argument.substr(2, separator - 2)
		var value := argument.substr(separator + 1)
		match key:
			"scenario":
				options["scenario"] = value
			"seed":
				options["seed"] = maxi(value.to_int(), 0)
			"run":
				options["run"] = maxi(value.to_int(), 1)
			"label":
				options["label"] = value.validate_filename()
			"vehicle":
				options["vehicle"] = value
			"controller":
				options["controller"] = value
			"racing-line":
				options["racing_line"] = value.to_lower() in [
					"1",
					"true",
				]
	if String(options["vehicle"]) not in VEHICLE_IDS:
		options["vehicle"] = "basic"
	if String(options["controller"]) not in CONTROLLER_IDS:
		options["controller"] = "pure_pursuit"
	return options


static func configure_ai(ai: BasicAI, options: Dictionary) -> void:
	if not ai:
		return
	match String(options.get("controller", "pure_pursuit")):
		"feedforward_feedback":
			ai.controller_mode = BasicAI.CONTROLLER_FEEDFORWARD_FEEDBACK
		"mpc":
			ai.controller_mode = BasicAI.CONTROLLER_MPC
		_:
			ai.controller_mode = BasicAI.CONTROLLER_PURE_PURSUIT
	ai.racing_line_enabled = bool(options.get("racing_line", false))
	ai.command_diagnostics_enabled = true


static func vehicle_scene_for_id(vehicle_id: String) -> PackedScene:
	if vehicle_id == "arcade_v2":
		return ArcadeVehicleV2Scene
	return BasicVehicleScene


static func camera_transform_for_road_pose(pose: Dictionary) -> Transform3D:
	var road_position: Vector3 = pose.get("position", Vector3.ZERO)
	var camera_forward: Vector3 = pose.get("tangent", Vector3.BACK)
	if camera_forward.length_squared() <= 0.0001:
		camera_forward = Vector3.BACK
	camera_forward = camera_forward.normalized()
	var horizontal := Vector3(
		camera_forward.x,
		0.0,
		camera_forward.z
	).normalized()
	var right := Vector3(horizontal.z, 0.0, -horizontal.x)
	if right.length_squared() <= 0.0001:
		right = Vector3.RIGHT
	var camera_up := camera_forward.cross(right).normalized()
	return Transform3D(
		Basis(right, camera_up, camera_forward).orthonormalized(),
		road_position + Vector3.UP * 5.0
	)


static func comparison_metadata(options: Dictionary) -> Dictionary:
	var vehicle_id := String(options.get("vehicle", "basic"))
	var profile_path := (
		"res://Resources/Vehicles/trackmania_balanced.tres"
		if vehicle_id == "arcade_v2"
		else ""
	)
	return {
		"controller": String(
			options.get("controller", "pure_pursuit")
		),
		"racing_line": bool(options.get("racing_line", false)),
		"vehicle_implementation": (
			"ArcadeVehicleV2" if vehicle_id == "arcade_v2"
			else "BasicVehicle"
		),
		"profile": (
			"trackmania_balanced" if vehicle_id == "arcade_v2"
			else "legacy_inline"
		),
		"profile_resource_path": profile_path,
		"profile_sha256": _file_sha256(profile_path),
	}


static func actual_comparison_metadata(
	vehicle: RigidBody3D,
	ai: BasicAI
) -> Dictionary:
	if not is_instance_valid(vehicle) or not is_instance_valid(ai):
		return {}

	var vehicle_implementation := vehicle.get_class()
	var profile_name := "legacy_inline"
	var profile_path := ""
	if vehicle is ArcadeVehicleV2:
		vehicle_implementation = "ArcadeVehicleV2"
		var profile := (vehicle as ArcadeVehicleV2).profile
		if profile:
			profile_path = profile.resource_path
			profile_name = (
				profile_path.get_file().get_basename()
				if not profile_path.is_empty()
				else profile.resource_name
			)
	elif vehicle is BasicVehicle:
		vehicle_implementation = "BasicVehicle"

	return {
		"controller": String(ai.get_controller_id()),
		"racing_line": ai.racing_line_enabled,
		"vehicle_implementation": vehicle_implementation,
		"vehicle_scene_path": vehicle.scene_file_path,
		"profile": profile_name,
		"profile_resource_path": profile_path,
		"profile_sha256": _file_sha256(profile_path),
	}


static func _file_sha256(path: String) -> String:
	if path.is_empty() or not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_sha256(path)


static func command_diagnostics(command: Dictionary) -> Dictionary:
	if not bool(command.get("planned", false)):
		return {}
	return {
		"planning_step_ms": (
			maxf(float(command.get("planning_time_usec", 0)), 0.0)
			/ 1000.0
		),
		"planning_candidate_count": maxi(
			int(command.get("candidate_count", 0)),
			0
		),
		"planning_prediction_steps": maxi(
			int(command.get("prediction_steps", 0)),
			0
		),
		"planning_trajectory_point_count": maxi(
			int(command.get("trajectory_point_count", 0)),
			0
		),
	}


static func build_metadata(
	scenario: Dictionary,
	runtime: Dictionary
) -> Dictionary:
	return {
		"scenario": String(scenario["id"]),
		"seed": int(scenario["seed"]),
		"commit": String(runtime["commit"]),
		"engine": String(runtime["engine"]),
		"platform": String(runtime["platform"]),
		"physics_ticks_per_second": int(
			runtime["physics_ticks_per_second"]
		),
		"controller": String(runtime["controller"]),
		"racing_line": bool(runtime.get("racing_line", false)),
		"vehicle_implementation": String(runtime["vehicle_implementation"]),
		"vehicle_scene_path": String(runtime.get("vehicle_scene_path", "")),
		"profile": String(runtime["profile"]),
		"profile_resource_path": String(
			runtime.get("profile_resource_path", "")
		),
		"profile_sha256": String(runtime.get("profile_sha256", "")),
		"working_tree_state": String(
			runtime.get("working_tree_state", "unknown")
		),
		"run": int(runtime["run"]),
		"label": String(runtime["label"]),
	}


static func output_path(
	scenario: Dictionary,
	label: String,
	run_number: int,
	controller_id: String = "",
	vehicle_id: String = "",
	racing_line: bool = false
) -> String:
	var configuration := ""
	if not controller_id.is_empty() and not vehicle_id.is_empty():
		configuration = "__%s__%s__%s" % [
			vehicle_id.validate_filename(),
			controller_id.validate_filename(),
			"racing-line" if racing_line else "center-line",
		]
	return (
		"%s/%s__%s%s__seed-%d__run-%02d.json"
		% [
			BENCHMARK_DIRECTORY,
			label.validate_filename(),
			String(scenario["id"]),
			configuration,
			int(scenario["seed"]),
			maxi(run_number, 1),
		]
	)


static func road_segment_limit(scenario: Dictionary) -> int:
	if StringName(scenario.get("id", "")) == &"dynamic_road_long_run":
		return LONG_RUN_ROAD_SEGMENT_LIMIT
	return DEFAULT_ROAD_SEGMENT_LIMIT


static func measurement_sample_limit(
	scenario: Dictionary,
	physics_ticks_per_second: int
) -> int:
	return maxi(
		int(round(
			maxf(float(scenario.get("measurement_s", 0.0)), 0.0)
			* float(maxi(physics_ticks_per_second, 1))
		)),
		0
	)


static func write_result(path: String, result: Dictionary) -> Error:
	var absolute_directory := ProjectSettings.globalize_path(
		path.get_base_dir()
	)
	var directory_error := DirAccess.make_dir_recursive_absolute(
		absolute_directory
	)
	if directory_error != OK:
		return directory_error
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(result, "\t", false))
	return OK


static func _vector_to_array(vector: Vector3) -> Array[float]:
	return [vector.x, vector.y, vector.z]


static func _vector_is_finite(vector: Vector3) -> bool:
	return (
		is_finite(vector.x)
		and is_finite(vector.y)
		and is_finite(vector.z)
	)
