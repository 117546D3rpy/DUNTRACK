class_name HorizontalRail
extends Control
## Горизонтальная шкала (v1.9.1): уровни 0–max_value, подписи 1..max_value.
## Используется для истощения (0–5) и спасбросков от смерти (0–3).
## Тап и драг ставят ближайший уровень.

signal value_changed(value: int)
## Отпускание шарика: настройки толщины/отступа применяются только здесь.
signal change_committed(value: int)

const DEFAULT_MAX := 5
const TRACK_COLOR := Color(0.796, 0.718, 0.549)
const POCKET_COLOR := Color(0.749, 0.663, 0.494)
const POCKET_ACTIVE := Color(0.612, 0.533, 0.376)
const NUMBER_COLOR := Color(0.353, 0.275, 0.196)
const BALL_RIM := Color(0.494, 0.506, 0.514)
const BALL_BODY := Color(0.769, 0.776, 0.780)
const BALL_SHINE := Color(0.973, 0.976, 0.976)

var max_value: int = DEFAULT_MAX
var value: int = 0
## Толщина канавки/шарика из настроек приложения, как у вертикальных рельс.
var rail_thickness: int = TrackerRail.DEFAULT_THICKNESS
var vibration_strength: float = 40.0
## Подписи: каждый label_step-й индекс, значение = offset + index * value_step.
var label_step: int = 1
var value_step: int = 1
var value_offset: int = 0
## Сжать шкалу в эту ширину (0 — обычный шаг толщины × 1.4).
var fit_width: float = 0.0
## Показывать цифры в лунках (у настроек-ползунков цифры не нужны).
var show_numbers := true

static var _active_drag: HorizontalRail = null

var _dragging := false
## Активен touch-drag: эмулированные mouse-события игнорируем.
var _touch_drag := false
## Жест ведёт _input (а не GUI-обработчик).
var _input_owned := false


static func is_dragging_active() -> bool:
	return _active_drag != null and is_instance_valid(_active_drag)


func _input(event: InputEvent) -> void:
	## Ловим drag на уровне окна: ScrollContainer/ScrollSwipe не должны
	## оставлять рельсе только первый шаг. set_input_as_handled не используем.
	if not is_inside_tree() or not is_visible_in_tree():
		return
	if _active_drag == self and not _input_owned:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if _active_drag == null and get_global_rect().has_point(touch.position) 					and _is_topmost():
				_touch_drag = true
				_dragging = true
				_input_owned = true
				_active_drag = self
				_begin_drag(_global_to_local_x(touch.position))
		else:
			_touch_drag = false
			if _dragging:
				_end_global_drag()
	elif event is InputEventScreenDrag and _dragging:
		_set_from_x(_global_to_local_x((event as InputEventScreenDrag).position))
	elif event is InputEventMouseButton:
		if _touch_drag:
			return
		var mouse := event as InputEventMouseButton
		if mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		if mouse.pressed:
			if _active_drag == null and get_global_rect().has_point(get_global_mouse_position()) 					and _is_topmost():
				_dragging = true
				_input_owned = true
				_active_drag = self
				_begin_drag(get_local_mouse_position().x)
		elif _dragging:
			_end_global_drag()
	elif event is InputEventMouseMotion and _dragging:
		if _touch_drag:
			return
		_set_from_x(get_local_mouse_position().x)


func _end_global_drag() -> void:
	_dragging = false
	_input_owned = false
	if _active_drag == self:
		_active_drag = null
	change_committed.emit(value)


func _global_to_local_x(position: Vector2) -> float:
	return (get_global_transform().affine_inverse() * position).x


func _is_topmost() -> bool:
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered == null or hovered == self:
		return true
	## Наведение может приходить на родителя (Panel/RailNumber) — это не оверлей.
	return hovered is Control and (hovered as Control).is_ancestor_of(self)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	resized.connect(queue_redraw)
	_apply_geometry()
	queue_redraw()


func setup(maximum: int, current: int = 0, labels: int = 1,
		step_value: int = 1, offset: int = 0) -> void:
	max_value = maxi(1, maximum)
	label_step = maxi(1, labels)
	value_step = maxi(1, step_value)
	value_offset = offset
	value = clampi(current, 0, max_value)
	_apply_geometry()
	queue_redraw()


func set_fit_width(width: float) -> void:
	fit_width = maxf(0.0, width)
	_apply_geometry()
	queue_redraw()


func set_thickness(thickness: int) -> void:
	rail_thickness = clampi(thickness,
			int(TrackerRail.MIN_THICKNESS), int(TrackerRail.MAX_THICKNESS))
	_apply_geometry()
	queue_redraw()


## Шаг деления ЕДИНЫЙ с вертикальными рельсами: толщина × 1.4.
func _side_pad() -> float:
	return TrackerRail.ball_radius(float(rail_thickness))


func division_step() -> float:
	var normal := TrackerRail.pocket_step(float(rail_thickness))
	if fit_width > 0.0:
		var available := maxf(1.0, fit_width - _side_pad() * 2.0)
		return minf(normal, available / float(max_value + 1))
	return normal


## Длина шкалы = (уровни + 1) × шаг; от ширины контейнера не зависит.
func rail_length() -> float:
	return division_step() * float(max_value + 1) + _side_pad() * 2.0


func _apply_geometry() -> void:
	## Подписи внутри лунок — высота чуть больше толщины канавки.
	custom_minimum_size = Vector2(rail_length(), float(rail_thickness) + 12.0)
	update_minimum_size()


func set_value(new_value: int, notify: bool = false) -> void:
	var clamped := clampi(new_value, 0, max_value)
	if clamped == value:
		return
	value = clamped
	queue_redraw()
	if notify:
		value_changed.emit(value)


func set_vibration_strength(strength: float) -> void:
	vibration_strength = clampf(strength, 0.0, 100.0)


func _gui_input(event: InputEvent) -> void:
	## Если жест уже ведёт _input, не обрабатываем его второй раз.
	if _active_drag == self and _input_owned:
		## Жест уже ведёт _input — не пускаем его к строке/прокрутке.
		accept_event()
		return
	if _touch_drag and (event is InputEventMouseButton or event is InputEventMouseMotion):
		accept_event()
		return
	if event is InputEventScreenTouch:
		var was_dragging := _dragging
		_dragging = event.pressed
		if event.pressed:
			_touch_drag = true
			_active_drag = self
			_begin_drag(event.position.x)
		else:
			_touch_drag = false
			_input_owned = false
			if _active_drag == self:
				_active_drag = null
			if was_dragging:
				change_committed.emit(value)
		accept_event()
	elif event is InputEventScreenDrag:
		if _dragging:
			_set_from_x((event as InputEventScreenDrag).position.x)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var was_dragging := _dragging
		_dragging = event.pressed
		if event.pressed:
			_begin_drag(event.position.x)
		elif was_dragging:
			change_committed.emit(value)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_set_from_x((event as InputEventMouseMotion).position.x)
		accept_event()


func _begin_drag(local_x: float) -> void:
	## Тап ставит ближайшую позицию, но дальнейший драг считаем по смещению:
	## position у touch-событий может быть в координатах вьюпорта.
	_set_from_x(local_x)


func _set_from_x(local_x: float) -> void:
	var next := _value_at(local_x)
	if next == value:
		return
	set_value(next, true)
	var milliseconds := Rules.vibration_ms(vibration_strength)
	if milliseconds > 0:
		Input.vibrate_handheld(milliseconds)


func _value_at(local_x: float) -> int:
	var step := division_step()
	if step <= 0.0 or max_value <= 0:
		return 0
	var origin := _origin_x() + _side_pad()
	return clampi(roundi((local_x - origin) / step - 0.5), 0, max_value)


## Лишнюю ширину контейнера не растягиваем в деления — центрируем шкалу.
func _origin_x() -> float:
	return maxf(0.0, (size.x - rail_length()) * 0.5)


func _pocket_x(index: int, _thickness: float = 0.0) -> float:
	return _origin_x() + _side_pad() + division_step() * (float(index) + 0.5)


func _draw() -> void:
	var thickness := float(rail_thickness)
	var step := division_step()
	var track_y := thickness * 0.5 + 4.0
	var left := _pocket_x(0)
	var right := _pocket_x(max_value)
	## Лунки чуть больше борозды — так они выделяются на её фоне.
	var pocket_radius := TrackerRail.pocket_radius(thickness)
	var ball_radius := TrackerRail.ball_radius(thickness)

	var track_style := StyleBoxFlat.new()
	track_style.bg_color = TRACK_COLOR
	track_style.set_corner_radius_all(int(thickness * 0.5))
	## Продлеваем борозду на радиус шарика, чтобы в крайних позициях
	## шарик не выходил за её пределы.
	var groove_left := maxf(0.0, left - ball_radius)
	var groove_right := minf(size.x, right + ball_radius)
	draw_style_box(track_style, Rect2(groove_left, track_y - thickness * 0.5,
			maxf(thickness, groove_right - groove_left), thickness))

	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font

	## Лунки рисуем всегда; на длинных рельсах они просто стоят плотнее.
	var dense := step < pocket_radius * 2.0
	for index in max_value + 1:
		var center := Vector2(_pocket_x(index), track_y)
		if index == value:
			draw_circle(center, pocket_radius + 1.0, POCKET_ACTIVE, true, -1.0, true)
		draw_circle(center, pocket_radius, POCKET_COLOR, true, -1.0, true)

	if show_numbers and not is_zero_approx(pocket_radius):
		var label_size := clampi(roundi(pocket_radius * 0.9), 8, 14)
		if dense:
			label_size = clampi(roundi(minf(step * 0.75, 12.0)), 8, 12)
		for index in max_value + 1:
			if (index % label_step != 0 and index != max_value) 					or (index == 0 and value_offset <= 0):
				continue
			var center := Vector2(_pocket_x(index), track_y)
			var label := str(value_offset + index * value_step)
			var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT,
					-1.0, label_size).x
			draw_string(font, Vector2(center.x - width * 0.5,
					center.y + label_size * 0.36), label,
					HORIZONTAL_ALIGNMENT_LEFT, -1.0, label_size, NUMBER_COLOR)

	var ball_center := Vector2(_pocket_x(value), track_y)
	draw_circle(ball_center, ball_radius, BALL_RIM, true, -1.0, true)
	draw_circle(ball_center, ball_radius - maxf(1.0, thickness * 0.06), BALL_BODY,
			true, -1.0, true)
	draw_circle(ball_center + Vector2(-ball_radius * 0.3, -ball_radius * 0.3),
			ball_radius * 0.34, BALL_SHINE, true, -1.0, true)
