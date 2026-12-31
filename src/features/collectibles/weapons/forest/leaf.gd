extends Area3D

const ART := preload("res://src/features/collectibles/weapons/forest/leaf.svg")

var durability := 3
var leaf := Sprite3D.new()
var pips := Label3D.new()


func _ready() -> void:
	add_to_group("leaf_cover")
	collision_layer = 16
	collision_mask = 0
	monitoring = false
	var collider := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.58
	shape.height = 3.35
	collider.shape = shape
	add_child(collider)
	leaf.texture = ART
	leaf.pixel_size = 0.01
	leaf.no_depth_test = true
	leaf.render_priority = 3
	add_child(leaf)
	pips.position.y = 2.05
	pips.font_size = 40
	pips.outline_size = 12
	pips.pixel_size = 0.012
	pips.no_depth_test = true
	pips.render_priority = 4
	add_child(pips)
	_refresh()


func crossing(start: Vector3, end: Vector3) -> float:
	if durability <= 0 or start.is_equal_approx(end):
		return INF
	var first := Vector2(start.x, start.y)
	var last := Vector2(end.x, end.y)
	var center := Vector2(global_position.x, global_position.y)
	var crossing_point = Geometry2D.segment_intersects_segment(first, last,
		center + Vector2.UP * 1.675, center + Vector2.DOWN * 1.675)
	if crossing_point == null:
		return INF
	return first.distance_to(crossing_point) / first.distance_to(last)


func absorb() -> bool:
	if durability <= 0:
		return false
	weather()
	return true


func weather() -> void:
	if durability <= 0:
		return
	set_durability(durability - 1)


func set_durability(value: int) -> void:
	durability = value
	_refresh()
	if durability == 0:
		set_deferred("monitorable", false)
		var fall := create_tween().set_parallel()
		fall.tween_property(leaf, "position:y", -3.0, 0.45)
		fall.tween_property(leaf, "rotation:z", 1.6, 0.45)
		fall.tween_property(leaf, "modulate:a", 0.0, 0.45)
		fall.chain().tween_callback(queue_free)


func _refresh() -> void:
	leaf.modulate = [Color.TOMATO, Color.CORAL, Color.GOLD, Color.WHITE][durability]
	pips.text = "◆".repeat(durability) + "◇".repeat(3 - durability)
	pips.visible = durability > 0
