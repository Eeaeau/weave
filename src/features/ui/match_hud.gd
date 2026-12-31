class_name MatchHud
extends CanvasLayer
## Shows match resources and optional control hints.

var show_hints := true
var wind_waiting := false
var _guiding_rocket := false
var _silk_hint := ""

@onready var rocket_fuel: PanelContainer = $RocketFuel
@onready var fuel_bar: ProgressBar = $RocketFuel/Content/Bar
@onready var fuel_label: Label = $RocketFuel/Content/Label
@onready var status: Label = $Margin/Panel/Status
@onready var energy_bar: ProgressBar = $LowerLeftPanel/EnergyBar
@onready var team_label: Label = $LowerLeftPanel/TeamLabel
@onready var actions_remaining_label: Label = $LowerLeftPanel/ActionsRemainingLabel
@onready var silk_bar: ProgressBar = $LowerLeftPanel/SilkBar
@onready var silk_label: Label = $LowerLeftPanel/SilkLabel
@onready var weapons_container: BoxContainer = $WeaponsContainer


func _ready() -> void:
	_update_status()
	for child in weapons_container.get_children():
		child.visible = false


func _process(_delta: float) -> void:
	var rockets := get_tree().get_nodes_in_group("guided_rockets")
	var guiding := not rockets.is_empty()
	rocket_fuel.visible = guiding and not rockets[0].freeze
	if rocket_fuel.visible:
		var rocket := rockets[0] as GuidedRocket3D
		var remaining := maxf(0.0, rocket.flight_limit - rocket.flight_age)
		fuel_bar.max_value = rocket.flight_limit
		fuel_bar.value = remaining
		fuel_label.text = "Rocket fuel - %.1f s" % remaining
	if guiding != _guiding_rocket:
		_guiding_rocket = guiding
		_update_status()


func set_show_hints(enabled: bool) -> void:
	show_hints = enabled
	_update_status()


func set_wind_waiting(waiting: bool) -> void:
	wind_waiting = waiting
	_update_status()


func _update_status() -> void:
	if not is_node_ready():
		return
	$Margin.visible = show_hints
	if show_hints:
		if _guiding_rocket:
			status.text = "Guided rocket in flight · Use aim controls to steer"
			return
		if wind_waiting:
			status.text = "Wind incoming · Enter: Skip wind"
			return
		status.text = "WASD move · Arrows aim · Space action"
		status.text += "\n1–5 select · 2 Strand · 2 again for barricade"
		if not _silk_hint.is_empty():
			status.text = _silk_hint


func _update_silk_hint(tool: Weapon3D) -> void:
	var hint := ""
	if tool is SilkBuildAction3D:
		if tool.cover_mode:
			hint = "Barricade · 2 silk · 2 hits · loses 1 each round"
			if tool.cover_face.is_empty():
				hint += "\nNo free triangle · 2 to build strands"
			elif tool.spider.silk_amount < 2:
				hint += "\nNeed 2 silk · collect a moth"
			else:
				hint += "\nQ/E or Tab choose · Space weave · 2 strand · X cancel"
		else:
			hint = "Strand · reach a node · Tab cycle · Space build\n2 barricade · X cancel"
	if hint != _silk_hint:
		_silk_hint = hint
		_update_status()


func update_energy(energy: float) -> void:
	"""
	Takes energy as a 0-1 float
	"""
	if energy_bar:
		energy_bar.value = energy


func update_team_label(text: String) -> void:
	if team_label:
		team_label.text = text


func update_actions_remaining(n: int) -> void:
	if actions_remaining_label:
		actions_remaining_label.text = "Actions remaining: " + str(n)


func update_silk(amount: int, capacity: int) -> void:
	if silk_bar:
		silk_bar.max_value = capacity
		silk_bar.value = amount
	if silk_label:
		silk_label.text = "Silk: %d/%d" % [amount, capacity]


func update_weapon(weapons: Array[Weapon3D], selected_weapon_idx: int) -> void:
	var valid := selected_weapon_idx >= 0 and selected_weapon_idx < weapons.size()
	_update_silk_hint(weapons[selected_weapon_idx] if valid else null)
	var containers: Array[PanelContainer] = []
	for child in weapons_container.get_children():
		if child is PanelContainer:
			containers.append(child)

	assert(
		len(weapons) <= len(containers),
		"more weapons in inventory than display containers! {0} > {1}".format(
			[len(weapons), len(containers)]
			),
	)
	for i in range(len(containers)):
		var w_container = containers[i]
		var weapon: Weapon3D = null
		if i < len(weapons):
			weapon = weapons.get(i)

		if not weapon:
			w_container.visible = false
		else:
			w_container.visible = true
			w_container.tooltip_text = weapon.collectible.display_name \
				if weapon.collectible != null else weapon.name
			var texture_rect: TextureRect = w_container.get_child(0)
			texture_rect.texture = weapon.icon
			texture_rect.material = weapon.icon_material
			w_container.tooltip_text = weapon.collectible.display_name \
				if weapon.collectible != null else weapon.name
			var number_label: Label = texture_rect.get_child(0)
			number_label.text = str(i + 1)
			if i == selected_weapon_idx:
				w_container.self_modulate.r8 = 0
				w_container.self_modulate.g8 = 0
			else:
				w_container.self_modulate.r8 = 0xff
				w_container.self_modulate.g8 = 0xff
