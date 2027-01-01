extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var arena := preload("res://src/game/web_match.tscn").instantiate() as WebMatch3D
	var path := "user://touch_test_%d.cfg" % OS.get_process_id()
	arena.get_node("PauseMenu/SettingsMenu").save_path = path
	root.add_child(arena)
	current_scene = arena
	var pad := arena.hud.get_node("TouchControls")
	var settings := arena.pause_settings
	assert(settings.auto_touch.button_pressed)
	assert(settings.touch_controls.button_pressed == SettingsMenu.prefers_touch())
	settings.touch_controls.button_pressed = not SettingsMenu.prefers_touch()
	assert(not settings.auto_touch.button_pressed)
	settings.auto_touch.button_pressed = true
	assert(settings.touch_controls.button_pressed == SettingsMenu.prefers_touch())
	settings.touch_controls.button_pressed = true
	await process_frame
	assert(pad.visible and pad._buttons.has("skip"))
	_tap(0, pad._buttons.skip, true)
	_tap(0, Vector2.ZERO, false)
	await process_frame
	await process_frame
	var actor: PlayerSpider3D = arena.get_node("TeamA").spiders[0]
	var weapon := MatchState.new().create_item(3)
	arena.add_child(weapon)
	assert(actor.pick_up(weapon))
	weapon.after_picked_up()
	actor.select_weapon(actor.weapons.size() - 1)
	arena.get_node("MatchManager").refresh_hud()
	await process_frame
	await process_frame
	_tap(1, pad._buttons.move + Vector2(55, -45), true)
	_tap(2, pad._buttons.aim_left, true)
	_tap(3, pad._buttons.action, true)
	await process_frame
	assert(Input.is_action_pressed("move_right") and Input.is_action_pressed("move_up"))
	assert(Input.is_action_pressed("aim_left") and Input.is_action_pressed("action"))
	_tap(2, Vector2.ZERO, false)
	_tap(1, Vector2.ZERO, false)
	assert(not Input.is_action_pressed("aim_left") and Input.is_action_pressed("action"))
	_tap(0, pad._buttons.pause, true)
	assert(paused and not Input.is_action_pressed("action"))
	arena.get_node("PauseMenu").resume_game()
	await process_frame
	await process_frame
	assert(actor.n_remaining_actions == 1)
	_tap(3, pad._buttons.action, true)
	await create_timer(0.2).timeout
	await process_frame
	_tap(3, Vector2.ZERO, false)
	await process_frame
	await process_frame
	var shot := get_first_node_in_group("camera_focus_projectiles") as Projectile3D
	assert(shot and not shot.freeze)
	_tap(4, pad._buttons.trigger, true)
	assert(shot.freeze)
	settings.touch_controls.button_pressed = false
	assert(not pad.visible)
	settings.close_menu()
	arena.free()
	await create_timer(0.6).timeout
	var config := ConfigFile.new()
	assert(config.load(path) == OK and not config.get_value("general", "touch", true))
	assert(not config.get_value("general", "touch_auto", true))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("TOUCH PASS: multi-touch, wind, pause, launch, impact and settings")
	quit()


func _tap(id: int, point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.position = point
	event.pressed = pressed
	root.push_input(event, true)
