extends Node3D

const Auditorium := preload("res://main.tscn")
const Keyboard := preload("res://scripts/xr/xr_keyboard.gd")
const UI_SIZE := Vector2i(1280, 720)
const PANEL_SIZE := Vector2(1.9, 1.06875)
const PANEL_DISTANCE := 1.55
const CINEMA_PANEL_SCALE := 1.28
const WORLD_UNITS_PER_METER := 1.22
const HUD_LAYER := 1 << 19
const WORLD_AND_HUD_LAYERS := (1 << 20) - 1
const MISS := Vector2(-1, -1)
const STICK_DEAD_ZONE := 0.12

var _game: Node3D
var _ui: SubViewport
var _keyboard: CanvasLayer
var _origin: XROrigin3D
var _eyes: XRCamera3D
var _left: XRController3D
var _right: XRController3D
var _panel: MeshInstance3D
var _cursor: MeshInstance3D
var _controls_hint: Label3D
var _hint_time := 8.0
var _large_panel := false
var _recenter := true
var _was_tracking := false
var _was_modal := false
var _turn_locked := false
var _buttons: Dictionary = {}
var _pointer := MISS
var _mouse_down := false
var _scroll_timer := 0.0
var _previous_world_scale: float

func _ready() -> void:
	process_priority = -10
	_previous_world_scale = XRServer.world_scale
	XRServer.world_scale = WORLD_UNITS_PER_METER
	var openxr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if openxr != null and openxr.is_initialized():
		openxr.render_target_size_multiplier = 0.85
		openxr.pose_recentered.connect(func(): _recenter = true)
	get_viewport().use_xr = DisplayServer.get_name() != "headless"
	get_viewport().mesh_lod_threshold = 2.0
	_origin = XROrigin3D.new()
	add_child(_origin)
	_eyes = XRCamera3D.new()
	_eyes.near = 0.04
	_eyes.far = 50.0
	_eyes.cull_mask = HUD_LAYER
	_origin.add_child(_eyes)
	_eyes.make_current()
	_left = _controller(&"left_hand")
	_right = _controller(&"right_hand")
	var listener := AudioListener3D.new()
	_eyes.add_child(listener)
	listener.make_current()
	_ui = SubViewport.new()
	_ui.size = UI_SIZE
	_ui.world_3d = get_viewport().find_world_3d()
	_ui.disable_3d = true
	_ui.transparent_bg = true
	_ui.gui_embed_subwindows = true
	_ui.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_ui)
	_game = Auditorium.instantiate()
	_game.xr_mode = true
	_ui.add_child(_game)
	_keyboard = Keyboard.new()
	_keyboard.viewport = _ui
	_ui.add_child(_keyboard)
	_game.training.xr_keyboard_requested.connect(_keyboard.open_for)
	_build_panel()
	_controls_hint = Label3D.new()
	_controls_hint.position = Vector3(0.0, -0.29, -1.0)
	_controls_hint.font_size = 38
	_controls_hint.pixel_size = 0.00056
	_controls_hint.outline_size = 11
	_controls_hint.no_depth_test = true
	_controls_hint.layers = HUD_LAYER
	_controls_hint.hide()
	_eyes.add_child(_controls_hint)

func _controller(hand: StringName) -> XRController3D:
	var controller := XRController3D.new()
	controller.tracker = hand
	controller.pose = &"aim"
	_origin.add_child(controller)
	return controller

func _build_panel() -> void:
	var quad := QuadMesh.new()
	quad.size = PANEL_SIZE
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	material.albedo_texture = _ui.get_texture()
	_panel = MeshInstance3D.new()
	_panel.mesh = quad
	_panel.material_override = material
	_panel.layers = HUD_LAYER
	_panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_panel)
	_panel.hide()
	var dot := SphereMesh.new()
	dot.radius = 0.007
	dot.height = 0.014
	dot.radial_segments = 8
	dot.rings = 4
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.albedo_color = Color("67f1d1")
	ink.no_depth_test = true
	_cursor = MeshInstance3D.new()
	_cursor.mesh = dot
	_cursor.material_override = ink
	_cursor.layers = HUD_LAYER
	_cursor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_cursor)
	_cursor.hide()

func _process(delta: float) -> void:
	if not is_instance_valid(_game.player): return
	var player: CharacterBody3D = _game.player
	_game.xr_step_view_offset = move_toward(_game.xr_step_view_offset, 0.0, delta * 0.7)
	_origin.global_transform = player.global_transform.translated(
		Vector3.DOWN * (_game.PLAYER_HALF_HEIGHT + _game.xr_step_view_offset)
	)
	var tracking := _right.get_is_active()
	var aim := _right.global_transform if tracking else _eyes.global_transform
	_game.camera.global_transform = aim
	var heading := _flat_heading()
	_game.xr_walk_basis = heading
	var modal: bool = not _game.moving
	var large_panel: bool = is_instance_valid(_game.cinema) and _game.cinema.is_fullscreen()
	if _game.ready_to_play and _eyes.cull_mask == HUD_LAYER:
		_eyes.cull_mask = WORLD_AND_HUD_LAYERS
	if modal != _was_modal:
		_panel.visible = modal
		_ui.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if modal else SubViewport.UPDATE_DISABLED
	if modal != _was_modal or large_panel != _large_panel or (tracking and not _was_tracking) or _recenter:
		_panel.global_transform = Transform3D(heading, _eyes.global_position - heading.z * PANEL_DISTANCE)
		_panel.scale = Vector3.ONE * (CINEMA_PANEL_SCALE if large_panel else 1.0)
		_recenter = false
	_was_modal = modal
	_large_panel = large_panel
	_was_tracking = tracking
	_keyboard.update_visibility(modal)
	_update_pointer(aim, modal, delta)
	_update_controls_hint(modal, delta)
	if _game.ready_to_play:
		_update_controls(player, modal)

func _flat_heading() -> Basis:
	var forward := -_eyes.global_basis.z
	forward.y = 0
	return Basis.looking_at(forward.normalized()) if forward.length_squared() > 0.001 else _origin.global_basis

func _update_pointer(aim: Transform3D, modal: bool, delta: float) -> void:
	var hit := _panel_point(aim) if modal else MISS
	_cursor.hide()
	if hit == MISS:
		if _pointer != MISS:
			_move_mouse(MISS)
			if _mouse_down: _mouse_button(MISS, MOUSE_BUTTON_LEFT, false)
		if not modal:
			var target: Dictionary = _game._closest
			_cursor.global_position = target.get("screen", aim.origin - aim.basis.z * 1.5)
			_cursor.show()
	else:
		var local := Vector3((hit.x / UI_SIZE.x - 0.5) * PANEL_SIZE.x, (0.5 - hit.y / UI_SIZE.y) * PANEL_SIZE.y, 0.02)
		_cursor.global_position = _panel.to_global(local)
		_cursor.show()
		if hit != _pointer: _move_mouse(hit)
		_scroll_timer -= delta
		var wheel := _right.get_vector2(&"turn_stick").y
		if absf(wheel) > 0.6 and _scroll_timer <= 0.0:
			var button := MOUSE_BUTTON_WHEEL_UP if wheel > 0.0 else MOUSE_BUTTON_WHEEL_DOWN
			_mouse_button(hit, button, true)
			_mouse_button(hit, button, false)
			_scroll_timer = 0.14
	_pointer = hit

func _panel_point(aim: Transform3D) -> Vector2:
	var ray := _panel.global_transform.affine_inverse() * aim
	var direction := -ray.basis.z
	if direction.z >= -0.001: return MISS
	var distance := -ray.origin.z / direction.z
	if distance <= 0.0: return MISS
	var point := ray.origin + direction * distance
	var uv := Vector2(point.x / PANEL_SIZE.x + 0.5, 0.5 - point.y / PANEL_SIZE.y)
	return uv * Vector2(UI_SIZE) if Rect2(Vector2.ZERO, Vector2.ONE).has_point(uv) else MISS

func _move_mouse(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.relative = point - _pointer if _pointer != MISS else Vector2.ZERO
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if _mouse_down else 0
	_ui.push_input(event, true)

func _mouse_button(point: Vector2, button: MouseButton, pressed: bool) -> void:
	if button == MOUSE_BUTTON_LEFT: _mouse_down = pressed
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = button
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if _mouse_down else 0
	event.pressed = pressed
	_ui.push_input(event, true)

func _update_controls(player: CharacterBody3D, modal: bool) -> void:
	var select := _right.get_float(&"trigger") > 0.5 or _right.is_button_pressed(&"primary")
	var selected := _rising(&"select", select)
	var back := _rising(&"back", _right.is_button_pressed(&"secondary"))
	var remote := _rising(&"remote", _left.is_button_pressed(&"primary"))
	var destinations := _rising(&"destinations", _left.is_button_pressed(&"secondary"))
	var hop := _rising(&"hop", _right.is_button_pressed(&"stick_click"))
	if _mouse_down and (not select or not modal):
		_mouse_button(_pointer, MOUSE_BUTTON_LEFT, false)
	if modal and selected and _pointer != MISS:
		_mouse_button(_pointer, MOUSE_BUTTON_LEFT, true)
	if back: _key(KEY_ESCAPE)
	if remote: _key(KEY_R)
	if not modal and not back and not remote:
		if selected: _key(KEY_E)
		if destinations: _key(KEY_TAB)
		if hop and _game.moving: _game.xr_jump_requested = true

	var can_walk: bool = not modal and _game.moving
	var right_stick := _right.get_vector2(&"turn_stick") if can_walk else Vector2.ZERO
	var move := _move_axis(_left.get_vector2(&"move_stick")) if can_walk else Vector2.ZERO
	var right_is_vertical := absf(right_stick.y) > absf(right_stick.x)
	if move.is_zero_approx() and right_is_vertical:
		move = _move_axis(Vector2(0.0, right_stick.y))
	_game.xr_move_axis = move
	var turn := 0.0 if right_is_vertical else right_stick.x
	if absf(turn) < 0.35:
		_turn_locked = false
	elif absf(turn) > 0.7 and not _turn_locked:
		var angle := -signf(turn) * deg_to_rad(30.0)
		var head_offset := _eyes.global_position - _origin.global_position
		head_offset.y = 0.0
		var correction := head_offset - head_offset.rotated(Vector3.UP, angle)
		if _game.xr_can_step(correction) and not player.test_move(player.global_transform, correction):
			player.global_position += correction
		player.rotate_y(angle)
		_turn_locked = true

static func _move_axis(stick: Vector2) -> Vector2:
	var strength := clampf(inverse_lerp(STICK_DEAD_ZONE, 1.0, stick.length()), 0.0, 1.0)
	return Vector2(stick.x, -stick.y).normalized() * strength

func _update_controls_hint(modal: bool, delta: float) -> void:
	var caption := ""
	if not modal:
		_hint_time -= delta
		var target: Dictionary = _game._closest
		if _game.cinema.remote_just_returned():
			caption = "Remote returned to the stage"
		elif _game.cinema.is_seated():
			caption = "Left stick / A   Stand up"
		elif not target.is_empty():
			caption = "A / Right trigger   " + str(target["name"])
		elif _hint_time > 0.0:
			caption = "Left stick  Walk     Right stick  Forward, back or turn     X  Cinema     Y  Go to"
	if _controls_hint.text != caption:
		_controls_hint.text = caption
	_controls_hint.visible = not caption.is_empty()

func _rising(action: StringName, pressed: bool) -> bool:
	var edge := pressed and not bool(_buttons.get(action, false))
	_buttons[action] = pressed
	return edge

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	_ui.push_input(event, true)

func _exit_tree() -> void:
	XRServer.world_scale = _previous_world_scale
