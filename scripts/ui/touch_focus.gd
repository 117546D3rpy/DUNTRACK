class_name TouchFocus
extends RefCounted
## Единое поведение полей ввода (v1.8): тап по полю — клавиатура,
## свайп по полю — прокрутка страницы. Поля (LineEdit/TextEdit) сами
## поглощают touch и не дают листать страницу, поэтому поверх каждого
## ставится прозрачный FieldShield: он либо открывает клавиатуру,
## либо прокручивает ближайший ScrollContainer с той же инерцией.

const THRESHOLD := 12.0


static func attach(field: Control) -> void:
	if field.has_meta("touch_focus"):
		return
	field.set_meta("touch_focus", true)
	if field is LineEdit:
		(field as LineEdit).virtual_keyboard_enabled = false
	elif field is TextEdit:
		(field as TextEdit).virtual_keyboard_enabled = false
	if field is LineEdit or field is TextEdit:
		var shield := FieldShield.new()
		shield.field = field
		field.add_child(shield)
	field.focus_exited.connect(func() -> void: DisplayServer.virtual_keyboard_hide())


## Поставить каретку в точку тапа: FieldShield перекрывает поле и иначе
## касание не доходит до LineEdit/TextEdit.
static func place_caret(field: Control, local_pos: Vector2) -> void:
	if field is LineEdit:
		var edit := field as LineEdit
		var font := edit.get_theme_font("font")
		if font == null:
			font = ThemeDB.fallback_font
		var size := edit.get_theme_font_size("font_size")
		var style := edit.get_theme_stylebox("normal")
		var left := style.get_margin(SIDE_LEFT) if style != null else 0.0
		var right := style.get_margin(SIDE_RIGHT) if style != null else 0.0
		var content := maxf(1.0, edit.size.x - left - right)
		var text_width := font.get_string_size(edit.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
		var start := left
		if edit.alignment == HORIZONTAL_ALIGNMENT_CENTER:
			start += maxf(0.0, (content - text_width) * 0.5)
		elif edit.alignment == HORIZONTAL_ALIGNMENT_RIGHT:
			start += maxf(0.0, content - text_width)
		var best := 0
		var distance := absf(local_pos.x - start)
		for column in range(1, edit.text.length() + 1):
			var width := font.get_string_size(edit.text.substr(0, column),
					HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
			var delta := absf(local_pos.x - (start + width))
			if delta < distance:
				distance = delta
				best = column
		edit.deselect()
		edit.set_caret_column(best)
	elif field is TextEdit:
		var text_edit := field as TextEdit
		var line_column := text_edit.get_line_column_at_pos(
				Vector2i(int(local_pos.x), int(local_pos.y)))
		text_edit.deselect()
		text_edit.set_caret_line(line_column.x)
		text_edit.set_caret_column(line_column.y)


## Показать клавиатуру для поля (тап или программное открытие попапа).
static func show_keyboard(field: Control, local_pos: Vector2 = Vector2(-1, -1)) -> void:
	if field == null or not field.is_inside_tree():
		return
	field.set_meta("touch_tapped", true)
	field.grab_focus()
	if local_pos.x >= 0.0:
		place_caret(field, local_pos)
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


## Прозрачный щит поверх поля: тап — клавиатура, свайп — прокрутка.
class FieldShield:
	extends Control

	var field: Control = null

	var _active := false
	var _scrolled := false
	var _press_pos := Vector2.ZERO
	var _accum := 0.0
	var _last_time := 0
	var _inertia := ScrollSwipe.ScrollInertia.new()

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed:
				_begin((event as InputEventScreenTouch).position)
			elif _active:
				_end()
			accept_event()
		elif event is InputEventScreenDrag and _active:
			_drag(float(event.relative.y), float(event.velocity.y))
			accept_event()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_begin((event as InputEventMouseButton).position)
			elif _active:
				_end()
			accept_event()
		elif event is InputEventMouseMotion and _active:
			_drag(float(event.relative.y), 0.0)
			accept_event()

	func _begin(position: Vector2) -> void:
		_press_pos = position
		_active = true
		_scrolled = false
		_accum = 0.0
		_last_time = Time.get_ticks_usec()
		_inertia.reset()
		_stop_inertia()

	func _drag(relative_y: float, velocity_hint: float) -> void:
		var scroll := _find_scroll()
		if scroll == null:
			return
		var now := Time.get_ticks_usec()
		var elapsed := maxf(0.001, float(now - _last_time) / 1000000.0)
		_last_time = now
		_inertia.track(relative_y, elapsed, velocity_hint)
		_accum += relative_y
		if not _scrolled and absf(_accum) > TouchFocus.THRESHOLD:
			_scrolled = true
		if not _scrolled:
			return
		var bar := scroll.get_v_scroll_bar()
		var maximum := maxf(0.0, bar.max_value - bar.page)
		scroll.scroll_vertical = int(round(clampf(
				float(scroll.scroll_vertical) - relative_y, 0.0, maximum)))

	func _end() -> void:
		_active = false
		if _scrolled:
			if _inertia.release():
				set_process(true)
			return
		if field != null and is_instance_valid(field):
			TouchFocus.show_keyboard(field, _press_pos)

	func _process(delta: float) -> void:
		var scroll := _find_scroll()
		if scroll == null or not scroll.is_visible_in_tree():
			_stop_inertia()
			return
		var offset := _inertia.step(delta)
		if is_zero_approx(offset):
			_stop_inertia()
			return
		var bar := scroll.get_v_scroll_bar()
		var maximum := maxf(0.0, bar.max_value - bar.page)
		var current := float(scroll.scroll_vertical)
		var next := clampf(current + offset, 0.0, maximum)
		scroll.scroll_vertical = int(round(next))
		if (next <= 0.0 and offset < 0.0) or (next >= maximum and offset > 0.0) \
				or is_equal_approx(next, current):
			_stop_inertia()

	func _find_scroll() -> ScrollContainer:
		var node := get_parent()
		while node != null:
			if node is ScrollContainer:
				return node as ScrollContainer
			node = node.get_parent()
		return null

	func _stop_inertia() -> void:
		_inertia.stop()
		set_process(false)
