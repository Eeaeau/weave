extends SceneTree
# gdstyle:ignore-file=quality/await-in-loop

const OPTIONS := preload("res://src/game/match_options.gd")
const TRIAL := preload("res://src/game/forest_trial.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	OPTIONS.queue_local(self, { "map": "canopy", "drops": 1, "forest": 1 })
	var arena: WebMatch3D = load("res://src/game/web_match.tscn").instantiate()
	arena.get_node("BranchCanopy/WindEvent").random_seed = 42
	root.add_child(arena)
	current_scene = arena
	await process_frame
	arena.wind_event.skip_to_end()
	var leaves := get_nodes_in_group("leaf_cover")
	assert(leaves.size() == 2)
	var manager: MatchManager = arena.get_node("MatchManager")
	var shooter := manager.teams[0].spiders[0]
	# Put the shooter ahead of its teammates so they cannot intercept the test shot.
	shooter.global_position.x += 1.1
	assert(shooter.weapons.size() >= 3)
	var leaf: Area3D = leaves[0]
	var trial = leaf.get_parent()
	assert(shooter.select_weapon(2))
	shooter.aim_angle = 0.0
	var fire := PlayerCommand.new()
	fire.action_released = true
	shooter.simulate(0.016, fire)
	assert(manager.has_pending_attacks())
	var shot := get_first_node_in_group("camera_focus_projectiles")
	assert(shot.scene_file_path == TRIAL.SCENES[0].resource_path)
	await shot.tree_exited
	await process_frame
	assert(leaf.durability == 2)
	assert(not is_instance_valid(shot))
	var fast: Projectile3D = TRIAL.SCENES[2].instantiate()
	arena.add_child(fast)
	fast.global_position = leaf.global_position + Vector3.LEFT * 3.0
	assert(not fast.move_through_cover(leaf.global_position + Vector3.RIGHT * 3.0))
	assert(leaf.durability == 1)
	manager._round_number = 2
	manager.new_round_started.emit()
	assert(shooter.weapons[2].projectile_scene == TRIAL.SCENES[3])
	assert(leaf.durability == 0)
	manager.new_round_started.emit()
	manager.new_round_started.emit()
	await create_timer(0.55).timeout
	assert(get_nodes_in_group("leaf_cover").is_empty())
	for kind in TRIAL.SCENES.size():
		await _test_shot(arena, trial, kind)
	arena.free()
	await create_timer(0.6).timeout
	print("FOREST PASS: seven weapons and temporary cover")
	quit()


func _test_shot(arena: Node, trial: Node, kind: int) -> void:
	var shot: Projectile3D = trial.SCENES[kind].instantiate()
	arena.add_child(shot)
	shot.global_position = Vector3(0, 13, 0.55)
	shot.launch(0.4, 1.2)
	shot._process(0.02)
	shot.hit(null)
	await process_frame
	await process_frame
	if kind == 0 or kind == 3:
		assert(get_nodes_in_group("camera_focus_projectiles").size() == 6)
		for child in get_nodes_in_group("camera_focus_projectiles"):
			if child != shot:
				child.hit(null)
	await create_timer(2.5 if kind == 4 else 1.1).timeout
	assert(get_nodes_in_group("camera_focus_projectiles").is_empty())
