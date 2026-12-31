extends Collectible3D

@export_enum("Leaf", "Twig") var kind := 0


func _physics_process(_delta: float) -> void:
	if visible and pickup_area.monitoring:
		for area in pickup_area.get_overlapping_areas():
			_area_entered(area)


func after_picked_up() -> void:
	super.after_picked_up()
	queue_free()
