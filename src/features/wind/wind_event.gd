class_name WindEvent3D
extends Node3D
## Schedules one group of windborne collectibles and reports web-plane contacts.

signal event_started(round_number: int)
signal item_contact(item: Collectible3D, side: int, local_point: Vector2, world_point: Vector3)
signal event_finished(round_number: int)
signal group_planned(round_number: int, descriptions: Array)

@export_range(1, 12) var group_size: int = 3
@export_range(0.1, 5.0, 0.1) var spawn_interval: float = 0.8
@export_range(1.0, 20.0, 0.1) var flight_duration_min: float = 7.0
@export_range(1.0, 20.0, 0.1) var flight_duration_max: float = 9.0
@export var show_debug_contact_markers: bool = false:
	set(value):
		show_debug_contact_markers = value
		if is_inside_tree():
			$DebugContacts.visible = value
@export var random_seed: int = 0
@export var spawn_entries: Array[WindSpawnEntry] = [
	preload("res://src/features/wind/entries/pebble.tres"),
	preload("res://src/features/wind/entries/rocket_launcher.tres"),
	preload("res://src/features/wind/entries/silk_moth.tres"),
	preload("res://src/features/wind/entries/twig_cutter.tres"),
	preload("res://src/features/wind/entries/health_beetle.tres"),
	preload("res://src/features/wind/entries/flamethrower.tres"),
	preload("res://src/features/wind/entries/guided_launcher.tres"),
	preload("res://src/features/wind/entries/leaf.tres"),
	preload("res://src/features/wind/entries/twig.tres"),
]

var is_active: bool = false
var _round_number: int = 0
var _elapsed: float = 0.0
var _spawned: int = 0
var _selection := WindSelection.new()
var _path_random := RandomNumberGenerator.new()
var _seeded: bool = false
var _active_flights: Array[WindFlight3D] = []
var _planned_items: Array[Dictionary] = []
var _excluded_items: Array = []


func _init() -> void:
	spawn_entries.append_array(preload("res://src/game/forest_trial.gd").wind_entries())


func _ready() -> void:
	add_to_group("wind_events")
	$DebugContacts.visible = show_debug_contact_markers


func _process(delta: float) -> void:
	advance(delta)


func start_round(round_number: int) -> void:
	if is_active:
		push_warning("Wind event is already active")
		return
	_clear_debug_contacts()
	if not _seeded:
		reset_match()
	_round_number = round_number
	_elapsed = 0.0
	_spawned = 0
	_excluded_items.clear()
	_planned_items.clear()
	for index in range(group_size):
		var description := _choose_description(index)
		if description.is_empty():
			break
		_planned_items.append(description)
	is_active = true
	group_planned.emit(round_number, _planned_items)
	event_started.emit(round_number)
	_spawn_next()


func play_group(round_number: int, descriptions: Array, elapsed: float,
		excluded_items: Array = []) -> void:
	for flight in _active_flights:
		if is_instance_valid(flight):
			flight.free()
	_active_flights.clear()
	_clear_debug_contacts()
	_round_number = round_number
	_elapsed = 0.0
	_spawned = 0
	_planned_items.assign(descriptions)
	_excluded_items = excluded_items.duplicate()
	is_active = true
	event_started.emit(round_number)
	_spawn_next()
	advance(elapsed)


func claim_named_item(id: String, target_parent: Node3D) -> Collectible3D:
	for flight in _active_flights.duplicate():
		if is_instance_valid(flight) and is_instance_valid(flight.item) \
				and flight.item.get_meta("network_id", "") == id:
			var item: Collectible3D = flight.item
			if flight.claim_item(target_parent):
				return item
	return null


## Reset the side bag and random streams before the first round of a new match.
func reset_match(match_seed: int = 0) -> void:
	if is_active:
		push_warning("Cannot reset wind selection during an event")
		return
	var seed_value := match_seed
	if seed_value == 0:
		seed_value = random_seed if random_seed != 0 else randi()
	_selection.reset(seed_value)
	_path_random.seed = seed_value + 1
	_round_number = 0
	_seeded = true


## Call from item_contact when a web decides to keep the item.
func claim(item: Collectible3D, target_parent: Node3D) -> bool:
	for flight in _active_flights:
		if is_instance_valid(flight) and flight.item == item:
			return flight.claim_item(target_parent)
	return false


func get_camera_focus_point() -> Vector3:
	var total := Vector3.ZERO
	var count := 0
	for child in $Flights.get_children():
		if (child is WindFlight3D and is_instance_valid(child)
				and not child.is_queued_for_deletion()):
			total += child.global_position
			count += 1
	if count == 0:
		return ($WebPlane as Node3D).global_position
	var plane := $WebPlane as Node3D
	var plane_local_center := plane.to_local(total / float(count))
	plane_local_center.y = 0.0
	return plane.to_global(plane_local_center)


func advance(delta: float) -> void:
	$Gust.advance(delta)
	if not is_active:
		return
	var step := maxf(delta, 0.0)
	_elapsed += step
	for index in range(_active_flights.size() - 1, -1, -1):
		if not is_instance_valid(_active_flights[index]):
			_active_flights.remove_at(index)
	for flight in _active_flights.duplicate():
		if is_instance_valid(flight):
			flight.advance(step)
	while _spawned < group_size and _elapsed >= _spawned * spawn_interval:
		var flight := _spawn_next()
		if flight != null and is_instance_valid(flight):
			flight.advance(_elapsed - (_spawned - 1) * spawn_interval)
	if _spawned >= group_size and _active_flights.is_empty():
		_finish_event()


## Finish the planned group immediately, preserving every web-plane contact.
func skip_to_end() -> void:
	if not is_active:
		return
	while _spawned < group_size:
		_spawn_next()
	for flight in _active_flights.duplicate():
		if is_instance_valid(flight) and not flight.is_queued_for_deletion():
			flight.complete_now()
	_finish_event()
	$Gust.stop()


func _choose_description(index: int) -> Dictionary:
	var entry := _selection.choose_entry(_round_number, spawn_entries)
	if entry == null:
		push_warning("No eligible wind collectibles for round %d" % _round_number)
		return {}
	var side := _selection.next_side()
	if _get_drop_area(side) == null:
		push_warning("Wind drop area is missing for side %d" % side)
		return {}
	var duration := _path_random.randf_range(flight_duration_min, flight_duration_max)
	var sway := _path_random.randf_range(0.7, 1.0)
	if _path_random.randi_range(0, 1) == 0:
		sway = -sway
	return {"entry": spawn_entries.find(entry), "side": side, "path": _sample_path(side),
		"duration": duration, "sway": sway, "id": "wind-%d-%d" % [_round_number, index]}


func _spawn_next() -> WindFlight3D:
	if _spawned >= _planned_items.size():
		_spawned = group_size
		return null
	var description := _planned_items[_spawned]
	_spawned += 1
	if _excluded_items.has(description.id):
		return null
	var entry := spawn_entries[description.entry]
	var item := entry.create_item()
	item.set_meta("network_id", description.id)
	var side: int = description.side
	var flight := WindFlight3D.new()
	$Flights.add_child(flight)
	flight.global_basis = _plane_camera_basis()
	flight.plane_crossed.connect(func(crossing_item: Collectible3D,
			world_point: Vector3) -> void: _on_plane_crossed(crossing_item, side, world_point))
	flight.finished.connect(func() -> void: _on_flight_finished(flight))
	_active_flights.append(flight)
	flight.configure(item, description.path, description.duration, description.sway)
	flight.set_process(false)
	if _spawned == 1:
		$Gust.start_gust()
	return flight


func _sample_path(side: int) -> PackedVector3Array:
	var area := _get_drop_area(side)
	var contact_world := area.sample_world_point(_path_random)
	var camera_basis := _plane_camera_basis()
	var start_world := area.sample_world_point(_path_random, true)
	start_world -= camera_basis.z * 8.0
	var exit_world := contact_world + camera_basis.z * 6.0
	exit_world += camera_basis.x * _path_random.randf_range(-0.7, 0.7)
	exit_world -= camera_basis.y * 2.0
	return PackedVector3Array([start_world, contact_world, exit_world])


func _get_drop_area(side: int) -> WindDropArea3D:
	var area_name := "LeftDropArea" if side == 0 else "RightDropArea"
	return $WebPlane.get_node_or_null(area_name) as WindDropArea3D


func _plane_camera_basis() -> Basis:
	var plane_basis := ($WebPlane as Node3D).global_basis.orthonormalized()
	return Basis(plane_basis.x, -plane_basis.z, plane_basis.y).orthonormalized()


func _on_plane_crossed(item: Collectible3D, side: int, world_point: Vector3) -> void:
	var local: Vector3 = $WebPlane.to_local(world_point)
	_add_debug_contact_marker(world_point, side)
	item_contact.emit(item, side, Vector2(local.x, local.z), world_point)


func _add_debug_contact_marker(world_point: Vector3, side: int) -> void:
	var marker := Node3D.new()
	$DebugContacts.add_child(marker)
	var plane: Node3D = $WebPlane
	marker.global_transform = Transform3D(plane.global_transform.basis, world_point)
	var ring := MeshInstance3D.new()
	ring.position.y = 0.08
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.2
	mesh.outer_radius = 0.3
	ring.mesh = mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	material.albedo_color = Color(1.0, 0.48, 0.24, 0.9) if side == 0 else Color(0.3, 0.85, 1.0, 0.9)
	ring.material_override = material
	marker.add_child(ring)


func _clear_debug_contacts() -> void:
	for marker in $DebugContacts.get_children():
		marker.free()


func _on_flight_finished(flight: WindFlight3D) -> void:
	_active_flights.erase(flight)
	flight.queue_free()
	if is_active and _spawned >= group_size and _active_flights.is_empty():
		_finish_event()


func cancel_event() -> void:
	for flight in _active_flights:
		if is_instance_valid(flight):
			flight.queue_free()
	_active_flights.clear()
	_planned_items.clear()
	_finish_event()
	$Gust.stop()


func _finish_event() -> void:
	if not is_active:
		return
	is_active = false
	$Gust.finish_gust()
	event_finished.emit(_round_number)
