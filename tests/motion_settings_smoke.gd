extends SceneTree

const MATCH := preload("res://src/game/web_match.tscn")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var path := "user://motion_test_%d.cfg" % OS.get_process_id()
	var arena := MATCH.instantiate() as WebMatch3D
	arena.get_node("PauseMenu/SettingsMenu").save_path = path
	root.add_child(arena)
	current_scene = arena
	await process_frame
	arena.wind_event.skip_to_end()
	await process_frame
	var menu := arena.get_node("PauseMenu") as PauseMenu
	var settings := arena.pause_settings
	var web := arena.catch_webs[0]
	var service := web.get_deformation() as WebDeformation3D
	menu.show_pause()
	menu.get_node("Backdrop/Center/Menu/SettingsButton").pressed.emit()
	settings.get_node("Hub/Center/Menu/GeneralButton").pressed.emit()
	assert(paused and settings.web_motion.is_visible_in_tree())
	assert(settings.web_motion.button_pressed and not settings.simple_legs.button_pressed)
	settings.web_motion.button_pressed = false
	assert(not service.is_processing() and not service.visible)
	assert(service._sprite_materials.is_empty() and web.get_deformation() == null)
	_check_legs(arena, false, false)
	var edge := web.edges[0]
	assert(web.remove_edge(edge.x, edge.y))
	assert(not service.is_processing() and service._static_mesh.mesh.get_surface_count() == 1)
	assert(web._loose_threads.get_connection_count() > 0 and not web._loose_threads.is_processing())
	settings.simple_legs.button_pressed = true
	_check_legs(arena, true, false)
	settings.back()
	settings.close_menu()
	menu.resume_game()
	await process_frame
	await process_frame
	var actor: PlayerSpider3D = arena.get_node("TeamB").spiders[0]
	var strokes := actor.get_node("SpiderRig/LegStrokes") as SpiderLegStroke3D
	assert(strokes.mesh.get_surface_count() == 8 and strokes._collect_leg_points(0).size() == 3)
	arena.free()
	arena = MATCH.instantiate() as WebMatch3D
	arena.get_node("PauseMenu/SettingsMenu").save_path = path
	root.add_child(arena)
	current_scene = arena
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await process_frame
	_check_legs(arena, true, false)
	arena.pause_settings.web_motion.button_pressed = true
	await process_frame
	_check_legs(arena, true, true)
	arena.pause_settings.simple_legs.button_pressed = false
	await process_frame
	_check_legs(arena, false, true)
	arena.free()
	await create_timer(0.5).timeout
	print("MOTION SETTINGS PASS: pause, web cuts, independent leg modes, save and reload")
	quit()


func _check_legs(arena: WebMatch3D, simple: bool, motion: bool) -> void:
	for team: Team in arena.get_node("MatchManager").teams:
		for spider in team.spiders:
			var gait := spider.get_node("SpiderRig/LegController") as SpiderContactGait3D
			assert(gait.simplified == simple)
			assert(gait.support_web == arena.catch_webs[0])
			assert((gait.get_deformation() != null) == motion)
			assert(gait._cycle.support_segments.is_empty() == simple)
			for foot in gait._feet:
				assert(foot.solver.active != simple)
