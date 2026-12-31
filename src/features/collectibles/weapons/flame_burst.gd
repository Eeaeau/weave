class_name FlameBurst3D
extends Node3D
## Cosmetic spray. Only Flamethrower3D resolves ignition, once on the host.

const DURATION := 0.65
const EMISSION := 0.31
const DROPS := 58

var _elapsed := 0.0
var _spray := Spray.new()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= DURATION:
		queue_free()
		return
	_spray.time = _elapsed
	_spray.queue_redraw()


func configure(point: Vector3, direction: float, reach: float) -> void:
	global_position = point
	# Keep the same artwork in place after the inventory consumes the pickup.
	global_basis = Basis(Vector3.BACK, direction)
	var weapon := load("res://src/features/collectibles/weapons/weapon_flamethrower.tscn"
		).instantiate() as Weapon3D
	var barrel := weapon.get_node("Sprite3D") as Sprite3D
	barrel.owner = null
	weapon.remove_child(barrel)
	add_child(barrel)
	weapon.free()
	var forward := Vector2.from_angle(direction)
	var random := RandomNumberGenerator.new()
	random.seed = 714
	var muzzle := forward * minf(1.08, reach * 0.4)
	add_child(_spray)
	for i in DROPS:
		_emit_drop(i, random, forward, muzzle, reach)
	add_to_group("camera_focus_projectiles")
	if get_node("/root/OnlineSession").is_match_active():
		set_process(get_node("/root/GDSync").get_client_id()
			!= get_node("/root/OnlineSession").host_id)


func _emit_drop(i: int, random: RandomNumberGenerator, forward: Vector2, muzzle: Vector2,
		reach: float) -> void:
	var drop := Drop.new()
	drop.birth = EMISSION * i / DROPS
	drop.travel = random.randf_range(0.15, 0.25)
	drop.radius = random.randf_range(0.035, 0.135)
	drop.start = muzzle + forward.orthogonal() * random.randf_range(-0.05, 0.05)
	var distance := reach * random.randf_range(0.4, 1.0)
	var spread := random.randf_range(-0.34, 0.34) * distance / reach
	drop.end = forward * distance + forward.orthogonal() * spread
	if i % 3 == 0:
		_stick_to_silk(drop, global_position)
	drop.arc = random.randf_range(0.02, 0.18)
	_spray.drops.append(drop)


func _stick_to_silk(drop: Drop, origin: Vector3) -> void:
	var target := origin + Vector3(drop.end.x, drop.end.y, 0)
	var nearest := 0.18
	var landing := drop.end
	for web in get_tree().get_nodes_in_group("gameplay_webs"):
		for segment in web.get_support_segments_near(target, nearest):
			var a: Vector3 = segment.start - origin
			var b: Vector3 = segment.end - origin
			var hit := Geometry2D.get_closest_point_to_segment(drop.end,
				Vector2(a.x, a.y), Vector2(b.x, b.y))
			var distance := hit.distance_to(drop.end)
			if distance < nearest:
				nearest = distance
				landing = hit
				drop.stuck = true
	if drop.stuck:
		drop.end = landing


class Drop:
	var start: Vector2
	var end: Vector2
	var birth: float
	var travel: float
	var radius: float
	var arc: float
	var stuck := false

	func sample(t: float) -> Vector2:
		return start.lerp(end, t) + Vector2(0, 1) * (4.0 * arc * t * (1.0 - t))


class Spray extends Node2D:
	var drops: Array[Drop] = []
	var time := 0.0

	func _draw() -> void:
		var camera := get_viewport().get_camera_3d()
		if not camera:
			return
		var point: Vector3 = get_parent().global_position
		var origin := camera.unproject_position(point)
		var x := camera.unproject_position(point + Vector3.RIGHT) - origin
		var y := camera.unproject_position(point + Vector3.UP) - origin
		draw_set_transform_matrix(Transform2D(x, y, origin))
		for drop in drops:
			var age := time - drop.birth
			if age < 0:
				break
			var after := maxf(0.0, age - drop.travel)
			var fade := 1.0 - smoothstep(0, 0.19 if drop.stuck else 0.09, after)
			fade *= 1.0 - smoothstep(0.56, DURATION, time)
			if fade <= 0.0:
				continue
			var t := minf(1.0, age / drop.travel)
			var tip := drop.sample(t)
			var tail := drop.sample(maxf(0, t - 0.19))
			if after > 0.0:
				if not drop.stuck:
					tip.y -= 16.0 * after * after
				tail = tip + Vector2(sin(age * 45.0) * 0.06, 0.21) * fade
			var size := drop.radius * fade * (0.65 + 0.55 * t)
			draw_circle(tip, size * 1.9, Color(1, 0.3, 0.03, 0.14 * fade))
			var side := (tip - tail).orthogonal().normalized() * size
			if not side.is_zero_approx():
				draw_colored_polygon(PackedVector2Array([tail, tip + side, tip - side]),
					Color("ed4116"))
				draw_colored_polygon(PackedVector2Array([tail.lerp(tip, 0.25),
					tip + side * 0.7, tip - side * 0.7]), Color("ff921a"))
			draw_circle(tip, size, Color("dd3414"))
			draw_circle(tip, size * 0.76, Color("ff921a"))
			draw_circle(tip, size * 0.46, Color("fff5a4"))
