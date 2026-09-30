extends RefCounted

class_name DriveVehicle3D

const REQUIRED_PROPERTIES: Array[StringName] = [
	&"dynamic_road",
	&"interface_enabled",
	&"manual_control",
	&"third_camera_available",
	&"observer_camera_enabled",
]
const REQUIRED_METHODS: Array[StringName] = [
	&"select_camera",
	&"release_camera",
	&"configure_variant",
	&"get_maximum_steer_angle",
]
const REQUIRED_SIGNALS: Array[StringName] = [
	&"telemetry_updated",
]


static func validate(vehicle: Node) -> PackedStringArray:
	var errors := PackedStringArray()
	if not vehicle is RigidBody3D:
		errors.append("root must inherit RigidBody3D")
		return errors

	var properties: Dictionary = {}
	for property in vehicle.get_property_list():
		properties[StringName(property["name"])] = true
	for property_name in REQUIRED_PROPERTIES:
		if not properties.has(property_name):
			errors.append("missing property: %s" % property_name)

	for method_name in REQUIRED_METHODS:
		if not vehicle.has_method(method_name):
			errors.append("missing method: %s" % method_name)

	for signal_name in REQUIRED_SIGNALS:
		if not vehicle.has_signal(signal_name):
			errors.append("missing signal: %s" % signal_name)

	return errors


static func is_compatible(vehicle: Node) -> bool:
	return validate(vehicle).is_empty()
