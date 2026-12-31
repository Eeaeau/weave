extends MeshInstance3D
## The same curved outline drives both the woven sheet and projectile interception.

const COST := 2
const STRENGTH := 2

var durability := STRENGTH
var face := ""
var _web: Web3D
var _outline := PackedVector2Array()
var _center := Vector2.ZERO
var _preview := false
var _pips: Label3D
var _spring: Tween


func configure(web: Web3D, key: String, preview := false) -> void:
	_web = web
	face = key
	_preview = preview
	top_level = true
	global_transform = Transform3D.IDENTITY
	_outline.clear()
	_center = Vector2.ZERO
	for point in web.face_outline(key):
		var pos := web.to_global(Vector3(point.x, 0, point.y))
		var xy := Vector2(pos.x, pos.y)
		_outline.append(xy)
		_center += xy
	_center /= _outline.size()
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
	if durability <= 0 or a.is_equal_approx(b):
		return INF
	var nearest := INF
	for i in _outline.size():
		var hit = Geometry2D.segment_intersects_segment(a, b, _outline[i - 1], _outline[i])
		if hit != null:
			nearest = minf(nearest, a.distance_to(hit) / a.distance_to(b))
	return nearest


func burn(origin: Vector3, forward: Vector2, reach: float, width: float) -> void:
	var start := Vector2(origin.x, origin.y)
	var end := start + forward * reach
	if Geometry2D.is_point_in_polygon(start, _outline):
		damage(STRENGTH)
		return
	for i in _outline.size():
		var pair := Geometry2D.get_closest_points_between_segments(
			start, end, _outline[i - 1], _outline[i])
		if pair[0].distance_to(pair[1]) <= width:
			damage(STRENGTH)
			return


func damage(amount := 1, push := Vector2.DOWN) -> void:
	if durability <= 0:
		return
	durability = maxi(0, durability - amount)
	if _spring:
		_spring.kill()
	if durability == 0:
		_web.barricades.erase(face)
		remove_from_group("silk_cover")
		_pips.hide()
		var tear := create_tween()
		tear.tween_property(material_override, "albedo_color:a", 0.0, 0.18)
		tear.tween_callback(queue_free)
		return
	_weave(0.0)
	_spring = create_tween()
	_spring.tween_method(_weave.bind(push), 0.0, 0.38, 0.08)
	_spring.tween_method(_weave.bind(push), 0.38, 0.0, 0.32).set_trans(Tween.TRANS_BACK)


func _vertex(canvas: ImmediateMesh, point: Vector2, color: Color) -> void:
	canvas.surface_set_color(color)
	canvas.surface_add_vertex(Vector3(point.x, point.y, 0.16))


func _weave(stretch: float, push := Vector2.DOWN) -> void:
	var canvas := mesh as ImmediateMesh
	canvas.clear_surfaces()
	var center := _center + push * stretch
	var worn := durability == 1
	var ink := Color("ffcd83") if worn else Color("fff8e4")
	if _preview:
		ink = Color("63ffda")
	else:
		_pips.text = "● ○" if worn else "● ●"
		_pips.modulate = ink
	canvas.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var fill := Color(ink, 0.32 if _preview else (0.16 if worn else 0.39))
	for i in _outline.size():
		if worn and i % 4 == 0:
			continue
		_vertex(canvas, center, fill)
		_vertex(canvas, _outline[i - 1], fill)
		_vertex(canvas, _outline[i], fill)
	canvas.surface_end()
	canvas.surface_begin(Mesh.PRIMITIVE_LINES)
	var count := _outline.size()
	for i in count:
		_vertex(canvas, _outline[i - 1], ink)
		_vertex(canvas, _outline[i], ink)
		if _preview:
			continue
		# Interleave opposing strands, leaving gaps as the silk frays.
		for j in (2 if worn else 6):
			var a := _outline[i].lerp(_outline[i - 1], j / 6.0)
			var b := _outline[(i + count / 2 + j - 3) % count]
			var bend := a.lerp(b, 0.5) + push * stretch + Vector2.UP * sin(i + j) * 0.09
			var thread := Color(ink, 0.55)
			_vertex(canvas, a, thread)
			_vertex(canvas, bend, thread)
			_vertex(canvas, bend, thread)
			_vertex(canvas, b, thread)
	canvas.surface_end()
