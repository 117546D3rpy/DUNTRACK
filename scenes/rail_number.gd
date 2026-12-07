class_name RailNumber
extends VBoxContainer
## Число из горизонтальных рельс по цифрам, сложенных вертикально.
## Каждая цифра — обычная HorizontalRail 0…9; десятки/сотни двигаются
## своим шариком, поэтому 50 зарядов не растягивают одну рельсу.

signal value_changed(value: int)

var max_value: int = 9
var value: int = 0
var thickness: int = 12
var snap_step: int = 1

var show_numbers := true
var label_step := 1

var _rails: Array = []


func setup(maximum: int, current: int = 0, rail_thickness: int = 12,
		snap: int = 1) -> void:
	var next_max := maxi(0, maximum)
	var next_thickness := maxi(1, rail_thickness)
	var next_snap := maxi(1, snap)
	## Пересобираем только при смене структуры: иначе каждое обновление
	## значения удаляет рельсы прямо под пальцем и drag обрывается.
	var structural := _rails.is_empty() or next_max != max_value 			or next_thickness != thickness or next_snap != snap_step
	max_value = next_max
	thickness = next_thickness
	snap_step = next_snap
	if structural:
		add_theme_constant_override("separation", 2)
		_rebuild()
	set_value_no_signal(current)


## Совместимость с HorizontalRail: строка ресурса настраивает рельсу
## одинаково независимо от того, одна она или цифровая.
func set_thickness(value_: int) -> void:
	thickness = maxi(1, value_)
	for rail in _rails:
		(rail as HorizontalRail).set_thickness(thickness)


func set_vibration_strength(value_: int) -> void:
	for rail in _rails:
		(rail as HorizontalRail).set_vibration_strength(value_)


func set_value(new_value: int) -> void:
	set_value_no_signal(new_value)


func set_value_no_signal(new_value: int) -> void:
	value = clampi(_snap(new_value), 0, max_value)
	_sync_rails()


func _snap(raw: int) -> int:
	if snap_step <= 1:
		return raw
	return clampi(roundi(float(raw) / float(snap_step)) * snap_step, 0, max_value)


func _digits_count() -> int:
	if max_value <= 9:
		return 1
	var digits := 0
	var rest := max_value
	while rest > 0:
		digits += 1
		rest /= 10
	return digits


func _digit_max(place: int) -> int:
	if place == 0:
		## Однозначный максимум (заряды < 10) — рельса 0…max, а не 0…9.
		return clampi(max_value, 0, 9)
	var divider := int(pow(10, place))
	var max_digit := (max_value / divider) % 10
	return clampi(max_digit if divider * 10 > max_value else 9, 0, 9)


func _digit_of(number_value: int, place: int) -> int:
	return (number_value / int(pow(10, place))) % 10


func _rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_rails.clear()
	for place in range(_digits_count() - 1, -1, -1):
		var rail := HorizontalRail.new()
		rail.setup(_digit_max(place), 0)
		rail.set_thickness(thickness)
		rail.show_numbers = show_numbers
		rail.label_step = label_step
		rail.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		rail.value_changed.connect(_on_digit_changed.bind(place))
		add_child(rail)
		_rails.append(rail)
	_sync_rails()


func _sync_rails() -> void:
	var places := _digits_count()
	for index in _rails.size():
		var place := places - 1 - index
		var rail: HorizontalRail = _rails[index]
		rail.set_value(_digit_of(value, place))


func _on_digit_changed(digit: int, place: int) -> void:
	var next := value
	if max_value == 10:
		## 10: единицы ведут 0…9, десятки — 0 или 10.
		next = digit if place == 0 else digit * 10
	else:
		var divider := int(pow(10, place))
		var old_digit := (next / divider) % 10
		next += (digit - old_digit) * divider
	var clamped := clampi(_snap(next), 0, max_value)
	if clamped == value:
		_sync_rails()
		return
	value = clamped
	_sync_rails()
	value_changed.emit(value)
