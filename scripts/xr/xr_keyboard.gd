extends CanvasLayer

var viewport: SubViewport
var _toggle: Button
var _keys: PanelContainer
var _target: Control
var _number_keys: Array[Button] = []
var _symbols := false

func _ready() -> void:
	layer = 200
	_toggle = Button.new()
	_toggle.text = "Keyboard"
	_toggle.position = Vector2(840, 9)
	_toggle.size = Vector2(132, 38)
	_toggle.focus_mode = Control.FOCUS_NONE
	_toggle.pressed.connect(_show_keys)
	add_child(_toggle)
	_toggle.hide()

	_keys = PanelContainer.new()
	add_child(_keys)
	_keys.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_keys.offset_left = -360
	_keys.offset_right = 360
	_keys.offset_top = -247
	_keys.offset_bottom = -10
	var surface := StyleBoxFlat.new()
	surface.bg_color = Color("142431")
	surface.border_color = Color("4b788b")
	surface.set_border_width_all(2)
	surface.set_corner_radius_all(9)
	surface.set_content_margin_all(8)
	_keys.add_theme_stylebox_override("panel", surface)
	var column := VBoxContainer.new()
	_keys.add_child(column)
	for letters: String in ["1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm.-_/"]:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		column.add_child(row)
		for glyph: String in letters:
			var key := _add_key(row, glyph, Callable())
			key.pressed.connect(func(): _insert(key.text))
			if letters == "1234567890": _number_keys.append(key)
	var tools := HBoxContainer.new()
	tools.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(tools)
	_add_key(tools, "Shift", _shift)
	_add_key(tools, "Symbols", _toggle_symbols)
	_add_key(tools, "Paste", _paste)
	_add_key(tools, "Space", func(): _insert(" "))
	_add_key(tools, "Backspace", func(): _press(KEY_BACKSPACE))
	_add_key(tools, "Enter", func(): _press(KEY_ENTER))
	_add_key(tools, "Done", _keys.hide)
	_keys.hide()

func update_visibility(modal: bool) -> void:
	var focused := viewport.gui_get_focus_owner()
	var editable: bool = (focused is LineEdit and focused.editable) or (focused is TextEdit and focused.editable)
	_toggle.visible = modal and editable
	if not _toggle.visible:
		_keys.hide()
		_target = null
	elif _keys.visible:
		_target = focused

func _add_key(row: HBoxContainer, caption: String, callback: Callable) -> Button:
	var key := Button.new()
	key.text = caption
	key.focus_mode = Control.FOCUS_NONE
	key.custom_minimum_size = Vector2(57, 40)
	key.add_theme_font_size_override("font_size", 20)
	if callback.is_valid(): key.pressed.connect(callback)
	row.add_child(key)
	return key

var _uppercase := false

func _shift() -> void:
	_uppercase = not _uppercase
	var column := _keys.get_child(0)
	for row_index: int in range(column.get_child_count() - 1):
		for key: Button in column.get_child(row_index).get_children():
			key.text = key.text.to_upper() if _uppercase else key.text.to_lower()

func _show_keys() -> void:
	if _keys.visible:
		_keys.hide()
	else:
		open_for(viewport.gui_get_focus_owner())

func open_for(field: Control) -> void:
	if not is_instance_valid(field) or not field.is_visible_in_tree(): return
	_target = field
	field.grab_focus()
	_keys.show()

func _toggle_symbols() -> void:
	_symbols = not _symbols
	var characters := "!?=&#:@%+*" if _symbols else "1234567890"
	for index: int in _number_keys.size():
		_number_keys[index].text = characters[index]

func _paste() -> void:
	var text := DisplayServer.clipboard_get()
	if _target is LineEdit or _target is TextEdit:
		_target.insert_text_at_caret(text)

func _insert(glyph: String) -> void:
	if _uppercase: glyph = glyph.to_upper()
	_press(KEY_NONE, glyph.unicode_at(0))

func _press(code: Key, unicode: int = 0) -> void:
	if not is_instance_valid(_target): return
	var event := InputEventKey.new()
	event.keycode = code
	event.unicode = unicode
	event.pressed = true
	viewport.push_input(event, true)
