extends Node

const Auditorium := preload("res://main.tscn")
const XRSession := preload("res://scripts/xr/auditorium_xr.gd")

func _ready() -> void:
	if not OS.has_feature("quest"):
		add_child(Auditorium.instantiate())
		return
	var openxr := XRServer.find_interface("OpenXR")
	if openxr != null and (openxr.is_initialized() or openxr.initialize()):
		add_child(XRSession.new())
		return
	var message := Label.new()
	message.text = "ENSA Auditorium could not start OpenXR. Relaunch it from the Quest library."
	message.position = Vector2(32, 32)
	add_child(message)
