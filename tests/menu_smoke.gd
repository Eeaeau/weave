extends SceneTree
## Check the retained title, settings, controls, and pause flow.


func _initialize() -> void:
	create_timer(30.0).timeout.connect(func() -> void: push_error("MENU TIMEOUT"); quit(2))
	call_deferred("_run")


func _run() -> void:
	var scene: PackedScene = load("res://src/features/ui/main_menu.tscn")
	var menu: MainMenu = scene.instantiate()
	root.add_child(menu)
	current_scene = menu
	await process_frame
	var online_menu_ok := _check_online_menu(menu)
	menu.get_node("Center/Menu/SettingsButton").pressed.emit()
	var settings: SettingsMenu = menu.get_node("SettingsMenu")
	if not settings.visible or not online_menu_ok:
		_fail("Title settings or online lobby did not open and close")
		return
	settings.get_node("Hub/Center/Menu/InputButton").pressed.emit()
	var controls: ControlsMenu = settings.get_node("ControlsMenu")
	if not _has_player_actions(controls):
		_fail("Input page must show every player control")
		return
	controls.close_menu()
	settings.close_menu()
	menu.get_node("Center/Menu/PlayButton").pressed.emit()
	if not await _start_local_match(menu):
		return
	var match_scene: WebMatch3D = current_scene
	var pause_menu: PauseMenu = match_scene.get_node("PauseMenu")
	pause_menu.show_pause()
	if not paused or not pause_menu.visible:
		_fail("Pause did not stop the match")
		return
	pause_menu.resume_game()
	if paused or pause_menu.visible:
		_fail("Resume did not restart the match")
		return
	pause_menu.get_node("Backdrop/Center/Menu/MainMenuButton").pressed.emit()
	await process_frame
	await process_frame
	if not current_scene is MainMenu:
		_fail("Main Menu did not return to title")
		return
	current_scene.queue_free()
	await process_frame
	# Let the prior match's audio playback release before exiting Godot.
	await create_timer(0.2).timeout
	print("MENU PASS: title, settings, controls, play, pause, and return")
	quit(0)


func _start_local_match(menu: MainMenu) -> bool:
	menu.get_node("PlayMenu/LocalButton").pressed.emit()
	var local_setup := menu.get_node_or_null("LocalGameSetup") as Control
	if local_setup == null or not local_setup.visible:
		_fail("Local play must open match settings before starting")
		return false
	local_setup.get("options").drop_count.value = 5
	local_setup.get_node("%PlayButton").pressed.emit()
	await process_frame
	await process_frame
	if not current_scene is WebMatch3D:
		_fail("Play did not open the 3D match")
		return false
	var match_scene: WebMatch3D = current_scene
	if match_scene.wind_event.group_size != 5:
		_fail("Local match ignored the selected drop count")
		return false
	return true


func _has_player_actions(controls: ControlsMenu) -> bool:
	var player_actions := [
		"pause", "move_left", "move_right", "move_up", "move_down",
		"aim_left", "aim_right", "action",
		"select_1", "select_2", "select_3", "select_4", "select_5",
		"cycle_silk_target_previous", "cycle_silk_target_next", "cancel_silk_build",
		"skip_wind", "inventory", "pass_spider",
	]
	if not controls.visible or controls.rows.get_child_count() != player_actions.size():
		return false
	for index in player_actions.size():
		if (ControlsMenu.ACTIONS[index].action != player_actions[index]
				or not InputMap.has_action(player_actions[index])):
			return false
	if (controls.rows.get_child(7).get_node("ActionLabel").text != "Use Action"
			or controls.rows.get_child(9).get_node("ActionLabel").text != "Select Silk"
			or controls.rows.get_child(12).get_node("ActionLabel").text != "Select Weapon 5"
			or controls.rows.get_child(14).get_node("ActionLabel").text
			!= "Cycle Silk Target Next"):
		return false
	var cycle_events := InputMap.action_get_events("cycle_silk_target_next")
	var has_tab_binding := false
	for event in cycle_events:
		if event is InputEventKey and event.physical_keycode == KEY_TAB:
			has_tab_binding = true
	if not has_tab_binding:
		return false
	return true


func _check_online_menu(menu: MainMenu) -> bool:
	menu.get_node("Center/Menu/PlayButton").pressed.emit()
	var play_menu := menu.get_node_or_null("PlayMenu") as Control
	if play_menu == null or not play_menu.visible or menu.get_node("Center").visible:
		return false
	play_menu.get_node("BackButton").pressed.emit()
	if play_menu.visible or not menu.get_node("Center").visible:
		return false
	menu.get_node("Center/Menu/PlayButton").pressed.emit()
	play_menu.get_node("OnlineButton").pressed.emit()
	var lobby := menu.get_node("OnlineLobby") as Control
	if not lobby.visible or play_menu.visible:
		return false
	if not _check_join_form(lobby):
		return false
	lobby.get_node("%ChoiceBackButton").pressed.emit()
	if not play_menu.visible or lobby.visible:
		return false
	play_menu.get_node("BackButton").pressed.emit()
	return menu.get_node("Center").visible


func _check_join_form(lobby: Control) -> bool:
	lobby.get_node("%JoinButton").pressed.emit()
	var field := lobby.get_node("%JoinCode") as LineEdit
	if not field.is_visible_in_tree() or not field.is_editing() or not field.has_focus():
		return false
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_A
	key.unicode = 97
	root.push_input(key)
	if field.text.to_upper() != "A":
		return false
	lobby.get_node("%KeypadToggle").button_pressed = true
	var keys := lobby.get_node("%Keypad")
	for index in [1, 2, 24, 25, 26, 27]:
		keys.get_child(index).pressed.emit()
	if field.text != "ABC234":
		return false
	keys.get_child(32).pressed.emit()
	if field.text != "ABC23":
		return false
	keys.get_child(33).pressed.emit()
	lobby.get_node("%KeypadToggle").button_pressed = false
	if not field.text.is_empty() or not field.is_editing():
		return false
	lobby.get_node("%JoinBackButton").pressed.emit()
	return not lobby.get_node("%JoinCode").is_visible_in_tree()


func _fail(message: String) -> void:
	push_error("MENU FAIL: " + message)
	quit(1)
