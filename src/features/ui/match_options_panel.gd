extends PanelContainer

signal map_changed(id: String)
signal drop_count_changed(value: int)
signal forest_changed(mode: int)

const MAPS := preload("res://src/game/match_options.gd").MAPS

@onready var drop_count: SpinBox = %DropCount


func _ready() -> void:
	for title in MAPS.values():
		%MapSelection.add_item(title)
	%MapSelection.item_selected.connect(func(index: int) -> void:
		map_changed.emit(MAPS.keys()[index]))
	%Forest.add_item("Classic")
	%Forest.add_item("Forest / Mixed weapons")
	for title in preload("res://src/game/forest_trial.gd").WEAPONS:
		%Forest.add_item("Forest / " + title)
	%Forest.item_selected.connect(forest_changed.emit)
	drop_count.value_changed.connect(func(value: float) -> void:
		drop_count_changed.emit(int(value)))


func set_values(values: Dictionary, can_edit: bool, note: String = "") -> void:
	%MapSelection.selected = MAPS.keys().find(values.map)
	%MapSelection.disabled = not can_edit
	drop_count.set_value_no_signal(values.drops)
	drop_count.editable = can_edit
	%Forest.selected = values.get("forest", 0)
	%Forest.disabled = not can_edit
	%SettingsNote.text = note


func get_values() -> Dictionary:
	return { "map": MAPS.keys()[%MapSelection.selected], "drops": int(drop_count.value),
		"forest": %Forest.selected }
