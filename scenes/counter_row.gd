extends PanelContainer
## Строка ресурса: имя, «тек / макс» и горизонтальная рельса, как на трекере.
## Долгое нажатие на значение — точный ввод.

signal value_changed(resource_id: String, value: int)
signal precise_requested(resource_id: String, current: int, maximum: int)

var resource_id: String = ""

var _title: String = ""
var _cur: int = 0
var _max: int = 0

var _name_label: Label
var _rail: Control
var _adaptive: AdaptiveRailRow


func _ready() -> void:
	_build()
	_apply()


func setup(id: String, title: String, current: int, maximum: int) -> void:
	resource_id = id
	var structural := title != _title or maximum != _max
	_title = title
	_cur = current
	_max = maximum
	if not is_inside_tree():
		return
	## Пока шарик под пальцем, ничего не пересобираем: обновление значения
	## уже пришло от самой рельсы, а смена структуры подождёт отпускания.
	if HorizontalRail.is_dragging_active():
		return
	if structural or _rail == null:
		_apply()
	else:
		_rail.set_value(_cur)


func _build() -> void:
	custom_minimum_size = Vector2(0, 68)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 4)
	add_child(margin)
	_adaptive = AdaptiveRailRow.new()
	margin.add_child(_adaptive)
	_name_label = Label.new()
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 17)
	LongPress.attach_control(_name_label, _request_precise)
	_ensure_rail_type()
	_adaptive.setup(_name_label, _rail, App.rail_spacing)


func _apply() -> void:
	if _rail == null:
		return
	_name_label.text = _title
	_ensure_rail_type()
	_rail.setup(_max, _cur)
	apply_style()
	_rail.set_value(_cur)


## Рельса не длиннее 0…9: максимум больше девяти — цифровые рельсы.
func _ensure_rail_type() -> void:
	if _adaptive == null:
		return
	var needs_digits := _max > 9
	var has_digits := _rail is RailNumber
	var has_single := _rail is HorizontalRail
	if (needs_digits and has_digits) or (not needs_digits and has_single):
		return
	if _rail != null:
		var replacement: Control = RailNumber.new() if needs_digits else HorizontalRail.new()
		replacement.value_changed.connect(_on_rail_value)
		_adaptive.replace_rail(_rail, replacement)
		_rail = replacement
	else:
		_rail = RailNumber.new() if needs_digits else HorizontalRail.new()
		_rail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_rail.value_changed.connect(_on_rail_value)


func set_available_width(width: float) -> void:
	if _adaptive != null:
		_adaptive.set_available_width(width)


func required_width() -> float:
	return _adaptive.required_width() if _adaptive != null else 0.0


func apply_style() -> void:
	if _rail == null:
		return
	if _adaptive != null:
		_adaptive.set_gap(App.rail_spacing)
	_rail.set_thickness(App.rail_thickness)
	_rail.show_numbers = true
	_rail.label_step = 1
	_rail.set_vibration_strength(App.vibration)


func _on_rail_value(value: int) -> void:
	if _max <= 0:
		return
	_cur = clampi(value, 0, _max)
	value_changed.emit(resource_id, _cur)


func _request_precise() -> void:
	precise_requested.emit(resource_id, _cur, _max)
