extends RefCounted
## Switchback reuses the painted canopy and moves each tree with its anchors.


static func apply(arena: Node3D) -> void:
	var map := arena.get_node("BranchCanopy")
	map.get_node("BackgroundLayers/Sun").position = Vector3(2, 7, -16.5)
	var high := map.get_node("Branches/LeftBranch") as Node3D
	var low := map.get_node("Branches/RightBranch") as Node3D
	high.position = Vector3(1, 1, 0)
	low.position = Vector3(-1, -8, 0)
	# Keep the lower web below the fork and both spurs within bridging distance.
	_extend(high, "Anchor01", "Anchor03", "Anchor22")
	_extend(high, "Anchor01", "Anchor22", "Spur", Vector3(-5.5, -6.1, 0))
	_extend(low, "Anchor01", "Anchor03", "Anchor22")
	_extend(low, "Anchor01", "Anchor22", "LowerSpur", Vector3(-2.6, 2.9, 0))
	_extend(low, "Anchor01", "LowerSpur", "LowerTip", Vector3(-3.9, -1.3, 0))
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


static func _drop(area: Node3D, x: float, y: float) -> void:
	area.position = Vector3(x, 0, -y)
	area.scale = Vector3(15, 1, 8)
