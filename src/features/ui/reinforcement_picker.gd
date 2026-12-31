extends Button


func _ready() -> void:
	name = "Material"
	position = Vector2(365, -72)
	size = Vector2(188, 32)
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "Click to switch between leaf and twig"
	add_theme_font_size_override("font_size", 15)
	add_theme_color_override("font_color", Color("88dac4"))
	hide()


func refresh(tool: SilkBuildAction3D, counts: Array) -> void:
	visible = tool.cover_mode
	if visible:
		var labels := ["Leaf x%d" % counts[0], "Twig x%d" % counts[1]]
		labels[tool.material_index] = "[" + labels[tool.material_index] + "]"
		text = "   ".join(labels)
