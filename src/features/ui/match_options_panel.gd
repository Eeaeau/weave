extends PanelContainer

signal drop_count_changed(value: int)
signal forest_changed(mode: int)

@onready var drop_count: SpinBox = %DropCount


func _ready() -> void:
	%Forest.add_item("Classic")
	%Forest.add_item("Forest / Mixed weapons")
	for title in preload("res://src/game/forest_trial.gd").WEAPONS:
		%Forest.add_item("Forest / " + title)
	%Forest.item_selected.connect(forest_changed.emit)
	drop_count.value_changed.connect(func(value: float) -> void:
		drop_count_changed.emit(int(value)))


func set_values(values: Dictionary, can_edit: bool, note: String = "") -> void:
	drop_count.set_value_no_signal(values.drops)
	drop_count.editable = can_edit
	%Forest.selected = values.get("forest", 0)
	%Forest.disabled = not can_edit
	%SettingsNote.text = note


func get_values() -> Dictionary:
	return { "map": "canopy", "drops": int(drop_count.value), "forest": %Forest.selected }
