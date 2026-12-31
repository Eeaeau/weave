extends RefCounted

const MAPS := { "canopy": "Canopy", "switchback": "Switchback" }
const LOCAL_SETUP_META := &"local_match_options"


static func defaults() -> Dictionary:
	return { "map": "canopy", "drops": 3, "forest": 0 }


static func valid(values: Variant) -> bool:
	return values is Dictionary and values.get("map") in MAPS \
		and values.get("drops") is int and values.drops >= 1 and values.drops <= 12 \
		and values.get("forest", 0) is int and values.get("forest", 0) in range(9)


static func queue_local(tree: SceneTree, values: Dictionary) -> bool:
	if not valid(values):
		return false
	tree.set_meta(LOCAL_SETUP_META, { "map": values.map, "drops": values.drops })
	if values.get("forest", 0) > 0:
		tree.get_meta(LOCAL_SETUP_META).forest = values.forest
	return true


static func consume_local(tree: SceneTree) -> Dictionary:
	var values: Dictionary = tree.get_meta(LOCAL_SETUP_META, {})
	if tree.has_meta(LOCAL_SETUP_META):
		tree.remove_meta(LOCAL_SETUP_META)
	return values
