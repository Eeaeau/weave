extends SceneTree

const MATCH := preload("res://src/game/web_match.tscn")
const OPTIONS := preload("res://src/game/match_options.gd")
const PANEL := preload("res://src/features/ui/match_options_panel.tscn")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var panel := PANEL.instantiate()
	root.add_child(panel)
	panel.set_values(OPTIONS.defaults(), true)
	assert(panel.get_values().map == "canopy")
	var selector := panel.get_node("%MapSelection") as OptionButton
	assert(not selector.disabled and selector.item_count == 2)
	selector.select(1)
	assert(OPTIONS.queue_local(self, panel.get_values()))
	panel.free()
	var arena := MATCH.instantiate() as WebMatch3D
	# The gait history assertion requires full legs regardless of player preferences.
	arena.get_node("PauseMenu/SettingsMenu").save_path = "user://switchback_smoke_defaults.cfg"
	root.add_child(arena)
	current_scene = arena
	await process_frame
	arena.wind_event.skip_to_end()
	assert(arena.map_id == "switchback")
	assert(get_nodes_in_group("projectile_blockers").is_empty())
	var manager := arena.get_node("MatchManager") as MatchManager
	arena.wind_event._path_random.seed = 42
	for i in 2:
		var team := manager.teams[i]
		assert(team.shared_web == arena.catch_webs[0] and team.shared_web.find_faces().size() == 9)
		for spider in team.spiders:
			assert(spider._gait.support_web == team.shared_web)
			var p := spider.global_position
			assert(spider.is_on_web(Vector2(p.x, p.y)) and not spider.is_dead())
		var hits := 0
		for j in 128:
			var point := arena.wind_event._sample_path(i)[1]
			if not team.shared_web.find_catch_face(point).is_empty():
				hits += 1
		assert(hits > 10)
	_check_bridge(manager)
	var actor := manager.teams[0].spiders[0]
	actor.set_process(false)
	var weapon := MatchState.new().create_item(3) as ProjectileWeapon3D
	actor.add_child(weapon)
	assert(actor.pick_up(weapon))
	weapon.after_picked_up()
	actor.select_weapon(2)
	actor.aim_angle = -0.63
	actor.action_charged_time = 0.7
	await physics_frame
	await physics_frame
	var guide := arena.get_node("AimGuide")
	assert(not guide._blocked and not guide._dots.is_empty())
	var camera := arena.get_node("BranchCanopy/ParallaxCamera") as ActionCamera3D
	assert(camera._resolve_focus_request().kind == "aim")
	weapon.fire(actor.aim_angle, actor.shot_power())
	var shot := get_first_node_in_group("camera_focus_projectiles") as Projectile3D
	var impacts := []
	shot.impacted.connect(func(point: Vector3) -> void: impacts.append(point))
	await create_timer(1.0).timeout
	assert(impacts.is_empty(), "Decorative branches must not block a rocket")
	var walker := manager.teams[1].spiders[0]
	assert(not walker._gait.history.is_empty())
	walker.network_controlled = true
	walker.global_position = actor.global_position
	await process_frame
	await process_frame
	assert(walker._gait.support_web == manager.teams[0].shared_web)
	assert(walker.silk_builder.build_web == manager.teams[1].shared_web)
	await create_timer(0.8).timeout
	arena.free()
	arena = MATCH.instantiate()
	root.add_child(arena)
	current_scene = arena
	await process_frame
	assert(arena.map_id == "canopy" and get_nodes_in_group("switchback_cover").is_empty())
	assert(not arena.has_node("AimGuide"))
	for web in arena.catch_webs:
		assert(web.find_faces().size() == 4 and web.edges.size() == 10)
	arena.free()
	await create_timer(0.5).timeout
	print("SWITCHBACK PASS: selection, spawns, wind, cover, aim and Canopy isolation")
	quit()


func _check_bridge(manager: MatchManager) -> void:
	var web := manager.teams[0].shared_web
	var left := manager.teams[0].spiders[1]
	var right := manager.teams[1].spiders[1]
	var branches := web.get_parent().get_parent()
	var a := web.valid_nodes.find(branches.get_node("LeftBranch/WebAnchors/Spur"))
	var b := web.valid_nodes.find(branches.get_node("RightBranch/WebAnchors/LowerSpur"))
	var start := web.valid_nodes[a].global_position
	var end := web.valid_nodes[b].global_position
	var middle := start.lerp(end, 0.5)
	assert(not right.is_on_web(Vector2(middle.x, middle.y)))
	var saved := MatchState.new().capture(manager.get_parent())
	left.global_position = start
	left.activate()
	left.n_remaining_actions = 1
	left.silk_builder.refresh_silk_build_options()
	assert(left.silk_builder.is_bridge_selected())
	assert(left.silk_builder.silk_target_indices[left.silk_builder.selected_silk_target_index] == b)
	assert(left.try_build_selected_silk())
	right.global_position = end
	right.activate()
	right.n_remaining_actions = 1
	assert(not right.build_silk_strand(web, b, a))
	assert(right.n_remaining_actions == 1 and right.silk_amount == 3)
	_cross(left, 2, end)
	_cross(right, 1, start)
	assert(web.remove_edge(a, b))
	assert(not right.is_on_web(Vector2(middle.x, middle.y)))
	assert(right.build_silk_strand(web, a, b))
	assert(MatchState.new().apply(manager.get_parent(), saved))


func _cross(spider: PlayerSpider3D, held: int, goal: Vector3) -> void:
	var move := PlayerCommand.new()
	move.held = held
	spider.remaining_movement = 10.0
	for i in 480:
		spider.simulate(1.0 / 60.0, move)
		if spider.global_position.distance_to(goal) < 0.2:
			return
	assert(false, "Could not follow the bridge")
