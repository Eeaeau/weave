extends Control
## Track fingers independently so movement, aim and charge can overlap.

const PAD := Vector2(120, -191)
const RADIUS := 88.0
const GOLD := Color("ffce76")
const INK := Color("23212ad9")
const MINT := Color("88dac4")

var _hud: CanvasLayer
var _held := {}
var _buttons := {}
var _stick := Vector2.ZERO
var _enabled := false


func _ready() -> void:
	name = "TouchControls"
	_hud = get_parent()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud._pause.visibility_changed.connect(_refresh)
	resized.connect(_refresh)


func _process(_delta: float) -> void:
	_refresh()


func _draw() -> void:
	for key in _buttons:
		var p: Vector2 = _buttons[key]
		var color := GOLD if key in ["action", "trigger"] else MINT
		var radius := _radius(key)
		draw_circle(p, radius, INK, true, -1, true)
		draw_arc(p, radius - 2, 0, TAU, 64, color, 2, true)
		if key == "move":
			for axis in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
				var tip: Vector2 = p + axis * 73
				for side in [-1, 1]:
					draw_line(tip, tip - axis * 9 + axis.orthogonal() * side * 9, MINT, 3, true)
			draw_circle(p + _stick * 51, 31, MINT, true, -1, true)
			continue
		if key in _held.values():
			draw_circle(p, radius - 5, Color(color, 0.35), true, -1, true)
		var labels := {"pause": "II", "action": "Hold", "trigger": "Burst", "skip": "Skip",
			"aim_left": "\u21ba", "aim_right": "\u21bb"}
		var font_size := 36 if key.begins_with("aim") else 21
		draw_string(ThemeDB.fallback_font, p + Vector2(-radius, font_size * 0.34),
			labels[key], HORIZONTAL_ALIGNMENT_CENTER, radius * 2, font_size, color)


func _input(event: InputEvent) -> void:
	if not visible or not _enabled:
		return
	if event is InputEventScreenTouch:
		_pointer(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
	elif event is InputEventMouse and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_pointer(-1, event.position, event.pressed, event.canceled)
		elif event is InputEventMouseMotion:
			_drag(-1, event.position)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_PAUSED, NOTIFICATION_EXIT_TREE]:
		release_all()


func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	_refresh()


func _refresh() -> void:
	if not is_node_ready() or not is_instance_valid(_hud._manager):
		return
	visible = _enabled and not _hud._pause.visible and not _hud._manager.finished
	var next := {}
	if visible:
		next.pause = Vector2(size.x - 64, 55)
		if _hud.wind_waiting:
			next.skip = Vector2(size.x - 110, size.y - 118)
		elif not _hud.inventory_open() and _hud.owns_turn():
			var shot := get_tree().get_first_node_in_group("camera_focus_projectiles")
			var acting: bool = _hud._can_act()
			if acting:
				next.move = Vector2(PAD.x, size.y + PAD.y)
			if (acting and _hud._selected >= 2) or _hud.rocket_fuel.visible:
				next.aim_left = size - Vector2(295, 184)
				next.aim_right = size - Vector2(208, 184)
			if acting and _hud._selected >= 2:
				next.action = size - Vector2(92, 184)
			elif shot is Projectile3D and shot.can_trigger():
				next.trigger = size - Vector2(92, 184)
	if next == _buttons:
		return
	for id in _held.keys():
		if not next.has(_held[id]):
			_release(id, true)
	_buttons = next
	queue_redraw()


func _radius(key: String) -> float:
	if key == "move":
		return RADIUS
	return 56.0 if key in ["action", "trigger", "skip"] else 39.0


func _pointer(id: int, point: Vector2, pressed: bool, canceled: bool) -> void:
	if not pressed or canceled:
		if _held.has(id):
			_release(id, canceled)
			get_viewport().set_input_as_handled()
		return
	for key in _buttons:
		if point.distance_to(_buttons[key]) <= _radius(key):
			get_viewport().set_input_as_handled()
			if not _held.has(id) and not _held.values().has(key):
				_held[id] = key
				_press(key, point)
				queue_redraw()
			return


func _press(key: String, point: Vector2) -> void:
	match key:
		"pause":
			_hud._pause.show_pause()
		"move":
			_move(point)
		"skip", "trigger":
			var session := get_node("/root/OnlineSession")
			if session.is_match_active():
				var command := PlayerCommand.new()
				command.held = 128 if key == "skip" else 64
				session.replication.submit_command(command)
			elif key == "skip":
				_hud._manager.wind_event.skip_to_end()
			else:
				var shot := get_tree().get_first_node_in_group("camera_focus_projectiles")
				if shot is Projectile3D and shot.can_trigger():
					shot.hit(null)
		_:
			Input.action_press(key)


func _drag(id: int, point: Vector2) -> void:
	if _held.has(id):
		if _held[id] == "move":
			_move(point)
		get_viewport().set_input_as_handled()


func _move(point: Vector2) -> void:
	_stick = ((point - _buttons.move) / RADIUS).limit_length()
	var axes := {"move_left": -_stick.x, "move_right": _stick.x,
		"move_up": -_stick.y, "move_down": _stick.y}
	for key in axes:
		if axes[key] > 0.31:
			Input.action_press(key)
		else:
			Input.action_release(key)
	queue_redraw()


func _release(id: int, canceled: bool) -> void:
	var key: String = _held[id]
	_held.erase(id)
	if key == "move":
		_move(_buttons.move)
	elif key in ["action", "aim_left", "aim_right"]:
		if key == "action" and canceled and is_instance_valid(_hud._actor):
			if _hud._actor.network_controlled and is_inside_tree():
				var session := get_node_or_null("/root/OnlineSession")
				if session and is_instance_valid(session.replication):
					var cancel := PlayerCommand.new()
					cancel.cancel = true
					session.replication.submit_command(cancel)
			else:
				_hud._actor.ignore_inventory_release = true
		Input.action_release(key)
	queue_redraw()


func release_all() -> void:
	for id in _held.keys():
		_release(id, true)
