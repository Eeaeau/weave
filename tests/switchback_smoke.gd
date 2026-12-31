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
	root.add_child(arena)
	current_scene = arena
	await process_frame
	arena.wind_event.skip_to_end()
	assert(arena.map_id == "switchback")
	assert(get_nodes_in_group("switchback_cover").size() == 3)
	var manager := arena.get_node("MatchManager") as MatchManager
	arena.wind_event._path_random.seed = 42
	for i in 2:
		var team := manager.teams[i]
		assert(team.home_web.find_faces().size() == 4 + i)
		for spider in team.spiders:
			assert(spider._gait.support_web == team.home_web)
			var p := spider.global_position
			assert(spider.is_on_web(Vector2(p.x, p.y)) and not spider.is_dead())
		var hits := 0
		for j in 128:
			var point := arena.wind_event._sample_path(i)[1]
			if not team.home_web.find_catch_face(point).is_empty():
				hits += 1
		assert(hits > 10)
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
	assert(guide._blocked)
	var expected: Vector3 = guide._dots[-1]
	var camera := arena.get_node("BranchCanopy/ParallaxCamera") as ActionCamera3D
	assert(camera._resolve_focus_request().kind == "aim")
	weapon.fire(actor.aim_angle, actor.shot_power())
	var shot := get_first_node_in_group("camera_focus_projectiles") as Projectile3D
	var impacts := []
	shot.impacted.connect(func(point: Vector3) -> void: impacts.append(point))
	await create_timer(1.0).timeout
	assert(not impacts.is_empty() and expected.distance_to(impacts[0]) < 1.0)
	var walker := manager.teams[1].spiders[0]
	assert(not walker._gait.history.is_empty())
	walker.network_controlled = true
	walker.global_position = actor.global_position
	await process_frame
	await process_frame
	assert(walker._gait.support_web == manager.teams[0].home_web)
	assert(walker.silk_builder.owned_web == manager.teams[1].home_web)
	await create_timer(0.8).timeout
	arena.free()
	arena = MATCH.instantiate()
	root.add_child(arena)
	current_scene = arena
	await process_frame
	assert(arena.map_id == "canopy" and get_nodes_in_group("switchback_cover").is_empty())
	assert(not arena.has_node("AimGuide"))
	for web in arena.catch_webs:
		assert(web.find_faces().size() == 2 and web.edges.size() == 5)
	arena.free()
	await create_timer(0.5).timeout
	print("SWITCHBACK PASS: selection, spawns, wind, cover, aim and Canopy isolation")
	quit()
