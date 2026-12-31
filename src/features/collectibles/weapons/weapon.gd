class_name Weapon3D extends Collectible3D
# This class is mostly just used as a type/interface for weapons

@export var icon: Texture
@export var icon_material: ShaderMaterial
@export var icon_region: Rect2
@export_group("Carrying")
@export var rear_grip: Marker3D
@export var front_grip: Marker3D


func show_icon(view: TextureRect) -> void:
	var art := get_node_or_null("Sprite3D") as Sprite3D
	view.texture = art.texture if art else icon
	if icon_region.has_area() and view.texture == icon:
		var crop := AtlasTexture.new()
		crop.atlas = view.texture
		crop.region = icon_region
		view.texture = crop
	view.material = icon_material
	view.self_modulate = art.modulate if art else Color.WHITE
	view.pivot_offset = view.size * 0.5
	view.rotation = -art.rotation.z if art else 0.0


func fire(direction: float, power: float) -> void:
	pass


func is_used_up() -> bool:
	"""
	Whether or not the weapon is used up. E.g. out of ammo
	"""
	return true
