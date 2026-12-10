extends Node3D
## Auditorium cinema: a remote on the stage lip, five sittable front-row seats,
## and the large projection screen turned into a cinema screen.
## Kept off the mission station list so incident-response checks stay at 5 stations.
## Cheap by design: the screen viewport renders only while cinema mode is on.

const InteractionTarget = preload("res://scripts/interaction_target.gd")
const WebRuntime = preload("res://scripts/web_runtime.gd")

const SCREEN_CENTER := Vector3(-37.0, 3.125, -124.33)
const SCREEN_SIZE := Vector2(5.30, 3.15)
const QUEST_VIDEO_SIZE := Vector2i(960, 540)
const FRONT_FLOOR_Y := -0.677
const FRONT_AISLE := Vector3(-37.0, FRONT_FLOOR_Y + 1.0, -119.95)
## Row 01 seats nearest the centre aisle (seats 003, 002, 001 | 010, 011).
const SEATS: Array[Vector3] = [
	Vector3(-39.463, -0.07, -118.99), Vector3(-38.762, -0.07, -119.00), Vector3(-38.061, -0.07, -119.01),
	Vector3(-35.939, -0.07, -119.01), Vector3(-35.238, -0.07, -119.00)]
const REMOTE_HOME := Vector3(-37.0, 0.1, -121.15)
const AUDITORIUM := AABB(Vector3(-47.5, -2.0, -126.0), Vector3(21.0, 12.0, 20.0))
const VIDEO_EXT := ["ogv"]
const REMOTE_MODEL := "res://assets/props/cinema/telecommande.glb"

var game: Node3D
var targets: Array[Dictionary] = []
var remote_held := false
var _remote_return_notice_until := 0
var seated := false
var seat_index := -1
var _seat_visuals: Array[MeshInstance3D] = []
var _seat_tween: Tween
var cinema_on := false
var lights_dimmed := false

var _remote_world: Node3D
var _remote_target: Dictionary = {}
var _remote_hand: Node3D
var _screen: MeshInstance3D
var _viewport: SubViewport
var _video: VideoStreamPlayer
var _home: Control
var _now_title: Label
var _now_sub: Label
var _clock: Label
var _light_energy: Dictionary = {}
var _ui: CanvasLayer
var _panel: PanelContainer
var _hint: Label
var _hint_timer := 0.0
var _video_list: ItemList
var _video_paths: Array[String] = []
var _power_button: Button
var _lights_button: Button
var _play_button: Button
var _url: LineEdit
var _file_dialog: FileDialog
var _volume: HSlider
## Embedded Chromium (gdcef GDExtension in res://cef_artifacts). Started lazily on
## the first web request so the campus pays nothing until someone opens YouTube.
var _cef: Node
var _browser: Object
var _web_rect: TextureRect
var _web_error := ""
var _controlling := false
var _mouse_down := false
var _mute_button: Button
## Full-screen view of the big screen (F): the picture fills the monitor and the
## mouse/keyboard drive the web page directly. Esc leaves it.
var _fullscreen := false
var _full_layer: CanvasLayer
var _full_view: TextureRect
var _full_hint: Label
var _full_status: Label
var _full_footer: HBoxContainer
var _fullscreen_return_button: Button
var _full_hint_timer := 0.0
var _window_mode_before := DisplayServer.WINDOW_MODE_WINDOWED
var _quest_player: Object
var _quest_playing := false
var _quest_texture: ImageTexture
var _quest_frame_timer := 0.0
var _quest_wait := 0.0

func install(owner_game: Node3D) -> void:
	game = owner_game
	if game.xr_mode and Engine.has_singleton("QuestCinema"):
		_quest_player = Engine.get_singleton("QuestCinema")
	name = "AuditoriumCinema"
	_build_remote()
	_build_seats()
	_build_screen()
	_build_ui()
	_set_cinema(false)

# ---------- world props ----------

func _build_remote() -> void:
	var home := REMOTE_HOME
	var hit := _ground(Vector3(REMOTE_HOME.x, 2.0, REMOTE_HOME.z), 3.0)
	if not hit.is_empty(): home.y = float(hit.position.y) + 0.012
	_remote_world = Node3D.new()
	_remote_world.name = "CinemaRemote"
	add_child(_remote_world)
	_remote_world.global_position = home
	_remote_world.rotation.y = 0.35
	var pad := MeshInstance3D.new()
	var pad_mesh := CylinderMesh.new()
	pad_mesh.top_radius = 0.16
	pad_mesh.bottom_radius = 0.16
	pad_mesh.height = 0.01
	pad_mesh.radial_segments = 20
	pad.mesh = pad_mesh
	pad.material_override = _unshaded(Color(0.25, 0.9, 0.85, 0.35), true)
	_remote_world.add_child(pad)
	_remote_world.add_child(_remote_mesh())
	_remote_world.set_meta("local_bounds", AABB(Vector3(-0.17, -0.02, -0.17), Vector3(0.34, 0.14, 0.34)))
	var label := Label3D.new()
	label.text = "CINEMA REMOTE"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 26
	label.pixel_size = 0.004
	label.modulate = Color("69efd0")
	label.position = Vector3(0, 0.32, 0)
	_remote_world.add_child(label)
	_remote_target = {"name":"Cinema remote", "node":_remote_world, "screen":home + Vector3(0, 0.04, 0), "kind":"remote", "prompt":"Press E to take remote"}
	targets.append(_remote_target)
	_remote_hand = _remote_mesh()
	_remote_hand.name = "RemoteInHand"
	game.camera.add_child(_remote_hand)
	_remote_hand.position = Vector3(0.30, -0.27, -0.62)
	_remote_hand.rotation = Vector3(0.55, -0.35, 0.0)
	_remote_hand.scale = Vector3.ONE * 0.8
	_remote_hand.visible = false

## The user's remote model has ~97 parts; merge them once into one mesh with one
## surface per material (8 draw calls) and share it between stage and hand copies.
static var _merged_remote: ArrayMesh

func _remote_mesh() -> Node3D:
	if _merged_remote == null and ResourceLoader.exists(REMOTE_MODEL):
		var scene := load(REMOTE_MODEL) as PackedScene
		if scene != null: _merged_remote = _merge_meshes(scene.instantiate())
	if _merged_remote != null:
		var model := MeshInstance3D.new()
		model.name = "RemoteModel"
		model.mesh = _merged_remote
		model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var holder := Node3D.new()
		holder.add_child(model)
		return holder
	return _box_remote()

static func _merge_meshes(source: Node3D) -> ArrayMesh:
	var tools: Dictionary = {}
	for node: Node in source.find_children("*", "MeshInstance3D", true, false):
		var part := node as MeshInstance3D
		if part.mesh == null: continue
		var xf: Transform3D = _relative_transform(part, source)
		for i: int in part.mesh.get_surface_count():
			var mat: Material = part.get_active_material(i)
			if not tools.has(mat):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[mat] = st
			(tools[mat] as SurfaceTool).append_from(part.mesh, i, xf)
	var merged := ArrayMesh.new()
	for mat: Variant in tools:
		var st := tools[mat] as SurfaceTool
		st.set_material(mat)
		merged = st.commit(merged)
	source.free()
	return merged if merged.get_surface_count() > 0 else null

static func _relative_transform(node: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D: xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf

func _box_remote() -> Node3D:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.05, 0.022, 0.17)
	body.mesh = box
	body.position.y = 0.011
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.07, 0.075, 0.08)
	mat.roughness = 0.5
	body.material_override = mat
	root.add_child(body)
	var buttons := [[Vector3(0, 0.023, -0.06), Color(0.95, 0.2, 0.2)], [Vector3(0, 0.023, -0.02), Color(0.3, 0.95, 0.85)], [Vector3(0, 0.023, 0.02), Color(0.85, 0.88, 0.9)]]
	for spec: Array in buttons:
		var cap := MeshInstance3D.new()
		var cap_mesh := BoxMesh.new()
		cap_mesh.size = Vector3(0.022, 0.004, 0.014)
		cap.mesh = cap_mesh
		cap.position = spec[0]
		cap.material_override = _unshaded(spec[1], false)
		root.add_child(cap)
	for child: Node in root.get_children():
		(child as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root

func _build_seats() -> void:
	for i: int in SEATS.size():
		var marker := Node3D.new()
		marker.name = "CinemaSeat%d" % (i + 1)
		add_child(marker)
		marker.global_position = SEATS[i]
		marker.set_meta("local_bounds", AABB(Vector3(-0.34, -0.6, -0.37), Vector3(0.68, 1.2, 0.74)))
		targets.append({"name":"Front-row seat %d" % (i + 1), "node":marker, "screen":SEATS[i] + Vector3(0, -0.15, 0), "kind":"seat", "seat":i, "prompt":"Press E to sit"})
		var chair: MeshInstance3D = game.campus.cinema_seat_meshes.get(game.campus.CINEMA_SEATS[i])
		var visual: MeshInstance3D
		if is_instance_valid(chair):
			# The original static chair collider stays on the campus mesh.
			visual = MeshInstance3D.new()
			visual.name = "SeatVisual"
			visual.mesh = chair.mesh
			for surface: int in chair.mesh.get_surface_count():
				visual.set_surface_override_material(surface, chair.get_surface_override_material(surface))
			visual.cast_shadow = chair.cast_shadow
			visual.layers = chair.layers
			visual.lod_bias = chair.lod_bias
			marker.add_child(visual)
			visual.global_transform = chair.global_transform
			visual.set_meta("rest_pose", visual.transform)
			chair.hide()
		_seat_visuals.append(visual)

func _build_screen() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "CinemaViewport"
	_viewport.size = QUEST_VIDEO_SIZE if game.xr_mode else Vector2i(1280, 720)
	_viewport.disable_3d = true
	_viewport.transparent_bg = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	var root := Control.new()
	_viewport.add_child(root)
	root.position = Vector2.ZERO
	root.size = Vector2(_viewport.size)
	var bg := ColorRect.new()
	bg.color = Color(0.01, 0.012, 0.018)
	root.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_home = VBoxContainer.new()
	_home.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(_home)
	_home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var title := _screen_label("ENSA CINEMA", 96, Color("69efd0"))
	_home.add_child(title)
	_now_title = _screen_label("Grab a seat", 46, Color("edf5f7"))
	_home.add_child(_now_title)
	_now_sub = _screen_label(_remote_help(), 28, Color("9fb3bf"))
	_home.add_child(_now_sub)
	_clock = _screen_label("", 30, Color("5d7480"))
	_home.add_child(_clock)
	_video = VideoStreamPlayer.new()
	_video.expand = true
	_video.visible = false
	_video.finished.connect(_on_video_finished)
	root.add_child(_video)
	_video.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_web_rect = TextureRect.new()
	_web_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_web_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_web_rect.visible = false
	root.add_child(_web_rect)
	_web_rect.position = Vector2.ZERO
	_web_rect.size = Vector2(_viewport.size)
	_screen = MeshInstance3D.new()
	_screen.name = "CinemaScreen"
	var quad := QuadMesh.new()
	quad.size = SCREEN_SIZE
	_screen.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = _viewport.get_texture()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_screen.material_override = mat
	_screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_screen)
	_screen.global_position = SCREEN_CENTER

func _screen_label(text: String, size_px: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size_px)
	label.add_theme_color_override("font_color", color)
	return label

# ---------- remote panel ----------

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 14
	add_child(_ui)
	_hint = Label.new()
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_hint.offset_left = -360
	_hint.offset_right = 360
	_hint.offset_top = 84
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override("font_size", 18)
	_hint.add_theme_color_override("font_color", Color("81f0d2"))
	_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_hint.add_theme_constant_override("outline_size", 5)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_hint)
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_panel.offset_left = -360
	_panel.offset_right = -24
	_panel.offset_top = -300
	_panel.offset_bottom = 300
	if game.xr_mode:
		_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		_panel.offset_left = -355
		_panel.offset_right = 355
		_panel.offset_top = -265
		_panel.offset_bottom = 265
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.028, 0.045, 0.057, 0.95)
	style.border_color = Color(0.32, 0.85, 0.80, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	_panel.add_theme_stylebox_override("panel", style)
	_panel.visible = false
	_ui.add_child(_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 7)
	_panel.add_child(col)
	var head := Label.new()
	head.text = "CINEMA REMOTE"
	head.add_theme_font_size_override("font_size", 22)
	head.add_theme_color_override("font_color", Color("81f0d2"))
	col.add_child(head)
	var row := HBoxContainer.new()
	col.add_child(row)
	_power_button = _btn(row, "Cinema: OFF", func(): _set_cinema(not cinema_on))
	_lights_button = _btn(row, "Lights: ON", func(): _set_lights_dimmed(not lights_dimmed))
	var local_heading := _section("VIDEO ON THE SCREEN (.ogv)")
	col.add_child(local_heading)
	_video_list = ItemList.new()
	_video_list.custom_minimum_size.y = 96
	_video_list.item_selected.connect(func(i: int): _play_file(_video_paths[i]))
	col.add_child(_video_list)
	var vrow := HBoxContainer.new()
	col.add_child(vrow)
	_btn(vrow, "Browse file…", _browse)
	_play_button = _btn(vrow, "Pause", _toggle_pause)
	_btn(vrow, "Stop", _stop_video)
	var vol_row := HBoxContainer.new()
	col.add_child(vol_row)
	var vol_label := Label.new()
	vol_label.text = "Volume"
	vol_row.add_child(vol_label)
	_volume = HSlider.new()
	_volume.min_value = 0
	_volume.max_value = 1
	_volume.step = 0.05
	_volume.value = 0.8
	_volume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_volume.value_changed.connect(func(v: float): _video.volume = v)
	vol_row.add_child(_volume)
	var web_heading := _section("YOUTUBE / BROWSER")
	col.add_child(web_heading)
	_url = LineEdit.new()
	_url.placeholder_text = "Paste a YouTube video link" if game.xr_mode else "Search YouTube or paste a link"
	if game.xr_mode:
		_url.custom_minimum_size.y = 42
		_url.add_theme_font_size_override("font_size", 19)
	_url.text_submitted.connect(func(_t: String): _open_web(game.xr_mode))
	col.add_child(_url)
	var wrow := HBoxContainer.new()
	col.add_child(wrow)
	_btn(wrow, "Open YouTube" if game.xr_mode else "YouTube", func(): _open_web(true))
	_btn(wrow, "Open website" if game.xr_mode else "Open link", func(): _open_web(false))
	if game.xr_mode: _btn(wrow, "Type or paste link", _open_url_keyboard)
	if not game.xr_mode:
		var nrow := HBoxContainer.new()
		col.add_child(nrow)
		_btn(nrow, "Back", _web_back)
		_btn(nrow, "Reload", _web_reload)
		_mute_button = _btn(nrow, "Mute", _toggle_mute)
	var crow := HBoxContainer.new()
	col.add_child(crow)
	if not game.xr_mode: _btn(crow, "Use mouse on screen  [C]", _start_control)
	_btn(crow, "Full screen" if game.xr_mode else "Full screen  [F]", _enter_fullscreen)
	if game.xr_mode: _btn(crow, "Close YouTube", _close_youtube)
	var tip := Label.new()
	tip.text = "Web plays on the big screen. C: click / scroll / type on it." if web_supported() else "Web opens in your system browser (Alt+Tab back)."
	if game.xr_mode: tip.text = "Right trigger or A to select. YouTube video links play full screen here."
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_theme_font_size_override("font_size", 13)
	tip.add_theme_color_override("font_color", Color("8aa0ad"))
	col.add_child(tip)
	var brow := HBoxContainer.new()
	col.add_child(brow)
	var return_button := _btn(brow, "Return remote [X]" if game.xr_mode else "Put remote back", _return_remote)
	if game.xr_mode: return_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_btn(brow, "Close [B]" if game.xr_mode else "Close [R]", _close_panel)
	if game.xr_mode:
		tip.hide()
		col.move_child(brow, 1)
		col.move_child(web_heading, 2)
		col.move_child(_url, 3)
		col.move_child(wrow, 4)
		col.move_child(crow, 5)
		var extras := ScrollContainer.new()
		extras.size_flags_vertical = Control.SIZE_EXPAND_FILL
		extras.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		col.add_child(extras)
		var local_video := VBoxContainer.new()
		local_video.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		local_video.add_theme_constant_override("separation", 7)
		extras.add_child(local_video)
		for control: Control in [row, local_heading, _video_list, vrow, vol_row]:
			control.reparent(local_video, false)
	_file_dialog = FileDialog.new()
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.filters = PackedStringArray(["*.ogv ; Ogg Theora video"])
	_file_dialog.use_native_dialog = not game.xr_mode
	_file_dialog.title = "Pick a video for the cinema screen"
	_file_dialog.file_selected.connect(_play_file)
	_ui.add_child(_file_dialog)
	_full_layer = CanvasLayer.new()
	_full_layer.layer = 30
	_full_layer.visible = false
	add_child(_full_layer)
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full_layer.add_child(black)
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_full_view = TextureRect.new()
	_full_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_full_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_full_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full_layer.add_child(_full_view)
	_full_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_full_hint = Label.new()
	_full_hint.text = "B  Back to auditorium   ·   A / Right trigger  Player controls" if game.xr_mode else "Full screen  ·  Esc: back to the auditorium"
	_full_hint.add_theme_font_size_override("font_size", 18)
	_full_hint.add_theme_color_override("font_color", Color("81f0d2"))
	_full_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_full_hint.add_theme_constant_override("outline_size", 5)
	_full_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full_layer.add_child(_full_hint)
	_full_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_full_hint.offset_left = -260
	_full_hint.offset_right = 260
	_full_hint.offset_top = 18
	_full_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if game.xr_mode:
		_full_view.offset_top = 28
		_full_view.offset_bottom = -64
		_full_hint.hide()
		_full_footer = HBoxContainer.new()
		_full_layer.add_child(_full_footer)
		_full_footer.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_full_footer.offset_left = -340
		_full_footer.offset_right = 340
		_full_footer.offset_top = -58
		_full_footer.offset_bottom = -12
		_full_footer.add_theme_constant_override("separation", 14)
		_btn(_full_footer, "Back to room [B]", _exit_fullscreen)
		_btn(_full_footer, "Close YouTube", _close_youtube)
		_fullscreen_return_button = _btn(_full_footer, "Return remote [X]", _return_remote)
		_fullscreen_return_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		_full_status = Label.new()
		_full_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_full_status.add_theme_font_size_override("font_size", 18)
		_full_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_full_layer.add_child(_full_status)
		_full_status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		_full_status.offset_left = -450
		_full_status.offset_right = 450

func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color("69efd0"))
	return l

func _btn(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 34
	if game.xr_mode:
		b.custom_minimum_size.y = 42
		b.add_theme_font_size_override("font_size", 19)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	parent.add_child(b)
	return b

# ---------- interaction API used by main.gd ----------

func find_target(camera: Camera3D, player: CharacterBody3D) -> Dictionary:
	if seated or not AUDITORIUM.has_point(player.global_position): return {}
	return InteractionTarget.find(camera, player, targets)

func interact(target: Dictionary) -> void:
	match str(target.get("kind", "")):
		"remote": _take_remote()
		"seat": _sit(int(target["seat"]))

func is_seated() -> bool:
	return seated

func panel_open() -> bool:
	return is_instance_valid(_panel) and _panel.visible

func is_fullscreen() -> bool:
	return _fullscreen

func remote_just_returned() -> bool:
	return Time.get_ticks_msec() < _remote_return_notice_until

func _input(event: InputEvent) -> void:
	if _fullscreen:
		_fullscreen_input(event)
		return
	if not _controlling: return
	get_viewport().set_input_as_handled()
	if event is InputEventKey:
		if event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			_stop_control()
		elif _browser != null:
			_browser.set_key_pressed(event.unicode if event.unicode != 0 else event.keycode, event.pressed, event.shift_pressed, event.alt_pressed, event.is_command_or_control_pressed())
	elif event is InputEventMouseMotion:
		var px: Variant = _screen_pixel(event.position)
		if px != null and _browser != null:
			if _mouse_down: _browser.set_mouse_left_down()
			_browser.set_mouse_moved(int(px.x), int(px.y))
	elif event is InputEventMouseButton and _browser != null:
		var px: Variant = _screen_pixel(event.position)
		if px == null:
			if event.pressed and event.button_index == MOUSE_BUTTON_RIGHT: _stop_control()
			return
		_browser.set_mouse_moved(int(px.x), int(px.y))
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed: _browser.set_mouse_wheel_vertical(2)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed: _browser.set_mouse_wheel_vertical(-2)
			MOUSE_BUTTON_LEFT:
				_mouse_down = event.pressed
				if event.pressed: _browser.set_mouse_left_down()
				else: _browser.set_mouse_left_up()
			MOUSE_BUTTON_RIGHT:
				if event.pressed: _browser.set_mouse_right_down()
				else: _browser.set_mouse_right_up()

func _unhandled_input(event: InputEvent) -> void:
	if not game.ready_to_play: return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F11:
		_toggle_window_fullscreen()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F and not game.training.terminal_open and not (game._menu_visible() and not panel_open()):
		if cinema_on and (seated or remote_held or AUDITORIUM.has_point(game.player.global_position)):
			_enter_fullscreen()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_C and _browser != null and remote_held and not game.training.terminal_open and not game._menu_visible():
		_start_control()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_R:
		if game.training.terminal_open or (game._menu_visible() and not panel_open()): return
		if panel_open():
			if game.xr_mode: _return_remote()
			else: _close_panel()
		elif remote_held: _open_panel()
		elif AUDITORIUM.has_point(game.player.global_position):
			if game.xr_mode:
				_take_remote()
				_open_panel()
			else:
				_flash("Take the remote from the stage first")
		get_viewport().set_input_as_handled()
	elif panel_open() and event.is_action_pressed("ui_cancel"):
		_close_panel()
		get_viewport().set_input_as_handled()
	elif seated and game.moving and (event.is_action_pressed("interact") or event.is_action_pressed("jump")):
		stand_up()
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if _quest_playing: _update_quest_video(delta)
	if _hint_timer > 0.0:
		_hint_timer -= delta
		if _hint_timer <= 0.0: _refresh_hint()
	if cinema_on and _home.visible:
		_clock.text = Time.get_time_string_from_system().substr(0, 5)
	if _fullscreen:
		_full_view.texture = _fullscreen_texture()
		if not game.xr_mode and _full_hint_timer > 0.0:
			_full_hint_timer -= delta
			_full_hint.modulate.a = clampf(_full_hint_timer, 0.0, 1.0)

# ---------- remote / seats ----------

func _take_remote() -> void:
	remote_held = true
	_remote_return_notice_until = 0
	_remote_world.visible = false
	targets.erase(_remote_target)
	_remote_hand.visible = true
	_flash("Remote ready · X: open cinema" if game.xr_mode else "Remote taken · R: open remote · sit in a front seat to watch")

func _return_remote() -> void:
	remote_held = false
	_remote_hand.visible = false
	_remote_world.visible = true
	if not targets.has(_remote_target): targets.insert(0, _remote_target)
	if game.xr_mode:
		_remote_return_notice_until = Time.get_ticks_msec() + 3000
		_exit_fullscreen()
	_close_panel()
	_flash("Remote returned to the stage")

func _sit(index: int) -> void:
	seated = true
	seat_index = index
	var p: CharacterBody3D = game.player
	p.velocity = Vector3.ZERO
	var seat: Vector3 = SEATS[index]
	var destination := Vector3(seat.x, FRONT_FLOOR_Y + 1.15 - game.DESKTOP_EYE_OFFSET, seat.z + 0.05)
	_seat_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_seat_tween.tween_property(p, "global_position", destination, 0.36)
	var visual := _seat_visuals[index]
	if is_instance_valid(visual):
		var rest: Transform3D = visual.get_meta("rest_pose")
		var seat_pose := rest
		var base_y := visual.get_aabb().position.y
		seat_pose.basis = rest.basis * Basis.from_scale(Vector3(1.0, 0.965, 1.0))
		seat_pose.origin += rest.basis * Vector3(0.0, base_y * 0.035, 0.0)
		_seat_tween.tween_property(visual, "transform", seat_pose, 0.28)
	if not game.xr_mode:
		p.rotation = Vector3(0, atan2(-(SCREEN_CENTER.x - seat.x), -(SCREEN_CENTER.z - seat.z)), 0)
	game.pitch = 0.42
	game.camera.rotation.x = game.pitch
	_refresh_hint()

func stand_up() -> void:
	if not seated: return
	var seat: Vector3 = SEATS[seat_index]
	leave_seat()
	var p: CharacterBody3D = game.player
	p.global_position = Vector3(seat.x, FRONT_FLOOR_Y + 1.0, -119.95)
	p.velocity = Vector3.ZERO
	game.pitch = 0.0
	game.camera.rotation.x = 0.0

func leave_seat() -> void:
	if not seated: return
	if _seat_tween != null and _seat_tween.is_valid(): _seat_tween.kill()
	var visual := _seat_visuals[seat_index]
	if is_instance_valid(visual):
		var rest: Transform3D = visual.get_meta("rest_pose")
		create_tween().set_trans(Tween.TRANS_SINE).tween_property(visual, "transform", rest, 0.22)
	seated = false
	seat_index = -1
	_refresh_hint()

# ---------- cinema ----------

func _set_cinema(on: bool) -> void:
	cinema_on = on
	_screen.visible = on
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if on else SubViewport.UPDATE_DISABLED
	if not on:
		_exit_fullscreen()
		_stop_video()
		_close_browser()
	else:
		_scan_videos()
	_set_lights_dimmed(on)
	if is_instance_valid(_power_button): _power_button.text = "Cinema: ON" if on else "Cinema: OFF"

func _set_lights_dimmed(dim: bool) -> void:
	lights_dimmed = dim
	if _light_energy.is_empty():
		for child: Node in game.get_children():
			if (child is OmniLight3D or child is SpotLight3D) and AUDITORIUM.has_point((child as Node3D).global_position):
				_light_energy[child] = (child as Light3D).light_energy
	for light: Variant in _light_energy:
		if is_instance_valid(light):
			(light as Light3D).light_energy = float(_light_energy[light]) * (0.18 if dim else 1.0)
	if is_instance_valid(_lights_button): _lights_button.text = "Lights: DIM" if dim else "Lights: ON"

func _scan_videos() -> void:
	_video_paths.clear()
	_video_list.clear()
	var folders: Array[String] = [OS.get_user_data_dir().path_join("cinema"), OS.get_system_dir(OS.SYSTEM_DIR_MOVIES), OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)]
	DirAccess.make_dir_recursive_absolute(folders[0])
	for folder: String in folders:
		var dir := DirAccess.open(folder)
		if dir == null: continue
		for file: String in dir.get_files():
			if file.get_extension().to_lower() in VIDEO_EXT and _video_paths.size() < 40:
				_video_paths.append(folder.path_join(file))
				_video_list.add_item(file)
	if _video_paths.is_empty():
		_video_list.add_item("No .ogv found in Videos / Downloads")
		_video_list.set_item_disabled(0, true)

func _browse() -> void:
	_file_dialog.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_MOVIES)
	_file_dialog.popup_centered_ratio(0.6)

func _play_file(path: String) -> void:
	var stream := VideoStreamTheora.new()
	stream.file = path
	if not cinema_on: _set_cinema(true)
	_close_browser()
	_video.stream = stream
	_video.volume = _volume.value
	_video.visible = true
	_home.visible = false
	_video.play()
	_play_button.text = "Pause"
	if not _video.is_playing():
		_show_home("Could not play that file", "Only Ogg Theora (.ogv) video plays on the screen")

func _toggle_pause() -> void:
	if _video.stream == null: return
	_video.paused = not _video.paused
	_play_button.text = "Play" if _video.paused else "Pause"

func _stop_video() -> void:
	_stop_quest_video()
	if is_instance_valid(_video):
		_video.stop()
		_video.stream = null
		_video.visible = false
	if _browser != null: return
	_show_home("Grab a seat", _remote_help())

func _remote_help() -> String:
	return "Press X to open the cinema remote" if game.xr_mode else "Use the remote (R) to pick a video, YouTube or a website"

func _on_video_finished() -> void:
	_stop_video()

func _show_home(main_text: String, sub_text: String) -> void:
	if not is_instance_valid(_home): return
	_home.visible = true
	_now_title.text = main_text
	_now_sub.text = sub_text

func _open_web(youtube: bool) -> void:
	var text := _url.text.strip_edges()
	if game.xr_mode:
		if youtube or is_youtube_link(text):
			var problem := play_youtube_link(text)
			if not problem.is_empty():
				_flash(problem)
				if _youtube_id(text).is_empty(): _open_url_keyboard()
			return
	var url := ""
	if youtube:
		url = "https://www.youtube.com/results?search_query=" + text.uri_encode() if not text.is_empty() else "https://www.youtube.com"
		if text.begins_with("http"): url = text
	else:
		if text.is_empty(): text = "https://www.google.com"
		url = text if text.contains("://") else "https://" + text
	if not cinema_on: _set_cinema(true)
	_stop_video()
	if _load_on_screen(url):
		_flash("On the big screen · press C to click on it")
		return
	var hint := "Return through the Meta menu" if game.xr_mode else "Playing in your browser · Alt+Tab back to the auditorium"
	_show_home("Now on " + ("YouTube" if youtube else "the web"), hint)
	OS.shell_open(url)

static func is_youtube_link(text: String) -> bool:
	var host_format := RegEx.new()
	host_format.compile("(?i)^(?:https?://)?(?:www\\.|m\\.|music\\.)?(?:youtube\\.com|youtu\\.be)(?:[/#?]|$)")
	return host_format.search(text.strip_edges()) != null

static func _youtube_id(text: String) -> String:
	var id_format := RegEx.new()
	id_format.compile("^[A-Za-z0-9_-]{11}$")
	var url_format := RegEx.new()
	url_format.compile("^(?i:https?://)?(?i:(?:www\\.|m\\.|music\\.)?(youtube\\.com|youtu\\.be))/([^?#]+)(\\?[^#]*)?(?:#.*)?$")
	var value := text.strip_edges()
	if id_format.search(value) != null: return value
	var url := url_format.search(value)
	if url == null: return ""
	var path := url.get_string(2).split("/", false)
	var candidate := ""
	if url.get_string(1).to_lower() == "youtu.be" and path.size() == 1:
		candidate = path[0]
	elif path.size() == 2 and path[0] in ["shorts", "live", "embed"]:
		candidate = path[1]
	elif path.size() == 1 and path[0] == "watch":
		for parameter: String in url.get_string(3).trim_prefix("?").split("&", false):
			if parameter.begins_with("v="):
				candidate = parameter.trim_prefix("v=")
				break
	return candidate if id_format.search(candidate) != null else ""

func play_youtube_link(text: String) -> String:
	var video_id := _youtube_id(text)
	if video_id.is_empty():
		return "Paste a YouTube video link, then select Open YouTube."
	if _quest_player == null:
		return "The YouTube player is unavailable on this device."
	if not cinema_on: _set_cinema(true)
	_stop_video()
	_close_browser()
	if not _quest_player.playVideo(video_id):
		return "The YouTube player could not open."
	if game.training.terminal_open: game.training.close_terminal()
	_quest_playing = true
	_quest_wait = 0.0
	_quest_frame_timer = 0.0
	_full_status.text = "Loading YouTube…"
	_full_status.show()
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_enter_fullscreen()
	return ""

func _update_quest_video(delta: float) -> void:
	_quest_wait += delta
	_quest_frame_timer += delta
	if _quest_frame_timer < 1.0 / 28.0: return
	_quest_frame_timer = 0.0
	var status: String = _quest_player.playbackState()
	if status.begins_with("error:") or (_quest_texture == null and _quest_wait > 18.0) or (status == "loading" and _quest_wait > 18.0):
		_stop_quest_video()
		var reason := status.trim_prefix("error:")
		var hint := "YouTube could not load. Check Wi-Fi or try another video."
		if reason in ["101", "150"]: hint = "The owner disabled embedded playback for this video. Try another video."
		elif reason in ["100", "2"]: hint = "This video is unavailable. Check the link."
		elif reason == "153": hint = "YouTube did not authorize the embedded player on this headset."
		_full_status.text = hint
		_full_status.show()
		return
	var rgba: PackedByteArray = _quest_player.takeFrame()
	if rgba.size() != QUEST_VIDEO_SIZE.x * QUEST_VIDEO_SIZE.y * 4: return
	var image := Image.create_from_data(QUEST_VIDEO_SIZE.x, QUEST_VIDEO_SIZE.y, false, Image.FORMAT_RGBA8, rgba)
	if _quest_texture == null:
		_quest_texture = ImageTexture.create_from_image(image)
		(_screen.material_override as StandardMaterial3D).albedo_texture = _quest_texture
	else:
		_quest_texture.update(image)
	if status == "ready" and _full_status.visible: _full_status.hide()

func _stop_quest_video() -> void:
	if not _quest_playing: return
	_quest_playing = false
	_quest_player.stopVideo()
	_quest_texture = null
	_full_status.hide()
	(_screen.material_override as StandardMaterial3D).albedo_texture = _viewport.get_texture()
	if cinema_on: _viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE

func _open_url_keyboard() -> void:
	game.training.xr_keyboard_requested.emit(_url)

func _close_youtube() -> void:
	_stop_quest_video()
	_exit_fullscreen()

# ---------- embedded browser (gdcef) ----------

func web_supported() -> bool:
	return WebRuntime.supported() and _web_error.is_empty()

func _ensure_cef() -> bool:
	if is_instance_valid(_cef): return true
	if not web_supported(): return false
	# Shared with the workstation browser: CEF initialises once per process.
	_cef = WebRuntime.cef(game)
	if _cef == null:
		_web_error = WebRuntime.last_error
		return false
	return true

func _load_on_screen(url: String) -> bool:
	if not _ensure_cef(): return false
	if _browser == null:
		_browser = _cef.create_browser(url, _web_rect, {"javascript": true, "webgl": true, "frame_rate": 30, "user_gesture_required": false, "allow_downloads": false})
		if _browser == null:
			_web_error = str(_cef.get_error())
			return false
		_browser.resize(Vector2(_viewport.size))
		_browser.on_page_failed_loading.connect(_on_page_failed)
	else:
		_browser.load_url(url)
	_home.visible = false
	_web_rect.visible = true
	# Show the browser picture directly on the screen; the 2D viewport can sleep.
	(_screen.material_override as StandardMaterial3D).albedo_texture = _browser.get_texture()
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return true

func _on_page_failed(_code: Variant, message: Variant, _view: Variant) -> void:
	_flash("Page failed to load: " + str(message))

func _web_back() -> void:
	if _browser != null and _browser.has_previous_page(): _browser.previous_page()

func _web_reload() -> void:
	if _browser != null: _browser.reload()

func _close_browser() -> void:
	_stop_control()
	if _browser != null:
		_browser.close()
		_browser = null
	if is_instance_valid(_web_rect):
		_web_rect.visible = false
		_web_rect.texture = null
	if is_instance_valid(_screen):
		(_screen.material_override as StandardMaterial3D).albedo_texture = _viewport.get_texture()
		if cinema_on: _viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE

func _toggle_mute() -> void:
	if _browser == null: return
	_browser.set_muted(not _browser.is_muted())
	_mute_button.text = "Unmute" if _browser.is_muted() else "Mute"

func _start_control() -> void:
	if _browser == null:
		_flash("Open YouTube or a link first")
		return
	_panel.visible = false
	_controlling = true
	game._set_capture(false)
	game.focus_overlay.clear_target()
	_hint.text = "Mouse controls the big screen · click, scroll, type · Esc: back"
	_hint_timer = 0.0

func _stop_control() -> void:
	if not _controlling: return
	_controlling = false
	_mouse_down = false
	if not game._menu_visible(): game._set_capture(true)
	_refresh_hint()

## Mouse position in the game window -> browser pixel, or null when off the screen.
func _screen_pixel(mouse: Vector2) -> Variant:
	var cam: Camera3D = game.camera
	var origin := cam.project_ray_origin(mouse)
	var dir := cam.project_ray_normal(mouse)
	if absf(dir.z) < 0.0001: return null
	var t := (SCREEN_CENTER.z - origin.z) / dir.z
	if t <= 0.0: return null
	var local := origin + dir * t - SCREEN_CENTER
	var u := local.x / SCREEN_SIZE.x + 0.5
	var v := 0.5 - local.y / SCREEN_SIZE.y
	if u < 0.0 or u > 1.0 or v < 0.0 or v > 1.0: return null
	return Vector2(u * _viewport.size.x, v * _viewport.size.y)

# ---------- panel / hint ----------

func _open_panel() -> void:
	_scan_videos()
	_panel.visible = true
	game._set_capture(false)
	game.focus_overlay.clear_target()

func _close_panel() -> void:
	if not panel_open(): return
	_panel.visible = false
	if not game._menu_visible(): game._set_capture(true)

func _flash(text: String) -> void:
	_hint.text = text
	_hint_timer = 3.5

func _refresh_hint() -> void:
	if seated and game.xr_mode: _hint.text = "A / Right trigger: stand up · X: cinema remote"
	elif seated: _hint.text = "Seated · E / Space: stand up" + (" · R: remote" if remote_held else "")
	else: _hint.text = ""

# ---------- helpers ----------

func _ground(from: Vector3, depth: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * depth, 1)
	return game.get_world_3d().direct_space_state.intersect_ray(query)

func _unshaded(color: Color, transparent: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	if transparent: mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


# ---------- full screen (F / F11) ----------

func _toggle_window_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	var full := mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)

func _enter_fullscreen() -> void:
	if _fullscreen: return
	if not cinema_on:
		_flash("Turn the cinema on with the remote first")
		return
	_stop_control()
	_panel.visible = false
	_fullscreen = true
	_mouse_down = false
	if not game.xr_mode:
		_window_mode_before = DisplayServer.window_get_mode()
		if _window_mode_before != DisplayServer.WINDOW_MODE_FULLSCREEN and _window_mode_before != DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	if _browser == null and not _quest_playing: _viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_full_view.texture = _fullscreen_texture()
	if is_instance_valid(_fullscreen_return_button):
		_fullscreen_return_button.visible = remote_held
	_full_layer.visible = true
	_full_hint_timer = 4.0
	_full_hint.modulate.a = 1.0
	game._set_capture(false)
	game.focus_overlay.clear_target()
	_hint.text = ""

func _exit_fullscreen() -> void:
	if not _fullscreen: return
	if _quest_playing and _mouse_down: _quest_player.touchPlayer(3, 0.0, 0.0)
	_fullscreen = false
	_mouse_down = false
	_full_layer.visible = false
	_full_view.texture = null
	if not game.xr_mode and _window_mode_before != DisplayServer.WINDOW_MODE_FULLSCREEN and _window_mode_before != DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(_window_mode_before)
	if cinema_on and _browser == null and not _quest_playing:
		_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	if not game._menu_visible(): game._set_capture(true)
	_refresh_hint()

func _fullscreen_texture() -> Texture2D:
	if _quest_playing: return _quest_texture
	if _browser != null: return _browser.get_texture()
	return _viewport.get_texture()

## Window pixel -> browser pixel inside the letterboxed full-screen picture.
func _full_pixel(mouse: Vector2) -> Variant:
	var area := _full_view.get_global_rect()
	var picture := Vector2(_viewport.size)
	var scale := minf(area.size.x / picture.x, area.size.y / picture.y)
	var shown := picture * scale
	var origin := area.position + (area.size - shown) * 0.5
	var local := (mouse - origin) / scale
	if local.x < 0.0 or local.y < 0.0 or local.x > picture.x or local.y > picture.y: return null
	return local

func _fullscreen_input(event: InputEvent) -> void:
	if game.xr_mode and event is InputEventMouse and not _mouse_down:
		if _full_footer.get_global_rect().has_point(event.position): return
	get_viewport().set_input_as_handled()
	if game.xr_mode and remote_held and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_R:
		_return_remote()
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_F11):
		_exit_fullscreen()
		return
	if event is InputEventMouseMotion:
		_full_hint_timer = maxf(_full_hint_timer, 1.5)
	if _quest_playing:
		if event is InputEventMouse: _quest_player_input(event)
		return
	if _browser == null:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE and _video.visible: _toggle_pause()
		return
	if event is InputEventKey:
		_browser.set_key_pressed(event.unicode if event.unicode != 0 else event.keycode, event.pressed, event.shift_pressed, event.alt_pressed, event.is_command_or_control_pressed())
		return
	if not event is InputEventMouse: return
	var px: Variant = _full_pixel(event.position)
	if px == null: return
	_browser.set_mouse_moved(int(px.x), int(px.y))
	if event is InputEventMouseMotion:
		if _mouse_down: _browser.set_mouse_left_down()
	elif event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed: _browser.set_mouse_wheel_vertical(2)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed: _browser.set_mouse_wheel_vertical(-2)
			MOUSE_BUTTON_LEFT:
				_mouse_down = event.pressed
				if event.pressed: _browser.set_mouse_left_down()
				else: _browser.set_mouse_left_up()
			MOUSE_BUTTON_RIGHT:
				if event.pressed: _browser.set_mouse_right_down()
				else: _browser.set_mouse_right_up()

func _quest_player_input(event: InputEventMouse) -> void:
	var point: Variant = _full_pixel(event.position)
	if point == null:
		if _mouse_down:
			_mouse_down = false
			_quest_player.touchPlayer(3, 0.0, 0.0)
		return
	var uv := (point as Vector2) / Vector2(QUEST_VIDEO_SIZE)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_mouse_down = event.pressed
		_quest_player.touchPlayer(0 if event.pressed else 1, uv.x, uv.y)
	elif event is InputEventMouseMotion and _mouse_down:
		_quest_player.touchPlayer(2, uv.x, uv.y)

func _exit_tree() -> void:
	if _quest_playing: _quest_player.stopVideo()
