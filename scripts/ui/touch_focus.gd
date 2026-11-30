class_name TouchFocus
extends RefCounted
## Клавиатура по тапу, а не по началу свайпа (v1.6).
## LineEdit/TextEdit фокусируются при касании, но виртуальная клавиатура
## показывается только после отпускания без движения — свайп по полю
## листает страницу и не вызывает клавиатуру.

const MOVE_LIMIT := 12.0


static func attach(field: Control) -> void:
	if field.has_meta("touch_focus"):
		return
	field.set_meta("touch_focus", true)
	if field is LineEdit:
		(field as LineEdit).virtual_keyboard_enabled = false
	elif field is TextEdit:
		(field as TextEdit).virtual_keyboard_enabled = false
	var state := {"active": false, "moved": false, "start": Vector2.ZERO}
	field.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed:
				state["active"] = true
				state["moved"] = false
				state["start"] = event.position
			elif bool(state["active"]):
				var was_tap := not bool(state["moved"])
				state["active"] = false
				if was_tap:
					show_keyboard(field)
		elif event is InputEventScreenDrag and bool(state["active"]):
			if (event.position - Vector2(state["start"])).length() > MOVE_LIMIT:
				state["moved"] = true
	)
	field.focus_exited.connect(func() -> void: DisplayServer.virtual_keyboard_hide())


## Показать клавиатуру для поля (тап или программное открытие попапа).
static func show_keyboard(field: Control) -> void:
	if field == null or not field.is_inside_tree():
		return
	field.set_meta("touch_tapped", true)
	field.grab_focus()
	## Даже если поле уже получило фокус при касании — сообщаем о тапе,
	## чтобы страница поднялась над клавиатурой.
	field.focus_entered.emit()
	if field is LineEdit:
		var edit := field as LineEdit
		DisplayServer.virtual_keyboard_show(edit.text, edit.get_global_rect(),
				_display_keyboard_type(edit.virtual_keyboard_type), edit.max_length,
				edit.caret_column, edit.caret_column)
	elif field is TextEdit:
		var text := field as TextEdit
		DisplayServer.virtual_keyboard_show(text.text, text.get_global_rect())


## LineEdit и DisplayServer используют разные enum’ы одного набора.
static func _display_keyboard_type(value: LineEdit.VirtualKeyboardType) -> DisplayServer.VirtualKeyboardType:
	match value:
		LineEdit.KEYBOARD_TYPE_MULTILINE:
			return DisplayServer.KEYBOARD_TYPE_MULTILINE
		LineEdit.KEYBOARD_TYPE_NUMBER:
			return DisplayServer.KEYBOARD_TYPE_NUMBER
		LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL:
			return DisplayServer.KEYBOARD_TYPE_NUMBER_DECIMAL
		LineEdit.KEYBOARD_TYPE_PHONE:
			return DisplayServer.KEYBOARD_TYPE_PHONE
		LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS:
			return DisplayServer.KEYBOARD_TYPE_EMAIL_ADDRESS
		LineEdit.KEYBOARD_TYPE_PASSWORD:
			return DisplayServer.KEYBOARD_TYPE_PASSWORD
		LineEdit.KEYBOARD_TYPE_URL:
			return DisplayServer.KEYBOARD_TYPE_URL
	return DisplayServer.KEYBOARD_TYPE_DEFAULT
