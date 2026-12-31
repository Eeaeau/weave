extends Projectile3D

enum Kind {
	CHESTNUT,
	ACORN,
	BARRAGE,
	PUFF,
	MOTHER,
	CATERPILLAR,
	SEED,
	CONE,
}

@export var kind: Kind

var age := 0.0
var heading := Vector2.RIGHT
var _released := false
var _trail: Array[Vector3] = []

@onready var art: Sprite3D = $Sprite3D


func _process(delta: float) -> void:
	if freeze or network_replica:
		return
	age += delta
	if kind == Kind.CATERPILLAR:
		_crawl(delta)
		return
	if kind == Kind.ACORN:
		art.rotation.z += delta * 6.0
		art.modulate.g = 0.65 + 0.35 * cos(age * 18.0)
		if age >= 2.6:
			hit(null)
			return
	if kind == Kind.CHESTNUT and velocity.y <= 0.0:
		hit(null)
		return
	if kind == Kind.CONE and global_position.y <= _launch_position.y - 7.0:
		global_position.y = _launch_position.y - 7.0
		hit(null)
		return
	if kind == Kind.SEED and velocity.y < 0:
		for web in get_tree().get_nodes_in_group("gameplay_webs"):
			var point := Vector3(global_position.x, global_position.y, web.global_position.z)
			if not web.find_catch_face(point).is_empty():
				hit(null)
				return
	super._process(delta)


func launch(direction: float, power: float) -> void:
	super.launch(direction, power)
	global_basis = Basis.IDENTITY
	heading = Vector2.from_angle(direction)
	if kind == Kind.CATERPILLAR:
		_plan_crawl()


func _hitbox_entered(area: Area3D) -> void:
	if freeze:
		return
	if kind == Kind.ACORN and area.is_in_group("projectile_blockers"):
		if global_position.distance_to(_launch_position) >= launch_ally_grace_distance:
			velocity = Vector3(-velocity.x * 0.6, absf(velocity.y) * 0.65 + 2.0, 0)
		return
	if kind == Kind.CATERPILLAR and area.is_in_group("projectile_blockers"):
		return
	super._hitbox_entered(area)


func silk_damage() -> int:
	return 2 if kind in [Kind.ACORN, Kind.CATERPILLAR, Kind.MOTHER] else 1


func explode() -> void:
	# Area signals run inside the physics flush. Spawn fragments after it ends.
	_resolve.call_deferred()


func present_impact(point: Vector3) -> void:
	if not network_replica or freeze:
		return
	global_position = point
	freeze = true
	for node in hide_on_hit:
		node.visible = false
	_resolve()


func _resolve() -> void:
	if global_position.y <= despawn_below_y:
		if not network_replica:
			queue_free()
		return
	match kind:
		Kind.CHESTNUT:
			if network_replica:
				return
			for i in range(-2, 3):
				_spawn("seed", global_position, Vector3(velocity.x * 0.72 + i * 1.8, -1, 0))
		Kind.BARRAGE:
			if network_replica:
				return
			for i in range(-2, 3):
				_spawn("falling_cone", global_position + Vector3(i * 1.25, 7, 0),
					Vector3.DOWN * (6 + i * 2))
		Kind.PUFF:
			$Sprite3D.show()
			$Sprite3D.modulate = Color(0.8, 1, 0.4, 0.6)
			$Sprite3D.scale = Vector3.ONE * 3.6
			var cloud := create_tween().set_loops(5)
			cloud.tween_callback(_blast.bind(2.3, 0.08, 0))
			cloud.tween_interval(0.36)
			await cloud.finished
		Kind.MOTHER:
			var leg := Sprite3D.new()
			leg.texture = preload("res://src/features/collectibles/weapons/forest/leg.svg")
			leg.pixel_size = 0.01
			leg.no_depth_test = true
			add_child(leg)
			leg.position.y = 12.0
			var stomp := create_tween()
			stomp.tween_property(leg, "position:y", 4.0, 0.45).set_trans(Tween.TRANS_QUAD)
			await stomp.finished
			_blast(2.6, 0.65, 110)
			create_tween().tween_property(leg, "position:y", 12.0, 0.45)
		Kind.SEED, Kind.CONE:
			_blast(1.1, 0.18, 26)
		Kind.ACORN, Kind.CATERPILLAR:
			_blast(1.85, 0.5, 70)
	await get_tree().create_timer(0.5).timeout
	if not network_replica:
		queue_free()


func _spawn(scene_name: String, point: Vector3, speed: Vector3) -> void:
	var scene := load(scene_file_path.get_base_dir().path_join(scene_name + ".tscn")) as PackedScene
	var child := scene.instantiate() as Projectile3D
	child.source_hurtbox = source_hurtbox
	get_parent().add_child(child)
	child.global_position = point
	child.launch(0, 0)
	child.velocity = speed
	var session := get_node("/root/OnlineSession")
	if session.is_match_active() and session.replication != null:
		session.replication.register_projectile(child)


func _blast(radius: float, strength: float, silk_damage: float) -> void:
	if silk_damage > 0:
		explosion_sprite.scale = Vector3.ONE * (radius / 4.0)
		explosion_sprite.visible = true
		($AnimatedExplosion as AnimatedSprite3D).frame = 0
	if network_replica:
		return
	var center := Vector2(global_position.x, global_position.y)
	for spider in get_tree().get_nodes_in_group("burnable_spiders"):
		var pos: Vector3 = spider.global_position
		if center.distance_to(Vector2(pos.x, pos.y)) <= radius:
			spider.take_damage(strength)
	if silk_damage <= 0:
		return
	for web in get_tree().get_nodes_in_group("gameplay_webs"):
		web.deal_damage(center, radius, silk_damage)


func _plan_crawl() -> void:
	var nearest := INF
	var target := Vector3.ZERO
	var home: Web3D
	for web in get_tree().get_nodes_in_group("gameplay_webs"):
		for edge in web.edges:
			var a: Vector3 = web.valid_nodes[edge.x].global_position
			var b: Vector3 = web.valid_nodes[edge.y].global_position
			var foot := Geometry3D.get_closest_point_to_segment(global_position, a, b)
			var distance := foot.distance_to(global_position)
			if distance < nearest:
				nearest = distance
				home = web
				target = a if Vector2(a.x - b.x, a.y - b.y).dot(heading) > 0 else b
				_trail.assign([foot, target])
	if home == null:
		return
	for step in 8:
		var best := -INF
		var next := target
		for edge in home.edges:
			var a: Vector3 = home.valid_nodes[edge.x].global_position
			var b: Vector3 = home.valid_nodes[edge.y].global_position
			if a != target and b != target:
				continue
			var other := b if a == target else a
			var score := Vector2(other.x - target.x, other.y - target.y).normalized().dot(heading)
			if score > best and not _trail.has(other):
				best = score
				next = other
		if next == target:
			break
		_trail.append(next)
		target = next


func _crawl(delta: float) -> void:
	var local: bool = not get_node("/root/OnlineSession").is_match_active()
	if local and not Input.is_action_pressed("action"):
		_released = true
	if age >= 5.0 or (_released and Input.is_action_just_pressed("action")):
		hit(null)
		return
	if not _trail.is_empty():
		var target := _trail[0]
		target.z = _launch_position.z
		if not move_through_cover(global_position.move_toward(target, 4.5 * delta)):
			return
		if global_position.is_equal_approx(target):
			_trail.pop_front()
	$Sprite3D.scale.y = 0.55 + sin(age * 20) * 0.09
