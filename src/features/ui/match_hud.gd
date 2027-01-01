class_name MatchHud
extends CanvasLayer
## Keep match controls at the screen edges and show only relevant shortcuts.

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
var touch_enabled := false
var _touch: Control

@onready var rocket_fuel: PanelContainer = $RocketFuel
@onready var fuel_bar: ProgressBar = $RocketFuel/Content/Bar
@onready var fuel_label: Label = $RocketFuel/Content/Label
@onready var status: Label = $Tips/Status
@onready var _bag: Panel = $Bag
@onready var _dock: Control = $Dock
@onready var _build: Panel = $Build
@onready var _tools: Panel = $Dock/Tools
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
	var picker := preload("res://src/features/ui/reinforcement_picker.gd").new()
	_build.add_child(picker)
	picker.pressed.connect(_intent.bind(PlayerCommand.Intent.MATERIAL))
	$Build/Toggle.pressed.connect(_toggle_build)
	$Dock/Pass.tooltip_text = "End this spider’s action and move to the next spider."
	$Dock/Bag.tooltip_text = "Right-click anywhere to open your weapons."
	$Build/Confirm.pressed.connect(_intent.bind(PlayerCommand.Intent.BUILD))
	$Build/Next.pressed.connect(_cycle.bind(1))
	$Build/Previous.pressed.connect(_cycle.bind(-1))
	$Build/Cancel.pressed.connect(_choose.bind(0))
	if _pause:
		_pause.visibility_changed.connect(_refresh_keys)
		_touch = preload("res://src/features/ui/touch_controls.gd").new()
		add_child(_touch)
		var settings := _pause.get_node("SettingsMenu") as SettingsMenu
		settings.ready.connect(func() -> void:
			settings.touch_controls.toggled.connect(_set_touch)
			_set_touch(settings.touch_controls.button_pressed))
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
	_dock.visible = is_instance_valid(_actor) and not wind_waiting and not _manager.finished \
		and not inventory_open() and not _manager.has_pending_attacks()
	_build.visible = acting and _selected == 1 and not inventory_open()
	_tools.visible = acting and not _build.visible
	for button in _buttons:
		button.visible = _tools.visible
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
	return owns_turn()


func owns_turn() -> bool:
	if not is_instance_valid(_actor):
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


func _toggle_build() -> void:
	_intent(PlayerCommand.Intent.STRAND if _actor.silk_builder.cover_mode
		else PlayerCommand.Intent.COVER)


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
		_focus_tile()


func _focus_tile() -> void:
	if not _tiles.is_empty():
		_tiles[maxi(0, _selected - 2)].grab_focus()


func close_inventory() -> void:
	if inventory_open() and is_instance_valid(_actor) and Input.is_action_pressed("action"):
		_actor.ignore_inventory_release = true
	_bag.hide()
	if is_instance_valid(_actor):
		_actor.browsing_inventory = false


func set_actor(actor: PlayerSpider3D, index: int) -> void:
	if actor != _actor:
		if _touch:
			_touch.release_all()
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


func _set_touch(enabled: bool) -> void:
	touch_enabled = enabled
	_touch.set_enabled(enabled)
	_refresh_keys()


func _refresh_keys() -> void:
	for action in ["inventory", "pass_spider", "select_2", "action", "skip_wind",
			"cycle_silk_target_previous", "cycle_silk_target_next",
			"cancel_silk_build", "aim_left", "aim_right",
			"select_3", "select_4", "select_5"]:
		_keys[action] = ""
		for event in InputMap.action_get_events(action):
			if event is InputEventKey:
				var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
				_keys[action] = OS.get_keycode_string(code)
				break
	$Bag/Keys.visible = not touch_enabled
	if touch_enabled:
		$Dock/Pass.text = "Pass"
		$Dock/Strand.text = "Strand"
		$Dock/Cover.text = "Reinforce"
		$Dock/Bag.text = "Inventory"
		$Build/Cancel.text = "Cancel"
		$Build/Previous.text = "Prev"
		$Build/Next.text = "Next"
		return
	$Dock/Pass.text = "[%s] Pass" % _keys.pass_spider
	$Dock/Strand.text = "[%s] Strand" % _keys.select_2
	$Dock/Cover.text = "Reinforce"
	$Dock/Bag.text = "[%s] Inventory" % _keys.inventory
	$Build/Cancel.text = "[%s] Cancel" % _keys.cancel_silk_build
	$Build/Previous.text = "%s  ‹" % _keys.cycle_silk_target_previous
	$Build/Next.text = "›  %s" % _keys.cycle_silk_target_next


func _update_status() -> void:
	if not is_node_ready():
		return
	var hint := ""
	if wind_waiting:
		hint = "[%s] Skip wind" % _keys.skip_wind
	elif rocket_fuel.visible:
		hint = "%s / %s   Steer    [%s] Detonate" % [_keys.aim_left, _keys.aim_right, _keys.action]
	elif _manager and _manager.has_pending_attacks():
		var shot := get_tree().get_first_node_in_group("camera_focus_projectiles")
		if shot is Projectile3D and shot.can_trigger():
			hint = "[%s] Trigger impact" % _keys.action
	elif is_instance_valid(_actor) and _actor.network_controlled and not _can_act():
		hint = "Other player’s turn"
	elif _selected == 1:
		hint = _build_hint(_actor.silk_builder)
	elif _selected >= 2 and _selected < _items.size() and is_instance_valid(_items[_selected]):
		hint = _item_name(_items[_selected])
		if show_hints and touch_enabled:
			hint += "   Hold to charge, release to fire"
		elif show_hints:
			hint += "   ·   %s/%s aim   ·   Hold %s" % [
				_keys.aim_left, _keys.aim_right, _keys.action]
	if touch_enabled:
		if wind_waiting or rocket_fuel.visible or (_manager and _manager.has_pending_attacks()):
			hint = ""
	status.text = hint
	$Tips.visible = not hint.is_empty() and not inventory_open() \
		and (not _manager or not _manager.finished)
	if $Tips.visible:
		var width := status.get_minimum_size().x + 24
		$Tips.offset_left = -14 - width
		$Tips.offset_top = -88 if _dock.visible else -45
		$Tips.offset_bottom = $Tips.offset_top + 30
		status.size.x = width - 20


func _build_hint(tool: SilkBuildAction3D) -> String:
	$Build/Material.refresh(tool, _actor.debris)
	var enough := _actor.silk_amount >= 1
	var missing: bool = tool.cover_mode and _actor.debris[tool.material_index] < 1
	var target := not tool.cover_edge.is_empty() if tool.cover_mode \
		else not tool.silk_target_indices.is_empty()
	var action := "Weave" if tool.cover_mode else "Build"
	if tool.is_bridge_selected():
		action = "Bridge"
	var mode := "Strand" if tool.cover_mode else "Cover"
	$Build/Toggle.text = mode if touch_enabled else "[%s] %s" % [_keys.select_2, mode]
	$Build/Confirm.disabled = missing or not enough or not target
	$Build/Confirm.text = action if touch_enabled else "[%s] %s" % [_keys.action, action]
	var can_cycle := tool.nearby_edges().size() > 1 if tool.cover_mode else target
	$Build/Previous.disabled = not can_cycle
	$Build/Next.disabled = not can_cycle
	if not enough:
		return "Collect a silk moth to refill silk"
	if not target:
		if tool.cover_mode:
			return "Move onto an unreinforced strand"
		return "Move to the gold ring" if tool._source_marker.visible else "No open connections"
	if tool.cover_mode:
		if missing:
			return "Collect debris or switch material"
		var material := "Leaf   ·   2 hits" if tool.material_index == 0 else "Twig   ·   3 hits"
		return material + "   ·   1 silk"
	return "Connect webs   ·   1 silk" if action == "Bridge" else "Strand   ·   1 silk"


func update_energy(energy: float) -> void:
	$Dock/Energy.value = energy


func update_team_label(text: String) -> void:
	_team = text.replace("Team", "Team ")


func update_actions_remaining(n: int) -> void:
	$Dock/Team.modulate = Color.WHITE if n > 0 else Color.LIGHT_GRAY


func update_silk(amount: int, capacity: int) -> void:
	$Dock/Thread.max_value = capacity
	$Dock/Thread.value = amount
	$Dock/Silk.text = "Silk  %d/%d" % [amount, capacity]


func update_weapon(weapons: Array[Weapon3D], selected_weapon_idx: int) -> void:
	var changed := _items != weapons or _selected != selected_weapon_idx
	if changed:
		_items = weapons.duplicate()
		_selected = selected_weapon_idx
		if inventory_open():
			_fill_inventory()
			_focus_tile()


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
		if touch_enabled:
			hint = hint.replace("Space again", "Burst").replace("aim keys", "aim buttons")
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
	$Bag/Title.text = "Inventory   %d/%d" % [count, PlayerSpider3D.INVENTORY_LIMIT - 2]
	$Bag/Info.text = "Arrow keys to browse   ·   Enter to equip   ·   Esc to close"
	if touch_enabled:
		$Bag/Info.text = "Tap a weapon to equip it."
	if count == 0:
		$Bag/Info.text = "No weapons yet. Move over an item caught in the web to collect it."
	for index in range(2, _items.size()):
		_add_tile(index)


func _add_tile(index: int) -> void:
	var item := _items[index]
	var tile := Button.new()
	tile.custom_minimum_size = Vector2(160, 101)
	tile.focus_mode = Control.FOCUS_ALL
	tile.focus_entered.connect(_describe.bind(index))
	tile.add_theme_stylebox_override("focus", _box(MINT))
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
	if index < 5 and not touch_enabled:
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
	for control in [_bag, rocket_fuel]:
		control.add_theme_stylebox_override("panel", panel)
	var strip := _box(Color("201d26dc"))
	strip.set_corner_radius_all(8)
	for control in [$Dock/Vitals, $Dock/Tools, _build, $Tips]:
		control.add_theme_stylebox_override("panel", strip)
	var empty := StyleBoxEmpty.new()
	for button in _buttons + [$Build/Previous, $Build/Next, $Build/Confirm,
			$Build/Cancel, $Build/Toggle, $Bag/Close]:
		var color := CREAM
		if button in [$Dock/Bag, $Build/Confirm]:
			color = GOLD
		elif button in [$Dock/Strand, $Dock/Cover, $Build/Toggle]:
			color = MINT
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_stylebox_override("normal", empty)
		button.add_theme_stylebox_override("hover", _box(Color("ffffff22")))
		button.add_theme_stylebox_override("pressed", _box(Color("ffffff40")))
		button.add_theme_color_override("font_color", color)
		button.add_theme_color_override("font_disabled_color", Color("aaa5aa"))
	for bar in [$Dock/Thread, $Dock/Energy, fuel_bar]:
		bar.add_theme_stylebox_override("background", _box(Color("514c52")))
		bar.add_theme_stylebox_override("fill", _box(MINT if bar == $Dock/Thread else GOLD))
