class_name AdaptiveRailRow
extends VBoxContainer
## Строка «подпись + рельса». Если места мало, рельса уходит под текст.
## Ширину снаружи задаёт родитель (половина/полная строка).

var label: Label
var rail: Control
var gap: int = 6
var target_width := 0.0

var _hbox: HBoxContainer
var _vertical := false


func setup(name_label: Label, rail_control: Control, spacing: int = 6) -> void:
	label = name_label
	rail = rail_control
	gap = spacing
	add_theme_constant_override("separation", 0)
	_hbox = HBoxContainer.new()
	_hbox.add_theme_constant_override("separation", gap)
	add_child(_hbox)
	_hbox.add_child(label)
	_hbox.add_child(rail)
	resized.connect(_update_mode)
	_update_mode()


func set_gap(value: int) -> void:
	gap = maxi(0, value)
	if _hbox != null:
		_hbox.add_theme_constant_override("separation", gap)
	_update_mode()


## Подменить рельсу (тип сменился), сохранив место в строке.
func replace_rail(old_rail: Control, new_rail: Control) -> void:
	if old_rail != null and old_rail == rail:
		_detach(old_rail)
		old_rail.queue_free()
	rail = new_rail
	new_rail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if _vertical:
		add_child(new_rail)
	elif _hbox != null:
		_hbox.add_child(new_rail)
	_update_mode()


func refresh_layout() -> void:
	_update_mode()


func set_available_width(width: float) -> void:
	target_width = maxf(0.0, width)
	_update_mode()


func required_width() -> float:
	if label == null or rail == null:
		return 0.0
	var font := label.get_theme_font("font")
	if font == null:
		font = ThemeDB.fallback_font
	var font_size := label.get_theme_font_size("font_size")
	## Название может переноситься по словам — для решения «половина или
	## полная строка» достаточно самого длинного слова.
	var text_width := 0.0
	for word in label.text.split(" ", false):
		text_width = maxf(text_width,
				font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT,
						-1.0, font_size).x)
	return text_width + float(gap) + rail.get_combined_minimum_size().x


func _update_mode() -> void:
	if label == null or rail == null or _hbox == null:
		return
	var width := target_width
	if width <= 0.0:
		width = size.x
	var need := required_width()
	## Горизонтально — только если подписи остаётся хотя бы 60 px:
	## иначе рельса сжимает текст в вертикальный столбик слов.
	var rail_min := rail.get_combined_minimum_size().x if rail != null else 0.0
	var label_room := width - rail_min - float(gap)
	var should_vertical := width > 0.0 			and (width < need or label_room < 60.0)
	if should_vertical == _vertical:
		return
	if should_vertical:
		_detach(label)
		_detach(rail)
		_hbox.visible = false
		add_child(label)
		add_child(rail)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rail.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_vertical = true
	else:
		_detach(label)
		_detach(rail)
		_hbox.visible = true
		_hbox.add_child(label)
		_hbox.add_child(rail)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rail.size_flags_horizontal = Control.SIZE_SHRINK_END
		_vertical = false


func _detach(control: Control) -> void:
	var parent := control.get_parent()
	if parent != null:
		parent.remove_child(control)


func uses_vertical_layout() -> bool:
	return _vertical
