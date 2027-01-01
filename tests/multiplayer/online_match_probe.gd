# Scripted peers wait for engine frames and play turns sequentially.
# gdstyle:ignore-file=quality/await-in-loop
extends Node

const COMMAND := preload("res://src/features/multiplayer/player_command.gd")

var _role := ""
var _code := ""
var _ready_requested := false
var _ready_revision := -1
var _announced := false
var _done := false
var _menu: MainMenu
var _scenario := "load"
var _testing_turns := false
var _rejected_command := false
var _damage_events := 0
var _interactive := false
var _disconnect_expected := false
var _wire_connection: ENetConnection
var _wire_totals: Dictionary = {}


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--role="):
			_role = argument.trim_prefix("--role=")
		elif argument.begins_with("--code="):
			_code = argument.trim_prefix("--code=")
		elif argument.begins_with("--scenario="):
			_scenario = argument.trim_prefix("--scenario=")
		elif argument.begins_with("--latency-ms="):
			GDSync.set_artificial_latency(int(argument.trim_prefix("--latency-ms=")))
		elif argument == "--interactive":
			_interactive = true
	var timeout := 60.0 if _scenario.begins_with("disconnect-") else 35.0
	get_tree().create_timer(120.0 if _interactive else timeout).timeout.connect(
		func() -> void: _fail("Match load timed out"))
	get_tree().scene_changed.connect(_configure_match)
	call_deferred("_open_menu")


func _process(_delta: float) -> void:
	if _done or _testing_turns or OnlineSession.state != "playing":
		return
	_check_loaded_match()


func _configure_match() -> void:
	if _role != "host" or _scenario not in ["combat", "silk", "pickups", "barricade", "fire",
			"fire-leave", "guided-host", "guided-guest", "forest", "forest-crawler"]:
		return
	var arena := get_tree().current_scene as WebMatch3D
	if arena == null:
		return
	var shooter: PlayerSpider3D = arena.get_node("TeamA").spiders[0]
	if _scenario.begins_with("forest") or _scenario.begins_with("guided-"):
		if _scenario.begins_with("forest"):
			_configure_forest(arena, shooter)
		else:
			_configure_guided(arena)
		return
	if _scenario.begins_with("fire"):
		_configure_fire(arena, shooter)
		return
	if _scenario in ["pickups", "barricade"]:
		_configure_pickups(arena, shooter)
		return
	if _scenario == "silk":
		var anchor := arena.get_node("BranchCanopy/Branches/LeftBranch/WebAnchors/Spur")
		shooter.global_position = anchor.global_position
		return
	var target: PlayerSpider3D = arena.get_node("TeamB").spiders[0]
	shooter.webs.clear()
	target.webs.clear()
	shooter.global_position = Vector3(0, 50, 0)
	target.global_position = Vector3(10, 50, 0)
	var codec = load("res://src/features/multiplayer/match_state.gd").new()
	var weapon := codec.create_item(3) as Weapon3D
	arena.add_child(weapon)
	shooter.pick_up(weapon)
	target.hurtbox.hurt.connect(func(_amount: float) -> void: _damage_events += 1)


func _check_loaded_match() -> void:
	var arena := get_tree().current_scene as WebMatch3D
	if arena == null:
		_fail("Online start did not load the production match")
		return
	var driver := arena.get_node_or_null("MatchReplication")
	if driver == null or not driver.get("initial_state_confirmed"):
		_fail("Controls activated before the initial state acknowledgement")
		return
	if not OnlineSession.use_local_network and _wire_connection == null:
		var controller: Node = GDSync.get("_connection_controller")
		var peer := controller.get("client") as ENetMultiplayerPeer
		if peer != null:
			_wire_connection = peer.host
			_wire_sample("load")
	if arena.wind_event.group_size != OnlineSession.match_config.settings.drops:
		_fail("The selected drop count did not reach the match")
		return
	if not arena.get_node("MatchManager").waiting_for_wind:
		return
	if _role == "guest" and not arena.wind_event.is_active:
		_fail("The guest has no visual wind group during the wind event")
		return
	for team in arena.get_node("MatchManager").teams:
		for spider in team.spiders:
			if spider.is_active or not is_equal_approx(spider.health, 1.0):
				_fail("Initial wind invariant: %s active=%s health=%s round=%s" % [
					spider.name, spider.is_active, spider.health,
					arena.get_node("MatchManager")._round_number])
				return
	if _scenario == "barricade":
		_testing_turns = true
		driver.scripted_input = true
		if arena.map_id != "switchback" or arena.catch_webs[0].find_faces().size() != 9:
			_fail("The selected Switchback layout did not reach both peers")
		else:
			_play_barricade.call_deferred(arena, driver)
	elif _scenario == "forest-crawler":
		_testing_turns = true
		driver.scripted_input = true
		_play_crawler.call_deferred(arena, driver)
	elif _scenario == "forest":
		_testing_turns = true
		driver.scripted_input = true
		_play_forest.call_deferred(arena, driver)
	elif _scenario.begins_with("disconnect-"):
		_testing_turns = true
		_disconnect_expected = true
		driver.scripted_input = true
		print("ONLINE_MATCH_LOADED: ", _role)
	elif _scenario in ["turns", "combat", "silk", "pickups", "fire", "fire-leave",
			"guided-host", "guided-guest"]:
		_testing_turns = true
		if _scenario.begins_with("guided-"):
			_play_guided.call_deferred(arena, driver)
		elif _scenario.begins_with("fire"):
			_play_fire.call_deferred(arena, driver)
		elif _scenario == "pickups":
			_play_pickups.call_deferred(arena, driver)
		elif _scenario == "combat":
			_play_combat.call_deferred(arena, driver)
		elif _scenario == "silk":
			_play_silk.call_deferred(arena, driver)
		else:
			_play_turns.call_deferred(arena, driver)
	else:
		_pass()


func _skip_opening_wind(arena: WebMatch3D, driver: Node) -> bool:
	if _role == "guest":
		var skip := COMMAND.new()
		skip.held = 128
		driver.submit_command(skip)
	return await _wait_until(_wind_finished.bind(arena))


func _play_barricade(arena: WebMatch3D, driver: Node) -> void:
	var spider: PlayerSpider3D = arena.get_node("TeamA").spiders[0]
	var web := arena.catch_webs[0]
	if not await _skip_opening_wind(arena, driver):
		return
	if _role == "host":
		await _wait_until(func() -> bool: return spider.debris == [2, 2])
		arena.hud.get_node("Dock/Cover").pressed.emit()
		arena.hud.get_node("Build/Material").pressed.emit()
	if not await _wait_until(func() -> bool: return spider.silk_builder.material_index == 1):
		return
	var key := spider.silk_builder.cover_edge
	if _role == "host":
		await get_tree().create_timer(0.3).timeout
		arena.hud.get_node("Build/Confirm").pressed.emit()
	if not await _wait_until(func() -> bool: return web.barricades.has(key)):
		return
	if spider.silk_amount != 2 or spider.n_remaining_actions != 0 or spider.debris != [2, 1]:
		_fail("Reinforcement did not spend one silk, one twig and one action")
		return
	if _role == "host":
		await get_tree().create_timer(0.3).timeout
		web.barricades[key].damage()
	if not await _wait_until(func() -> bool: return web.barricades[key].durability == 2):
		return
	if _role == "host" and not await _wait_until(_outcomes_acknowledged.bind(driver)):
		return
	_pass()


func _play_silk(arena: WebMatch3D, driver: Node) -> void:
	driver.scripted_input = true
	var spider: PlayerSpider3D = arena.get_node("TeamA").spiders[0]
	var web := arena.get_node("TeamA").shared_web as Web3D
	if not await _skip_opening_wind(arena, driver):
		return
	if _role == "host":
		var selection := COMMAND.new()
		selection.selection = 1
		driver.submit_command(selection)
	if not await _wait_until(_silk_options_ready.bind(spider)):
		return
	if _role == "host":
		var cycle := COMMAND.new()
		cycle.cycle = 1
		driver.submit_command(cycle)
	if not await _wait_until(_silk_cycled.bind(spider)):
		return
	spider.update_presentation()
	if spider.silk_builder.target_markers.size() < 2:
		_fail("Silk options are not visible on both clients")
		return
	if _role == "host":
		var back := COMMAND.new()
		back.cycle = -1
		driver.submit_command(back)
	if not await _wait_until(spider.silk_builder.is_bridge_selected):
		return
	var target_index: int = spider.silk_builder.silk_target_indices[
		spider.silk_builder.selected_silk_target_index]
	if _role == "host":
		await get_tree().create_timer(0.2).timeout
		var press := COMMAND.new()
		press.held = 64
		driver.submit_command(press)
		await get_tree().create_timer(0.05).timeout
		driver.submit_command(COMMAND.new())
	await _verify_silk(driver, spider, web, target_index)


func _verify_silk(driver: Node, spider: PlayerSpider3D, web: Web3D, target: int) -> void:
	if not await _wait_until(_edge_built.bind(web, target)):
		return
	if spider.silk_amount != 2 or spider.n_remaining_actions != 0 or spider.health != 1.0:
		_fail("Silk build did not replicate its cost or preserve its spider")
		return
	if _role == "host" and not await _wait_until(_outcomes_acknowledged.bind(driver)):
		return
	_pass()


func _edge_built(web: Web3D, target: int) -> bool:
	var spur := web.get_parent().get_node("WebAnchors/Spur")
	return web.has_edge(web.valid_nodes.find(spur), target)


func _silk_options_ready(spider: PlayerSpider3D) -> bool:
	return spider.selected_weapon_idx == 1 and spider.silk_builder.silk_target_indices.size() >= 2


func _silk_cycled(spider: PlayerSpider3D) -> bool:
	return not spider.silk_builder.is_bridge_selected()


func _play_combat(arena: WebMatch3D, driver: Node) -> void:
	driver.scripted_input = true
	var target: PlayerSpider3D = arena.get_node("TeamB").spiders[0]
	if _role == "guest":
		var skip = COMMAND.new()
		skip.held = 128
		driver.submit_command(skip)
		if not await _wait_until(_has_projectile):
			return
		var replica := get_tree().get_nodes_in_group("camera_focus_projectiles")[0] as Projectile3D
		var health := target.health
		replica.hit(target.hurtbox)
		if not replica.network_replica or target.health != health:
			_fail("Guest projectile applied damage independently")
			return
	if _role == "host" and not await _fire_rocket(arena, driver, target):
		return
	await _verify_combat(driver, target)


func _fire_rocket(arena: WebMatch3D, driver: Node, target: PlayerSpider3D) -> bool:
	if not await _wait_until(_wind_finished.bind(arena)):
		return false
	var selection = COMMAND.new()
	selection.selection = 2
	driver.submit_command(selection)
	if not await _wait_until(_rocket_selected.bind(arena)):
		return false
	var press = COMMAND.new()
	press.held = 64
	driver.submit_command(press)
	await get_tree().create_timer(0.12).timeout
	driver.submit_command(COMMAND.new())
	if not await _wait_until(_has_projectile):
		return false
	var projectile := get_tree().get_nodes_in_group("camera_focus_projectiles")[0] as Projectile3D
	projectile.damage = 0.25
	projectile.explosion_damage = 0.0
	await get_tree().create_timer(0.35).timeout
	target.global_position = projectile.global_position + projectile.velocity * 0.03
	if not await _wait_until(_shot_frozen.bind(projectile)):
		return false
	projectile.hit(target.hurtbox)
	if not is_equal_approx(target.health, 0.75) or _damage_events != 1:
		_fail("Host collision did not apply direct damage exactly once")
		return false
	return true


func _verify_combat(driver: Node, target: PlayerSpider3D) -> void:
	if not await _wait_until(_no_projectile):
		return
	if not await _wait_until(_health_matches.bind(target, 0.75)):
		return
	if _role == "host" and not await _wait_until(_outcomes_acknowledged.bind(driver)):
		return
	var transport := OnlineSession.transport
	var counts: Dictionary = transport.sent_messages
	if _role == "guest":
		counts = transport.received_messages
	if counts.get("projectile", 0) != 3:
		_fail("A shot must send only launch, impact and removal")
		return
	_pass()


func _has_projectile() -> bool:
	return not get_tree().get_nodes_in_group("camera_focus_projectiles").is_empty()


func _no_projectile() -> bool:
	return not _has_projectile()


func _shot_frozen(projectile: Projectile3D) -> bool:
	return is_instance_valid(projectile) and projectile.freeze


func _health_matches(target: PlayerSpider3D, expected: float) -> bool:
	return is_equal_approx(target.health, expected)


func _wind_finished(arena: WebMatch3D) -> bool:
	return not arena.get_node("MatchManager").waiting_for_wind


func _rocket_selected(arena: WebMatch3D) -> bool:
	return arena.get_node("TeamA").spiders[0].selected_weapon_idx == 2


func _play_turns(arena: WebMatch3D, driver: Node) -> void:
	if not driver.has_method("submit_command"):
		_fail("Match has no shared online command path")
		return
	driver.scripted_input = true
	driver.command_result.connect(func(result: Dictionary) -> void:
		if not result.accepted:
			_rejected_command = true)
	var command_script = COMMAND
	if _role == "guest":
		var skip = command_script.new()
		skip.held = 128
		driver.submit_command(skip)
	var manager: MatchManager = arena.get_node("MatchManager")
	if not await _wait_until(func() -> bool: return not manager.waiting_for_wind):
		return
	if _role == "guest":
		var forged = command_script.new()
		forged.held = 4
		var packet: Dictionary = forged.to_packet(OnlineSession.match_config.match,
			driver.turn_id, 99, driver.active_actor_id)
		OnlineSession.transport.send_to(OnlineSession.host_id, "command", packet)
		if not await _wait_until(func() -> bool: return _rejected_command):
			return
	await _take_team_turns(arena, driver, manager, command_script)
	if _done:
		return
	if _role == "host" and not await _wait_until(_outcomes_acknowledged.bind(driver)):
		return
	_pass()


func _take_team_turns(arena: WebMatch3D, driver: Node, manager: MatchManager,
		command_script: GDScript) -> void:
	var moved := false
	var recovered_during_motion := false
	var recovery_baseline: int = OnlineSession.transport.sent_messages.get("recover", 0)
	var press = command_script.new()
	press.held = 64
	var release = command_script.new()
	while manager._round_number < 2 and not _done:
		if driver.active_owner_id != GDSync.get_client_id() or manager.waiting_for_wind:
			if _role == "guest" and not recovered_during_motion \
					and not driver.get("_motions").is_empty():
				var snapshots: int = OnlineSession.transport.received_messages.get("snapshot", 0)
				driver.receive(OnlineSession.host_id, "events", {
					"match": OnlineSession.match_config.match,
					"revision": driver.revision + 2, "patch": {}})
				if not await _wait_until(_received_count.bind("snapshot", snapshots + 1)):
					return
				recovered_during_motion = true
			await get_tree().process_frame
			continue
		var actor_id: int = driver.active_actor_id
		var spider := manager.teams[manager.active_team_idx].get_active_spider()
		if _role == "host" and not moved:
			if not await _move_spider(driver, spider, command_script):
				return
			moved = true
		driver.submit_command(press)
		await get_tree().create_timer(0.08).timeout
		driver.submit_command(release)
		if not await _wait_until(_turn_changed.bind(driver, manager, actor_id)):
			return
	for team in manager.teams:
		for spider in team.spiders:
			if not is_equal_approx(spider.health, 1.0):
				_fail("A pass action or turn transition killed a spider")
				return
	if _role == "guest" and not _rejected_command:
		_fail("Host did not reject another team's movement command")
	if _role == "guest" and (not recovered_during_motion \
			or OnlineSession.transport.sent_messages.get("recover", 0) != recovery_baseline + 1):
		_fail("Mid-movement recovery was missed or triggered another recovery")


func _turn_changed(driver: Node, manager: MatchManager, actor_id: int) -> bool:
	return driver.active_actor_id != actor_id or manager.waiting_for_wind


func _outcomes_acknowledged(driver: Node) -> bool:
	return driver.acknowledged_revision >= driver.last_digest_revision


func _move_spider(driver: Node, spider: PlayerSpider3D, command_script: GDScript) -> bool:
	var start := spider.global_position
	var budget := spider.remaining_movement
	var move = command_script.new()
	for held in [1, 2, 4, 8]:
		move.held = held
		var point: Vector3 = start + move.movement_direction() * 0.4
		if spider.is_on_web(Vector2(point.x, point.y)):
			break
	driver.submit_command(move)
	await get_tree().create_timer(0.2).timeout
	driver.submit_command(command_script.new())
	await get_tree().create_timer(0.1).timeout
	if spider.global_position.distance_to(start) < 0.05 or spider.remaining_movement >= budget:
		_fail("Host movement was not applied through online player commands")
		return false
	return true


func _wait_until(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + (60_000 if _interactive else 12_000)
	while not _done and not predicate.call():
		if Time.get_ticks_msec() > deadline:
			_fail("Timed out waiting for an acknowledged gameplay transition")
			return false
		await get_tree().process_frame
	return not _done


func _pass() -> void:
	_done = true
	_wire_sample("finish")
	var transport := OnlineSession.transport
	print("GAMEPLAY_TRAFFIC: ", _role, " messages=", JSON.stringify(transport.sent_messages),
		" serialized_bytes=", JSON.stringify(transport.sent_bytes))
	print("ONLINE_MATCH_PASS: ", _role)
	_finish.call_deferred()


func _wire_sample(label: String) -> void:
	if _wire_connection == null or not GDSync.is_active():
		return
	var sample := {
		"sent_bytes": _wire_connection.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA),
		"received_bytes": _wire_connection.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA),
		"sent_packets": _wire_connection.pop_statistic(ENetConnection.HOST_TOTAL_SENT_PACKETS),
		"received_packets": _wire_connection.pop_statistic(
			ENetConnection.HOST_TOTAL_RECEIVED_PACKETS),
	}
	for key in sample:
		_wire_totals[key] = _wire_totals.get(key, 0.0) + sample[key]
	print("ENET_TRAFFIC: ", _role, " ", label, " interval=", JSON.stringify(sample),
		" connection_total=", JSON.stringify(_wire_totals))


func _open_menu() -> void:
	_menu = load("res://src/features/ui/main_menu.tscn").instantiate()
	get_tree().root.add_child(_menu)
	get_tree().current_scene = _menu
	_menu.get_node("Center/Menu/PlayButton").pressed.emit()
	_menu.get_node("PlayMenu/OnlineButton").pressed.emit()
	OnlineSession.changed.connect(_observe_lobby)
	if _role == "host":
		OnlineSession.host_lobby()
	else:
		OnlineSession.join_lobby(_code)


func _observe_lobby() -> void:
	if _done:
		return
	if OnlineSession.state == "error":
		if _disconnect_expected:
			_disconnect_expected = false
			_verify_disconnect.call_deferred()
			return
		_fail(OnlineSession.message)
		return
	if OnlineSession.state != "in_lobby":
		return
	if _role == "host" and not _announced and OnlineSession.host_id >= 0:
		_announced = true
		if _scenario in ["barricade", "silk"]:
			OnlineSession.set_match_settings(3, "switchback")
		if _scenario == "turns" or _scenario.begins_with("forest"):
			OnlineSession.set_match_settings(5 if _scenario == "turns" else 1)
		print("ONLINE_LOBBY_READY: ", OnlineSession.code)
	if (OnlineSession.players.size() == 2
			and OnlineSession.host_id >= 0
			and (not _ready_requested or _ready_revision != OnlineSession.match_settings.revision)):
		_ready_requested = true
		_ready_revision = OnlineSession.match_settings.revision
		OnlineSession.set_ready(true)


func _finish() -> void:
	await get_tree().create_timer(0.5).timeout
	OnlineSession.leave_lobby()
	var arena := get_tree().current_scene
	get_tree().current_scene = null
	arena.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(0.2).timeout
	get_tree().quit(0)


func _fail(reason: String) -> void:
	if _done:
		return
	_done = true
	push_error("ONLINE_MATCH_FAIL: " + reason)
	OnlineSession.leave_lobby()
	get_tree().quit.call_deferred(1)


func _configure_pickups(arena: WebMatch3D, shooter: PlayerSpider3D) -> void:
	var web := arena.catch_webs[0]
	if _scenario == "barricade":
		shooter.global_position = web.valid_nodes[0].global_position + Vector3(-0.2, 0.2, 0)
	for team in arena.get_node("MatchManager").teams if _scenario == "pickups" else []:
		for spider in team.spiders:
			spider.webs.clear()
			spider.global_position += Vector3.UP * 50.0
			spider.silk_amount = 0
	arena.wind_event.group_planned.connect(func(_round: int, descriptions: Array) -> void:
		for index in range(descriptions.size()):
			var cover := _scenario == "barricade"
			var contact := shooter.global_position if cover else _catch_center(web, index)
			descriptions[index].entry = ([7, 8, 2] if cover else [2, 1, 2])[index]
			contact = Vector3(100, 100, 0) if index == 2 else contact
			descriptions[index].side = index % 2
			descriptions[index].duration = 1.0
			descriptions[index].path = PackedVector3Array([
				contact + Vector3.BACK * 8.0, contact, contact + Vector3.FORWARD * 6.0]))


func _catch_center(web: Web3D, side: int) -> Vector3:
	var center := Vector3.ZERO
	for index in web.find_faces()[0 if side == 0 else -1]:
		center += web.valid_nodes[index].global_position
	return center / 3.0


func _play_pickups(arena: WebMatch3D, driver: Node) -> void:
	driver.scripted_input = true
	if not await _wait_until(_wind_finished.bind(arena)):
		return
	if not await _wait_until(_two_caught.bind(arena)):
		return
	var actor: PlayerSpider3D = arena.get_node("TeamA").spiders[0]
	var other: PlayerSpider3D = arena.get_node("TeamB").spiders[0]
	var caught := arena.catch_webs[0].get_node("CaughtItems").get_child(0) as CaughtCollectible3D
	if _role == "guest":
		caught.item._area_entered(actor.hurtbox)
		if actor.silk_amount != 0 or not caught.item.visible:
			_fail("Guest pickup callback independently consumed an insect")
			return
	if _role == "host":
		# Allow the guest to assert the pre-pickup authority boundary.
		await get_tree().create_timer(1.0).timeout
		actor.global_position = caught.global_position
		var weapon_catch := arena.catch_webs[0].get_node("CaughtItems").get_child(1) as Node3D
		other.global_position = weapon_catch.global_position
	await _verify_pickups(arena, driver, actor, other)


func _verify_pickups(arena: WebMatch3D, driver: Node,
		actor: PlayerSpider3D, other: PlayerSpider3D) -> void:
	if not await _wait_until(_pickups_applied.bind(arena, actor, other)):
		return
	await get_tree().create_timer(0.8).timeout
	if _role == "host":
		if driver.acknowledged_revision < driver.revision:
			_fail("Pickup results were sent without a matching state digest acknowledgement")
			return
		var counts: Dictionary = OnlineSession.transport.sent_messages
		if counts.get("wind", 0) != 1 or counts.get("wind_contact", 0) != 3:
			_fail("Wind did not produce one group and exactly three contact outcomes")
			return
	await get_tree().create_timer(1.0).timeout
	var idle_counts: Dictionary = OnlineSession.transport.sent_messages.duplicate()
	_wire_sample("before_idle")
	await get_tree().create_timer(1.0).timeout
	_wire_sample("idle_one_second")
	if OnlineSession.transport.sent_messages != idle_counts:
		_fail("Idle presentation generated gameplay traffic")
		return
	print("IDLE_TRAFFIC_PASS: ", _role, " zero gameplay messages during one second")
	await _verify_pickup_recovery(arena, driver, actor, other)


func _two_caught(arena: WebMatch3D) -> bool:
	return arena.catch_webs[0].get_node("CaughtItems").get_child_count() == 2


func _pickups_applied(arena: WebMatch3D, actor: PlayerSpider3D, other: PlayerSpider3D) -> bool:
	return actor.silk_amount == 1 and other.weapons.size() == 3 \
		and arena.catch_webs[0].get_node("CaughtItems").get_child_count() == 0


func _verify_pickup_recovery(arena: WebMatch3D, driver: Node,
		actor: PlayerSpider3D, other: PlayerSpider3D) -> void:
	var transport := OnlineSession.transport
	if _role == "guest":
		for attempt in range(2):
			var snapshots: int = transport.received_messages.get("snapshot", 0)
			var requests: int = transport.sent_messages.get("recover", 0)
			actor.silk_amount = 0
			# A missing event revision must recover through the production receiver.
			for missing in range(5):
				driver.receive(OnlineSession.host_id, "events", {
					"match": OnlineSession.match_config.match,
					"revision": driver.revision + 2, "patch": {}})
			if transport.sent_messages.get("recover", 0) != requests + 1:
				_fail("One missing revision sent duplicate recovery requests")
				return
			if not await _wait_until(_received_count.bind("snapshot", snapshots + 1)):
				return
			if not _pickups_applied(arena, actor, other):
				_fail("Recovery duplicated a consumed item or failed to restore silk")
				return
			await get_tree().create_timer(0.2).timeout
			if transport.received_messages.get("snapshot", 0) != snapshots + 1:
				_fail("One recovery request produced duplicate snapshots")
				return
			var recovered_revision: int = driver.revision
			for stale_revision in [recovered_revision - 1, recovered_revision]:
				driver.receive(OnlineSession.host_id, "snapshot", {
					"match": OnlineSession.match_config.match,
					"revision": stale_revision, "state": {}})
			if OnlineSession.state != "playing" or driver.revision != recovered_revision:
				_fail("An unsolicited or duplicate snapshot rewound recovered state")
				return
			if attempt == 0:
				await get_tree().create_timer(1.2).timeout
	else:
		if not await _wait_until(_received_count.bind("recover", 2)):
			return
		await get_tree().create_timer(0.2).timeout
	_pass()


func _received_count(kind: String, minimum: int) -> bool:
	return OnlineSession.transport.received_messages.get(kind, 0) >= minimum


func _verify_disconnect() -> void:
	if OnlineSession.message not in ["A player disconnected. The online match has ended.",
			"The host left the lobby.", "The host closed the lobby.",
			"Connection lost. Please host or join again."]:
		_fail("Unexpected disconnect error: " + OnlineSession.message)
		return
	if not await _wait_until(_returned_to_menu):
		return
	if OnlineSession.is_match_active() or OnlineSession.replication != null \
			or not OnlineSession.players.is_empty() or get_tree().paused:
		_fail("Disconnect retained match authority, players or a paused tree")
		return
	print("DISCONNECT_PASS: ", _role, " ", OnlineSession.message)
	_pass()


func _returned_to_menu() -> bool:
	return get_tree().current_scene is MainMenu \
		and get_tree().current_scene.get_node("OnlineLobby").visible


func _configure_fire(arena: WebMatch3D, shooter: PlayerSpider3D) -> void:
	var origin := arena.catch_webs[0].valid_nodes[0].global_position - Vector3.RIGHT
	for team in arena.get_node("MatchManager").teams:
		for spider in team.spiders:
			spider.webs.clear()
			spider.global_position = origin + Vector3.UP * 20
	shooter.global_position = origin
	arena.get_node("TeamA").spiders[1].global_position = origin + Vector3.RIGHT * 1.5
	arena.get_node("TeamB").spiders[0].global_position = origin + Vector3.RIGHT * 2.5
	var weapon: Weapon3D = load(
		"res://src/features/collectibles/weapons/weapon_flamethrower.tscn").instantiate()
	arena.add_child(weapon)
	shooter.pick_up(weapon)


func _play_fire(arena: WebMatch3D, driver: Node) -> void:
	driver.scripted_input = true
	var manager: MatchManager = arena.get_node("MatchManager")
	var ally := manager.teams[0].spiders[1]
	var target := manager.teams[1].spiders[0]
	if not await _skip_opening_wind(arena, driver):
		return
	if _role == "host":
		var selection := COMMAND.new()
		selection.selection = 2
		driver.submit_command(selection)
		await get_tree().create_timer(0.1).timeout
		var press := COMMAND.new()
		press.held = 64
		driver.submit_command(press)
		await get_tree().create_timer(0.1).timeout
		driver.submit_command(COMMAND.new())
	var ignited := func() -> bool: return ally.burn_turns == 3 and target.burn_turns == 3
	if not await _wait_until(ignited):
		return
	if arena.catch_webs[0].burning_nodes.is_empty():
		_fail("Own anchor ignition did not replicate")
		return
	if manager.teams[0].spiders[0].weapons.size() != 2 \
			or manager.teams[0].spiders[0].n_remaining_actions != 0:
		_fail("Flamethrower did not consume one pickup and one action")
		return
	if _role == "host":
		await get_tree().create_timer(0.8).timeout
		var insect: Collectible3D = load(
			"res://src/features/collectibles/insects/windborne_insect.tscn").instantiate()
		insect.collectible = load("res://src/features/collectibles/insects/health_beetle.tres")
		arena.add_child(insect)
		ally.pick_up(insect)
		insect.queue_free()
		target.health = 0.25
		for index in range(1, manager.teams[1].spiders.size()):
			manager.teams[1].spiders[index].take_damage(1.0)
		while not manager.finished and not _done:
			if manager.waiting_for_wind:
				arena.wind_event.skip_to_end()
			var active := manager.teams[manager.active_team_idx].get_active_spider()
			if active != null:
				active.n_remaining_actions = 0
			await get_tree().create_timer(0.08).timeout
	if not await _wait_until(func() -> bool: return manager.finished):
		return
	await _verify_fire_result(arena, driver, ally)


func _verify_fire_result(arena: WebMatch3D, driver: Node, ally: PlayerSpider3D) -> void:
	var manager: MatchManager = arena.get_node("MatchManager")
	var result := arena.get_node("GameOverMenu")
	var expected := "Victory!" if _role == "host" else "Defeat"
	if manager.winner_team != 0 or not result.visible or ally.burn_turns != 0 \
			or result.get_node("Backdrop/Center/Menu/Title").text != expected:
		_fail("Burn victory, cure or personalized result did not agree")
		return
	if driver.submit_command(COMMAND.new()):
		_fail("Finished match accepted a player command")
		return
	if _scenario == "fire-leave":
		if _role == "guest":
			result.get_node("Backdrop/Center/Menu/MainMenuButton").pressed.emit()
	elif _role == "host":
		if not await _wait_until(_outcomes_acknowledged.bind(driver)):
			return
		OnlineSession.return_to_lobby()
	else:
		# The host's return must also work when a guest missed the final state patch.
		manager.finished = false
		driver.receive(OnlineSession.host_id, "return_lobby", {
			"match": OnlineSession.match_config.match})
	var returned := func() -> bool: return get_tree().current_scene is MainMenu
	if not await _wait_until(returned):
		return
	var expected_state := "idle" if _scenario == "fire-leave" and _role == "guest" else "in_lobby"
	if OnlineSession.state != expected_state or not OnlineSession.ready_players.values().all(
			func(value: bool) -> bool: return not value):
		_fail("Returning to lobby lost the room or retained readiness")
		return
	_pass()


func _play_crawler(arena: WebMatch3D, driver: Node) -> void:
	var manager: MatchManager = arena.get_node("MatchManager")
	if not await _skip_opening_wind(arena, driver):
		return
	if _role == "host":
		for spider in manager.teams[0].spiders:
			manager.refresh_hud()
			arena.hud.get_node("Dock/Pass").pressed.emit()
			await get_tree().create_timer(0.15).timeout
	if not await _wait_until(func() -> bool: return manager.active_team_idx == 1):
		return
	if _role == "guest":
		await _wait_until(func() -> bool: return manager.teams[1].spiders[0].weapons.size() == 3)
		manager.refresh_hud()
		arena.hud.toggle_inventory()
		arena.hud.get_node("Bag/Grid").get_child(0).pressed.emit()
		await get_tree().create_timer(0.15).timeout
		await _press_and_release(driver)
	if not await _wait_until(func() -> bool: return driver._projectiles.triggerable_shot() != null):
		return
	var start := Time.get_ticks_msec()
	await get_tree().create_timer(0.25).timeout
	var trigger := COMMAND.new()
	trigger.held = 64
	if (driver._projectiles.triggerable_shot() == null
			or driver.submit_command(trigger) != (_role == "guest")):
		_fail("Crawler control must belong to the guest shooter")
		return
	if not await _wait_until(_no_projectile):
		return
	if Time.get_ticks_msec() - start > 3500:
		_fail("Guest detonation failed to beat the automatic fuse")
		return
	_pass()


func _configure_forest(arena: WebMatch3D, shooter: PlayerSpider3D) -> void:
	var crawler := _scenario == "forest-crawler"
	var target: PlayerSpider3D = arena.get_node("TeamB").spiders[0] if crawler else shooter
	target.global_position = _catch_center(arena.catch_webs[0], int(crawler))
	arena.wind_event.group_planned.connect(func(_round: int, drops: Array) -> void:
		var p := target.global_position
		drops[0].entry = 15 if crawler else 9
		drops[0].path = PackedVector3Array([p + Vector3.BACK * 8, p, p + Vector3.FORWARD]))


func _play_forest(arena: WebMatch3D, driver: Node) -> void:
	var spider: PlayerSpider3D = arena.get_node("TeamA").spiders[0]
	if not await _skip_opening_wind(arena, driver):
		return
	var equipped := func(): return spider.weapons.size() == 3
	if not await _wait_until(equipped) or spider.weapons[2].get_meta("forest", -1) != 0:
		_fail("Wrong wind weapon")
		return
	if _role == "host":
		arena.get_node("MatchManager").refresh_hud()
		arena.hud.toggle_inventory()
		arena.hud.get_node("Bag/Grid").get_child(0).pressed.emit()
		await get_tree().create_timer(0.15).timeout
		await _press_and_release(driver)
	if not await _wait_until(func(): return spider.weapons.size() == 2 and _no_projectile()):
		return
	if _role == "host" and not await _wait_until(_outcomes_acknowledged.bind(driver)):
		return
	_pass()


func _configure_guided(arena: WebMatch3D) -> void:
	var manager: MatchManager = arena.get_node("MatchManager")
	for index in range(manager.teams.size()):
		for actor_index in range(manager.teams[index].spiders.size()):
			var actor := manager.teams[index].spiders[actor_index]
			actor.webs.clear()
			actor.global_position = Vector3(index * 100 + actor_index * 20, 400, 0)
		var weapon: Weapon3D = load(
			"res://src/features/collectibles/weapons/weapon_guided_launcher.tscn").instantiate()
		arena.add_child(weapon)
		manager.teams[index].spiders[0].pick_up(weapon)


func _play_guided(arena: WebMatch3D, driver: Node) -> void:
	driver.scripted_input = true
	var pilot_role := _scenario.trim_prefix("guided-")
	var team_index := 0 if pilot_role == "host" else 1
	var manager: MatchManager = arena.get_node("MatchManager")
	if not await _skip_opening_wind(arena, driver):
		return
	if pilot_role == "guest" and _role == "host":
		for index in range(manager.teams[0].spiders.size()):
			await _press_and_release(driver)
			await get_tree().create_timer(0.15).timeout
	if not await _wait_until(func() -> bool: return manager.active_team_idx == team_index):
		return
	var actor := manager.teams[team_index].spiders[0]
	if _role == pilot_role:
		var select := COMMAND.new()
		select.selection = 2
		driver.submit_command(select)
		await get_tree().create_timer(0.15).timeout
		await _press_and_release(driver)
	var launched := func() -> bool: return _has_projectile() and actor.n_remaining_actions == 0
	if not await _wait_until(launched):
		return
	await _exercise_guided(arena, driver, actor, pilot_role)


func _press_and_release(driver: Node) -> void:
	var press := COMMAND.new()
	press.held = 64
	driver.submit_command(press)
	await get_tree().create_timer(0.08).timeout
	driver.submit_command(COMMAND.new())


func _exercise_guided(arena: WebMatch3D, driver: Node,
		actor: PlayerSpider3D, pilot_role: String) -> void:
	var point := actor.global_position
	var turn: int = driver.turn_id
	if _role == pilot_role:
		var steer := COMMAND.new()
		steer.held = 16
		driver.submit_command(steer)
	else:
		if driver.submit_command(COMMAND.new()):
			_fail("The other player could submit guidance during the pilot's turn")
			return
	if not await _wait_until(_guided_steering.bind(1)):
		return
	await get_tree().create_timer(0.25).timeout
	if actor.global_position.distance_to(point) > 0.001 or driver.turn_id != turn:
		_fail("Guidance moved the spider or handed over its turn")
		return
	if _role == pilot_role and not await _reject_guidance_actions(driver, actor):
		return
	if not await _wait_until(_guided_steering.bind(0)):
		return
	await _finish_guided(arena, driver, actor, point)


func _finish_guided(arena: WebMatch3D, driver: Node, actor: PlayerSpider3D,
		point: Vector3) -> void:
	var transport := OnlineSession.transport
	var counts: Dictionary = transport.sent_messages if _role == "host" \
		else transport.received_messages
	var before: int = counts.get("projectile", 0)
	await get_tree().create_timer(0.25).timeout
	if counts.get("projectile", 0) != before:
		_fail("Holding neutral guidance streamed projectile updates")
		return
	if _role == "guest" and not await _recover_guided(driver):
		return
	if not await _wait_until(_no_projectile):
		return
	var manager: MatchManager = arena.get_node("MatchManager")
	var next := func() -> bool: return manager.teams[manager.active_team_idx].active_spider_idx == 1
	if not await _wait_until(next):
		return
	if actor.global_position.distance_to(point) > 0.001 or not is_equal_approx(actor.health, 1.0):
		_fail("Piloting moved or damaged the waiting spider")
		return
	if _role == "host" and not await _wait_until(_outcomes_acknowledged.bind(driver)):
		return
	print("GUIDED ONLINE PASS: ", _role, " ", _scenario)
	_pass()


func _recover_guided(driver: Node) -> bool:
	var snapshots: int = OnlineSession.transport.received_messages.get("snapshot", 0)
	driver.receive(OnlineSession.host_id, "events", {"match": OnlineSession.match_config.match,
		"revision": driver.revision + 2, "patch": {}})
	if not await _wait_until(_received_count.bind("snapshot", snapshots + 1)):
		return false
	if not _has_projectile():
		_fail("Recovery lost the rocket during flight")
		return false
	return true


func _reject_guidance_actions(driver: Node, actor: PlayerSpider3D) -> bool:
	var results: Array[Dictionary] = []
	driver.command_result.connect(func(value: Dictionary) -> void: results.append(value))
	var cheat := COMMAND.new()
	cheat.held = 17
	driver.submit_command(cheat)
	var rejected := func() -> bool: return results.any(func(value: Dictionary) -> bool:
		return value.reason == "Only steering is available during guided flight")
	if not await _wait_until(rejected):
		return false
	var late_stop := COMMAND.new()
	late_stop.final_aim = actor.aim_angle
	driver.submit_command(late_stop)
	if not await _wait_until(func() -> bool: return results.size() >= 2):
		return false
	# A normal aim-release can arrive after the host has already launched.
	driver._poll_input(0.0)
	return true


func _guided_steering(value: int) -> bool:
	for rocket in get_tree().get_nodes_in_group("guided_rockets"):
		if rocket.get("steering") == value:
			return true
	return false
