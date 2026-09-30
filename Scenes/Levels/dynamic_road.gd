extends Node3D

class_name DynamicRoad

const RoadPathScript = preload("res://Scripts/Driving/road_path.gd")
const RoadCollisionChunkScript = preload(
	"res://Scripts/Driving/road_collision_chunk.gd"
)
const ROAD_COLOR := Color.WHITE
const MARKER_COLOR := Color.BLACK
const MARKER_INTERVAL: float = 10.0
const CENTER_DASH_LENGTH: float = 9.0
const CENTER_DASH_GAP: float = 6.0

@export var camera: RoadBuilderCamera
@export var road_material: Material           # 道路材质
# 配置参数
@export_group("Road Properties")
@export var road_width: float = 40.0          # 道路宽度
@export var road_thickness: float = 1         # 道路厚度
@export var min_segment_length: float = 0.15
@export var max_segment_length: float = 3.0
@export var curvature_threshold: float = 0.02  # 曲率阈值，大于此值则缩短分段
@export var max_segments: int = 4000           # 最大路段数
@export var path_sample_spacing: float = 2.0
@export_range(1, 256, 1) var collision_segments_per_chunk: int = 32

# 内部变量
var segments: Array = []                      # 存储路段实例
var collision_chunks: Array[Dictionary] = []
var last_position: Vector3 = Vector3.ZERO     # 上一帧位置
var last_basis: Basis = Basis.IDENTITY        # 上一帧方向
var last_pitch: float = 0                     # 上一帧俯仰角
var segment_counter: int = 0                  # 路段计数器
var collision_chunk_counter: int = 0
var is_first_segment: bool = true             # 是否是第一段

var road_path: RefCounted
signal path_extended(end_distance: float)

func _ready() -> void:
	# 确保摄像机已设置
	if not camera:
		push_error("DynamicRoad: Camera not assigned!")
		set_process(false)
		return
	# 初始化位置
	_update_target_position()
	last_position = _get_camera_road_position()
	last_basis = _get_camera_road_basis()
	last_pitch = _get_camera_pitch()
	segment_counter = 0
	road_path = RoadPathScript.new(path_sample_spacing)
	road_path.reset(last_position, -last_basis.z)
	segments.append({
		"instance": null,
		"position": last_position,
		"basis": last_basis,
		"pitch": last_pitch,
		"index": segment_counter,
		"path_distance": road_path.get_end_distance(),
		"road_distance": 0.0,
	})
	_start_collision_chunk(
		_build_road_boundary(last_position, last_basis, 0.0)
	)

func _process(_delta: float) -> void:
	# 获取当前目标位置和方向
	var current_position = _get_camera_road_position()
	var current_basis = _get_camera_road_basis()
	var current_pitch = _get_camera_pitch()
	var previous_sample_count: int = road_path.get_sample_count()
	road_path.append_control_point(current_position, -current_basis.z)
	if road_path.get_sample_count() != previous_sample_count:
		path_extended.emit(road_path.get_end_distance())

	# 计算移动距离
	var distance_moved = last_position.distance_to(current_position)
	if distance_moved <= 0.0001:
		return
	var curvature = _calculate_curvature(current_basis, distance_moved, current_pitch)
	var adaptive_length = lerp(max_segment_length, min_segment_length, 
							  min(curvature / maxf(curvature_threshold, 0.0001), 1.0))
	if (distance_moved < adaptive_length):
		return
	
	# 根据移动距离生成多个段
	var segments_to_create := ceili(distance_moved / adaptive_length)
	
	for i in range(segments_to_create):
		# 计算插值位置
		var t = float(i + 1) / segments_to_create
		var segment_end = last_position.lerp(current_position, t)
		var segment_basis = last_basis.slerp(current_basis, t)
		var segment_pitch = lerp(last_pitch, current_pitch, t)
		
		# 生成路段
		_create_road_segment(segment_end, segment_basis, segment_pitch)
	
	# 更新位置
	last_position = current_position
	last_basis = current_basis
	last_pitch = current_pitch
	
	# 清理旧路段
	_cleanup_old_segments()
	
func _calculate_curvature(new_basis: Basis, distance: float, pitch: float) -> float:
	# 计算方向变化角度（弧度）
	var yaw_cur = abs(last_basis.z.angle_to(new_basis.z)) / distance
	var pitch_cur = abs(pitch - last_pitch) / distance
	return yaw_cur * 0.1 + pitch_cur * 0.9
	
# 获取摄像机下方3米位置
func _get_camera_road_position() -> Vector3:
	return camera.global_position + Vector3.DOWN * 5.0

# 获取道路方向（与摄像机视平面平行）
func _get_camera_road_basis() -> Basis:
	# 获取摄像机方向
	var cam_basis = camera.global_transform.basis
	
	# 创建与摄像机视平面平行的方向
	# 使用摄像机的右向量和上向量，忽略前向量
	var right = cam_basis.x.normalized()
	var up = Vector3.DOWN  # 保持道路水平
	var forward = right.cross(up).normalized()
	
	return Basis(right, up, forward).orthonormalized()

func _get_camera_pitch() -> float:
	# 获取摄像机的全局旋转（欧拉角）
	var camera_rotation = camera.global_rotation
	
	# 在Godot中，rotation.x对应俯仰角（pitch）
	# 返回值范围是[-PI, PI]弧度，0表示水平
	return camera_rotation.x
	

# 创建独立的可视路段
func _create_road_segment(sposition: Vector3, sbasis: Basis, pitch: float) -> void:
	var previous_segment: Dictionary = segments[-1]
	var segment_start_distance: float = previous_segment["road_distance"]
	var previous_position: Vector3 = previous_segment["position"]
	var segment_end_distance := (
		segment_start_distance + previous_position.distance_to(sposition)
	)

	var road_segment := Node3D.new()
	road_segment.name = "RoadSegment_%d" % segment_counter
	segment_counter += 1
	
	# 创建网格实例
	var mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "RoadMesh"
	_create_segment_mesh(
		mesh_instance,
		sposition,
		sbasis,
		segment_start_distance,
		segment_end_distance
	)
	
	road_segment.add_child(mesh_instance)
	
	# 添加到场景和管理列表
	add_child(road_segment)
	_append_collision_boundary(sposition, sbasis, segment_end_distance)
	segments.append({
		"instance": road_segment,
		"position": sposition,
		"basis": sbasis,
		"pitch": pitch,
		"index": segment_counter,
		"path_distance": road_path.get_end_distance(),
		"road_distance": segment_end_distance,
	})
		
	# 更新第一段标志
	if is_first_segment:
		is_first_segment = false


func _build_road_boundary(
	position: Vector3,
	basis: Basis,
	distance: float
) -> Dictionary:
	var right_vector := -basis.x.normalized()
	var half_width = road_width / 2.0
	return {
		"left": position + half_width * right_vector,
		"right": position - half_width * right_vector,
		"distance": distance,
	}


func _start_collision_chunk(boundary: Dictionary) -> void:
	var chunk = RoadCollisionChunkScript.new(collision_segments_per_chunk)
	chunk.add_boundary_data(boundary)
	collision_chunks.append({
		"instance": null,
		"collision_shape": null,
		"data": chunk,
	})


func _append_collision_boundary(
	position: Vector3,
	basis: Basis,
	distance: float
) -> void:
	if collision_chunks.is_empty():
		_start_collision_chunk(_build_road_boundary(
			position,
			basis,
			distance
		))
		return

	var active_chunk = collision_chunks.back()["data"]
	if active_chunk.is_complete():
		_start_collision_chunk(active_chunk.get_end_boundary())
		active_chunk = collision_chunks.back()["data"]
	active_chunk.add_boundary_data(_build_road_boundary(
		position,
		basis,
		distance
	))
	_refresh_collision_chunk(collision_chunks.size() - 1)


func _refresh_collision_chunk(chunk_index: int) -> void:
	var chunk_entry: Dictionary = collision_chunks[chunk_index]
	var collision_shape := chunk_entry["collision_shape"] as CollisionShape3D
	if not is_instance_valid(collision_shape):
		var body := StaticBody3D.new()
		body.name = "RoadCollisionChunk_%d" % collision_chunk_counter
		collision_chunk_counter += 1
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "RoadCollision"
		body.add_child(collision_shape)
		add_child(body)
		chunk_entry["instance"] = body
		chunk_entry["collision_shape"] = collision_shape

	var concave_shape := ConcavePolygonShape3D.new()
	concave_shape.set_faces(chunk_entry["data"].get_faces())
	collision_shape.shape = concave_shape
	collision_chunks[chunk_index] = chunk_entry
	
# 创建路段网格（顶部平面）
func _create_segment_mesh(
	mesh_instance: MeshInstance3D,
	sposition: Vector3,
	sbasis: Basis,
	start_distance: float,
	end_distance: float
) -> void:
	var mesh = ArrayMesh.new()
	var surface_tool = SurfaceTool.new()
	
	surface_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	
	# 设置材质
	var surface_material := (
		road_material if road_material else StandardMaterial3D.new()
	)
	if surface_material is ShaderMaterial:
		var shader_material := surface_material as ShaderMaterial
		shader_material.set_shader_parameter("road_width", road_width)
		shader_material.set_shader_parameter(
			"dash_length",
			CENTER_DASH_LENGTH
		)
		shader_material.set_shader_parameter("dash_gap", CENTER_DASH_GAP)
	surface_tool.set_material(surface_material)
	
	# 计算方向向量
	var right_vector = -sbasis.x.normalized()
	var half_width = road_width / 2.0
	
	# 计算道路四个边角的全局位置
	var top_left = sposition + half_width * right_vector
	var top_right = sposition - half_width * right_vector
	
	# 如果有上一段，使用上一段的点作为起点
	var prev_top_left = top_left
	var prev_top_right = top_right
	
	if segments.size() > 0:
		var prev_segment = segments[-1]
		var prev_position = prev_segment["position"]
		var prev_basis = prev_segment["basis"]
		var prev_right_vector = -prev_basis.x.normalized()
		
		prev_top_left = prev_position + half_width * prev_right_vector
		prev_top_right = prev_position - half_width * prev_right_vector
	
	var surface_uvs := build_surface_uvs(start_distance, end_distance)

	# 添加道路顶部（两个三角形）
	# 第一个三角形：左上 -> 右上 -> 右下
	surface_tool.set_uv(surface_uvs[0])
	surface_tool.add_vertex(prev_top_left)
	
	surface_tool.set_uv(surface_uvs[1])
	surface_tool.add_vertex(prev_top_right)
	
	surface_tool.set_uv(surface_uvs[2])
	surface_tool.add_vertex(top_right)
	
	# 第二个三角形：左上 -> 右下 -> 左下
	surface_tool.set_uv(surface_uvs[3])
	surface_tool.add_vertex(prev_top_left)
	
	surface_tool.set_uv(surface_uvs[4])
	surface_tool.add_vertex(top_right)
	
	surface_tool.set_uv(surface_uvs[5])
	surface_tool.add_vertex(top_left)
	
	# 生成网格
	surface_tool.generate_normals()
	surface_tool.generate_tangents()
	surface_tool.commit(mesh)
	mesh_instance.mesh = mesh


static func build_surface_uvs(
	start_distance: float,
	end_distance: float
) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0.0, start_distance),
		Vector2(1.0, start_distance),
		Vector2(1.0, end_distance),
		Vector2(0.0, start_distance),
		Vector2(1.0, end_distance),
		Vector2(0.0, end_distance),
	])

# 清理旧路段
func _cleanup_old_segments() -> void:
	if segments.size() > max_segments:
		var segments_to_remove = segments.size() - max_segments
		
		for i in range(segments_to_remove):
			var segment_data = segments.pop_front()
			if is_instance_valid(segment_data["instance"]):
				segment_data["instance"].queue_free()
		if not segments.is_empty():
			road_path.prune_before_distance(segments.front()["path_distance"])
			_cleanup_collision_chunks(segments.front()["road_distance"])


func _cleanup_collision_chunks(retained_start_distance: float) -> void:
	while collision_chunks.size() > 1:
		var chunk_entry: Dictionary = collision_chunks.front()
		if not chunk_entry["data"].can_prune(retained_start_distance):
			break
		collision_chunks.pop_front()
		if is_instance_valid(chunk_entry["instance"]):
			chunk_entry["instance"].queue_free()
				

# 更新目标位置（在摄像机脚本中调用）
func _update_target_position() -> void:
	# 这个方法由摄像机脚本每帧调用
	# 实际逻辑在_process中处理
	pass

# 调试功能：可视化所有路段
func debug_visualize_road() -> void:
	for i in range(segments.size()):
		var segment: Node3D = segments[i]["instance"]
		if not is_instance_valid(segment):
			continue
		var mesh_instance := segment.get_node("RoadMesh") as MeshInstance3D
		var material := mesh_instance.mesh.surface_get_material(0)
		if material is StandardMaterial3D:
			var end_distance: float = segments[i]["road_distance"]
			var start_distance: float = (
				segments[i - 1]["road_distance"] if i > 0 else 0.0
			)
			var crosses_marker := (
				floori(end_distance / MARKER_INTERVAL)
				> floori(start_distance / MARKER_INTERVAL)
			)
			material.albedo_color = MARKER_COLOR if crosses_marker else ROAD_COLOR

func get_road_path() -> RefCounted:
	return road_path
