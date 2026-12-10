extends Node3D
## ENSA Auditorium edition: a light, separate game built from the campus game.
## World: the auditorium building and the plaza with the classical fountain and
## benches. Interactive: the cinema remote + embedded browser on the
## big screen, sittable seats, the Kali Linux workstation (terminal, files and a
## web browser) and two inspectable server racks on the stage.

const CampusRuntime = preload("res://scripts/campus_runtime.gd")
const CampusQuality = preload("res://scripts/launcher/campus_quality.gd")
const TrainingUI = preload("res://scripts/training_ui.gd")
const ApprovedComputer = preload("res://scripts/computer_prop.gd")
const ApprovedFurniture = preload("res://scripts/furniture_props.gd")
const FocusOverlay = preload("res://scripts/interaction_focus.gd")
const InteractionTarget = preload("res://scripts/interaction_target.gd")
const PauseMenu = preload("res://scripts/pause_menu.gd")
const CampusOcclusion = preload("res://scripts/campus_occlusion.gd")
const AuditoriumCinema = preload("res://scripts/auditorium_cinema.gd")
const PlazaFountain = preload("res://scripts/plaza_fountain.gd")

const SPAWNS: Dictionary = {
	"Fountain / auditorium forecourt": Vector3(-24.0, 1.27, -76.3),
	"Auditorium rear aisle": Vector3(-37, 1.924, -107.95),
	"Auditorium stage / Kali PC": Vector3(-43, 1.09, -121.0),
	"Reception": Vector3(-36.2, 1.91, -104.1),
}
const LOOK_AT: Dictionary = {
	"Fountain / auditorium forecourt": Vector3(-13.6, 1.27, -76.3),
	"Auditorium rear aisle": Vector3(-37, 1.924, -122),
	"Auditorium stage / Kali PC": Vector3(-43, 1.09, -122),
	"Reception": Vector3(-36.2, 1.91, -106),
}
const START := "Fountain / auditorium forecourt"
const XR_START := "Cinema front aisle"
const DESKTOP_EYE_OFFSET := 0.65
const PLAYER_RADIUS := 0.26
const XR_PLAYER_RADIUS := 0.19
const PLAYER_HALF_HEIGHT := 0.89
const MAX_XR_DROP := 0.70
const XR_STEP_HEIGHT := 0.26
const XR_TREAD_CLEARANCE := 0.025
const XR_HOP_SPEED := 3.1
const FOUNTAIN := Vector3(-13.6, 0.0, -76.3)
const KALI_PC := Vector3(-43, 0.84, -122)
const KALI_DESK := Vector3(-43, 0.09, -122)
## Server racks stand in the free front-left corner beside the stage, backs to the
## side wall, fronts facing the room (+X). Floor height comes from a raycast.
const RACKS: Array = [["Lab services rack", "server_rack", Vector3(-46.2, -0.6, -123.55)], ["Recovery storage rack", "server_rack_1", Vector3(-46.2, -0.6, -122.35)]]
const RACK_YAW := PI / 2

var campus: Node3D
var training: CanvasLayer
var player: CharacterBody3D
var camera: Camera3D
var stations: Array[Dictionary] = []
var imported_props: Array[Node3D] = []
var ready_to_play: bool = false
var moving: bool = false
var pitch: float = 0.0
var overlay: CanvasLayer
var menu: PanelContainer
var pause_menu: Control
var menu_title: Label
var menu_body: Label
var menu_buttons: VBoxContainer
var prompt: Label
var loading: Label
var focus_overlay: CanvasLayer
var menu_shade: ColorRect
var contact_lights: Array[SpotLight3D] = []
var cinema: Node3D
var mouse_sensitivity := 1.0
var xr_mode := false
var xr_walk_basis := Basis.IDENTITY
var xr_move_axis := Vector2.ZERO
var xr_jump_requested := false
var xr_step_view_offset := 0.0
var _xr_tread_height := 0.0
var _xr_tread_direction := Vector3.ZERO
var _xr_tread_time := 0.0
var _xr_seat_movement_armed := false
var _grounded_position := Vector3.ZERO
var _has_grounded_position := false
var _closest: Dictionary = {}
var _load_bar: ProgressBar

func _ready() -> void:
	# Only the original (medium) campus is shipped in this edition.
	CampusQuality.override_preset = "medium"
	DisplayServer.window_set_title("ENSA Auditorium")
	_setup_inputs()
	_setup_environment()
	_build_player()
	_spawn(XR_START if xr_mode else START)
	training = TrainingUI.new()
	training.xr_mode = xr_mode
	training.name = "TrainingUI"
	add_child(training)
	training.capture_changed.connect(_set_capture)
	_build_overlay()
	focus_overlay = FocusOverlay.new()
	add_child(focus_overlay)
	if not xr_mode: _show_pause()
	_set_loading("Loading the auditorium…", 0.0)
	# Loading screen only: do not wait for the monitor between work slices.
	var vsync := DisplayServer.window_get_vsync_mode()
	if not xr_mode: DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var sections := await _load_sections()
	campus = CampusRuntime.new()
	campus.name = "CampusRuntime"
	campus.prepared_sections = sections
	campus.frame_budget_usec = 6000 if xr_mode else 30000
	campus.build_progress.connect(func(label: String, _stage: String, done: Variant, total: Variant):
		_set_loading(label + "…", 0.5 + 0.4 * (float(done) / float(total) if done != null and total != null and float(total) > 0.0 else 0.0)))
	add_child(campus)
	await campus.build()
	if not bool(campus.stats.get("ready", false)):
		_set_loading("The world could not load: " + campus.build_error, 0.0)
		return
	var occlusion = CampusOcclusion.new()
	campus.stats["occlusion"] = occlusion.install(campus)
	_set_loading("Placing the workstation, servers and fountain…", 0.92)
	await get_tree().process_frame
	_add_stations()
	for prop: Node3D in imported_props: _set_prop_light_layers(prop)
	cinema = AuditoriumCinema.new()
	add_child(cinema)
	cinema.install(self)
	# Where the D10 garden slab and its two basins were (east of the plaza palms).
	PlazaFountain.install(self, FOUNTAIN)
	training.set_exploration_visible(false)
	if not xr_mode: DisplayServer.window_set_vsync_mode(vsync)
	ready_to_play = true
	if is_instance_valid(pause_menu): pause_menu.set_ready(true)
	_set_loading("" if xr_mode else "Ready / choose Start exploration", 1.0)
	_spawn(XR_START if xr_mode else START)
	if xr_mode: _resume()
	print("AUDITORIUM_READY ", JSON.stringify({"build_seconds": campus.stats.get("build_seconds"), "meshes": campus.stats.get("mesh_nodes"), "stations": stations.size()}))
	if "--smoke-test" in OS.get_cmdline_user_args(): await _smoke_test()

## Reads the baked sections on a worker thread while the loading screen animates.
## One section at a time, without sub-threads: parallel mesh creation races inside
## the renderer's resource allocator (seen as random crashes), like the full game's loader.
func _load_sections() -> Array[PackedScene]:
	var paths := CampusQuality.chunk_paths()
	var result: Array[PackedScene] = []
	for index: int in range(paths.size()):
		var path: String = paths[index]
		if ResourceLoader.load_threaded_request(path, "PackedScene", false) != OK:
			push_error("Section could not be queued: " + path)
			continue
		while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await get_tree().process_frame
		var packed := ResourceLoader.load_threaded_get(path) as PackedScene
		if packed != null: result.append(packed)
		else: push_error("Section failed to load: " + path)
		_set_loading("Loading the auditorium… %d / %d" % [index + 1, paths.size()], 0.5 * (index + 1) / maxf(1.0, paths.size()))
	return result

func _set_loading(text: String, fraction: float) -> void:
	if is_instance_valid(loading):
		loading.text = text
		loading.visible = fraction < 1.0
	if is_instance_valid(pause_menu): pause_menu.set_loading(text)
	if is_instance_valid(_load_bar):
		_load_bar.value = fraction * 100.0
		_load_bar.visible = fraction < 1.0

# ---------- setup ----------

func _setup_inputs() -> void:
	var keys: Dictionary = {"move_forward": [KEY_W, KEY_Z, KEY_UP], "move_back": [KEY_S, KEY_DOWN], "move_left": [KEY_A, KEY_Q, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT], "run": [KEY_SHIFT], "jump": [KEY_SPACE], "interact": [KEY_E], "destinations": [KEY_TAB], "pause": [KEY_ESCAPE]}
	for action: String in keys:
		if not InputMap.has_action(action): InputMap.add_action(action)
		for code: int in keys[action]:
			var event := InputEventKey.new()
			event.physical_keycode = code
			InputMap.action_add_event(action, event)

func _setup_environment() -> void:
	if DisplayServer.get_name() == "headless": return
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	if xr_mode:
		environment.background_mode = Environment.BG_COLOR
		environment.background_color = Color("9eb9cb")
		environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	else:
		environment.background_mode = Environment.BG_SKY
		var sky := Sky.new()
		var sky_material := ProceduralSkyMaterial.new()
		sky_material.sky_top_color = Color("4d82a9")
		sky_material.sky_horizon_color = Color("c0d2da")
		sky_material.ground_horizon_color = Color("c0c8c4")
		sky.sky_material = sky_material
		environment.sky = sky
		environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("d3e3ed")
	environment.ambient_light_energy = 0.5 if xr_mode else 0.32
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 0.92
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -30, 0)
	sun.light_color = Color("fff0d5")
	sun.light_energy = 0.32
	sun.shadow_enabled = not xr_mode
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 45
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.12
	sun.shadow_normal_bias = 2.0
	sun.shadow_blur = 1.4
	sun.shadow_opacity = 0.88
	add_child(sun)
	# Auditorium interior fill (the cinema dims these when the screen is on).
	for p: Vector3 in [Vector3(-37, 5.4, -110), Vector3(-37, 5.4, -120)]:
		var light := OmniLight3D.new()
		light.position = p
		light.omni_range = 15
		light.light_energy = 1.2
		light.light_color = Color("fff4df")
		add_child(light)
	if xr_mode: return
	for setup: Array in [[Vector3(-36.2, 4.08, -105.0), Vector3(-36.2, 1.3, -105.5), 5.2, 0.36], [Vector3(-42.5, 5.2, -121.5), Vector3(-43, 0.5, -122), 6.5, 0.50], [Vector3(-44.4, 4.6, -122.9), Vector3(-46.0, -0.6, -122.9), 6.0, 0.45]]:
		var key := SpotLight3D.new()
		key.position = setup[0]
		key.spot_range = setup[2]
		key.spot_angle = 50.0
		key.spot_attenuation = 0.65
		key.light_energy = setup[3]
		key.light_color = Color("f5eddf")
		key.shadow_bias = 0.06
		key.shadow_normal_bias = 0.55
		key.shadow_blur = 1.8
		key.light_cull_mask = 2
		key.shadow_enabled = false
		add_child(key)
		key.look_at(setup[1], Vector3.UP)
		contact_lights.append(key)

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.floor_snap_length = 0.45
	player.floor_max_angle = deg_to_rad(48)
	player.safe_margin = 0.02
	var capsule := CapsuleShape3D.new()
	capsule.radius = XR_PLAYER_RADIUS if xr_mode else PLAYER_RADIUS
	capsule.height = PLAYER_HALF_HEIGHT * 2.0
	var collision := CollisionShape3D.new()
	collision.shape = capsule
	player.add_child(collision)
	add_child(player)
	camera = Camera3D.new()
	camera.name = "Eyes"
	camera.position.y = DESKTOP_EYE_OFFSET
	camera.fov = 78
	camera.near = 0.1
	camera.far = 180
	camera.current = true
	player.add_child(camera)

# ---------- stations ----------

func _add_stations() -> void:
	imported_props.append(ApprovedFurniture.place(self, "desk", KALI_DESK))
	var asset: Dictionary = ApprovedComputer.create(self, KALI_PC)
	if not asset.is_empty():
		var station: Node3D = asset["root"]
		station.name = "KaliWorkstation"
		imported_props.append(station)
		var marker := _station_marker(station, "Kali Linux workstation", asset["label_position"])
		stations.append({"name": "Kali Linux workstation", "node": station, "screen": asset["screen"], "label": marker, "kind": "pc", "asset": asset})
	for rack: Array in RACKS:
		var floor_position: Vector3 = rack[2]
		var hit := _ground(floor_position + Vector3.UP * 1.5, 3.0)
		if not hit.is_empty(): floor_position.y = hit["position"].y
		var prop: Node3D = ApprovedFurniture.place(self, rack[1], floor_position, RACK_YAW)
		if prop == null: continue
		imported_props.append(prop)
		var bounds: AABB = prop.get_meta("local_bounds")
		var target := prop.to_global(Vector3(0, 1.15, bounds.end.z + 0.04))
		var marker := _station_marker(prop, str(rack[0]), floor_position + Vector3(0, 2.25, 0))
		stations.append({"name": rack[0], "node": prop, "screen": target, "label": marker, "kind": "server", "model": rack[1]})

func _station_marker(parent: Node3D, title: String, world_position: Vector3) -> Label3D:
	var marker := Label3D.new()
	marker.text = title
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.font_size = 30
	marker.pixel_size = 0.004
	marker.modulate = Color("69efd0")
	parent.add_child(marker)
	marker.global_position = world_position
	return marker

func _set_prop_light_layers(node: Node) -> void:
	if node is GeometryInstance3D: (node as GeometryInstance3D).layers = 3
	for child: Node in node.get_children(): _set_prop_light_layers(child)

func _ground(from: Vector3, depth: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * depth, 1)
	return get_world_3d().direct_space_state.intersect_ray(query)

func _show_server_info(station: Dictionary) -> void:
	var role: String = "Hosts the lab services used by the Kali workstation on this stage." if station["model"] == "server_rack" else "Stores the approved recovery baseline and the evidence archive."
	var use_key := "A / right trigger" if xr_mode else "E"
	var body: String = role + "\n\nStatus: online · 2 × 10 GbE uplinks · RAID healthy\nTemperature: 24 °C · Power: redundant feeds\n\nUse %s at the teaching desk to open the workstation." % use_key
	_show_menu(str(station["name"]).to_upper(), body)

# ---------- loop ----------

func _physics_process(delta: float) -> void:
	if not ready_to_play: return
	var hop := xr_jump_requested
	xr_jump_requested = false
	if cinema.is_seated():
		if not xr_mode or not moving: return
		if xr_move_axis.length() < 0.20: _xr_seat_movement_armed = true
		if not hop and (not _xr_seat_movement_armed or xr_move_axis.length() < 0.55): return
		cinema.stand_up()
	_xr_seat_movement_armed = false
	var axis := Vector2.ZERO
	if moving and not training.terminal_open:
		axis = xr_move_axis if xr_mode else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var walk_basis := xr_walk_basis if xr_mode else player.global_basis
	var direction := walk_basis * Vector3(axis.x, 0, axis.y)
	direction.y = 0
	direction = direction.normalized()
	var speed: float = 7.0 if Input.is_action_pressed("run") else 4.0
	if xr_mode: speed = 2.2 * axis.length()
	player.velocity.x = direction.x * speed
	player.velocity.z = direction.z * speed
	if not player.is_on_floor(): player.velocity.y -= 22.0 * delta
	if xr_mode and moving and hop and player.is_on_floor(): player.velocity.y = XR_HOP_SPEED
	if not xr_mode and moving and player.is_on_floor() and Input.is_action_just_pressed("jump"): player.velocity.y = 6.3
	var motion := Vector3(player.velocity.x, 0, player.velocity.z) * delta
	var height_before := player.global_position.y
	var supported_step := false
	if xr_mode:
		supported_step = _hold_xr_step(direction, delta)
		if not supported_step and player.is_on_floor() and player.velocity.y <= 0.0 and not motion.is_zero_approx():
			supported_step = _try_xr_step(motion, speed)
	elif not motion.is_zero_approx() and player.is_on_floor() and player.velocity.y <= 0.0:
		if player.test_move(player.global_transform, motion):
			var raised := player.global_transform.translated(Vector3.UP * 0.28)
			if not player.test_move(raised, motion): player.position.y += 0.28
	var snap_length := player.floor_snap_length
	if supported_step:
		player.velocity.y = 0.0
		player.floor_snap_length = 0.0
	player.move_and_slide()
	if supported_step: player.floor_snap_length = snap_length
	if xr_mode:
		var descent := height_before - player.global_position.y
		if player.is_on_floor() and descent > 0.035 and descent <= XR_STEP_HEIGHT:
			xr_step_view_offset = -minf(descent * 0.5, 0.065)
		if _has_grounded_position and player.global_position.y < _grounded_position.y - MAX_XR_DROP:
			player.global_position = _grounded_position + Vector3.UP * 0.02
			player.velocity = Vector3.ZERO
			xr_step_view_offset = 0.0
		elif player.is_on_floor() and xr_can_step(Vector3.ZERO):
			_grounded_position = player.global_position
			_has_grounded_position = true
	if player.position.y < -10: _spawn(XR_START if xr_mode else START)

func _try_xr_step(motion: Vector3, speed: float) -> bool:
	var from := player.global_transform
	var direction := motion.normalized()
	if not player.test_move(from, motion + direction * XR_TREAD_CLEARANCE, null, player.safe_margin):
		return false
	var foot := player.global_position - Vector3.UP * PLAYER_HALF_HEIGHT
	var ahead := foot + motion + direction * (XR_PLAYER_RADIUS + XR_TREAD_CLEARANCE)
	var floor := _xr_floor_probe(ahead + Vector3.UP * XR_STEP_HEIGHT, XR_STEP_HEIGHT - 0.025)
	if floor.is_empty() or (floor.normal as Vector3).y < 0.96: return false
	var rise: float = floor.position.y - foot.y
	var step := Vector3.UP * (rise + XR_TREAD_CLEARANCE)
	if player.test_move(from, step) or player.test_move(from.translated(step), motion): return false
	_xr_tread_height = floor.position.y
	_xr_tread_direction = direction
	_xr_tread_time = clampf((XR_PLAYER_RADIUS + 0.08) / maxf(speed, 0.1), 0.20, 0.80)
	player.position.y += step.y
	xr_step_view_offset = minf(rise * 0.5, 0.065)
	return true

func _hold_xr_step(direction: Vector3, delta: float) -> bool:
	if _xr_tread_time <= 0.0: return false
	_xr_tread_time -= delta
	if _xr_tread_time > 0.0 and _xr_tread_direction.dot(direction) > 0.4:
		var foot := player.global_position - Vector3.UP * PLAYER_HALF_HEIGHT
		var floor := _xr_floor_probe(foot + Vector3.UP * XR_TREAD_CLEARANCE, XR_TREAD_CLEARANCE * 3.0)
		if floor.is_empty() or absf(float(floor.position.y) - _xr_tread_height) > XR_TREAD_CLEARANCE:
			return true
	_xr_tread_time = 0.0
	player.apply_floor_snap()
	return false

func _xr_floor_probe(from: Vector3, depth: float) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * depth, 1, [player.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(ray)

func xr_can_step(motion: Vector3) -> bool:
	var ahead := player.global_position + motion
	var ray_start := ahead + Vector3.UP * (0.34 - PLAYER_HALF_HEIGHT)
	var ray := PhysicsRayQueryParameters3D.create(
		ray_start, ahead - Vector3.UP * (PLAYER_HALF_HEIGHT + MAX_XR_DROP), 1, [player.get_rid()]
	)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return not hit.is_empty() and (hit.normal as Vector3).y >= cos(player.floor_max_angle)

func _process(_delta: float) -> void:
	if not ready_to_play: return
	if xr_mode and not moving:
		# The selected target can reference a station's persistent data.
		_closest = {}
		return
	_closest = InteractionTarget.find(camera, player, stations)
	var door_target: Dictionary = campus.door_system.get_target(camera, player, 2.0)
	if not door_target.is_empty() and (_closest.is_empty() or camera.global_position.distance_to(door_target.screen) < camera.global_position.distance_to(_closest.screen)):
		_closest = door_target
	if is_instance_valid(cinema):
		var cinema_target: Dictionary = cinema.find_target(camera, player)
		if not cinema_target.is_empty() and (_closest.is_empty() or camera.global_position.distance_to(cinema_target.screen) < camera.global_position.distance_to(_closest.screen)):
			_closest = cinema_target
	for station: Dictionary in stations:
		(station["label"] as Label3D).visible = false
	prompt.visible = false
	var show_focus: bool = moving and not training.terminal_open and not _menu_visible() and not _closest.is_empty()
	for door: Node3D in campus.door_system.doors:
		door.set_focused(show_focus and _closest.get("node") == door)
	if xr_mode: return
	var focus_distance: float = camera.global_position.distance_to(_closest["screen"]) if not _closest.is_empty() else 0.0
	focus_overlay.update_target(camera, _closest, focus_distance, show_focus)
	var nearest_light: SpotLight3D
	var light_distance: float = 7.0
	for key: SpotLight3D in contact_lights:
		var distance: float = player.position.distance_to(key.position)
		if distance < light_distance:
			nearest_light = key
			light_distance = distance
	for key: SpotLight3D in contact_lights:
		key.shadow_enabled = key == nearest_light

func _unhandled_input(event: InputEvent) -> void:
	if not ready_to_play: return
	if not xr_mode and event is InputEventMouseMotion and moving and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.rotate_y(-event.relative.x * 0.0024 * mouse_sensitivity)
		pitch = clampf(pitch - event.relative.y * 0.0024 * mouse_sensitivity, -1.35, 1.35)
		camera.rotation.x = pitch
	if training.terminal_open: return
	if event.is_action_pressed("interact") and moving and not _closest.is_empty():
		match str(_closest.get("kind", "pc")):
			"door": _closest.node.toggle(player)
			"remote", "seat": cinema.interact(_closest)
			"server": _show_server_info(_closest)
			_: training.open_terminal()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("destinations"):
		_show_destinations()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		if _menu_visible():
			_resume()
		elif not xr_mode:
			_show_pause()

# ---------- menus ----------

func _set_capture(captured: bool) -> void:
	moving = captured and ready_to_play and not _menu_visible()
	if not moving:
		xr_move_axis = Vector2.ZERO
		xr_jump_requested = false
	if is_instance_valid(menu_shade): menu_shade.visible = menu.visible
	if is_instance_valid(focus_overlay) and not moving: focus_overlay.clear_target()
	if is_instance_valid(campus) and is_instance_valid(campus.door_system):
		if not moving:
			for door: Node3D in campus.door_system.doors: door.set_focused(false)
		campus.door_system.process_mode = Node.PROCESS_MODE_DISABLED if _menu_visible() or training.terminal_open else Node.PROCESS_MODE_INHERIT
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if moving and not xr_mode else Input.MOUSE_MODE_VISIBLE

func _resume() -> void:
	if not ready_to_play: return
	menu.hide()
	if is_instance_valid(pause_menu): pause_menu.hide_menu()
	_set_capture(true)

func _spawn(destination: String) -> void:
	if is_instance_valid(cinema): cinema.leave_seat()
	var center := AuditoriumCinema.FRONT_AISLE if destination == XR_START else SPAWNS[destination] as Vector3
	player.global_position = center
	_has_grounded_position = false
	_xr_tread_time = 0.0
	xr_step_view_offset = 0.0
	_xr_seat_movement_armed = false
	xr_jump_requested = false
	player.velocity = Vector3.ZERO
	var target := AuditoriumCinema.SCREEN_CENTER if destination == XR_START else LOOK_AT[destination] as Vector3
	target.y = player.global_position.y
	player.look_at(target, Vector3.UP)
	pitch = -0.4 if destination == "Auditorium stage / Kali PC" else 0.0
	camera.rotation.x = pitch

func _build_overlay() -> void:
	overlay = CanvasLayer.new()
	overlay.layer = 10
	add_child(overlay)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(root)
	menu_shade = ColorRect.new()
	menu_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_shade.color = Color(0.008, 0.014, 0.022, 0.57)
	menu_shade.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(menu_shade)
	if not xr_mode:
		pause_menu = PauseMenu.new()
		pause_menu.launcher_available = false
		pause_menu.name = "AuditoriumPauseMenu"
		root.add_child(pause_menu)
		pause_menu.configure(training)
		pause_menu.resume_requested.connect(_resume)
		pause_menu.destinations_requested.connect(_show_destinations)
		pause_menu.destination_requested.connect(_travel)
		pause_menu.quit_requested.connect(func(): get_tree().quit())
	else:
		loading = Label.new()
		loading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		loading.add_theme_font_size_override("font_size", 24)
		root.add_child(loading)
		loading.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		loading.offset_left = -300
		loading.offset_right = 300
	_load_bar = ProgressBar.new()
	_load_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_load_bar.offset_left = -260
	_load_bar.offset_right = 260
	_load_bar.offset_top = -46
	_load_bar.offset_bottom = -30
	_load_bar.show_percentage = false
	root.add_child(_load_bar)
	prompt = Label.new()
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	root.add_child(prompt)
	menu = PanelContainer.new()
	menu.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	menu.offset_left = -335
	menu.offset_right = 335
	menu.offset_top = -230
	menu.offset_bottom = 230
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.028, 0.045, 0.057, 0.97)
	style.border_color = Color(0.46, 0.65, 0.70, 0.27)
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	style.set_content_margin_all(28)
	menu.add_theme_stylebox_override("panel", style)
	root.add_child(menu)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 17)
	menu.add_child(column)
	menu_title = Label.new()
	menu_title.add_theme_font_size_override("font_size", 26)
	menu_title.add_theme_color_override("font_color", Color("81f0d2"))
	column.add_child(menu_title)
	menu_body = Label.new()
	menu_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	menu_body.add_theme_font_size_override("font_size", 17)
	column.add_child(menu_body)
	menu_buttons = VBoxContainer.new()
	menu_buttons.add_theme_constant_override("separation", 8)
	column.add_child(menu_buttons)
	menu.hide()

func _button(title: String, action: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 39
	button.pressed.connect(action)
	menu_buttons.add_child(button)

func _menu_visible() -> bool:
	return (is_instance_valid(menu) and menu.visible) or (is_instance_valid(pause_menu) and pause_menu.visible)

func _show_pause() -> void:
	menu.hide()
	pause_menu.show_pause(not ready_to_play)
	_set_capture(false)

func _show_menu(title: String, body: String) -> void:
	if is_instance_valid(pause_menu): pause_menu.hide_menu()
	menu_title.text = title
	menu_body.text = body
	menu_body.visible = not body.is_empty()
	for button: Node in menu_buttons.get_children():
		menu_buttons.remove_child(button)
		button.queue_free()
	_button("Back to exploring", _resume)
	if not xr_mode: _button("Destinations", _show_destinations)
	menu.show()
	_set_capture(false)

func _show_destinations() -> void:
	if not ready_to_play: return
	if xr_mode:
		_show_menu("Go to", "")
		for destination: String in [XR_START, "Auditorium stage / Kali PC", "Auditorium rear aisle", START]:
			_button(destination, _travel.bind(destination))
		return
	menu.hide()
	var names: Array[String] = []
	names.assign(SPAWNS.keys())
	pause_menu.show_destinations(names)
	_set_capture(false)

func _travel(destination: String) -> void:
	_spawn(destination)
	_resume()

# ---------- smoke test (--smoke-test) ----------

func _smoke_test() -> void:
	var report := {}
	var auto_started := moving and not _menu_visible() and not is_instance_valid(pause_menu)
	var destinations := SPAWNS.keys()
	if xr_mode: destinations.push_front(XR_START)
	for destination: String in destinations:
		_spawn(destination)
		for _frame: int in range(45): await get_tree().physics_frame
		report[destination] = {"on_floor": player.is_on_floor(), "height": snappedf(player.position.y, 0.01)}
	var grounded := true
	for value: Dictionary in report.values(): grounded = grounded and bool(value["on_floor"])
	var extras := {}
	if xr_mode:
		extras["opens_directly_in_room"] = auto_started and report[XR_START]["on_floor"]
		_show_destinations()
		extras["opens_destinations"] = _menu_visible() and not moving
		_travel(XR_START)
		extras["destination_resumes_play"] = moving and not _menu_visible()
	if "--check-browser" in OS.get_cmdline_user_args():
		# Release check: the Kali browser starts the bundled Chromium, and the
		# Blackout lab finds its bundled Python.
		training.open_terminal()
		var desktop: Control = training.get("_desktop")
		desktop.open_browser("about:blank")
		for _frame: int in range(120): await get_tree().process_frame
		extras["browser"] = desktop.get("_web_browser") != null
		extras["browser_error"] = load("res://scripts/web_runtime.gd").last_error
		var python_out: Array = []
		var python := OS.get_executable_path().get_base_dir().path_join("python/python.exe")
		extras["python"] = FileAccess.file_exists(python) and OS.execute(python, ["-I", "-S", "-c", "import ast, itertools, json; print('ok')"], python_out) == 0
		training.close_terminal()
	var result := {"destinations": report, "stations": stations.size(), "fountain": get_node_or_null("PlazaFountain") != null, "build_seconds": campus.stats.get("build_seconds"), "checks": extras, "passed": grounded and stations.size() == 3 and not extras.values().has(false)}
	print("AUDITORIUM_SMOKE ", JSON.stringify(result))
	get_tree().quit(0 if result["passed"] else 1)
