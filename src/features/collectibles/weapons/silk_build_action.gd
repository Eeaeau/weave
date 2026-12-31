class_name SilkBuildAction3D
extends Weapon3D
## Permanent action slot used to select and place a silk strand.

const VERTEX_INTERACTION_DISTANCE: float = 0.75
const MAX_WEB_PLANE_DISTANCE: float = 0.5
const COVER := preload("res://src/features/web/silk_barricade.gd")

var spider: Node
var build_web: Web3D
var silk_source_web: Web3D
var silk_source_index: int = -1
var silk_target_indices: Array[int] = []
var selected_silk_target_index: int = 0
var network_replica := false
var target_markers: Array[Sprite3D] = []
var _preview_root: Node3D
var _preview_line: Sprite3D
var _target_marker_template: Sprite3D
var _source_marker: Sprite3D
var _sources: Array[int] = []
var _source_web: Web3D
var material_index := 0
var cover_mode := false
var cover_edge := ""
var _sheet: MeshInstance3D


func _ready() -> void:
	spider = get_parent()
	_create_preview()


func fire(_aim_direction: float, _aim_magnitude: float) -> void:
	try_build_selected_silk()


func is_used_up() -> bool:
	return false


func set_build_web(web: Web3D) -> void:
	build_web = web
	refresh_silk_build_options()


## Exposes targets only when the spider is standing at a shared web vertex.
func refresh_silk_build_options() -> void:
	if network_replica:
		return
	var previous_target := -1
	if not silk_target_indices.is_empty():
		previous_target = silk_target_indices[selected_silk_target_index]
	silk_source_web = null
	silk_source_index = -1
	silk_target_indices.clear()
	selected_silk_target_index = 0
	if (not is_inside_tree() or not is_instance_valid(spider)
			or not is_instance_valid(build_web)):
		return
	var web := build_web
	var local_spider_position := web.to_local(spider.global_position)
	if absf(local_spider_position.y) > MAX_WEB_PLANE_DISTANCE:
		return
	var nearest_distance := VERTEX_INTERACTION_DISTANCE
	for source_index in range(web.valid_nodes.size()):
		var source := web.valid_nodes[source_index]
		if not is_instance_valid(source):
			continue
		var distance := _planar_vertex_distance(web, local_spider_position, source)
		if distance > nearest_distance:
			continue
		var eligible_targets := _find_targets(web, source_index)
		if eligible_targets.is_empty():
			continue
		nearest_distance = distance
		silk_source_web = web
		silk_source_index = source_index
		silk_target_indices = eligible_targets
	var previous_index := silk_target_indices.find(previous_target)
	if previous_index < 0 and not silk_target_indices.is_empty():
		var connected := _connected_anchors(web, silk_source_index)
		for i in silk_target_indices.size():
			var target := silk_target_indices[i]
			if not connected.has(target) and _has_strand(web, target):
				selected_silk_target_index = i
				break
	if previous_index >= 0:
		selected_silk_target_index = previous_index


func toggle_cover() -> void:
	if network_replica:
		return
	cover_mode = not cover_mode
	cover_edge = ""
	hide_preview()
	if cover_mode:
		if spider.debris[material_index] == 0 and spider.debris[1 - material_index] > 0:
			material_index = 1 - material_index
		_choose_edge(0)


func nearby_edges() -> Array[String]:
	if not is_instance_valid(build_web):
		return []
	var pos: Vector3 = spider.global_position
	if absf(build_web.to_local(pos).y) > MAX_WEB_PLANE_DISTANCE:
		return []
	return build_web.available_cover_edges(Vector2(pos.x, pos.y), VERTEX_INTERACTION_DISTANCE)


func _choose_edge(step: int) -> void:
	if not is_instance_valid(build_web) or network_replica:
		return
	var keys := nearby_edges()
	if keys.is_empty():
		cover_edge = ""
		return
	var index := keys.find(cover_edge)
	if index < 0:
		var p := Vector2(spider.global_position.x, spider.global_position.y)
		var nearest := INF
		for i in keys.size():
			var segment := build_web.cover_segment(keys[i])
			var point := Geometry2D.get_closest_point_to_segment(p, segment[0], segment[1])
			if p.distance_squared_to(point) < nearest:
				nearest = p.distance_squared_to(point)
				index = i
	cover_edge = keys[posmod(index + step, keys.size())]


func cycle_silk_target(direction: int) -> void:
	if cover_mode:
		_choose_edge(direction)
		return
	if network_replica or silk_target_indices.is_empty() or direction == 0:
		return
	selected_silk_target_index = posmod(
		selected_silk_target_index + signi(direction), silk_target_indices.size()
	)


func cancel_selection() -> void:
	if spider != null:
		if spider.has_method("select_weapon"):
			spider.call("select_weapon", 0)
		else:
			spider.set("selected_weapon_idx", 0)
	hide_preview()


func try_build_selected_silk() -> bool:
	if network_replica or spider == null:
		return false
	if cover_mode:
		if (not spider.is_active or spider.n_remaining_actions < 1
				or spider.silk_amount < COVER.COST or spider.debris[material_index] < 1
				or cover_edge not in nearby_edges()
				or not build_web.weave_cover(cover_edge, material_index)):
			return false
		spider.debris[material_index] -= 1
		spider.silk_amount -= COVER.COST
		spider.n_remaining_actions -= 1
		cancel_selection()
		return true
	refresh_silk_build_options()
	if silk_source_web == null or silk_target_indices.is_empty():
		return false
	var target_index := silk_target_indices[selected_silk_target_index]
	return build_silk_strand(silk_source_web, silk_source_index, target_index)


func build_silk_strand(web: Web3D, source_index: int, target_index: int) -> bool:
	if not _can_build_on_web(web, source_index, target_index):
		return false
	var local_spider_position := web.to_local(spider.global_position)
	if absf(local_spider_position.y) > MAX_WEB_PLANE_DISTANCE:
		return false
	var source := web.valid_nodes[source_index]
	if (_planar_vertex_distance(web, local_spider_position, source)
			> VERTEX_INTERACTION_DISTANCE):
		return false
	if not _find_targets(web, source_index).has(target_index):
		return false
	if not web.add_edge(source_index, target_index):
		return false
	spider.set("silk_amount", spider.get("silk_amount") - 1)
	spider.set("n_remaining_actions", spider.get("n_remaining_actions") - 1)
	refresh_silk_build_options()
	return true


func _planar_vertex_distance(web: Web3D, local_spider_position: Vector3,
		source: Node3D) -> float:
	var local_source := web.to_local(source.global_position)
	return Vector2(local_spider_position.x, local_spider_position.z).distance_to(
		Vector2(local_source.x, local_source.z)
	)


func _can_build_on_web(web: Web3D, source_index: int, target_index: int) -> bool:
	if network_replica or spider == null or not spider.get("is_active"):
		return false
	if (web == null or web != build_web
			or spider.get("n_remaining_actions") <= 0
			or spider.get("silk_amount") <= 0):
		return false
	if (source_index < 0 or source_index >= web.valid_nodes.size()
			or target_index < 0 or target_index >= web.valid_nodes.size()):
		return false
	return (is_instance_valid(web.valid_nodes[source_index])
		and is_instance_valid(web.valid_nodes[target_index]))


func update_preview() -> void:
	_source_marker.hide()
	if cover_mode:
		_update_cover_preview()
		return
	if _sheet:
		_sheet.hide()
	refresh_silk_build_options()
	if (spider.get("silk_amount") <= 0 or spider.get("n_remaining_actions") <= 0
			or silk_source_web == null or silk_target_indices.is_empty()):
		hide_preview()
		if spider.silk_amount > 0 and spider.n_remaining_actions > 0:
			_show_nearest_source()
		return
	var source := silk_source_web.valid_nodes[silk_source_index]
	var target_count := silk_target_indices.size()
	_ensure_target_markers(target_count)
	for index in range(target_count):
		var target := silk_source_web.valid_nodes[silk_target_indices[index]]
		var marker := target_markers[index]
		marker.visible = true
		marker.global_position = target.global_position + Vector3.BACK * 0.04
		if index == selected_silk_target_index:
			marker.pixel_size = 0.016
			marker.modulate = Color(1.0, 0.82, 0.35, 0.95)
		else:
			marker.pixel_size = 0.011
			marker.modulate = Color(0.55, 1.0, 0.9, 0.8)
	var selected_target := silk_source_web.valid_nodes[
		silk_target_indices[selected_silk_target_index]
	]
	var direction := selected_target.global_position - source.global_position
	_preview_root.global_position = (
		(source.global_position + selected_target.global_position) * 0.5
		+ Vector3.BACK * 0.05
	)
	var local_direction: Vector3 = (spider as Node3D).global_basis.inverse() * direction
	_preview_root.rotation.y = atan2(-local_direction.z, local_direction.x)
	_preview_line.scale.x = direction.length() / (256.0 * _preview_line.pixel_size)
	_preview_line.visible = true


func _invalidate_sources() -> void:
	_sources.clear()


func _show_nearest_source() -> void:
	if not is_instance_valid(build_web):
		return
	if _source_web != build_web:
		if is_instance_valid(_source_web):
			_source_web.geometry_changed.disconnect(_invalidate_sources)
		_source_web = build_web
		_sources.clear()
		_source_web.geometry_changed.connect(_invalidate_sources)
	if _sources.is_empty():
		var connected := {}
		for edge in build_web.edges:
			connected[edge.x] = true
			connected[edge.y] = true
		for index in connected:
			if not _find_targets(build_web, index).is_empty():
				_sources.append(index)
	var nearest := INF
	for index in _sources:
		var point := build_web.valid_nodes[index].global_position
		var distance := point.distance_squared_to(spider.global_position)
		if distance < nearest:
			nearest = distance
			_source_marker.global_position = point + Vector3.BACK * 0.1
			_source_marker.show()


func _update_cover_preview() -> void:
	hide_preview()
	if spider.n_remaining_actions < 1 or not is_instance_valid(build_web):
		return
	_choose_edge(0)
	if not build_web.has_cover_edge(cover_edge) or build_web.barricades.has(cover_edge):
		return
	if not _sheet:
		_sheet = COVER.new()
		add_child(_sheet)
	if _sheet.edge_key != cover_edge or _sheet.kind != material_index:
		_sheet.configure(build_web, cover_edge, true, material_index)
	_sheet.show()


## A bridge joins two existing, disconnected sets of strands, regardless of who built them.
func is_bridge_selected() -> bool:
	if cover_mode or not silk_source_web or silk_target_indices.is_empty():
		return false
	var target := silk_target_indices[selected_silk_target_index]
	var connected := _connected_anchors(silk_source_web, silk_source_index)
	return not connected.has(target) and _has_strand(silk_source_web, target)


func _has_strand(web: Web3D, index: int) -> bool:
	for edge in web.edges:
		if index == edge.x or index == edge.y:
			return true
	return false


func _connected_anchors(web: Web3D, source: int) -> Dictionary:
	var visited := { source: true }
	var pending := [source]
	while not pending.is_empty():
		var index: int = pending.pop_back()
		for edge in web.edges:
			if edge.x != index and edge.y != index:
				continue
			var other := edge.y if index == edge.x else edge.x
			if not visited.has(other):
				visited[other] = true
				pending.append(other)
	return visited


func _find_targets(web: Web3D, source_index: int) -> Array[int]:
	var targets: Array[int] = []
	var source := web.valid_nodes[source_index]
	for target_index in range(web.valid_nodes.size()):
		var target := web.valid_nodes[target_index]
		if not is_instance_valid(target):
			continue
		if source.global_position.distance_to(target.global_position) > web.max_strand_length:
			continue
		if web.can_add_edge(source_index, target_index):
			targets.append(target_index)
	return targets


func _ensure_target_markers(target_count: int) -> void:
	while target_markers.size() < target_count:
		var marker := _target_marker_template.duplicate() as Sprite3D
		marker.name = "SilkTargetMarker%d" % target_markers.size()
		add_child(marker)
		target_markers.append(marker)
	for index in range(target_markers.size()):
		target_markers[index].visible = index < target_count


func hide_preview() -> void:
	if _source_marker:
		_source_marker.hide()
	if _sheet:
		_sheet.hide()
	if _preview_line:
		_preview_line.visible = false
	for marker in target_markers:
		marker.visible = false


func _create_preview() -> void:
	_preview_root = Node3D.new()
	_preview_root.name = "SilkPreview"
	add_child(_preview_root)
	_preview_line = Sprite3D.new()
	_preview_line.name = "SilkPreviewLine"
	_preview_line.texture = load("res://src/features/web/assets/strand.svg")
	_preview_line.pixel_size = 0.004
	_preview_line.modulate = Color(0.55, 1.0, 0.9, 0.65)
	_preview_line.rotation.x = -PI / 2.0
	_preview_line.visible = false
	_preview_root.add_child(_preview_line)
	_target_marker_template = Sprite3D.new()
	_target_marker_template.name = "SilkTargetMarkerTemplate"
	_target_marker_template.texture = load("res://src/features/spiders/assets/silk_anchor.svg")
	_target_marker_template.rotation.x = -PI / 2.0
	_target_marker_template.visible = false
	add_child(_target_marker_template)
	_source_marker = _target_marker_template.duplicate() as Sprite3D
	_source_marker.name = "NearestBuildCorner"
	_source_marker.pixel_size = 0.021
	_source_marker.modulate = Color("ffce76")
	_source_marker.no_depth_test = true
	_source_marker.render_priority = 6
	add_child(_source_marker)
