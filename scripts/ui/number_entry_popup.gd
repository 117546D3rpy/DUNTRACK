class_name NumberEntryPopup
extends Control
## Точный ввод числа долгим нажатием (§5, v1.3): заголовок, LineEdit
## с цифровой виртуальной клавиатурой, «Отмена/ОК». Нормализация —
## Rules.normalize_count (только цифры, пусто = 0, кламп lo..hi).

signal submitted(value: int)
signal cancelled

var _title_label: Label
var _edit: LineEdit
var _center: CenterContainer
var _lo := 0
var _hi := 999


func _ready() -> void:
	if _edit == null:
		_build()
	visible = false


func open(title: String, current: int, lo: int, hi: int) -> void:
	if _edit == null:
		_build()
	_lo = mini(lo, hi)
	_hi = maxi(lo, hi)
	_title_label.text = title
	_edit.text = str(clampi(current, _lo, _hi))
	_center.offset_top = 0.0
	_center.offset_bottom = 0.0
	visible = true
	_edit.grab_focus()
	_edit.select_all()
	TouchFocus.show_keyboard(_edit)
	lift_for_keyboard(_keyboard_canvas_height())


## Поднимает попап над клавиатурой (§5): сдвиг области центрирования вверх.
func lift_for_keyboard(keyboard_height: float) -> void:
	if _center == null:
		return
	var shift := maxf(0.0, keyboard_height) * 0.5
	_center.offset_top = -shift
	_center.offset_bottom = -shift


## Высота клавиатуры в координатах интерфейса (с учётом растяжения экрана).
func _keyboard_canvas_height() -> float:
	var physical := float(DisplayServer.virtual_keyboard_get_height())
	if physical <= 0.0:
		return 0.0
	var window := get_window()
	if window == null or window.size.y <= 0:
		return physical
	return physical * get_viewport_rect().size.y / float(window.size.y)


func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	_center = CenterContainer.new()
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	_center.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	_title_label = Label.new()
	_title_label.theme_type_variation = "HeaderLabel"
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_title_label)

	_edit = LineEdit.new()
	_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_edit.custom_minimum_size = Vector2(0, 88)
	_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_edit.add_theme_font_size_override("font_size", 30)
	_edit.text_submitted.connect(func(_text: String) -> void: _submit())
	column.add_child(_edit)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	column.add_child(buttons)
	var cancel := Button.new()
	cancel.text = "Отмена"
	cancel.custom_minimum_size = Vector2(0, 88)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.add_theme_font_size_override("font_size", 22)
	cancel.pressed.connect(_cancel)
	buttons.add_child(cancel)
	var confirm := Button.new()
	confirm.text = "ОК"
	confirm.custom_minimum_size = Vector2(0, 88)
	confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm.add_theme_font_size_override("font_size", 22)
	confirm.pressed.connect(_submit)
	buttons.add_child(confirm)


func _submit() -> void:
	var value := Rules.normalize_count(_edit.text, _lo, _hi)
	visible = false
	_edit.release_focus()
	submitted.emit(value)


func _cancel() -> void:
	visible = false
	_edit.release_focus()
	cancelled.emit()
