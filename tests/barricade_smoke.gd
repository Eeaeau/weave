extends SceneTree

const MATCH := preload("res://src/game/web_match.tscn")
const PEBBLE := preload("res://src/features/collectibles/weapons/pebble_projectile.tscn")
const ROCKET := preload("res://src/features/collectibles/weapons/rocket_projectile.tscn")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var arena := MATCH.instantiate() as WebMatch3D
	root.add_child(arena)
	current_scene = arena
	await process_frame
	for team in arena.get_node("MatchManager").teams:
		for member in team.spiders:
			assert(member.debris == [1, 1] and member._health_bar.current_health == 1.0)
	arena.wind_event.skip_to_end()
	var spider: PlayerSpider3D = arena.get_node("TeamA").spiders[0]
	var other: PlayerSpider3D = arena.get_node("TeamB").spiders[0]
	spider.health = 0.25
	assert(spider._health_bar.current_health == 0.25 and other._health_bar.current_health == 1.0)
	assert(spider._health_bar.mesh.material_override != other._health_bar.mesh.material_override)
	spider.health = 1.0
	spider.debris[0] = 0
	assert(other.debris == [1, 1])
	spider.debris[1] = 0
	var web := arena.catch_webs[0]
	spider.global_position = web.valid_nodes[0].global_position
	var select := PlayerCommand.new()
	select.selection = 1
	spider.simulate(0.0, select)
	spider.simulate(0.0, select)
	var tool := spider.silk_builder
	assert(tool.cover_mode and tool._sheet.is_visible_in_tree())
	var original := tool.cover_edge
	tool.cycle_silk_target(1)
	assert(original != tool.cover_edge)
	var key := "0:2"
	var corner := spider.global_position
	spider.global_position = corner.lerp(web.valid_nodes[1].global_position, 0.5)
	tool.update_preview()
	assert(tool.cover_edge == "0:1" and tool.nearby_edges().size() == 1)
	spider.global_position = corner.lerp(web.valid_nodes[2].global_position, 0.5)
	tool.update_preview()
	assert(tool.cover_edge == key and tool.nearby_edges().size() == 1)
	spider.silk_amount = 1
	assert(not tool.try_build_selected_silk() and spider.n_remaining_actions == 1)
	var codec := MatchState.new()
	for id in [32, 33]:
		var debris := codec.create_item(id)
		arena.add_child(debris)
		assert(codec.item_type(debris) == id)
		debris._area_entered(spider.hurtbox)
	spider.global_position += Vector3.UP * 40
	assert(not tool.try_build_selected_silk())
	assert(spider.debris == [1, 1] and spider.n_remaining_actions == 1)
	tool.update_preview()
	assert(tool.cover_edge.is_empty() and not tool._sheet.visible)
	spider.global_position -= Vector3.UP * 40
	tool.update_preview()
	spider.silk_amount = 2
	var release := PlayerCommand.new()
	release.action_released = true
	spider.simulate(0.0, release)
	assert(spider.silk_amount == 1 and spider.n_remaining_actions == 0)
	assert(web.barricades.has(key) and not web.weave_cover(key))
	assert(arena.get_node("TeamB").spiders[0].silk_builder.build_web.barricades.has(key))
	assert(spider.debris == [0, 1])
	var saved := codec.capture(arena)
	var invalid := saved.duplicate(true)
	invalid.webs["0"].cover[key] = 3
	assert(not codec.apply(arena, invalid))
	var center: Vector2 = web.barricades[key]._center
	var middle := Vector3(center.x, center.y, 0.2)
	var inside := middle + Vector3.RIGHT
	var outside := middle + Vector3.LEFT * 12
	var wall = web.barricades[key]
	assert(is_inf(wall.crossing(middle + Vector3.UP, middle + Vector3.DOWN)))
	assert(is_inf(wall.crossing(middle + Vector3.DOWN, middle + Vector3.UP)))
	assert(is_inf(wall.crossing(outside + Vector3.UP * 100, inside + Vector3.UP * 100)))
	assert(is_equal_approx(wall.crossing(inside, outside), 1.0 / 13))
	invalid = saved.duplicate(true)
	invalid.webs["0"].cover = { "0:1:2": 2 }
	assert(not codec.apply(arena, invalid))
	_fire(arena, PEBBLE, outside, inside)
	assert(web.barricades[key].durability == 1)
	assert(codec.apply(arena, saved) and web.barricades[key].durability == 2)
	_fire(arena, PEBBLE, outside, inside)
	_fire(arena, PEBBLE, inside, outside)
	assert(web.barricades.is_empty())
	assert(codec.apply(arena, saved) and web.barricades[key].durability == 2)
	_fire(arena, ROCKET, outside, inside)
	assert(web.barricades.is_empty())
	assert(web.weave_cover(key))
	web.barricades[key].burn(outside, Vector2.RIGHT, 12, 0.35)
	assert(web.barricades.is_empty())
	assert(web.weave_cover(key))
	arena.get_node("MatchManager").new_round_started.emit()
	assert(web.barricades[key].durability == 1)
	arena.get_node("MatchManager").new_round_started.emit()
	assert(web.barricades.is_empty())
	assert(web.weave_cover(key, 1))
	assert(web.barricades[key].durability == 3)
	var twig := codec.capture(arena)
	assert(codec.apply(arena, saved) and web.barricades[key].kind == 0)
	assert(codec.apply(arena, twig) and web.barricades[key].kind == 1)
	var nodes := key.split(":")
	web.remove_edge(int(nodes[0]), int(nodes[1]))
	assert(web.barricades.is_empty() and not web.weave_cover(key))
	await create_timer(0.3).timeout
	arena.free()
	await create_timer(0.4).timeout
	print("BARRICADE PASS: placement, interception, recovery, fire, weather and cut supports")
	quit()


func _fire(arena: WebMatch3D, scene: PackedScene, start: Vector3, target: Vector3) -> void:
	var shot := scene.instantiate() as Projectile3D
	arena.add_child(shot)
	shot.global_position = start
	assert(not shot.move_through_cover(target) and shot.absorbed)
