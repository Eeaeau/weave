extends Control

signal closed

const OPTIONS := preload("res://src/game/match_options.gd")
const FOREST := preload("res://src/game/forest_trial.gd")

@onready var options: PanelContainer = $Center/Menu/MatchOptions


func _ready() -> void:
	options.forest_changed.connect(_show_hint)
	_show_hint(0)
	%BackButton.pressed.connect(_back)
	%PlayButton.pressed.connect(_play)
	options.set_values(OPTIONS.defaults(), true, "Wind blows at the start of each round.")


func _show_hint(index: int) -> void:
	var hint := $Center/Menu/ForestHint as Label
	hint.visible = index > 0
	hint.text = "3 equips your weapon. Leaves block shots and lose a pip per hit or round."
	if index > 1:
		hint.text += "\n" + FOREST.HINTS[index - 2]


func open() -> void:
	show()
	%PlayButton.grab_focus()


func _back() -> void:
	hide()
	closed.emit()


func _play() -> void:
	var values: Dictionary = options.get_values()
	if OPTIONS.queue_local(get_tree(), values):
		get_tree().change_scene_to_file("res://src/game/web_match.tscn")
