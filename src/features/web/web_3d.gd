# Authoring, topology queries and runtime damage share the same web instance.
# gdstyle:ignore-file=quality/max-public-methods,quality/max-file-length
@tool
class_name Web3D
extends Node3D

signal geometry_changed

const LOOSE_THREADS := preload("res://src/features/web/loose_web_threads_3d.gd")
const SUPPORT_QUERY := preload("res://src/features/web/web_support_query_3d.gd")
const EDGE_MAX_HEALTH := 100.0
const HEALTH_BAR_SCENE := preload("res://src/features/health/health_bar_3d.tscn")

@export_range(0.01, 1.0, 0.01) var catch_plane_tolerance: float = 0.25
@export_range(0.5, 20.0, 0.5) var max_strand_length: float = 3.0
# ============================================================
# Nodes
# ============================================================
@export_category("Nodes")

## Direct Marker3D children of this container become available web vertices.
@export_node_path("Node3D") var anchor_container_path: NodePath
@export var deformation_enabled := true:
	set(value):
		if deformation_enabled == value:
			return
		deformation_enabled = value
		if is_node_ready() and not Engine.is_editor_hint():
			_refresh_motion()
# ============================================================
# Edges
# ============================================================
@export_category("Edges")

## Each Vector2i contains the indices of two valid_nodes.
##
## Example:
## Vector2i(0, 2)
##
## means:
## valid_nodes[0] <-> valid_nodes[2]
##
@export var edges: Array[Vector2i] = []:
	set(value):
		edges = value
		if is_inside_tree():
			rebuild()
# ============================================================
# Web appearance
# ============================================================
@export_category("Web")

@export_range(0, 30, 1)
var rings: int = 3:
	set(value):
		rings = value
		if is_inside_tree():
			rebuild()
@export_range(2, 32, 1)
var curve_segments: int = 8:
	set(value):
		curve_segments = value
		if is_inside_tree():
			rebuild()
@export_range(0.0001, 0.1, 0.0001)
var web_width: float = 0.1:
	set(value):
		web_width = value
		if is_inside_tree():
			rebuild()
@export_range(0.0, 1.0, 0.01)
var ring_curvature: float = 0.25:
	set(value):
		ring_curvature = value
		if is_inside_tree():
			rebuild()
@export_range(0.0, 1.0, 0.01)
var outer_curvature: float = 0.15:
	set(value):
		outer_curvature = value
		if is_inside_tree():
			rebuild()
@export
var line_color: Color = Color.WHITE:
	set(value):
		line_color = value
		if is_inside_tree():
			rebuild()
@export_group("Broken threads")
@export_range(0.1, 3.0, 0.05) var broken_thread_length := 0.65
@export_range(0.0, 0.3, 0.005) var broken_thread_sway := 0.04

var _loose_threads: MeshInstance3D
## Runtime list of vertices, discovered from the anchor container when configured.
var valid_nodes: Array[Node3D] = []:
	set(value):
		valid_nodes = value
		if is_inside_tree():
			rebuild()
var edges_health: Array[float] = []
var burning_nodes: Dictionary = {}
var barricades: Dictionary = {}
var _burn_visuals: Dictionary = {}
var _last_node_positions: Array[Vector3] = []
var _catch_regions: Dictionary = {}
# ============================================================
# Generated geometry
# ============================================================
var polygon_container: Node3D
var triangles: Array = []
var stand_alone_edges: Array = []
var _deformation: Node
var _support_query: SUPPORT_QUERY


func _ready() -> void:
	add_to_group("web_support")
	var anchors_changed := _discover_anchor_nodes()

	if Engine.is_editor_hint():
		set_process(true)
		if not anchors_changed:
			call_deferred("rebuild")
	else:
		set_process(false)
		if not anchors_changed:
			rebuild()


func _process(_delta: float) -> void:

	if not Engine.is_editor_hint():
		return

	if _discover_anchor_nodes():
		return
	if _nodes_moved():
		rebuild()


func _refresh_motion() -> void:
	if is_instance_valid(_deformation):
		_deformation.refresh_motion()
	if is_instance_valid(_loose_threads):
		var broken: bool = _loose_threads.get_connection_count() > 0
		_loose_threads.set_process(deformation_enabled and broken)
	for child in get_children():
		if not deformation_enabled and child.has_method("stop_cover_motion"):
			child.stop_cover_motion()


func get_deformation() -> Node:
	if Engine.is_editor_hint() or not deformation_enabled:
		return null
	if not is_instance_valid(_deformation):
		_deformation = load("res://src/features/web/web_deformation_3d.gd").new()
		_deformation.name = "WebDeformation"
		add_child(_deformation)
		_deformation.setup(self)
	return _deformation

# ============================================================
# Lifecycle
# ============================================================


func _discover_anchor_nodes() -> bool:
	if anchor_container_path.is_empty():
		return false
	var container := get_node_or_null(anchor_container_path) as Node3D
	if container == null:
		return false
	var discovered := _gather_anchor_markers(container)
	if discovered.size() == valid_nodes.size():
		var same := true
		for index in range(discovered.size()):
			if discovered[index] != valid_nodes[index]:
				same = false
				break
		if same:
			return false
	valid_nodes = discovered
	_last_node_positions.clear()
	for anchor in discovered:
		_last_node_positions.append(anchor.global_position)
	return true


func _gather_anchor_markers(container: Node3D) -> Array[Node3D]:
	var discovered: Array[Node3D] = []
	var groups: Array[Array] = []
	var longest_group := 0
	for child in container.get_children():
		if child is Marker3D:
			discovered.append(child)
		elif child is Node3D:
			var group: Array[Node3D] = []
			for marker in child.get_children():
				if marker is Marker3D:
					group.append(marker)
			groups.append(group)
			longest_group = maxi(longest_group, group.size())
	for index in range(longest_group):
		for group in groups:
			if index < group.size():
				discovered.append(group[index])
	return discovered


func _nodes_moved() -> bool:

	var current_positions: Array[Vector3] = []

	for node in valid_nodes:

		if node == null:
			current_positions.append(Vector3.ZERO)
		else:
			current_positions.append(node.global_position)

	# First check after initialization.
	if current_positions.size() != _last_node_positions.size():
		_last_node_positions = current_positions
		return true

	for i in range(current_positions.size()):

		if not current_positions[i].is_equal_approx(
			_last_node_positions[i]
		):
			_last_node_positions = current_positions
			return true

	return false


# ============================================================
# Rebuild
# ============================================================


func rebuild() -> void:

	if not is_inside_tree():
		return
	_support_query = null

	_synchronize_edge_health()
	_synchronize_loose_threads()

	_clear_polygons()
	_catch_regions.clear()

	if valid_nodes.size() < 2:
		for patch in barricades.values():
			patch.damage(patch.durability)
		geometry_changed.emit()
		return

	polygon_container = Node3D.new()
	polygon_container.name = "GeneratedPolygons"

	add_child(polygon_container)

	# Generated geometry should not become part
	# of the saved scene.
	if Engine.is_editor_hint():
		polygon_container.owner = null

	# --------------------------------------------------------
	# Find all triangular faces first.
	# --------------------------------------------------------

	var faces := find_faces()

	# --------------------------------------------------------
	# Collect every edge that belongs to a face.
	#
	# These edges will already be represented by the
	# triangular WebPolygon3D, so they should not also
	# be rendered as standalone edges.
	# --------------------------------------------------------

	var face_edges: Dictionary = {}

	triangles = []

	for face in faces:

		if face.size() != 3:
			continue

		var a: int = face[0]
		var b: int = face[1]
		var c: int = face[2]

		face_edges[_edge_key(a, b)] = true
		face_edges[_edge_key(b, c)] = true
		face_edges[_edge_key(c, a)] = true

		var a_position = _node_global_position_2d(a)
		var b_position = _node_global_position_2d(b)
		var c_position = _node_global_position_2d(c)

		triangles.append([a_position, b_position, c_position])

	# --------------------------------------------------------
	# Render edges that are NOT part of a face.
	# --------------------------------------------------------

	stand_alone_edges = []

	for edge in edges:

		var a: int = edge.x
		var b: int = edge.y

		if face_edges.has(_edge_key(a, b)):
			continue

		create_polygon([a, b])

		var a_position = _node_global_position_2d(a)
		var b_position = _node_global_position_2d(b)

		stand_alone_edges.append([a_position, b_position])

	# --------------------------------------------------------
	# Render the triangular faces.
	# --------------------------------------------------------

	for face in faces:
		create_polygon(face)

	_create_edge_health_bars()

	for key in barricades.keys():
		if not has_cover_edge(key):
			barricades[key].damage(barricades[key].durability)
	geometry_changed.emit()


## Returns the stable node-index key of the visible face under a plane contact.
func find_catch_face(world_point: Vector3) -> String:
	var local_point := to_local(world_point)
	if absf(local_point.y) > catch_plane_tolerance:
		return ""
	var contact := Vector2(local_point.x, local_point.z)
	for face_key in _catch_regions:
		var outline: PackedVector2Array = _catch_regions[face_key]
		if Geometry2D.is_point_in_polygon(contact, outline):
			return face_key
	return ""


func has_catch_face(face_key: String) -> bool:
	return _catch_regions.has(face_key)


## Both peers derive the same side walls from the web's XY anchors.
func cover_segment(key: String) -> PackedVector2Array:
	var ids := key.split(":")
	if ids.size() != 2 or not ids[0].is_valid_int() or not ids[1].is_valid_int():
		return []
	var a := int(ids[0])
	var b := int(ids[1])
	if a < 0 or a >= b or b >= valid_nodes.size() or key != _edge_key(a, b):
		return []
	var start := _node_global_position_2d(a)
	var end := _node_global_position_2d(b)
	if start.is_equal_approx(end):
		return []
	return [start, end]


func has_cover_edge(key: String) -> bool:
	if cover_segment(key).is_empty():
		return false
	var ids := key.split(":")
	return has_edge(int(ids[0]), int(ids[1]))


func available_cover_edges(point: Vector2, reach: float) -> Array[String]:
	var keys: Array[String] = []
	for edge in edges:
		var key := _edge_key(edge.x, edge.y)
		var line := cover_segment(key)
		if barricades.has(key) or line.is_empty():
			continue
		var closest := Geometry2D.get_closest_point_to_segment(point, line[0], line[1])
		if point.distance_to(closest) <= reach:
			keys.append(key)
	keys.sort()
	return keys


func weave_cover(key: String, kind := 0) -> bool:
	if kind not in [0, 1] or not has_cover_edge(key) or barricades.has(key):
		return false
	var patch := preload("res://src/features/web/silk_barricade.gd").new()
	add_child(patch)
	patch.configure(self, key, false, kind)
	barricades[key] = patch
	return true


func weather_cover() -> void:
	for patch in barricades.values():
		patch.damage()


## Returns the visible polygon line segments in world space.
func get_support_segments() -> Array[Dictionary]:
	var segments: Array[Dictionary] = []
	if polygon_container == null or not is_instance_valid(polygon_container):
		return segments
	for polygon_index in range(polygon_container.get_child_count()):
		var polygon := polygon_container.get_child(polygon_index) as WebPolygon3D
		if polygon == null:
			continue
		for local_segment in polygon.get_support_segments():
			segments.append({
				"start": polygon.to_global(local_segment["start"]),
				"end": polygon.to_global(local_segment["end"]),
				"strand_id": "%d:%s" % [polygon_index, local_segment["strand_id"]],
			})
	return segments


func get_support_segments_near(point: Vector3, radius: float) -> Array[Dictionary]:
	if _support_query == null:
		_support_query = SUPPORT_QUERY.new(get_support_segments(), global_transform)
	return _support_query.find(point, radius)


# ============================================================
# Clear generated polygons
# ============================================================


func _clear_polygons() -> void:

	if polygon_container == null:
		return

	if is_instance_valid(polygon_container):
		polygon_container.free()

	polygon_container = null

# ============================================================
# Damage API
# ============================================================


func deal_damage(point: Vector2, radius: float, damage: float):
	if damage <= 0.0 or radius < 0.0:
		return

	var local_point_3d := to_local(Vector3(point.x, point.y, global_position.z))
	var local_point := Vector2(local_point_3d.x, local_point_3d.z)
	var radius_squared := radius * radius

	# First find how many edges to spread the damage over

	var edges_to_deal_damage_to: Array[int] = []

	for i in range(edges.size()):
		var edge := edges[i]
		if edge.x < 0 or edge.x >= valid_nodes.size() or edge.y < 0 or edge.y >= valid_nodes.size():
			continue
		if valid_nodes[edge.x] == null or valid_nodes[edge.y] == null:
			continue
		var a := _node_position_2d(edge.x)
		var b := _node_position_2d(edge.y)

		if _distance_squared_to_segment(local_point, a, b) <= radius_squared:
			edges_to_deal_damage_to.append(i)

	if edges_to_deal_damage_to.size() == 0:
		return

	var remaining_edges: Array[Vector2i] = []
	var remaining_health: Array[float] = []

	# Then deal the damage

	for i in range(edges.size()):

		var health := edges_health[i]

		if i in edges_to_deal_damage_to:
			health -= damage / edges_to_deal_damage_to.size()

		if health > 0.0:
			remaining_edges.append(edges[i])
			remaining_health.append(health)

	# Assigning edges rebuilds immediately; restore the filtered health values
	# afterwards and rebuild once more so the bars use those values.
	edges = remaining_edges
	edges_health = remaining_health
	rebuild()


func ignite_node(index: int) -> void:
	if index < 0 or index >= valid_nodes.size():
		return
	burning_nodes[str(index)] = 3
	refresh_burn_visuals()


func tick_burning_nodes() -> void:
	if burning_nodes.is_empty():
		return
	var remaining_edges: Array[Vector2i] = []
	var remaining_health: Array[float] = []
	for index in range(edges.size()):
		var edge := edges[index]
		var health := edges_health[index]
		if burning_nodes.has(str(edge.x)) or burning_nodes.has(str(edge.y)):
			health -= 35.0
		if health > 0:
			remaining_edges.append(edge)
			remaining_health.append(health)
	for key in burning_nodes.keys():
		burning_nodes[key] -= 1
		if burning_nodes[key] <= 0:
			burning_nodes.erase(key)
	edges = remaining_edges
	edges_health = remaining_health
	rebuild()
	refresh_burn_visuals()


func refresh_burn_visuals() -> void:
	for key in _burn_visuals.keys():
		if not burning_nodes.has(key):
			_burn_visuals[key].queue_free()
			_burn_visuals.erase(key)
	for key in burning_nodes:
		if not _burn_visuals.has(key):
			var flame: Node3D = load(
				"res://src/features/collectibles/weapons/rocket_exhaust.tscn").instantiate()
			add_child(flame)
			flame.global_position = valid_nodes[int(key)].global_position
			flame.global_basis = Basis.IDENTITY.scaled(Vector3(0.18, 0.3, 0.18))
			_burn_visuals[key] = flame


func _synchronize_edge_health() -> void:
	var old_health := edges_health.duplicate()
	var old_edges := edges.duplicate()
	edges_health.clear()
	for edge in edges:
		var health := EDGE_MAX_HEALTH
		for i in range(old_edges.size()):
			if _same_edge(edge, old_edges[i]):
				health = old_health[i] if i < old_health.size() else EDGE_MAX_HEALTH
				break
		edges_health.append(clampf(health, 0.0, EDGE_MAX_HEALTH))


func _same_edge(a: Vector2i, b: Vector2i) -> bool:
	return (a.x == b.x and a.y == b.y) or (a.x == b.y and a.y == b.x)


func _distance_squared_to_segment(point: Vector2, a: Vector2, b: Vector2) -> float:
	var segment := b - a
	var length_squared := segment.length_squared()
	if is_zero_approx(length_squared):
		return point.distance_squared_to(a)
	var t := clampf((point - a).dot(segment) / length_squared, 0.0, 1.0)
	return point.distance_squared_to(a + segment * t)


func _create_edge_health_bars() -> void:
	if polygon_container == null:
		return
	for i in range(edges.size()):
		var edge := edges[i]
		if edge.x < 0 or edge.x >= valid_nodes.size() or edge.y < 0 or edge.y >= valid_nodes.size():
			continue
		if valid_nodes[edge.x] == null or valid_nodes[edge.y] == null:
			continue
		var bar := HEALTH_BAR_SCENE.instantiate() as HealthBar3D
		if bar == null:
			continue
		bar.name = "EdgeHealthBar_%d" % i
		bar.max_health = EDGE_MAX_HEALTH
		var midpoint := (_node_position_2d(edge.x) + _node_position_2d(edge.y)) * 0.5
		bar.position = Vector3(midpoint.x, 0.02, midpoint.y)
		bar.scale = Vector3(0.1, 0.03, 0.03)
		polygon_container.add_child(bar)
		bar.set_health(edges_health[i] if i < edges_health.size() else EDGE_MAX_HEALTH)


# ============================================================
# Edge API
# ============================================================


## Checks if we can add an edge between two valid nodes.
##
## Returns true if the edge would be valid.
func can_add_edge(a: int, b: int) -> bool:

	if a == b or a < 0 or a >= valid_nodes.size() or b < 0 or b >= valid_nodes.size():
		return false

	if has_edge(a, b):
		return false

	# Don't allow an edge to pass through another node.
	if edge_passes_through_node(a, b):
		return false

	# Don't allow edges to cross or overlap.
	if edge_intersects_existing(a, b):
		return false

	return true


## Adds an edge between two valid nodes.
##
## Returns true if the edge was successfully added.
## Returns false if the edge would be invalid.
func add_edge(a: int, b: int) -> bool:

	if not can_add_edge(a, b):
		return false

	edges.append(Vector2i(a, b))

	rebuild()

	return true


## Removes an edge between two nodes.
func remove_edge(a: int, b: int) -> bool:

	for i in range(edges.size()):

		var edge := edges[i]

		if (
			(edge.x == a and edge.y == b)
			or
			(edge.x == b and edge.y == a)
		):

			edges.remove_at(i)

			rebuild()

			return true

	return false


## Returns true if an edge already exists.
func has_edge(a: int, b: int) -> bool:

	for edge in edges:

		if (
			(edge.x == a and edge.y == b)
			or
			(edge.x == b and edge.y == a)
		):

			return true

	return false


# ============================================================
# Edge intersection
# ============================================================


func edge_intersects_existing(a: int, b: int) -> bool:

	var a_pos := _node_position_2d(a)
	var b_pos := _node_position_2d(b)

	for edge in edges:

		var c := edge.x
		var d := edge.y

		# Edges sharing a vertex are allowed.
		if a == c or a == d or b == c or b == d:
			continue

		var c_pos := _node_position_2d(c)
		var d_pos := _node_position_2d(d)

		if segments_intersect(
			a_pos,
			b_pos,
			c_pos,
			d_pos
		):
			return true

	return false


# ============================================================
# Prevent edges passing through nodes
# ============================================================


func edge_passes_through_node(a: int, b: int) -> bool:

	var start := _node_position_2d(a)
	var end := _node_position_2d(b)

	for i in range(valid_nodes.size()):

		if i == a or i == b:
			continue

		var point := _node_position_2d(i)

		if point_on_segment(
			point,
			start,
			end
		):
			return true

	return false


# ============================================================
# 2D geometry
# ============================================================


## Returns true when two segments have a proper intersection
## or overlap along a non-zero-length interval.
##
## Touching at an endpoint is not considered an intersection.
func segments_intersect(
	a: Vector2,
	b: Vector2,
	c: Vector2,
	d: Vector2
) -> bool:

	var r := b - a
	var s := d - c

	var denominator := r.cross(s)
	var q := c - a

	# --------------------------------------------------------
	# Non-parallel segments.
	# --------------------------------------------------------

	if not is_zero_approx(denominator):

		var t := q.cross(s) / denominator
		var u := q.cross(r) / denominator

		return (
			t > 0.0
			and t < 1.0
			and u > 0.0
			and u < 1.0
		)

	# --------------------------------------------------------
	# Parallel but not collinear.
	# --------------------------------------------------------

	if not is_zero_approx(q.cross(r)):
		return false

	# --------------------------------------------------------
	# Collinear.
	#
	# Check whether the segments overlap.
	# --------------------------------------------------------

	var rr := r.length_squared()

	if is_zero_approx(rr):
		return false

	var t0 := q.dot(r) / rr
	var t1 := (d - a).dot(r) / rr

	# A non-zero overlap exists when the intervals
	# overlap inside the first segment.
	#
	# Endpoint touching is allowed.
	return max(t0, t1) > 0.0 and min(t0, t1) < 1.0


## Returns true when point lies anywhere on the segment.
func point_on_segment(
	point: Vector2,
	a: Vector2,
	b: Vector2
) -> bool:

	var ab := b - a
	var ap := point - a

	# Cross product tells us whether the point
	# lies on the line.
	if abs(ab.cross(ap)) > 0.00001:
		return false

	var dot := ap.dot(ab)

	if dot < 0.0:
		return false

	if dot > ab.length_squared():
		return false

	return true


# ============================================================
# Node positions
# ============================================================


func _node_position_2d(index: int) -> Vector2:

	var node := valid_nodes[index]

	if node == null:
		return Vector2.ZERO

	var local_position := (
		global_transform.affine_inverse()
		* node.global_position
	)

	return Vector2(
		local_position.x,
		local_position.z
	)


func _node_global_position_2d(index: int) -> Vector2:
	var node := valid_nodes[index]
	if node == null:
		return Vector2.ZERO
	return Vector2(node.global_position.x, node.global_position.y)


# ============================================================
# Find triangular faces
# ============================================================


## Finds every triangle in the graph.
##
## A triangle exists when three different nodes are connected
## by all three edges:
##
##     A ----- B
##      \     /
##       \   /
##         C
##
## Required edges:
##
##     A <-> B
##     B <-> C
##     C <-> A
##
## Every returned face contains exactly three node indices.
func find_faces() -> Array:

	var faces: Array = []

	# --------------------------------------------------------
	# Check every unique combination of three nodes.
	#
	# Using:
	#
	#     a < b < c
	#
	# ensures that each combination is tested exactly once.
	# --------------------------------------------------------

	for a in range(valid_nodes.size()):

		if valid_nodes[a] == null:
			continue

		for b in range(a + 1, valid_nodes.size()):

			if valid_nodes[b] == null:
				continue

			# A-B must exist.
			if not has_edge(a, b):
				continue

			for c in range(b + 1, valid_nodes.size()):

				if valid_nodes[c] == null:
					continue

				# A-C must exist.
				if not has_edge(a, c):
					continue

				# B-C must exist.
				if not has_edge(b, c):
					continue

				# All three edges exist, so this is a triangle.
				var face: Array[int] = [a, b, c]

				# Ignore degenerate triangles.
				var area := polygon_area(face)

				if abs(area) <= 0.00001:
					continue

				# Keep a consistent winding direction.
				if area < 0.0:
					face.reverse()

				faces.append(face)

	return faces


func get_triangles() -> Array:

	return triangles


func get_stand_alone_edges() -> Array:

	return stand_alone_edges

# ============================================================
# Edge key
# ============================================================


## Returns a direction-independent key for an edge.
##
## This means:
##
##     _edge_key(2, 5)
##
## and:
##
##     _edge_key(5, 2)
##
## return the same key.
func _edge_key(a: int, b: int) -> String:

	if a < b:
		return "%d:%d" % [a, b]

	return "%d:%d" % [b, a]


# ============================================================
# Polygon area
# ============================================================


func polygon_area(face: Array[int]) -> float:

	var area := 0.0

	for i in range(face.size()):

		var a := _node_position_2d(
			face[i]
		)

		var b := _node_position_2d(
			face[(i + 1) % face.size()]
		)

		area += a.x * b.y
		area -= b.x * a.y

	return area * 0.5


# ============================================================
# Create WebPolygon3D
# ============================================================


func create_polygon(node_indices: Array[int]) -> void:

	# Must be either:
	#
	#   2 nodes = standalone edge
	#   3 nodes = triangular face
	#
	if node_indices.size() != 2 and node_indices.size() != 3:
		return

	var polygon := WebPolygon3D.new()
	polygon.name = "WebPolygon"

	polygon.points.clear()

	for node_index in node_indices:

		if node_index < 0 or node_index >= valid_nodes.size():
			continue

		var node := valid_nodes[node_index]

		if node == null:
			continue

		var local_position := (
			global_transform.affine_inverse()
			* node.global_position
		)

		polygon.points.append(local_position)

	polygon.rings = rings
	polygon.curve_segments = curve_segments
	polygon.web_width = web_width
	polygon.ring_curvature = ring_curvature
	polygon.outer_curvature = outer_curvature
	polygon.line_color = line_color

	# Configure before entering the tree so each setter does not redraw the mesh.
	polygon_container.add_child(polygon)

	# Generated editor nodes should not be saved.
	if Engine.is_editor_hint():
		polygon.owner = null

	if node_indices.size() == 3:
		_catch_regions[_face_key(node_indices)] = polygon.get_catch_outline()


func _face_key(node_indices: Array[int]) -> String:
	var ordered := node_indices.duplicate()
	ordered.sort()
	return "%d:%d:%d" % [ordered[0], ordered[1], ordered[2]]


func _synchronize_loose_threads() -> void:
	if Engine.is_editor_hint():
		return
	if not is_instance_valid(_loose_threads):
		_loose_threads = LOOSE_THREADS.new()
		_loose_threads.name = "LooseThreads"
		add_child(_loose_threads)
	_loose_threads.set("thread_width", web_width)
	_loose_threads.set("thread_color", line_color)
	_loose_threads.set("thread_length", broken_thread_length)
	_loose_threads.set("sway_strength", broken_thread_sway)
	var connections: Dictionary = {}
	for edge in edges:
		if (edge.x < 0 or edge.y < 0 or edge.x >= valid_nodes.size()
				or edge.y >= valid_nodes.size()):
			continue
		var a := valid_nodes[edge.x]
		var b := valid_nodes[edge.y]
		if is_instance_valid(a) and is_instance_valid(b):
			connections[_edge_key(edge.x, edge.y)] = { "a": a, "b": b }
	_loose_threads.call("synchronize", connections)
	if not deformation_enabled:
		_loose_threads.set_process(false)
