extends MeshInstance3D
## Temporary side cover woven along a single strand.

const COST := 1
const ART := [
	preload("res://src/features/collectibles/weapons/forest/leaf.svg"),
	preload("res://src/features/world/maps/switchback/fork.svg"),
]

var kind := 0
var durability := 2
var _art := Sprite3D.new()
var edge_key := ""
var _web: Web3D
var _segment := PackedVector2Array()
var _center := Vector2.ZERO
var _preview := false
var _pips: Label3D
var _spring: Tween


func configure(web: Web3D, key: String, preview := false, material_index := 0) -> void:
	kind = material_index
	durability = 2 + kind
	_web = web
	edge_key = key
	_preview = preview
	top_level = true
	global_transform = Transform3D.IDENTITY
	_segment = web.cover_segment(key)
	_center = _segment[0].lerp(_segment[1], 0.5)
	if not _art.get_parent():
		add_child(_art)
	_art.texture = ART[kind]
	_art.position = Vector3(_center.x, _center.y, 0.14)
	var axis := _segment[1] - _segment[0]
	_art.rotation.z = axis.angle() - (PI / 2 if kind == 0 else 0.0)
	_art.pixel_size = 1.0
	var dimensions := Vector2(1.15, axis.length()) if kind == 0 else Vector2(axis.length(), 0.9)
	var factor := dimensions / _art.texture.get_size()
	_art.scale = Vector3(factor.x, factor.y, 1)
	_art.modulate.a = 0.55 if preview else 1.0
	if not preview:
		add_to_group("silk_cover")
		_pips = Label3D.new()
		_pips.no_depth_test = true
		_pips.render_priority = 5
		_pips.outline_render_priority = 4
		_pips.font_size = 48
		_pips.outline_size = 14
		_pips.pixel_size = 0.012
		_pips.outline_modulate = Color("33202a")
		_pips.position = Vector3(_center.x, _center.y, 0.3)
		add_child(_pips)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	material_override = material
	mesh = ImmediateMesh.new()
	_weave(0.0)


func crossing(start: Vector3, end: Vector3) -> float:
	var a := Vector2(start.x, start.y)
	var b := Vector2(end.x, end.y)
	var motion := b - a
	if durability <= 0 or a.is_equal_approx(b) or absf(motion.x) < absf(motion.y):
		return INF
	var hit = Geometry2D.segment_intersects_segment(a, b, _segment[0], _segment[1])
	return INF if hit == null else a.distance_to(hit) / motion.length()


func burn(origin: Vector3, forward: Vector2, reach: float, width: float) -> void:
	var start := Vector2(origin.x, origin.y)
	var pair := Geometry2D.get_closest_points_between_segments(
		start, start + forward * reach, _segment[0], _segment[1])
	if pair[0].distance_to(pair[1]) <= width:
		damage(2)


func stop_cover_motion() -> void:
	if _spring:
		_spring.kill()
	if durability == 0:
		queue_free()
	else:
		_weave(0.0)


func damage(amount := 1, push := Vector2.DOWN) -> void:
	if durability <= 0:
		return
	durability = maxi(0, durability - amount)
	if _spring:
		_spring.kill()
	if durability == 0:
		_web.barricades.erase(edge_key)
		remove_from_group("silk_cover")
		_pips.hide()
		if not _web.deformation_enabled:
			queue_free()
			return
		_spring = create_tween()
		_spring.tween_property(material_override, "albedo_color:a", 0.0, 0.18)
		_spring.parallel().tween_property(_art, "position:y", _center.y - 1.2, 0.35)
		_spring.parallel().tween_property(_art, "rotation:z", _art.rotation.z + 0.9, 0.35)
		_spring.parallel().tween_property(_art, "modulate:a", 0.0, 0.35)
		_spring.tween_callback(queue_free)
		return
	_weave(0.0)
	if not _web.deformation_enabled:
		return
	_spring = create_tween()
	_spring.tween_method(_weave.bind(push), 0.0, 0.38, 0.08)
	_spring.tween_method(_weave.bind(push), 0.38, 0.0, 0.32).set_trans(Tween.TRANS_BACK)


func _vertex(canvas: ImmediateMesh, point: Vector2, color: Color) -> void:
	canvas.surface_set_color(color)
	canvas.surface_add_vertex(Vector3(point.x, point.y, 0.16))


func _weave(stretch: float, push := Vector2.DOWN) -> void:
	var canvas := mesh as ImmediateMesh
	canvas.clear_surfaces()
	var worn := durability == 1
	var ink := Color("ffcd83") if worn else Color("fff8e4")
	if _preview:
		ink = Color("63ffda")
	else:
		_pips.text = "●".repeat(durability) + "○".repeat(2 + kind - durability)
		_art.modulate = Color("ffad71") if worn else Color.WHITE
		_pips.modulate = ink
	var axis := _segment[1] - _segment[0]
	var normal := axis.orthogonal().normalized()
	var count := maxi(4, ceili(axis.length() / 0.26))
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in count + 1:
		var t := float(i) / count
		var bow := sin(PI * t)
		var middle := _segment[0] + axis * t + push * stretch * bow
		var half_width := normal * (0.055 + (0.40 if kind == 0 else 0.13) * bow)
		left.append(middle - half_width)
		right.append(middle + half_width)
	canvas.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var fill := Color(ink, 0.08 if worn else 0.14)
	for i in count + 1:
		_vertex(canvas, left[i], fill)
		_vertex(canvas, right[i], fill)
	canvas.surface_end()
	canvas.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in count:
		_vertex(canvas, left[i], ink)
		_vertex(canvas, left[i + 1], ink)
		_vertex(canvas, right[i], ink)
		_vertex(canvas, right[i + 1], ink)
		_vertex(canvas, left[i], ink)
		_vertex(canvas, right[i + 1], ink)
		if not worn:
			_vertex(canvas, right[i], ink)
			_vertex(canvas, left[i + 1], ink)
	canvas.surface_end()
