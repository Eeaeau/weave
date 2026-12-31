extends Node3D

const WEAPONS := ["Exploding Chestnut", "Acorn Bomb", "Bomb Bumblebee", "Pinecone Barrage",
	"Puffball", "Mother", "Explosive Caterpillar"]
const HINTS := [
	"Splits at the top of its arc. Aim above a leaf.",
	"Bounces off wood before its fuse runs out.",
	"Steer with the aim keys for up to five seconds.",
	"Throw a marker. Five cones fall around its impact.",
	"Leaves a short-lived cloud of damaging spores.",
	"Throw a marker to call down a giant spider leg.",
	"Follows your web toward your aim. Tap Space again to detonate.",
]
const SCENES := [
	preload("res://src/features/collectibles/weapons/forest/chestnut.tscn"),
	preload("res://src/features/collectibles/weapons/forest/acorn.tscn"),
	preload("res://src/features/collectibles/weapons/forest/bee.tscn"),
	preload("res://src/features/collectibles/weapons/forest/cone.tscn"),
	preload("res://src/features/collectibles/weapons/forest/puff.tscn"),
	preload("res://src/features/collectibles/weapons/forest/mother.tscn"),
	preload("res://src/features/collectibles/weapons/forest/caterpillar.tscn"),
]
const LEAF := preload("res://src/features/collectibles/weapons/forest/leaf.gd")
const THROW := preload("res://src/features/collectibles/weapons/weapon_throw_pebble.tscn")

var leaves: Array[Area3D] = []


func setup(manager: MatchManager, mode: int) -> void:
	var side := 1.0
	for team in manager.teams:
		_add_leaf(manager, team.global_position + Vector3(side * 3.5, 0.4, 0.45))
		side *= -1.0
	_restock(manager, mode)
	manager.new_round_started.connect(_restock.bind(manager, mode))


func _add_leaf(manager: MatchManager, point: Vector3) -> void:
	var leaf := LEAF.new()
	add_child(leaf)
	leaves.append(leaf)
	leaf.global_position = point
	manager.new_round_started.connect(leaf.weather)


func _restock(manager: MatchManager, mode: int) -> void:
	for team in manager.teams:
		for i in team.spiders.size():
			var spider := team.spiders[i]
			if spider.is_dead() or spider.weapons.size() >= PlayerSpider3D.INVENTORY_LIMIT:
				continue
			if spider.weapons.any(func(w: Weapon3D) -> bool: return w.has_meta("forest")):
				continue
			var kind := mode - 2
			if mode == 1:
				kind = i + maxi(0, manager._round_number - 1) * team.spiders.size()
			give_weapon(spider, kind % SCENES.size())


func give_weapon(spider: PlayerSpider3D, kind: int) -> void:
	var weapon := make_weapon(kind)
	spider.add_child(weapon)
	spider.pick_up(weapon)
	spider.weapons.erase(weapon)
	spider.weapons.insert(2, weapon)
	if spider.selected_weapon_idx >= 2:
		spider.select_weapon(spider.selected_weapon_idx + 1)


static func make_weapon(kind: int) -> ProjectileWeapon3D:
	var weapon := THROW.instantiate() as ProjectileWeapon3D
	weapon.name = WEAPONS[kind]
	weapon.set_meta("forest", kind)
	weapon.projectile_scene = SCENES[kind]
	# Use the same drawing on the rig, in the inventory and during flight.
	weapon.icon = load(weapon.projectile_scene.resource_path.get_basename() + ".svg")
	weapon.icon_region = Rect2()
	var sprite := weapon.get_node("Sprite3D") as Sprite3D
	sprite.texture = weapon.icon
	sprite.scale = Vector3.ONE * 0.52
	weapon.visible = false
	weapon.after_picked_up()
	return weapon


func durability() -> Array:
	var result := []
	for leaf in leaves:
		result.append(leaf.durability if is_instance_valid(leaf) else 0)
	return result


func apply_durability(values: Array) -> void:
	for index in leaves.size():
		var leaf := leaves[index]
		if is_instance_valid(leaf) and leaf.durability != values[index]:
			leaf.set_durability(values[index])
