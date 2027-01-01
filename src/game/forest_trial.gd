extends RefCounted

const WEAPONS := ["Exploding Chestnut", "Acorn Bomb", "Bomb Bumblebee", "Pinecone Barrage",
	"Puffball", "Mother", "Explosive Caterpillar"]
const HINTS := [
	"Splits into five seeds at the top of its arc.",
	"Tap Space again to detonate before the fuse runs out.",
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
const THROW := preload("res://src/features/collectibles/weapons/weapon_throw_pebble.tscn")


static func wind_entries() -> Array[WindSpawnEntry]:
	var entries: Array[WindSpawnEntry] = []
	for kind in SCENES.size():
		entries.append(_wind_entry(kind))
	return entries


static func _wind_entry(kind: int) -> WindSpawnEntry:
	var entry := WindSpawnEntry.new()
	entry.scene = THROW
	entry.factory = make_weapon.bind(kind)
	entry.data = weapon_data(kind)
	entry.base_weight = 3.0
	return entry


static func weapon_data(kind: int) -> CollectibleData:
	var data := CollectibleData.new()
	data.display_name = WEAPONS[kind]
	data.description = HINTS[kind]
	return data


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
	weapon.collectible = weapon_data(kind)
	return weapon
