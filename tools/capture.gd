extends SceneTree
## Visual check: Godot --path . -s tools/capture.gd -- --out=<folder>
## Captures the forecourt fountain, the stage with servers and the Kali PC, the
## bench hall, and the Kali desktop with its web browser open.
var out := "user://captures"
var game: Node3D

func _init() -> void: call_deferred("run")

func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): out = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	var started := Time.get_ticks_msec()
	game = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	while not game.ready_to_play: await process_frame
	print("CAPTURE_READY_MS ", Time.get_ticks_msec() - started)
	game._resume()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await view("forecourt", Vector3(-24.0, 1.27, -76.3), Vector3(-13.6, 1.6, -76.3))
	await view("fountain_close", Vector3(-18.5, 1.27, -80.0), Vector3(-13.6, 1.2, -76.3))
	await view("entrance_steps", Vector3(-12.0, 1.27, -92.0), Vector3(-30.0, 0.8, -101.5))
	await view("stage", Vector3(-37.5, 1.95, -111.0), Vector3(-37.0, 0.9, -123.5))
	await view("servers", Vector3(-42.0, 0.3, -118.5), Vector3(-46.0, 0.2, -123.0))
	await view("kali_desk", Vector3(-41.5, 1.0, -119.8), Vector3(-43.0, 0.9, -122.0))
	game._spawn("Auditorium stage / Kali PC")
	game.training.open_terminal()
	var desktop: Control = game.training.get("_desktop")
	desktop.open_browser("https://example.com")
	for i: int in range(240): await process_frame
	shot("kali_browser")
	quit()

func view(label: String, from: Vector3, look: Vector3) -> void:
	game.player.global_position = from
	game.player.velocity = Vector3.ZERO
	var flat := Vector3(look.x, from.y, look.z)
	game.player.look_at(flat, Vector3.UP)
	var eye := from + Vector3.UP * 0.65
	game.pitch = atan2(look.y - eye.y, Vector2(look.x - eye.x, look.z - eye.z).length())
	game.camera.rotation.x = game.pitch
	for i: int in range(40): await process_frame
	game.player.global_position = from
	await process_frame
	shot(label)

func shot(label: String) -> void:
	RenderingServer.force_draw(false)
	var image := root.get_viewport().get_texture().get_image()
	image.save_png(out.path_join(label + ".png"))
	print("CAPTURE ", label, " fps=", Engine.get_frames_per_second(), " draws=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
