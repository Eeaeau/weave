extends SceneTree
# gdstyle:ignore-file=quality/await-in-loop

const OPTIONS := preload("res://src/game/match_options.gd")
const TRIAL := preload("res://src/game/forest_trial.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	OPTIONS.queue_local(self, { "map": "canopy", "drops": 1 })
	var arena: WebMatch3D = load("res://src/game/web_match.tscn").instantiate()
	arena.get_node("BranchCanopy/WindEvent").random_seed = 42
	root.add_child(arena)
	current_scene = arena
	await process_frame
	arena.wind_event.skip_to_end()
	assert(get_nodes_in_group("leaf_cover").is_empty())
	var manager: MatchManager = arena.get_node("MatchManager")
	var shooter := manager.teams[0].spiders[0]
	assert(shooter.weapons.size() == 2)
	manager.new_round_started.emit()
	assert(shooter.weapons.size() == 2)
	var codec := MatchState.new()
	var kinds := []
	for entry in arena.wind_event.spawn_entries:
		if not entry.factory.is_valid():
			continue
		var weapon := entry.create_item() as ProjectileWeapon3D
		var kind: int = weapon.get_meta("forest")
		assert(entry.weight_at(1) > 0 and weapon.visible)
		assert(weapon.projectile_scene == TRIAL.SCENES[kind])
		assert(weapon.icon == weapon.get_node("Sprite3D").texture)
		assert(codec.item_type(weapon) == 9 + kind)
		var restored := codec.create_item(9 + kind) as ProjectileWeapon3D
		assert(restored.visible and restored.projectile_scene == weapon.projectile_scene)
		restored.free()
		kinds.append(kind)
		weapon.free()
	assert(kinds == range(7))
	for kind in TRIAL.SCENES.size():
		await _test_shot(arena, kind)
	arena.free()
	await create_timer(0.6).timeout
	print("FOREST PASS: seven wind weapons and impact effects")
	quit()


func _test_shot(arena: Node, kind: int) -> void:
	var shot: Projectile3D = TRIAL.SCENES[kind].instantiate()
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
