extends RefCounted
## Switchback reuses the painted canopy and moves each tree with its anchors and blockers.

const LIMB := preload("res://src/features/world/maps/switchback/limb.tscn")


static func apply(arena: Node3D) -> void:
	var map := arena.get_node("BranchCanopy")
	map.get_node("BackgroundLayers/Sun").position = Vector3(2, 7, -16.5)
	var high := map.get_node("Branches/LeftBranch") as Node3D
	var low := map.get_node("Branches/RightBranch") as Node3D
	high.position = Vector3(1, 1, 0)
	low.position = Vector3(-1, -8, 0)
	# The high team descends onto a spur. The low team climbs a two-step ridge.
	_extend(high, "Anchor01", "Anchor03", "Anchor22")
	_extend(high, "Anchor01", "Anchor22", "Spur", Vector3(-4.8, -1.6, 0))
	_extend(low, "Anchor01", "Anchor03", "Anchor22")
	_extend(low, "Anchor03", "Anchor22", "Anchor20")
	_extend(low, "Anchor03", "Anchor20", "Anchor11")
	_limb(high, "Anchor01", Vector2(-8.8, 1.5))
	_limb(low, "Anchor03", Vector2(-8.1, 3.0))
	_limb(low, "Anchor11", Vector2(-4.0, 7.6))
	arena.get_node("TeamA").position = Vector3(-14, 0, -3.2)
	arena.get_node("TeamB").position = Vector3(13, 0, 5.8)
	# Leave the forward firing lane free for the first spider on each ledge.
	arena.get_node("TeamA").spawn_offset = Vector3(-0.85, 0, 0.95)
	arena.get_node("TeamB").spawn_offset = Vector3(0.85, 0, -0.95)
	var plane := map.get_node("WindEvent/WebPlane")
	_drop(plane.get_node("LeftDropArea"), -11.5, 3.0)
	_drop(plane.get_node("RightDropArea"), 10.5, -4.2)
	var camera := map.get_node("ParallaxCamera") as ActionCamera3D
	camera.frame_teams_on_aim = true
	camera.spider_zoom = 17.0
	camera.wind_zoom = 23.0
	var guide := preload("res://src/features/world/maps/switchback/aim_guide.gd").new()
	guide.name = "AimGuide"
	arena.add_child(guide)
	arena.ready.connect(func() -> void:
		for spider in arena.get_node("TeamB").spiders:
			spider.aim_angle = PI)


static func _extend(branch: Node3D, a: String, b: String, c: String,
		extra := Vector3.ZERO) -> void:
	var anchors := branch.get_node("WebAnchors")
	if extra != Vector3.ZERO:
		var marker := Marker3D.new()
		marker.name = c
		marker.position = extra
		anchors.add_child(marker)
	var web := branch.get_node("StartingWeb") as Web3D
	var end := anchors.get_node(c).get_index()
	for start in [a, b]:
		web.edges.append(Vector2i(anchors.get_node(start).get_index(), end))


static func _limb(branch: Node3D, from: String, tip: Vector2) -> void:
	var anchor := branch.get_node("WebAnchors/" + from) as Marker3D
	var start := Vector2(anchor.position.x, anchor.position.y)
	var limb := LIMB.instantiate() as Area3D
	branch.add_child(limb)
	limb.position = Vector3(start.x, start.y, 0.12)
	limb.rotation.z = (tip - start).angle()
	var length := start.distance_to(tip)
	var blocker := limb.get_node("Blocker") as CollisionShape3D
	blocker.position.x = length * 0.5
	blocker.shape.size.x = length
	var bark := limb.get_node("Bark") as Sprite3D
	bark.position.x = length * 0.5
	bark.scale.x = length / 5.12


static func _drop(area: Node3D, x: float, y: float) -> void:
	area.position = Vector3(x, 0, -y)
	area.scale = Vector3(15, 1, 8)
