extends PanelContainer
## Строка-счётчик ресурса: имя, «тек / макс», −1 и +1.
## Удержание шагает по 5.

signal value_changed(resource_id: String, value: int)
## Долгое нажатие на значение: страница открывает точный ввод (§5).
signal precise_requested(resource_id: String, current: int, maximum: int)

var resource_id: String = ""

var _title: String = ""
var _cur: int = 0
var _max: int = 0

var _name_label: Label
var _value_label: Label
var _minus: Button
var _plus: Button


func _ready() -> void:
	_build()
	_apply()


func setup(id: String, title: String, current: int, maximum: int) -> void:
	resource_id = id
	_title = title
	_cur = current
	_max = maximum
	if is_inside_tree():
		_apply()


func _build() -> void:
	custom_minimum_size = Vector2(0, 64)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	## Строка ресурса без собственной рамки: фон и рамку даёт общая панель.
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 4)
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	margin.add_child(row)

	## Название переносится по словам и занимает оставшуюся ширину.
	## clip_text не уменьшал минимальную ширину — строка вылезала под кнопки.
	_name_label = Label.new()
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_label.clip_text = false
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 17)
	row.add_child(_name_label)

	## Компактная группа «− число +»: нулевой зазор, символы прижаты к числу.
	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 0)
	controls.size_flags_horizontal = Control.SIZE_SHRINK_END
	row.add_child(controls)

	_minus = _make_button("−", HORIZONTAL_ALIGNMENT_RIGHT)
	HoldRepeat.attach(_minus, _change.bind(-1), _change.bind(-5), 0.5, 0.18, 0.06)
	controls.add_child(_minus)

	_value_label = Label.new()
	_value_label.custom_minimum_size = Vector2(0, 0)
	_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_value_label.add_theme_font_size_override("font_size", 20)
	controls.add_child(_value_label)
	LongPress.attach_control(_value_label, _request_precise)

	_plus = _make_button("+", HORIZONTAL_ALIGNMENT_LEFT)
	HoldRepeat.attach(_plus, _change.bind(1), _change.bind(5), 0.5, 0.18, 0.06)
	controls.add_child(_plus)


func _make_button(text: String, alignment: HorizontalAlignment) -> Button:
	var button := Button.new()
	button.text = text
	button.alignment = alignment
	button.custom_minimum_size = Vector2(44, 64)
	button.add_theme_font_size_override("font_size", 24)
	## Внутренние поля стандартной кнопки (12 px) отодвигали символ от числа.
	button.add_theme_stylebox_override("normal",
			_compact_style(AppTheme.BUTTON_BG))
	button.add_theme_stylebox_override("hover",
			_compact_style(AppTheme.BUTTON_HOVER))
	button.add_theme_stylebox_override("pressed",
			_compact_style(AppTheme.BUTTON_PRESSED, AppTheme.BRASS))
	button.add_theme_stylebox_override("hover_pressed",
			_compact_style(AppTheme.BUTTON_PRESSED, AppTheme.BRASS))
	button.add_theme_stylebox_override("disabled",
			_compact_style(AppTheme.BUTTON_DISABLED))
	return button


func _compact_style(color: Color, border_color: Color = AppTheme.LEATHER) -> StyleBoxFlat:
	var style := AppTheme.button_style(color, border_color)
	style.content_margin_left = 2
	style.content_margin_right = 2
	return style


func _apply() -> void:
	if _name_label == null:
		return
	_name_label.text = _title
	_value_label.text = "%d / %d" % [_cur, _max]
	_minus.disabled = _cur <= 0
	_plus.disabled = _cur >= _max


func _change(delta: int) -> void:
	if _max <= 0:
		return
	var next := clampi(_cur + delta, 0, _max)
	if next == _cur:
		return
	_cur = next
	_apply()
	value_changed.emit(resource_id, _cur)


func _request_precise() -> void:
	precise_requested.emit(resource_id, _cur, _max)
