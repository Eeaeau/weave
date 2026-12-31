class_name MatchHud
extends CanvasLayer
## Route mouse actions through the same actor and network authority as key presses.

const FOREST := preload("res://src/game/forest_trial.gd")
const INK := Color("23212a")
const CREAM := Color("fff1d4")
const GOLD := Color("ffce76")
const MINT := Color("88dac4")

var show_hints := true
var wind_waiting := false
var _actor: PlayerSpider3D
var _team := ""
var _number := 0
var _selected := -1
var _items: Array[Weapon3D] = []
var _tiles: Array[Button] = []
var _manager: MatchManager
var _pause: CanvasLayer
var _keys := {}

@onready var rocket_fuel: PanelContainer = $RocketFuel
@onready var fuel_bar: ProgressBar = $RocketFuel/Content/Bar
@onready var fuel_label: Label = $RocketFuel/Content/Label
@onready var status: Label = $Tips/Status
@onready var _bag: Panel = $Bag
@onready var _dock: Panel = $Dock
@onready var _build: Panel = $Build
@onready var _buttons := [$Dock/Bag, $Dock/Pass, $Dock/Strand, $Dock/Cover]


func _ready() -> void:
	_manager = get_node_or_null("../MatchManager")
	_pause = get_node_or_null("../PauseMenu")
	_style()
	$Dock/Bag.pressed.connect(toggle_inventory)
	$Bag/Close.pressed.connect(close_inventory)
	$Dock/Strand.pressed.connect(_intent.bind(PlayerCommand.Intent.STRAND))
	$Dock/Cover.pressed.connect(_intent.bind(PlayerCommand.Intent.COVER))
	$Dock/Pass.pressed.connect(_intent.bind(PlayerCommand.Intent.PASS))
	$Dock/Pass.tooltip_text = "End this spider’s action and move to the next spider."
	$Dock/Bag.tooltip_text = "Right-click anywhere to open your weapons."
	$Build/Confirm.pressed.connect(_intent.bind(PlayerCommand.Intent.BUILD))
	$Build/Next.pressed.connect(_cycle.bind(1))
	$Build/Previous.pressed.connect(_cycle.bind(-1))
	$Build/Cancel.pressed.connect(_choose.bind(0))
	if _pause:
		_pause.visibility_changed.connect(_refresh_keys)
	_refresh_keys()
	_dock.hide()
	_update_status()


func _process(_delta: float) -> void:
	var rocket := get_tree().get_first_node_in_group("guided_rockets") as GuidedRocket3D
	rocket_fuel.visible = rocket != null and not rocket.freeze
	if rocket_fuel.visible:
		var remaining := maxf(0.0, rocket.flight_limit - rocket.flight_age)
		fuel_bar.max_value = rocket.flight_limit
		fuel_bar.value = remaining
		fuel_label.text = "Flight time    %.1f s" % remaining
	var acting := _can_act()
	if not acting and inventory_open():
		close_inventory()
	_dock.visible = is_instance_valid(_actor) and not wind_waiting and not _manager.finished
	_build.visible = acting and _selected == 1 and not inventory_open()
	for button in _buttons:
		button.disabled = not acting or inventory_open()
	_update_status()


func _input(event: InputEvent) -> void:
	if event.is_echo() or not _can_act():
		return
	var right: bool = event is InputEventMouseButton and event.pressed \
		and event.button_index == MOUSE_BUTTON_RIGHT
	if event.is_action_pressed("inventory") or right:
		toggle_inventory()
	elif event.is_action_pressed("pass_spider") and not inventory_open():
		_intent(PlayerCommand.Intent.PASS)
	elif inventory_open() and _inventory_shortcut(event):
		close_inventory()
	elif inventory_open() and (event.is_action_pressed("ui_cancel")
			or event.is_action_pressed("cancel_silk_build")
			or (event is InputEventMouseButton and event.pressed
				and not _bag.get_global_rect().has_point(event.position))):
		close_inventory()
	else:
		return
	get_viewport().set_input_as_handled()


func _inventory_shortcut(event: InputEvent) -> bool:
	# Closing lets the normal input path handle the selected key exactly once.
	for index in mini(_items.size(), 5):
		if event.is_action_pressed("select_%d" % (index + 1)):
			return true
	return false


func _can_act() -> bool:
	if (not is_instance_valid(_actor) or not _actor.is_active or _actor.is_dead()
			or _actor.n_remaining_actions < 1 or wind_waiting or not _manager
			or _manager.finished or (_pause and _pause.visible) or _manager.has_pending_attacks()):
		return false
	if not _actor.network_controlled:
		return true
	var session := get_node("/root/OnlineSession")
	return session.state == "playing" and is_instance_valid(session.replication) \
		and session.replication.active_owner_id == get_node("/root/GDSync").get_client_id()


func _send(command: PlayerCommand) -> void:
	if not _can_act() or Input.is_action_pressed("action"):
		return
	if _actor.network_controlled:
		get_node("/root/OnlineSession").replication.submit_command(command)
	else:
		_actor.simulate(0.0, command)
		_manager.refresh_hud()


func _intent(value: PlayerCommand.Intent) -> void:
	var command := PlayerCommand.new()
	command.intent = value
	_send(command)


func _cycle(direction: int) -> void:
	var command := PlayerCommand.new()
	command.cycle = direction
	_send(command)


func _choose(index: int) -> void:
	if not _can_act() or index >= _actor.weapons.size() or Input.is_action_pressed("action"):
		return
	close_inventory()
	var command := PlayerCommand.new()
	command.selection = index
	_send(command)


func inventory_open() -> bool:
	return is_node_ready() and _bag.visible


func toggle_inventory() -> void:
	if inventory_open():
		close_inventory()
	elif _can_act() and not Input.is_action_pressed("action"):
		_actor.browsing_inventory = true
		_fill_inventory()
		_bag.show()


func close_inventory() -> void:
	if inventory_open() and is_instance_valid(_actor) and Input.is_action_pressed("action"):
		_actor.ignore_inventory_release = true
	_bag.hide()
	if is_instance_valid(_actor):
		_actor.browsing_inventory = false


func set_actor(actor: PlayerSpider3D, index: int) -> void:
	if actor != _actor:
		close_inventory()
		_actor = actor
		_selected = -1
		_items.clear()
	_number = index + 1
	$Dock/Team.text = "%s   ·   Spider %d" % [_team, _number]


func set_show_hints(enabled: bool) -> void:
	show_hints = enabled
	_update_status()


func set_wind_waiting(waiting: bool) -> void:
	wind_waiting = waiting
	_update_status()


func _refresh_keys() -> void:
	for action in ["inventory", "pass_spider", "select_2", "action", "skip_wind",
			"cycle_silk_target_next", "cancel_silk_build", "aim_left", "aim_right",
			"select_3", "select_4", "select_5", "move_up", "move_left", "move_down", "move_right"]:
		_keys[action] = ""
		for event in InputMap.action_get_events(action):
			if event is InputEventKey:
				var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
				_keys[action] = OS.get_keycode_string(code)
				break
	$Dock/Pass.text = "Pass spider\n[ " + _keys.pass_spider + " ]"
	$Dock/Strand.text = "Strand  [" + _keys.select_2 + "]\n1 silk"
	$Dock/Cover.text = "Barricade\n2 silk"
	$Build/Cancel.text = "Cancel  " + _keys.cancel_silk_build


func _update_status() -> void:
	if not is_node_ready():
		return
	$Tips.visible = (show_hints or _selected == 1 or wind_waiting) \
		and not inventory_open() and (not _manager or not _manager.finished)
	var title := "Move   ·   %s%s%s%s" % [
		_keys.move_up, _keys.move_left, _keys.move_down, _keys.move_right]
	var hint := "Right-click for weapons   ·   %s or %s to pass this spider" % [
		_keys.pass_spider, _keys.action]
	if wind_waiting:
		title = "Wind incoming"
		hint = _keys.skip_wind + "   Skip wind"
	elif rocket_fuel.visible:
		title = "Guided flight"
		hint = _keys.aim_left + " / " + _keys.aim_right + "   Steer"
	elif _manager and _manager.has_pending_attacks():
		title = "Action in progress"
		hint = "Waiting for the shot to land."
		var shot := get_tree().get_first_node_in_group("camera_focus_projectiles")
		if shot and shot.scene_file_path.ends_with("/caterpillar.tscn"):
			hint = _keys.action + "   Detonate the caterpillar"
	elif is_instance_valid(_actor) and _actor.network_controlled and not _can_act():
		title = _team
		hint = "Waiting for the other player."
	elif _selected == 1:
		var tool := _actor.silk_builder
		title = "Side cover   ·   2 silk" if tool.cover_mode else "Build a strand   ·   1 silk"
		if tool.is_bridge_selected():
			title = "Connect webs   ·   1 silk"
		hint = _build_hint(tool)
	elif _selected >= 2 and _selected < _items.size() and is_instance_valid(_items[_selected]):
		title = _item_name(_items[_selected])
		hint = "%s / %s aim   ·   Hold %s, release to fire" % [
			_keys.aim_left, _keys.aim_right, _keys.action]
	$Tips/Title.text = title
	status.text = hint


func _build_hint(tool: SilkBuildAction3D) -> String:
	var enough := _actor.silk_amount >= (2 if tool.cover_mode else 1)
	var target := not tool.cover_edge.is_empty() if tool.cover_mode \
		else not tool.silk_target_indices.is_empty()
	$Build/Confirm.disabled = not enough or not target
	$Build/Confirm.text = ("Weave  " if tool.cover_mode else "Build  ") + _keys.action
	if tool.is_bridge_selected():
		$Build/Confirm.text = "Bridge  " + _keys.action
	$Build/Previous.disabled = not target
	$Build/Next.disabled = not target
	if not enough:
		return "Collect a silk moth to refill your silk."
	if not target:
		if tool.cover_mode:
			return "Build an upright or steep strand first."
		if not tool._source_marker.visible:
			return "No open connections on this web."
		return "Move to the gold ring, then choose where to attach the strand."
	return "%s cycle %s   ·   %s build   ·   %s cancel" % [_keys.cycle_silk_target_next,
		"side strands" if tool.cover_mode else "anchors", _keys.action, _keys.cancel_silk_build]


func update_energy(energy: float) -> void:
	$Dock/Energy.value = energy


func update_team_label(text: String) -> void:
	_team = text.replace("Team", "Team ")


func update_actions_remaining(n: int) -> void:
	$Dock/Action.text = "READY   ·   1 ACTION" if n > 0 else "ACTION USED"


func update_silk(amount: int, capacity: int) -> void:
	$Dock/Thread.max_value = capacity
	$Dock/Thread.value = amount
	$Dock/Silk.text = "Silk  %d/%d" % [amount, capacity]


func update_weapon(weapons: Array[Weapon3D], selected_weapon_idx: int) -> void:
	var changed := _items != weapons or _selected != selected_weapon_idx
	if changed:
		_items = weapons.duplicate()
		_selected = selected_weapon_idx
		var count := weapons.size() - 2
		var suffix := "weapon" if count == 1 else "weapons"
		$Dock/Bag.text = "Inventory  [%s]\n%d %s" % [_keys.inventory, count, suffix]
		var weapon := weapons[_selected]
		weapon.show_icon($Dock/Equipped)
		$Dock/Held.text = "Move / pass" if _selected == 0 else _item_name(weapon)
		if inventory_open():
			_fill_inventory()
	if _selected == 1 and is_instance_valid(_actor):
		$Dock/Held.text = "Barricade" if _actor.silk_builder.cover_mode else "Strand"


func _item_name(weapon: Weapon3D) -> String:
	if weapon.has_meta("forest"):
		return FOREST.WEAPONS[weapon.get_meta("forest")]
	if weapon.collectible and not weapon.collectible.display_name.is_empty():
		return weapon.collectible.display_name.replace("Guided Rocket Launcher", "Guided Launcher")
	return str(weapon.name).trim_prefix("Weapon").capitalize()


func _describe(index: int) -> void:
	if index >= _items.size() or not is_instance_valid(_items[index]):
		return
	var item := _items[index]
	var hint := "Hold the action key to charge. Release to fire."
	if item.has_meta("forest"):
		hint = FOREST.HINTS[item.get_meta("forest")]
	elif item.collectible:
		hint = item.collectible.description
	$Bag/Info.text = _item_name(item) + "   ·   " + hint


func _fill_inventory() -> void:
	for child in $Bag/Grid.get_children():
		$Bag/Grid.remove_child(child)
		child.queue_free()
	_tiles.clear()
	var count := _items.size() - 2
	var rows := ceili(count / 4.0)
	var height := 138 + rows * 109
	_bag.offset_top = -height * 0.5
	_bag.offset_bottom = height * 0.5
	$Bag/Grid.size.y = rows * 109
	$Bag/Info.position.y = height - 72
	$Bag/Title.text = "Spider %d    ·    Inventory     %d of %d" % [
		_number, count, PlayerSpider3D.INVENTORY_LIMIT - 2]
	$Bag/Info.text = "Click a weapon to equip it. Right-click or Esc to close."
	if count == 0:
		$Bag/Info.text = "No weapons yet. Move over an item caught in your web to collect it."
	for index in range(2, _items.size()):
		_add_tile(index)


func _add_tile(index: int) -> void:
	var item := _items[index]
	var tile := Button.new()
	tile.custom_minimum_size = Vector2(160, 101)
	tile.focus_mode = Control.FOCUS_NONE
	tile.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tile.add_theme_stylebox_override("normal", _box(GOLD if index == _selected else CREAM))
	tile.add_theme_stylebox_override("hover", _box(MINT))
	tile.pressed.connect(_choose.bind(index))
	tile.mouse_entered.connect(_describe.bind(index))
	$Bag/Grid.add_child(tile)
	_tiles.append(tile)
	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.position = Vector2(49, 3)
	icon.size = Vector2(62, 62)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(icon)
	item.show_icon(icon)
	var label := Label.new()
	label.position = Vector2(3, 61)
	label.size = Vector2(154, 38)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", INK)
	label.add_theme_font_size_override("font_size", 14)
	label.text = _item_name(item)
	tile.add_child(label)
	if index < 5:
		var key := Label.new()
		key.text = _keys["select_%d" % (index + 1)]
		key.position = Vector2(10, 5)
		key.add_theme_color_override("font_color", INK)
		tile.add_child(key)


func _box(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(12)
	return box


func _style() -> void:
	var panel := _box(Color("24222af5"))
	panel.border_color = Color("705c4c")
	panel.set_border_width_all(1)
	panel.shadow_color = Color("140e1040")
	panel.shadow_size = 6
	for control in [_dock, _bag, _build, $Tips, rocket_fuel]:
		control.add_theme_stylebox_override("panel", panel)
	for button in [$Dock/Bag, $Dock/Strand, $Dock/Cover, $Dock/Pass, $Build/Previous,
			$Build/Next, $Build/Confirm, $Build/Cancel, $Bag/Close]:
		var color := MINT if button in [$Dock/Strand, $Dock/Cover] else GOLD
		if button in [$Dock/Pass, $Build/Cancel, $Bag/Close]:
			color = Color("ead7c5")
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_stylebox_override("normal", _box(color))
		button.add_theme_stylebox_override("hover", _box(color.lightened(0.3)))
		button.add_theme_stylebox_override("pressed", _box(color.darkened(0.16)))
		button.add_theme_stylebox_override("disabled", _box(Color("49454c")))
		for state in ["font_color", "font_hover_color", "font_pressed_color"]:
			button.add_theme_color_override(state, INK)
	for bar in [$Dock/Thread, $Dock/Energy, fuel_bar]:
		bar.add_theme_stylebox_override("background", _box(Color("514c52")))
		bar.add_theme_stylebox_override("fill", _box(MINT if bar == $Dock/Thread else GOLD))
