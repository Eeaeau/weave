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
	arena.wind_event.skip_to_end()
	var spider: PlayerSpider3D = arena.get_node("TeamA").spiders[0]
	var web := arena.catch_webs[0]
	var select := PlayerCommand.new()
	select.selection = 1
	spider.simulate(0.0, select)
	spider.simulate(0.0, select)
	var tool := spider.silk_builder
	assert(tool.cover_mode and tool._sheet.is_visible_in_tree())
	var original := tool.cover_edge
	tool.cycle_silk_target(1)
	assert(original != tool.cover_edge)
	var key := tool.cover_edge
	spider.silk_amount = 1
	assert(not tool.try_build_selected_silk() and spider.n_remaining_actions == 1)
	spider.silk_amount = 3
	var release := PlayerCommand.new()
	release.action_released = true
	spider.simulate(0.0, release)
	assert(spider.silk_amount == 1 and spider.n_remaining_actions == 0)
	assert(web.barricades.has(key) and not web.weave_cover(key))
	assert(arena.get_node("TeamB").spiders[0].silk_builder.build_web.barricades.has(key))
	var codec := MatchState.new()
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
	assert(web.weave_cover(key))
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
