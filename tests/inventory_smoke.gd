extends SceneTree

const MATCH := preload("res://src/game/web_match.tscn")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var arena := MATCH.instantiate() as WebMatch3D
	root.add_child(arena)
	current_scene = arena
	await process_frame
	var hud := arena.hud
	hud.toggle_inventory()
	assert(not hud.inventory_open())
	arena.wind_event.skip_to_end()
	await process_frame
	await process_frame
	var team: Team = arena.get_node("TeamA")
	var actor := team.spiders[0]
	var codec := MatchState.new()
	for id in [2, 3, 7, 8, 9, 10, 11, 12, 13, 14, 15, 2]:
		var weapon := codec.create_item(id) as Weapon3D
		actor.add_child(weapon)
		if not actor.pick_up(weapon):
			weapon.free()
	await process_frame
	await process_frame
	assert(actor.weapons.size() == PlayerSpider3D.INVENTORY_LIMIT)
	_click(hud.get_node("Dock/Bag"))
	await process_frame
	assert(hud.inventory_open() and hud._tiles.size() == 12)
	assert(codec.apply(arena, codec.capture(arena)))
	for index in hud._tiles.size():
		var tile := hud._tiles[index]
		var item := actor.weapons[index + 2]
		var sprite := item.get_node("Sprite3D") as Sprite3D
		var art := tile.get_child(0) as TextureRect
		var texture := art.texture
		if texture is AtlasTexture:
			texture = texture.atlas
		assert(texture == sprite.texture and art.self_modulate == sprite.modulate)
		assert(art.material == item.icon_material)
		assert(is_equal_approx(art.rotation, -sprite.rotation.z))
		if item.icon_material:
			var tint := sprite.material_override as ShaderMaterial
			assert(tint.shader.resource_path.ends_with("/guided_tint.gdshader"))
	_click(hud._tiles[9])
	await process_frame
	assert(not hud.inventory_open() and actor.selected_weapon_idx == 11)
	assert(actor.n_remaining_actions == 1)
	_key(KEY_I)
	await process_frame
	assert(hud.inventory_open() and hud._tiles[9].has_focus())
	_key(KEY_RIGHT)
	await process_frame
	assert(hud._tiles[10].has_focus())
	_key(KEY_ENTER)
	await process_frame
	assert(not hud.inventory_open() and actor.selected_weapon_idx == 12)
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	root.push_input(right, true)
	right.pressed = false
	root.push_input(right, true)
	assert(hud.inventory_open())
	Input.action_press("action")
	await process_frame
	hud.close_inventory()
	Input.action_release("action")
	await process_frame
	await process_frame
	assert(actor.n_remaining_actions == 1 and actor.selected_weapon_idx == 12)
	_click(hud.get_node("Dock/Strand"))
	await process_frame
	assert(actor.selected_weapon_idx == 1 and not actor.silk_builder.cover_mode)
	_click(hud.get_node("Build/Toggle"))
	await process_frame
	assert(actor.silk_builder.cover_mode)
	_click(hud.get_node("Build/Cancel"))
	await process_frame
	assert(actor.selected_weapon_idx == 0 and actor.n_remaining_actions == 1)
	_click(hud.get_node("Dock/Pass"))
	await process_frame
	await process_frame
	assert(team.get_active_spider() == team.spiders[1] and actor.n_remaining_actions == 0)
	assert(team.spiders[1].n_remaining_actions == 1)
	var pass_key := InputEventKey.new()
	pass_key.physical_keycode = KEY_P
	pass_key.pressed = true
	root.push_input(pass_key, true)
	pass_key.pressed = false
	root.push_input(pass_key, true)
	await process_frame
	await process_frame
	assert(team.get_active_spider() == team.spiders[2])
	arena.free()
	await create_timer(0.5).timeout
	print("INVENTORY PASS: twelve weapons, matching icons, silk tools and passing one spider")
	quit()


func _click(button: Button) -> void:
	var event := InputEventMouseButton.new()
	for down in [true, false]:
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = button.get_global_rect().get_center()
		event.pressed = down
		root.push_input(event, true)


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	for down in [true, false]:
		event.pressed = down
		root.push_input(event, true)
