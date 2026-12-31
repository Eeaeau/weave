extends Node2D
## Preview the launch arc and terrain only. Actors and temporary silk can intercept it sooner.

const PEBBLE := preload("res://src/features/collectibles/weapons/pebble_projectile.tscn")
const ROCKET := preload("res://src/features/collectibles/weapons/rocket_projectile.tscn")

var _stats := {}
var _dots := PackedVector3Array()
var _blocked := false

@onready var _manager: MatchManager = get_parent().get_node("MatchManager")


func _ready() -> void:
	for scene in [PEBBLE, ROCKET]:
		var shot := scene.instantiate() as Projectile3D
		var shape := shot.hitbox.get_node("CollisionShape3D") as CollisionShape3D
		_stats[scene] = { "speed": shot.launch_speed_multiplier, "shape": shape.shape,
			"grace": shot.launch_ally_grace_distance, "floor": shot.despawn_below_y }
		shot.free()


func _physics_process(_delta: float) -> void:
	_dots.clear()
	_blocked = false
	queue_redraw()
	if _manager.finished or _manager.waiting_for_wind or _manager.active_team_idx < 0:
		return
	var spider := _manager.teams[_manager.active_team_idx].get_active_spider()
	if not spider or not spider.is_active or spider.browsing_inventory:
		return
	var weapon := spider.weapons[spider.selected_weapon_idx] as ProjectileWeapon3D
	if not weapon or not _stats.has(weapon.projectile_scene):
		return
	var stats: Dictionary = _stats[weapon.projectile_scene]
	var origin := spider.global_position + spider.projectile_spawn_offset
	var velocity := Projectile3D.launch_velocity(spider.aim_angle, spider.shot_power(), stats.speed)
	var space := spider.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = stats.shape
	query.collision_mask = 16
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var last := origin
	for i in range(1, 61):
		var time := i * 0.075
		var point := Projectile3D.ballistic_position(origin, velocity, time)
		if point.y < stats.floor:
			break
		if point.distance_to(origin) >= stats.grace:
			query.transform = Transform3D(Basis.IDENTITY, last)
			query.motion = point - last
			var sweep := space.cast_motion(query)
			if sweep[0] < 1.0:
				_dots.append(last.lerp(point, sweep[0]))
				_blocked = true
				break
			_dots.append(point)
		last = point


func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	for point in _dots:
		var pixel := camera.unproject_position(point)
		draw_circle(pixel, 3.6, Color("342032ac"), true, -1, true)
		draw_circle(pixel, 2.3, Color("ffe4a1"), true, -1, true)
	if _blocked:
		var stop := camera.unproject_position(_dots[-1])
		draw_circle(stop, 9, Color("43212e"), true, -1, true)
		for side in [-1, 1]:
			var tip := Vector2(4 * side, 4)
			draw_line(stop - tip, stop + tip, Color("ff9964"), 3, true)
