class_name BranchCanopy3D
extends Node3D
## Tree art moves independently of gameplay geometry and distant forest cards.

const TREE_SHADER := preload("res://src/features/world/maps/branch_canopy/branch_parallax.gdshader")
const MASK_SIZE := Vector2i(512, 256)
# Shared paint canvas, measured in pixels from the top left.
const JOINTS := [Vector2(1330, 849), Vector2(835, 1260), Vector2(2640, 798),
	Vector2(2950, 805), Vector2(3952, 408), Vector2(3140, 1040), Vector2(3600, 1170),
	Vector2(1030, 1265), Vector2(1790, 1040)]

@export_range(0.0, 0.4, 0.01) var branch_travel := 0.22

var _moving_cards: Array[Sprite3D] = []
var _camera_origin: Vector3

@onready var _camera: Camera3D = $ParallaxCamera


func _enter_tree() -> void:
	# Keep each branch independently editable. Combine their local anchor indices
	# before either web starts rendering or registering for physics.
	var web := $Branches/LeftBranch/StartingWeb as Web3D
	var other := get_node_or_null("Branches/RightBranch/StartingWeb") as Web3D
	if not other:
		return
	var anchors := _branch_anchors($Branches/LeftBranch)
	var offset := Vector2i(anchors.size(), anchors.size())
	for edge in other.edges:
		web.edges.append(edge + offset)
	web.anchor_container_path = NodePath()
	web.valid_nodes = anchors + _branch_anchors($Branches/RightBranch)
	other.free()


func _ready() -> void:
	process_priority = 110
	_camera_origin = _camera.global_position
	for branch in $Branches.get_children():
		_setup_tree(branch)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("8f6575")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("f0ae7d")
	environment.ambient_light_energy = 0.62
	$WorldEnvironment.environment = environment


func _process(_delta: float) -> void:
	var pan: Vector3 = _camera.global_position - _camera_origin
	for sprite in _moving_cards:
		var local := sprite.global_basis.inverse() * pan
		var shift := Vector2(local.x, -local.y) * 0.035
		var limit := branch_travel / sprite.global_basis.x.length()
		# Ease into the travel limit so sway still works when following a distant spider.
		shift *= limit / (limit + shift.length()) if limit > 0.0 else 0.0
		shift *= -signf(sprite.get_parent_node_3d().position.z)
		var ink := sprite.material_override as ShaderMaterial
		ink.set_shader_parameter("shift", shift / sprite.pixel_size / sprite.texture.get_size())


func _setup_tree(branch: Node3D) -> void:
	var visual := branch.get_node("BranchVisual")
	# Draw solid bark just ahead of the silk plane, behind the spiders.
	visual.get_node("WebGround").position.z = 0.11
	var trunk := visual.get_node("WebGround/Trunk") as Sprite3D
	var mask := Image.create_empty(MASK_SIZE.x, MASK_SIZE.y, false, Image.FORMAT_L8)
	mask.fill(Color.WHITE)
	for joint in JOINTS:
		_pin(mask, joint / trunk.texture.get_size())
	for anchor in _branch_anchors(branch):
		_pin(mask, _canvas_uv(trunk, anchor))
	var freedom := ImageTexture.create_from_image(mask)
	for layer in visual.get_children():
		for sprite: Sprite3D in layer.get_children():
			var ink := _tree_material(sprite, freedom)
			if layer.name != &"WebGround":
				_moving_cards.append(sprite)
			if sprite.has_meta("contact"):
				var anchor := branch.get_node("WebAnchors/" + str(sprite.get_meta("contact")))
				var offset: Vector2 = sprite.get_meta("offset_px")
				ink.set_shader_parameter("contact", _canvas_uv(sprite, anchor))
				ink.set_shader_parameter("correction", offset / sprite.texture.get_size())


func _tree_material(sprite: Sprite3D, freedom: Texture2D) -> ShaderMaterial:
	var ink := ShaderMaterial.new()
	ink.shader = TREE_SHADER
	ink.set_shader_parameter("artwork", sprite.texture)
	ink.set_shader_parameter("freedom", freedom)
	ink.set_shader_parameter("haze", 0.32 if sprite.get_parent_node_3d().position.z < 0 else 0.0)
	sprite.material_override = ink
	return ink


func _canvas_uv(sprite: Sprite3D, point: Node3D) -> Vector2:
	var local := sprite.to_local(point.global_position)
	var pixels := Vector2(local.x, -local.y) / sprite.pixel_size
	return Vector2(0.5, 0.5) + pixels / sprite.texture.get_size()


func _pin(mask: Image, uv: Vector2) -> void:
	var center := uv * Vector2(MASK_SIZE)
	var bounds := Rect2i(Vector2i(center) - Vector2i(25, 25), Vector2i(51, 51))
	bounds = bounds.intersection(Rect2i(Vector2i.ZERO, MASK_SIZE))
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var distance := center.distance_to(Vector2(x + 0.5, y + 0.5))
			var weight := smoothstep(5.0, 24.0, distance)
			mask.set_pixel(x, y, Color(minf(mask.get_pixel(x, y).r, weight), 0, 0))


func _branch_anchors(branch: Node3D) -> Array[Node3D]:
	var anchors: Array[Node3D] = []
	for node in branch.get_node("WebAnchors").get_children():
		if node is Marker3D:
			anchors.append(node)
	return anchors
