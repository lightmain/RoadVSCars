class_name VehicleBenchmarkScenarios
extends RefCounted

const ROAD_START := Vector3(0.0, 0.0, 25.0)
const ROAD_FORWARD := Vector3(0.0, 0.0, 1.0)
const DEFAULT_SCENARIO: StringName = &"high_speed_straight"
const IDS: Array[StringName] = [
	&"high_speed_straight",
	&"sustained_curve",
	&"s_curve",
	&"jump_landing",
	&"dynamic_road_long_run",
]

const DEFINITIONS: Dictionary = {
	&"high_speed_straight": {
		"id": "high_speed_straight",
		"display_name": "高速直道",
		"seed": 1101,
		"warmup_s": 10.0,
		"measurement_s": 60.0,
		"timeout_s": 75.0,
		"route": "straight",
		"target_speed_mps": 60.0,
		"initial_road_ahead_m": 450.0,
		"road_build_speed_mps": 80.0,
	},
	&"sustained_curve": {
		"id": "sustained_curve",
		"display_name": "持续弯",
		"seed": 2202,
		"warmup_s": 8.0,
		"measurement_s": 30.0,
		"timeout_s": 43.0,
		"route": "sustained_curve",
		"target_speed_mps": 45.0,
		"initial_road_ahead_m": 450.0,
		"road_build_speed_mps": 60.0,
	},
	&"s_curve": {
		"id": "s_curve",
		"display_name": "S 弯",
		"seed": 3303,
		"warmup_s": 8.0,
		"measurement_s": 35.0,
		"timeout_s": 48.0,
		"route": "s_curve",
		"target_speed_mps": 45.0,
		"initial_road_ahead_m": 450.0,
		"road_build_speed_mps": 60.0,
	},
	&"jump_landing": {
		"id": "jump_landing",
		"display_name": "飞坡落地",
		"seed": 4404,
		"warmup_s": 5.0,
		"measurement_s": 25.0,
		"timeout_s": 35.0,
		"route": "jump_landing",
		"target_speed_mps": 50.0,
		"initial_road_ahead_m": 650.0,
		"road_build_speed_mps": 65.0,
	},
	&"dynamic_road_long_run": {
		"id": "dynamic_road_long_run",
		"display_name": "动态道路长跑",
		"seed": 5505,
		"warmup_s": 10.0,
		"measurement_s": 120.0,
		"timeout_s": 135.0,
		"route": "seeded_dynamic",
		"target_speed_mps": 55.0,
		"initial_road_ahead_m": 450.0,
		"road_build_speed_mps": 70.0,
	},
}


static func scenario_ids() -> Array[StringName]:
	return IDS.duplicate()


static func get_scenario(
	scenario_id: StringName,
	seed_override: int = 0
) -> Dictionary:
	var resolved_id := scenario_id if DEFINITIONS.has(
		scenario_id
	) else DEFAULT_SCENARIO
	var scenario: Dictionary = DEFINITIONS[resolved_id].duplicate(true)
	if seed_override > 0:
		scenario["seed"] = seed_override
	return scenario


static func road_pose(scenario: Dictionary, distance_m: float) -> Dictionary:
	var distance := maxf(distance_m, 0.0)
	var route: StringName = StringName(scenario.get("route", "straight"))
	var position := ROAD_START + ROAD_FORWARD * distance
	var tangent := ROAD_FORWARD

	match route:
		&"sustained_curve":
			var radius: float = 500.0
			var angle := distance / radius
			position = ROAD_START + Vector3(
				radius * (1.0 - cos(angle)),
				0.0,
				radius * sin(angle)
			)
			tangent = Vector3(sin(angle), 0.0, cos(angle))
		&"s_curve":
			var amplitude: float = 45.0
			var wave_number: float = TAU / 700.0
			position = ROAD_START + Vector3(
				amplitude * sin(wave_number * distance),
				0.0,
				distance
			)
			tangent = Vector3(
				amplitude * wave_number * cos(wave_number * distance),
				0.0,
				1.0
			)
		&"jump_landing":
			var height_and_slope := _jump_height_and_slope(distance)
			position = ROAD_START + Vector3(
				0.0,
				height_and_slope.x,
				distance
			)
			tangent = Vector3(0.0, height_and_slope.y, 1.0)
		&"seeded_dynamic":
			var phase := _seed_phase(int(scenario.get("seed", 1)))
			var secondary_phase := _seed_phase(
				int(scenario.get("seed", 1)) * 37 + 17
			)
			var first_wave := distance / 210.0 + phase
			var second_wave := distance / 73.0 + secondary_phase
			var height_wave := distance / 160.0 + secondary_phase
			position = ROAD_START + Vector3(
				18.0 * (sin(first_wave) - sin(phase))
					+ 7.0 * (sin(second_wave) - sin(secondary_phase)),
				1.5 * (sin(height_wave) - sin(secondary_phase)),
				distance
			)
			tangent = Vector3(
				18.0 / 210.0 * cos(first_wave)
					+ 7.0 / 73.0 * cos(second_wave),
				1.5 / 160.0 * cos(height_wave),
				1.0
			)

	return {
		"position": position,
		"tangent": tangent.normalized(),
	}


static func end_reason(
	scenario: Dictionary,
	elapsed_s: float,
	vehicle_alive: bool
) -> StringName:
	if not vehicle_alive:
		return &"vehicle_lost"
	if elapsed_s >= float(scenario["timeout_s"]):
		return &"scenario_timeout"
	if elapsed_s >= (
		float(scenario["warmup_s"])
		+ float(scenario["measurement_s"])
	):
		return &"completed"
	return &""


static func _jump_height_and_slope(distance: float) -> Vector2:
	if distance < 300.0 or distance >= 400.0:
		return Vector2.ZERO
	if distance < 360.0:
		return Vector2((distance - 300.0) * 0.12, 0.12)
	return Vector2(7.2 - (distance - 360.0) * 0.18, -0.18)


static func _seed_phase(seed: int) -> float:
	return float(posmod(seed, 997)) / 997.0 * TAU
