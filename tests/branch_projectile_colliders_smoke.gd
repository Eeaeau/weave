extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var arena := preload("res://src/game/web_match.tscn").instantiate()
	root.add_child(arena)
	current_scene = arena
	await process_frame
	assert(get_nodes_in_group("projectile_blockers").is_empty())
	assert(get_nodes_in_group("web_anchor_hitboxes").is_empty())
	var space: PhysicsDirectSpaceState3D = arena.get_world_3d().direct_space_state
	for marker in arena.catch_webs[0].valid_nodes:
		var point: Vector3 = marker.global_position
		var query := PhysicsRayQueryParameters3D.create(point + Vector3.LEFT,
			point + Vector3.RIGHT, 16)
		query.collide_with_areas = true
		assert(space.intersect_ray(query).is_empty())
	for branch in arena.get_node("BranchCanopy/Branches").get_children():
		var ground := branch.get_node("BranchVisual/WebGround") as Node3D
		assert(ground.global_position.z > arena.catch_webs[0].global_position.z)
	arena.free()
	await create_timer(0.5).timeout
	print("BRANCH COLLIDERS PASS: both trees and all web anchors allow shots through")
	quit()
