class_name VehicleBenchmarkRunner
extends Node3D

const LevelScene = preload("res://Scenes/Levels/level.tscn")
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
]

@export var auto_start: bool = true

var _options: Dictionary
var _scenario: Dictionary
var _level: Node3D
var _dynamic_road: DynamicRoad
var _road_camera: RoadBuilderCamera
var _vehicle: BasicVehicle
var _samples: Array[Dictionary] = []
var _failures: Array[Dictionary] = []
var _elapsed_s: float = 0.0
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
		_samples.append(sample)

	var reason := Scenarios.end_reason(
		_scenario,
		_elapsed_s,
		_vehicle_alive
	)
	if not reason.is_empty():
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
	_vehicle = fleet.primary_vehicle as BasicVehicle
	if not is_instance_valid(_vehicle):
		push_error("VehicleBenchmarkRunner: benchmark vehicle was not created.")
		_vehicle_alive = false
		return
	_vehicle_alive = true
	_vehicle.tree_exiting.connect(_on_vehicle_tree_exiting)
	_vehicle.position = Vector3(0.0, 0.7, 15.0)
	_vehicle.rotation = Vector3.ZERO
	_vehicle.linear_velocity = Vector3.ZERO
	_vehicle.angular_velocity = Vector3.ZERO
	_vehicle.interface_enabled = false
	_vehicle.log_maximum_deceleration = false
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
	var road_position: Vector3 = pose["position"]
	var tangent: Vector3 = pose["tangent"]
	var horizontal := Vector3(tangent.x, 0.0, tangent.z).normalized()
	var right := Vector3(-horizontal.z, 0.0, horizontal.x)
	var camera_forward := -tangent.normalized()
	var camera_up := camera_forward.cross(right).normalized()
	_road_camera.global_transform = Transform3D(
		Basis(right, camera_up, camera_forward).orthonormalized(),
		road_position + Vector3.UP * 5.0
	)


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
	var lateral_axis := road_tangent.cross(Vector3.UP).normalized()
	var lateral_error: float = (
		_vehicle.global_position - projection["position"]
	).dot(lateral_axis)
	var vehicle_forward := _vehicle.global_basis.z.normalized()
	var heading_error := road_tangent.signed_angle_to(
		vehicle_forward,
		Vector3.UP
	)
	var euler := _vehicle.global_basis.get_euler()
	var grounded_wheels := 0
	var suspension_compression: Array[float] = []
	for wheel_path in WHEEL_PATHS:
		var wheel := _vehicle.get_node(wheel_path) as VehicleWheel3D
		if wheel.is_in_contact():
			grounded_wheels += 1
			var distance_to_contact := absf(
				(wheel.get_contact_point() - wheel.global_position).dot(
					-_vehicle.global_basis.y.normalized()
				)
			)
			suspension_compression.append(clampf(
				wheel.wheel_rest_length + wheel.wheel_radius
					- distance_to_contact,
				0.0,
				wheel.suspension_travel
			))
		else:
			suspension_compression.append(0.0)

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

	return {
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
		"steering": clampf(
			-_vehicle.steering / maxf(_vehicle.MAX_STEER, 0.0001),
			-1.0,
			1.0
		),
		"throttle": clampf(
			_vehicle.engine_force / maxf(_vehicle.ENGINE_POWER, 0.0001),
			0.0,
			1.0
		),
		"brake": clampf(
			_vehicle.brake / maxf(_vehicle.BRAKE_POWER, 0.0001),
			0.0,
			1.0
		),
		"path_distance_m": float(projection["distance"]),
		"lateral_error_m": lateral_error,
		"physics_step_ms": maxf(physics_step_ms, 0.0),
		"airborne": is_airborne,
		"stable": is_stable,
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
		int(_options["run"])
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
	return {
		"commit": _git_commit(),
		"engine": Engine.get_version_info()["string"],
		"platform": OS.get_name(),
		"physics_ticks_per_second": Engine.physics_ticks_per_second,
		"controller": "pure_pursuit",
		"vehicle_implementation": "BasicVehicle",
		"profile": "legacy_inline",
		"run": int(_options["run"]),
		"label": String(_options["label"]),
	}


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


func _on_vehicle_tree_exiting() -> void:
	_vehicle_alive = false


static func parse_options(arguments: PackedStringArray) -> Dictionary:
	var options := {
		"scenario": String(Scenarios.DEFAULT_SCENARIO),
		"seed": 0,
		"run": 1,
		"label": "working-tree",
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
	return options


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
		"vehicle_implementation": String(runtime["vehicle_implementation"]),
		"profile": String(runtime["profile"]),
		"run": int(runtime["run"]),
		"label": String(runtime["label"]),
	}


static func output_path(
	scenario: Dictionary,
	label: String,
	run_number: int
) -> String:
	return (
		"%s/%s__%s__seed-%d__run-%02d.json"
		% [
			BENCHMARK_DIRECTORY,
			label.validate_filename(),
			String(scenario["id"]),
			int(scenario["seed"]),
			maxi(run_number, 1),
		]
	)


static func road_segment_limit(scenario: Dictionary) -> int:
	if StringName(scenario.get("id", "")) == &"dynamic_road_long_run":
		return LONG_RUN_ROAD_SEGMENT_LIMIT
	return DEFAULT_ROAD_SEGMENT_LIMIT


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
